package main

import (
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strconv"
	"strings"
)

const helpText = `cakiem: giao việc cho Claude làm nền trên Windows

  cakiem                          mở menu (không cần nhớ lệnh nào)
  cakiem "<việc cần làm>"         giao việc ở thư mục đang đứng, tên tự đặt
  cakiem <tên> "<việc cần làm>"   giao việc và đặt tên (a-z 0-9 -)

XEM VÀ ĐIỀU KHIỂN
  cakiem ls                       mọi việc và trạng thái (= status)
  cakiem v <tên>                  xem kết quả (= view)
  cakiem a <tên>                  mở việc ra xem, trả lời; bấm Ctrl+Z để rời, việc vẫn chạy (= attach)
  cakiem s <tên> "<tin>"          nhắn thêm khi việc đang rảnh (= send)
  cakiem c <tên> ["<tin>"]        chạy tiếp việc đã dừng (= continue)
  cakiem k <tên>                  dừng (= stop, kill)
  cakiem clear <tên>… | --all     bỏ việc không còn chạy khỏi danh sách; file và lịch sử chat giữ nguyên
  cakiem log [N]                  N sự kiện gần nhất (mặc định 20)

ĐẨY LÊN GITHUB (mặc định tắt, không bao giờ force)
  cakiem push [thư mục]           đẩy ngay (thoát 0 xong, 3 hoãn, 2 cần người)
  cakiem push on | off            bật / tắt tự đẩy khi việc xong, riêng cho dự án đang đứng

PHIÊN BẢN
  cakiem --version                số phiên bản (= -V, version)
  cakiem update [--check|--yes]   lên bản mới nhất (= upgrade); --check chỉ xem, --yes (-y) không hỏi

TRẠNG THÁI
  Cần bạn trả lời · Đang làm · Lỗi · Xong · Đã dừng

Mỗi thư mục chỉ một việc chạy một lúc. Máy tắt hoặc ngủ thì việc dừng theo.
`

var commands = map[string]string{
	"ls": "ls", "status": "ls", "v": "v", "view": "v", "show": "v", "a": "a", "attach": "a", "s": "s", "send": "s",
	"c": "c", "continue": "c", "k": "k", "kill": "k", "stop": "k", "clear": "clear", "log": "log", "push": "push",
	"update": "update", "upgrade": "update", "version": "version", "--version": "version", "-V": "version",
	"help": "help", "--help": "help", "-h": "help", "yes": "reply", "no": "reply", "r": "reply", "reply": "reply",
	"guard": "none", "watch": "none", "e": "none", "edit": "none",
}

func isCommand(s string) bool { return commands[s] != "" }

type exitCode int

func (e exitCode) Error() string { return "exit " + strconv.Itoa(int(e)) }

func bad(usage string) error { return errors.New("sai cú pháp. Đúng là: cakiem " + usage) }

func runCLI(args []string) error {
	cmd, rest := commands[args[0]], args[1:]
	one := func(usage string) error { // lệnh cần đúng một tên việc
		if len(rest) != 1 {
			return bad(args[0] + " " + usage)
		}
		return nil
	}
	switch cmd {
	case "help":
		fmt.Print(helpText)
		return nil
	case "version":
		fmt.Println("cakiem " + version)
		return nil
	case "ls":
		return cmdList(rest)
	case "v":
		if len(rest) == 2 { // bản Linux nhận thêm số dòng
			if _, err := strconv.Atoi(rest[1]); err == nil {
				rest = rest[:1]
			}
		}
		if err := one("<tên>"); err != nil {
			return err
		}
		v, err := view(rest[0])
		if err != nil {
			return err
		}
		fmt.Println(jobHeader(v, 0))
		if v.Status == Need && !v.busy() {
			fmt.Printf("\nTrả lời: cakiem s %s \"<tin>\"\n", v.Name)
		} else if v.Status == Need {
			fmt.Printf("\nMở ra trả lời: cakiem a %s\n", v.Name)
		} else if v.Status == Working {
			fmt.Printf("\nXem trực tiếp: cakiem a %s\n", v.Name)
		}
		return nil
	case "a":
		if err := one("<tên>"); err != nil {
			return err
		}
		if !interactive() {
			return errors.New("lệnh này cần chạy trong cửa sổ lệnh")
		}
		return attachJob(rest[0])
	case "reply":
		if len(rest) < 1 {
			return bad("a <tên>")
		}
		return fmt.Errorf("bản Windows không trả lời từ ngoài được. Mở việc ra rồi chọn: cakiem a %s", rest[0])
	case "s", "c":
		if cmd == "c" && len(rest) == 1 {
			rest = append(rest, "Tiếp tục việc đang làm dở.")
		}
		if len(rest) != 2 {
			return bad(args[0] + ` <tên> "<tin>"`)
		}
		if err := sendJob(rest[0], rest[1]); err != nil {
			return err
		}
		fmt.Printf("Đã nhắn vào '%s'\n", rest[0])
		return nil
	case "k":
		if err := one("<tên>"); err != nil {
			return err
		}
		if err := stopJob(rest[0]); err != nil {
			return err
		}
		fmt.Printf("Đã dừng '%s'. Chạy tiếp: cakiem c %s\n", rest[0], rest[0])
		return nil
	case "clear":
		return cmdClear(rest)
	case "log":
		n := 20
		if len(rest) > 0 {
			var err error
			if n, err = strconv.Atoi(rest[0]); err != nil || n < 1 || len(rest) > 1 {
				return bad("log [số dòng]")
			}
		}
		b, _ := os.ReadFile(filepath.Join(home(), "events.log"))
		lines := strings.Split(strings.TrimSpace(string(b)), "\n")
		fmt.Println(strings.Join(lines[max(0, len(lines)-n):], "\n"))
		return nil
	case "push":
		return cmdPush(rest)
	case "update":
		var check, yes bool
		for _, a := range rest {
			switch a {
			case "--check":
				check = true
			case "--yes", "-y":
				yes = true
			default:
				return bad("update [--check | --yes]")
			}
		}
		if check && yes {
			return bad("update [--check | --yes]")
		}
		return doUpdate(check, yes)
	case "none":
		return fmt.Errorf("bản Windows chưa có lệnh '%s'. Xem: cakiem --help", args[0])
	}
	return cmdStart(args)
}

func cmdStart(args []string) error {
	name, task := "", args[0]
	switch {
	case len(args) == 2 && validName(args[0]):
		name, task = args[0], args[1]
	case strings.HasPrefix(args[0], "-") && !strings.Contains(args[0], " "):
		return fmt.Errorf("bản Windows không có cờ '%s'. Xem: cakiem --help", args[0])
	case len(args) > 1:
		return errors.New(`việc cần làm phải nằm trong nháy kép: cakiem "sửa lỗi trang chủ"`)
	case !strings.ContainsAny(task, " \t\n") && !strings.HasPrefix(task, "/") && !strings.HasPrefix(task, "@"):
		return fmt.Errorf("không có lệnh '%s'. Xem: cakiem --help", task)
	}
	dir, err := os.Getwd()
	if err != nil {
		return err
	}
	j, err := startJob(name, dir, task, interactive())
	if err != nil {
		return err
	}
	fmt.Printf("Đã giao '%s' ở %s\nXem: cakiem v %s · mở ra: cakiem a %s\n", j.Name, j.Dir, j.Name, j.Name)
	return nil
}

func cmdList(rest []string) error {
	var only string
	for _, a := range rest {
		if a != "-a" && a != "--all" {
			only = a
		}
	}
	if len(rest) > 1 {
		return bad("ls [<tên>]")
	}
	vs, err := views()
	if only != "" {
		var v JobView
		v, err = view(only)
		vs = []JobView{v}
	}
	if err != nil {
		return err
	}
	if len(vs) == 0 {
		fmt.Println(`Chưa có việc nào. Giao việc: cakiem "<việc cần làm>"`)
	}
	for _, v := range vs {
		fmt.Printf("%s  %s  %s\n    %s\n", bold(v.Name), statusText(v.Status), v.Dir, firstLine(v.Task, 100))
		if v.Last.Text != "" {
			fmt.Printf("    %s: %s\n", v.Last.Event, firstLine(v.Last.Text, 100))
		}
	}
	if interactive() {
		if n := updateNotice(); n != "" {
			fmt.Printf("\nCó bản mới: %s → %s. Cập nhật: cakiem update\n", version, n)
		}
	}
	return nil
}

func cmdClear(rest []string) error {
	if len(rest) == 0 {
		return bad("clear <tên>… | --all")
	}
	if len(rest) == 1 && rest[0] == "--all" {
		vs, err := views()
		if err != nil {
			return err
		}
		rest = nil
		for _, v := range vs {
			if !v.busy() {
				rest = append(rest, v.Name)
			}
		}
		if len(rest) == 0 {
			fmt.Println("Không có việc nào để xoá")
			return nil
		}
		fmt.Println("Sẽ bỏ khỏi danh sách:", strings.Join(rest, ", "))
		if !confirm("Xoá?") {
			return nil
		}
	}
	var errs []error
	for _, n := range rest {
		if err := removeJob(n); err != nil {
			errs = append(errs, err)
			continue
		}
		fmt.Printf("Đã bỏ '%s' khỏi danh sách\n", n)
	}
	return errors.Join(errs...)
}

func cmdPush(rest []string) error {
	if len(rest) > 1 {
		return bad("push [thư mục | on | off]")
	}
	dir, err := os.Getwd()
	if err != nil {
		return err
	}
	if len(rest) == 1 {
		if rest[0] == "on" || rest[0] == "off" {
			if out, _, err := git(dir, "rev-parse", "--is-inside-work-tree"); err != nil || strings.TrimSpace(out) != "true" {
				return errors.New("thư mục này không dùng Git")
			}
			if err := setAutoPush(dir, rest[0] == "on"); err != nil {
				return err
			}
			fmt.Printf("Tự đẩy khi việc xong ở %s: %s\n", gitRoot(dir), map[string]string{"on": "BẬT", "off": "TẮT"}[rest[0]])
			return nil
		}
		dir = rest[0]
	}
	code, msg := pushLocked(dir, "")
	if msg == "" {
		msg = "không có gì để đẩy"
	}
	fmt.Println(capital(msg))
	if code != 0 {
		return exitCode(code)
	}
	return nil
}
