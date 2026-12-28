package main

import (
	"fmt"
	"os"
	"strings"
	"time"
	"unicode/utf8"

	"golang.org/x/term"
)

func stdinTTY() bool    { return term.IsTerminal(int(os.Stdin.Fd())) }
func interactive() bool { return stdinTTY() && term.IsTerminal(int(os.Stdout.Fd())) }

func paint(code, s string) string {
	if !term.IsTerminal(int(os.Stdout.Fd())) || os.Getenv("NO_COLOR") != "" {
		return s
	}
	return "\x1b[" + code + "m" + s + "\x1b[0m"
}

func bold(s string) string { return paint("1", s) }

func statusText(s Status) string {
	return paint(map[Status]string{Need: "33;1", Working: "36", Failed: "31;1", Done: "32"}[s], s.String())
}

func clearScreen() {
	if interactive() {
		fmt.Print("\x1b[2J\x1b[3J\x1b[H")
	}
}

// Phần đã đọc mà chưa dùng. Không dùng bufio: bộ đệm giấu sẽ nuốt phím của `claude attach`.
var inbuf []byte

// readLine đọc một dòng ở chế độ gõ thường. ok = false khi hết đầu vào.
func readLine() (string, bool) {
	for {
		if i := strings.IndexByte(string(inbuf), '\n'); i >= 0 {
			l := string(inbuf[:i])
			inbuf = inbuf[i+1:]
			return strings.TrimRight(l, "\r"), true
		}
		b := make([]byte, 4096)
		n, err := os.Stdin.Read(b)
		inbuf = append(inbuf, b[:n]...)
		if err != nil && n == 0 {
			l := string(inbuf)
			inbuf = nil
			return l, l != ""
		}
	}
}

// readText đọc một đoạn: gõ một dòng thì Enter là xong; dán nhiều dòng thì lấy hết, xong bằng một Enter trống.
// Dòng cuối của đoạn dán thường chưa có Enter nên không thể đoán là đã hết: bỏ sót thì nó rơi vào màn hình sau.
func readText(prompt string) string {
	fmt.Print(prompt)
	more := func() bool { return stdinTTY() && (len(inbuf) > 0 || pendingInput(80*time.Millisecond)) }
	var lines []string
	hinted := false
	for {
		l, ok := readLine()
		if !ok {
			break
		}
		lines = append(lines, l)
		if more() {
			continue
		}
		if len(lines) == 1 || strings.TrimSpace(l) == "" {
			break
		}
		if !hinted {
			fmt.Print("\n" + paint("33", "Đã nhận nhiều dòng. Bấm Enter tới khi chuyển màn hình để gửi.") + "\n")
			hinted = true
		}
	}
	return strings.TrimSpace(strings.Join(lines, "\n"))
}

func confirm(q string) bool {
	fmt.Printf("%s (c = có, k = không): ", q)
	l, _ := readLine()
	switch plain(strings.TrimSpace(l)) {
	case "c", "co", "y", "yes":
		return true
	}
	return false
}

func pause() {
	if interactive() {
		fmt.Print("\nBấm Enter để tiếp tục… ")
		readLine()
	}
}

// choose hiện danh sách và trả số thứ tự; -1 là quay lại. Không có terminal thật thì đọc số từng dòng.
func choose(header string, items []string) int {
	if !interactive() {
		fmt.Println(header)
		for i, it := range items {
			fmt.Printf("  %d. %s\n", i+1, it)
		}
		var n int
		if l, ok := readLine(); !ok {
			return -1
		} else if _, err := fmt.Sscan(l, &n); err != nil || n < 1 || n > len(items) {
			return -1
		}
		return n - 1
	}
	fd := int(os.Stdin.Fd())
	old, err := term.MakeRaw(fd)
	if err != nil {
		return -1
	}
	defer term.Restore(fd, old)
	fmt.Print("\x1b[?25l")
	defer fmt.Print("\x1b[?25h\r\n")
	cur := 0
	b := make([]byte, 256)
	for {
		draw(header, items, cur)
		n, err := os.Stdin.Read(b)
		if err != nil {
			return -1
		}
		for k := b[:n]; len(k) > 0; {
			size := 1
			switch {
			case len(k) >= 3 && k[0] == 0x1b && (k[1] == '[' || k[1] == 'O'):
				size = 3
				switch k[2] {
				case 'A':
					cur = (cur + len(items) - 1) % len(items)
				case 'B':
					cur = (cur + 1) % len(items)
				}
			case k[0] == 0x1b, k[0] == 3, k[0] == 'q':
				return -1
			case k[0] == '\r', k[0] == '\n':
				return cur
			case k[0] >= '1' && k[0] <= '9' && int(k[0]-'1') < len(items):
				return int(k[0] - '1')
			}
			k = k[size:]
		}
	}
}

func draw(header string, items []string, cur int) {
	w, h, err := term.GetSize(int(os.Stdout.Fd()))
	if err != nil || w < 20 || h < 8 {
		w, h = 80, 25
	}
	var s strings.Builder
	s.WriteString("\x1b[2J\x1b[H")
	head := strings.Split(header, "\n")
	room := max(3, h-len(head)-4)
	if len(head) > h-7 { // màn hình thấp: danh sách chọn quan trọng hơn
		head = head[:max(1, h-7)]
	}
	s.WriteString(strings.Join(head, "\r\n") + "\r\n\r\n")
	from := 0
	if len(items) > room {
		from = min(max(0, cur-room/2), len(items)-room)
	}
	for i := from; i < min(len(items), from+room); i++ {
		num := "   "
		if i < 9 {
			num = fmt.Sprintf("%d. ", i+1)
		}
		l := "  " + num + items[i]
		if utf8.RuneCountInString(ansiRE.ReplaceAllString(l, "")) > w-1 {
			l = cut(ansiRE.ReplaceAllString(l, ""), w-1)
		}
		if i == cur {
			l = "\x1b[7m" + ansiRE.ReplaceAllString(l, "") + "\x1b[0m"
		}
		s.WriteString(l + "\r\n")
	}
	s.WriteString("\r\n\x1b[2mMũi tên lên / xuống rồi Enter, hoặc bấm số. Esc: quay lại\x1b[0m")
	fmt.Print(s.String())
}

// wrap ngắt dòng theo bề rộng cửa sổ, tối đa maxLines dòng.
func wrap(s string, maxLines int) string {
	w := 80
	if c, _, err := term.GetSize(int(os.Stdout.Fd())); err == nil && c > 20 {
		w = c
	}
	var out []string
	for _, l := range strings.Split(strings.TrimSpace(clean(s)), "\n") {
		line, n := "", 0
		for _, word := range strings.Fields(l) {
			c := utf8.RuneCountInString(word)
			if n > 0 && n+1+c > w-4 {
				out = append(out, line)
				line, n = "", 0
			}
			if n > 0 {
				line, n = line+" ", n+1
			}
			line, n = line+word, n+c
		}
		out = append(out, line)
	}
	if maxLines > 0 && len(out) > maxLines {
		out = append(out[:maxLines], "… (còn nữa, chọn Xem kết quả)")
	}
	return strings.Join(out, "\n")
}
