#!/usr/bin/env bash
# Run on the server: stores the PMV account the calendar uses, then restarts it.
set -euo pipefail
cd "$(dirname "$0")"
umask 077
read -rp 'Email tài khoản PMV: ' email
read -rsp 'Mật khẩu tài khoản PMV (không hiện khi gõ): ' password; echo
{ grep -vE '^PMV_(EMAIL|PASSWORD)=' .env || true; printf 'PMV_EMAIL=%s\nPMV_PASSWORD=%s\n' "$email" "$password"; } > .env.new
mv .env.new .env
docker compose up -d --force-recreate --quiet-pull 2>/dev/null
url=http://127.0.0.1:4190
for _ in {1..10}; do curl -s -o /dev/null "$url" && break; sleep 1; done
cookie=$(sed -n 's/^CALENDAR_PASSWORD=//p' .env | tr -d '\n' | curl -s -D - -o /dev/null --data-urlencode password@- "$url/" |
  sed -n 's/^set-cookie: \([^;]*\).*/\1/Ip')
case $(curl -s -o /dev/null -w '%{http_code}' -H "cookie: $cookie" "$url/api/calendar") in
  200) echo 'Đúng tài khoản. Tải lại trang lịch là dùng được.' ;;
  503) echo 'Supabase không nhận tài khoản này. Chạy lại lệnh và nhập lại.'; exit 1 ;;
  *) echo 'Chưa kết nối được tới Supabase. Kiểm tra mạng của server.'; exit 1 ;;
esac
