# cakiem cho Windows

Một file `cakiem.exe` vừa là bộ cài, vừa là menu, vừa là lệnh. Viết bằng Go, chạy trên phiên nền của Claude Code (`claude --bg`), không dùng tmux. Bản Linux là [../cakiem.sh](../cakiem.sh); hai bản bảo trì song song, chung tên lệnh, `VERSION` và trang release.

## Mã

| File | Nội dung |
|---|---|
| `main.go` | Vào chương trình; lệnh nội bộ bắt đầu bằng `_` |
| `cli.go`, `menu.go`, `ui.go` | Lệnh và `--help`; menu; đọc phím và vẽ màn hình |
| `claude.go` | **Mọi** lời gọi Claude Code. Claude đổi lệnh hay JSON thì chỉ sửa ở đây |
| `jobs.go`, `store.go`, `names.go` | Giao, nhắn, dừng, xoá việc; sổ việc; đặt tên |
| `hook.go` | Claude Code gọi vào khi xong, lỗi, cần trả lời; thông báo |
| `push.go`, `update.go`, `install.go` | Đẩy lên remote; cập nhật; cài, gỡ, kiểm máy lần đầu |
| `sys_windows.go` | Phần chỉ có trên Windows: registry, biểu tượng, thông báo, hộp chọn thư mục |
| `sys_other.go` | Bản thay thế để phát triển và thử trên Linux, không phát hành |

Sổ việc ở `%LOCALAPPDATA%\cakiem`, chương trình ở `%LOCALAPPDATA%\Programs\cakiem`.

## Thử

```bash
cd code/win
go vet ./... && GOOS=windows go vet ./...
go test ./...                    # dùng claude giả ở testdata/fakeclaude
go test -run TestPush ./...      # một test
```

Chạy với Claude thật mà không đụng sổ việc của mình: `CCT_HOME=$(mktemp -d) go run . ls`. Cài, cập nhật và gỡ thật chỉ thử trên máy ảo CI (`CCT_TEST_REGISTER=1`), vì ghi registry.

## Điều phải giữ

- Nhắn vào phiên đang mở thì phải `claude stop` và đợi **tiến trình chết hẳn** rồi mới `--resume`. Sổ của Claude bỏ `pid` sớm hơn khoảng một giây; resume lúc đó sẽ tạo bản sao.
- `_hook` không in gì và luôn thoát 0. Việc lâu (đẩy, thông báo) tách sang `_after`.
- Không tự trả lời hộp hỏi tin thư mục hay xin phép.
- `cakiem:` trang web nào cũng gọi được, nên chỉ được mở màn hình xem, không được làm gì.
- Chữ do Claude viết phải qua `clean` trước khi in.

## Khác bản Linux

| Chỗ | Windows | Vì sao |
|---|---|---|
| Không kèm lệnh | Mở menu | Người dùng không rành lệnh |
| `yes`, `no`, `r` | Chỉ cách mở việc ra trả lời | `claude --bg` không nhận phím từ ngoài |
| `s` khi việc đang chạy | Từ chối, bảo mở ra gõ | Như trên |
| `-m`, `--fork`, `--from`, `e`, `guard`, `watch`, phát hiện treo | Không có | Ngoài phạm vi bản đầu |
| Danh sách việc | Cả máy | Bản Linux theo từng dự án |
| Hai việc cùng thư mục | Chặn | Đã tắt bản sao ẩn để file hiện đúng chỗ |
| Tự đẩy khi xong | Mặc định tắt, bật bằng `cakiem push on` | An toàn cho người không rành Git |
| Kiểm code trước khi đẩy (`CCT_PUSH_CHECK`) | Không có | Dành cho người lập trình |
| Đặt tên theo số plan | Không có | Quy ước riêng của bên dùng bản Linux |
| `Stop` do hook khác yêu cầu làm tiếp | Vẫn báo | Để kết quả hiện ra là kết quả cuối |

Biến môi trường dùng chung: `CCT_PUSH=0`, `CCT_UPDATE_CHECK=0`, `CCT_UPDATE_URL`. Riêng bản này: `CCT_HOME` (sổ việc), `CCT_INSTALL_DIR`, `CCT_CLAUDE` (đường dẫn `claude`).
