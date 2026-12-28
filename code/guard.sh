#!/usr/bin/env bash
# cct-guard — canh chuỗi phiên cakiem khi không có người trông, mỗi dự án (git root) 1 chuỗi, các dự án chạy song song: lỗi / treo / máy khởi động lại → tự nối lại; xong bước này
# → mở bước sau. Chạy bằng systemd user timer (không cần SSH / VS Code / Claude). Gọi thẳng, hoặc qua 'cakiem guard …'.
# Hướng dẫn: README.md § Chạy chuỗi việc khi không có người. Cài: code/install.sh
set -euo pipefail
SELF=$(readlink -f "$0")
CCT=${CCT_BIN:-cct}
STATE=${XDG_STATE_HOME:-$HOME/.local/state}/cct-guard
STEPS=$STATE/steps # mỗi bước 1 thư mục NN-<tên>: name dir prompt check state reason tries errs errwait next last hang wait killed
UNIT=cct-guard
EVERY=3min     # chu kỳ canh
COOLDOWN=300   # giây chờ sau mỗi lần can thiệp, trước khi xét lại
HEALTHY=1800   # chạy yên từng này giây sau lần can thiệp cuối → đếm lại từ 0
DIALOG_WAIT=600 # hộp thoại chờ người quá từng này giây → từ chối (không bao giờ duyệt), bảo phiên tự chọn cách khác
MAX_TRIES=3    # nối lại quá số này mà vẫn đứng → chặn chuỗi, đợi người

# phiên guard mở: việc cần hỏi → Claude Code từ chối ngay, không hiện hộp thoại
export CCT_PERMISSION_MODE=dontAsk

fail() {
  echo "cct-guard: $*" >&2
  exit 1
}
usage() {
  cat <<'H'
cct-guard (= cakiem guard) — canh chuỗi phiên cakiem khi không có người trông

  add [-m 1|2] <tên> '<prompt>' [--check '<lệnh>']
                                            thêm bước: mở phiên mới <tên> ở git root hiện tại khi các bước trước CÙNG dự án xong
  join [-m 1|2] <tên> [--check '<lệnh>']    thêm bước: canh phiên cakiem đang có
  on | off                                  bật / tắt canh (off không dừng phiên nào)
  status [-a] | log [N]                     xem chuỗi dự án này (-a: mọi dự án) | N dòng nhật ký gần nhất (mặc định 30)
  done <tên> | block <tên> '<lý do>'        phiên tự gọi: xong bước | cần người quyết, dừng chuỗi của dự án đó
  resume                                    bỏ chặn bước đang chặn, đếm lại từ 0, bật canh
  rm <tên>                                  xoá 1 bước chưa chạy / đã xong / đang chặn (không đụng phiên)
  clear                                     xoá mọi chuỗi (không đụng phiên)

  Mỗi dự án 1 chuỗi: bước trong cùng dự án chạy lần lượt; dự án khác nhau chạy song song, chặn ở dự án này không dừng dự án khác.
  -m: 1 luôn hỏi (hộp thoại chờ anh trả lời, guard không tự từ chối) · 2 cho phép hết + tự chọn phương án tối ưu, không hỏi.
      Không -m: dontAsk (việc cần quyền bị từ chối) + tự chọn — như cũ.
  --check: 'done' chỉ được nhận khi lệnh này (chạy ở thư mục của bước) thoát 0.
  Không -m: phiên guard mở chạy dontAsk, việc cần hỏi bị từ chối ngay; hộp thoại chờ quá 10 phút → từ chối.
  Không bao giờ tự duyệt quyền, tự chọn đáp án, hay mở lại phiên người dùng đã dừng.
H
}
log() {
  mkdir -p "$STATE"
  printf '%s  %s\n' "$(date '+%F %T')" "$*" | tee -a "$STATE/log"
}
# S = thư mục của bước đang xét
get() { cat "${S:?}/$1" 2>/dev/null || echo "${2:-}"; }
put() { printf '%s\n' "$2" >"${S:?}/$1"; }
unset_() { local k; for k in "$@"; do rm -f "${S:?}/$k"; done; }
steps() { [ ! -d "$STEPS" ] || find "$STEPS" -mindepth 1 -maxdepth 1 -type d | sort; }
find_step() { # <tên> → S
  for S in $(steps); do [ "$(get name)" != "${1#cc-}" ] || return 0; done
  fail "không có bước $1 — xem: cct-guard status"
}
guide() { # <tên>; chế độ 1: được hỏi người (guard chờ, không từ chối hộp thoại)
  case $(get mode) in
  1) echo "[cct-guard] Cần người quyết thì hỏi (anh ấy sẽ trả lời qua cakiem). Không push (cakiem tự đẩy khi xong), không sang bước khác. Xong + đã commit → cct-guard done $1 · cần người quyết mà chưa trả lời được → cct-guard block $1 '<lý do>'." && return ;;
  esac
  echo "[cct-guard] Không người trông: không hỏi, tự chọn cách đơn giản, an toàn, tối ưu nhất (ghi lý do vào LOG.md). Không push (cakiem tự đẩy khi xong), không lệnh cần xin quyền, không sang bước khác. Xong + đã commit → cct-guard done $1 · cần người quyết → cct-guard block $1 '<lý do>'."
}
RESUME="Phiên vừa bị ngắt, làm nốt bước đang dở. Trước tiên xem LOG.md, git status / diff / log -5; giữ phần chưa commit (không reset / stash / checkout đè). Lệnh dở coi như chưa chạy: tắt tiến trình mồ côi của thư mục này (theo PID / cổng, không pkill node) rồi chạy lại. Ghi LOG.md: ngắt ở đâu, nối từ đâu."

# lệnh có thể làm bật tmux server → scope riêng, để server không nằm trong (và không chết theo) service của timer
in_scope() { (cd "$(get dir)" && CCT_MODE=$(get mode) systemd-run --user --scope --quiet --collect -- "$CCT" "$@") 9>&- 2>&1; }
cct_do() { (cd "$(get dir)" && CCT_MODE=$(get mode) "$CCT" "$@") 9>&- 2>&1; }
read_status() { # 'cakiem ls <tên>' → ST, NOTE; không có phiên → ST rỗng
  local line
  line=$(cct_do ls "$(get name)" | grep -m1 -F " $(get name)  status: " || true)
  line=${line#*"  status: "}
  ST=${line%% (*} NOTE=
  [[ $line != *" ("* ]] || NOTE=${line#* (}
}
last_event() { # dòng lần dừng gần nhất cakiem ghi
  local c
  c=$(git -C "$(get dir)" rev-parse --path-format=absolute --git-common-dir)
  cat "$c/cct/.$(get name).last" 2>/dev/null || true
}
block() {
  put state blocked
  put reason "$1"
  log "$(get name): CHẶN — $1"
}
touched() { # [giây nghỉ]
  put last "$(date +%s)"
  put next $(($(date +%s) + ${1:-$COOLDOWN}))
}
count_try() { # <vì sao>; quá MAX_TRIES → chặn, trả 1
  local n=$(($(get tries 0) + 1))
  if [ "$n" -gt "$MAX_TRIES" ]; then
    block "đã nối lại $MAX_TRIES lần vẫn đứng ($1)"
    return 1
  fi
  put tries "$n"
  log "$(get name): $1 → nối lại lần $n/$MAX_TRIES"
}
reopen() {
  local out= _
  put killed 1 # mình tắt, không phải người dùng
  cct_do k "$(get name)" >/dev/null || true
  for _ in 1 2 3 4 5; do # claude cũ có thể còn đang thoát (cakiem báo id đang mở)
    if out=$(in_scope c "$(get name)" "$RESUME $(guide "$(get name)")"); then
      unset_ killed
      log "$(get name): đã mở lại"
      return 0
    fi
    sleep 2
  done
  log "$(get name): mở lại không được: $(tail -n1 <<<"$out")"
}
# đứng ở hộp thoại khởi động (duyệt MCP, tin thư mục, đăng nhập…): có thể là cấp quyền → không bấm / gửi gì, đợi người
block_boot() { block "kẹt khởi động, cần người trả lời: cakiem a $(get name) rồi cakiem guard resume"; }
start_step() {
  local out
  if [ -f "$S/prompt" ]; then
    out=$(in_scope "$(get name)" "$(get prompt) $(guide "$(get name)")") || {
      ! count_try "không mở được phiên: $(head -n1 <<<"$out")" || touched
      return 0
    }
    log "$(get name): đã mở phiên"
  else
    read_status
    case $ST in
    "ĐÃ DỪNG" | "LỖI" | "") ;; # vòng sau xử lý
    "KẸT KHỞI ĐỘNG") # gửi lời dặn lúc này = Enter vào hộp thoại
      block_boot
      return 0
      ;;
    "KHÔNG RÕ") return 0 ;; # đang khởi động: chưa gửi được, đợi vòng sau
    *)
      out=$(cct_do s "$(get name)" "$(guide "$(get name)")") || {
        log "$(get name): chưa gửi được lời dặn, thử lại vòng sau: $(head -n1 <<<"$out")"
        return 0
      }
      ;;
    esac
    log "$(get name): bắt đầu canh"
  fi
  put state running
  put tries 0
  touched 60
}
watch_step() {
  local now ev n
  now=$(date +%s)
  read_status
  [[ $ST == CHỜ* && $ST != "CHỜ LỆNH NỀN" ]] || unset_ wait
  if [ "$ST" = "ĐANG CHẠY" ]; then
    unset_ errwait
    if [ $((now - $(get last 0))) -ge $HEALTHY ]; then
      unset_ hang errs
      put tries 0
    fi
    return 0
  fi
  [ "$now" -ge "$(get next 0)" ] || return 0
  ev=$(last_event)
  case $ST in
  "CHỜ LỆNH NỀN") ;; # lệnh nền xong → Claude tự chạy tiếp; phải đứng trước CHỜ* (hộp thoại chờ người)
  CHỜ*)
    [ "$(get wait)" = "$ST" ] || log "$(get name): $ST, cần người trả lời (cakiem v $(get name)) — $ev"
    [ "$(get wait)" = "$ST" ] || put wait "$ST"
    [ "$(get mode)" != 1 ] || return 0 # chế độ luôn hỏi: chờ người, không tự từ chối
    [ $((now - $(stat -c %Y "$S/wait"))) -ge $DIALOG_WAIT ] || return 0
    count_try "$ST quá $((DIALOG_WAIT / 60)) phút, từ chối" || return 0
    unset_ wait
    cct_do r "$(get name)" Escape >/dev/null || {
      log "$(get name): chưa từ chối được hộp thoại, thử lại vòng sau"
      return 0
    }
    sleep 2
    cct_do s "$(get name)" "Không có người trả lời nên hộp thoại vừa rồi bị từ chối. Đừng gọi lại đúng việc đó, đừng hỏi; tự chọn cách khác và làm tiếp. $(guide "$(get name)")" >/dev/null ||
      log "$(get name): chưa gửi được tin nhắc"
    touched
    ;;
  "NGHI TREO") # lần đầu: ngắt + nhắc; lần sau: tắt hẳn + mở lại
    count_try "nghi treo" || return 0
    if [ -f "$S/hang" ]; then
      reopen
    else
      put hang 1
      cct_do e "$(get name)" "$RESUME $(guide "$(get name)")" >/dev/null || reopen
    fi
    touched
    ;;
  LỖI) # lỗi API / hết lượt: đợi 5, 10, 20, 40, 60, 60… phút; không giới hạn số lần
    if [ ! -f "$S/errwait" ]; then
      n=$(($(get errs 0) + 1))
      put errs "$n"
      put errwait 1
      n=$((300 * (1 << (n > 5 ? 4 : n - 1))))
      [ $n -le 3600 ] || n=3600
      put next $((now + n))
      log "$(get name): ${ev#*  *  } → thử lại sau $((n / 60)) phút"
    else
      unset_ errwait
      reopen # mở lại hẳn, không gõ vào phiên: hết lượt thì màn hình có thể đang là menu chọn
      touched
    fi
    ;;
  "ĐÃ DỪNG")
    if [ ! -f "$S/killed" ] && [[ $ev == *"(người dùng dừng)"* || $ev == *"reason=prompt_input_exit"* ]]; then
      block "người dùng đã dừng phiên"
      return 0
    fi
    count_try "phiên đã tắt" || return 0
    reopen
    touched
    ;;
  "KẸT KHỞI ĐỘNG") block_boot ;;
  XONG | RẢNH)
    [[ $NOTE != *"lệnh nền"* ]] || return 0 # còn lệnh nền: xong thì Claude tự chạy tiếp
    count_try "hết lượt mà chưa báo xong bước" || return 0
    cct_do s "$(get name)" "Bước này chưa được đánh dấu xong. Còn việc thì làm tiếp tới xong; đã xong thì chạy lệnh done. $(guide "$(get name)")" >/dev/null ||
      log "$(get name): chưa gửi được tin nhắc"
    touched
    ;;
  "") block "không còn phiên trong cakiem" ;;
  *) ;; # KHÔNG RÕ: đợi vòng sau
  esac
}
# mỗi dự án (git root của bước) 1 chuỗi riêng: trong dự án chạy lần lượt, các dự án chạy song song
projects() { for S in $(steps); do get dir; done | awk '!seen[$0]++'; }
chain_steps() { for S in $(steps); do [ "$(get dir)" != "$1" ] || echo "$S"; done; }
tick_chain() { # <dir>; trả 0 = còn việc (giữ timer), 1 = chuỗi đã xong / đang chặn
  local prev= cur rc out
  for S in $(chain_steps "$1"); do
    case $(get state) in
    done) prev=$S ;;
    blocked) return 1 ;;
    running)
      watch_step
      [ "$(get state)" != blocked ] || return 1
      return 0
      ;;
    pending)
      if [ -n "$prev" ]; then # phiên bước trước còn nói nốt → đợi
        cur=$S S=$prev
        read_status
        S=$cur
        [ "$ST" != "ĐANG CHẠY" ] || return 0
      fi
      [ "$(date +%s)" -ge "$(get next 0)" ] || return 0
      if [ -n "$prev" ]; then # đẩy việc bước trước lên remote; cần người (xung đột…) → chặn, không chồng việc lên nền lệch
        cur=$S S=$prev rc=0
        out=$(cct_do push) || rc=$?
        S=$cur
        case $rc in
        0) ;;
        3) log "$(get name): bước trước chưa đẩy được, vẫn chạy tiếp — $out" ;;
        *)
          block "bước trước chưa đẩy được lên remote — $out"
          return 1
          ;;
        esac
      fi
      start_step
      [ "$(get state)" != blocked ] || return 1
      return 0
      ;;
    esac
  done
  [ -f "$S/fin" ] || { put fin 1; log "chuỗi $1 đã xong"; }
  return 1
}
tick() {
  local d active= ps
  mkdir -p "$STATE"
  exec 9>"$STATE/lock"
  flock -n 9 || return 0
  mapfile -t ps < <(projects) # không đọc từ pipe trong vòng lặp: cakiem / tmux có thể nuốt stdin
  for d in "${ps[@]}"; do
    if tick_chain "$d"; then active=1; fi
  done
  [ -n "$active" ] || { log "mọi chuỗi đã xong hoặc đang chặn — tắt canh"; timer_off; }
}
# CCT_GUARD_NO_TIMER=1: chạy thử, không đụng timer thật
timer_off() { [ -n "${CCT_GUARD_NO_TIMER:-}" ] || systemctl --user disable --now --quiet $UNIT.timer 2>/dev/null || true; }
timer_on() {
  [ -z "${CCT_GUARD_NO_TIMER:-}" ] || return 0
  local d=${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user
  mkdir -p "$d" "$STATE"
  # sau khi máy khởi động lại, tmux server lấy môi trường từ đây → cần PATH có claude / node / pnpm
  printf 'PATH=%s\nLANG=%s\nSHELL=%s\n' "$PATH" "${LANG:-C.UTF-8}" "${SHELL:-/bin/bash}" >"$STATE/env"
  printf '[Unit]\nDescription=cct-guard: canh chuoi phien cakiem\n[Service]\nType=oneshot\nKillMode=process\nEnvironmentFile=%s\nExecStart=%s _tick\n' "$STATE/env" "$SELF" >"$d/$UNIT.service"
  printf '[Unit]\nDescription=cct-guard timer\n[Timer]\nOnActiveSec=5s\nOnBootSec=1min\nOnUnitInactiveSec=%s\n[Install]\nWantedBy=timers.target\n' "$EVERY" >"$d/$UNIT.timer"
  systemctl --user daemon-reload
  systemctl --user enable --quiet $UNIT.timer
  systemctl --user restart $UNIT.timer
}
add_step() { # <tên> <prompt | rỗng = join> [--check <lệnh>] [-m <1|2>]
  local name=${1#cc-} prompt=$2 n root check= mode=
  [[ $name =~ ^[a-z0-9][a-z0-9-]*$ ]] || fail "tên không hợp lệ: $name"
  shift 2
  while [ $# -gt 0 ]; do
    case $1 in
    --check) [ $# -ge 2 ] || fail "thiếu lệnh sau --check" && check=$2 && shift 2 ;;
    -m | --mode) [ $# -ge 2 ] || fail "thiếu chế độ sau -m" && mode=$2 && shift 2 ;;
    -m[12]) mode=${1#-m} && shift ;;
    *) fail "không có cờ $1 — xem: cct-guard help" ;;
    esac
  done
  case $mode in
  "" | 1 | 2) ;;
  hoi | ask) mode=1 ;;
  tu | auto) mode=2 ;;
  *) fail "chế độ không hợp lệ: $mode — 1 luôn hỏi · 2 cho phép hết + tự chọn" ;;
  esac
  root=$(git rev-parse --show-toplevel 2>/dev/null) || fail "không ở trong git repo"
  for S in $(steps); do [ "$(get name)" != "$name" ] || fail "đã có bước $name"; done
  n=$(steps | tail -n1 | sed 's#.*/##' | cut -c1-2)
  S=$STEPS/$(printf '%02d' $((10#${n:-0} + 1)))-$name
  mkdir -p "$S"
  put name "$name"
  put dir "$root"
  [ -z "$prompt" ] || put prompt "$prompt"
  [ -z "$check" ] || put check "$check"
  [ -z "$mode" ] || put mode "$mode"
  put state pending
  echo "đã thêm bước $(basename "$S") ($root)${mode:+ · chế độ $mode}"
}

case ${1:-help} in
add)
  set -- "${@:2}"
  m=()
  case ${1:-} in -m | --mode) m=("$1" "${2:-}") && shift 2 ;; -m[12]) m=("$1") && shift ;; esac
  [ $# -ge 2 ] && [ -n "$2" ] || fail "dùng: add [-m 1|2] <tên> '<prompt>' [--check '<lệnh>']"
  add_step "$@" "${m[@]}"
  ;;
join)
  set -- "${@:2}"
  m=()
  case ${1:-} in -m | --mode) m=("$1" "${2:-}") && shift 2 ;; -m[12]) m=("$1") && shift ;; esac
  [ $# -ge 1 ] || fail "dùng: join [-m 1|2] <tên> [--check '<lệnh>']"
  add_step "$1" "" "${@:2}" "${m[@]}"
  ;;
on)
  [ -n "$(steps)" ] || fail "chưa có bước nào — thêm bằng add / join"
  [ "$(loginctl show-user "$(id -un)" -p Linger --value 2>/dev/null)" = yes ] || fail "chạy 1 lần: loginctl enable-linger (không có thì đóng kết nối là dừng canh)"
  timer_on
  log "bật canh, mỗi $EVERY"
  ;;
off)
  timer_off
  log "tắt canh (phiên đang chạy vẫn chạy)"
  ;;
status)
  echo "canh: $(systemctl --user is-active $UNIT.timer 2>/dev/null || true)"
  here=$(git rev-parse --show-toplevel 2>/dev/null || true)
  mapfile -t ps < <(projects)
  for d in "${ps[@]}"; do
    [ "${2:-}" = -a ] || [ "${2:-}" = --all ] || [ -z "$here" ] || [ "$d" = "$here" ] || continue
    echo "== $d"
    for S in $(chain_steps "$d"); do
      read_status
      printf '%-8s %s · phiên: %s%s · nối lại %s/%s%s\n' "$(get state)" "$(basename "$S")" "${ST:-chưa mở}" "$([ -z "$(get mode)" ] || echo " · chế độ $(get mode)")" "$(get tries 0)" "$MAX_TRIES" "$([ "$(get state)" != blocked ] || echo " · $(get reason)")"
    done
  done
  [ -z "$here" ] || [ "${2:-}" = -a ] || [ "${2:-}" = --all ] || echo "(dự án này; mọi dự án: status -a)"
  ;;
log) tail -n "${2:-30}" "$STATE/log" 2>/dev/null || echo "(chưa có gì)" ;;
done)
  [ $# -eq 2 ] || fail "dùng: done <tên>"
  find_step "$2"
  [ "$(get state)" = running ] || fail "bước $2 đang '$(get state)', không phải running"
  if [ -f "$S/check" ] && ! (cd "$(get dir)" && bash -c "$(get check)") >/dev/null 2>&1; then
    fail "chưa nhận: điều kiện xong chưa đạt — $(get check)"
  fi
  put state done
  log "$(get name): XONG bước"
  ;;
block)
  [ $# -eq 3 ] || fail "dùng: block <tên> '<lý do>'"
  find_step "$2"
  block "$3"
  ;;
resume)
  for S in $(steps); do
    [ "$(get state)" = blocked ] || continue
    unset_ tries errs errwait hang next wait reason
    read_status
    [ "$ST" != "ĐÃ DỪNG" ] || put killed 1 # người dùng cho chạy lại → được mở lại phiên họ đã dừng
    if [ -z "$ST" ] && [ -f "$S/prompt" ]; then put state pending; else put state running; fi
    log "$(get name): bỏ chặn"
  done
  timer_on
  ;;
rm)
  [ $# -eq 2 ] || fail "dùng: rm <tên>"
  exec 9>"$STATE/lock" # không xoá giữa lúc vòng canh đang xét chuỗi
  flock -w 30 9 || fail "vòng canh đang chạy, thử lại sau"
  find_step "$2"
  # bước đang chạy: xoá thì bước sau mở ngay trong khi phiên này vẫn làm → 2 phiên cùng lúc
  [ "$(get state)" != running ] || fail "bước $2 đang chạy — đợi xong, hoặc 'cct-guard block $2 <lý do>' rồi rm; bật lại canh (on) thì bước sau mở, phiên $2 vẫn chạy"
  rm -rf "${S:?}"
  log "$2: đã xoá bước (phiên không bị đụng)"
  ;;
clear)
  timer_off
  rm -rf "${STEPS:?}"
  log "đã xoá chuỗi"
  ;;
_tick) tick ;;
-h | --help | help) usage ;;
*)
  usage >&2
  exit 1
  ;;
esac
