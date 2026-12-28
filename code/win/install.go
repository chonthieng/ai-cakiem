package main

import (
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"time"
)

func installDir() string {
	if d := os.Getenv("CCT_INSTALL_DIR"); d != "" {
		return d
	}
	return filepath.Join(localData(), "Programs", "cakiem")
}

func installedExe() string { return filepath.Join(installDir(), "cakiem"+exeSuffix) }

func isInstalled() bool {
	exe, err := os.Executable()
	return err == nil && samePath(exe, installedExe())
}

// hookExe: phiên sống lâu hơn cửa sổ này nên hook trỏ vào bản đã cài, không vào file trong Downloads.
func hookExe() string {
	if _, err := os.Stat(installedExe()); err == nil {
		return installedExe()
	}
	exe, _ := os.Executable()
	return exe
}

func spawnSelf(args ...string) error {
	exe, err := os.Executable()
	if err != nil {
		return err
	}
	return spawnDetached(exec.Command(exe, args...))
}

// install chép chính file đang chạy vào chỗ cài rồi tạo biểu tượng. Không hạ bản đang mới hơn.
func install() error {
	if isInstalled() {
		return register(installedExe())
	}
	if out, _, err := capture(20*time.Second, "", installedExe(), "--version"); err == nil {
		var cur string
		if _, err := fmt.Sscanf(out, "cakiem %s", &cur); err == nil && verRE.MatchString(cur) && newer(cur, version) {
			fmt.Printf("Máy đã có bản mới hơn (%s), giữ nguyên bản đó.\n", cur)
			return nil
		}
	}
	exe, err := os.Executable()
	if err != nil {
		return err
	}
	if err := os.MkdirAll(installDir(), 0o755); err != nil {
		return err
	}
	tmp := filepath.Join(installDir(), "cakiem-new"+exeSuffix)
	defer os.Remove(tmp)
	if err := copyFile(exe, tmp); err != nil {
		return err
	}
	if err := replaceExe(tmp, installedExe()); err != nil {
		return err
	}
	return register(installedExe())
}

func copyFile(src, dst string) error {
	in, err := os.Open(src)
	if err != nil {
		return err
	}
	defer in.Close()
	out, err := os.OpenFile(dst, os.O_CREATE|os.O_TRUNC|os.O_WRONLY, 0o755)
	if err != nil {
		return err
	}
	_, err = io.Copy(out, in)
	if e := out.Close(); err == nil {
		err = e
	}
	return err
}

// setupScreen: bấm đúp file tải về.
func setupScreen() error {
	fmt.Println("Đang cài cakiem…")
	if err := install(); err != nil {
		return fmt.Errorf("chưa cài được: %w. Đóng các cửa sổ cakiem khác rồi mở lại file này", err)
	}
	fmt.Println("Đã cài xong. Từ lần sau, mở bằng biểu tượng cakiem trên màn hình Desktop.")
	fmt.Println("File vừa tải về có thể xoá.")
	pause()
	return foreground("", installedExe())
}

func uninstallScreen() error {
	if vs, err := views(); err == nil {
		for _, v := range vs {
			if v.busy() {
				fmt.Println("Lưu ý: còn việc đang chạy. Việc đó vẫn chạy tiếp nhưng sẽ không báo khi xong.")
				break
			}
		}
	}
	if stdinTTY() && !confirm("Gỡ cakiem khỏi máy này?") {
		return nil
	}
	if err := unregister(); err != nil {
		return fmt.Errorf("chưa gỡ hết: %w", err)
	}
	if err := removeProgram(); err != nil {
		return fmt.Errorf("chưa xoá được file chương trình: %w", err)
	}
	fmt.Println("Đã gỡ. Dự án và lịch sử chat Claude giữ nguyên. Danh sách việc cũ còn ở:", home())
	pause()
	return nil
}

// ensureReady kiểm Claude Code, Git, đăng nhập. Thiếu gì thì hỏi rồi cài bằng bộ cài chính thức.
func ensureReady() error {
	if _, err := claudeBin(); err != nil {
		fmt.Println("\nMáy chưa có Claude Code, chương trình mà cakiem cần để làm việc.")
		if !confirm("Cài ngay bây giờ? (vài phút, không cần quyền quản trị)") {
			return errNoClaude
		}
		runErr := installClaude()
		if _, err := claudeBin(); err != nil {
			if runErr != nil {
				return fmt.Errorf("chưa cài được Claude Code (%v). Kiểm tra mạng rồi mở lại cakiem để thử tiếp", runErr)
			}
			return fmt.Errorf("cài xong nhưng chưa tìm thấy Claude Code. Đóng cửa sổ này rồi mở lại cakiem")
		}
	}
	if v := claudeVersion(); v == "" {
		return fmt.Errorf("Claude Code trên máy không chạy được. Mở lại cakiem, vẫn lỗi thì nhờ IT cài lại Claude Code")
	} else if newer(minClaude, v) {
		fmt.Printf("\nClaude Code trên máy là bản %s, cakiem cần từ bản %s.\n", v, minClaude)
		if !confirm("Cập nhật Claude Code?") {
			return fmt.Errorf("cần cập nhật Claude Code trước")
		}
		_ = claudeForeground("", "update")
		if v = claudeVersion(); newer(minClaude, v) {
			return fmt.Errorf("Claude Code vẫn là bản %s. Nhờ IT cập nhật giúp", v)
		}
	}
	if _, err := exec.LookPath("git"); err != nil && !loadConfig().GitAsked {
		fmt.Println("\nMáy chưa có Git. Không bắt buộc, nhưng nên có nếu bạn làm với mã nguồn.")
		if confirm("Cài Git?") {
			if err := installGit(); err != nil {
				fmt.Println("Chưa cài được Git:", err)
				fmt.Println("Có thể cài sau tại https://git-scm.com/downloads/win")
			}
		}
		_ = updateConfig(func(c *Config) { c.GitAsked = true })
	}
	if in, ok := loggedIn(); ok && !in {
		fmt.Println("\nBạn chưa đăng nhập Claude. Trình duyệt sẽ mở ra để đăng nhập.")
		if !confirm("Đăng nhập ngay?") {
			return fmt.Errorf("cần đăng nhập Claude trước khi giao việc")
		}
		_ = claudeForeground("", "auth", "login")
		if in, ok := loggedIn(); ok && !in {
			return fmt.Errorf("chưa đăng nhập được. Thử lại, hoặc nhờ người quản lý tài khoản Claude của công ty")
		}
	}
	return updateConfig(func(c *Config) { c.Ready = true })
}
