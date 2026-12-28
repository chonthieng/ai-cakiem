# ai-cakiem

<!-- windows -->
## Windows: cài và dùng trong ba bước

1. **Tải** [cakiem-windows-amd64.exe](https://github.com/chonthieng/ai-cakiem/releases/latest/download/cakiem-windows-amd64.exe) (máy chip ARM thì lấy [bản arm64](https://github.com/chonthieng/ai-cakiem/releases/latest/download/cakiem-windows-arm64.exe)).
2. **Bấm đúp** vào file vừa tải. Máy tự cài, không cần quyền quản trị. Thiếu Claude Code thì chương trình hỏi rồi cài giúp; chưa đăng nhập thì mở trang đăng nhập.
3. Mở biểu tượng **cakiem** trên Desktop, chọn **Giao việc mới**, chọn thư mục, viết việc cần làm rồi bấm Enter.

Giao xong có thể đóng cửa sổ hoặc tắt VS Code. Máy sẽ hiện thông báo khi việc xong, bị lỗi, hoặc khi Claude cần bạn trả lời; bấm vào thông báo để mở việc đó. Cần để máy bật: tắt máy hoặc để máy ngủ thì việc cũng dừng.

Bản Windows đang là **bản thử**. Muốn giúp kiểm tra thì làm theo [hướng dẫn thử](https://github.com/chonthieng/ai-cakiem/blob/main/thu-cakiem-windows.md).

Windows chặn file hoặc phần mềm diệt virus cảnh báo thì đừng tự bỏ qua, hãy báo IT. Gỡ: Settings → Apps → cakiem. Người quen dùng lệnh: `cakiem --help`.

Phần còn lại của trang này nói về bản Linux.
<!-- /windows -->

## Linux

`cakiem` chạy Claude Code nền trong tmux: giao việc xong có thể đóng SSH hoặc VS Code, việc vẫn chạy. Phiên dừng thì báo xong, lỗi hay đang chờ bạn; bạn xem, trả lời, nhắn thêm hoặc mở lại lúc nào cũng được.

`cct` là tên gọi khác của `cakiem`, dùng như nhau.

- [Cài đặt](#cài-đặt)
- [Bắt đầu nhanh](#bắt-đầu-nhanh)
- [Cú pháp và thứ tự đối số](#cú-pháp-và-thứ-tự-đối-số)
- [Các lệnh](#các-lệnh)
- [Chế độ quyền](#chế-độ-quyền)
- [Trạng thái phiên](#trạng-thái-phiên)
- [Trả lời khi phiên chờ](#trả-lời-khi-phiên-chờ)
- [Tự đẩy lên remote](#tự-đẩy-lên-remote)
- [Chạy chuỗi việc khi không có người](#chạy-chuỗi-việc-khi-không-có-người)
- [Biến môi trường](#biến-môi-trường)
- [Sự cố thường gặp](#sự-cố-thường-gặp)

## Cài đặt

Cần Linux có `tmux`, `jq`, `git` và `claude` đã đăng nhập. `cakiem guard` cần thêm systemd.

```bash
git clone https://github.com/chonthieng/ai-cakiem
cd ai-cakiem
code/install.sh
loginctl enable-linger "$USER"   # giữ phiên sống khi bạn đăng xuất hết; bắt buộc nếu dùng guard
```

Lệnh được cài vào `~/.local/bin` (thư mục này phải có trong `PATH`), slash command `/cakiem` vào `~/.claude/skills`. Lên bản mới: `cakiem update`.

## Bắt đầu nhanh

Đứng trong một git repo bất kỳ:

```bash
cakiem sua-lint 'sửa hết lỗi lint, commit, đừng đổi hành vi'   # mở phiên tên sua-lint
cakiem ls                                                     # các phiên đang làm gì
cakiem v sua-lint                                             # xem màn hình
cakiem yes sua-lint                                           # duyệt lệnh đang xin quyền
cakiem s sua-lint 'chạy thêm test'                            # nhắn thêm việc
cakiem k sua-lint                                             # dừng
cakiem c sua-lint 'làm nốt phần còn lại'                       # mở lại, còn nguyên lịch sử
```

Trong Claude Code, gõ `/cakiem` với cùng cú pháp, ví dụ `/cakiem ls`. Riêng `a` và `watch` cần terminal.

## Cú pháp và thứ tự đối số

```text
cakiem [-m 1|2] [--fork | --from <nguồn>] [<tên>] '<prompt>'     mở phiên mới
cakiem [-m 1|2] c <tên> ['<prompt>']                             mở lại phiên đã dừng
cakiem <lệnh> <tên> [đối số của lệnh]                            làm việc với phiên đã có
```

Thứ tự từ trái sang phải là bắt buộc:

| Vị trí | Đối số | Ý nghĩa |
|---|---|---|
| 1 | `-m 1` hoặc `-m 2` | Chế độ quyền. Luôn đứng đầu; đặt sau tên hay prompt là sai. |
| 2 | `--fork` hoặc `--from <nguồn>` | Mang theo lịch sử của một cuộc chat có sẵn. Đứng trước tên. |
| 3 | `<tên>` | Tên phiên, không bắt buộc. Chỉ gồm `a-z`, `0-9`, `-`. |
| 4 | `'<prompt>'` | Việc cần làm. Là **một** đối số nên phải đặt trong nháy. |

```bash
cakiem -m 2 --from sua-lint viet-test 'viết test cho phần vừa sửa'
#      └ 1  └ 2             └ 3       └ 4
```

**Tên hay prompt?** Đối số đầu chỉ có chữ thường không dấu, số và `-` thì được hiểu là tên. Có dấu, chữ hoa hoặc khoảng trắng thì là prompt, và `cakiem` tự đặt tên từ prompt.

| Gõ | Kết quả |
|---|---|
| `cakiem sua-lint 'sửa lỗi lint'` | Phiên `sua-lint` |
| `cakiem 'sửa lỗi lint trang đơn'` | Tự đặt tên `sua-loi-lint` |
| `cakiem review spec 047` | Báo lỗi vì prompt không nằm trong nháy; không mở phiên |
| `cakiem --auto review spec 047` | Coi tất cả là prompt và tự đặt tên. `--` cũng có tác dụng này |
| `cakiem 054` | Mở phiên `054` với prompt "tiếp tục code plan 054"; chỉ dùng được khi repo có `.dev/plans/054-*` |

**Viết prompt**

- Dùng nháy đơn `'…'` để shell không xử lý `$`, `*`, `!`, `;`… Prompt có dấu `'` thì dùng `"…"`.
- Kèm file hoặc thư mục bằng `@`: `cakiem 'rà lại @code/cakiem.sh'`. Đường dẫn tính từ gốc repo.
- Prompt mở đầu bằng `/` là gọi slash command: `cakiem review '/code-review high'`.
- Prompt không được mở đầu bằng `-`.
- Đừng đặt tên phiên trùng tên lệnh như `ls`, `log`, `push`, `update`.

Phiên chạy ở gốc repo nơi bạn gọi lệnh. Muốn nhiều việc song song không giẫm chân nhau thì mỗi việc dùng một git worktree.

## Các lệnh

`<tên>` là tên phiên. Cột "Tên dài" gõ thay cho lệnh ngắn đều được.

### Mở phiên

| Lệnh | Dùng khi |
|---|---|
| `cakiem [<tên>] '<prompt>'` | Giao việc mới. Phiên bắt đầu trắng, chỉ biết CLAUDE.md, memory và prompt. |
| `cakiem --fork [<tên>] '<prompt>'` | Giao tiếp từ chính cuộc chat đang gõ, mang theo lịch sử. Chỉ gọi được trong Claude Code: `/cakiem --fork …`. |
| `cakiem --from <tên\|uuid> [<tên-mới>] '<prompt>'` | Tách nhánh từ một phiên khác. Phiên gốc không bị ảnh hưởng. |
| `cakiem c <tên> ['<prompt>']` | Mở lại phiên đã dừng, cùng lịch sử. Phiên còn mở mà có prompt thì gửi thẳng vào. |

Nhánh `--fork` và `--from` mang cả lịch sử chat nên tốn token hơn khi cuộc chat dài.

### Xem

| Lệnh | Tên dài | Ý nghĩa |
|---|---|---|
| `cakiem ls [<tên> \| -p \| -a]` | `status` | Liệt kê phiên và trạng thái. Không đối số hoặc `-p` (`--project`): dự án này, gồm worktree và phiên đã dừng. `-a` (`--all`): cả máy. `<tên>`: một phiên. |
| `cakiem v <tên> [N]` | `view`, `show` | In N dòng cuối màn hình (mặc định 40). Phiên đang chờ thì in kèm lệnh trả lời. |
| `cakiem a <tên>` | `attach` | Vào hẳn phiên để xem và gõ. Ra bằng `Ctrl-b d`; `Ctrl-c`, `Ctrl-d` hay `/exit` có thể làm Claude thoát. |
| `cakiem log [N]` | | N sự kiện gần nhất của mọi phiên (mặc định 20). |
| `cakiem watch [N]` | | In N sự kiện gần nhất (mặc định 10) rồi theo dõi liên tục. `Ctrl-C` để thoát. |

### Điều khiển

| Lệnh | Tên dài | Ý nghĩa |
|---|---|---|
| `cakiem s <tên> '<tin>'` | `send` | Nhắn thêm. Claude đang bận thì tin xếp hàng, làm sau việc hiện tại. |
| `cakiem e <tên> '<tin>'` | `edit` | Ngắt việc đang làm rồi gửi tin, để đổi hướng ngay. |
| `cakiem yes <tên>` / `cakiem no <tên>` | | Duyệt hoặc từ chối lệnh đang xin quyền. |
| `cakiem r <tên> <phím>…` | `reply` | Gửi phím vào hộp thoại, theo thứ tự: `cakiem r x 1`, `cakiem r x Down Enter`, `cakiem r x Escape`. |
| `cakiem k <tên>` | `kill`, `stop` | Dừng phiên. Vẫn mở lại được bằng `c`. |
| `cakiem clear <tên\|uuid>…` | | Bỏ phiên đã xong hoặc đã dừng khỏi danh sách. Nhận nhiều tên. Lịch sử chat vẫn còn. |
| `cakiem clear --all` | | Bỏ mọi phiên đã xong hoặc đã dừng của dự án; hỏi `y/N` trước. Máy có `scratchpad-clean` thì xoá luôn thư mục tạm của phiên. |

`s` hay `e`? Bổ sung việc thì dùng `s`; Claude đang đi sai hướng thì dùng `e`.

### Khác

| Lệnh | Ý nghĩa |
|---|---|
| `cakiem push [<thư mục>]` | Đẩy nhánh hiện tại lên remote ngay. Mặc định là repo đang đứng. |
| `cakiem guard <lệnh>` | Chạy chuỗi việc khi không có người, xem [bên dưới](#chạy-chuỗi-việc-khi-không-có-người). |
| `cakiem update [--check \| --yes]` | Lên bản mới nhất; hỏi trước khi cài. `--check` chỉ xem có bản mới không, `--yes` (`-y`) không hỏi. Phiên đang chạy không bị dừng. `cakiem upgrade` cũng vậy. Có bản mới thì `ls` và lúc mở phiên tự nhắc một dòng. |
| `cakiem --version` | Số phiên bản đang dùng. Cũng là `-V`, `version`. |
| `cakiem --help` | Hướng dẫn trong terminal. Cũng là `-h`, `help`, hoặc không đối số. |

## Chế độ quyền

| Cờ | Claude được làm gì | Hợp với |
|---|---|---|
| không có | Tự sửa file; lệnh ngoài danh sách cho phép trong settings thì chờ duyệt | Việc thường ngày |
| `-m 1` | Hỏi trước khi làm, hỏi bạn khi cần quyết | Việc nhạy cảm, bạn ngồi cạnh |
| `-m 2` | Làm hết không hỏi, tự chọn phương án và ghi lý do | Việc chạy một mình, trong môi trường chấp nhận được rủi ro |

- `-m 2` chạy Claude ở chế độ `bypassPermissions`, nghĩa là không có bước chặn lệnh nguy hiểm. Lần đầu phải tự chấp nhận: chạy `claude --permission-mode bypassPermissions`, chọn "Yes, I accept", rồi thoát.
- Mở lại bằng `c` thì giữ chế độ cũ; muốn đổi: `cakiem -m 1 c <tên>`.
- `cakiem` tự đánh dấu "đã tin" thư mục của phiên nếu nó nằm trong `$HOME`.

## Trạng thái phiên

| Trạng thái | Nghĩa | Nên làm |
|---|---|---|
| 🟢 `ĐANG CHẠY` | Claude đang làm | |
| ✅ `XONG` / ⚪ `RẢNH` | Hết việc, chờ tin mới | `s` để giao tiếp, `clear` để dọn |
| ⏳ `CHỜ LỆNH NỀN` | Đợi test, build… chạy nền; xong sẽ tự làm tiếp | Để yên |
| ⏳ `CHỜ DUYỆT` | Xin quyền chạy một lệnh | `yes` hoặc `no` |
| ⏳ `CHỜ TRẢ LỜI` | Hỏi bạn chọn phương án | `v` để xem câu hỏi, `r` để chọn |
| 🔴 `NGHI TREO` | Im từ 15 phút trở lên; chỉ là cảnh báo | `v` để xem, rồi `e` hoặc `k` |
| 🔴 `KẸT KHỞI ĐỘNG` | Đứng ở hộp thoại lúc mở, như đăng nhập hay duyệt MCP | `a` để vào trả lời |
| ❌ `LỖI` | Lỗi API, hết lượt dùng, hoặc Claude thoát bất thường | `log` để xem lý do; `s` nếu còn mở, `c` nếu đã tắt |
| ⏹ `ĐÃ DỪNG` | Đã tắt | `c` để mở lại |

## Trả lời khi phiên chờ

Có bốn cách, trả lời ở một nơi là đủ:

- **Lệnh**: `cakiem yes | no | r`. Terminal thường đang đứng trong cùng dự án sẽ tự in câu hỏi kèm lệnh trả lời.
- **Menu tmux**: tự hiện ở cửa sổ tmux cùng dự án. `1` duyệt, `x` từ chối, `1`–`9` chọn đáp án, `v` xem màn hình, `o` vào phiên, `q` để sau.
- **Phím tắt tmux**: `Ctrl-b j` tới phiên chờ lâu nhất, `Ctrl-b J` mở danh sách phiên đang chờ.
- **Trong phiên**: `cakiem a <tên>`.

## Tự đẩy lên remote

Phiên `XONG` thì `cakiem` tự push các commit của nhánh hiện tại, nếu nhánh đã có upstream. Remote có commit mới thì rebase trước. Không bao giờ force push.

| Kết quả | Nghĩa | Mã thoát của `push` |
|---|---|---|
| `ĐÃ ĐẨY` | Xong. Không có gì để đẩy cũng trả về 0 | 0 |
| `HOÃN ĐẨY` | Cần rebase nhưng còn file chưa commit, hoặc Claude khác đang chạy cùng thư mục | 3 |
| `CHỜ ĐẨY` | Xung đột, kiểm tra lỗi hoặc push bị từ chối. Gỡ tay rồi chạy `cakiem push` | 2 |

Không muốn tự đẩy: mở phiên bằng `CCT_PUSH=0 cakiem …`.

## Chạy chuỗi việc khi không có người

`cakiem guard` chạy lần lượt các bước của một dự án: bước trước xong mới mở bước sau. Cứ 3 phút nó kiểm tra một lần; phiên lỗi, treo hoặc máy khởi động lại thì tự nối lại. Các dự án khác nhau chạy song song.

```bash
cakiem guard add buoc-1 'làm phần API, commit khi xong' --check 'npm test'
cakiem guard add buoc-2 'làm phần giao diện, commit khi xong' --check 'npm run build'
cakiem guard on
cakiem guard status
```

Thứ tự đối số: `cakiem guard add [-m 1|2] <tên> '<prompt>' [--check '<lệnh>']`. Ở đây `-m` đứng **sau** `add`.

| Lệnh | Ý nghĩa |
|---|---|
| `guard add [-m 1\|2] <tên> '<prompt>' [--check '<lệnh>']` | Thêm bước mở phiên mới vào cuối chuỗi. |
| `guard join [-m 1\|2] <tên> [--check '<lệnh>']` | Thêm bước canh một phiên đang có. |
| `guard on` / `guard off` | Bật / tắt canh. Tắt không dừng phiên nào. |
| `guard status [-a]` | Xem chuỗi của dự án này; `-a` là mọi dự án. |
| `guard log [N]` | N dòng nhật ký gần nhất (mặc định 30). |
| `guard resume` | Bỏ chặn mọi bước đang bị chặn và bật canh lại. |
| `guard rm <tên>` | Xoá một bước không đang chạy. Không đụng phiên. |
| `guard clear` | Tắt canh và xoá chuỗi của **mọi** dự án. Không đụng phiên. |
| `guard done <tên>` / `guard block <tên> '<lý do>'` | Phiên tự gọi để báo xong / báo cần người quyết. |

- `--check` là lệnh trả về 0 khi việc xong thật. Có nó thì bước chỉ được tính xong khi lệnh đạt; không có thì tin lời phiên.
- Không có `-m`, việc cần xin quyền bị từ chối ngay và Claude tự tìm cách khác. Guard không bao giờ duyệt thay bạn.
- Chuỗi bị chặn khi: nối lại 3 lần vẫn đứng, kẹt khởi động, push cần người gỡ, hoặc bạn tự dừng phiên. Xem lý do bằng `guard status`, gỡ xong thì `guard resume`.
- Đừng `k` hay `clear` phiên đang được canh. Muốn tạm dừng thì dùng `guard off`.

## Biến môi trường

Đặt trước lệnh, ví dụ `CCT_PUSH=0 cakiem sua-lint '…'`.

| Biến | Mặc định | Tác dụng |
|---|---|---|
| `CCT_PUSH` | `1` | `0`: phiên không tự push. |
| `CCT_TTY` | `1` | `0`: phiên không in thông báo ra terminal thường. |
| `CCT_PERMISSION_MODE` | `acceptEdits` | Chế độ quyền của Claude khi không dùng `-m`. |
| `CCT_PUSH_CHECK` | tự chọn | Lệnh kiểm tra chạy sau khi rebase, trước khi push; dùng với `cakiem push`. |
| `CCT_HANG_MIN` | `15` | Số phút im lặng để báo `NGHI TREO`. Áp dụng khi tiến trình canh treo khởi động. |
| `CCT_TRUST_UNDER` | `$HOME` | Chỉ tự đánh dấu "đã tin" thư mục nằm dưới đây. |
| `CCT_UPDATE_CHECK` | `1` | `0`: không hỏi mạng và không nhắc bản mới. |
| `NO_COLOR` | | `1`: `ls` không tô màu. |

## Sự cố thường gặp

| Hiện tượng | Cách xử lý |
|---|---|
| `cakiem: command not found` | Chạy `code/install.sh`; kiểm tra `~/.local/bin` có trong `PATH`. |
| Phiên đứng lâu | `cakiem v <tên>`. Đang chờ thì cuối màn hình có sẵn lệnh trả lời. |
| `đã có phiên <tên>` | Giao tiếp bằng `cakiem s`, hoặc đặt tên khác. |
| Claude thoát ngay khi mở | `cakiem log 1` để xem lý do; chạy thử `claude` trong thư mục đó. |
| Trả lời mà phiên không nhận | `cakiem a <tên>`, xoá chữ trong ô nhập (`Ctrl-u`) rồi trả lời. |
| Máy khởi động lại, mất phiên | `cakiem ls` để xem phiên đã dừng, `cakiem c <tên>` để mở lại. |

