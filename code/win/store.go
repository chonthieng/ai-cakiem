package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"
)

// Job là một việc đã giao. Trạng thái không lưu ở đây: luôn hỏi Claude Code (statusOf).
type Job struct {
	Name      string    `json:"name"`
	ID        string    `json:"id"`        // mã ngắn dùng với claude attach / stop / rm
	SessionID string    `json:"sessionId"` // mã đầy đủ dùng với --resume
	Dir       string    `json:"dir"`
	Task      string    `json:"task"`
	Created   time.Time `json:"created"`
}

// Last là sự kiện gần nhất do hook ghi, để riêng nên hook và menu không ghi đè nhau.
type Last struct {
	Time  time.Time `json:"time"`
	Event string    `json:"event"`
	Text  string    `json:"text"`
}

type Config struct {
	Recent   []string `json:"recent"`
	AutoPush []string `json:"autoPush"` // git root đã bật tự đẩy
	Ready    bool     `json:"ready"`    // đã kiểm đủ Claude Code, Git, đăng nhập
	GitAsked bool     `json:"gitAsked"`
}

// home là nơi cakiem giữ sổ việc (không phải nơi cài).
func home() string {
	if h := os.Getenv("CCT_HOME"); h != "" {
		return h
	}
	return filepath.Join(localData(), "cakiem")
}

// Tiền tố job- để tên việc không trùng tên cấm của Windows (con, nul, aux…).
func jobPath(name, ext string) string { return filepath.Join(home(), "jobs", "job-"+name+ext) }

func writeJSON(path string, v any) error {
	b, err := json.MarshalIndent(v, "", "  ")
	if err != nil {
		return err
	}
	if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
		return err
	}
	f, err := os.CreateTemp(filepath.Dir(path), ".tmp-*")
	if err != nil {
		return err
	}
	_, err = f.Write(b)
	if e := f.Close(); err == nil {
		err = e
	}
	if err == nil {
		err = os.Rename(f.Name(), path)
	}
	if err != nil {
		os.Remove(f.Name())
	}
	return err
}

func readJSON(path string, v any) error {
	b, err := os.ReadFile(path)
	if err != nil {
		return err
	}
	return json.Unmarshal(b, v)
}

func (j *Job) save() error { return writeJSON(jobPath(j.Name, ".json"), j) }

func loadJob(name string) (*Job, error) {
	if !validName(name) {
		return nil, fmt.Errorf("tên việc không đúng: %q", name)
	}
	j := &Job{}
	if err := readJSON(jobPath(name, ".json"), j); err != nil {
		if errors.Is(err, os.ErrNotExist) {
			return nil, fmt.Errorf("không có việc nào tên '%s'. Xem danh sách: cakiem ls", name)
		}
		return nil, fmt.Errorf("không đọc được việc '%s': %w", name, err)
	}
	return j, nil
}

func loadJobs() []*Job {
	files, _ := filepath.Glob(jobPath("*", ".json"))
	var out []*Job
	for _, f := range files {
		if strings.HasSuffix(f, ".settings.json") || strings.HasSuffix(f, ".last.json") {
			continue
		}
		j := &Job{}
		if readJSON(f, j) == nil && validName(j.Name) {
			out = append(out, j)
		}
	}
	sort.Slice(out, func(a, b int) bool { return out[a].Created.After(out[b].Created) })
	return out
}

func forget(name string) {
	for _, ext := range []string{".json", ".settings.json", ".last.json"} {
		os.Remove(jobPath(name, ext))
	}
}

func loadLast(name string) Last {
	var l Last
	_ = readJSON(jobPath(name, ".last.json"), &l)
	return l
}

func loadConfig() Config {
	var c Config
	_ = readJSON(filepath.Join(home(), "config.json"), &c)
	return c
}

func updateConfig(f func(*Config)) error {
	c := loadConfig()
	f(&c)
	return writeJSON(filepath.Join(home(), "config.json"), c)
}

func rememberDir(dir string) {
	_ = updateConfig(func(c *Config) {
		r := []string{dir}
		for _, d := range c.Recent {
			if !samePath(d, dir) && len(r) < 8 {
				r = append(r, d)
			}
		}
		c.Recent = r
	})
}

func logEvent(name, event, text string) {
	path := filepath.Join(home(), "events.log")
	if st, err := os.Stat(path); err == nil && st.Size() > 1<<20 {
		_ = os.Rename(path, path+".1") // chỉ giữ thêm một bản cũ
	}
	if os.MkdirAll(home(), 0o700) != nil {
		return
	}
	f, err := os.OpenFile(path, os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0o600)
	if err != nil {
		return
	}
	defer f.Close()
	fmt.Fprintf(f, "%s  %s  %s  %s\n", time.Now().Format("2006-01-02 15:04:05"), event, name, firstLine(text, 200))
}

func firstLine(s string, max int) string {
	for _, l := range strings.Split(s, "\n") {
		if l = strings.TrimSpace(clean(l)); l != "" {
			return cut(l, max)
		}
	}
	return ""
}

func cut(s string, max int) string {
	r := []rune(s)
	if len(r) <= max {
		return s
	}
	if max < 1 {
		return ""
	}
	return string(r[:max-1]) + "…"
}

// clean bỏ ký tự điều khiển: chữ do Claude viết không được đổi màn hình của người dùng.
func clean(s string) string {
	return strings.Map(func(r rune) rune {
		if r == '\n' {
			return r
		}
		if r == '\t' {
			return ' '
		}
		if r < 0x20 || (r >= 0x7f && r < 0xa0) {
			return -1
		}
		return r
	}, s)
}
