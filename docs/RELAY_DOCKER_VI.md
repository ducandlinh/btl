# Relay crocquic chạy bằng Docker

Bản này chạy QUIC relay trong container, thay cho cách cài systemd ở
[RELAY_INTERNET_VI.md](RELAY_INTERNET_VI.md). Giao thức, cổng và lệnh client giữ nguyên.

## Cần chuẩn bị

- Máy Linux x64/ARM64 (hoặc máy có Docker Desktop) đã cài Docker và Docker Compose v2.
- IP công khai, mở inbound **UDP 9009** ở firewall máy và firewall/Security Group cloud.
- Mã nguồn crocquic (thư mục chứa `Dockerfile` và `compose.yaml`).

Lưu ý Docker Desktop trên Windows/macOS chạy trong máy ảo: dùng tốt để thử, nhưng relay
Internet thật nên đặt trên VPS Linux có public IP.

## 1. Chạy nhanh (khuyến nghị)

```sh
cd crocquic
sh deploy/docker-relay.sh
```

Script sẽ:

1. Tạo file `.env` (quyền 600) với `CROC_PASS` ngẫu nhiên 48 ký tự hex. Chạy lại vẫn giữ mật khẩu cũ.
2. Build image `crocquic-relay:latest` và chạy container `crocquic-relay`, tự khởi động lại sau lỗi/reboot.
3. Không thay đổi firewall.

Đọc mật khẩu relay:

```sh
grep CROC_PASS .env
```

## 2. Chạy thủ công bằng Compose

```sh
cp .env.example .env
# sửa CROC_PASS trong .env, ví dụ: openssl rand -hex 24
chmod 600 .env
docker compose up -d --build
```

Compose từ chối chạy nếu thiếu `CROC_PASS`, nên không vô tình dùng mật khẩu mặc định.
Đổi cổng: sửa `CROC_PORT` trong `.env` (cổng host và cổng trong container giống nhau),
rồi `docker compose up -d`.

## 3. Chạy bằng `docker run` (không Compose)

```sh
docker build -t crocquic-relay .
docker run -d --name crocquic-relay --restart unless-stopped \
  -p 9009:9009/udp \
  -e CROC_PASS="MAT_KHAU_RELAY" \
  --read-only --tmpfs /tmp --tmpfs /var/lib/crocquic:uid=1000,gid=1000,mode=0700 \
  --cap-drop ALL --security-opt no-new-privileges:true \
  crocquic-relay
```

Nếu bỏ `-e CROC_PASS`, relay dùng mật khẩu mặc định `pass123`: chỉ dùng khi thử nghiệm.

`CROC_PASS` cũng nhận **đường dẫn file**: relay đọc nội dung file làm mật khẩu. Dùng được
với Docker secret, ví dụ `-e CROC_PASS=/run/secrets/croc_pass` kèm secret mount vào đường dẫn đó.

Build đa kiến trúc để đẩy lên registry:

```sh
docker buildx build --platform linux/amd64,linux/arm64 -t REGISTRY/crocquic-relay:TAG --push .
```

## 4. Kiểm tra và vận hành

```sh
docker compose ps            # cột STATUS phải là "healthy" sau ~10–40 giây
docker compose logs -f relay
docker compose restart relay
docker compose down          # dừng và xóa container (giữ .env, giữ image)
```

Healthcheck trong image chạy `crocquic --relay 127.0.0.1:$CROC_PORT probe` bên trong
container mỗi 30 giây. Nó chỉ xác nhận relay trả lời QUIC trong container, chưa chứng minh
firewall/NAT cho phép từ Internet.

Cập nhật sau khi sửa mã nguồn:

```sh
docker compose up -d --build
```

## 5. Mở firewall

UFW:

```sh
sudo ufw allow 9009/udp
```

Lưu ý: Docker tự chèn rule iptables khi publish cổng, nên cổng có thể mở dù UFW chưa
cho phép. Nếu chỉ muốn một số IP vào được, hạn chế bằng firewall cloud/Security Group
hoặc chain `DOCKER-USER`, không chỉ dựa vào UFW.

Trên cloud thêm inbound rule: Protocol **UDP**, port **9009**. Không cần mở 9010–9013.
Không đặt relay sau reverse proxy HTTP; proxy web không chuyển giao thức QUIC riêng của crocquic.

## 6. Kiểm tra từ máy khác

```powershell
crocquic --relay IP_PUBLIC:9009 probe
crocquic --relay IP_PUBLIC:9009 --pass "MAT_KHAU_RELAY" send --no-local --transport relay .\demo.txt
crocquic --relay IP_PUBLIC:9009 --pass "MAT_KHAU_RELAY" --out .\received MA_NHAN
```

Phần gửi/nhận, `--remember` và bảng chẩn đoán giống hệt mục 3–5 của
[RELAY_INTERNET_VI.md](RELAY_INTERNET_VI.md).

## Bảo mật của container

| Thiết lập | Tác dụng |
|---|---|
| Chạy user UID 1000, không root | Lỗi trong relay không có quyền root trong container |
| `read_only` + `tmpfs` | Root filesystem chỉ đọc; khóa TLS sinh trong RAM như bản systemd |
| `cap_drop: ALL`, `no-new-privileges` | Bỏ mọi Linux capability, chặn leo thang quyền |
| Giới hạn log 3 × 10 MB | Log không làm đầy đĩa |
| `.env` quyền 600, bị loại khỏi build context | Mật khẩu không bị đóng vào image |

## Chẩn đoán riêng cho Docker

| Hiện tượng | Kiểm tra |
|---|---|
| `Set CROC_PASS in .env` khi `up` | Chưa có `.env` hoặc thiếu `CROC_PASS` |
| `address already in use` | Relay systemd cũ đang chiếm UDP 9009: `sudo systemctl stop crocquic-relay` |
| Container `unhealthy` | `docker compose logs relay`; kiểm tra `CROC_PORT` hợp lệ |
| Probe nội bộ được, từ Internet timeout | Firewall cloud, publish đúng `/udp`, NAT/CGNAT |
| Build lỗi tải module | Máy build cần truy cập Internet tới proxy.golang.org |
