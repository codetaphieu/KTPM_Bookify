# Kết quả đo tầng CSDL cải tiến 1 trên CPU Kaggle

CPU: Intel Xeon @ 2.20GHz  
Số nhân: 4  
RAM: 31 GB  
PostgreSQL: 16.16

Mỗi số là trung vị của 5 lần chạy EXPLAIN ANALYZE.

| Số booking | Trước ms | Sau ms | Nhanh hơn | Khoảng ngày cho kết quả khác |
|---|---|---|---|---|
| 10 000 | 3.53 | 0.69 | 5 lần | 0 trên 300 |
| 100 000 | 34.13 | 0.84 | 40 lần | 0 trên 300 |
| 1 000 000 | 520.01 | 1.44 | 362 lần | 0 trên 300 |

| Số booking | Trước lần 1 đến 5 ms | Sau lần 1 đến 5 ms |
|---|---|---|
| 10 000 | 3.358, 3.527, 6.159, 3.529, 3.556 | 0.690, 0.651, 0.715, 0.641, 0.769 |
| 100 000 | 33.858, 34.631, 34.016, 35.989, 34.135 | 0.845, 0.859, 0.834, 0.822, 0.998 |
| 1 000 000 | 646.764, 550.773, 520.011, 516.903, 511.241 | 2.036, 1.434, 1.400, 1.438, 1.464 |
