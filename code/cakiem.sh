#!/usr/bin/env bash
# cakiem (alias cct) — Claude Code chạy nền trong tmux (chạy tiếp khi đóng kết nối SSH / VS Code).
# Hướng dẫn: 'cakiem --help' (hàm show_help bên dưới) · README.md. Cài: code/install.sh (repo ai-cakiem)
set -euo pipefail
SELF=$(readlink -f "$0")

fail() {
  echo "cakiem: $*" >&2
  exit 1
}
CAKIEM_VERSION= # để trống ở repo; install.sh điền số từ VERSION vào bản cài
PROG=cakiem # tên lệnh trong mọi gợi ý, kể cả khi gọi bằng alias cct
# prompt mở đầu bằng '-' = gõ nhầm cờ (claude cũng hiểu là cờ rồi thoát) → báo lỗi, không tạo phiên
check_prompt() {
  [[ $1 == -* ]] || return 0
  local w=${1%%[[:space:]]*} hint=
  w=${w#-} w=${w#-}
  case $w in
  clear) hint=" — ý anh là: $PROG clear <tên|uuid>… | $PROG clear --all" ;;
  ls | status | a | attach | k | kill | stop | v | view | show | s | send | e | edit | r | reply | yes | no | c | continue | log | watch | push | update | upgrade) hint=" — ý anh là: $PROG $w … (lệnh con không có dấu '-' ở đầu)" ;;
  esac
  fail "không có cờ '${1%%[[:space:]]*}'$hint; xem: $PROG --help. Nếu đúng là prompt thì đừng mở đầu bằng '-'"
}
# số phiên bản đang dùng: bản cài có sẵn số, chạy thẳng từ repo thì đọc ../VERSION
version() {
  if [ -n "$CAKIEM_VERSION" ]; then echo "$CAKIEM_VERSION"; return 0; fi
  tr -d '[:space:]' 2>/dev/null <"${SELF%/*}/../VERSION" || fail "không rõ phiên bản — cài lại: code/install.sh"
  echo
}
# sai cú pháp: 1 dòng + gợi ý, không đổ cả trang hướng dẫn
mode_of() { # 1|2 hoặc tên → số; sai → trả 1
  case $1 in
  1 | hoi | ask) echo 1 ;;
  2 | tu | auto) echo 2 ;;
  *) return 1 ;;
  esac
}
usage() {
  local u=
  case ${1:-${CMD:-}} in
  ls | status) u="$CMD [<tên> | -a | --all]" ;;
  a | attach) u="$CMD <tên>" ;;
  v | view | show) u="$CMD <tên> [số dòng]      vd: $PROG $CMD 054 100" ;;
  s | send | e | edit) u="$CMD <tên> '<tin>'      vd: $PROG $CMD 054 'chạy lại test'" ;;
  r | reply) u="$CMD <tên> <phím>…      vd: $PROG $CMD 054 1 · $PROG $CMD 054 Down Enter" ;;
  yes | no) u="$CMD <tên>      (phiên đang chờ duyệt)" ;;
  k | kill | stop) u="$CMD <tên>      (mỗi lần 1 phiên)" ;;
  c | continue) u="$CMD <tên> ['<prompt>']" ;;
  clear) u="clear <tên|uuid>… | $PROG clear --all" ;;
  log | watch) u="$CMD [số dòng]" ;;
  push) u="push [thư mục]      (mặc định: git root nơi gọi)" ;;
  update | upgrade) u="$CMD [--check | --yes]" ;;
  --from) u="--from <tên|uuid> [tên-mới] '<prompt>'" ;;
  --fork) u="--fork [tên-mới] '<prompt>'" ;;
  esac
  if [ -n "$u" ]; then echo "$PROG: sai cú pháp — đúng là: $PROG $u" >&2; else echo "$PROG: sai cú pháp${CMD:+ '$CMD'} — xem: $PROG --help" >&2; fi
  exit 1
}
show_help() {
  local B= R=
  if [ -t 1 ]; then B=$'\e[1m' R=$'\e[0m'; fi
  {
    cat <<EOF
${B}cakiem (alias cct) — Claude Code chạy nền trong tmux${R} (chạy tiếp khi đóng SSH / VS Code). Chi tiết: github.com/chonthieng/ai-cakiem
Trong Claude Code: /cakiem <đối số> (cùng cú pháp). <tên> = tên ngắn; gõ 'cc-<tên>' (tên tmux) cũng được.

${B}HAY DÙNG${R}
  cakiem '<việc cần làm>'           mở phiên mới (prompt luôn trong nháy)
  cakiem ls                         mọi phiên của dự án + đang làm gì · 1 phiên: cakiem status <tên>
  cakiem view <tên>                 xem màn hình; phiên đang chờ → in luôn cách trả lời
  cakiem yes <tên> · cakiem no <tên>  duyệt · từ chối lệnh đang xin quyền
  cakiem send <tên> '<tin>'         nhắn thêm
  cakiem attach <tên>               vào hẳn phiên (rời ra: Ctrl-b d — đừng Ctrl-c / Ctrl-d / /exit, Claude sẽ thoát)
  cakiem stop <tên>                 dừng · mở lại: cakiem continue <tên>
  Tên ngắn: a attach · v view · s send · e edit · r reply · c continue · k kill / stop · ls status

CHẾ ĐỘ (cờ -m đứng ĐẦU; mở lại 'c' giữ chế độ cũ; dùng được với guard add)
  cakiem -m 1 <tên> '<prompt>'      luôn hỏi: mọi thao tác cần duyệt, được hỏi anh khi cần quyết (permission-mode manual)
  cakiem -m 2 <tên> '<prompt>'      cho phép hết + tự chọn phương án tối ưu, không hỏi gì, ghi lý do (bypassPermissions)
                                    không cờ: acceptEdits (lệnh ngoài allowlist chờ duyệt) · viết gọn: -m1, -m2

${B}CHẠY VIỆC MỚI${R}
  cakiem <NNN> ['<prompt>']         phiên <NNN>, không ghi prompt = gửi "tiếp tục code plan NNN" (là lệnh cho phép code)
  cakiem <tên> '<prompt>'           phiên <tên> (chỉ a-z 0-9 -); prompt phải trong nháy
  cakiem '<prompt>'                 tự đặt tên: tên phase / số plan trong prompt ('code 01-font-level' → 050-font-level),
                                    không có → 3 từ đầu bỏ dấu + bỏ từ đệm ('đọc handoff và sửa lint' → handoff-sua-lint)
  cakiem --auto <prompt>            ép tự đặt tên khi từ đầu trông như tên (cakiem --auto review spec 047); = cakiem -- …
  cakiem <tên> '/code-review high'  prompt mở đầu bằng / = slash command / skill

${B}TIẾP TỤC NGỮ CẢNH${R} (phiên thường bắt đầu trắng, không biết cuộc chat đang gõ lệnh)
  cakiem --fork [tên] '<prompt>'    tách nhánh từ cuộc chat đang gõ lệnh — chỉ khi gọi trong Claude: /cakiem --fork …
  cakiem --from <tên|uuid> [tên] '<p>' tách nhánh từ phiên cakiem <tên> (đang chạy / đã dừng) hoặc phiên Claude <uuid>
  cakiem c <tên> ['<prompt>']       mở lại phiên đã dừng, cùng lịch sử, cùng id (bị chặn nếu id đang mở nơi khác)
                                    --fork / --from phải đứng ĐẦU; nhánh mang cả lịch sử → chat dài thì tốn token
                                    tên trong Claude = 'CAKIEM:<tên> <tên phiên gốc>' (vd 'CAKIEM:sua-lint System task')

${B}XEM & ĐIỀU KHIỂN${R}
  cakiem ls [<tên>|-a|--all]        phiên của dự án (+ đã dừng) / 1 phiên / cả máy; phiên đang chờ anh lên đầu; dưới mỗi phiên:
                                    status: ĐANG CHẠY · XONG · CHỜ LỆNH NỀN · RẢNH · CHỜ … · NGHI TREO · KẸT KHỞI ĐỘNG · LỖI · ĐÃ DỪNG (+ bao lâu), id + pid, việc;
                                    cuối: kiểm tra id trùng trên mọi phiên Claude (VS Code + CLI + cakiem)
  cakiem v <tên> [N]                in N dòng cuối màn hình (mặc định 40), không attach
  cakiem a <tên>                    vào hẳn (thoát ra: Ctrl-b d, Claude vẫn chạy)
  cakiem s <tên> '<tin>'            gửi thêm tin nhắn (đang bận → xếp hàng)
  cakiem e <tên> '<tin>'            NGẮT việc đang làm (Esc) rồi gửi — đổi hướng ngay (edit = ngắt + gửi, không phải sửa tin cũ)
  cakiem r <tên> <phím>…            gửi phím vào hộp thoại: cakiem r x 1 · cakiem r x Down Enter · cakiem r x Escape
  cakiem yes <tên> | cakiem no <tên>  duyệt / từ chối; phiên không đang xin duyệt → báo lỗi, không bấm gì
  cakiem k <tên>                    dừng hẳn (giữ id → 'cakiem c <tên>' mở lại được)
  cakiem clear <tên|uuid>… | --all  bỏ phiên ĐÃ DỪNG / XONG / RẢNH (tự dừng) khỏi 'ls'; chưa xong → từ chối; lịch sử chat giữ nguyên; --all hỏi y/N,
                                    xoá luôn scratchpad của phiên (cần scratchpad-clean; đang dùng / git chưa push → giữ)

${B}BÁO TRẠNG THÁI${R} (mỗi khi phiên dừng, kèm lý do; hiện trên mọi client tmux)
  XONG · CHỜ LỆNH NỀN · LỖI · CHỜ DUYỆT · CHỜ TRẢ LỜI · CHỜ · ĐÃ THOÁT · ĐÃ DỪNG · NGHI TREO · KẸT KHỞI ĐỘNG
  CHỜ LỆNH NỀN                      hết lượt nhưng còn lệnh nền (test, build…): chưa xong, lệnh nền xong → tự chạy tiếp; 'clear' từ chối
  NGHI TREO                         lượt đang chạy / lệnh nền im ≥ 15 phút (CCT_HANG_MIN); chỉ báo, không tự khởi động lại
  KẸT KHỞI ĐỘNG                     sau 15 giây Claude chưa lên (đứng ở hộp thoại: duyệt MCP, tin thư mục, đăng nhập…) — cakiem a <tên> để trả lời
  terminal thường (ngoài tmux)      đứng trong cùng dự án, ở dấu nhắc lệnh → tự in khi phiên chờ duyệt / hỏi / lỗi / nghi treo;
                                    tắt: chmod g-w \$(tty) (terminal đó) · CCT_TTY=0 cakiem … (phiên đó)
  cakiem watch [N]                  theo dõi liên tục ở terminal (Ctrl-C thoát)
  cakiem log [N]                    N sự kiện gần nhất (mặc định 20)

${B}ĐẨY LÊN REMOTE${R} (Claude trong phiên không push; cakiem đẩy, không bao giờ force)
  tự động                           phiên XONG → đẩy nhánh hiện tại lên upstream: ĐÃ ĐẨY · HOÃN ĐẨY · CHỜ ĐẨY (cakiem log)
  remote có commit mới              rebase lên remote; cả 2 phía sửa code/ → tsc + lint trước khi đẩy (CCT_PUSH_CHECK đổi lệnh)
  HOÃN ĐẨY                          Claude khác còn chạy cùng thư mục / còn file chưa commit → không rebase; phiên cuối XONG đẩy
  CHỜ ĐẨY                           xung đột (đã huỷ rebase, máy giữ nguyên) / kiểm tra lỗi / push bị từ chối → gỡ tay rồi cakiem push
  cakiem push [thư mục]             đẩy ngay (thoát 0 xong · 3 hoãn · 2 cần người); nhánh chưa có upstream → không đẩy
  CCT_PUSH=0 cakiem …               phiên đó không tự đẩy (mọi lệnh push cũng tắt khi biến này = 0)

${B}CANH KHI KHÔNG CÓ NGƯỜI${R} (script riêng cct-guard; chi tiết: cakiem guard help)
  cakiem guard add | join | on | off  chuỗi phiên chạy lần lượt; lỗi / treo / máy khởi động lại → tự nối lại
  cakiem guard status | log | rm <tên>  xem chuỗi | nhật ký | xoá 1 bước

${B}HÀNG CHỜ${R} (CHỜ DUYỆT / CHỜ TRẢ LỜI; nhiều phiên cùng chờ → lần lượt, chờ lâu nhất trước)
  menu trên tmux                    ở mọi cửa sổ cùng dự án (repo + worktree), trả lời 1 nơi → đóng hết; dự án khác: "N chờ" + Ctrl-b j / J
                                    q để sau (phiên kế) · o vào phiên · v xem popup · 1 duyệt / x từ chối · 1…9 trả lời
  Ctrl-b j / Ctrl-b J               nhảy tới phiên chờ lâu nhất (bấm lại → phiên kế) / menu mọi phiên đang chờ
  thanh trạng thái tmux             "⏳ cakiem: N chờ"; phiên chạy tiếp (được duyệt / trả lời / anh gõ) → ra khỏi hàng

${B}PROMPT${R}
  Bọc trong '…' (không nháy thì shell xử lý ? * \$ ; # ! >); prompt có ' → "…" (tránh \$ \` !).
  Kèm file / thư mục: @đường-dẫn (từ git root, hoặc tuyệt đối) — Claude đọc sẵn nội dung file / danh sách thư mục:
    cakiem 'rà lại @code/cakiem.sh, phần _run'     cakiem s 054 'xem thêm @.dev/plans/054-demo-scale/'

${B}PHIÊN BẢN${R}
  cakiem --version | -V | version   số phiên bản đang dùng
  cakiem update [--check | --yes]   lên bản mới nhất (= cakiem upgrade); phiên đang chạy không bị dừng
                                    --check chỉ xem có bản mới không · --yes | -y không hỏi
                                    'ls' và lúc mở phiên tự nhắc khi có bản mới (hỏi mạng 1 lần / ngày; tắt: CCT_UPDATE_CHECK=0)

${B}GHI CHÚ${R}
  Chạy ở git root nơi gọi lệnh (gọi trong worktree → chạy trong worktree). Quyền: .claude/settings*.json + acceptEdits;
  lệnh cần duyệt sẽ chờ → 'cakiem v <tên>' xem, 'cakiem yes <tên>' duyệt.
  Không đặt tên phiên trùng lệnh con (cả tên ngắn lẫn tên dài).
  cakiem --help | -h | help         hướng dẫn này
EOF
  } | if [ -t 1 ] && [ "$(tput lines 2>/dev/null || echo 50)" -lt 48 ] && command -v less >/dev/null; then less -RFX; else cat; fi
  exit 0
}
# .git chung của repo chứa $1 → repo chính + mọi worktree của nó = 1 dự án
git_common() {
  git -C "$1" rev-parse --path-format=absolute --git-common-dir 2>/dev/null
}
# tên tự đặt (prompt, root): repo có .dev/plans → số plan / tên phase trong prompt ("01-font-level" → "050-font-level",
# "plan 052 …" → "052"); không có → 3 từ đầu sau khi bỏ dấu + bỏ từ đệm (bắt đầu, tiếp tục, code, đọc, làm, hãy…);
# ≤ 20 ký tự; trùng phiên đang chạy hoặc đã dừng còn id → -2, -3…; không ra chữ nào → job-HHMM
STOP="bat dau tiep tuc lai phien code doc lam hay chay va roi thi la cho cua voi nay sau khi neu can xong di nhe giup minh toi anh em ban vui long theo phan cac nhung mot de"
auto_name() {
  local p base= nnn= phase= hits common n=2
  p=$(printf '%s' "$1" | sed 's/đ/d/g; s/Đ/D/g' | iconv -f utf-8 -t ascii//TRANSLIT 2>/dev/null | tr 'A-Z' 'a-z') || true
  if [ -d "$2/.dev/plans" ]; then
    phase=$(grep -oE '(^|[^a-z0-9-])[0-9]{2}-[a-z][a-z0-9-]*' <<<"$p" | head -n1 | sed 's/^[^0-9]*//; s/-*$//') || true
    nnn=$(grep -oE '(^|[^0-9-])[0-9]{3}([^0-9]|$)' <<<"$p" | head -n1 | tr -cd 0-9) || true
    [ -z "$nnn" ] || compgen -G "$2/.dev/plans/$nnn-*" >/dev/null || nnn=
    if [ -n "$phase" ]; then
      hits=$(compgen -G "$2/.dev/plans/${nnn:-[0-9][0-9][0-9]}-*/$phase.md" || true)
      [ -n "$hits" ] && [ "$(wc -l <<<"$hits")" -eq 1 ] && nnn=$(basename "$(dirname "$hits")" | cut -c1-3)
      base="${nnn:+$nnn-}${phase#[0-9][0-9]-}"
    else
      base=$nnn
    fi
  fi
  # '@a/b/draft.md' → draft (tên file / thư mục cuối, bỏ đuôi)
  [ -n "$base" ] || base=$(grep -oE '(^|[[:space:]])@[^[:space:],;:)]+' <<<"$p" | head -n1 |
    sed -E 's/^[[:space:]]*@//; s#[/.]+$##; s#.*/##; s/(.)\.[a-z0-9]+$/\1/' | tr -cs 'a-z0-9\n' '-' | sed 's/^-*//; s/-*$//') || true
  [ -n "$base" ] || base=$(tr -cs 'a-z0-9' ' ' <<<"$p" | awk -v stop="$STOP" '
    BEGIN { n = split(stop, a, " "); for (i = 1; i <= n; i++) S[a[i]] = 1 }
    { k = 0; s = ""; for (i = 1; i <= NF && k < 3; i++) if (!($i in S)) { s = s (k ? "-" : "") $i; k++ }
      if (k == 0) for (i = 1; i <= NF && i <= 3; i++) s = s (i > 1 ? "-" : "") $i
      print s }') || true
  base=$(cut -c1-20 <<<"$base" | sed 's/-*$//')
  [ -n "$base" ] || base="job-$(date +%H%M)"
  common=$(git_common "$2") || common=/nonexistent
  name=$base
  while tmux has-session -t "=cc-$name" 2>/dev/null || [ -f "$common/cct/$name" ]; do
    name="$base-$n"
    n=$((n + 1))
  done
}
# tên người dùng gõ: bỏ tiền tố "cc-" (tên tmux) → 'cakiem k cc-acl-052' = 'cakiem k acl-052'
short() {
  printf '%s' "${1#cc-}"
}
# a-z theo locale C (locale UTF-8 cho [a-z] khớp cả chữ có dấu: "sửa")
is_name() {
  local LC_ALL=C
  [[ $1 =~ ^[a-z0-9][a-z0-9-]*$ ]]
}
need_session() {
  tmux has-session -t "=cc-$1" 2>/dev/null || fail "không có phiên $1 — xem 'cakiem ls'"
}
# gửi phím vào phiên; cửa sổ đang cuộn (copy-mode: lăn chuột lên) thì tmux nuốt phím → thoát chế độ đó trước
send_keys() { # <tên> <đối số của tmux send-keys…>
  tmux copy-mode -q -t "=cc-$1:"
  tmux send-keys -t "=cc-$1:" "${@:2}"
}
# ô nhập có chữ → hộp thoại không nhận phím ("Send or clear your message to answer"), phím rơi vào ô nhập. Dọn ô nhập:
# toàn số (phím trả lời gửi trượt) → xoá; tin đang gõ dở → cất bằng Ctrl-s (STASHED=1); rồi đợi Claude cho trả lời
focus_dialog() { # <tên>; 1 = sau 5 giây vẫn chưa nhận phím
  local scr box cleared= _
  STASHED=
  for _ in {1..50}; do
    scr=$(tmux capture-pane -p -t "=cc-$1:")
    if [[ $scr == *"Send or clear your message"* ]]; then
      if [ -z "$cleared" ]; then
        box=$(sed -n 's/^❯//p' <<<"${scr##*"Send or clear your message"}" | tail -n1)
        box=${box//[$' \u00a0']/} # sau "❯" là dấu cách không ngắt (U+00A0)
        if [[ $box =~ ^[0-9]+$ ]]; then send_keys "$1" -N "${#box}" BSpace; else send_keys "$1" C-s; STASHED=1; fi
        cleared=1
      fi
    elif [[ $scr != *"You can answer in a moment"* ]]; then
      return 0
    fi
    sleep 0.1
  done
  return 1
}
stash_note() {
  [ -z "${STASHED:-}" ] || echo "tin đang gõ dở ở $1 đã cất tạm — vào phiên bấm Ctrl-s để lấy lại"
}
# gõ nguyên văn rồi Enter (chờ để TUI nhận hết chữ trước Enter)
send_text() {
  send_keys "$1" -l "$2"
  sleep 0.5
  send_keys "$1" Enter
}
# phiên còn mở đang làm gì, bằng lời
open_state() { # <tên>
  case $(reg_state "$1") in
  "busy "*) echo "đang mở, đang chạy" ;;
  "idle "*) echo "đang mở, đang rảnh" ;;
  "waiting "*) echo "đang mở, đang chờ duyệt / trả lời" ;;
  *) echo "đang mở" ;;
  esac
}
# gửi tin vào phiên còn mở; hộp thoại đang mở nuốt mất tin → không gửi
send_msg() { # <tên> <tin>
  [[ $(reg_state "$1") != "waiting "* ]] || fail "$1 đang chờ duyệt / trả lời, gửi lúc này tin sẽ mất — xem: cakiem v $1 · duyệt / từ chối: cakiem yes $1 | cakiem no $1 · bỏ hộp thoại + gửi: cakiem e $1 '<tin>'"
  send_text "$1" "$2"
  echo "đã gửi vào $1 (đang bận → xếp hàng)"
}
# --- id phiên Claude đang chạy: sổ ~/.claude/sessions/<pid>.json (Claude Code ghi cho mọi phiên: VS Code, CLI, cakiem) ---
SESS=${CLAUDE_CONFIG_DIR:-$HOME/.claude}/sessions
# status "shell" = xong lượt, còn lệnh nền đang chạy → coi như idle (số lệnh nền đếm riêng bằng cmd_pids)
LIVE= # "pid<TAB>sessionId<TAB>entrypoint<TAB>name<TAB>status<TAB>epoch đổi status" của mọi phiên còn sống; nạp 1 lần bởi load_live
load_live() {
  local f pid
  LIVE=$(for f in "$SESS"/*.json; do
    [ -f "$f" ] || continue
    pid=${f##*/}
    pid=${pid%.json}
    [[ $pid =~ ^[0-9]+$ ]] && [ -d "/proc/$pid" ] || continue
    jq -r '[.pid, .sessionId, (.entrypoint // "?"), (.name // ""), (.status // "?" | if . == "shell" then "idle" else . end), ((.statusUpdatedAt // .startedAt // 0) / 1000 | floor)] | map(tostring) | @tsv' "$f" 2>/dev/null
  done)
}
# pid của claude trong phiên tmux cc-<tên>: pane chạy 'cakiem _run' (bash) → claude là con; phiên cũ: pane chính là claude
claude_pid() {
  local pp c
  pp=$(tmux display-message -p -t "=cc-$1:" '#{pane_pid}' 2>/dev/null) || return 0
  if [ -f "$SESS/$pp.json" ]; then echo "$pp"; return 0; fi
  for c in $(pgrep -P "$pp" 2>/dev/null); do
    [ -f "$SESS/$c.json" ] && { echo "$c"; return 0; }
  done
  return 0
}
# trạng thái Claude tự ghi trong sổ của phiên cakiem <tên>: "busy|idle|waiting <epoch ms lúc đổi>"; chưa có sổ → rỗng
reg_state() {
  local pid
  pid=$(claude_pid "$1")
  [ -z "$pid" ] || jq -r '"\(.status // "" | if . == "shell" then "idle" else . end) \(.statusUpdatedAt // 0)"' "$SESS/$pid.json" 2>/dev/null || true
}
# phiên <tên> có file hàng chờ: còn chờ thật không? Đã duyệt (busy) / từ chối (idle) SAU khi vào hàng → không
# (không có hook nào báo lúc bấm duyệt / Esc). Chỉ xét, không xoá file: hộp thoại kế có thể hiện ngay sau đó.
still_waiting() {
  local st ms
  read -r st ms < <(reg_state "$1") || return 0
  case $st in busy | idle) [ "$ms" -le "$(date -r "$STATE/wait/$1" +%s%3N 2>/dev/null || echo 0)" ] ;; *) return 0 ;; esac
}
# Claude chưa ghi sổ phiên sau BOOT_SEC giây = đứng ở hộp thoại khởi động (duyệt MCP, tin thư mục, đăng nhập…).
# Lúc đó chưa hook nào chạy → '_run' tự canh và báo (boot_watch), 'ls' tự tính từ tuổi phiên (status_of)
BOOT_SEC=15
# dòng chữ đầu tiên trên màn hình phiên (thường là tiêu đề hộp thoại)
boot_screen() { # <tên>
  tmux capture-pane -p -t "=cc-$1:" 2>/dev/null | sed 's/[─│╭╮╰╯]//g; s/^[[:space:]]*//; s/[[:space:]]*$//' | awk 'NF && !d { print; d = 1 }' || true
}
boot_watch() { # <tên> <thư mục>
  local scr
  sleep "$BOOT_SEC"
  tmux has-session -t "=cc-$1" 2>/dev/null && [ -z "$(claude_pid "$1")" ] || return 0
  scr=$(boot_screen "$1")
  notify "$1" "$2" "KẸT KHỞI ĐỘNG" "vào trả lời: cakiem a $1 — màn hình: ${scr:-(trống)}"
}
# các phiên khác (≠ pid $2) đang mở session id $1: "pid N (entrypoint, "tên")" nối bằng "; "
holders() {
  awk -F'\t' -v id="$1" -v me="${2:-}" '$2 == id && $1 != me { printf "%spid %s (%s, \"%s\")", (n++ ? "; " : ""), $1, $3, $4 }' <<<"$LIVE"
}
# dòng id cho 'ls': "└ id <uuid> · pid N" + cảnh báo trùng / lệch id đã lưu
id_lines() { # <tên> <thư mục> <đang chạy: 1|0>
  local common saved= pid= real= dup
  common=$(git_common "$2") && [ -f "$common/cct/$1" ] && saved=$(head -n1 "$common/cct/$1")
  if [ "$3" = 1 ]; then
    pid=$(claude_pid "$1")
    [ -n "$pid" ] && real=$(awk -F'\t' -v p="$pid" '$1 == p { print $2 }' <<<"$LIVE")
    if [ -n "$real" ]; then
      printf '\n    └ id %s · pid %s' "$real" "$pid"
      [ -n "$saved" ] && [ "$saved" != "$real" ] && printf ' (id đã lưu %s — phiên đã /clear hoặc đổi id)' "${saved:0:8}"
      dup=$(holders "$real" "$pid")
      [ -n "$dup" ] && printf '\n    └ ⚠ TRÙNG id: cùng phiên đang mở ở %s' "$dup"
    else
      printf '\n    └ id %s (chưa thấy trong %s)' "${saved:-?}" "$SESS"
    fi
  elif [ -n "$saved" ]; then
    printf '\n    └ id %s' "$saved"
    dup=$(holders "$saved")
    [ -n "$dup" ] && printf '\n    └ ⚠ id này đang mở ở %s — đừng "cakiem c" (sẽ thành 2 nơi cùng 1 phiên)' "$dup"
  fi
  return 0
}
# dòng phụ của 'ls' cho phiên <tên> ở <thư mục>: "└ việc: <prompt>" + "└ lần dừng gần nhất: MM-DD HH:MM:SS TRẠNG THÁI — lý do" (nếu có)
info_lines() {
  local common f
  common=$(git_common "$1") || return 0
  f="$common/cct/$2"
  [ -f "$f" ] && [ -n "$(sed -n 4p "$f")" ] && printf '\n    └ việc: %s' "$(sed -n 4p "$f" | cut -c1-110)"
  f="$common/cct/.$2.last"
  [ -f "$f" ] && printf '\n    └ lần dừng gần nhất: %s' "$(cut -c6- "$f" | sed "s/^\([0-9: -]*[0-9]\)  \(cc-\)\{0,1\}$2  /\1 /" | cut -c1-140)"
  return 0
}
fmt_dur() { # <giây> → 45s · 12m · 3h05m · 2 ngày 4h
  local t=$1
  [ "$t" -ge 0 ] || t=0
  if [ "$t" -lt 60 ]; then echo "${t}s"; elif [ "$t" -lt 3600 ]; then echo "$((t / 60))m"
  elif [ "$t" -lt 86400 ]; then printf '%dh%02dm\n' $((t / 3600)) $((t % 3600 / 60)); else echo "$((t / 86400)) ngày $((t % 86400 / 3600))h"; fi
}
# pid các lệnh Bash / lệnh nền mà claude <pid> đang chạy (shell của công cụ Bash, không tính MCP server / hook)
cmd_pids() {
  local c
  for c in $(pgrep -P "$1" 2>/dev/null); do
    if tr '\0' ' ' 2>/dev/null <"/proc/$c/cmdline" | grep -qE '__CLAUDE_CC_COMMAND_TEXT|shell-snapshots'; then echo "$c"; fi
  done
}
# status của phiên đang chạy (cần LIVE + mảng wq = waiting), đặt ST_ICON / ST (chữ) / ST_NOTE (thời gian) / ST_COLOR (mã ANSI)
status_of() { # <tên> <thư mục>
  local now pid st since common last born n=
  now=$(date +%s)
  pid=$(claude_pid "$1")
  IFS=$'\t' read -r st since < <(awk -F'\t' -v p="$pid" '$1 == p { print $5 "\t" $6 }' <<<"$LIVE") || true
  ST_NOTE=
  [ "${since:-0}" -gt 0 ] && ST_NOTE=$(fmt_dur $((now - since)))
  if [[ " ${wq[*]} " == *" $1 "* ]]; then
    ST_ICON=⏳ ST=$(sed -n 2p "$STATE/wait/$1") ST_COLOR='1;30;43' ST_NOTE=$(fmt_dur $((now - $(head -n1 "$STATE/wait/$1"))))
    return 0
  fi
  if [ -f "$STATE/hang/$1" ]; then
    ST_ICON=🔴 ST="NGHI TREO" ST_COLOR='1;37;41' ST_NOTE="im $(fmt_dur $((now - $(head -n1 "$STATE/hang/$1"))))"
    return 0
  fi
  case ${st:-} in
  busy) ST_ICON=🟢 ST="ĐANG CHẠY" ST_COLOR='1;30;42' ;;
  waiting) ST_ICON=⏳ ST="CHỜ ANH" ST_COLOR='1;30;43' ;;
  idle)
    last=
    common=$(git_common "$2") && [ -f "$common/cct/.$1.last" ] && last=$(<"$common/cct/.$1.last")
    case $last in
    *"  $1  LỖI — "*) ST_ICON=❌ ST="LỖI" ST_COLOR='1;37;41' ;;
    *"  $1  XONG — "*) ST_ICON=✅ ST="XONG" ST_COLOR='1;30;46' ;;
    *) ST_ICON=⚪ ST="RẢNH" ST_COLOR='1;30;47' ;;
    esac
    [ -n "$pid" ] && n=$(cmd_pids "$pid" | grep -c . || true)
    if [ "${n:-0}" -gt 0 ]; then
      ST_NOTE+=", còn $n lệnh nền đang chạy"
      [ "$ST" = LỖI ] || { ST_ICON=⏳ ST="CHỜ LỆNH NỀN" ST_COLOR='1;30;43'; } # hết lượt nhưng việc chưa xong: lệnh nền xong → Claude tự chạy tiếp
    fi
    ;;
  *)
    ST_ICON=❔ ST="KHÔNG RÕ" ST_COLOR='1;30;47'
    born=$(tmux display-message -p -t "=cc-$1:" '#{session_created}' 2>/dev/null) || born=
    if [ -z "$pid" ] && [ -n "$born" ] && [ $((now - born)) -ge "$BOOT_SEC" ]; then
      ST_ICON=🔴 ST="KẸT KHỞI ĐỘNG" ST_COLOR='1;37;41' ST_NOTE="$(fmt_dur $((now - born))), trả lời: cakiem a $1"
    fi
    ;;
  esac
}
# dòng đầu mỗi phiên của 'ls': "<icon> <tên>  status: <TRẠNG THÁI> (<thời gian>)"; terminal → tên đậm, status nền màu
head_line() { # <tên> <icon> <TRẠNG THÁI> <ghi chú> <màu>
  if [ -n "$HL" ] && [ -z "${NO_COLOR:-}" ]; then
    printf '%s \e[1m%s\e[0m  status: \e[%sm %s \e[0m%s' "$2" "$1" "$5" "$3" "${4:+ ($4)}"
  else
    printf '%s %s  status: %s%s' "$2" "$1" "$3" "${4:+ ($4)}"
  fi
}
attach() {
  tmux has-session -t "=$1" 2>/dev/null || fail "không có session $1 — xem 'cakiem ls'"
  if [ -n "${TMUX:-}" ]; then tmux switch-client -t "=$1"; else tmux attach -t "=$1"; fi
}

# id phiên Claude của mỗi tên: <git-common-dir>/cct/<tên> = dòng 1 uuid, dòng 2 thư mục, dòng 3 giờ tạo, dòng 4 prompt
# (trong .git → không commit; repo + worktree dùng chung; 'k' giữ file để 'c' mở lại)
new_id() {
  cat /proc/sys/kernel/random/uuid 2>/dev/null || uuidgen | tr 'A-Z' 'a-z'
}
# phiên đã đổi id (/clear, /resume) → lưu id mới để 'c' mở đúng cuộc chat đang dở
save_id() { # <tên> <thư mục> <uuid>
  local f
  is_uuid "$3" && f="$(git_common "$2")/cct/$1" && [ -f "$f" ] || return 0
  [ "$(head -n1 "$f")" != "$3" ] || return 0
  # chưa có lịch sử (vừa /clear, chưa nhắn gì) → không mở lại được, giữ id cũ
  ! compgen -G "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects/*/$3.jsonl" >/dev/null || sed -i "1s/.*/$3/" "$f"
}
is_uuid() {
  [[ $1 =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]]
}
# --from <src>: uuid nguyên văn, hoặc tên phiên cakiem (đang chạy / đã dừng) → id đã lưu
resolve_src() {
  local common
  if is_uuid "$1"; then
    echo "$1"
    return
  fi
  is_name "$1" || fail "--from cần tên phiên cakiem hoặc uuid: $1"
  common=$(git_common .) || fail "không ở trong git repo"
  [ -f "$common/cct/$1" ] || fail "không có id đã lưu của phiên $1 (phiên tạo trước khi có --from) — dùng uuid: cakiem --from <uuid> ..."
  head -n1 "$common/cct/$1"
}
# claude_title <tên cakiem> [uuid nguồn] → tên hiện trong Claude: "CAKIEM:<tên cakiem> <tên phiên nguồn>" (tên đặt tay, không có
# thì tên Claude tự đặt); nguồn cũng là phiên cakiem → bỏ tiền tố cũ; không có nguồn / nguồn chưa có tên → "CAKIEM:<tên cakiem>"
claude_title() {
  local t=
  [ -z "${2:-}" ] || t=$(cat "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/projects/*/"$2.jsonl" 2>/dev/null |
    grep -E '^\{"type":"(custom|ai)-title"' |
    jq -rn 'reduce inputs as $i ({}; if $i.type == "custom-title" then .c = $i.customTitle else .a = $i.aiTitle end) | .c // .a // ""' 2>/dev/null |
    sed -E 's/^CAKIEM:[a-z0-9-]+ ?//') || true
  printf 'CAKIEM:%s%s' "$1" "${t:+ $t}"
}
# trust_dir <thư mục>: thư mục nằm dưới CCT_TRUST_UNDER (mặc định $HOME) → ghi "đã tin" vào ~/.claude.json trước khi mở claude,
# để phiên nền không đứng ở hộp thoại 'Trust this folder?' (Claude Code ghi tin theo từng thư mục, không kế thừa thư mục cha).
# Ghi file tạm rồi mv (nguyên tử); Claude khác đang chạy có thể ghi đè lại sau đó, nhưng claude mới đã đọc lúc khởi động.
trust_dir() {
  local f=${CLAUDE_CONFIG_DIR:-$HOME}/.claude.json t under=${CCT_TRUST_UNDER:-$HOME}
  [ -n "$under" ] && [[ $1 == "$under"/* ]] || return 0
  [ -f "$f" ] || return 0
  ! jq -e --arg r "$1" '.projects[$r].hasTrustDialogAccepted == true' "$f" >/dev/null 2>&1 || return 0
  t=$(mktemp "$f.cct.XXXXXX") || return 0
  if jq --arg r "$1" '.projects[$r] = ((.projects[$r] // {}) + {hasTrustDialogAccepted: true})' "$f" >"$t" && [ -s "$t" ]; then
    mv "$t" "$f"
  else
    rm -f "$t"
    echo "cảnh báo: không ghi được 'đã tin' cho $1 — phiên có thể đứng ở 'Trust this folder?'" >&2
  fi
}
# start <tên> <thư mục> <uuid> <đối số claude…>: chạy claude trong tmux (qua '_run') + lưu id
start() {
  local name=$1 root=$2 id=$3 common
  shift 3
  common=$(git_common "$root") || fail "không ở trong git repo: $root"
  # -m 2 chạy bypassPermissions: lần đầu Claude hiện cảnh báo (mặc định "No, exit") → phiên nền đứng / thoát. Anh phải tự chấp nhận 1 lần.
  if [ "${CCT_MODE:-}" = 2 ] && ! jq -e '.skipDangerousModePermissionPrompt == true' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json" >/dev/null 2>&1 &&
    ! jq -e '.bypassPermissionsModeAccepted == true' "${CLAUDE_CONFIG_DIR:-$HOME}/.claude.json" >/dev/null 2>&1; then
    fail "-m 2 cần chấp nhận chế độ Bypass Permissions 1 lần: chạy 'claude --permission-mode bypassPermissions' ở terminal, chọn 'Yes, I accept', thoát (/exit) rồi chạy lại lệnh này"
  fi
  trust_dir "$root"
  tmux new-session -d -s "cc-$name" -e "CCT_TTY=${CCT_TTY:-1}" -e "CCT_PUSH=${CCT_PUSH:-1}" -e "CCT_PERMISSION_MODE=${CCT_PERMISSION_MODE:-acceptEdits}" -e "CCT_MODE=${CCT_MODE:-}" -c "$root" "$SELF" _run "$name" "$root" "$@"
  bind_keys
  watchdog_up
  mkdir -p "$common/cct"
  if [ -n "${CCT_MODE:-}" ]; then echo "$CCT_MODE" >"$common/cct/.$name.mode"; else rm -f "$common/cct/.$name.mode"; fi
  printf '%s\n%s\n%s\n%s\n' "$id" "$root" "$(date '+%F %T')" "${prompt:-}" >"$common/cct/$name"
}
# chờ claude lên (có trong sổ phiên), ≤ 5 giây; thoát ngay (cờ sai, chưa đăng nhập…) → 1
wait_up() {
  local _
  for _ in {1..50}; do
    tmux has-session -t "=cc-$1" 2>/dev/null || return 1
    [ -z "$(claude_pid "$1")" ] || return 0
    sleep 0.1
  done
}
# phiên khác đang làm / đang khởi động với đúng prompt này ở cùng thư mục → in tên (phiên đã xong lượt thì không tính)
same_prompt() { # <thư mục> <prompt>
  local f n st
  for f in "$(git_common "$1")/cct"/*; do
    [ -f "$f" ] && [ "$(sed -n 2p "$f")" = "$1" ] && [ "$(tail -n +4 "$f")" = "$2" ] || continue
    n=${f##*/}
    tmux has-session -t "=cc-$n" 2>/dev/null || continue
    st=$(reg_state "$n")
    [[ $st == "idle "* ]] || { echo "$n"; return 0; }
  done
}
# --- báo trạng thái khi phiên dừng (xong lượt / lỗi / chờ duyệt / chờ trả lời / thoát) ---
# Mỗi lần: 1 dòng vào $STATE/events.log (cakiem watch / cakiem log) + .<tên>.last của dự án (cakiem ls) + thông báo trên mọi
# client tmux đang mở: thanh trạng thái 10 s; CHỜ DUYỆT / CHỜ TRẢ LỜI → vào HÀNG CHỜ ($STATE/wait/<tên>): menu lần lượt
# trên mỗi client (_menuloop), Ctrl-b j / J, bộ đếm "cakiem: N chờ" trên thanh trạng thái. Phiên chạy tiếp / dừng → ra khỏi hàng.
STATE=${XDG_STATE_HOME:-$HOME/.local/state}/cct
# terminal thường đang ở dấu nhắc lệnh: shell là session leader + ở foreground (chạy vim / claude / server… → bỏ qua);
# con trực tiếp của một tmux server bất kỳ = cửa sổ tmux, kể cả phiên cakiem → bỏ qua (không hỏi tmux: có thể có server khác).
# Mỗi dòng: "<tty> <pid shell>"
plain_ttys() {
  ps -u "$(id -u)" -o pid=,ppid=,sess=,tpgid=,tty=,comm=,args= | awk '
    $6 ~ /^tmux/ { tmux[$1] = 1 }
    $1 == $3 && $1 == $4 && $5 ~ /^pts\// && $6 ~ /^(bash|zsh|fish)$/ && $0 !~ / -[a-z]*c / { tty[$5] = $2; pid[$5] = $1 }
    END { for (t in tty) if (!(tty[t] in tmux)) print "/dev/" t, pid[t] }' | sort
}
tty_write() { # <tty> <chữ>; terminal tắt nhận tin (g-w) → bỏ qua; bị Ctrl-S thì ghi sẽ treo → giới hạn 2 giây, không giữ hook
  [[ $(stat -c %A "$1" 2>/dev/null) == ?????w* ]] || return 1
  timeout 2 bash -c 'printf "\r\n%s\n" "$1" >"$2"' _ "$2" "$1" 2>/dev/null
}
# đã trả lời (ở bất kỳ đâu) → báo ở các terminal thường đã in câu hỏi ($STATE/tty/<tên>); chữ đã in không rút lại được
tty_done() { # <tên>
  local f=$STATE/tty/$1 t _
  mv "$f" "$f.$$" 2>/dev/null || return 0 # nhiều nơi cùng gọi → chỉ báo 1 lần
  plain_ttys | while read -r t _; do
    if grep -qxF "$t" "$f.$$"; then tty_write "$t" "✅ cakiem $1: câu hỏi trên đã được trả lời — khỏi làm gì"$'\r' || true; fi
  done
  rm -f "$f.$$"
}
# in vào các terminal thường đang đứng trong cùng dự án (repo + worktree). Tắt: 'chmod g-w $(tty)' (terminal đó, = mesg n) hoặc mở phiên với CCT_TTY=0 (phiên đó).
# các dòng "trả lời thế nào" cho phiên đang chờ (cakiem v + terminal thường)
reply_hint() { # <tên> <TRẠNG THÁI> [lựa chọn…]
  local n=$1 i=1 o keys=
  case $2 in
  "CHỜ DUYỆT") printf '   duyệt: cakiem yes %s · từ chối: cakiem no %s · xem đủ: cakiem a %s\n' "$n" "$n" "$n" ;;
  "CHỜ TRẢ LỜI")
    for o in "${@:3}"; do
      printf '   %s. %s → cakiem r %s %sEnter\n' "$i" "$o" "$n" "$keys"
      keys+="Down "
      i=$((i + 1))
    done
    printf '   xem: cakiem v %s · vào phiên: cakiem a %s\n' "$n" "$n"
    ;;
  *) printf '   vào phiên để trả lời: cakiem a %s\n' "$n" ;;
  esac
}
tty_print() { # <tên> <thư mục> <TRẠNG THÁI> <lý do> [lựa chọn…]
  local n=$1 st=$3 text t pid common
  common=$(git_common "$2") || return 0
  set -- "$1" "${@:3}"
  [ "$(tmux show-environment -t "=cc-$n:" CCT_TTY 2>/dev/null)" != CCT_TTY=0 ] || return 0
  text="⏳ cakiem $n · $st — $3"
  case $st in
  "CHỜ DUYỆT" | "CHỜ TRẢ LỜI" | "CHỜ") text+=$'\n'$(reply_hint "$n" "$st" "${@:4}") ;;
  "NGHI TREO" | "KẸT KHỞI ĐỘNG") text="🔴${text#⏳}"$'\n'"   xem: cakiem v $n · vào phiên: cakiem a $n · dừng: cakiem k $n" ;;
  "CHỜ ĐẨY") text="❌${text#⏳}"$'\n'"   gỡ xong: cakiem push" ;;
  "LỖI")
    text="❌${text#⏳}"
    if [[ $3 == "claude thoát"* ]]; then text+=$'\n'"   mở lại: cakiem c $n"; else text+=$'\n'"   xem: cakiem v $n · vào phiên: cakiem a $n"; fi
    ;;
  *) return 0 ;;
  esac
  # lý do lấy từ lệnh / câu hỏi của Claude → bỏ ký tự điều khiển (ESC, C1) trước khi in ra terminal
  text=$(printf '%s' "$text" | tr -d '\000-\010\013-\037\177' | LC_ALL=C sed $'s/\xc2[\x80-\x9f]//g; s/$/\r/')
  mkdir -p "$STATE/tty"
  rm -f "$STATE/tty/$n"
  plain_ttys | while read -r t pid; do
    [ "$(git_common "$(readlink "/proc/$pid/cwd")")" = "$common" ] || continue
    tty_write "$t" "$text" || continue
    case $st in "CHỜ DUYỆT" | "CHỜ TRẢ LỜI") echo "$t" >>"$STATE/tty/$n" ;; esac
  done
}
notify() { # <tên> <thư mục> <TRẠNG THÁI> <lý do> [lựa chọn của câu hỏi…]
  local line msg common c dur=10000 reason=${4//$'\n'/ }
  reason=${reason:0:200}
  line="$(date '+%F %T')  $1  $3 — $reason"
  mkdir -p "$STATE"
  printf '%s  [%s]\n' "$line" "$2" >>"$STATE/events.log"
  # treo ≠ dừng, đẩy ≠ dừng → giữ lần dừng gần nhất
  if [[ $3 != "NGHI TREO" && $3 != "KẸT KHỞI ĐỘNG" && $3 != *ĐẨY ]] && common=$(git_common "$2"); then
    mkdir -p "$common/cct"
    printf '%s\n' "$line" >"$common/cct/.$1.last"
  fi
  tty_print "$1" "$2" "$3" "$reason" "${@:5}" || true
  msg="cakiem $1 · $3 — ${reason:0:120}"
  case $3 in
  "CHỜ DUYỆT" | "CHỜ TRẢ LỜI")
    enqueue "$1" "$3" "$reason" "$2" "${@:5}"
    return 0
    ;;
  "NGHI TREO" | "KẸT KHỞI ĐỘNG" | "CHỜ ĐẨY") dur=0 ;; # giữ tới khi bấm phím
  "ĐÃ ĐẨY" | "HOÃN ĐẨY") ;;          # chỉ báo, không đụng hàng chờ của phiên
  "CHỜ") ;;
  *) unwait "$1" ;; # XONG / CHỜ LỆNH NỀN / LỖI / ĐÃ THOÁT / ĐÃ DỪNG → không còn chờ
  esac
  tmux list-clients -F '#{client_name}' 2>/dev/null | while read -r c; do
    tmux display-message -l -c "$c" -d "$dur" "$msg" 2>/dev/null || true
  done
}
# --- đẩy lên remote (cakiem push; tự chạy khi phiên XONG). Claude trong phiên không push: script đẩy, không bao giờ force.
# Remote có commit mới → rebase khi an toàn; xung đột → huỷ rebase, máy giữ nguyên, báo CHỜ ĐẨY.
# Mã thoát: 0 đã đẩy / không có gì / tắt (CCT_PUSH=0) / chưa có upstream · 3 hoãn (Claude khác còn chạy, file chưa commit) · 2 cần người
# pid Claude khác đang bận / chờ trong <thư mục> (trừ Claude đang gọi lệnh này)
others_active() { # <thư mục>
  local anc=" " p=$$ pid c
  while [ "${p:-0}" -gt 1 ]; do
    anc+="$p "
    p=$(ps -o ppid= -p "$p" 2>/dev/null | tr -d ' ')
  done
  load_live
  for pid in $(awk -F'\t' '$5 == "busy" || $5 == "waiting" { print $1 }' <<<"$LIVE"); do
    [[ $anc != *" $pid "* ]] || continue
    c=$(readlink "/proc/$pid/cwd" 2>/dev/null) || continue
    [[ $c == "$1" || $c == "$1"/* ]] && printf 'pid %s ' "$pid"
  done
  return 0
}
# kết quả: PUSH_ST (ĐÃ ĐẨY | HOÃN ĐẨY | CHỜ ĐẨY | rỗng = không báo) + PUSH_MSG
push_branch() { # <thư mục> <tệp log kiểm tra>
  local up rem br ahead behind busy dirty lf rf out files try chk=${CCT_PUSH_CHECK:-} gd
  PUSH_ST= PUSH_MSG=
  [ "${CCT_PUSH:-1}" != 0 ] || { PUSH_MSG="tắt (CCT_PUSH=0)"; return 0; }
  cd "$1" || { PUSH_ST="CHỜ ĐẨY" PUSH_MSG="không vào được $1"; return 2; }
  export GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND="ssh -o BatchMode=yes"
  up=$(git rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null) ||
    { PUSH_MSG="nhánh $(git branch --show-current) chưa có upstream — không đẩy (đặt 1 lần: git push -u origin <nhánh>)"; return 0; }
  rem=${up%%/*} br=${up#*/}
  gd=$(git rev-parse --git-dir)
  if [ -d "$gd/rebase-merge" ] || [ -d "$gd/rebase-apply" ] || [ -f "$gd/MERGE_HEAD" ]; then
    PUSH_ST="CHỜ ĐẨY" PUSH_MSG="đang dở rebase / merge — làm xong (hoặc --abort) rồi: cakiem push"
    return 2
  fi
  for try in 1 2; do # lần 2: remote vừa đổi giữa fetch và push
    out=$(timeout 120 git fetch --quiet "$rem" 2>&1) || { PUSH_ST="CHỜ ĐẨY" PUSH_MSG="fetch lỗi: $out"; return 2; }
    ahead=$(git rev-list --count "$up..HEAD") behind=$(git rev-list --count "HEAD..$up")
    [ "$ahead" -gt 0 ] || return 0
    if [ "$behind" -gt 0 ]; then
      busy=$(others_active "$1")
      if [ -n "$busy" ]; then
        PUSH_ST="HOÃN ĐẨY" PUSH_MSG="remote có $behind commit mới, cần rebase nhưng Claude khác còn chạy ở đây (${busy% }) — phiên cuối XONG sẽ đẩy, hoặc: cakiem push"
        return 3
      fi
      dirty=$(git status --porcelain --untracked-files=no | cut -c4- | head -5 | paste -sd' ')
      if [ -n "$dirty" ]; then
        PUSH_ST="HOÃN ĐẨY" PUSH_MSG="remote có $behind commit mới, cần rebase nhưng còn file chưa commit ($dirty) — commit / bỏ rồi: cakiem push"
        return 3
      fi
      lf=$(git diff --name-only "$up...HEAD") rf=$(git diff --name-only "HEAD...$up")
      if ! out=$(git rebase --quiet "$up" 2>&1); then
        files=$(git diff --name-only --diff-filter=U | head -5 | paste -sd' ')
        git rebase --abort >/dev/null 2>&1 || true
        PUSH_ST="CHỜ ĐẨY" PUSH_MSG="xung đột khi rebase lên $up (${files:-${out:0:80}}) — đã huỷ rebase, máy giữ nguyên; gỡ tay: git pull --rebase rồi cakiem push"
        return 2
      fi
      # cả hai phía cùng sửa code → kiểm nhanh trước khi đẩy (test đầy đủ vẫn theo quy ước phase)
      if [ -z "$chk" ] && [ -f code/package.json ] && grep -q '^code/' <<<"$lf" && grep -q '^code/' <<<"$rf"; then
        chk='cd code && pnpm exec tsc --noEmit && pnpm lint'
      fi
      if [ -n "$chk" ] && ! bash -c "$chk" >"$2" 2>&1; then
        PUSH_ST="CHỜ ĐẨY" PUSH_MSG="đã rebase lên $up nhưng kiểm tra lỗi ($chk; log $2) — sửa, commit rồi: cakiem push"
        return 2
      fi
    fi
    if out=$(timeout 120 git push --quiet "$rem" "HEAD:refs/heads/$br" 2>&1); then
      PUSH_ST="ĐÃ ĐẨY" PUSH_MSG="$ahead commit lên $up"
      [ "$behind" -eq 0 ] || PUSH_MSG+=" (đã rebase trên $behind commit mới của remote)"
      return 0
    fi
  done
  PUSH_ST="CHỜ ĐẨY" PUSH_MSG="push bị từ chối: ${out:0:150}"
  return 2
}
push_run() { # <tên báo> <thư mục>; khoá theo dự án: các phiên cùng xong không đẩy chồng nhau
  local common rc=0
  common=$(git_common "$2") || fail "$2 không phải git repo"
  mkdir -p "$common/cct" "$STATE"
  exec 8>"$common/cct/.push.lock"
  flock -w 900 8 || fail "đợi khoá đẩy quá 15 phút ($common/cct/.push.lock)"
  push_branch "$2" "$STATE/push-check.log" || rc=$?
  exec 8>&-
  [ -z "$PUSH_ST" ] || notify "$1" "$2" "$PUSH_ST" "$PUSH_MSG" || true
  echo "${PUSH_ST:-không đẩy}${PUSH_MSG:+ — $PUSH_MSG}"
  return $rc
}
# --- hàng chờ: $STATE/wait/<tên> = dòng 1 epoch lúc bắt đầu chờ · 2 TRẠNG THÁI · 3 mô tả · 4 thư mục · 5+ lựa chọn ---
enqueue() { # <tên> <TRẠNG THÁI> <mô tả> <thư mục> [lựa chọn…]
  local f=$STATE/wait/$1 ts c
  mkdir -p "$STATE/wait"
  ts=
  if [ -f "$f" ] && still_waiting "$1"; then ts=$(head -n1 "$f"); fi # hỏi tiếp khi đang chờ → giữ chỗ cũ trong hàng
  [[ $ts =~ ^[0-9]+$ ]] || ts=$(date +%s)
  printf '%s\n%s\n%s\n%s\n' "$ts" "$2" "$3" "$4" >"$f"
  [ $# -gt 4 ] && printf '%s\n' "${@:5}" >>"$f"
  status_count
  bind_keys
  while read -r c; do # mỗi client 1 vòng menu (đang chạy thì vòng đó tự nhặt phiên mới)
    "$SELF" _menuloop "$c" </dev/null >/dev/null 2>&1 &
  done < <(tmux list-clients -F '#{client_name}' 2>/dev/null)
}
# mã của yêu cầu đang chờ (ms lúc vào hàng): phiên hỏi câu khác → mã khác
req_id() { # <tên>
  date -r "$STATE/wait/$1" +%s%3N 2>/dev/null || true
}
unwait() { # <tên>
  [ -f "$STATE/wait/$1" ] || return 0
  rm -f "$STATE/wait/$1"
  tty_done "$1"
  status_count
}
# tên các phiên đang chờ, chờ lâu nhất trước; dọn file của phiên không còn
waiting() {
  local f n
  for f in "$STATE/wait"/*; do
    [ -f "$f" ] || continue
    n=${f##*/}
    if ! tmux has-session -t "=cc-$n" 2>/dev/null; then
      rm -f "$f"
    elif still_waiting "$n"; then
      printf '%s %s\n' "$(head -n1 "$f")" "$n"
    fi
  done | sort -n | awk '{ print $2 }'
}
# dự án (.git chung) mà client đang đứng: thư mục hiện tại của pane; ngoài git repo → thư mục gốc của session tmux
client_common() { # <client>
  local cur root
  IFS=$'\t' read -r cur root < <(tmux list-clients -F $'#{client_name}\t#{pane_current_path}\t#{session_path}' 2>/dev/null |
    awk -F'\t' -v c="$1" '$1 == c { print $2 "\t" $3 }') || true
  git_common "${cur:-/}" || git_common "${root:-/}" || true
}
# như waiting, chỉ các phiên cùng dự án với client
waiting_here() { # <client>
  local n here
  here=$(client_common "$1")
  waiting | while read -r n; do
    [ "$(git_common "$(sed -n 4p "$STATE/wait/$n")")" != "$here" ] || echo "$n"
  done
}
# "cakiem: N chờ" ở đầu status-right (option @cct_status; chèn #{@cct_status} vào status-right một lần)
status_count() {
  local n sr
  n=$(waiting | grep -c . || true)
  tmux set -g @cct_status "$([ "$n" -gt 0 ] && printf '⏳ cakiem: %s chờ · Ctrl-b j ' "$n")" 2>/dev/null || return 0
  sr=$(tmux show -gv status-right 2>/dev/null || true)
  if [[ $sr != *'@cct_status'* ]]; then
    tmux set -g status-right "#{@cct_status}$sr"
    tmux set -g status-right-length 90
  fi
  tmux refresh-client -S 2>/dev/null || true
}
# Ctrl-b j → phiên chờ lâu nhất (bấm lại → phiên kế) · Ctrl-b J → menu mọi phiên đang chờ; gắn lại mỗi lần
bind_keys() {
  tmux bind-key -T prefix j run-shell "'$SELF' _jump '#{client_name}' || true" 2>/dev/null || true
  tmux bind-key -T prefix J run-shell -b "'$SELF' _choose '#{client_name}' || true" 2>/dev/null || true
}
# chữ hiện trong menu tmux: '#' là ký tự format → '##'; nhãn mở đầu '-' = mục bị khoá → thêm dấu cách
fmt_esc() {
  local x=${1//#/##}
  [[ $x == -* ]] && x=" $x"
  printf '%s' "$x"
}
# MENU (mảng) cho phiên <tên> đang chờ; mỗi mục ghi lựa chọn vào @cct_pick_<key> để _menuloop biết đi tiếp thế nào
build_menu() { # <tên> <key client> <popup-marker> <client>
  local name=$1 k=$2 mk=$3 f=$STATE/wait/$1 st desc i=1 n cmd c pick ans
  pick="set -g @cct_pick_$k"
  ans="run-shell -b \"'$SELF' _pick '$4' $name $(req_id "$name")" # trả lời qua cakiem (dọn ô nhập, kiểm tra phiên đã nhận); nơi dùng thêm "|| true" (xem watchdog_up)
  { read -r _; read -r st; read -r desc; read -r _; } <"$f"
  mapfile -t OPTS < <(tail -n +5 "$f")
  MENU=("-$(fmt_esc "${desc:0:76}")" "" "" "")
  MENU+=("Để sau (phiên kế)" q "$pick q")
  MENU+=("Vào phiên $name (quay lại: Ctrl-b L)" o "switch-client -t =cc-$name ; $pick o")
  MENU+=("Xem màn hình (popup, q đóng)" v "$pick v ; display-popup -w 90% -h 85% -E \"touch '$mk'; '$SELF' v $name 300 | less -R +G; rm -f '$mk'\"")
  MENU+=("")
  if [ "$st" = "CHỜ DUYỆT" ]; then
    MENU+=("Duyệt" 1 "$ans yes $name || true\" ; $pick a")
    MENU+=("Từ chối (Esc)" x "$ans no $name || true\" ; $pick a")
  else # lựa chọn thứ i = Down × (i-1) + Enter
    for c in "${OPTS[@]}"; do
      cmd="$ans r $name"
      for ((n = 1; n < i; n++)); do cmd+=" Down"; done
      MENU+=("$i. $(fmt_esc "${c:0:56}")" "$i" "$cmd Enter || true\" ; $pick a")
      i=$((i + 1))
      [ $i -le 9 ] || break
    done
  fi
  MENU_ST=$st
}
# --- canh treo: 1 tiến trình '_watchdog' / máy (chạy trong tmux server), mỗi phút xem mọi phiên cc-* ---
# Phiên đang chạy, hoặc rảnh mà còn lệnh nền, im ≥ CCT_HANG_MIN phút → $STATE/hang/<tên> (dòng 1 = epoch lần cuối còn
# động) + báo NGHI TREO 1 lần; động lại → xoá. "Im" = không ghi lịch sử / output lệnh nền VÀ lệnh con gần như không tốn CPU.
# Chỉ báo, không tự khởi động lại (test / build / server có thể im lâu mà vẫn đúng).
HANG_MIN=${CCT_HANG_MIN:-15}
HANG_TICK=${CCT_HANG_TICK:-60}
watchdog_up() {
  local p
  p=$(cat "$STATE/watchdog.pid" 2>/dev/null || true)
  if [ -n "$p" ] && tr '\0' ' ' 2>/dev/null <"/proc/$p/cmdline" | grep -q ' _watchdog'; then
    [ "$SELF" -nt "$STATE/watchdog.pid" ] || return 0
    kill "$p" 2>/dev/null || true # script mới cài → thay tiến trình canh đang chạy bản cũ
  fi
  # "|| true": lệnh run-shell thoát ≠ 0 (bị thay → 143) thì tmux in "… returned 143" đè lên cửa sổ đang dùng (view-mode)
  tmux run-shell -b "CCT_HANG_MIN=$HANG_MIN CCT_HANG_TICK=$HANG_TICK XDG_STATE_HOME='${STATE%/cct}' '$SELF' _watchdog >/dev/null 2>&1 || true" 2>/dev/null || true
}
# lần ghi mới nhất (epoch) của phiên <uuid>: lịch sử chat + subagent + output lệnh nền
last_write() {
  find -L "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/projects/*/"$1.jsonl" "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/projects/*/"$1" \
    "${TMPDIR:-/tmp}/claude-$(id -u)"/*/"$1"/tasks -type f -printf '%T@\n' 2>/dev/null | sort -n | tail -n1 | cut -d. -f1 || true
}
# tổng CPU (tick) của các tiến trình <pid…> + con cháu
cpu_ticks() {
  local all="$*" kids="$*"
  while [ -n "$kids" ]; do
    kids=$(pgrep -P "$(tr -s ' \n' ',' <<<"$kids" | sed 's/^,//; s/,$//')" 2>/dev/null | tr '\n' ' ' || true)
    all+=" $kids"
  done
  for kids in $all; do cat "/proc/$kids/stat" 2>/dev/null || true; done | sed 's/^.*) //' | awk '{ s += $12 + $13 + $14 + $15 } END { print s + 0 }'
}
# hook của Claude Code chỉ gắn vào phiên cakiem (--settings), gọi lại 'cakiem _hook <tên> <thư mục>' (JSON qua stdin)
hook_settings() {
  local cmd clr
  cmd="$(printf '%q ' "$SELF" _hook "$1" "$2")"
  clr="$(printf '%q ' "$SELF" _clear "$1")" # phiên chạy tiếp (sau khi được duyệt / trả lời / anh gõ) → ra khỏi hàng chờ
  jq -cn --arg c "$cmd" --arg r "$clr" '{hooks: {
    PostToolUse: [{hooks: [{type: "command", command: $r}]}],
    UserPromptSubmit: [{hooks: [{type: "command", command: $r}]}],
    Stop: [{hooks: [{type: "command", command: $c}]}],
    StopFailure: [{hooks: [{type: "command", command: $c}]}],
    PermissionRequest: [{hooks: [{type: "command", command: $c}]}],
    PreToolUse: [{matcher: "AskUserQuestion", hooks: [{type: "command", command: $c}]}],
    Notification: [{hooks: [{type: "command", command: $c}]}],
    SessionEnd: [{hooks: [{type: "command", command: $c}]}]}}'
}

# dừng hẳn phiên đang mở; lưu id thật trước để mở lại được
stop_session() { # <tên> <lệnh gọi>
  local root pid
  root=$(tmux display-message -p -t "=cc-$1:" '#{session_path}')
  pid=$(claude_pid "$1")
  [ -z "$pid" ] || save_id "$1" "$root" "$(jq -r .sessionId "$SESS/$pid.json" 2>/dev/null)"
  notify "$1" "$root" "ĐÃ DỪNG" "$2 (người dùng dừng)"
  tmux kill-session -t "=cc-$1" && echo "đã dừng $1"
}
# 'clear' được phiên này không (cần common): đã dừng, hoặc mở mà XONG / RẢNH và không còn lệnh nền. 1 = không, lý do ở WHY
can_clear() { # <tên>
  local root pid
  WHY= ST=
  tmux has-session -t "=cc-$1" 2>/dev/null || return 0
  root=$(tmux display-message -p -t "=cc-$1:" '#{session_path}')
  if [ "$(git_common "$root" || true)" != "$common" ]; then WHY="đang mở ở dự án khác: $root"; return 1; fi
  load_live
  mapfile -t wq < <(waiting)
  status_of "$1" "$root"
  case $ST in XONG | RẢNH) ;; *) WHY=$ST; return 1 ;; esac
  pid=$(claude_pid "$1")
  if [ -n "$(cmd_pids "$pid")" ]; then WHY="$ST, còn lệnh nền đang chạy"; return 1; fi
}
# id của phiên đã lưu <tên> như 'ls' in ra: đang mở → id thật (đổi sau /clear), không thì id đã lưu
cur_id() { # <tên>
  local pid id=
  pid=$(claude_pid "$1")
  [ -z "$pid" ] || id=$(jq -r '.sessionId // empty' "$SESS/$pid.json" 2>/dev/null) || true
  echo "${id:-$(head -n1 "$common/cct/$1")}"
}

# --- cập nhật: gói + SHA256SUMS ở GitHub Release mới nhất của repo công khai; tên gói trong SHA256SUMS cho biết số mới nhất ---
newer() { [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -n1)" = "$1" ]; } # $1 mới hơn $2
UPDATE_URL=${CCT_UPDATE_URL:-https://github.com/chonthieng/ai-cakiem/releases/latest/download}
SUMS_RE='^[0-9a-f]{64} [ *]cakiem-[0-9]+(\.[0-9]+)+\.tar\.gz$'
# nhắc có bản mới, sau 'ls' và khi mở phiên: chỉ in ở terminal, chỉ bản đã cài. Đọc số đã lưu ở $STATE/latest rồi thôi;
# file cũ quá 1 ngày → hỏi mạng ở nền, lần gọi sau mới thấy. Tắt: CCT_UPDATE_CHECK=0. Không bao giờ làm hỏng lệnh chính.
update_notice() {
  local f=$STATE/latest at new=
  [ -t 1 ] && [ -n "$CAKIEM_VERSION" ] && [ "${CCT_UPDATE_CHECK:-1}" != 0 ] || return 0
  at=$(date -r "$f" +%s 2>/dev/null) || at=0
  if [ $(($(date +%s) - at)) -ge 86400 ]; then
    { mkdir -p "$STATE" && touch "$f"; } 2>/dev/null || return 0 # đánh dấu trước: mất mạng cũng chỉ thử 1 lần / ngày
    trap '' HUP # terminal đóng ngay sau 'ls' thì tiến trình nền chết trước khi kịp setsid
    setsid "$SELF" _latest </dev/null >/dev/null 2>&1 &
    trap - HUP
  fi
  new=$(head -n1 "$f" 2>/dev/null) || return 0
  [[ $new =~ ^[0-9]+(\.[0-9]+)+$ ]] && newer "$new" "$CAKIEM_VERSION" || return 0
  printf '\ncó bản mới: %s → %s — cập nhật: %s update\n' "$CAKIEM_VERSION" "$new" "$PROG"
}
do_update() { # [--check] [--yes]
  local check= yes= a cur new sum file line f pkg ans
  local url=$UPDATE_URL
  for a in "$@"; do
    case $a in
    --check) check=1 ;;
    --yes | -y) yes=1 ;;
    *) usage ;;
    esac
  done
  [ -z "$check" ] || [ -z "$yes" ] || usage
  command -v curl >/dev/null || fail "cần curl để cập nhật"
  cur=$(version)
  UPD=$(mktemp -d) # biến toàn cục: trap chạy lúc thoát
  trap 'rm -rf "$UPD"' EXIT
  curl -fsSL --retry 2 --connect-timeout 10 --max-time 60 -o "$UPD/SHA256SUMS" "$url/SHA256SUMS" ||
    fail "không tải được thông tin bản mới ($url) — kiểm tra mạng rồi thử lại. Vẫn dùng bản $cur"
  line=$(grep -m1 -E "$SUMS_RE" "$UPD/SHA256SUMS") || fail "SHA256SUMS của bản mới không đúng dạng. Vẫn dùng bản $cur"
  sum=${line%% *} file=${line#*[ ][ *]}
  new=${file#cakiem-} new=${new%.tar.gz}
  if ! newer "$new" "$cur"; then
    echo "đang là bản mới nhất ($cur)"
    return 0
  fi
  if [ -n "$check" ]; then
    echo "có bản mới: $cur → $new — cập nhật: $PROG update"
    return 0
  fi
  [ -n "$CAKIEM_VERSION" ] || fail "đang chạy thẳng từ repo — lên bản mới bằng: git pull && code/install.sh"
  [ -n "$yes" ] || [ -t 0 ] || fail "cần trả lời y/N — chạy trong terminal, hoặc: $PROG update --yes"
  curl -fsSL --retry 2 --connect-timeout 10 --max-time 300 -o "$UPD/$file" "$url/$file" || fail "không tải được $file. Vẫn dùng bản $cur"
  (cd "$UPD" && echo "$sum  $file" | sha256sum -c --quiet - >/dev/null 2>&1) || fail "$file sai checksum (tải hỏng hoặc bị sửa), chưa cài gì. Vẫn dùng bản $cur"
  tar -xzf "$UPD/$file" -C "$UPD" --no-same-owner 2>/dev/null || fail "không giải nén được $file. Vẫn dùng bản $cur"
  pkg=$UPD/cakiem-$new
  [ -f "$pkg/code/install.sh" ] && [ "$(tr -d '[:space:]' 2>/dev/null <"$pkg/VERSION")" = "$new" ] || fail "gói $file thiếu file hoặc sai số phiên bản. Vẫn dùng bản $cur"
  for f in "$pkg"/code/*.sh; do
    bash -n "$f" 2>/dev/null || fail "script trong bản $new bị lỗi (${f##*/}), chưa cài gì. Vẫn dùng bản $cur"
  done
  echo "cập nhật: $cur → $new"
  if [ -z "$yes" ]; then
    read -r -p "cài bản $new? [y/N] " ans || ans=
    [[ $ans == [yY] ]] || { echo "không cập nhật"; return 0; }
  fi
  bash "$pkg/code/install.sh" >"$UPD/install.log" 2>&1 || fail "cài lỗi: $(tail -n1 "$UPD/install.log") — chạy lại: $PROG update"
  echo "đã cập nhật lên $new (phiên đang chạy vẫn chạy)"
}

[ $# -ge 1 ] || show_help
# -m <chế độ> đứng đầu: 1 luôn hỏi · 2 cho phép hết + tự chọn phương án tối ưu (không hỏi)
case $1 in
-m | --mode)
  [ $# -ge 2 ] || fail "dùng: $PROG -m <1|2> …"
  CCT_MODE=$(mode_of "$2") || fail "chế độ không hợp lệ: $2 — 1 luôn hỏi · 2 cho phép hết + tự chọn"
  export CCT_MODE
  shift 2
  ;;
-m[12]) CCT_MODE=${1#-m} && export CCT_MODE && shift ;;
esac
[ $# -ge 1 ] || show_help
CMD=$1
if [ "$1" = guard ]; then # canh chuỗi phiên khi không có người trông: script riêng (code/guard.sh)
  command -v cct-guard >/dev/null || fail "chưa cài cct-guard — ở gốc repo ai-cakiem: code/install.sh"
  exec cct-guard "${@:2}"
fi
case $1 in # tên dài → tên ngắn
attach) set -- a "${@:2}" ;;
view) set -- v "${@:2}" ;;
kill | stop) set -- k "${@:2}" ;;
status) set -- ls "${@:2}" ;;
esac
case $1 in # đối số tên (sau lệnh con) chấp nhận cả dạng tmux "cc-<tên>"
ls | a | k | v | show | s | send | e | edit | r | reply | yes | no | c | continue | --from) [ $# -lt 2 ] || set -- "$1" "$(short "$2")" "${@:3}" ;;
esac
case $1 in
ls)
  [ $# -le 2 ] || usage
  scope=${2:-} only= # only: chỉ xem 1 phiên
  if is_name "$scope"; then only=$scope scope=; fi
  case $scope in
  "" | -p | --project) common=$(git_common .) || scope=--all ;; # ngoài git repo → như --all
  -a | --all) scope=--all ;;
  *) usage ;;
  esac
  found=0
  load_live
  mapfile -t wq < <(waiting)
  watchdog_up
  declare -A row_wait=()
  rows=()
  HL= # có tô màu không; xét ở đây vì head_line chạy trong $(…), ở đó stdout không phải terminal
  [ ! -t 1 ] || HL=1
  while IFS=$'\t' read -r sname spath screated; do
    [[ $sname == cc-* ]] || continue
    if [ -n "$only" ]; then # tên phiên đang mở là duy nhất trên máy → không xét dự án
      [ "$sname" = "cc-$only" ] || continue
    elif [ "$scope" != --all ]; then
      [ "$(git_common "$spath" || true)" = "$common" ] || continue
    fi
    found=1
    n=${sname#cc-}
    status_of "$n" "$spath"
    row=$(printf '%s\n    └ %s  (tạo %s)%s%s' "$(head_line "$n" "$ST_ICON" "$ST" "$ST_NOTE" "$ST_COLOR")" "$spath" "$screated" "$(id_lines "$n" "$spath" 1)" "$(info_lines "$spath" "$n")")
    if [[ " ${wq[*]} " == *" $n "* ]]; then row_wait[$n]=$row; else rows+=("$row"); fi
  done < <(tmux ls -F $'#{session_name}\t#{session_path}\t#{t:session_created}' 2>/dev/null || true)
  # phiên đang chờ anh lên đầu, theo thứ tự hàng chờ (chờ lâu nhất trước)
  if [ ${#row_wait[@]} -gt 0 ]; then
    echo "ĐANG CHỜ ANH (${#row_wait[@]}) — tmux: menu / Ctrl-b j · Ctrl-b J; chat: /cakiem r <tên> …"
    for n in "${wq[@]}"; do
      [ -z "${row_wait[$n]:-}" ] || printf '%s\n' "${row_wait[$n]}"
    done
    [ ${#rows[@]} -eq 0 ] || echo "KHÁC"
  fi
  for r in "${rows[@]}"; do printf '%s\n' "$r"; done
  # phiên đã dừng nhưng còn id (chỉ dự án hiện tại) → mở lại bằng 'cakiem c'
  if [ "$scope" != --all ] && [ -d "$common/cct" ]; then
    for f in "$common/cct"/*; do
      [ -f "$f" ] || continue
      sname=${f##*/}
      [ -z "$only" ] || [ "$sname" = "$only" ] || continue
      ! tmux has-session -t "=cc-$sname" 2>/dev/null || continue
      { read -r _; read -r spath; read -r screated; } <"$f"
      found=1
      printf '%s\n    └ %s  (tạo %s) — mở lại: cakiem c %s · xoá: cakiem clear %s%s%s\n' "$(head_line "$sname" ⏹ "ĐÃ DỪNG" "" 2)" "$spath" "$screated" "$sname" "$sname" "$(id_lines "$sname" "$spath" 0)" "$(info_lines "$spath" "$sname")"
    done
  fi
  if [ -n "$only" ]; then # cảnh báo trùng của phiên này đã nằm trong id_lines
    [ $found -eq 1 ] || fail "không có phiên $only — xem '$PROG ls --all'"
    exit 0
  fi
  # kiểm tra trùng trên mọi phiên Claude của máy (VS Code, CLI, cakiem): 1 session id mở ở ≥ 2 tiến trình
  dups=$(awk -F'\t' 'NF { n[$2]++; p[$2] = p[$2] (p[$2] ? ", " : "") $1 " " $3 } END { for (i in n) if (n[i] > 1) print "  ⚠ " i " ← pid " p[i] }' <<<"$LIVE")
  total=$(grep -c . <<<"$LIVE" || true)
  if [ -n "$dups" ]; then
    printf '\nKiểm tra trùng: %s phiên Claude đang chạy — CÓ id trùng (cùng 1 phiên mở ở nhiều nơi, dễ ghi đè lịch sử):\n%s\n' "$total" "$dups"
  else
    printf '\nKiểm tra trùng: %s phiên Claude đang chạy trên máy (VS Code + CLI + cakiem), không có id trùng.\n' "$total"
  fi
  if [ $found -eq 0 ]; then
    if [ "$scope" = --all ]; then echo "(không có session cc-*)"; else echo "(dự án này không có session cc-* — 'cakiem ls --all' xem toàn máy)"; fi
  fi
  update_notice
  ;;
a)
  [ $# -eq 2 ] || usage
  attach "cc-$2"
  ;;
k)
  [ $# -eq 2 ] || usage
  need_session "$2"
  stop_session "$2" "cakiem k"
  ;;
clear) # bỏ phiên đã dừng / XONG / RẢNH (tự dừng) khỏi cakiem (id, trạng thái); không đụng lịch sử chat ~/.claude/projects
  [ $# -ge 2 ] || usage
  common=$(git_common .) || fail "không ở trong git repo"
  shift
  names=() all=
  if [ "$1" = --all ]; then
    all=1
    [ $# -eq 1 ] || usage
    for f in "$common/cct"/*; do
      [ -f "$f" ] || continue
      n=${f##*/}
      if can_clear "$n"; then
        names+=("$n")
        echo "  xoá  $n  ${ST:-ĐÃ DỪNG} — $(sed -n 4p "$f" | cut -c1-90)"
      else
        echo "  giữ  $n  $WHY"
      fi
    done
    [ ${#names[@]} -gt 0 ] || { echo "(không có phiên ĐÃ DỪNG / XONG / RẢNH nào để xoá)"; exit 0; }
    [ -t 0 ] || fail "clear --all cần trả lời y/N — chạy trong terminal, hoặc: cakiem clear ${names[*]}"
    # scratchpad-clean cạnh cakiem hoặc trong PATH; không có (máy khác) → chỉ clear như cũ
    cleaner="${SELF%/*}/scratchpad-clean"
    [ -x "$cleaner" ] || cleaner=$(command -v scratchpad-clean) || cleaner=
    read -r -p "xoá ${#names[@]} phiên khỏi cakiem (phiên còn mở sẽ bị dừng${cleaner:+; scratchpad bị xoá}): ${names[*]}? [y/N] " ans || ans=
    [[ $ans == [yY] ]] || { echo "không xoá gì"; exit 0; }
  else
    for n in "$@"; do
      n=$(short "$n")
      if is_uuid "$n"; then # id → tên phiên cakiem của dự án đang lưu id đó
        id=$n n=
        for f in "$common/cct"/*; do
          [ -f "$f" ] && [ "$(cur_id "${f##*/}")" = "$id" ] || continue
          [ -z "$n" ] || fail "id $id trùng ở 2 phiên: $n, ${f##*/} — xoá theo tên. Chưa xoá gì"
          n=${f##*/}
        done
        [ -n "$n" ] || fail "không có phiên cakiem nào của dự án có id $id — xem 'cakiem ls'. Chưa xoá gì"
      fi
      names+=("$n")
    done
  fi
  for n in "${names[@]}"; do # kiểm hết trước: 1 tên sai → không xoá gì
    is_name "$n" || fail "tên không hợp lệ: $n"
    [ -f "$common/cct/$n" ] || fail "không có phiên đã lưu tên $n — xem 'cakiem ls'. Chưa xoá gì"
    [ -n "$all" ] || can_clear "$n" || {
      [ -n "$ST" ] || fail "$n $WHY. Chưa xoá gì" # dự án khác: đừng gợi ý cakiem k
      fail "$n chưa xoá được ($WHY) — xem: cakiem v $n · vẫn muốn bỏ: cakiem k $n rồi clear. Chưa xoá gì"
    }
  done
  rc=0
  for n in "${names[@]}"; do
    [ -f "$common/cct/$n" ] || continue # tên gõ lặp
    # xét lại ngay trước khi dừng: phiên có thể vừa nhận việc mới
    can_clear "$n" || { echo "cakiem: giữ $n — vừa đổi trạng thái ($WHY)" >&2; rc=1; continue; }
    if [ -n "$ST" ]; then
      pid=$(claude_pid "$n")
      stop_session "$n" "cakiem clear"
      for _ in {1..50}; do [ -d "/proc/$pid" ] || break; sleep 0.1; done # đợi Claude thoát: hook cuối còn ghi trạng thái
    fi
    id=$(head -n1 "$common/cct/$n")
    rm -f "$common/cct/$n" "$common/cct/.$n.last" "$STATE/end-$n" "$STATE/hang/$n"
    echo "đã xoá $n khỏi cakiem (lịch sử chat còn nguyên) — lấy lại: cakiem --from $id $n '<prompt>'"
    if [ -n "$all" ] && [ -n "$cleaner" ] && is_uuid "$id"; then
      "$cleaner" --delete --session "$id" | sed 's/^/  /' || echo "cakiem: chưa dọn được scratchpad của $n" >&2
    fi
  done
  exit $rc
  ;;
log)
  [ $# -le 2 ] && [[ ${2:-1} =~ ^[0-9]+$ ]] || usage
  [ -f "$STATE/events.log" ] || { echo "(chưa có sự kiện nào)"; exit 0; }
  tail -n "${2:-20}" "$STATE/events.log"
  ;;
watch)
  [ $# -le 2 ] && [[ ${2:-1} =~ ^[0-9]+$ ]] || usage
  mkdir -p "$STATE" && touch "$STATE/events.log"
  echo "theo dõi trạng thái phiên cakiem (Ctrl-C thoát) — $STATE/events.log"
  tail -n "${2:-10}" -F "$STATE/events.log"
  ;;
_run) # nội bộ: chạy trong tmux; báo khi claude thoát (kể cả crash)
  name=$2 root=$3
  shift 3
  # tmux server mở từ terminal VS Code giữ CLAUDE_CODE_SSE_PORT, VSCODE_* → claude tự nối vào extension, VS Code mở
  # chính phiên này thành tab mới ("This session is still open somewhere else"). Bỏ các biến đó + tắt tự nối IDE.
  # Bỏ cả CLAUDE_CODE_SESSION_ID của phiên đang gọi cakiem (gọi từ trong Claude) để phiên mới không mang nhầm id.
  unset CLAUDE_CODE_SSE_PORT VSCODE_IPC_HOOK_CLI VSCODE_NONCE CLAUDE_CODE_SESSION_ID
  export CLAUDE_CODE_AUTO_CONNECT_IDE=false
  rc=0
  rm -f "$STATE/end-$name" # lý do thoát còn sót của lần trước
  extra=
  case ${CCT_MODE:-} in
  1) margs=(--permission-mode manual) ;;
  2)
    margs=(--permission-mode bypassPermissions --disallowedTools AskUserQuestion)
    extra=" Chế độ tự chọn: không hỏi người dùng. Khi cần quyết định, tự chọn phương án tối ưu, an toàn, phù hợp nhất với dự án, làm tiếp, và ghi ngắn lý do (LOG.md nếu dự án có)."
    ;;
  *) margs=(--permission-mode "${CCT_PERMISSION_MODE:-acceptEdits}") ;;
  esac
  boot_watch "$name" "$root" </dev/null >/dev/null 2>&1 &
  bw=$!
  claude "${margs[@]}" --settings "$(hook_settings "$name" "$root")" \
    --append-system-prompt "Bạn đang chạy trong phiên nền cakiem tên '$name' (tmux cc-$name, thư mục $root). Khi nhắc tới chính mình, gọi là phiên '$name'; đừng khuyên người dùng dừng / chờ '$name' như thể đó là phiên khác. Muốn biết các phiên nền khác: chạy 'cakiem ls'. Khi đưa lệnh cho người dùng, luôn dùng tên ngắn không có tiền tố 'cc-' (vd 'cakiem v $name', 'cakiem k <tên>').$extra" \
    "$@" || rc=$?
  kill "$bw" 2>/dev/null || true
  why=
  f=$STATE/end-$name
  [ -f "$f" ] && why="$(cat "$f"), " && rm -f "$f"
  if [ $rc -eq 0 ]; then notify "$name" "$root" "ĐÃ THOÁT" "${why}exit 0"; else notify "$name" "$root" "LỖI" "claude thoát bất thường: ${why}exit $rc"; fi
  ;;
_latest) # nội bộ: lưu số bản mới nhất cho update_notice; lỗi → giữ số cũ
  line=$(curl -fsSL --connect-timeout 10 --max-time 30 "$UPDATE_URL/SHA256SUMS" | grep -m1 -E "$SUMS_RE") || exit 0
  line=${line#*cakiem-}
  echo "${line%.tar.gz}" >"$STATE/latest.$$" && mv -f "$STATE/latest.$$" "$STATE/latest"
  ;;
_watchdog) # nội bộ: canh treo (xem watchdog_up); tự thoát khi không còn phiên cc-*
  mkdir -p "$STATE/hang"
  exec 9>"$STATE/watchdog.lock"
  flock -w 3 9 || exit 0 # chờ một chút: bản cũ vừa bị thay đang thoát
  echo $$ >"$STATE/watchdog.pid"
  trap 'rm -f "$STATE/watchdog.pid"' EXIT
  declare -A seen=() cpu=() stat=()
  while :; do
    load_live
    now=$(date +%s)
    names=" "
    while IFS=$'\t' read -r n root; do
      [[ $n == cc-* ]] || continue
      n=${n#cc-}
      names+="$n "
      pid=$(claude_pid "$n")
      IFS=$'\t' read -r id st since < <(awk -F'\t' -v p="$pid" '$1 == p { print $2 "\t" $5 "\t" $6 }' <<<"$LIVE") || continue
      cmds=$(cmd_pids "$pid" | tr '\n' ' ')
      if [ "$st" != busy ] && { [ "$st" != idle ] || [ -z "$cmds" ]; }; then
        unset "seen[$n]" # chờ anh, hoặc rảnh không còn lệnh nền → không phải treo
        rm -f "$STATE/hang/$n"
        continue
      fi
      w=$(last_write "$id")
      [ "${w:-0}" -ge "$since" ] || w=$since
      t=$(cpu_ticks $cmds)
      d=$((t - ${cpu[$n]:-0}))
      if [ -z "${seen[$n]:-}" ]; then # lần đầu thấy: lấy mốc ghi cuối, trừ khi có lệnh (chưa biết CPU) → tính từ bây giờ
        seen[$n]=$([ -n "$cmds" ] && echo "$now" || echo "$w")
        cpu[$n]=$t
      elif [ ${d#-} -ge 200 ] || [ "${stat[$n]}" != "$pid $st" ]; then # ≥ 2 s CPU kể từ mốc → còn chạy
        seen[$n]=$now
        cpu[$n]=$t
      fi
      if [ "$w" -gt "${seen[$n]}" ]; then
        seen[$n]=$w
        cpu[$n]=$t
      fi
      stat[$n]="$pid $st"
      if [ $((now - seen[$n])) -lt $((HANG_MIN * 60)) ]; then
        rm -f "$STATE/hang/$n"
      elif [ ! -f "$STATE/hang/$n" ]; then
        echo "${seen[$n]}" >"$STATE/hang/$n"
        why="lượt đang chạy"
        [ "$st" = idle ] && why="lệnh nền"
        notify "$n" "$root" "NGHI TREO" "$why im $(fmt_dur $((now - seen[$n]))) (không ghi gì, không tốn CPU) — cakiem v $n; ngắt + nhắc: cakiem e $n '…'" 9>&-
      fi
    done < <(tmux ls -F $'#{session_name}\t#{session_path}' 2>/dev/null || true)
    for f in "$STATE/hang"/* "$STATE"/end-*; do # phiên không còn
      n=${f##*/}
      [ ! -f "$f" ] || [[ $names == *" ${n#end-} "* ]] || rm -f "$f"
    done
    for f in "$STATE/tty"/*; do # từ chối bằng Esc trong phiên: không có hook nào báo
      n=${f##*/}
      [ ! -f "$f" ] || { [ -f "$STATE/wait/$n" ] && still_waiting "$n"; } || tty_done "$n" 9>&-
    done
    for f in "$STATE/wait"/*; do [ ! -f "$f" ] || { status_count 9>&-; break; }; done # vừa từ chối bằng Esc → bớt số "N chờ"
    [ "$names" != " " ] || exit 0
    sleep "$HANG_TICK" 9>&-
  done
  ;;
_clear) # nội bộ: hook PostToolUse / UserPromptSubmit — rẻ: chỉ xoá nếu đang chờ
  cat >/dev/null || true
  # công cụ khác (song song / subagent) xong trong lúc hộp thoại còn mở → giữ trong hàng
  if [ -f "$STATE/wait/$2" ] && [[ $(reg_state "$2") != "waiting "* ]]; then unwait "$2"; fi
  exit 0
  ;;
_jump) # nội bộ: Ctrl-b j (client $2) → phiên chờ lâu nhất; bấm lại → phiên kế (vòng tròn)
  mapfile -t q < <(waiting)
  if [ ${#q[@]} -eq 0 ]; then
    tmux display-message -c "$2" "cakiem: không có phiên nào đang chờ"
    exit 0
  fi
  last=$(tmux show -gqv @cct_jump_last)
  next=${q[0]} pos=1
  for ((i = 0; i < ${#q[@]}; i++)); do
    if [ "${q[$i]}" = "$last" ] && [ $((i + 1)) -lt ${#q[@]} ]; then next=${q[$((i + 1))]} pos=$((i + 2)); fi
  done
  tmux set -g @cct_jump_last "$next"
  tmux switch-client -c "$2" -t "=cc-$next"
  tmux display-message -c "$2" "cakiem: phiên $next ($pos/${#q[@]} đang chờ) — Ctrl-b j: phiên kế · Ctrl-b J: danh sách · Ctrl-b L: quay lại"
  ;;
_choose) # nội bộ: Ctrl-b J (client $2) → menu mọi phiên đang chờ
  mapfile -t q < <(waiting)
  if [ ${#q[@]} -eq 0 ]; then
    tmux display-message -c "$2" "cakiem: không có phiên nào đang chờ"
    exit 0
  fi
  MENU=()
  i=1
  for n in "${q[@]}"; do
    { read -r ts; read -r st; read -r desc; } <"$STATE/wait/$n"
    MENU+=("$i. $n · $st ($(($(date +%s) - ts))s) — $(fmt_esc "${desc:0:50}")" "$i" "switch-client -t =cc-$n")
    i=$((i + 1))
    [ $i -le 9 ] || break
  done
  tmux display-menu -c "$2" -T "#[align=centre] cakiem · ${#q[@]} phiên đang chờ " -x C -y C -- "${MENU[@]}"
  ;;
_pick) # nội bộ: lựa chọn trên menu của client $2 cho yêu cầu $4 của phiên $3 → 'cakiem <yes|no|r> …'; lỗi → hiện tới khi bấm phím
  c=$2 n=$3 id=$4
  shift 4
  # menu cũ (đã trả lời ở nơi khác, phiên hỏi sang câu khác) → không bấm gì, tránh duyệt nhầm lệnh chưa đọc
  if [ "$(req_id "$n")" != "$id" ] || ! still_waiting "$n"; then
    tmux display-message -l -c "$c" -d 5000 "cakiem $n: yêu cầu này đã được trả lời ở nơi khác — không bấm gì"
    exit 0
  fi
  out=$("$SELF" "$@" 2>&1) || tmux display-message -l -c "$c" -d 0 "${out//$'\n'/ · }  [bấm phím để tắt]"
  exit 0
  ;;
_menuloop) # nội bộ: 1 vòng / client (khoá) — hiện menu từng phiên đang chờ cùng dự án, chờ lâu nhất trước
  c=$2
  k=$(printf '%s' "$c" | tr -c 'a-zA-Z0-9' _)
  lock=$STATE/menu-$k.lock
  if ! mkdir "$lock" 2>/dev/null; then
    p=$(cat "$lock/pid" 2>/dev/null || true)
    if [ -n "$p" ] && kill -0 "$p" 2>/dev/null; then exit 0; fi
    rm -rf "$lock"
    mkdir "$lock" 2>/dev/null || exit 0
  fi
  echo $$ >"$lock/pid"
  trap 'rm -rf "$lock"' EXIT
  mk=$lock/popup
  skip=" "
  while :; do
    tmux list-clients -F '#{client_name}' 2>/dev/null | grep -qxF "$c" || break # client đã đóng
    mapfile -t q < <(waiting_here "$c") # phiên của dự án khác: chỉ có "N chờ" trên thanh trạng thái
    cur= pos=0
    for n in "${q[@]}"; do
      pos=$((pos + 1))
      if [[ $skip != *" $n:$(req_id "$n") "* ]]; then cur=$n; break; fi
    done
    [ -n "$cur" ] || break
    id=$(req_id "$cur")
    build_menu "$cur" "$k" "$mk" "$c"
    tmux set -g "@cct_pick_$k" ""
    # trả lời ở nơi khác (cửa sổ khác, cakiem yes, trong phiên) → đóng menu ở client này
    (
      while sleep 1; do
        if [ "$(req_id "$cur")" != "$id" ] || ! still_waiting "$cur"; then
          tmux display-popup -C -c "$c"
          exit 0
        fi
      done
    ) &
    watcher=$!
    shown=1
    tmux display-menu -c "$c" -T "#[align=centre] cakiem $cur · $MENU_ST ($pos/${#q[@]}) " -C 2 -x C -y C -- "${MENU[@]}" || shown=
    kill "$watcher" 2>/dev/null || true
    wait "$watcher" 2>/dev/null || true
    if [ -z "$shown" ]; then
      tmux display-message -c "$c" -d 0 "cakiem $cur · $MENU_ST — cakiem v $cur  [bấm phím để tắt]" # không hiện được menu
      break
    fi
    pick=$(tmux show -gqv "@cct_pick_$k")
    case $pick in
    o) break ;; # đã vào phiên → không đè menu lên
    v)          # chờ popup đóng rồi hiện lại menu phiên này
      sleep 1
      t=0
      while [ -f "$mk" ] && [ $t -lt 1800 ]; do
        sleep 1
        t=$((t + 1))
      done
      ;;
    *) skip+="$cur:$id " ;; # q / Esc / đã trả lời → phiên kế
    esac
  done
  ;;
push) # đẩy commit của nhánh hiện tại lên upstream (rebase khi remote đổi, xung đột → dừng, không force)
  [ $# -le 2 ] || usage
  root=$(git -C "${2:-.}" rev-parse --show-toplevel 2>/dev/null) || fail "${2:-.} không nằm trong git repo"
  push_run push "$root"
  ;;
_push) # nội bộ: sau Stop XONG của phiên $2 (thư mục $3); đợi Claude của phiên về idle
  sleep 3
  push_run "$2" "$3" >/dev/null 2>&1 || true
  ;;
_hook) # nội bộ: hook Claude Code → notify; luôn exit 0, không in gì ra stdout (không chặn Claude)
  set +e
  name=$2 root=$3
  j=$(cat)
  { read -r ev; read -r sid; read -r why; } < <(jq -r '.hook_event_name // "", .session_id // "", .reason // "" | tostring | gsub("\n"; " ")' <<<"$j")
  [ "$ev:$why" = SessionEnd:clear ] || save_id "$name" "$root" "$sid" # /clear: SessionEnd mang id cũ
  case $ev in
  Stop)
    [ "$(jq -r '.stop_hook_active // false' <<<"$j")" = true ] && exit 0
    # còn lệnh nền (Bash chạy nền) → chưa xong việc: lệnh nền kết thúc thì Claude tự chạy lượt mới
    load_live
    pid=$(awk -F'\t' -v s="$sid" '$2 == s { print $1; exit }' <<<"$LIVE")
    st=XONG
    [ -n "$pid" ] && [ -n "$(cmd_pids "$pid")" ] && st="CHỜ LỆNH NỀN"
    notify "$name" "$root" "$st" "$(jq -r '(.last_assistant_message // "") | split("\n") | map(select(test("\\S"))) | .[0] // "(không có tin nhắn)"' <<<"$j")"
    # xong lượt → đẩy commit lên remote ở nền (không giữ hook); phiên mở với CCT_PUSH=0 → không đẩy
    if [ "$st" = XONG ] && [ "$(tmux show-environment -t "=cc-$name:" CCT_PUSH 2>/dev/null)" != CCT_PUSH=0 ]; then
      setsid "$SELF" _push "$name" "$root" </dev/null >/dev/null 2>&1 &
    fi
    ;;
  StopFailure)
    notify "$name" "$root" "LỖI" "$(jq -r '[.error_type, .error, .message, .reason] | map(select(. != null) | tostring) | join(" · ") | if . == "" then "lượt bị dừng vì lỗi API" else . end' <<<"$j")"
    ;;
  PermissionRequest) # AskUserQuestion cũng xin quyền → đã báo ở PreToolUse (CHỜ TRẢ LỜI)
    [ "$(jq -r '.tool_name' <<<"$j")" = AskUserQuestion ] && exit 0
    notify "$name" "$root" "CHỜ DUYỆT" "$(jq -r '.tool_name + ": " + ((.tool_input.command // .tool_input.file_path // .tool_input.url // (.tool_input | tostring)) | tostring)' <<<"$j")"
    ;;
  PreToolUse)
    q=$(jq -r '.tool_input.questions[0] | .question + " [" + ([.options[].label] | join(" / ")) + "]"' <<<"$j")
    # menu trả lời thẳng chỉ khi 1 câu hỏi, chọn 1 → nhãn lựa chọn; khác → chỉ "vào phiên" / "xem"
    mapfile -t opts < <(jq -r 'if (.tool_input.questions | length) == 1 and (.tool_input.questions[0].multiSelect | not) then .tool_input.questions[0].options[].label else empty end' <<<"$j")
    notify "$name" "$root" "CHỜ TRẢ LỜI" "$q — cakiem v $name" "${opts[@]}"
    ;;
  Notification) # permission_prompt đã có PermissionRequest / AskUserQuestion; idle_prompt trùng Stop
    case $(jq -r '.notification_type // ""' <<<"$j") in
    permission_prompt | idle_prompt) ;;
    *) notify "$name" "$root" "CHỜ" "$(jq -r '.message // "Claude cần bạn"' <<<"$j")" ;;
    esac
    ;;
  SessionEnd) # lý do thoát → '_run' báo kèm exit code
    mkdir -p "$STATE" && jq -r '"reason=" + (.reason // "?")' <<<"$j" >"$STATE/end-$name"
    ;;
  esac
  exit 0
  ;;
--version | -V | version)
  [ $# -eq 1 ] || usage
  v=$(version)
  echo "cakiem $v"
  ;;
update | upgrade)
  shift
  do_update "$@"
  exit 0 # file script vừa bị thay: không đọc tiếp
  ;;
v | show)
  [ $# -eq 2 ] || { [ $# -eq 3 ] && [[ $3 =~ ^[0-9]+$ ]]; } || usage
  need_session "$2"
  # bỏ dòng trống cuối khung (TUI vẽ kín màn hình) rồi lấy N dòng cuối
  tmux capture-pane -p -J -S -500 -t "=cc-$2:" | sed -e :a -e '/^[[:space:]]*$/{$d;N;ba' -e '}' | tail -n "${3:-40}"
  if [[ $(reg_state "$2") == "waiting "* ]]; then
    st="CHỜ" opts=()
    if [ -f "$STATE/wait/$2" ]; then
      st=$(sed -n 2p "$STATE/wait/$2")
      mapfile -t opts < <(tail -n +5 "$STATE/wait/$2")
    fi
    printf '\n── cakiem: phiên %s đang %s ──\n' "$2" "$st"
    reply_hint "$2" "$st" "${opts[@]}"
  fi
  ;;
yes | no) # trả lời hộp thoại xin quyền: mục 1 = Yes, Esc = từ chối; chỉ khi đúng là đang chờ duyệt
  [ $# -eq 2 ] || usage
  need_session "$2"
  f=$STATE/wait/$2
  if [[ $(reg_state "$2") != "waiting "* ]] || [ ! -f "$f" ]; then fail "$2 không đang chờ duyệt — xem: cakiem v $2"; fi
  [ "$(sed -n 2p "$f")" = "CHỜ DUYỆT" ] || fail "$2 đang hỏi chọn phương án, không phải xin duyệt — xem câu hỏi + cách trả lời: cakiem v $2"
  what=$(sed -n 3p "$f")
  was="$(reg_state "$2") $(date -r "$f" +%s%3N)"
  if [ "$1" = yes ]; then key=1 did="đã duyệt"; else key=Escape did="đã từ chối"; fi
  focus_dialog "$2" || fail "ô nhập của $2 đang có chữ nên hộp thoại không nhận phím, chưa bấm gì — vào phiên xoá chữ rồi trả lời: cakiem a $2"
  send_keys "$2" "$key"
  ok= # chỉ báo xong khi phiên đã nhận: trạng thái đổi, hoặc đã sang hộp thoại kế
  for _ in {1..50}; do
    if [ "$(reg_state "$2") $(date -r "$f" +%s%3N 2>/dev/null)" != "$was" ]; then ok=1; break; fi
    sleep 0.1
  done
  [ -n "$ok" ] || fail "đã gửi phím nhưng $2 chưa phản hồi sau 5 giây — xem: cakiem v $2 · trả lời trực tiếp: cakiem a $2"
  tty_done "$2"
  echo "$did ở $2: $what"
  stash_note "$2"
  [ "$1" = yes ] || echo "bảo làm cách khác: cakiem s $2 '<tin>'"
  ;;
s | send)
  [ $# -eq 3 ] || usage
  need_session "$2"
  send_msg "$2" "$3"
  ;;
e | edit)
  [ $# -eq 3 ] || usage
  need_session "$2"
  [[ $(reg_state "$2") != "waiting "* ]] || focus_dialog "$2" || fail "ô nhập của $2 đang có chữ, chưa gửi gì — vào phiên xoá chữ: cakiem a $2"
  send_keys "$2" Escape # ngắt lượt đang chạy / bỏ hộp thoại đang chờ
  sleep 1
  send_text "$2" "$3"
  echo "đã ngắt + gửi vào $2"
  stash_note "$2"
  ;;
r | reply)
  [ $# -ge 3 ] || usage
  need_session "$2"
  t=$2
  shift 2
  [[ $(reg_state "$t") != "waiting "* ]] || focus_dialog "$t" || fail "ô nhập của $t đang có chữ nên hộp thoại không nhận phím, chưa bấm gì — vào phiên xoá chữ rồi trả lời: cakiem a $t"
  for key in "$@"; do # tên phím tmux (Enter, Escape, Up, Down, Tab…) hoặc chữ / số
    send_keys "$t" "$key"
    sleep 0.3
  done
  status_count
  echo "đã gửi phím vào $t: $*"
  stash_note "$t"
  ;;
-h | --help | help) show_help ;;
c | continue)
  [ $# -ge 2 ] && [ $# -le 3 ] || usage
  name=$2
  is_name "$name" || fail "tên không hợp lệ: $name"
  check_prompt "${3:-}"
  common=$(git_common .) || fail "không ở trong git repo"
  f="$common/cct/$name"
  [ -f "$f" ] || fail "không có phiên đã lưu tên $name — xem 'cakiem ls'"
  if tmux has-session -t "=cc-$name" 2>/dev/null; then # còn mở → không cần mở lại: có việc thì gửi thẳng
    [ $# -eq 3 ] || fail "$name $(open_state "$name"), không cần mở lại — giao việc: cakiem s $name '<việc>' · xem: cakiem v $name · vào: cakiem a $name"
    was=$(open_state "$name")
    send_msg "$name" "$3"
    echo "($name $was nên không cần mở lại)"
    exit 0
  fi
  { read -r id; read -r root; } <"$f"
  prompt=$(tail -n +4 "$f") # giữ prompt gốc trong file id
  [ -d "$root" ] || fail "thư mục của phiên không còn: $root"
  load_live
  dup=$(holders "$id")
  [ -z "$dup" ] || fail "id $id của $name đang mở ở $dup — mở lại sẽ thành 2 nơi cùng 1 phiên; đóng nơi đó trước, hoặc tách nhánh: cakiem --from $name <tên-mới> '<prompt>'"
  args=(--resume "$id")
  [ $# -eq 3 ] && args+=("$3")
  [ -n "${CCT_MODE:-}" ] || CCT_MODE=$(cat "$common/cct/.$name.mode" 2>/dev/null || true) # mở lại: giữ chế độ cũ
  start "$name" "$root" "$id" "${args[@]}"
  wait_up "$name" || fail "claude thoát ngay khi mở lại $name (id vẫn giữ) — lý do: cakiem log 1; thử: cd $root && claude --resume $id"
  echo "đã mở lại $name ở $root (cùng lịch sử, id $id)"
  echo "xem: cakiem v $name · vào: cakiem a $name · dừng: cakiem k $name"
  ;;
*)
  # --fork / --from <src> đứng đầu: tách nhánh từ cuộc chat đang gõ lệnh / từ phiên <src>
  src=
  case $1 in
  --fork)
    src=${CLAUDE_CODE_SESSION_ID:-}
    [ -n "$src" ] || fail "--fork chỉ dùng được khi gọi từ trong Claude Code (/cakiem); ở terminal dùng: cakiem --from <tên|uuid> ..."
    shift
    ;;
  --from)
    [ $# -ge 2 ] || usage
    src=$(resolve_src "$2")
    shift 2
    ;;
  esac
  [ $# -ge 1 ] || usage
  # đối số 1 là tên nếu chỉ gồm a-z, 0-9, '-' (không dấu, không hoa, không khoảng trắng); còn lại (nối bằng ' ') = prompt
  name=
  if [ "$1" = -- ] || [ "$1" = --auto ]; then
    shift
  elif is_name "$1"; then
    name=$(short "$1")
    shift
    # quên nháy ("review spec 047") hoặc gõ nhầm lệnh ("resume 054") → đừng mở phiên lạ
    [ $# -le 1 ] || fail "prompt phải nằm trong nháy. Phiên tên '$name': $PROG $name '$*' · tự đặt tên: $PROG '$name $*'"
    if [ $# -eq 1 ] && is_name "$1" && { tmux has-session -t "=cc-$(short "$1")" 2>/dev/null || [ -f "$(git_common .)/cct/$(short "$1")" ]; }; then
      fail "không có lệnh '$name' ('$1' là tên phiên đã có) — xem: $PROG --help"
    fi
  fi
  prompt="$*"
  check_prompt "$prompt"
  [ -n "$name" ] || [ -n "$prompt" ] || usage
  root=$(git rev-parse --show-toplevel 2>/dev/null) || fail "không ở trong git repo"
  if [ -z "$name" ]; then
    dup=$(same_prompt "$root" "$prompt")
    [ -z "$dup" ] || fail "phiên $dup đang làm đúng prompt này — xem: cakiem v $dup. Vẫn muốn chạy thêm → đặt tên: cakiem <tên-mới> '<prompt>'"
    auto_name "$prompt" "$root"
  fi
  if [[ $name =~ ^[0-9]{3}$ ]] && [ -d "$root/.dev/plans" ]; then # repo có .dev/plans; repo khác: cần prompt
    compgen -G "$root/.dev/plans/$name-*" >/dev/null || fail "không có plan $name trong $root/.dev/plans"
    prompt=${prompt:-"tiếp tục code plan $name"}
  fi
  [ -n "$prompt" ] || fail "thiếu prompt: cakiem $name \"<việc cần làm>\""
  ! tmux has-session -t "=cc-$name" 2>/dev/null || fail "đã có phiên $name ($(open_state "$name")) — giao việc cho nó: cakiem s $name '<việc>' · xem: cakiem v $name · việc khác → đặt tên khác"
  id=$(new_id)
  title=$(claude_title "$name" "$src")
  if [ -n "$src" ]; then
    compgen -G "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects/*/$src.jsonl" >/dev/null ||
      fail "không thấy lịch sử chat của phiên $src (~/.claude/projects/*/$src.jsonl)"
    start "$name" "$root" "$id" --resume "$src" --fork-session --session-id "$id" "--name=$title" "$prompt"
    note=", tách nhánh từ $src (mang theo lịch sử chat)"
  else
    start "$name" "$root" "$id" --session-id "$id" "--name=$title" "$prompt"
    note=
  fi
  wait_up "$name" || {
    common=$(git_common "$root")
    rm -f "$common/cct/$name" "$common/cct/.$name.last"
    fail "claude thoát ngay khi mở $name, không có phiên nào được tạo — lý do: cakiem log 1; thử chạy 'claude' trong $root để xem lỗi"
  }
  echo "đã chạy $name ở $root$note: \"$prompt\""
  echo "tên trong Claude: $title"
  echo "xem: cakiem v $name · vào: cakiem a $name · dừng: cakiem k $name · có thể đóng kết nối"
  update_notice
  ;;
esac
