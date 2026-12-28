package main

import (
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strconv"
	"strings"
	"time"
)

var (
	verRE    = regexp.MustCompile(`^\d+(\.\d+)+$`)
	tarSumRE = regexp.MustCompile(`(?m)^[0-9a-f]{64} [ *]cakiem-(\d+(?:\.\d+)+)\.tar\.gz\r?$`)
)

func updateURL() string {
	if u := os.Getenv("CCT_UPDATE_URL"); u != "" {
		return strings.TrimSuffix(u, "/")
	}
	return "https://github.com/chonthieng/ai-cakiem/releases/latest/download"
}

func assetName() string { return "cakiem-windows-" + runtime.GOARCH + ".exe" }

// newer: a mới hơn b, so từng số (2026.9.0 < 2026.12.0).
func newer(a, b string) bool {
	x, y := strings.Split(a, "."), strings.Split(b, ".")
	for i := 0; i < max(len(x), len(y)); i++ {
		var m, n int
		if i < len(x) {
			m, _ = strconv.Atoi(x[i])
		}
		if i < len(y) {
			n, _ = strconv.Atoi(y[i])
		}
		if m != n {
			return m > n
		}
	}
	return false
}

func download(url string, w io.Writer, limit int64, timeout time.Duration) error {
	resp, err := (&http.Client{Timeout: timeout}).Get(url)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return fmt.Errorf("máy chủ trả %s", resp.Status)
	}
	n, err := io.Copy(w, io.LimitReader(resp.Body, limit+1))
	if err == nil && n > limit {
		err = errors.New("file lớn bất thường")
	}
	return err
}

// latest đọc SHA256SUMS của release mới nhất: tên gói .tar.gz trong đó mang số phiên bản chung của hai bản.
func latest(timeout time.Duration) (ver, sum string, err error) {
	var b strings.Builder
	if err := download(updateURL()+"/SHA256SUMS", &b, 1<<20, timeout); err != nil {
		return "", "", err
	}
	m := tarSumRE.FindStringSubmatch(b.String())
	if m == nil {
		return "", "", errors.New("SHA256SUMS của bản mới không đúng dạng")
	}
	if s := regexp.MustCompile(`(?m)^([0-9a-f]{64}) [ *]` + regexp.QuoteMeta(assetName()) + `\r?$`).FindStringSubmatch(b.String()); s != nil {
		sum = s[1]
	}
	return m[1], sum, nil
}

func latestFile() string { return filepath.Join(home(), "latest") }

// updateNotice trả số bản mới đã biết. Hỏi mạng tối đa 1 lần / ngày, ở nền, mất mạng thì im lặng.
func updateNotice() string {
	if !verRE.MatchString(version) || os.Getenv("CCT_UPDATE_CHECK") == "0" {
		return ""
	}
	f := latestFile()
	if st, err := os.Stat(f); err != nil || time.Since(st.ModTime()) > 24*time.Hour {
		old, _ := os.ReadFile(f)
		_ = os.MkdirAll(home(), 0o700)
		if os.WriteFile(f, old, 0o600) == nil { // đánh dấu trước: mất mạng cũng chỉ thử 1 lần / ngày
			_ = spawnSelf("_latest")
		}
	}
	b, _ := os.ReadFile(f)
	if v := strings.TrimSpace(string(b)); verRE.MatchString(v) && newer(v, version) {
		return v
	}
	return ""
}

func fetchLatest() {
	if v, _, err := latest(15 * time.Second); err == nil {
		_ = os.WriteFile(latestFile(), []byte(v+"\n"), 0o600)
	}
}

// doUpdate: lỗi ở bất cứ bước nào thì bản cũ còn nguyên.
func doUpdate(check, yes bool) error {
	keep := ". Vẫn dùng bản " + version
	if !verRE.MatchString(version) {
		return errors.New("đây là bản tự build từ mã nguồn, không tự cập nhật được")
	}
	ver, sum, err := latest(60 * time.Second)
	if err != nil {
		return fmt.Errorf("không xem được bản mới (%v). Kiểm tra mạng rồi thử lại%s", err, keep)
	}
	if !newer(ver, version) {
		fmt.Printf("Đang là bản mới nhất (%s)\n", version)
		return nil
	}
	if check {
		fmt.Printf("Có bản mới: %s → %s. Cập nhật: cakiem update\n", version, ver)
		return nil
	}
	if sum == "" {
		return fmt.Errorf("bản %s chưa có cho máy này%s", ver, keep)
	}
	if !isInstalled() {
		return errors.New("bản đang chạy chưa được cài. Bấm đúp file cakiem để cài trước")
	}
	if !yes {
		if !stdinTTY() {
			return errors.New("cần trả lời có / không. Chạy trong cửa sổ lệnh, hoặc: cakiem update --yes")
		}
		if !confirm(fmt.Sprintf("Cập nhật %s → %s?", version, ver)) {
			fmt.Println("Không cập nhật")
			return nil
		}
	}
	release, ok := lockFile(filepath.Join(home(), "update.lock"))
	if !ok {
		return errors.New("đang có một lần cập nhật khác chạy")
	}
	defer release()
	fmt.Println("Đang tải…")
	tmp := filepath.Join(installDir(), "cakiem-new"+exeSuffix)
	defer os.Remove(tmp)
	if err := fetchExe(tmp, sum); err != nil {
		return fmt.Errorf("%v, chưa cài gì%s", err, keep)
	}
	out, _, err := capture(30*time.Second, "", tmp, "--version")
	if err != nil || strings.TrimSpace(out) != "cakiem "+ver {
		return fmt.Errorf("bản tải về không chạy được hoặc sai số phiên bản, chưa cài gì%s", keep)
	}
	if err := replaceExe(tmp, installedExe()); err != nil {
		return fmt.Errorf("không thay được file (%v)%s", err, keep)
	}
	if _, stderr, err := capture(time.Minute, "", installedExe(), "_register"); err != nil {
		fmt.Println("Đã lên bản mới nhưng chưa làm mới được biểu tượng:", why(stderr, err))
	}
	fmt.Printf("Đã cập nhật lên %s. Việc đang chạy vẫn chạy.\n", ver)
	return nil
}

func fetchExe(path, sum string) error {
	f, err := os.OpenFile(path, os.O_CREATE|os.O_TRUNC|os.O_WRONLY, 0o755)
	if err != nil {
		return err
	}
	h := sha256.New()
	err = download(updateURL()+"/"+assetName(), io.MultiWriter(f, h), 100<<20, 10*time.Minute)
	if e := f.Close(); err == nil {
		err = e
	}
	if err != nil {
		return fmt.Errorf("không tải được bản mới (%w)", err)
	}
	if hex.EncodeToString(h.Sum(nil)) != sum {
		return errors.New("file tải về sai checksum (tải hỏng hoặc bị sửa)")
	}
	return nil
}

// replaceExe: Windows không cho ghi đè file đang chạy nhưng cho đổi tên nó.
func replaceExe(src, dst string) error {
	old := ""
	if _, err := os.Stat(dst); err == nil {
		old = fmt.Sprintf("%s.old-%d", dst, time.Now().UnixNano())
		if err := os.Rename(dst, old); err != nil {
			return err
		}
	}
	if err := os.Rename(src, dst); err != nil {
		if old != "" {
			if e := os.Rename(old, dst); e != nil {
				return fmt.Errorf("%w; bản cũ đang ở %s", err, old)
			}
		}
		return err
	}
	cleanOld()
	return nil
}

func cleanOld() { // bản cũ còn chạy thì xoá không được, lần sau xoá
	m, _ := filepath.Glob(installedExe() + ".old-*")
	for _, f := range m {
		os.Remove(f)
	}
}
