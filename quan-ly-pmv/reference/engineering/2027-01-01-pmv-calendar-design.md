# Thiết kế: lịch riêng của PMV trên Supabase và web lịch

Trạng thái: người dùng đã duyệt ngày 2027-01-01. Ngày viết: 2027-01-01.

Ký hiệu: **[Người dùng]** là điều người dùng đã quyết; **[Đề xuất]** là lựa chọn của người thiết kế, sửa được khi duyệt.

## 1. Mục đích

Google Calendar hay lỗi và gây khó chịu **[Người dùng]**. Lịch PMV trở thành nơi giữ dữ liệu gốc, lưu trên Supabase riêng, xem và sửa được từ app A54 lẫn laptop.

Thành công nghĩa là lịch mở ra luôn có dữ liệu, sửa ở một nơi thì nơi kia thấy, và không còn phần nào phụ thuộc Google.

## 2. Phạm vi

**Mục tiêu**

- Tạo, sửa, xóa sự kiện trong app; chạy được khi mất mạng.
- Web chỉ có lịch, đọc thẳng Supabase, chạy trên máy chủ riêng qua Tailscale (ban đầu dự định Vercel), chỉnh sửa được trên laptop **[Người dùng]**.
- Tạo và xem Ghi chú theo ngày ngay trong lịch, trên cả app và web **[Người dùng]**.
- Widget Lịch 4×2 dùng dữ liệu PMV.
- Nhập một lần sự kiện cũ từ Google **[Đề xuất]**.

**Không làm**

- Thông báo nhắc giờ: người dùng tự xem lịch **[Người dùng]**.
- Đồng bộ hai chiều với Google, mời người khác, chia sẻ lịch, nhiều lịch con.
- Đưa thu chi hoặc chức năng PMV khác lên web.
- Web chạy offline.

**Không được xảy ra:** lỗi lịch làm hỏng sổ thu chi; mất sự kiện mà không báo; sửa hoặc xóa dữ liệu trên Google.

## 3. Các cách đã cân nhắc

| Cách | Đánh đổi | Kết quả |
|---|---|---|
| Web riêng React + TypeScript, gọi thẳng Supabase | Nhẹ, không thêm máy chủ; phải viết UI web và có hai bản tính lặp lại | **Người dùng chọn**; sau đó thêm một máy chủ nhỏ để chỉ cần mật khẩu trang |
| Flutter web từ app hiện có | Dùng lại UI; lõi lưu trữ đang dùng `dart:io` và SQLite native nên phải sửa phần giữ sổ thu chi | Loại |
| Next.js có máy chủ trung gian | Dễ mở rộng; thêm một lớp có thể lỗi mà chưa có nhu cầu | Loại |

## 4. Kiến trúc

```
App A54: UI lịch -> SQLite + outbox -> finance_apply --+
            |                                          +--> Supabase: calendar_events
            +-> bản chụp sự kiện -> Widget 4x2         |
Web (máy chủ riêng): UI lịch -> /api/calendar ---------+
```

- Đọc: `select` trên `calendar_events` và `notes`, RLS giới hạn theo chủ dữ liệu.
- Ghi: chỉ qua RPC `finance_apply` sẵn có, cho cả app và web. Không cấp quyền ghi trực tiếp vào bảng.

## 5. Dữ liệu

Migration mới `015_pmv_calendar_events.sql`, không sửa migration cũ. Bảng `calendar_events` có các cột metadata giống các bảng khác (`id`, `user_id`, `created_at`, `updated_at`, `client_modified_at`, `mutation_id`, `deleted_at`) và:

| Cột | Kiểu | Ý nghĩa |
|---|---|---|
| `title` | text | Bắt buộc, không rỗng sau khi trim |
| `note` | text, null được | Ghi chú |
| `color` | text | Một khóa trong bảng 8 màu dùng chung app/web |
| `all_day` | boolean | Cả ngày |
| `starts_at`, `ends_at` | `timestamp` không múi giờ | Giờ trên đồng hồ; `ends_at` không bao gồm |
| `repeat_freq` | text | `none`, `daily`, `weekly`, `monthly`, `yearly` |
| `repeat_interval` | integer | Mỗi N kỳ, từ 1 |
| `repeat_weekdays` | integer[] | Chỉ cho `weekly`; 1 là thứ Hai, 7 là Chủ nhật |
| `repeat_until` | date, null được | Ngày cuối còn lặp, bao gồm ngày này |
| `excluded_dates` | date[] | Ngày bắt đầu của các lần bị bỏ |

Ràng buộc:

- Sự kiện cả ngày bắt đầu và kết thúc lúc 00:00, `ends_at > starts_at`.
- Sự kiện có giờ cho phép `ends_at >= starts_at`.
- `weekly` phải có ít nhất một thứ trong tuần; các kiểu khác để mảng rỗng.
- Client luôn gửi đủ mọi cột, vì `jsonb_populate_record` ghi NULL cho khóa bị thiếu.

**Giờ không gắn múi giờ [Đề xuất]:** 9:00 luôn là 9:00 dù thiết bị ở đâu. Cách này hợp với lịch một người dùng và tránh lệch ngày. Đổi lại, khi đi nước ngoài, sự kiện không tự quy đổi sang giờ địa phương.

Migration bật và ép RLS, thêm policy đọc theo chủ, trigger `finance_stamp`, index đồng bộ, và thêm `calendar_events` vào danh sách cho phép của `finance_apply` theo cách migration 012 đã làm: dừng nếu nội dung hàm không như dự kiến.

## 6. Quy tắc lặp lại

- Lặp tính từ `starts_at`; mỗi lần giữ nguyên thời lượng.
- `weekly` với N > 1 đếm tuần từ tuần chứa `starts_at`, tuần bắt đầu thứ Hai.
- Ngày bắt đầu phải thuộc `repeat_weekdays`; form tự thêm thứ đó.
- Lặp hằng tháng vào ngày 29–31 và hằng năm vào 29/2: bỏ qua kỳ không có ngày đó, không dồn sang ngày khác **[Đề xuất]**.
- Sửa hoặc xóa một sự kiện lặp thì hỏi **Chỉ lần này** hay **Tất cả các lần** **[Đề xuất]**:
  - Xóa một lần: thêm ngày đó vào `excluded_dates`.
  - Sửa một lần: thêm vào `excluded_dates` và tạo một sự kiện đơn, trong cùng một thao tác `finance_apply`.
  - Không có lựa chọn "lần này và các lần sau".
- Khi sửa **Tất cả** và đổi ngày bắt đầu hoặc kiểu lặp, xóa `excluded_dates` cũ và báo trước cho người dùng.

Dart và TypeScript mỗi bên có một hàm thuần: nhận sự kiện và khoảng ngày, trả các lần xuất hiện. Cả hai chạy chung file ca kiểm thử `quan-ly-pmv/calendar-fixtures/recurrence.json`.

## 7. Hiển thị và tạo mới (chung cho app và web)

**Lưới tháng**

- Sự kiện hiển thị dạng `Tên (09:00 - 10:00)` **[Người dùng]**. Sự kiện cả ngày chỉ hiện `Tên` **[Đề xuất]**.
- Ô ngày trên điện thoại hẹp: nhãn được xuống tối đa hai dòng rồi cắt bằng dấu ba chấm; phần không đủ chỗ gộp thành `+N` **[Đề xuất]**.
- Ghi chú không ghim không hiển thị trên lưới tháng. Ghi chú nào cũng không tính vào độ đậm của ngày **[Người dùng]**. Widget cũng không hiện Ghi chú **[Đề xuất]**.

**Chi tiết ngày:** bấm một ngày thì hiện hai cột **Sự kiện** và **Ghi chú** **[Người dùng]**.

- Không có khung dòng thời gian, chỉ là danh sách sắp theo thời gian **[Người dùng]**.
- Sự kiện: cả ngày trước, sau đó theo giờ bắt đầu. Ghi chú không có giờ nên mục ghim đứng trước, sau đó theo thời điểm tạo **[Đề xuất]**.
- App đặt phần này dưới lưới tháng; web đặt ở bảng bên phải. Mỗi cột cuộn riêng. Bấm một mục để sửa hoặc xóa.

**Tạo mới [Đề xuất]**

- Mỗi cột có nút `+` riêng, mở form đúng loại cho ngày đang chọn. Nhấn giữ ngày (app) hoặc bấm đúp ngày (web) mở nhanh form Sự kiện.
- Ghi chú ghim có màu đỏ và hiện trong ô ngày của lịch tháng, trên các sự kiện, kèm biểu tượng ghim **[Người dùng]**. Ghi chú không ghim chỉ hiện ở cột Ghi chú.
- Kéo sự kiện (từ lưới hoặc cột bên dưới/bên cạnh) hay ghi chú (từ cột Ghi chú) thả lên ngày khác để chuyển ngày **[Người dùng]**. App: nhấn giữ rồi kéo. Web: kéo bằng chuột, Esc để hủy.
  - Giờ và thời lượng giữ nguyên. Giữ trên mũi tên tháng để lật tháng khi đang kéo. Thả xong thì chọn ngày đích.
  - Sự kiện lặp hỏi Chỉ lần này/Tất cả các lần. Chuyển tất cả dời cả ngày trong tuần, ngày kết thúc lặp và các ngày đã bỏ qua. Không cho chuyển tất cả khi chuỗi không thể dời đều (lặp tháng/năm sang tháng khác, lặp nhiều tuần một lần mà các thứ bị tách tuần).
- Form có nút chuyển Sự kiện/Ghi chú khi tạo mới, giữ lại chữ đã gõ. Khi sửa thì không đổi loại.
- Sự kiện: tiêu đề, cả ngày, bắt đầu, kết thúc, màu, lặp lại, ghi chú. Mặc định dài 1 tiếng; hôm nay lấy giờ tròn kế tiếp, ngày khác lấy 9:00.
- Ghi chú: tiêu đề, ngày, nội dung, ghim. Đóng form đang nhập dở phải hỏi lại.

**Khung nhập (người dùng đã duyệt)**

- App: bảng trượt từ dưới lên. Web: hộp thoại giữa màn hình. Cùng các ô, cùng thứ tự; con trỏ nằm sẵn ở tiêu đề; nút Lưu ở đầu khung.
- Sự kiện, theo thứ tự: Tiêu đề; Cả ngày; Bắt đầu; Kết thúc; Màu; Lặp lại; `+ Thêm ghi chú` (bấm mới mở ô).
  - Bật Cả ngày thì ẩn ô giờ. Đổi bắt đầu thì kết thúc dời theo, giữ thời lượng. Kết thúc trước bắt đầu thì báo dưới ô và chặn lưu.
  - Màu nhớ lựa chọn lần trước trên thiết bị.
  - Chọn kiểu lặp mới hiện: Mỗi N kỳ, các thứ (chỉ hằng tuần), ngày kết thúc hoặc Không kết thúc.
- Ghi chú: Tiêu đề; Nội dung chiếm phần lớn khung và tự cao thêm; hàng cuối có Ngày và Ghim. Trống tiêu đề thì lấy dòng đầu của nội dung; trống cả hai thì không cho lưu.
- Khi sửa: bỏ nút chuyển loại, thêm Xóa ở cuối; sự kiện lặp hỏi phạm vi theo mục 6.
- Web: Enter ở tiêu đề để lưu, `Ctrl+Enter` lưu từ mọi ô, `Esc` đóng.

**Lưu Ghi chú [Đề xuất]**

- Dùng chung bảng `notes` với mục Ghi chú của PMV; `reminder_at` là ngày đặt trên lịch, tính theo giờ thiết bị. Không cần đổi bảng `notes`.
- Ghi chú cũ có `reminder_at` tự xuất hiện ở chi tiết ngày; không có ngày thì chỉ nằm trong mục Ghi chú.
- Khi sửa phải gửi lại đủ các cột, gồm cả liên kết người, công nợ và giao dịch, để web không làm mất liên kết.

## 8. App A54

- Thêm `Entity.calendarEvents`, dùng lại SQLite, outbox và `SyncEngine`. SQLite lưu JSON theo entity nên không cần đổi schema cục bộ.
- Giữ giao diện tháng: thứ Hai đầu tuần, 42 ô, độ đậm theo số sự kiện, không ngày âm.
- Màn lịch không còn yêu cầu quyền để hoạt động.

**Widget:** Flutter tính sẵn các lần xuất hiện từ tháng trước đến hết 12 tháng sau rồi gửi bản chụp sang native; widget chỉ đọc bản chụp. Bản chụp được cập nhật khi dữ liệu lịch đổi và khi mở app, và bị xóa khi đăng xuất hoặc đổi chủ. Giữ chọn ngày trên widget và mở app đúng ngày.

Giới hạn: sửa trên web khi app đang đóng thì widget chỉ cập nhật sau khi mở app.

## 9. Nhập từ Google

- Thay màn Cài đặt lịch bằng màn nhập, chọn sẵn những lịch Google đang hiển thị trong PMV.
- Đọc qua Calendar Provider với quyền `READ_CALENDAR` hiện có; không ghi vào Google.
- Trước khi nhập, hiện số sự kiện sẽ thêm. Sau khi nhập, báo số đã thêm, đã bỏ qua và không chuyển được.
- ID ổn định sinh từ ID sự kiện Google. Nhập lại sẽ bỏ qua mục đã có, kể cả mục đã sửa hoặc đã xóa trong PMV.
- Quy tắc lặp khớp mục 6 thì giữ dạng lặp. `COUNT` đổi thành `repeat_until`. Lần bị hủy hoặc bị sửa riêng trở thành ngày loại trừ và sự kiện đơn.
- Quy tắc lặp phức tạp hơn: tách thành sự kiện đơn từ 1 năm trước đến 2 năm sau, và liệt kê rõ trong kết quả.
- Gửi theo lô không quá 100 bản ghi, đúng giới hạn của `finance_apply`; không tách một chuỗi lặp khỏi các lần sửa riêng nếu chúng vừa một lô.

## 10. Web lịch

- Đặt tại `quan-ly-pmv/web/`: Vite, React, TypeScript, `@supabase/supabase-js`; file tĩnh và một hàm máy chủ.
- Chỉ hỏi một mật khẩu trang, không hỏi tài khoản **[Người dùng, 2027-01-01, thay cho đăng nhập tài khoản]**.
- Giao diện theo mục 7, cùng quy tắc màu và độ đậm với app; hỗ trợ sáng/tối, tiếng Việt.
- Phím tắt: mũi tên chuyển tháng, `T` về hôm nay, `N` tạo sự kiện, `G` tạo ghi chú, `Esc` đóng form.
- Chỉ tải ghi chú có ngày; không có màn quản lý toàn bộ Ghi chú.
- Tải lại khi quay lại tab và mỗi 30 giây khi tab đang mở; không ghi đè form đang nhập.
- Lưu lỗi thì giữ nguyên nội dung form và báo lỗi. Thử lại dùng cùng `operation_id` nên không tạo trùng.

**Bảo mật**

- `server/app.ts` hỏi mật khẩu trang (`CALENDAR_PASSWORD`) ở máy chủ trước khi trả bất kỳ file nào; cookie ký, `HttpOnly`, 30 ngày. Đổi mật khẩu thì mọi máy phải nhập lại.
- Tài khoản PMV chỉ nằm trong biến môi trường máy chủ; `server/calendar.ts` đăng nhập thay người dùng và không trả phiên về trình duyệt.
- Phần này chỉ nhận `calendar_events`, `notes`; mật khẩu trang không mở được dữ liệu thu chi.
- CSP chỉ cho kết nối về chính trang, không nhúng script bên thứ ba, và đặt `noindex`.

## 11. Xung đột và lỗi

- Theo cơ chế hiện có của `finance_apply`: bản có `client_modified_at` mới hơn thắng, trên toàn bộ sự kiện chứ không gộp từng trường. Bên thua tải lại dữ liệu và hiện thông báo.
- Đồng hồ thiết bị chạy nhanh hơn máy chủ quá 5 phút thì máy chủ từ chối ghi; giao diện phải nói rõ nguyên nhân này.
- Xóa là xóa mềm.
- `SyncEngine` tải lần lượt mọi entity, nên app mới sẽ lỗi đồng bộ nếu cloud chưa có bảng. Migration bắt buộc đi trước app.

## 12. Thứ tự triển khai

1. Migration và test SQL trên DB cô lập; áp dụng lên Supabase thật chỉ khi người dùng đồng ý tại thời điểm đó.
2. Bản app 1: lịch mới, widget mới, màn nhập Google.
3. Web: chạy thử cục bộ, sau đó đưa container lên máy chủ riêng theo `web/README.md`.
4. Người dùng nhập dữ liệu và xác nhận đã đủ.
5. Bản app 2: gỡ màn nhập, `CalendarBridge` đọc Google, email tài khoản viết cứng trong code và quyền `READ_CALENDAR`.

Cập nhật SRS cùng đợt: FR-16, FR-17, FR-18, BR-24 đến BR-26, ranh giới và tác nhân trong tổng quan, mô hình dữ liệu, FL-11, US-21, US-22, NFR-07, AC-20, AC-21. Sửa dòng "Lịch Google chỉ đọc" trong `AGENTS.md` của PMV.

## 13. Kiểm chứng

- SQL: RLS giữa hai chủ, chặn ghi trực tiếp, retry không trùng, xung đột, ràng buộc ngày và lặp; các thực thể cũ vẫn ghi được.
- Lặp lại: cùng bộ ca cho Dart và TypeScript, gồm ngày 31, 29/2, nhiều thứ trong tuần, N > 1, qua nửa đêm, nhiều ngày, ngày loại trừ và ngày kết thúc.
- App: tạo/sửa/xóa offline rồi đồng bộ, sửa một lần và tất cả, bản chụp widget, đăng xuất xóa bản chụp.
- Nhập: chạy hai lần không trùng, không khôi phục mục đã xóa, báo đúng mục không chuyển được.
- Ghi chú: hiện đúng ngày, chỉ ghi chú ghim hiện trên lưới, sửa từ web không mất liên kết.
- Web: đăng nhập, thêm/sửa/xóa, lỗi mạng giữ form, build không chứa khóa bí mật.
- Trên A54: widget, mở đúng ngày, và sửa qua lại giữa app và web.

Test dùng dữ liệu giả và DB cô lập.

## 14. Để người triển khai quyết

Cách chia file, thư viện test web, chi tiết trình bày form và tám mã màu cụ thể, miễn là đạt tương phản 4.5:1 cho chữ nhỏ.
