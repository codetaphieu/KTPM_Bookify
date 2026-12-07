# Đo cải tiến 1 trên CPU Kaggle

Notebook Kaggle không có Docker nên không dựng được cả hệ thống như khi đo trên máy cá nhân. Thư mục này đo phần lõi của cải tiến 1 ngay trên CPU Kaggle: cài PostgreSQL 16 vào notebook, sinh cùng bộ dữ liệu, chạy truy vấn tìm kiếm cũ và mới rồi so kết quả.

Nhờ vậy mọi nhóm đều đo trên cùng một loại máy, đúng yêu cầu phần cứng cố định của đề bài.

## Các bước

1. Đăng nhập Kaggle, vào **Code**, chọn **New Notebook**.
2. Ở khung bên phải, mục **Session options**:
   - **Accelerator** chọn **None** để chạy CPU.
   - Bật **Internet on**. Tài khoản cần xác minh số điện thoại mới bật được.
3. Dán vào một ô code rồi chạy:

```bash
!git clone -b docs/bao-cao-kien-truc https://github.com/codetaphieu/KTPM_Bookify.git
!bash KTPM_Bookify/benchmark/kaggle/run_sql.sh
```

4. Khi chạy xong, bảng kết quả hiện ở cuối ô. Các file nằm trong `/kaggle/working/ket-qua`, tải về ở tab **Output** bên phải.

Chạy đủ ba mức 10 000, 100 000 và 1 000 000 booking mất khoảng 10 đến 15 phút, phần lớn là thời gian cài PostgreSQL và sinh dữ liệu 1 triệu dòng.

## Tuỳ chỉnh

| Biến | Mặc định | Ý nghĩa |
|---|---|---|
| `SIZES` | `10000 100000 1000000` | Các mức số booking cần đo |
| `REPEAT` | `5` | Số lần chạy mỗi truy vấn, lấy trung vị |
| `OUT` | `/kaggle/working/ket-qua` | Thư mục lưu kết quả |

Ví dụ chỉ đo mức 1 triệu, chạy mỗi truy vấn 10 lần:

```bash
!SIZES=1000000 REPEAT=10 bash KTPM_Bookify/benchmark/kaggle/run_sql.sh
```

## Kết quả gồm

| File | Nội dung |
|---|---|
| `cau-hinh.txt` | Tên CPU, số nhân, RAM và phiên bản PostgreSQL của máy Kaggle |
| `thoi-gian.csv` | Thời gian từng lần chạy truy vấn cũ và mới |
| `<số booking>-explain-old.txt`, `-explain-new.txt` | Kế hoạch thực thi đầy đủ của PostgreSQL |
| `<số booking>-equivalence.txt` | Số khoảng ngày mà truy vấn mới trả kết quả khác truy vấn cũ |
| `KET_QUA_KAGGLE.md` | Bảng tổng hợp để đưa vào báo cáo |

## Phạm vi

- `schema.sql` là cấu trúc CSDL lấy từ migration của `main` cùng 100 căn hộ mẫu, giống môi trường đo trên máy cá nhân.
- Script này chỉ đo tầng CSDL của cải tiến 1. Độ trễ API, số lượt tìm mỗi giây và toàn bộ cải tiến 2 cần API, Keycloak và Redis chạy cùng lúc nên vẫn đo bằng `bench.sh` trên máy cá nhân.
- Khi ghi báo cáo, nêu rõ số liệu tầng CSDL đo trên Kaggle, số liệu tầng API đo trên máy cá nhân, kèm cấu hình của từng máy.
