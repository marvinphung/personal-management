---
created_at: "2027-01-01T15:28:19+07:00"
updated_at: "2027-01-01T15:42:36+07:00"
timezone: Asia/Ho_Chi_Minh
status: in_progress
---

# PMV: lịch riêng trên Supabase và web lịch

**Mục tiêu:** thay lịch Google trong PMV bằng lịch tự lưu, có web chỉnh sửa trên laptop.

**Đặc tả:** `quan-ly-pmv/reference/engineering/2027-01-01-pmv-calendar-design.md`. Người dùng yêu cầu làm luôn trong phiên và cài lên A54 qua adb khi xong.

## Ràng buộc

- Ghi chỉ qua `finance_apply`, tối đa 100 bản ghi một lần; không cấp quyền ghi trực tiếp.
- Giờ sự kiện là giờ đồng hồ không múi giờ, dạng `yyyy-MM-ddTHH:mm:ss`; `ends_at` không bao gồm.
- `Entity.calendarEvents` đứng cuối enum để lỗi lịch không chặn việc tải dữ liệu thu chi.
- Không đổi Supabase thật khi chưa được người dùng đồng ý; không commit/push khi chưa được yêu cầu.

## Các bước

- [x] **1. Cloud.** Migration `015_pmv_calendar_events.sql`, test `012_pmv_calendar_events.sql`. Kiểm trên Postgres cô lập: RLS, chặn ghi trực tiếp, retry, ràng buộc, thực thể cũ vẫn ghi được.
- [x] **2. Lặp lại.** Ca chung `quan-ly-pmv/calendar-fixtures/recurrence.json`; Dart `calendar_models.dart` (`expandEvent`), TypeScript `web/src/lib/recurrence.ts` (`expandEvent`) chạy cùng ca.
- [x] **3. Lõi app.** Entity mới, kiểm tra hợp lệ, `calendar_service.dart` (sửa/xóa một lần hoặc tất cả).
- [x] **4. Giao diện app.** Lưới tháng, hai cột chi tiết ngày, form Sự kiện/Ghi chú dạng bảng trượt.
- [x] **5. Widget.** Flutter gửi bản chụp, native đọc bản chụp; xóa khi đăng xuất.
- [x] **6. Nhập Google.** Native đọc bảng Events, Dart ánh xạ quy tắc lặp; bắt buộc đồng bộ thành công trước khi nhập.
- [x] **7. Web.** `quan-ly-pmv/web/`: đăng nhập, lịch, form, CSP, chặn khóa bí mật khi build.
- [x] **8. Tài liệu.** SRS, AGENTS, README.
- [ ] **9. Nghiệm thu.** Test, analyze, build APK, áp dụng migration khi được đồng ý, cài A54. Gỡ quyền đọc lịch ở bản sau, khi người dùng xác nhận đã nhập đủ.

## Tình huống phải có test

- Lặp ngày 31 và 29/2; sự kiện qua nửa đêm và nhiều ngày.
- Xóa hoặc sửa một lần không ảnh hưởng các lần khác.
- Nhập Google hai lần không trùng và không khôi phục mục đã xóa.
- Sửa ghi chú từ web không làm mất liên kết người/công nợ/giao dịch.
- Đăng xuất thì widget không còn sự kiện của chủ cũ.

## Trạng thái

- Đã qua test tự động: lõi Flutter, launcher, Android native, web và SQL 012 trên DB cô lập. Web đã thử thao tác trong trình duyệt với Supabase giả lập.
- Test SQL 002–005 lỗi sẵn khi chạy riêng lẻ, kể cả khi chưa có migration 015.
- Đã áp dụng migration 015 lên Supabase thật (người dùng yêu cầu) và kiểm tra RLS, quyền, RPC. Sổ migration thiếu dòng 008–011 dù thay đổi đã có trên DB; chưa sửa sổ.
- Web chỉ hỏi mật khẩu trang (người dùng chọn), tài khoản PMV nằm ở máy chủ Vercel. Đã build bằng Vercel CLI cục bộ và thử trong trình duyệt với Supabase giả lập.
- Đã cài đè bản debug 1.3.0+8 lên A54 (bản cũ cũng ký bằng khóa debug, APK release không cài đè được). Tiến trình chạy, không thấy crash trong log; chưa xem được giao diện và widget vì máy khóa màn hình.
- Người dùng bỏ Vercel: web chạy bằng container trên máy chủ riêng, chỉ mở trong mạng Tailscale. Chưa nhập tài khoản PMV trên máy chủ, chưa nhập Google.
