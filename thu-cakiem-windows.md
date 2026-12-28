# Thử cakiem trên Windows

`cakiem` giúp bạn giao việc cho Claude rồi để máy tự làm: tắt cửa sổ hay tắt VS Code thì việc vẫn chạy, xong thì máy báo. Đây là bản thử, bạn giúp kiểm tra xem điều đó có đúng trên máy bạn không.

Mất khoảng 30 phút, phần lớn là ngồi đợi. Không cần gõ lệnh. Bài thử dùng một thư mục trống nên không đụng tới tài liệu của bạn, nhưng có dùng một phần hạn mức Claude.

Làm lần lượt từ trên xuống rồi gửi lại [phiếu kết quả](#phiếu-kết-quả). Vướng ở đâu thì dừng ở đó, chụp màn hình và ghi vào phiếu. Chỗ vướng chính là điều chúng tôi cần biết.

## Chuẩn bị

- File [cakiem-windows-amd64.exe](https://github.com/chonthieng/ai-cakiem/releases/latest/download/cakiem-windows-amd64.exe). Bấm vào tên để tải, hoặc dùng file người phụ trách gửi. Không lấy từ nơi khác.
- Tài khoản Claude bạn vẫn dùng.
- Một thư mục trống: vào Documents, tạo thư mục mới tên `thu-cakiem`.

## Bước 1: cài

1. Bấm đúp vào `cakiem-windows-amd64.exe`. Một cửa sổ nền đen hiện ra và tự cài.
2. Thấy chữ **Đã cài xong** thì bấm Enter.
3. Máy thiếu gì thì cửa sổ sẽ hỏi. Gõ `c` rồi Enter để đồng ý, `k` rồi Enter để từ chối:
   - **Claude Code**: đồng ý. Có thể mất vài phút.
   - **Git**: không bắt buộc, gõ `k` cũng được.
   - **Đăng nhập Claude**: đồng ý, rồi đăng nhập trong trang web vừa mở ra.
4. **Đạt** nếu bạn thấy menu có dòng **Giao việc mới**, và ngoài Desktop có biểu tượng **cakiem**.

> Nếu Windows hoặc phần mềm diệt virus chặn file, hãy dừng lại, chụp màn hình và báo người phụ trách. Đừng bấm bỏ qua cảnh báo, đừng tắt phần mềm bảo vệ.

Trong menu, dùng phím mũi tên lên xuống rồi Enter, hoặc bấm số đứng trước dòng cần chọn. Phím Esc để quay lại.

## Bước 2: giao việc rồi tắt VS Code

Đây là bước quan trọng nhất.

1. Mở VS Code như lúc làm việc bình thường.
2. Trong VS Code, chọn **Terminal → New Terminal**, gõ `cakiem` rồi Enter. Máy báo không có lệnh này thì tắt hẳn VS Code, mở lại rồi thử lần nữa.
3. Chọn **Giao việc mới**, chọn **Chọn thư mục khác…**, rồi chọn thư mục `thu-cakiem`. Hộp chọn thư mục có thể nằm khuất sau cửa sổ khác.
4. Chép dòng dưới, dán vào chỗ **Việc cần làm** rồi Enter:

   ```text
   Viết 15 truyện ngắn, mỗi truyện khoảng 300 chữ, lưu lần lượt vào truyen-01.md đến truyen-15.md. Viết xong truyện nào lưu ngay truyện đó. Không hỏi lại.
   ```

5. Claude hỏi bằng tiếng Anh **Trust this folder?** (có tin thư mục này không). Kiểm tra đúng là `thu-cakiem`, bấm mũi tên xuống để chọn **Yes, I trust this folder** rồi Enter.
6. Thấy chữ **Đã giao** thì **tắt hẳn VS Code** (File → Exit). Nhìn đồng hồ và nhớ giờ tắt.
7. Đợi khoảng 3 phút, đừng mở lại VS Code. Mở thư mục `thu-cakiem`, xem cột **Date modified**.
8. **Đạt** nếu có file `truyen-…` được lưu **sau** giờ bạn tắt VS Code.

## Bước 3: nhận thông báo

1. Đợi việc ở bước 2 làm xong. Đừng mở cửa sổ `cakiem`.
2. **Đạt** nếu góc phải màn hình hiện thông báo **Xong**. Không thấy thì bấm phím Windows + N (Windows 10: Windows + A) xem trong danh sách thông báo.
3. Bấm vào thông báo. **Đạt** nếu cửa sổ `cakiem` mở ra đúng việc vừa rồi.

Quá 15 phút không thấy gì thì mở biểu tượng **cakiem** trên Desktop, chọn **Xem việc đang chạy** và chép trạng thái của việc vào phiếu.

## Bước 4: trả lời khi Claude hỏi

1. Mở biểu tượng **cakiem**, chọn **Giao việc mới**, chọn thư mục `thu-cakiem`, rồi giao:

   ```text
   Hỏi tôi thích màu đỏ hay màu xanh. Đợi tôi trả lời rồi mới ghi màu đó vào file mau.txt.
   ```

2. Vào **Xem việc đang chạy**. Đợi việc chuyển thành **Cần bạn trả lời**; chưa đổi thì chọn **Làm mới danh sách**.
3. Chọn việc đó. Màn hình sẽ có một trong hai dòng sau:
   - **Mở ra trả lời Claude**: chọn dòng này, chọn một màu rồi Enter. Sau đó giữ `Ctrl` và bấm `Z` để quay lại `cakiem`.
   - **Nhắn trả lời**: chọn dòng này, gõ `màu xanh` rồi Enter.
4. **Đạt** nếu trong thư mục có file `mau.txt` ghi đúng màu bạn chọn.

## Bước 5: nhắn thêm vào việc cũ

1. Vào **Xem việc đang chạy**, chọn việc viết truyện, chọn **Nhắn thêm** rồi gõ: `Viết thêm truyen-16.md`.
2. **Đạt** nếu có file `truyen-16.md`, và trong danh sách vẫn chỉ có một việc viết truyện.

## Bước 6: điều khiển từ điện thoại (không bắt buộc)

Cần ứng dụng Claude trên điện thoại, đăng nhập cùng tài khoản với máy tính.

1. Trong menu, chọn **Điều khiển từ điện thoại**, chọn thư mục `thu-cakiem`, rồi làm theo chỉ dẫn trên màn hình. Để nguyên cửa sổ đó.
2. Trên điện thoại, nhắn: `Tạo file dien-thoai.txt có nội dung: xin chào`. Claude xin phép thì đồng ý trên điện thoại.
3. **Đạt** nếu trong thư mục có file `dien-thoai.txt`.
4. Quay lại máy tính, giữ `Ctrl` và bấm `C` để ngắt.

Máy báo tính năng này chưa được bật thì chép lời báo vào phiếu.

## Khi thử xong

Muốn dùng tiếp thì cứ dùng. Trong lúc thử, đừng giao việc khó quay lại, như xoá dữ liệu hay gửi thứ gì ra ngoài. Tắt máy hoặc để máy ngủ thì việc đang chạy cũng dừng.

Muốn gỡ: mở **Settings → Apps**, tìm **cakiem**, chọn **Uninstall**. Các file trong thư mục của bạn vẫn còn. Thư mục `thu-cakiem` thì xoá được.

## Phiếu kết quả

Chép phần dưới, điền rồi gửi người phụ trách. Đừng gửi kèm mật khẩu, mã đăng nhập hay nội dung công việc.

```text
Họ tên:
Windows 10 hay 11:

Bước 1, cài:                    Đạt / Không đạt
        Có bị Windows hoặc phần mềm diệt virus chặn không:
        Máy có hỏi cài Claude Code / Git / đăng nhập không, có suôn sẻ không:
Bước 2, tắt VS Code vẫn chạy:   Đạt / Không đạt
        Giờ tắt VS Code:
        Giờ lưu của file truyện cuối cùng:
Bước 3, hiện thông báo:         Đạt / Không đạt
        Bấm vào mở đúng việc:   Đạt / Không đạt
Bước 4, trả lời Claude:         Đạt / Không đạt
Bước 5, nhắn thêm:              Đạt / Không đạt
Bước 6, điện thoại:             Đạt / Không đạt / Chưa thử

Chỗ nào khó hiểu hoặc phải hỏi người khác:
Dùng cửa sổ chữ như vậy có ngại không:
Ảnh màn hình menu, thông báo, và lỗi nếu có:
```
