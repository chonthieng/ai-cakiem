// cakiem cho Windows: menu, lệnh, bộ cài trong một file. Chạy trên phiên nền của Claude Code (claude --bg).
package main

import (
	"errors"
	"fmt"
	"os"
	"runtime"
	"strings"
)

// Điền lúc build: -ldflags "-X main.version=<VERSION>"
var version = "dev"

func main() {
	args := os.Args[1:]
	if len(args) > 0 && args[0] == "_hook" { // chạy trước mọi thứ khác: không in, luôn thoát 0
		defer func() { _ = recover() }()
		if len(args) == 2 {
			runHook(args[1], os.Stdin)
		}
		return
	}
	enableVT()
	err := run(args)
	var code exitCode
	if errors.As(err, &code) {
		os.Exit(int(code))
	}
	if err != nil {
		fmt.Fprintln(os.Stderr, "cakiem: "+err.Error())
		if len(args) == 0 || args[0] == "_uninstall" { // mở bằng bấm đúp: cửa sổ đóng ngay thì không kịp đọc
			pause()
		}
		os.Exit(1)
	}
}

func run(args []string) error {
	if len(args) == 0 {
		if runtime.GOOS == "windows" && !isInstalled() && version != "dev" {
			return setupScreen()
		}
		mainMenu()
		return nil
	}
	switch args[0] {
	case "_after":
		if len(args) == 3 {
			runAfter(args[1], args[2])
		}
		return nil
	case "_latest":
		fetchLatest()
		return nil
	case "_open":
		if len(args) == 2 {
			if n := openTarget(args[1]); n != "" {
				jobScreen(n)
			}
		}
		mainMenu()
		return nil
	case "_install":
		return install()
	case "_register":
		return register(installedExe())
	case "_uninstall":
		return uninstallScreen()
	}
	return runCLI(args)
}

// pathList thêm / bỏ một thư mục trong chuỗi PATH kiểu Windows, không đụng các mục khác.
func pathList(cur, dir string, add bool) string {
	var keep []string
	found := false
	for _, p := range strings.Split(cur, ";") {
		if strings.EqualFold(strings.TrimRight(strings.TrimSpace(p), `\`), strings.TrimRight(dir, `\`)) {
			if found = true; !add {
				continue
			}
		}
		keep = append(keep, p)
	}
	if add && !found {
		if cur == "" {
			return dir
		}
		if strings.HasSuffix(cur, ";") { // giữ dấu ; cuối để gỡ xong PATH y như trước
			return cur + dir + ";"
		}
		return cur + ";" + dir
	}
	return strings.Join(keep, ";")
}
