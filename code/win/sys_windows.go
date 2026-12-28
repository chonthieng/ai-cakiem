package main

import (
	"encoding/base64"
	"encoding/binary"
	"encoding/xml"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"syscall"
	"time"
	"unicode/utf16"
	"unsafe"

	"golang.org/x/sys/windows"
	"golang.org/x/sys/windows/registry"
)

const (
	exeSuffix = ".exe"
	appID     = "Cakiem.App"
	uninstKey = `Software\Microsoft\Windows\CurrentVersion\Uninstall\cakiem`
	appIDKey  = `Software\Classes\AppUserModelId\` + appID
	protoKey  = `Software\Classes\cakiem`
)

func localData() string {
	if d := os.Getenv("LOCALAPPDATA"); d != "" {
		return d
	}
	d, err := windows.KnownFolderPath(windows.FOLDERID_LocalAppData, 0)
	if err != nil {
		h, _ := os.UserHomeDir()
		return filepath.Join(h, "AppData", "Local")
	}
	return d
}

func enableVT() {
	for _, f := range []*os.File{os.Stdout, os.Stderr} {
		var m uint32
		h := windows.Handle(f.Fd())
		if windows.GetConsoleMode(h, &m) == nil {
			_ = windows.SetConsoleMode(h, m|windows.ENABLE_PROCESSED_OUTPUT|windows.ENABLE_VIRTUAL_TERMINAL_PROCESSING)
		}
	}
}

// hideWindow cho tiến trình con một console ẩn riêng: không nháy cửa sổ, không chết theo cửa sổ cakiem.
func hideWindow(cmd *exec.Cmd) {
	cmd.SysProcAttr = &syscall.SysProcAttr{HideWindow: true, CreationFlags: windows.CREATE_NO_WINDOW}
}

func spawnDetached(cmd *exec.Cmd) error {
	cmd.Dir = os.TempDir() // không giữ khoá thư mục dự án
	base := uint32(windows.CREATE_NO_WINDOW | windows.CREATE_NEW_PROCESS_GROUP)
	// Claude Code có thể gom tiến trình của hook vào job và tắt cả job; job không cho tách thì chạy trong job.
	cmd.SysProcAttr = &syscall.SysProcAttr{HideWindow: true, CreationFlags: base | windows.CREATE_BREAKAWAY_FROM_JOB}
	if err := cmd.Start(); err != nil {
		cmd = exec.Command(cmd.Path, cmd.Args[1:]...)
		cmd.Dir = os.TempDir()
		cmd.SysProcAttr = &syscall.SysProcAttr{HideWindow: true, CreationFlags: base}
		if err := cmd.Start(); err != nil {
			return err
		}
	}
	return cmd.Process.Release()
}

func processAlive(pid int) bool {
	h, err := windows.OpenProcess(windows.SYNCHRONIZE, false, uint32(pid))
	if err != nil {
		return errors.Is(err, windows.ERROR_ACCESS_DENIED)
	}
	defer windows.CloseHandle(h)
	r, _ := windows.WaitForSingleObject(h, 0)
	return r == uint32(windows.WAIT_TIMEOUT)
}

// lockFile mở file không cho ai khác mở. Tiến trình chết thì Windows tự nhả.
func lockFile(path string) (func(), bool) {
	_ = os.MkdirAll(filepath.Dir(path), 0o700)
	p, err := windows.UTF16PtrFromString(path)
	if err != nil {
		return nil, false
	}
	h, err := windows.CreateFile(p, windows.GENERIC_WRITE, 0, nil, windows.OPEN_ALWAYS, windows.FILE_ATTRIBUTE_NORMAL, 0)
	if err != nil {
		return nil, false
	}
	return func() { _ = windows.CloseHandle(h) }, true
}

var procPeekInput = windows.NewLazySystemDLL("kernel32.dll").NewProc("PeekConsoleInputW")

type inputRecord struct {
	Type    uint16
	_       uint16
	KeyDown int32
	Repeat  uint16
	VK      uint16
	Scan    uint16
	Char    uint16
	Control uint32
}

// pendingInput: còn chữ đang chờ (dán nhiều dòng). Chỉ tính phím bấm xuống có chữ, vì nhả Enter cũng là một sự kiện.
func pendingInput(wait time.Duration) bool {
	time.Sleep(wait)
	var rec [128]inputRecord
	var n uint32
	r, _, _ := procPeekInput.Call(uintptr(windows.Handle(os.Stdin.Fd())), uintptr(unsafe.Pointer(&rec[0])), uintptr(len(rec)), uintptr(unsafe.Pointer(&n)))
	if r == 0 {
		return false
	}
	for _, e := range rec[:min(int(n), len(rec))] {
		if e.Type == 1 && e.KeyDown != 0 && e.Char != 0 {
			return true
		}
	}
	return false
}

// powershell chạy đúng bản 5.1 có sẵn trong Windows: bản 7 không gọi được API thông báo.
// Dữ liệu đi qua biến môi trường, không ghép vào script.
func powershell(script string, env ...string) (string, error) {
	u := utf16.Encode([]rune("$ProgressPreference='SilentlyContinue';$ErrorActionPreference='Stop';[Console]::OutputEncoding=[Text.Encoding]::UTF8;" + script))
	b := make([]byte, 2*len(u))
	for i, c := range u {
		binary.LittleEndian.PutUint16(b[2*i:], c)
	}
	cmd := exec.Command(powershellExe(), "-NoProfile", "-NonInteractive", "-STA", "-ExecutionPolicy", "Bypass",
		"-EncodedCommand", base64.StdEncoding.EncodeToString(b))
	cmd.Env = append(os.Environ(), env...)
	hideWindow(cmd)
	var stderr strings.Builder
	cmd.Stderr = &stderr
	out, err := cmd.Output()
	if err != nil {
		return "", fmt.Errorf("%w: %s", err, firstLine(stderr.String(), 300))
	}
	return strings.TrimSpace(strings.TrimPrefix(string(out), "\ufeff")), nil
}

func powershellExe() string {
	d, err := windows.GetSystemDirectory()
	if err != nil {
		d = `C:\Windows\System32`
	}
	return filepath.Join(d, "WindowsPowerShell", "v1.0", "powershell.exe")
}

func toastXML(title, text, link string) string {
	esc := func(s string) string {
		var b strings.Builder
		_ = xml.EscapeText(&b, []byte(clean(s)))
		return b.String()
	}
	return `<toast activationType="protocol" launch="` + esc(link) + `"><visual><binding template="ToastGeneric"><text>` +
		esc(title) + `</text><text>` + esc(text) + `</text></binding></visual></toast>`
}

func toast(title, text, link string) error {
	_, err := powershell(`
[void][Windows.UI.Notifications.ToastNotificationManager,Windows.UI.Notifications,ContentType=WindowsRuntime]
[void][Windows.Data.Xml.Dom.XmlDocument,Windows.Data.Xml.Dom,ContentType=WindowsRuntime]
$x=New-Object Windows.Data.Xml.Dom.XmlDocument
$x.LoadXml($env:CAKIEM_XML)
[Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($env:CAKIEM_ID).Show((New-Object Windows.UI.Notifications.ToastNotification $x))`,
		"CAKIEM_XML="+toastXML(title, text, link), "CAKIEM_ID="+appID)
	return err
}

func pickFolder() (string, error) {
	return powershell(`
Add-Type -AssemblyName System.Windows.Forms
$o=New-Object System.Windows.Forms.Form -Property @{TopMost=$true;ShowInTaskbar=$false}
$d=New-Object System.Windows.Forms.FolderBrowserDialog -Property @{Description=$env:CAKIEM_TITLE;ShowNewFolderButton=$true}
if($d.ShowDialog($o) -eq 'OK'){$d.SelectedPath}`, "CAKIEM_TITLE=Chọn thư mục làm việc")
}

// Lệnh cài chính thức, xem https://code.claude.com/docs/en/setup
func installClaude() error {
	return foreground("", powershellExe(), "-NoProfile", "-ExecutionPolicy", "Bypass", "-Command", "irm https://claude.ai/install.ps1 | iex")
}

func installGit() error {
	w, err := exec.LookPath("winget")
	if err != nil {
		return errors.New("máy không có winget")
	}
	return foreground("", w, "install", "--id", "Git.Git", "-e", "--source", "winget")
}

// ---- cài và gỡ (chỉ cho user hiện tại, không cần quyền quản trị)

func shortcutPaths() ([]string, error) {
	var out []string
	for _, id := range []*windows.KNOWNFOLDERID{windows.FOLDERID_Desktop, windows.FOLDERID_Programs} { // Desktop có thể nằm trong OneDrive
		d, err := windows.KnownFolderPath(id, 0)
		if err != nil {
			return nil, err
		}
		out = append(out, filepath.Join(d, "cakiem.lnk"))
	}
	return out, nil
}

func setKey(path string, vals map[string]any) error {
	k, _, err := registry.CreateKey(registry.CURRENT_USER, path, registry.SET_VALUE)
	if err != nil {
		return err
	}
	defer k.Close()
	for n, v := range vals {
		switch x := v.(type) {
		case string:
			err = k.SetStringValue(n, x)
		case int:
			err = k.SetDWordValue(n, uint32(x))
		}
		if err != nil {
			return err
		}
	}
	return nil
}

func register(exe string) error {
	h, _ := os.UserHomeDir()
	links, err := shortcutPaths()
	if err != nil {
		return err
	}
	for _, l := range links {
		if err := os.MkdirAll(filepath.Dir(l), 0o755); err != nil {
			return err
		}
		if err := writeShortcut(l, exe, h, "Giao việc cho Claude"); err != nil {
			return fmt.Errorf("không tạo được biểu tượng: %w", err)
		}
	}
	for _, k := range []struct {
		path string
		vals map[string]any
	}{
		{uninstKey, map[string]any{"DisplayName": "cakiem", "DisplayVersion": version, "Publisher": "chonthieng", "DisplayIcon": exe,
			"InstallLocation": filepath.Dir(exe), "UninstallString": `"` + exe + `" _uninstall`, "NoModify": 1, "NoRepair": 1}},
		{appIDKey, map[string]any{"DisplayName": "cakiem"}},
		{protoKey, map[string]any{"": "URL:cakiem", "URL Protocol": ""}},
		{protoKey + `\shell\open\command`, map[string]any{"": `"` + exe + `" _open "%1"`}},
	} {
		if err := setKey(k.path, k.vals); err != nil {
			return err
		}
	}
	return editPath(filepath.Dir(exe), true)
}

func unregister() error {
	links, err := shortcutPaths()
	if err != nil {
		return err
	}
	var errs []error
	for _, l := range links {
		if err := os.Remove(l); err != nil && !errors.Is(err, os.ErrNotExist) {
			errs = append(errs, err)
		}
	}
	for _, k := range []string{protoKey + `\shell\open\command`, protoKey + `\shell\open`, protoKey + `\shell`, protoKey, appIDKey, uninstKey} {
		if err := registry.DeleteKey(registry.CURRENT_USER, k); err != nil && !errors.Is(err, registry.ErrNotExist) {
			errs = append(errs, err)
		}
	}
	return errors.Join(append(errs, editPath(installDir(), false))...)
}

// editPath thêm / bỏ một mục trong PATH của user, giữ nguyên các mục khác và kiểu giá trị.
func editPath(dir string, add bool) error {
	k, _, err := registry.CreateKey(registry.CURRENT_USER, "Environment", registry.QUERY_VALUE|registry.SET_VALUE)
	if err != nil {
		return err
	}
	defer k.Close()
	cur, typ, err := k.GetStringValue("Path")
	if err != nil && !errors.Is(err, registry.ErrNotExist) {
		return err
	}
	next := pathList(cur, dir, add)
	if next == cur {
		return nil
	}
	if typ == registry.SZ {
		err = k.SetStringValue("Path", next)
	} else {
		err = k.SetExpandStringValue("Path", next)
	}
	if err != nil {
		return err
	}
	// báo cho Explorer để cửa sổ mở sau này thấy PATH mới
	env, _ := windows.UTF16PtrFromString("Environment")
	windows.NewLazySystemDLL("user32.dll").NewProc("SendMessageTimeoutW").Call(0xffff, 0x1a, 0, uintptr(unsafe.Pointer(env)), 2, 3000, 0)
	return nil
}

// removeProgram: file đang chạy không xoá được nhưng chuyển đi được, nên thư mục cài sạch ngay.
func removeProgram() error {
	cleanOld()
	trash := filepath.Join(os.TempDir(), fmt.Sprintf("cakiem-removed-%d.exe", os.Getpid()))
	if err := os.Rename(installedExe(), trash); err != nil {
		return err
	}
	_ = os.Remove(installDir()) // chỉ xoá khi đã trống
	cmd := exec.Command("cmd.exe")
	cmd.Env = append(os.Environ(), "CAKIEM_TRASH="+trash)
	cmd.SysProcAttr = &syscall.SysProcAttr{HideWindow: true, CreationFlags: windows.CREATE_NO_WINDOW,
		CmdLine: `cmd.exe /d /c "ping -n 20 127.0.0.1 >nul & del /f /q "%CAKIEM_TRASH%""`}
	cmd.Dir = os.TempDir() // không giữ khoá thư mục đang đứng
	_ = cmd.Start()        // không xoá được thì chỉ còn một file trong thư mục tạm
	return nil
}

// ---- file .lnk qua COM: gọi thẳng bản Unicode, vì WScript.Shell hỏng với tên user có dấu

type comObj struct{ vt *[32]uintptr }

func (o *comObj) call(i int, args ...uintptr) error {
	r, _, _ := syscall.SyscallN(o.vt[i], append([]uintptr{uintptr(unsafe.Pointer(o))}, args...)...)
	if int32(r) < 0 {
		return syscall.Errno(r)
	}
	return nil
}

func writeShortcut(lnk, target, workDir, desc string) error {
	done := make(chan error, 1)
	go func() { done <- writeShortcutCOM(lnk, target, workDir, desc) }()
	return <-done
}

func writeShortcutCOM(lnk, target, workDir, desc string) error {
	runtime.LockOSThread() // không nhả: luồng này kết thúc cùng goroutine
	if err := windows.CoInitializeEx(0, windows.COINIT_APARTMENTTHREADED); err != nil && !errors.Is(err, syscall.Errno(1)) {
		return err
	}
	defer windows.CoUninitialize()
	clsid := windows.GUID{Data1: 0x00021401, Data4: [8]byte{0xC0, 0, 0, 0, 0, 0, 0, 0x46}}
	iidLink := windows.GUID{Data1: 0x000214F9, Data4: [8]byte{0xC0, 0, 0, 0, 0, 0, 0, 0x46}}
	iidFile := windows.GUID{Data1: 0x0000010b, Data4: [8]byte{0xC0, 0, 0, 0, 0, 0, 0, 0x46}}
	var link, file *comObj
	r, _, _ := windows.NewLazySystemDLL("ole32.dll").NewProc("CoCreateInstance").Call(
		uintptr(unsafe.Pointer(&clsid)), 0, 1, uintptr(unsafe.Pointer(&iidLink)), uintptr(unsafe.Pointer(&link)))
	if int32(r) < 0 || link == nil {
		return syscall.Errno(r)
	}
	defer link.call(2)
	for _, s := range []struct {
		slot int
		val  string
	}{{20, target}, {9, workDir}, {7, desc}} { // SetPath, SetWorkingDirectory, SetDescription
		p, err := windows.UTF16PtrFromString(s.val)
		if err != nil {
			return err
		}
		if err := link.call(s.slot, uintptr(unsafe.Pointer(p))); err != nil {
			return err
		}
	}
	if err := link.call(0, uintptr(unsafe.Pointer(&iidFile)), uintptr(unsafe.Pointer(&file))); err != nil {
		return err
	}
	defer file.call(2)
	p, err := windows.UTF16PtrFromString(lnk)
	if err != nil {
		return err
	}
	return file.call(6, uintptr(unsafe.Pointer(p)), 1) // IPersistFile.Save
}
