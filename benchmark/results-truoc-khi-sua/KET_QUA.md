# Kết quả đo trước và sau cải tiến

Các số là trung vị của 3 lần đo. Mỗi lần đo tìm kiếm chạy 45 giây với 50 người dùng ảo, kèm 2 lượt đặt phòng mỗi giây.

## Cải tiến 1: Bảng đọc cho tìm kiếm

| Số booking | Phiên bản | SQL tìm kiếm ms | Tìm kiếm p50 ms | p95 ms | p99 ms | Lượt tìm mỗi giây | Đặt phòng p95 ms | Lỗi |
|---|---|---|---|---|---|---|---|---|
| 10 000 | Trước | 3.16 | 94.2 | 189.2 | 205.6 | 553 | 196.4 | 0 |
| 10 000 | Cải tiến 1 | 0.65 | 9.7 | 54.9 | 61.5 | 2 975 | 107.2 | 0 |
| 100 000 | Trước | 31.26 | 717.1 | 1 793.5 | 2 499.5 | 60 | 331.7 | 0 |
| 100 000 | Cải tiến 1 | 0.69 | 9.5 | 59.6 | 66.1 | 2 763 | 117.5 | 0 |
| 1 000 000 | Trước | 382.49 | 9 673.8 | 28 004.9 | 30 070.0 | 4 | 868.9 | 13 |
| 1 000 000 | Cải tiến 1 | 0.69 | 11.9 | 69.8 | 81.8 | 2 002 | 765.1 | 3 |

| Số booking | Phiên bản | Khoảng ngày cho kết quả khác bản cũ | Sự kiện đặt phòng | Chưa xử lý khi kết thúc | Độ trễ Outbox p50 ms | p95 ms |
|---|---|---|---|---|---|---|
| 10 000 | Cải tiến 1 | 0 trên 300 | 301 | 153 | 41536 | 74141 |
| 100 000 | Cải tiến 1 | 0 trên 300 | 302 | 148 | 40505 | 74981 |
| 1 000 000 | Cải tiến 1 | 0 trên 300 | 300 | 143 | 40216 | 73844 |

## Cải tiến 2: Hàng đợi theo căn hộ, 5 căn hộ

Mỗi lần đo gửi đồng thời 200 yêu cầu vào 5 căn hộ, mỗi căn hộ có 20 khoảng ngày không giao nhau và mỗi khoảng có 2 yêu cầu trùng nhau.

| Phiên bản | Đơn được nhận | Khoảng ngày không ai đặt được | Cặp đơn đặt trùng | Bị từ chối | Lỗi khác | API p50 ms | API p95 ms | Đến kết quả p95 ms |
|---|---|---|---|---|---|---|---|---|
| Trước | 8 trên 100 | 92 | 0 | 192 | 0 | 776.8 | 878.9 | bằng API |
| Cải tiến 2 | 100 trên 100 | 0 | 0 | 100 | 0 | 750.6 | 815.1 | 1 648 |

Gửi trùng với cùng Idempotency-Key, trước: Lần 1: HTTP 201, mã đơn 1218c06b-1338-4b28-98fe-a511f545ca1c Lần 2: HTTP 400, mã đơn undefined Kết luận: không trả về cùng một đơn

Gửi trùng với cùng Idempotency-Key, cải tiến 2: Lần 1: HTTP 202, mã đơn 1f82c802-3a06-4144-8dec-dc0a75202a2c Lần 2: HTTP 202, mã đơn 1f82c802-3a06-4144-8dec-dc0a75202a2c Kết luận: cùng một đơn
