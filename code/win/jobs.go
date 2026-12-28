package main

import (
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"runtime"
	"sort"
	"strings"
	"time"
	"unicode/utf16"
)

type JobView struct {
	*Job
	Agent  *Agent
	Status Status
	Last   Last
}

// busy: đang giữa lượt hoặc đứng ở hộp hỏi. Claude hỏi lại bằng câu thường thì trạng thái là "Cần bạn trả lời"
// nhưng phiên đang rảnh: nhắn được, xoá được, không giữ thư mục.
func (v JobView) busy() bool {
	return v.Status == Working || v.Status == Need && v.Agent.PID != 0 && v.Agent.Status != "idle"
}

func viewOf(j *Job, list []Agent) JobView {
	a := findAgent(list, j)
	v := JobView{Job: j, Agent: a, Status: statusOf(a), Last: loadLast(j.Name)}
	if v.Last.Event == evNeed && v.Status != Need { // đã trả lời xong
		v.Last = Last{}
	}
	return v
}

func views() ([]JobView, error) {
	jobs := loadJobs()
	if len(jobs) == 0 {
		return nil, nil
	}
	list, err := agents()
	if err != nil {
		return nil, err
	}
	out := make([]JobView, 0, len(jobs))
	for _, j := range jobs {
		out = append(out, viewOf(j, list))
	}
	sort.SliceStable(out, func(a, b int) bool { return out[a].Status < out[b].Status })
	return out, nil
}

func view(name string) (JobView, error) {
	j, err := loadJob(name)
	if err != nil {
		return JobView{}, err
	}
	list, err := agents()
	if err != nil {
		return JobView{}, err
	}
	return viewOf(j, list), nil
}

func foldPath(p string) string {
	if r, err := filepath.EvalSymlinks(p); err == nil {
		p = r
	}
	p = filepath.Clean(p)
	if runtime.GOOS == "windows" {
		p = strings.ToLower(p)
	}
	return p
}

func samePath(a, b string) bool { return foldPath(a) == foldPath(b) }

func inside(child, parent string) bool {
	c, p := foldPath(child), foldPath(parent)
	return c == p || strings.HasPrefix(c, strings.TrimSuffix(p, string(filepath.Separator))+string(filepath.Separator))
}

func gitRoot(dir string) string {
	if out, _, err := git(dir, "rev-parse", "--show-toplevel"); err == nil {
		if r := strings.TrimSpace(out); r != "" {
			return filepath.FromSlash(r)
		}
	}
	return dir
}

type BusyError struct{ Job JobView }

func (e *BusyError) Error() string {
	return fmt.Sprintf("thư mục này đang có việc '%s' (%s). Mỗi thư mục chỉ một việc một lúc: nhắn vào việc đó, hoặc chờ xong",
		e.Job.Name, strings.ToLower(e.Job.Status.String()))
}

// checkFree: bản sao ẩn đã tắt (bgIsolation none) nên hai việc cùng thư mục sẽ giẫm lên file của nhau.
func checkFree(dir, except string) error {
	all, err := views()
	if err != nil {
		return err
	}
	var root string
	for _, v := range all {
		if v.Name == except || !v.busy() {
			continue
		}
		if root == "" {
			root = gitRoot(dir)
		}
		other := gitRoot(v.Dir)
		if inside(root, other) || inside(other, root) {
			return &BusyError{v}
		}
	}
	return nil
}

func checkDir(dir string) (string, error) {
	dir, err := filepath.Abs(dir)
	if err != nil {
		return "", err
	}
	if st, err := os.Stat(dir); err != nil || !st.IsDir() {
		return "", fmt.Errorf("không có thư mục %s", dir)
	}
	h, _ := os.UserHomeDir()
	if filepath.Dir(dir) == dir || (h != "" && samePath(dir, h)) {
		return "", errors.New("thư mục này chứa mọi thứ của máy, Claude có thể sửa nhầm. Hãy chọn đúng thư mục của công việc")
	}
	return dir, nil
}

func checkText(s string) (string, error) {
	s = strings.TrimSpace(strings.ReplaceAll(s, "\x00", ""))
	if s == "" {
		return "", errors.New("chưa có nội dung")
	}
	if len(utf16.Encode([]rune(s))) > 28000 { // Windows giới hạn cả dòng lệnh 32767 ký tự
		return "", errors.New("nội dung quá dài. Lưu vào một file trong thư mục rồi giao: đọc file đó và làm theo")
	}
	return s, nil
}

// startJob giao việc mới. canAsk = được phép hiện hộp hỏi tin thư mục của Claude ở cửa sổ này.
func startJob(name, dir, task string, canAsk bool) (*Job, error) {
	task, err := checkText(task)
	if err != nil {
		return nil, err
	}
	if dir, err = checkDir(dir); err != nil {
		return nil, err
	}
	release, ok := lockFile(filepath.Join(home(), "start.lock"))
	if !ok {
		return nil, errors.New("một cửa sổ cakiem khác đang giao việc. Chờ vài giây rồi thử lại")
	}
	defer release()
	if err := checkFree(dir, ""); err != nil {
		return nil, err
	}
	if name == "" {
		name = autoName(task)
	} else if _, err := os.Stat(jobPath(name, ".json")); err == nil {
		return nil, fmt.Errorf("đã có việc tên '%s'. Đặt tên khác, hoặc xoá việc cũ: cakiem clear %s", name, name)
	}

	j := &Job{Name: name, Dir: dir, Task: task, Created: time.Now()}
	set := jobPath(name, ".settings.json")
	if err := writeJSON(set, claudeSettings(hookExe(), name)); err != nil {
		return nil, err
	}
	if err := j.save(); err != nil { // trước khi chạy: hook có thể báo về rất sớm
		return nil, err
	}
	args := []string{"--name", name, "--permission-mode", "acceptEdits", "--settings", set, "--", task}
	id, err := background(dir, args...)
	if errors.Is(err, errUntrusted) && canAsk {
		id, err = startAsking(name, dir, args)
	}
	if err != nil {
		forget(name)
		return nil, err
	}
	j.ID = id
	if list, e := agents(); e == nil {
		if a := findAgent(list, j); a != nil {
			j.SessionID = a.SessionID
		}
	}
	if err := j.save(); err != nil {
		return nil, fmt.Errorf("việc đã chạy (mã %s) nhưng không ghi được vào danh sách: %w", id, err)
	}
	rememberDir(dir)
	logEvent(name, "Đã giao", task)
	return j, nil
}

// startAsking chạy lại với cửa sổ thật để Claude tự hỏi người dùng có tin thư mục không. cakiem không trả lời thay.
func startAsking(name, dir string, args []string) (string, error) {
	fmt.Printf("\nClaude sắp hỏi bạn có tin thư mục này không:\n  %s\n", dir)
	fmt.Println("Nếu đúng là thư mục của bạn: bấm mũi tên xuống để chọn \"Yes, I trust this folder\" rồi Enter.")
	fmt.Println()
	since := time.Now().Add(-2 * time.Second).UnixMilli()
	_ = claudeForeground(dir, append([]string{"--bg"}, args...)...)
	list, err := agents()
	if err != nil {
		return "", err
	}
	for _, a := range list {
		if a.Name == name && a.StartedAt >= since {
			return a.ID, nil
		}
	}
	return "", errUntrusted
}

// stopAgent dừng phiên và đợi tiến trình của nó chết hẳn. Sổ của Claude bỏ pid sớm hơn khoảng một giây;
// resume trong lúc đó thì Claude vẫn coi phiên còn mở và tạo bản sao.
func stopAgent(v JobView) error {
	if v.Agent == nil || v.Agent.PID == 0 {
		return nil
	}
	if _, stderr, err := claude(30*time.Second, "", "stop", v.ID); err != nil {
		return errors.New(why(stderr, err))
	}
	for end := time.Now().Add(20 * time.Second); processAlive(v.Agent.PID); time.Sleep(100 * time.Millisecond) {
		if time.Now().After(end) {
			return errors.New("Claude chưa dừng hẳn. Thử lại sau ít giây")
		}
	}
	return nil
}

// sendJob nhắn thêm vào việc đang rảnh. Phải dừng phiên trước: resume một phiên còn mở thì Claude tạo bản sao.
func sendJob(name, text string) error {
	text, err := checkText(text)
	if err != nil {
		return err
	}
	release, ok := lockFile(filepath.Join(home(), "start.lock"))
	if !ok {
		return errors.New("một cửa sổ cakiem khác đang giao việc. Chờ vài giây rồi thử lại")
	}
	defer release()
	v, err := view(name)
	if err != nil {
		return err
	}
	if v.busy() {
		return fmt.Errorf("việc '%s' %s nên không nhắn từ ngoài được. Mở ra rồi gõ: cakiem a %s", name, strings.ToLower(v.Status.String()), name)
	}
	if err := checkFree(v.Dir, name); err != nil {
		return err
	}
	sid := v.SessionID
	if v.Agent != nil && v.Agent.SessionID != "" {
		sid = v.Agent.SessionID
	}
	if sid == "" {
		return fmt.Errorf("việc '%s' chưa có lịch sử để nói tiếp. Giao việc mới", name)
	}
	if err := stopAgent(v); err != nil {
		return fmt.Errorf("không nhắn được: %w", err)
	}
	id, err := background(v.Dir, "--resume", sid, "--", text)
	if err != nil {
		return err
	}
	if v.ID != "" && id != v.ID { // không được để bản sao chạy mà không ai thấy
		_, _, _ = claude(30*time.Second, "", "stop", id)
		_, _, _ = claude(30*time.Second, "", "rm", id)
		return fmt.Errorf("Claude mở một bản sao (%s) thay vì việc cũ, cakiem đã dừng bản sao đó. Mở việc ra để nhắn: cakiem a %s", id, name)
	}
	v.ID, v.SessionID = id, sid
	logEvent(name, "Nhắn thêm", text)
	return v.save()
}

func attachJob(name string) error {
	v, err := view(name)
	if err != nil {
		return err
	}
	if v.ID == "" {
		return fmt.Errorf("việc '%s' chưa có mã phiên", name)
	}
	if !v.busy() { // mở phiên đã dừng là chạy lại nó
		if err := checkFree(v.Dir, name); err != nil {
			return err
		}
	}
	// /exit cũng rời được nhưng rơi vào danh sách riêng của Claude, phải Esc thêm lần nữa
	fmt.Println("\nĐang mở. Xem hoặc trả lời xong thì bấm Ctrl và Z để quay lại: việc vẫn chạy tiếp.")
	time.Sleep(2 * time.Second)
	return claudeForeground(v.Dir, "attach", v.ID)
}

func stopJob(name string) error {
	v, err := view(name)
	if err != nil {
		return err
	}
	if v.Agent == nil || v.Agent.PID == 0 {
		return fmt.Errorf("việc '%s' không còn chạy (%s)", name, strings.ToLower(v.Status.String()))
	}
	if err := stopAgent(v); err != nil {
		return fmt.Errorf("không dừng được: %w", err)
	}
	logEvent(name, "Đã dừng", "dừng theo yêu cầu")
	return nil
}

// removeJob bỏ khỏi danh sách. File đã làm và lịch sử chat giữ nguyên.
func removeJob(name string) error {
	v, err := view(name)
	if err != nil {
		return err
	}
	if v.busy() {
		return fmt.Errorf("việc '%s' %s, chưa xoá được. Dừng trước: cakiem k %s", name, strings.ToLower(v.Status.String()), name)
	}
	if v.Agent != nil {
		if err := stopAgent(v); err != nil {
			return fmt.Errorf("không xoá được: %w", err)
		}
		if _, stderr, err := claude(30*time.Second, "", "rm", v.ID); err != nil {
			return fmt.Errorf("không xoá được: %s", why(stderr, err))
		}
	}
	forget(name)
	logEvent(name, "Đã xoá", "")
	return nil
}
