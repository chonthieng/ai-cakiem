package main

import (
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"time"
)

func say(err error) {
	if err != nil {
		fmt.Println("\n" + paint("31", capital(err.Error())))
		pause()
	}
}

func capital(s string) string {
	r := []rune(s)
	if len(r) > 0 {
		r[0] = []rune(strings.ToUpper(string(r[0])))[0]
	}
	return string(r)
}

func mainMenu() {
	cleanOld()
	if !loadConfig().Ready {
		clearScreen()
		fmt.Println(bold("Chào bạn. cakiem kiểm tra máy trước khi bắt đầu…"))
		say(ensureReady())
	}
	for {
		head := bold("cakiem") + " " + version + "\nGiao việc cho Claude làm nền. Đóng cửa sổ này việc vẫn chạy."
		if vs, err := views(); err == nil {
			n := map[Status]int{}
			for _, v := range vs {
				n[v.Status]++
			}
			head += fmt.Sprintf("\n%d việc đang làm · %d việc cần bạn trả lời", n[Working], n[Need])
		}
		up := "Cập nhật"
		if v := updateNotice(); v != "" {
			head += "\n" + paint("33", "Có bản mới "+v+". Chọn Cập nhật để cài.")
			up += " lên " + v
		}
		switch choose(head, []string{"Giao việc mới", "Xem việc đang chạy", "Điều khiển từ điện thoại", up, "Thoát"}) {
		case 0:
			newJobScreen()
		case 1:
			jobsScreen()
		case 2:
			phoneScreen()
		case 3:
			clearScreen()
			before := version
			err := doUpdate(false, false)
			say(err)
			if err == nil {
				pause()
				if out, _, e := capture(20*time.Second, "", installedExe(), "--version"); e == nil && isInstalled() && strings.TrimSpace(out) != "cakiem "+before {
					_ = foreground("", installedExe()) // mở lại bằng bản mới
					return
				}
			}
		default:
			return
		}
	}
}

// chooseFolder trả "" khi người dùng quay lại.
func chooseFolder(title string) string {
	for {
		var dirs, items []string
		for _, d := range loadConfig().Recent {
			if st, err := os.Stat(d); err == nil && st.IsDir() {
				dirs = append(dirs, d)
				items = append(items, filepath.Base(d)+"  "+paint("2", d))
			}
		}
		n := choose(bold(title), append(items, "Chọn thư mục khác…", "Quay lại"))
		if n >= 0 && n < len(dirs) {
			return dirs[n]
		}
		if n != len(dirs) {
			return ""
		}
		d, err := pickFolder()
		if err != nil { // không mở được hộp chọn thư mục → gõ hoặc kéo thả
			d = strings.Trim(readText("\nKéo thư mục vào đây (hoặc gõ đường dẫn) rồi Enter: "), `"' `)
		}
		if d == "" {
			continue
		}
		if d, err = checkDir(d); err != nil {
			say(err)
			continue
		}
		return d
	}
}

func newJobScreen() {
	clearScreen()
	if err := ensureReady(); err != nil {
		say(err)
		return
	}
	dir := chooseFolder("Giao việc mới: làm ở thư mục nào?")
	if dir == "" {
		return
	}
	if err := checkFree(dir, ""); err != nil {
		var busy *BusyError
		if !errors.As(err, &busy) {
			say(err)
			return
		}
		if choose(capital(busy.Error())+".", []string{"Mở việc " + busy.Job.Name, "Quay lại"}) == 0 {
			jobScreen(busy.Job.Name)
		}
		return
	}
	clearScreen()
	fmt.Println(bold("Giao việc mới"))
	fmt.Println("Thư mục:", dir)
	fmt.Println("\nViết việc cần làm bằng câu bình thường rồi Enter. Để trống rồi Enter là quay lại.")
	fmt.Println("Claude sửa file ngay trong thư mục này. Cần để máy bật, không tắt máy.")
	task := readText("\nViệc cần làm: ")
	if task == "" {
		return
	}
	fmt.Println("\nĐang giao việc…")
	j, err := startJob("", dir, task, stdinTTY())
	if err != nil {
		say(err)
		return
	}
	fmt.Printf("\n%s Tên việc: %s\nBạn đóng cửa sổ này được. Máy sẽ báo khi xong hoặc khi Claude cần hỏi.\n", paint("32", "Đã giao."), bold(j.Name))
	pause()
}

func jobsScreen() {
	for {
		vs, err := views()
		if err != nil {
			say(err)
			return
		}
		if len(vs) == 0 {
			clearScreen()
			fmt.Println("Chưa có việc nào. Chọn Giao việc mới để bắt đầu.")
			pause()
			return
		}
		var items []string
		for _, v := range vs {
			items = append(items, fmt.Sprintf("%s  %s  %s", statusText(v.Status), v.Name, paint("2", filepath.Base(v.Dir))))
		}
		n := choose(bold("Việc của bạn")+"\nChọn một việc để xem kết quả, nhắn thêm, trả lời, dừng hoặc xoá.", append(items, "Làm mới danh sách", "Quay lại"))
		switch {
		case n < 0 || n == len(vs)+1:
			return
		case n < len(vs):
			jobScreen(vs[n].Name)
		}
	}
}

func jobHeader(v JobView, lines int) string {
	s := fmt.Sprintf("%s  %s\nThư mục: %s\nViệc: %s", bold(v.Name), statusText(v.Status), v.Dir, firstLine(v.Task, 200))
	if v.Last.Text != "" {
		s += "\n\n" + bold(v.Last.Event) + ", " + v.Last.Time.Format("15:04 02/01") + ":\n" + wrap(v.Last.Text, lines)
	}
	return s
}

func jobScreen(name string) {
	for {
		v, err := view(name)
		if err != nil {
			say(err)
			return
		}
		type act struct {
			label string
			run   func() error
		}
		open := func() error { return attachJob(name) }
		var acts []act
		if v.Last.Text != "" {
			acts = append(acts, act{"Xem kết quả", func() error { showResult(v); pause(); return nil }})
		}
		stop := act{"Dừng việc này", func() error {
			if !confirm("Dừng việc này? File đã sửa vẫn giữ nguyên.") {
				return nil
			}
			return stopJob(name)
		}}
		switch {
		case v.Status == Need && v.busy():
			acts = append([]act{{"Mở ra trả lời Claude", open}}, append(acts, stop)...)
		case v.Status == Working:
			acts = append(acts, act{"Mở ra xem và nhắn thêm", open}, stop)
		default:
			acts = append(acts, act{map[bool]string{true: "Nhắn trả lời", false: "Nhắn thêm"}[v.Status == Need], func() error {
				t := readText("\nNhắn gì (để trống là quay lại): ")
				if t == "" {
					return nil
				}
				fmt.Println("Đang gửi…")
				return sendJob(name, t)
			}}, act{"Mở ra xem cả cuộc chat", open},
				act{"Xoá khỏi danh sách", func() error {
					if !confirm("Xoá việc này khỏi danh sách? File và lịch sử chat vẫn giữ nguyên.") {
						return nil
					}
					return removeJob(name)
				}})
		}
		var labels []string
		for _, a := range acts {
			labels = append(labels, a.label)
		}
		n := choose(jobHeader(v, 8), append(labels, "Làm mới", "Quay lại"))
		if n < 0 || n == len(acts)+1 {
			return
		}
		if n < len(acts) {
			fmt.Println()
			say(acts[n].run())
			if _, err := loadJob(name); err != nil {
				return
			}
		}
	}
}

func showResult(v JobView) {
	clearScreen()
	fmt.Println(jobHeader(v, 0))
}

func phoneScreen() {
	clearScreen()
	if err := ensureReady(); err != nil {
		say(err)
		return
	}
	dir := chooseFolder("Điều khiển từ điện thoại: cho phép làm ở thư mục nào?")
	if dir == "" {
		return
	}
	clearScreen()
	fmt.Println(bold("Điều khiển từ điện thoại"))
	fmt.Println("Thư mục:", dir)
	fmt.Println(`
1. Trên điện thoại, mở ứng dụng Claude, đăng nhập cùng tài khoản với máy này.
2. Vào mục Code, chọn máy này trong danh sách rồi nhắn như bình thường.
   Hoặc quét mã QR nếu cửa sổ này hiện mã.
3. Để nguyên cửa sổ này và để máy bật. Đóng cửa sổ là ngắt kết nối.

Muốn dừng: bấm Ctrl và C. Nếu Claude báo chưa được phép, nhờ người quản lý
tài khoản Claude của công ty bật Remote Control.`)
	pause()
	rememberDir(dir)
	if err := claudeForeground(dir, "remote-control"); err != nil {
		pause() // để người dùng đọc lời báo của Claude
	}
}
