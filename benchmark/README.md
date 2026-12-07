# Đo hiệu năng trước và sau cải tiến

Thư mục này chứa script đo hai cải tiến của Bookify. Mọi thứ chạy bằng Docker, không cần cài .NET hay k6 trên máy.

## Cách chạy

Chạy từ thư mục gốc của repo. Toàn bộ phép đo mất khoảng 45 phút:

```bash
./benchmark/chay-tat-ca.sh
```

Hoặc chạy từng phần:

```bash
./benchmark/bench.sh prepare
./benchmark/bench.sh infra
./benchmark/bench.sh c1 main 100000
./benchmark/bench.sh c1 c1 100000
./benchmark/bench.sh c1 gop 100000
./benchmark/bench.sh c2 main
./benchmark/bench.sh c2 c2 50 4
python3 benchmark/summarize.py
./benchmark/bench.sh down
```

| Phiên bản | Nhánh |
|---|---|
| `main` | `main` |
| `c1` | `fix/cai-tien-1-read-model` |
| `c2` | `fix/cai-tien-2-booking-queue` |
| `gop` | `feature/gop-cai-tien` |

- `prepare` tạo worktree tạm cho từng phiên bản rồi build image.
- `infra` bật Keycloak và Redis riêng cho việc đo, dùng bản sao dữ liệu Keycloak trong `.containers/identity`.
- `c1 <phiên bản> <số booking>` sinh dữ liệu, so truy vấn cũ và mới, chạy tải tìm kiếm kèm đặt phòng, rồi đo độ trễ bảng đọc.
- `c2 <phiên bản> [số căn hộ] [số khoảng mỗi căn]` gửi cùng lúc các yêu cầu đặt phòng và kiểm tra kết quả trong CSDL. Mặc định 5 căn hộ, mỗi căn 20 khoảng ngày.
- `summarize.py` tổng hợp số liệu thành `results/KET_QUA.md`.
- Thư mục `kaggle` đo tầng CSDL của cải tiến 1 trên CPU Kaggle.

## Thành phần

| Thư mục | Nội dung |
|---|---|
| `k6` | Kịch bản tải tìm kiếm, đặt phòng đồng thời và gửi trùng yêu cầu |
| `sql` | Sinh dữ liệu, tạo bảng đọc, EXPLAIN, so kết quả và kiểm tra đặt trùng |
| `results` | Số liệu gốc của lần đo hiện tại và bảng tổng hợp |
| `results-truoc-khi-sua` | Số liệu đo trên hai nhánh cải tiến gốc, trước khi sửa |
