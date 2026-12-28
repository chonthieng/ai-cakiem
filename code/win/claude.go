package main

// Mọi lời gọi Claude Code nằm trong file này: `claude --bg` còn là research preview, lệnh và JSON có thể đổi.

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"time"
)

// Bản đã thử đủ các lời gọi dưới đây. Thấp hơn thì đề nghị cập nhật.
const minClaude = "2.1.358"

var (
	errNoClaude  = errors.New("máy chưa có Claude Code. Mở cakiem (không kèm gì) để được cài giúp")
	errUntrusted = errors.New("chưa giao được: thư mục này chưa được bạn cho phép dùng với Claude")
)

func claudeBin() (string, error) {
	if b := os.Getenv("CCT_CLAUDE"); b != "" {
		return b, nil
	}
	// Vừa cài xong thì PATH của cửa sổ này chưa có claude → xem chỗ cài chuẩn trước.
	if h, err := os.UserHomeDir(); err == nil {
		p := filepath.Join(h, ".local", "bin", "claude"+exeSuffix)
		if st, err := os.Stat(p); err == nil && !st.IsDir() {
			return p, nil
		}
	}
	p, err := exec.LookPath("claude")
	if err != nil {
		return "", errNoClaude
	}
	// Bản cài bằng npm là file .cmd: cmd.exe làm hỏng nội dung có & % " nên phải tìm .exe thật.
	if runtime.GOOS == "windows" && !strings.EqualFold(filepath.Ext(p), ".exe") {
		pkg := filepath.Join(filepath.Dir(p), "node_modules", "@anthropic-ai")
		for _, pat := range []string{`claude-code\bin\claude.exe`, `claude-code\claude.exe`, `claude-code-win32-*\claude.exe`,
			`claude-code\node_modules\@anthropic-ai\claude-code-win32-*\claude.exe`} {
			if m, _ := filepath.Glob(filepath.Join(pkg, pat)); len(m) > 0 {
				return m[0], nil
			}
		}
		return "", errNoClaude
	}
	return p, nil
}

// capture chạy ngầm và lấy chữ in ra. Claude có thể để tiến trình nền giữ ống ra → WaitDelay cắt sau 2 giây.
func capture(timeout time.Duration, dir, bin string, args ...string) (stdout, stderr string, err error) {
	ctx, cancel := context.WithTimeout(context.Background(), timeout)
	defer cancel()
	cmd := exec.CommandContext(ctx, bin, args...)
	var o, e strings.Builder
	cmd.Dir, cmd.Stdout, cmd.Stderr, cmd.WaitDelay = dir, &o, &e, 2*time.Second
	hideWindow(cmd)
	err = cmd.Run()
	if errors.Is(err, exec.ErrWaitDelay) {
		err = nil
	}
	if ctx.Err() != nil {
		err = fmt.Errorf("quá %s chưa xong", timeout)
	}
	return ansiRE.ReplaceAllString(o.String(), ""), ansiRE.ReplaceAllString(e.String(), ""), err
}

// foreground nhường cả cửa sổ cho chương trình con. Ctrl-C lúc đó là của nó, không được tắt cakiem.
func foreground(dir, bin string, args ...string) error {
	ch := make(chan os.Signal, 1)
	signal.Notify(ch, os.Interrupt)
	defer signal.Stop(ch)
	cmd := exec.Command(bin, args...)
	cmd.Dir, cmd.Stdin, cmd.Stdout, cmd.Stderr = dir, os.Stdin, os.Stdout, os.Stderr
	err := cmd.Run()
	enableVT() // chương trình con có thể đã đổi chế độ cửa sổ
	return err
}

var ansiRE = regexp.MustCompile(`\x1b(?:\[[0-9;?]*[ -/]*[@-~]|[@-Z\\^_78]|\][^\x07]*\x07)`)

func claude(timeout time.Duration, dir string, args ...string) (string, string, error) {
	bin, err := claudeBin()
	if err != nil {
		return "", "", err
	}
	return capture(timeout, dir, bin, args...)
}

func claudeForeground(dir string, args ...string) error {
	bin, err := claudeBin()
	if err != nil {
		return err
	}
	return foreground(dir, bin, args...)
}

type Agent struct {
	PID       int    `json:"pid"`
	ID        string `json:"id"`
	SessionID string `json:"sessionId"`
	Name      string `json:"name"`
	Cwd       string `json:"cwd"`
	State     string `json:"state"`
	Status    string `json:"status"`
	StartedAt int64  `json:"startedAt"`
}

func agents() ([]Agent, error) {
	out, stderr, err := claude(30*time.Second, "", "agents", "--json", "--all")
	if err != nil {
		if errors.Is(err, errNoClaude) {
			return nil, err
		}
		return nil, fmt.Errorf("không hỏi được Claude Code về các việc đang chạy: %s", why(stderr, err))
	}
	var a []Agent
	if err := json.Unmarshal([]byte(out), &a); err != nil {
		return nil, errors.New("Claude Code trả lời theo dạng cakiem chưa biết. Thử cập nhật cakiem")
	}
	return a, nil
}

func why(stderr string, err error) string {
	if l := firstLine(stderr, 300); l != "" {
		return l
	}
	return err.Error()
}

func findAgent(list []Agent, j *Job) *Agent {
	for i := range list {
		if (j.ID != "" && list[i].ID == j.ID) || (j.SessionID != "" && list[i].SessionID == j.SessionID) {
			return &list[i]
		}
	}
	return nil
}

type Status int

const (
	Need Status = iota // thứ tự này cũng là thứ tự hiện trong danh sách
	Working
	Failed
	Done
	Stopped
	Unknown
)

func (s Status) String() string {
	return [...]string{"Cần bạn trả lời", "Đang làm", "Lỗi", "Xong", "Đã dừng", "Không rõ"}[s]
}

func statusOf(a *Agent) Status {
	if a == nil {
		return Stopped
	}
	switch a.State {
	case "blocked":
		return Need
	case "working":
		if a.Status == "waiting" {
			return Need
		}
		return Working
	case "done":
		return Done
	case "failed":
		return Failed
	case "stopped":
		return Stopped
	}
	return Unknown
}

var bgRE = regexp.MustCompile(`(?m)^backgrounded\s+\S+\s+([0-9A-Za-z]+)`)

// background chạy `claude --bg …` và trả về mã phiên.
func background(dir string, args ...string) (string, error) {
	out, stderr, err := claude(90*time.Second, dir, append([]string{"--bg"}, args...)...)
	if strings.Contains(out+stderr, "Workspace not trusted") {
		return "", errUntrusted
	}
	if err != nil {
		if errors.Is(err, errNoClaude) {
			return "", err
		}
		return "", fmt.Errorf("Claude Code báo lỗi: %s", why(stderr+"\n"+out, err))
	}
	m := bgRE.FindStringSubmatch(out)
	if m == nil {
		return "", fmt.Errorf("Claude Code không trả mã phiên: %s", why(out+"\n"+stderr, errors.New("không in gì")))
	}
	return m[1], nil
}

// claudeSettings: hook gọi thẳng .exe (không qua shell), và ghi ngay trong thư mục thay vì bản sao ẩn.
func claudeSettings(exe, name string) map[string]any {
	h := []any{map[string]any{"hooks": []any{map[string]any{
		"type": "command", "command": exe, "args": []string{"_hook", name}, "timeout": 30,
	}}}}
	return map[string]any{
		"worktree": map[string]any{"bgIsolation": "none"},
		"hooks":    map[string]any{"Stop": h, "StopFailure": h, "PermissionRequest": h, "SessionEnd": h},
	}
}

func claudeVersion() string {
	out, _, err := claude(30*time.Second, "", "--version")
	if err != nil {
		return ""
	}
	return regexp.MustCompile(`\d+(\.\d+)+`).FindString(out)
}

// loggedIn: ok = false khi không đọc được câu trả lời.
func loggedIn() (in, ok bool) {
	out, _, _ := claude(30*time.Second, "", "auth", "status") // chưa đăng nhập thì thoát khác 0 nhưng vẫn in JSON
	var s struct {
		LoggedIn *bool `json:"loggedIn"`
	}
	if json.Unmarshal([]byte(out), &s) != nil || s.LoggedIn == nil {
		return false, false
	}
	return *s.LoggedIn, true
}
