# 🛰️ BÁO CÁO CHẨN ĐOÁN MẠNG & XỬ LÝ SỰ CỐ DỊCH VỤ (NETWORK DIAGNOSTICS REPORT)

> **Môn học:** Quản trị Hệ thống & Triển khai Linux / DevOps  
> **Bài tập:** Session 01 - Exercise 05 (Mức độ Giỏi): Xử lý trùng cổng 8080 và chẩn đoán kết nối mạng  
> **Sinh viên thực hiện:** Hà Thúc Quốc Hùng  
> **Ứng dụng:** QuickBite Application (`user-service`) & Database PostgreSQL  

---

## TÌNH HUỐNG 1: XỬ LÝ XUNG ĐỘT CỔNG MẠNG 8080 (PORT CONFLICT RESOLUTION)

### 1. Mô tả sự cố
Khi khởi chạy microservice `user-service`, ứng dụng Java Spring Boot bị crash ngay trong giai đoạn khởi động với thông báo lỗi:
```text
APPLICATION FAILED TO START
Description:
Web server failed to start. Port 8080 was already in use.
Action:
Identify and stop the process that is listening on port 8080 or configure this application to listen on another port.
```

### 2. Các câu lệnh Linux đã sử dụng & Mục đích chi tiết

| STT | Lệnh thực thi | Mục đích chi tiết |
| :---: | :--- | :--- |
| **1** | `sudo ss -tulpn \| grep :8080` | **Điều tra Socket & Tìm PID chiếm dụng:** Sử dụng công cụ `ss` (Socket Statistics) để liệt kê các socket TCP/UDP đang lắng nghe kèm theo Process ID (PID) và tên tiến trình đang chiếm cổng `8080`. |
| **2** | `sudo kill -9 <PID>` | **Cưỡng chế dừng tiến trình (Force Kill):** Gửi tín hiệu `SIGKILL` (signal 9) trực tiếp tới tiến trình vi phạm để hệ điều hành giải phóng ngay lập tức socket và cổng mạng `8080`. |
| **3** | `sudo ss -tulpn \| grep :8080` | **Tái kiểm tra (Verify):** Xác nhận lại trạng thái cổng mạng. Nếu không có kết quả nào in ra, cổng 8080 đã hoàn toàn tự do và sẵn sàng để ứng dụng khởi động lại. |

#### Giải thích các cờ (flags) trong lệnh `ss -tulpn`:
- `-t` (`--tcp`): Chỉ hiển thị các socket giao thức TCP.
- `-u` (`--udp`): Hiển thị thêm socket UDP (nếu có).
- `-l` (`--listening`): Chỉ lọc các socket đang ở trạng thái `LISTEN` (đang mở cổng chờ kết nối).
- `-p` (`--processes`): Hiển thị tên tiến trình và PID sở hữu socket (bắt buộc dùng kèm `sudo`).
- `-n` (`--numeric`): Hiển thị trực tiếp địa chỉ IP và số hiệu Port dưới dạng số thay vì phân giải tên miền/dịch vụ (tăng tốc độ thực thi).

### 3. Kết quả console thực tế
- **Trước khi xử lý:**
  ```text
  tcp   LISTEN 0      5             0.0.0.0:8080      0.0.0.0:*    users:(("python3",pid=3658,fd=3))
  ```
  *(Xác định được tiến trình `python3` có PID = `3658` đang chiếm giữ cổng 8080)*.
- **Thực hiện lệnh giải phóng:**
  ```bash
  sudo kill -9 3658
  ```
- **Sau khi xử lý:**
  ```bash
  sudo ss -tulpn | grep :8080
  # Trả về rỗng (cổng 8080 đã được giải phóng thành công)
  ```

---

## TÌNH HUỐNG 2: CHẨN ĐOÁN KẾT NỐI TỚI POSTGRESQL TẠI IP 10.0.1.20:5432

### 1. Mô tả sự cố
Ứng dụng `user-service` báo lỗi không thể khởi tạo kết nối (Connection refused / Connection timed out) tới cụm Database PostgreSQL nội bộ đặt tại địa chỉ IP `10.0.1.20`, cổng mặc định `5432`.

### 2. Quy trình chẩn đoán mạng 2 tầng (Two-layer Network Troubleshooting)

#### Bước 2.1: Chẩn đoán Tầng Mạng (Network Layer - Layer 3) bằng giao thức ICMP
Kiểm tra khả năng thông suốt đường truyền vật lý và định tuyến IP tới máy chủ Database:
```bash
ping -c 3 10.0.1.20
```
- **Ý nghĩa các cờ:**
  - `-c 3`: Chỉ gửi 3 gói tin ICMP Echo Request rồi tự động dừng lại.
- **Phân tích kết quả:**
  - Nếu trả về: `100% packet loss` hoặc `Destination Host Unreachable` -> Máy chủ Database bị tắt nguồn, sai địa chỉ IP, đứt cáp mạng, hoặc Network Security Group / Firewall nội bộ đã chặn giao thức ICMP.

#### Bước 2.2: Thăm dò Tầng Giao Vận (Transport Layer - Layer 4) bằng Netcat (`nc`)
Dù máy chủ có thể bị chặn ICMP (không ping được), ta vẫn cần thăm dò trực tiếp trạng thái mở của cổng TCP `5432`:
```bash
nc -zv -w 3 10.0.1.20 5432
```
- **Ý nghĩa các cờ:**
  - `-z` (`Zero-I/O mode`): Chế độ quét cổng (Scanning mode) — chỉ thực hiện bắt tay 3 bước TCP (SYN-SYN/ACK-ACK) rồi đóng kết nối ngay, không truyền bất kỳ dữ liệu nào.
  - `-v` (`--verbose`): Hiển thị chi tiết trạng thái kết nối.
  - `-w 3`: Đặt thời gian chờ tối đa (timeout) là 3 giây.
- **Phân tích kết quả:**
  - Nếu trả về `Connection to 10.0.1.20 port 5432 [tcp/postgresql] succeeded!`: Cổng DB đang mở và hoạt động tốt (lỗi kết nối có thể do sai username/password).
  - Nếu trả về `Connection timed out` hoặc `Connection refused`: Dịch vụ PostgreSQL chưa được start trên server đích, cấu hình `listen_addresses = '*'` trong `postgresql.conf` chưa bật, hoặc tường lửa (UFW / iptables / AWS Security Group) đang chặn cổng 5432.

#### Bước 2.3: Thăm dò bổ sung bằng cURL (`curl`)
Trong môi trường container tối giản không có sẵn `netcat`, cURL là công cụ có sẵn cực kỳ đắc lực để probe cổng TCP:
```bash
curl -v --connect-timeout 3 telnet://10.0.1.20:5432
```
- Sử dụng giao thức `telnet://` giúp cURL thử nghiệm bắt tay TCP trực tiếp tới cổng 5432.

---

## 🎯 TỔNG KẾT BÀI HỌC
1. Luôn dùng `ss -tulpn` thay thế cho lệnh cũ `netstat` vì tốc độ truy vấn từ kernel socket nhanh hơn vượt trội.
2. Nắm vững phương pháp loại trừ lỗi mạng từ tầng thấp lên tầng cao: **Kiểm tra IP (Ping) ➔ Kiểm tra Port TCP (nc / curl) ➔ Kiểm tra Authentication (Database Credentials)**.
