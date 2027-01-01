# Web lịch PMV

Trang chỉ có lịch, mở bằng một mật khẩu. Đặc tả: [docs](../docs/README.md).

- `server/app.ts`: hỏi mật khẩu trước khi trả bất kỳ file nào, nhớ trình duyệt 30 ngày.
- `server/calendar.ts`: đăng nhập tài khoản PMV ở máy chủ, chỉ đọc/ghi sự kiện và ghi chú.

```bash
npm ci
npm test
npm run build
npm start        # cần .env.local theo .env.example, mở http://localhost:4190
```

## Chạy trên máy chủ riêng

Máy chủ cần Docker và Tailscale. Cấu hình nằm ở `~/pmv-calendar/.env` trên máy chủ (quyền 600), theo `.env.example`; không chép vào repository.

```bash
./deploy.sh user@host                                # build tại đây, chạy container trên máy chủ
ssh -t user@host '~/pmv-calendar/account.sh'         # nhập hoặc đổi tài khoản PMV
sudo tailscale serve --bg 4190                       # một lần, trên máy chủ: link HTTPS trong mạng Tailscale
```

Cổng chỉ mở ở `127.0.0.1`, nên ngoài link Tailscale chỉ vào được bằng `ssh -L 4190:127.0.0.1:4190 user@host`. Phải dùng HTTPS hoặc localhost; cookie không hoạt động qua HTTP thường. Đổi `CALENDAR_PASSWORD` rồi chạy `docker compose up -d --force-recreate` thì mọi máy phải nhập lại.
