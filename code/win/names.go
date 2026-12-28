package main

import (
	"fmt"
	"os"
	"regexp"
	"strings"
	"time"
	"unicode"
)

var nameRE = regexp.MustCompile(`^[a-z0-9][a-z0-9-]{0,39}$`)

func validName(s string) bool { return nameRE.MatchString(s) }

// Cùng danh sách từ đệm với STOP trong code/cakiem.sh.
const stopWords = " bat dau tiep tuc lai phien code doc lam hay chay va roi thi la cho cua voi nay sau khi neu can xong di nhe giup minh toi anh em ban vui long theo phan cac nhung mot de "

var viMap = func() map[rune]rune {
	m := map[rune]rune{}
	for base, set := range map[rune]string{
		'a': "àáảãạăằắẳẵặâầấẩẫậ", 'e': "èéẻẽẹêềếểễệ", 'i': "ìíỉĩị",
		'o': "òóỏõọôồốổỗộơờớởỡợ", 'u': "ùúủũụưừứửữự", 'y': "ỳýỷỹỵ", 'd': "đ",
	} {
		for _, r := range set {
			m[r] = base
		}
	}
	return m
}()

func plain(s string) string {
	return strings.Map(func(r rune) rune {
		if unicode.Is(unicode.Mn, r) { // dấu gõ rời (Unicode tổ hợp)
			return -1
		}
		r = unicode.ToLower(r)
		if b, ok := viMap[r]; ok {
			return b
		}
		return r
	}, s)
}

var (
	atRE  = regexp.MustCompile(`(?:^|\s)@([^\s,;:)]+)`)
	extRE = regexp.MustCompile(`(.)\.[a-z0-9]+$`)
	sepRE = regexp.MustCompile(`[^a-z0-9]+`)
)

func slug(s string) string { return strings.Trim(sepRE.ReplaceAllString(s, "-"), "-") }

// baseName: '@a/b/draft.md' → draft; còn lại lấy 3 từ đầu không phải từ đệm.
func baseName(task string) string {
	p := plain(task)
	base := ""
	if m := atRE.FindStringSubmatch(p); m != nil {
		f := strings.TrimRight(strings.ReplaceAll(m[1], `\`, "/"), "/.")
		f = f[strings.LastIndex(f, "/")+1:]
		base = slug(extRE.ReplaceAllString(f, "$1"))
	}
	if base == "" {
		words := strings.Fields(sepRE.ReplaceAllString(p, " "))
		var pick []string
		for _, w := range words {
			if len(pick) < 3 && !strings.Contains(stopWords, " "+w+" ") {
				pick = append(pick, w)
			}
		}
		if len(pick) == 0 {
			pick = words[:min(3, len(words))]
		}
		base = strings.Join(pick, "-")
	}
	base = strings.Trim(base[:min(20, len(base))], "-")
	if base == "" {
		base = "viec-" + time.Now().Format("1504")
	}
	if isCommand(base) {
		base = "viec-" + base
	}
	return base
}

func autoName(task string) string {
	base := baseName(task)
	name := base
	for n := 2; ; n++ {
		if _, err := os.Stat(jobPath(name, ".json")); err != nil {
			return name
		}
		name = fmt.Sprintf("%s-%d", base, n)
	}
}
