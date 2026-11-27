#!/bin/bash
# ==============================================================================
# Script Name: diagnose.sh
# Description: Tự động hóa kiểm tra cổng xung đột và chẩn đoán kết nối mạng
# Author     : Ha Thuc Quoc Hung
# ==============================================================================

set -e

PORT_CHECK=8080
TARGET_IP="10.0.1.20"
TARGET_PORT=5432

echo "================================================================="
echo " [PHẦN 1] KIỂM TRA VÀ XỬ LÝ XUNG ĐỘT CỔNG $PORT_CHECK"
echo "================================================================="

# Kiểm tra xem cổng 8080 có đang bị chiếm dụng không
OCCUPIED=$(sudo ss -tulpn | grep ":$PORT_CHECK" || true)

if [ -n "$OCCUPIED" ]; then
    echo "Phát hiện tiến trình đang chiếm cổng $PORT_CHECK:"
    echo "$OCCUPIED"
    
    # Trích xuất PID từ chuỗi output của ss
    PID=$(echo "$OCCUPIED" | grep -o 'pid=[0-9]*' | head -n 1 | cut -d'=' -f2)
    
    if [ -n "$PID" ]; then
        echo "Tiến hành giải phóng cổng, dừng tiến trình PID: $PID"
        sudo kill -9 "$PID"
        echo "Đã gửi tín hiệu SIGKILL tới PID $PID."
    fi
else
    echo "Cổng $PORT_CHECK hiện đang tự do, không có tiến trình chiếm dụng."
fi

echo ""
echo "Kiểm tra lại trạng thái cổng $PORT_CHECK:"
sudo ss -tulpn | grep ":$PORT_CHECK" || echo "=> Cổng $PORT_CHECK hoàn toàn sạch sẽ!"

echo ""
echo "================================================================="
echo " [PHẦN 2] CHẨN ĐOÁN KẾT NỐI MẠNG TỚI DATABASE ($TARGET_IP:$TARGET_PORT)"
echo "================================================================="

echo "1. Thử nghiệm Ping tầng mạng ICMP:"
ping -c 2 -W 2 "$TARGET_IP" || echo "=> Cảnh báo: Không thể Ping tới $TARGET_IP (ICMP bị chặn hoặc Host offline)."

echo ""
echo "2. Thăm dò cổng TCP $TARGET_PORT bằng Netcat:"
if command -v nc >/dev/null 2>&1; then
    nc -zv -w 2 "$TARGET_IP" "$TARGET_PORT" || echo "=> Cảnh báo: Cổng TCP $TARGET_PORT không phản hồi kết nối."
else
    echo "Lệnh nc chưa được cài đặt, chuyển sang dùng cURL."
fi

echo ""
echo "3. Thăm dò cổng TCP $TARGET_PORT bằng cURL:"
curl -v --connect-timeout 2 "telnet://$TARGET_IP:$TARGET_PORT" || echo "=> Hoàn tất kiểm tra cURL."

echo ""
echo "===> Hoàn tất quy trình chẩn đoán mạng!"
