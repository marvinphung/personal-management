# Web lịch PMV

Trang chỉ có lịch, mở bằng một mật khẩu. Đặc tả: [docs](../docs/README.md).

- `middleware.ts`: hỏi mật khẩu trước khi trả bất kỳ file nào, nhớ trình duyệt 30 ngày.
- `api/calendar.ts`: đăng nhập tài khoản PMV ở máy chủ, chỉ đọc/ghi sự kiện và ghi chú.

```bash
npm ci
npm test
npm run build
npx vercel dev   # chạy đủ cả máy chủ; cần .env.local theo .env.example
```

## Đưa lên Vercel

1. Import repository, đặt **Root Directory** là `quan-ly-pmv/web`.
2. Thêm năm biến, đánh dấu Sensitive, không đặt tiền tố `VITE_`, không ghi vào repository:
   - `CALENDAR_PASSWORD`: mật khẩu mở trang. Thiếu biến này trang sẽ đóng.
   - `SUPABASE_URL`, `SUPABASE_ANON_KEY`: giống `.env` của app.
   - `PMV_EMAIL`, `PMV_PASSWORD`: tài khoản đăng nhập app PMV.
3. Deploy. Supabase phải có migration `015_pmv_calendar_events.sql`.

Đổi `CALENDAR_PASSWORD` rồi deploy lại thì mọi máy phải nhập lại. Đổi mật khẩu tài khoản PMV thì cập nhật `PMV_PASSWORD`.
