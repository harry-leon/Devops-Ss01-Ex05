# 📘 TÀI LIỆU THỰC HÀNH & BÁO CÁO LAB: CHẨN ĐOÁN MẠNG VÀ XỬ LÝ SỰ CỐ DỊCH VỤ LINUX
## Chuyên Đề: Giải Quyết Xung Đột Socket 8080 & Chẩn Đoán Kết Nối Cơ Sở Dữ Liệu Phân Tán

> **Môn học:** Quản trị Hệ thống & Triển khai Linux / DevOps  
> **Phiên học:** Session 01 - Exercise 05 (Mức độ Giỏi)  
> **Sinh viên thực hiện:** Hà Thúc Quốc Hùng  
> **Môi trường thực nghiệm:** Ubuntu 26.04 LTS (WSL 2 trên Windows 11)  
> **Dịch vụ trọng tâm:** QuickBite Application (`user-service`) & Remote PostgreSQL Database  

---

## 📑 MỤC LỤC
1. [Bối Cảnh Dự Án & Lý Thuyết Nền Tảng](#1-bối-cảnh-dự-án--lý-thuyết-nền-tảng)
2. [Phân Tích Chuyên Sâu: Socket & Các Công Cụ Chẩn Đoán Mạng](#2-phân-tích-chuyên-sâu-socket--các-công-cụ-chẩn-đoán-mạng)
3. [Hướng Dẫn Thực Hành Từng Bước (Lab Steps)](#3-hướng-dẫn-thực-hành-từng-bước-lab-steps)
4. [Tự Động Hóa Với Script Chẩn Đoán (`diagnose.sh`)](#4-tự-động-hóa-với-script-chẩn-đoán-diagnosesh)
5. [Báo Cáo Kiểm Thử & Hình Ảnh Minh Chứng](#5-báo-cáo-kiểm-thử--hình-ảnh-minh-chứng)
6. [Cấu Trúc Thư Mục Nộp Bài](#6-cấu-trúc-thư-mục-nộp-bài)
7. [Góc Mở Rộng & Câu Hỏi Phỏng Vấn Chuyên Sâu](#7-góc-mở-rộng--câu-hỏi-phỏng-vấn-chuyên-sâu)

---

## 1. Bối Cảnh Dự Án & Lý Thuyết Nền Tảng

### 1.1. Sự cố 1: Xung đột cổng mạng (Address Already in Use)
Trong kiến trúc Microservices, cổng `8080` là cổng mặc định rất phổ biến (Tomcat, Spring Boot, Jenkins, Mock Server,...). Khi triển khai hoặc khởi động lại container/service mà tiến trình cũ chưa kịp giải phóng socket (hoặc có tiến trình lạ chạy ngầm), ứng dụng mới khởi chạy sẽ bị dừng đột ngột (**Application Crash**) với mã lỗi hệ điều hành `EADDRINUSE`.
Kỹ sư DevOps phải có khả năng:
- Định vị nhanh chóng tiến trình nào (Tên tiến trình, PID, User) đang chiếm giữ socket.
- Ra lệnh can thiệp chấm dứt tiến trình để tái sử dụng cổng an toàn.

### 1.2. Sự cố 2: Mất kết nối Cơ sở Dữ liệu từ xa (Database Unreachable)
Khi ứng dụng `user-service` kết nối tới PostgreSQL đặt tại địa chỉ IP nội bộ `10.0.1.20:5432`, có rất nhiều nguyên nhân tiềm ẩn gây lỗi:
- Tầng vật lý / IP: Máy chủ DB bị sập, sai IP, đứt kết nối mạng.
- Tầng giao vận / Cổng dịch vụ: Dịch vụ PostgreSQL chưa chạy, tường lửa (Firewall/Security Group) chặn cổng 5432.
- Tầng ứng dụng: Cấu hình `pg_hba.conf` từ chối IP của user-service, sai tài khoản/mật khẩu.

Để không mất thời gian đoán mò, kỹ sư hệ thống cần áp dụng phương pháp **chẩn đoán phân tầng (Layered Diagnostics)** từ Tầng 3 (IP) đến Tầng 4 (Port TCP) trước khi kiểm tra tầng ứng dụng.

---

## 2. Phân Tích Chuyên Sâu: Socket & Các Công Cụ Chẩn Đoán Mạng

### 2.1. Vì sao nên dùng `ss` thay cho `netstat`?
- **`netstat` (Legacy):** Hoạt động bằng cách đọc và phân tích từng dòng trong file ảo `/proc/net/tcp`. Khi hệ thống có hàng chục nghìn kết nối đồng thời, `netstat` gây suy giảm hiệu năng nghiêm trọng và rất chậm.
- **`ss` (Socket Statistics - Hiện đại):** Giao tiếp trực tiếp với Linux Kernel qua giao thức **Netlink IPC**, cho phép truy xuất trạng thái socket từ bộ nhớ kernel gần như tức thì với chi phí CPU tối thiểu.

```text
Ý nghĩa các cờ ss -tulpn:
  -t : TCP sockets
  -u : UDP sockets
  -l : Listening sockets (các cổng đang mở chờ kết nối)
  -p : Processes (hiển thị tên tiến trình và PID sở hữu socket)
  -n : Numeric (hiển thị IP:Port dạng số, không tốn thời gian phân giải DNS)
```

---

### 2.2. Cơ chế xử lý tiến trình: `SIGTERM` vs `SIGKILL`
Hệ điều hành Linux quản lý tiến trình thông qua các tín hiệu (Signals):

| Tín hiệu | Mã số | Tên chuẩn | Bản chất hoạt động | Ứng dụng thực tế |
| :---: | :---: | :--- | :--- | :--- |
| **Graceful Shutdown** | **15** | `SIGTERM` | Gửi yêu cầu lịch sự tới tiến trình, cho phép tiến trình dọn dẹp kết nối, ghi cache, đóng file trước khi tắt. | Nên thử lệnh này đầu tiên: `kill <PID>`. |
| **Force Kill** | **9** | `SIGKILL` | Kernel can thiệp cưỡng chế hủy tiến trình ngay lập tức, tiến trình không có cơ hội từ chối. | Dùng khi tiến trình bị treo (Zombie/Stuck) hoặc cần giải phóng cổng gấp: `kill -9 <PID>`. |

---

### 2.3. Quy trình chẩn đoán mạng phân tầng (Top-Down / Bottom-Up)

```mermaid
flowchart TD
    A["Ứng dụng báo lỗi kết nối DB 10.0.1.20:5432"] --> B["BƯỚC 1: Kiểm tra Tầng 3 (Network Layer)"]
    B --> C["Chạy lệnh: ping -c 3 10.0.1.20"]
    C -->|Thành công| D["BƯỚC 2: Kiểm tra Tầng 4 (Transport Layer)"]
    C -->|Thất bại: 100% loss| E["Host offline / Lỗi định tuyến / Firewall chặn ICMP"]
    D --> F["Chạy lệnh: nc -zv -w 3 10.0.1.20 5432"]
    F -->|Succeeded| G["Cổng mở tốt -> Kiểm tra Database Credentials (User/Pass)"]
    F -->|Connection Refused / Timed Out| H["PostgreSQL chưa start / pg_hba.conf / Firewall chặn cổng 5432"]
```

---

## 3. Hướng Dẫn Thực Hành Từng Bước (Lab Steps)

### Phần 1: Xử lý trùng cổng 8080

1. **Giả lập sự cố:** Tạo một tiến trình ngầm lắng nghe trên cổng 8080:
   ```bash
   python3 -m http.server 8080 &
   ```
2. **Xác định tiến trình chiếm dụng:**
   ```bash
   sudo ss -tulpn | grep :8080
   ```
   *Kết quả console hiển thị:*
   ```text
   tcp   LISTEN 0      5             0.0.0.0:8080      0.0.0.0:*    users:(("python3",pid=3658,fd=3))
   ```
   *(Xác định được PID vi phạm là `3658`)*.
   > **Lưu ý:** Chụp ảnh màn hình tại bước này để lưu thành `port_fix.png`!

3. **Hạ gục tiến trình và giải phóng cổng:**
   ```bash
   sudo kill -9 3658
   ```

4. **Kiểm tra xác nhận cổng đã sạch:**
   ```bash
   sudo ss -tulpn | grep :8080
   # Không còn dòng kết quả nào -> Cổng 8080 đã sẵn sàng cho Spring Boot!
   ```

---

### Phần 2: Chẩn đoán kết nối PostgreSQL tại `10.0.1.20:5432`

1. **Kiểm tra thông tuyến IP:**
   ```bash
   ping -c 3 10.0.1.20
   ```
2. **Kiểm tra trạng thái mở cổng TCP 5432 bằng Netcat:**
   ```bash
   nc -zv -w 3 10.0.1.20 5432
   ```
3. **Thăm dò thay thế bằng cURL (nếu không có Netcat):**
   ```bash
   curl -v --connect-timeout 3 telnet://10.0.1.20:5432
   ```

---

## 4. Tự Động Hóa Với Script Chẩn Đoán (`diagnose.sh`)

Mã nguồn script tự động quét và chẩn đoán toàn diện:

```bash
#!/bin/bash
set -e

PORT_CHECK=8080
TARGET_IP="10.0.1.20"
TARGET_PORT=5432

echo "=== 1. Kiểm tra cổng $PORT_CHECK ==="
sudo ss -tulpn | grep ":$PORT_CHECK" || echo "Cổng $PORT_CHECK đang trống."

echo "=== 2. Kiểm tra Ping tới $TARGET_IP ==="
ping -c 2 -W 2 "$TARGET_IP" || echo "Không thể Ping tới $TARGET_IP."

echo "=== 3. Kiểm tra Port $TARGET_PORT bằng nc ==="
nc -zv -w 2 "$TARGET_IP" "$TARGET_PORT" || echo "Cổng $TARGET_PORT không mở."
```

---

## 5. Báo Cáo Kiểm Thử & Hình Ảnh Minh Chứng

### Cửa sổ Terminal hiển thị dòng PID chiếm dụng cổng 8080 trước khi giải phóng:

![Minh chứng phát hiện PID chiếm cổng port_fix.png](port_fix.png)

---

## 6. Cấu Trúc Thư Mục Nộp Bài

Cấu trúc dự án tối giản tại thư mục gốc repository:

```text
.
├── README.md                 # Tài liệu học tập & báo cáo nghiên cứu chi tiết
├── network-diagnose.md       # Báo cáo xử lý 2 tình huống mạng theo yêu cầu đề bài
├── diagnose.sh               # Script tự động hóa kiểm tra và chẩn đoán
└── port_fix.png              # Ảnh chụp màn hình PID chiếm cổng 8080
```

---

## 7. Góc Mở Rộng & Câu Hỏi Phỏng Vấn Chuyên Sâu

> [!TIP]
> **Câu hỏi 1: Sự khác biệt giữa `TIME_WAIT` và `CLOSE_WAIT` là gì?**  
> - **`TIME_WAIT`:** Socket phía client/chủ động đóng đã gửi gói FIN cuối cùng và đang chờ một khoảng thời gian (2 x MSL) để đảm bảo gói ACK đến đích an toàn. Đây là trạng thái bình thường của TCP.  
> - **`CLOSE_WAIT`:** Tiến trình phía server đã nhận được yêu cầu đóng từ client nhưng chương trình ứng dụng (Application Code) chưa gọi hàm `close()` trên socket. Nếu có quá nhiều kết nối ở trạng thái `CLOSE_WAIT`, đây là dấu hiệu của lỗi rò rỉ kết nối (Connection Leak) trong mã nguồn!

> [!NOTE]
> **Câu hỏi 2: Tại sao Ping thành công nhưng Netcat tới port lại thất bại?**  
> Vì `ping` sử dụng giao thức **ICMP** ở Tầng 3 (Network Layer) để kiểm tra xem máy chủ có phản hồi không, trong khi ứng dụng (PostgreSQL) lắng nghe trên giao thức **TCP** ở Tầng 4 (Transport Layer). Máy chủ có thể đang bật (ping thông), nhưng dịch vụ Database bị tắt hoặc tường lửa chặn riêng cổng 5432!
