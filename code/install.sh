#!/usr/bin/env bash
# Cài cakiem (alias cct), cct-guard và slash command /cakiem, /cct cho user hiện tại. Sửa script / skill → chạy lại.
# Chép bản cố định, không symlink vào repo: đổi nhánh hay sửa dở không ảnh hưởng bản đang dùng.
set -euo pipefail
src=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
bin=$HOME/.local/bin
skills=$HOME/.claude/skills
version=$(tr -d '[:space:]' <"$src/../VERSION")
[[ $version =~ ^[0-9]+(\.[0-9]+)+$ ]] || { echo "VERSION sai dạng: $version" >&2; exit 1; }

# ghi file tạm rồi đổi tên: script đang chạy giữ bản cũ, không lúc nào thiếu file
put() { # <quyền> <nguồn> <đích>
  install -m "$1" "$2" "$3.new.$$"
  mv -f "$3.new.$$" "$3"
}

bash -n "$src/cakiem.sh"
bash -n "$src/guard.sh"
grep -q '^CAKIEM_VERSION= ' "$src/cakiem.sh" || { echo "cakiem.sh thiếu dòng CAKIEM_VERSION=" >&2; exit 1; }
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
sed "s/^CAKIEM_VERSION= .*/CAKIEM_VERSION=$version/" "$src/cakiem.sh" >"$tmp"

mkdir -p "$bin" "$skills/cct" "$skills/cakiem"
put 755 "$src/guard.sh" "$bin/cct-guard"
put 644 "$src/skill/SKILL.md" "$skills/cct/SKILL.md"
ln -sfn ../cct/SKILL.md "$skills/cakiem/SKILL.md"
ln -sfn cct "$bin/cakiem"
put 755 "$tmp" "$bin/cct" # sau cùng: file này mang số phiên bản, dở giữa chừng thì 'cakiem update' vẫn cài lại được
echo "Đã cài $version: $bin/{cakiem,cct,cct-guard} · $skills/{cakiem,cct}/SKILL.md"
