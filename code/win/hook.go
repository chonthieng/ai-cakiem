package main

import (
	"encoding/json"
	"io"
	"os"
	"regexp"
	"strings"
	"time"
)

type hookInput struct {
	Event      string            `json:"hook_event_name"`
	SessionID  string            `json:"session_id"`
	Reason     string            `json:"reason"`
	Message    string            `json:"last_assistant_message"`
	Error      string            `json:"error"`
	ErrorMore  string            `json:"error_details"`
	Tool       string            `json:"tool_name"`
	ToolInput  json.RawMessage   `json:"tool_input"`
	Background []json.RawMessage `json:"background_tasks"`
}

// Tên sự kiện ghi vào log và file .last.
const (
	evDone    = "Xong"
	evWaitBG  = "Chờ lệnh nền"
	evFailed  = "Lỗi"
	evNeed    = "Cần bạn trả lời"
	evStopped = "Đã đóng"
)

var claudeErrors = map[string]string{
	"rate_limit":            "hết lượt dùng Claude, chờ một lúc rồi nhắn tiếp",
	"authentication_failed": "chưa đăng nhập Claude hoặc đăng nhập đã hết hạn",
	"billing_error":         "tài khoản Claude có vấn đề thanh toán",
	"server_error":          "máy chủ Claude đang lỗi, nhắn tiếp sau ít phút",
}

// runHook do Claude Code gọi. Không in gì, không trả lỗi: không được chặn Claude.
func runHook(name string, r io.Reader) {
	j, err := loadJob(name)
	if err != nil {
		return // việc đã bị xoá khỏi danh sách
	}
	var in hookInput
	b, _ := io.ReadAll(io.LimitReader(r, 16<<20))
	if json.Unmarshal(b, &in) != nil {
		return
	}
	l := Last{Time: time.Now()}
	switch in.Event {
	case "Stop":
		l.Event, l.Text = evDone, in.Message
		if len(in.Background) > 0 {
			l.Event = evWaitBG
		}
	case "StopFailure":
		l.Event, l.Text = evFailed, claudeErrors[in.Error]
		if l.Text == "" {
			l.Text = strings.TrimSpace(in.Error + " " + in.ErrorMore)
		}
	case "PermissionRequest":
		l.Event, l.Text = evNeed, askText(in)
	case "SessionEnd":
		logEvent(name, evStopped, in.Reason) // giữ .last: người dùng vẫn cần xem kết quả
		return
	default:
		return
	}
	if in.SessionID != "" && in.SessionID != j.SessionID { // /clear đổi mã phiên
		j.SessionID = in.SessionID
		if _, err := os.Stat(jobPath(name, ".json")); err == nil {
			_ = j.save()
		}
	}
	_ = writeJSON(jobPath(name, ".last.json"), l)
	logEvent(name, l.Event, l.Text)
	if l.Event != evWaitBG {
		_ = spawnSelf("_after", name, l.Event) // tự đẩy và thông báo mất vài giây: không giữ hook
	}
}

func askText(in hookInput) string {
	var t struct {
		Command   string `json:"command"`
		FilePath  string `json:"file_path"`
		URL       string `json:"url"`
		Questions []struct {
			Question string `json:"question"`
		} `json:"questions"`
	}
	_ = json.Unmarshal(in.ToolInput, &t)
	switch {
	case len(t.Questions) > 0:
		return "Claude hỏi: " + t.Questions[0].Question
	case t.Command != "":
		return "Claude xin chạy lệnh: " + t.Command
	case t.FilePath != "":
		return "Claude xin dùng file: " + t.FilePath
	case t.URL != "":
		return "Claude xin mở trang: " + t.URL
	}
	return "Claude xin dùng công cụ " + in.Tool
}

// runAfter chạy tách khỏi hook: đẩy lên GitHub nếu dự án đã bật, rồi thông báo.
func runAfter(name, event string) {
	j, err := loadJob(name)
	if err != nil {
		return
	}
	text := firstLine(loadLast(name).Text, 180)
	if event == evDone && autoPushOn(j.Dir) {
		if code, msg := pushLocked(j.Dir, name); msg != "" {
			logEvent(name, pushLabel(code), msg)
			if code != 0 {
				text = cut(text, 90) + " (chưa đẩy lên GitHub: " + cut(msg, 80) + ")"
			}
		}
	}
	if event == evDone {
		if v, err := view(name); err == nil && v.Status == Need { // xong lượt nhưng Claude hỏi lại bằng câu thường
			event = evNeed
		}
	}
	title := map[string]string{evDone: "Xong: ", evFailed: "Bị lỗi: ", evNeed: "Cần bạn trả lời: "}[event]
	if title == "" {
		return
	}
	if err := toast(title+name, text, "cakiem:open/"+name); err != nil {
		logEvent(name, "Không hiện được thông báo", err.Error())
	}
}

var openRE = regexp.MustCompile(`^cakiem:(?://)?open/([a-z0-9-]+)/?$`)

// openTarget: trang web nào cũng gọi được cakiem:… nên chỉ nhận tên việc, và chỉ để mở màn hình xem.
func openTarget(url string) string {
	if m := openRE.FindStringSubmatch(url); m != nil && validName(m[1]) {
		return m[1]
	}
	return ""
}
