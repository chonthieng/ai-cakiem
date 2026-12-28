package main

// Cùng luật với push_branch trong code/cakiem.sh, trừ phần kiểm code trước khi đẩy. Không bao giờ force.

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"time"
)

const (
	pushOK    = 0
	pushHuman = 2 // cần người gỡ
	pushLater = 3 // hoãn
)

func pushLabel(code int) string {
	return map[int]string{pushOK: "Đã đẩy", pushHuman: "Chờ đẩy", pushLater: "Hoãn đẩy"}[code]
}

func git(dir string, args ...string) (string, string, error) {
	bin, err := exec.LookPath("git")
	if err != nil {
		return "", "", err
	}
	return capture(2*time.Minute, dir, bin, args...)
}

func initGitEnv() { // không để git dừng lại hỏi mật khẩu ở nơi không ai thấy
	os.Setenv("GIT_TERMINAL_PROMPT", "0")
	os.Setenv("GCM_INTERACTIVE", "never")
	os.Setenv("GIT_SSH_COMMAND", "ssh -o BatchMode=yes")
}

func autoPushOn(dir string) bool {
	if os.Getenv("CCT_PUSH") == "0" {
		return false
	}
	list := loadConfig().AutoPush
	if len(list) == 0 {
		return false
	}
	root := gitRoot(dir)
	for _, d := range list {
		if samePath(d, root) {
			return true
		}
	}
	return false
}

func setAutoPush(dir string, on bool) error {
	root := gitRoot(dir)
	return updateConfig(func(c *Config) {
		var keep []string
		for _, d := range c.AutoPush {
			if !samePath(d, root) {
				keep = append(keep, d)
			}
		}
		if on {
			keep = append(keep, root)
		}
		c.AutoPush = keep
	})
}

func pushLocked(dir, self string) (int, string) {
	if os.Getenv("CCT_PUSH") == "0" {
		return pushOK, "tắt (CCT_PUSH=0)"
	}
	for i := 0; i < 60; i++ {
		if release, ok := lockFile(filepath.Join(home(), "push.lock")); ok {
			defer release()
			return pushBranch(dir, self)
		}
		time.Sleep(time.Second)
	}
	return pushLater, "đang có lần đẩy khác chạy"
}

// pushBranch trả mã và lời báo; mã 0 kèm lời rỗng = không có gì để đẩy.
func pushBranch(dir, self string) (int, string) {
	initGitEnv()
	line := func(args ...string) string { o, _, _ := git(dir, args...); return strings.TrimSpace(o) }
	if _, err := exec.LookPath("git"); err != nil {
		return pushHuman, "máy chưa có Git"
	}
	if line("rev-parse", "--is-inside-work-tree") != "true" {
		return pushOK, "thư mục này không dùng Git"
	}
	up := line("rev-parse", "--abbrev-ref", "--symbolic-full-name", "@{u}")
	branch := line("branch", "--show-current")
	if up == "" || branch == "" {
		return pushOK, fmt.Sprintf("nhánh %s chưa nối với remote. Đặt một lần: git push -u origin <nhánh>", branch)
	}
	remote := line("config", "branch."+branch+".remote")
	target := line("config", "branch."+branch+".merge") // refs/heads/…
	if remote == "" || remote == "." || target == "" {
		return pushOK, "nhánh này không nối với remote"
	}
	gd := line("rev-parse", "--absolute-git-dir")
	for _, f := range []string{"rebase-merge", "rebase-apply", "MERGE_HEAD"} {
		if _, err := os.Stat(filepath.Join(gd, f)); err == nil {
			return pushHuman, "đang dở rebase hoặc merge. Làm xong rồi: cakiem push"
		}
	}
	var last string
	for try := 0; try < 2; try++ { // lần 2: remote vừa đổi giữa fetch và push
		if _, e, err := git(dir, "fetch", "--quiet", remote); err != nil {
			return pushHuman, "không lấy được thay đổi từ remote: " + why(e, err)
		}
		ahead, behind := line("rev-list", "--count", up+"..HEAD"), line("rev-list", "--count", "HEAD.."+up)
		if ahead == "" || behind == "" {
			return pushHuman, "không so được với remote"
		}
		if ahead == "0" {
			return pushOK, ""
		}
		if behind != "0" {
			busy, err := othersActive(dir, self)
			if err != nil {
				return pushLater, err.Error()
			}
			if busy != "" {
				return pushLater, "remote có thay đổi mới nhưng Claude khác còn chạy ở đây (" + busy + ")"
			}
			if dirty := line("status", "--porcelain", "--untracked-files=no"); dirty != "" {
				return pushLater, "remote có thay đổi mới nhưng còn file chưa commit. Commit rồi: cakiem push"
			}
			if _, e, err := git(dir, "rebase", "--quiet", up); err != nil {
				files := strings.Join(strings.Fields(line("diff", "--name-only", "--diff-filter=U")), " ")
				if _, ae, aerr := git(dir, "rebase", "--abort"); aerr != nil {
					return pushHuman, "xung đột với remote và không huỷ được rebase: " + why(ae, aerr)
				}
				if files == "" {
					files = why(e, err)
				}
				return pushHuman, "xung đột với remote (" + cut(files, 120) + "). Máy giữ nguyên như trước, cần gỡ tay"
			}
		}
		_, e, err := git(dir, "push", "--quiet", remote, "HEAD:"+target)
		if err == nil {
			return pushOK, ahead + " commit lên " + up
		}
		last = why(e, err)
	}
	return pushHuman, "remote từ chối: " + last
}

func othersActive(dir, self string) (string, error) {
	list, err := agents()
	if err != nil {
		return "", err
	}
	var me *Agent
	if j, err := loadJob(self); self != "" && err == nil {
		me = findAgent(list, j)
	}
	root, names := gitRoot(dir), ""
	for i := range list {
		a := &list[i]
		if a == me || a.PID == 0 || (a.Status != "busy" && a.Status != "waiting") || !inside(a.Cwd, root) {
			continue
		}
		n := a.Name
		if n == "" {
			n = a.ID
		}
		names += " " + n
	}
	return strings.TrimSpace(names), nil
}
