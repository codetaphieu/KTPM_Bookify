# Kết quả đo trước và sau cải tiến

Các số là trung vị của 3 lần đo. Mỗi lần đo tìm kiếm chạy 45 giây với 50 người dùng ảo, kèm 2 lượt đặt phòng mỗi giây.

## Cải tiến 1: Bảng đọc cho tìm kiếm

| Số booking | Phiên bản | SQL tìm kiếm ms | Tìm kiếm p50 ms | p95 ms | p99 ms | Lượt tìm mỗi giây | Đặt phòng p95 ms | Lỗi |
|---|---|---|---|---|---|---|---|---|
| 10 000 | Trước | 3.25 | 92.5 | 185.2 | 201.7 | 587 | 203.1 | 0 |
| 10 000 | Cải tiến 1 | 0.52 | 8.2 | 54.9 | 60.7 | 3 407 | 79.2 | 0 |
| 10 000 | Gộp hai cải tiến | 0.54 | 8.1 | 54.9 | 60.3 | 3 408 | 83.3 | 0 |
| 100 000 | Trước | 31.08 | 702.5 | 1 694.9 | 2 210.1 | 62 | 310.7 | 0 |
| 100 000 | Cải tiến 1 | 0.68 | 8.8 | 58.9 | 64.5 | 3 010 | 103.3 | 0 |
| 100 000 | Gộp hai cải tiến | 0.77 | 8.9 | 58.7 | 64.7 | 2 976 | 88.2 | 0 |
| 1 000 000 | Trước | 374.93 | 9 013.0 | 26 712.7 | 28 114.7 | 4 | 777.7 | 6 |
| 1 000 000 | Cải tiến 1 | 0.76 | 12.5 | 72.3 | 86.9 | 1 912 | 757.5 | 2 |
| 1 000 000 | Gộp hai cải tiến | 1.08 | 10.7 | 69.1 | 79.2 | 2 187 | 95.8 | 0 |

| Số booking | Phiên bản | Khoảng ngày cho kết quả khác bản cũ | Sự kiện đặt phòng | Chưa xử lý khi kết thúc | Độ trễ Outbox p50 ms | p95 ms |
|---|---|---|---|---|---|---|
| 10 000 | Cải tiến 1 | 0 trên 300 | 302 | 0 | 583 | 751 |
| 10 000 | Gộp hai cải tiến | 0 trên 300 | 302 | 2 | 1001 | 1078 |
| 100 000 | Cải tiến 1 | 0 trên 300 | 303 | 0 | 524 | 696 |
| 100 000 | Gộp hai cải tiến | 0 trên 300 | 303 | 0 | 993 | 1067 |
| 1 000 000 | Cải tiến 1 | 0 trên 300 | 300 | 0 | 580 | 1038 |
| 1 000 000 | Gộp hai cải tiến | 0 trên 300 | 303 | 2 | 575 | 880 |

## Cải tiến 2: Hàng đợi theo căn hộ, 5 căn hộ

Mỗi lần đo gửi đồng thời 200 yêu cầu vào 5 căn hộ, mỗi căn hộ có 20 khoảng ngày không giao nhau và mỗi khoảng có 2 yêu cầu trùng nhau.

| Phiên bản | Đơn được nhận | Khoảng ngày không ai đặt được | Cặp đơn đặt trùng | Bị từ chối | Lỗi khác | API p50 ms | API p95 ms | Đến kết quả p95 ms |
|---|---|---|---|---|---|---|---|---|
| Trước | 11 trên 100 | 89 | 0 | 189 | 0 | 585.4 | 674.0 | bằng API |
| Cải tiến 2 | 100 trên 100 | 0 | 0 | 100 | 0 | 586.0 | 625.1 | 1 188 |
| Gộp hai cải tiến | 100 trên 100 | 0 | 0 | 100 | 0 | 490.8 | 542.6 | 1 329 |

## Cải tiến 2: Hàng đợi theo căn hộ, 50 căn hộ

Mỗi lần đo gửi đồng thời 400 yêu cầu vào 50 căn hộ, mỗi căn hộ có 4 khoảng ngày và mỗi khoảng có 2 yêu cầu trùng nhau.

| Phiên bản | Đơn được nhận | Khoảng ngày không ai đặt được | Cặp đơn đặt trùng | Bị từ chối | Lỗi khác | API p50 ms | API p95 ms | Đến kết quả p95 ms |
|---|---|---|---|---|---|---|---|---|
| Trước | 58 trên 200 | 142 | 0 | 342 | 0 | 1 346.3 | 1 509.8 | bằng API |
| Cải tiến 2 | 200 trên 200 | 0 | 0 | 200 | 0 | 824.1 | 908.8 | 2 486 |
| Gộp hai cải tiến | 200 trên 200 | 0 | 0 | 200 | 0 | 1 006.7 | 1 074.9 | 1 920 |

Gửi trùng với cùng Idempotency-Key, trước: Lần 1: HTTP 201, mã đơn feffc83f-9d6c-409a-979a-642aa7ddfebf Lần 2: HTTP 400, mã đơn undefined Kết luận: không trả về cùng một đơn

Gửi trùng với cùng Idempotency-Key, cải tiến 2: Lần 1: HTTP 202, mã đơn ad2b7029-0f60-467e-9d3d-06dcd4b51908 Lần 2: HTTP 202, mã đơn ad2b7029-0f60-467e-9d3d-06dcd4b51908 Kết luận: cùng một đơn

Gửi trùng với cùng Idempotency-Key, gộp hai cải tiến: Lần 1: HTTP 202, mã đơn cb89ee04-4b6a-4b7a-9c6c-4abde24e4619 Lần 2: HTTP 202, mã đơn cb89ee04-4b6a-4b7a-9c6c-4abde24e4619 Kết luận: cùng một đơn
