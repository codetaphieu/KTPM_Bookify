# Kiến trúc và các cải tiến của Bookify

Tài liệu này mô tả kiến trúc hệ thống trên nhánh `main` và hai cải tiến kiến trúc đã được hiện thực trên hai nhánh riêng.

## Tổng quan hệ thống

Bookify là dịch vụ REST API đặt căn hộ, viết bằng .NET 8 theo Clean Architecture kết hợp CQRS. Người dùng tìm căn hộ còn trống theo khoảng ngày, đặt phòng với giá được tính tự động, xem lại đơn và đánh giá sau khi lưu trú.

| Nhóm chức năng | Endpoint | Mô tả |
|---|---|---|
| Người dùng | `POST /api/v1/users/register` | Đăng ký tài khoản |
| | `POST /api/v1/users/login` | Đăng nhập và nhận JWT do Keycloak cấp |
| | `GET /api/v1/users/me` | Xem thông tin tài khoản đang đăng nhập |
| Căn hộ | `GET /api/v1/apartments` | Tìm căn hộ còn trống theo `startDate` và `endDate` |
| Đặt phòng | `POST /api/v1/bookings` | Kiểm tra trùng lịch, tính giá và tạo đơn |
| | `GET /api/v1/bookings/{id}` | Xem chi tiết đơn của chính mình |
| Đánh giá | `POST /api/v1/reviews` | Đánh giá một đơn đã hoàn tất |

Vòng đời đơn gồm các trạng thái `Reserved`, `Confirmed`, `Rejected`, `Cancelled` và `Completed`. Tầng Domain và Application đã có logic chuyển trạng thái, nhưng hiện chưa có endpoint hay tiến trình nền nào gọi các lệnh Confirm, Reject, Complete và Cancel. Dịch vụ gửi email mới là bản giữ chỗ.

## Kiến trúc hệ thống

### Các tầng và chiều phụ thuộc

Hệ thống gồm 4 project. Phụ thuộc luôn hướng vào trong, và Domain không biết gì về CSDL hay web framework. Quy tắc này được kiểm tra tự động bằng `Bookify.ArchitectureTests`.

```mermaid
flowchart TD
    API["Bookify.Api<br/>Controllers, Middleware, Swagger"]
    INF["Bookify.Infrastructure<br/>EF Core, Keycloak, Redis, Outbox"]
    APP["Bookify.Application<br/>Command, Query, Handler, Pipeline"]
    DOM["Bookify.Domain<br/>Entity, Value Object, Domain Event"]

    API --> INF
    API --> APP
    INF --> APP
    APP --> DOM
```

| Tầng | Trách nhiệm | Thành phần chính |
|---|---|---|
| Domain | Quy tắc nghiệp vụ thuần túy | `Apartment`, `Booking`, `User`, `Review`, `PricingService`, domain event, interface repository |
| Application | Điều phối use case theo CQRS qua MediatR | Command, Query, Handler, pipeline ghi log, kiểm tra dữ liệu và cache truy vấn |
| Infrastructure | Hiện thực việc truy cập dữ liệu và dịch vụ ngoài | `ApplicationDbContext`, repository, tích hợp Keycloak, cache Redis, Outbox, phân quyền |
| Api | Điểm vào của hệ thống | Controller, xử lý ngoại lệ tập trung, ghi log theo request, versioning, Swagger, health check |

CQRS được áp dụng ở mức mã nguồn trên cùng một CSDL. Command ghi qua EF Core và repository, còn Query đọc thẳng bằng SQL qua Dapper.

### Thành phần khi chạy

```mermaid
flowchart TD
    C["Client"]
    API["Bookify.Api<br/>ASP.NET Core trên .NET 8"]
    JOB["Quartz job trong tiến trình API<br/>Xử lý Outbox định kỳ"]
    DB[("PostgreSQL<br/>Dữ liệu nghiệp vụ và outbox_messages")]
    KC["Keycloak<br/>Quản lý tài khoản, cấp JWT"]
    RD[("Redis<br/>Cache truy vấn")]
    SEQ["Seq<br/>Log tập trung"]

    C -->|"REST, JSON, JWT"| API
    API -->|"EF Core ghi, Dapper đọc"| DB
    API -->|"Đăng ký, đăng nhập, kiểm tra token"| KC
    API -->|"Cache GetBooking"| RD
    API -->|"Serilog"| SEQ
    JOB -->|"Đọc outbox, phát domain event"| DB
```

| Dịch vụ | Vai trò | Cổng trên máy host |
|---|---|---|
| `bookify.api` | REST API | 5002 |
| `bookify-db` | PostgreSQL 16, CSDL chính | 5433 |
| `bookify-idp` | Keycloak, định danh và cấp JWT | 18080 |
| `bookify-redis` | Redis, cache | 6379 |
| `bookify-seq` | Seq, xem log | 5341, 8081 |

### Luồng xử lý một request đặt phòng

1. Client gửi `POST /api/v1/bookings` kèm JWT, và middleware xác thực kiểm tra token.
2. `BookingsController` tạo `ReserveBookingCommand` rồi gửi qua MediatR.
3. Pipeline ghi log và kiểm tra dữ liệu đầu vào.
4. `ReserveBookingCommandHandler` nạp người dùng và căn hộ, rồi kiểm tra trùng lịch trên bảng `bookings`.
5. `Booking.Reserve` tính giá bằng `PricingService`, tạo đơn `Reserved` và phát domain event.
6. `SaveChangesAsync` lưu đơn cùng outbox message trong một giao dịch, có kiểm tra phiên bản dòng căn hộ.
7. API trả `201 Created` kèm mã đơn. Nếu trùng lịch hoặc xung đột phiên bản, API trả `400` với lỗi `Booking.Overlap`.
8. Quartz job đọc outbox định kỳ và phát domain event tới handler để xử lý phần việc phụ.

## Cải tiến kiến trúc

| | Cải tiến 1 | Cải tiến 2 |
|---|---|---|
| Nhánh gốc | `feature/optimize-apartment-search` | `feature/booking-queue-per-apartment` |
| Nhánh đã sửa | `fix/cai-tien-1-read-model` | `fix/cai-tien-2-booking-queue` |
| Bài toán | Tìm phòng phải suy ra kết quả từ toàn bộ booking mỗi lần tìm | Đặt hai khoảng ngày khác nhau của cùng căn hộ vẫn bị báo trùng lịch |
| Gốc vấn đề | Tìm kiếm phụ thuộc vào bảng `bookings` của phía ghi | Khóa lạc quan đặt trên cả căn hộ, không theo khoảng ngày |
| Hướng giải quyết | Thêm bảng đọc tính sẵn ngày bận, cập nhật qua Outbox | Đặt phòng bất đồng bộ qua hàng đợi chia theo căn hộ |
| Cái giá phải trả | Kết quả tìm kiếm có thể chậm hơn dữ liệu gốc | Client phải xử lý trạng thái chờ và hệ thống có thêm job nền |

Hai nhánh đã sửa được gộp vào nhánh `feature/gop-cai-tien` để kiểm tra hai cải tiến chạy cùng nhau.

### Cải tiến 1: Tách mô hình đọc cho tìm kiếm căn hộ

#### Bài toán cần giải quyết

Kết quả căn hộ nào trống không được lưu sẵn. Hệ thống chỉ lưu các booking đã có, nên mỗi lần tìm, `SearchApartmentsQueryHandler` chạy `NOT EXISTS` trên bảng `bookings` cho từng căn hộ với điều kiện khoảng ngày và trạng thái. Hai người tìm cùng khoảng ngày vẫn bị tính hai lần, và dữ liệu càng nhiều thì mỗi lần tìm càng tốn.

Tìm kiếm và đặt phòng còn tranh CPU, đĩa, số kết nối và bộ đệm của cùng một PostgreSQL. Khi có đợt tìm kiếm dồn dập, thao tác đặt phòng dù nhẹ cũng có thể bị chậm.

#### Kiến trúc cũ

```mermaid
flowchart TD
    C["Client"]
    S["GET /api/v1/apartments<br/>NOT EXISTS trên bookings mỗi lần tìm"]
    B["POST /api/v1/bookings<br/>EF Core, kiểm tra trùng rồi ghi"]
    DB[("PostgreSQL<br/>apartments, bookings<br/>Đọc và ghi cùng dùng một bảng")]

    C --> S
    C --> B
    S --> DB
    B --> DB
```

#### Kiến trúc mới

Bảng `apartment_booked_dates` lưu mỗi ngày bận của mỗi căn hộ thành một dòng. Tìm kiếm chỉ cần đối chiếu căn hộ với các ngày trong khoảng cần tìm, không còn đụng đến bảng `bookings`. Phía đặt phòng vẫn kiểm tra trùng trên dữ liệu gốc, nên bảng đọc có chậm cũng không gây đặt trùng.

Bảng đọc được cập nhật bất đồng bộ qua Outbox. `ApartmentBookedDatesProjection` nhận ba sự kiện: khi đơn được đặt thì ghi các ngày bận, khi đơn bị từ chối hoặc bị hủy thì xóa các ngày đó. Handler chạy lại nhiều lần vẫn cho cùng kết quả, nên một sự kiện bị xử lý lặp không làm sai bảng đọc.

```mermaid
flowchart TD
    C["Client"]
    S["GET /api/v1/apartments<br/>NOT EXISTS trên bảng đọc"]
    B["POST /api/v1/bookings<br/>Vẫn kiểm tra trùng trên dữ liệu gốc"]
    O["Outbox và Quartz job<br/>ApartmentBookedDatesProjection"]

    subgraph PG["Cùng một PostgreSQL"]
        R[("apartment_booked_dates<br/>Bảng đọc, mỗi ngày bận một dòng")]
        DB[("bookings, outbox_messages<br/>Dữ liệu gốc")]
    end

    C --> S
    C --> B
    S --> R
    B --> DB
    DB --> O
    O --> R
```

#### Những điểm đã sửa so với nhánh gốc

- Thêm migration tạo `apartment_booked_dates` với khóa chính căn hộ và ngày, chỉ mục theo `booking_id`, và điền sẵn dữ liệu từ các booking đang có.
- Tách việc cập nhật bảng đọc khỏi handler gửi email thành `ApartmentBookedDatesProjection`, có thêm xử lý xóa ngày khi đơn bị từ chối hoặc bị hủy.
- Rút chu kỳ Outbox từ 10 giây xuống 1 giây và tăng lô từ 10 lên 50 sự kiện.
- Bỏ bảng `apartment_daily_availability` không được đọc, bỏ `[AllowAnonymous]` trên `POST /api/v1/bookings`, bỏ các thay đổi cấu hình máy cá nhân.
- Nhánh sửa được dựng trên `main` mới nhất và build được khi bật kiểm tra định dạng.

#### Hạn chế còn lại

- Bảng đọc nằm trong cùng PostgreSQL, nên cải tiến giảm chi phí mỗi lần tìm nhưng chưa tách tài nguyên giữa đọc và ghi.
- Bảng đọc vẫn chậm hơn dữ liệu gốc khoảng nửa giây đến một giây.
- Phía ghi vẫn kiểm tra trùng trên `bookings`, nên đặt phòng ở dữ liệu lớn vẫn chậm nếu không có cải tiến 2.

### Cải tiến 2: Đặt phòng qua hàng đợi theo từng căn hộ

#### Bài toán cần giải quyết

Mỗi lần đặt phòng, `Booking.Reserve` cập nhật `LastBookedOnUtc` của căn hộ, và dòng căn hộ có cột phiên bản `Version`. Hai request đọc cùng phiên bản thì request lưu sau bị từ chối. `ReserveBookingCommandHandler` biến lỗi này thành `Booking.Overlap`, nên người thua nhận lỗi trùng lịch dù ngày không hề trùng.

Với căn hộ nhiều người quan tâm, nhiều request bị lỗi oan sau khi hệ thống đã xử lý xong. Các request còn tranh nhau cùng một dòng căn hộ, nên đợt đặt phòng dồn dập làm tăng độ trễ API.

#### Kiến trúc cũ

```mermaid
flowchart TD
    A["Khách A, ngày 5 đến 8"]
    B["Khách B, ngày 10 đến 12"]
    PA["POST /api/v1/bookings<br/>Đọc căn hộ, cùng phiên bản"]
    PB["POST /api/v1/bookings<br/>Đọc căn hộ, cùng phiên bản"]
    DB[("PostgreSQL<br/>Dòng apartments có cột Version<br/>Mỗi lần đặt đều cập nhật dòng này")]
    OK["A lưu trước: 201 Created"]
    FAIL["B lưu sau: 400 Booking.Overlap<br/>Lỗi oan, ngày không trùng"]

    A --> PA
    B --> PB
    PA --> DB
    PB --> DB
    DB --> OK
    DB --> FAIL
```

#### Kiến trúc mới

Mỗi yêu cầu được xếp vào hàng của căn hộ và xử lý lần lượt, còn các căn hộ khác nhau chạy song song.

1. API kiểm tra người dùng và căn hộ, tạo đơn ở trạng thái `Processing`, thêm một dòng vào `booking_queue` trong cùng giao dịch rồi trả `202 Accepted`.
2. Header `Idempotency-Key` giúp một yêu cầu gửi lại nhận đúng đơn đã tạo.
3. `ProcessBookingQueueJob` chạy mỗi giây, lấy tối đa 20 căn hộ đang có đơn chờ và xử lý song song tối đa 4 căn hộ.
4. Khóa `pg_try_advisory_lock` theo căn hộ bảo đảm mỗi căn hộ chỉ có một bộ xử lý, kể cả khi chạy nhiều instance API.
5. Bộ xử lý duyệt đơn theo thứ tự đến và kiểm tra trùng theo khoảng ngày thật. Đơn hợp lệ chuyển sang `Reserved`, đơn trùng ngày chuyển sang `Rejected`.
6. Đơn lỗi được thử lại tối đa 5 lần rồi chuyển sang `Rejected`, để không chặn cả hàng của căn hộ.
7. Client gọi `GET /api/v1/bookings/{id}` để biết kết quả.

```mermaid
flowchart TD
    C["Client"]
    P["POST /api/v1/bookings trả 202<br/>Tạo đơn Processing, xếp vào hàng"]
    G["GET /api/v1/bookings/{id}<br/>Hỏi lại trạng thái đơn"]
    J["ProcessBookingQueueJob<br/>Chạy mỗi giây, song song theo căn hộ"]
    WX["Bộ xử lý căn hộ X<br/>Khóa advisory, kiểm tra trùng ngày"]
    WY["Bộ xử lý căn hộ Y<br/>Khóa advisory, kiểm tra trùng ngày"]

    subgraph PG["PostgreSQL"]
        Q[("booking_queue<br/>Hàng đợi chia theo apartment_id")]
        DB[("bookings<br/>Reserved hoặc Rejected")]
    end

    C --> P
    C --> G
    P --> Q
    P --> DB
    Q --> J
    J --> WX
    J --> WY
    WX --> DB
    WY --> DB
    G --> DB
```

#### Những điểm đã sửa so với nhánh gốc

- Bỏ cache cho `GetBookingQuery`. Trạng thái đơn đổi ngay sau khi hàng đợi xử lý, nên cache 1 phút khiến client hỏi lại vẫn thấy `Processing`. Bỏ cache cũng loại trường hợp trả dữ liệu từ cache mà không kiểm tra chủ đơn.

#### Hạn chế còn lại

- Hàng đợi là bảng trong PostgreSQL, nên đơn giản khi vận hành nhưng vẫn dùng chung tài nguyên với CSDL chính.
- Job quét định kỳ nên mỗi đơn chờ thêm đến khoảng một giây trước khi được xử lý.
- Đặt phòng không còn hoàn tất ngay, client phải xử lý trạng thái chờ.

### Kết quả đánh giá

Các phép đo dưới đây chạy trên bản đã sửa của từng cải tiến và trên bản gộp hai cải tiến, so với `main`.

Môi trường đo là một máy MacBook Pro chip Intel Core i9-9880H, 32 GB RAM. Mọi phiên bản chạy trong Docker với cùng cấu hình: API có 4 CPU và 2 GB RAM, PostgreSQL 16 có 4 CPU và 2 GB RAM. Mỗi số liệu là trung vị của 3 lần đo. Script, cách chạy và số liệu gốc nằm trong thư mục `benchmark`, số liệu trước khi sửa nằm trong `benchmark/results-truoc-khi-sua`.

#### Cải tiến 1

Kịch bản gồm 50 người dùng ảo tìm kiếm liên tục với khoảng ngày ngẫu nhiên trong 45 giây, đồng thời có 2 lượt đặt phòng mỗi giây. Dữ liệu có 100 căn hộ và 3 mức booking lịch sử.

| Số booking | Phiên bản | Thời gian SQL ms | Tìm kiếm p50 ms | Tìm kiếm p95 ms | Lượt tìm mỗi giây | Đặt phòng p95 ms |
|---|---|---|---|---|---|---|
| 10 000 | Trước | 3,25 | 92,5 | 185,2 | 587 | 203,1 |
| 10 000 | Cải tiến 1 | 0,52 | 8,2 | 54,9 | 3 407 | 79,2 |
| 10 000 | Gộp hai cải tiến | 0,54 | 8,1 | 54,9 | 3 408 | 83,3 |
| 100 000 | Trước | 31,08 | 702,5 | 1 694,9 | 62 | 310,7 |
| 100 000 | Cải tiến 1 | 0,68 | 8,8 | 58,9 | 3 010 | 103,3 |
| 100 000 | Gộp hai cải tiến | 0,77 | 8,9 | 58,7 | 2 976 | 88,2 |
| 1 000 000 | Trước | 374,93 | 9 013,0 | 26 712,7 | 4 | 777,7 |
| 1 000 000 | Cải tiến 1 | 0,76 | 12,5 | 72,3 | 1 912 | 757,5 |
| 1 000 000 | Gộp hai cải tiến | 1,08 | 10,7 | 69,1 | 2 187 | 95,8 |

| Số booking | Phiên bản | Kết quả khác bản cũ | Độ trễ bảng đọc p50 ms | Độ trễ bảng đọc p95 ms |
|---|---|---|---|---|
| 10 000 | Cải tiến 1 | 0 trên 300 khoảng ngày | 583 | 751 |
| 100 000 | Cải tiến 1 | 0 trên 300 khoảng ngày | 524 | 696 |
| 1 000 000 | Cải tiến 1 | 0 trên 300 khoảng ngày | 580 | 1 038 |
| 1 000 000 | Gộp hai cải tiến | 0 trên 300 khoảng ngày | 575 | 880 |

- Truy vấn mới giữ dưới 1,1 ms ở mọi mức dữ liệu, còn truy vấn cũ tăng gần tuyến tính lên 375 ms. Ở mức 1 triệu booking truy vấn mới chỉ đọc 259 block bộ đệm.
- Ở mức 1 triệu booking, bản cũ chỉ phục vụ 4 lượt tìm mỗi giây và có lượt tìm thất bại, bản mới phục vụ khoảng 2 000 lượt mỗi giây và không lỗi.
- Sau khi chỉnh Outbox, bảng đọc chỉ chậm hơn dữ liệu gốc khoảng 0,6 giây ở trung vị, không còn sự kiện tồn đọng. Trước khi sửa con số này là khoảng 40 giây với gần một nửa sự kiện chưa xử lý.
- Ở bản chỉ có cải tiến 1, đặt phòng ở mức 1 triệu booking vẫn mất khoảng 760 ms ở p95 vì kiểm tra trùng chạy ngay trong request. Ở bản gộp, việc kiểm tra này chuyển sang hàng đợi nên API đặt phòng chỉ còn 96 ms ở p95.

#### Cải tiến 1 trên CPU Kaggle

Để có phần cứng cố định theo yêu cầu đề bài, tầng CSDL của cải tiến 1 được đo lại trong notebook Kaggle chạy CPU: Intel Xeon 2,20 GHz, 4 nhân, 31 GB RAM, PostgreSQL 16.16. Dữ liệu và truy vấn giống hệt phép đo trên máy cá nhân. Mỗi số là trung vị của 5 lần chạy.

| Số booking | Truy vấn cũ ms | Truy vấn mới ms | Nhanh hơn | Khoảng ngày cho kết quả khác |
|---|---|---|---|---|
| 10 000 | 3,53 | 0,69 | 5 lần | 0 trên 300 |
| 100 000 | 34,13 | 0,84 | 40 lần | 0 trên 300 |
| 1 000 000 | 520,01 | 1,44 | 362 lần | 0 trên 300 |

- Xu hướng giống phép đo trên máy cá nhân: truy vấn cũ tăng gần tuyến tính theo số booking, truy vấn mới gần như không đổi.
- CPU Kaggle chậm hơn nên truy vấn cũ ở mức 1 triệu booking mất 520 ms, so với 382 ms trên máy cá nhân.
- Kết quả tìm kiếm của hai truy vấn trùng khớp trên cả 300 khoảng ngày ở mọi mức dữ liệu.
- Cách chạy lại nằm trong `benchmark/kaggle`.

#### Cải tiến 2

Kịch bản thứ nhất gửi cùng lúc 200 yêu cầu vào 5 căn hộ, mỗi căn hộ có 20 khoảng ngày không giao nhau, mỗi khoảng có 2 yêu cầu giống hệt nhau. Kịch bản thứ hai gửi cùng lúc 400 yêu cầu vào 50 căn hộ, mỗi căn hộ 4 khoảng ngày. Kết quả đúng là mỗi khoảng ngày có đúng một đơn được nhận và không có đơn đặt trùng.

| Kịch bản | Phiên bản | Đơn được nhận | Khoảng ngày không ai đặt được | Cặp đơn đặt trùng | API p50 ms | API p95 ms | Đến kết quả cuối p95 ms |
|---|---|---|---|---|---|---|---|
| 5 căn hộ | Trước | 11 trên 100 | 89 | 0 | 585,4 | 674,0 | Bằng thời gian API |
| 5 căn hộ | Cải tiến 2 | 100 trên 100 | 0 | 0 | 586,0 | 625,1 | 1 188 |
| 5 căn hộ | Gộp hai cải tiến | 100 trên 100 | 0 | 0 | 490,8 | 542,6 | 1 329 |
| 50 căn hộ | Trước | 58 trên 200 | 142 | 0 | 1 346,3 | 1 509,8 | Bằng thời gian API |
| 50 căn hộ | Cải tiến 2 | 200 trên 200 | 0 | 0 | 824,1 | 908,8 | 2 486 |
| 50 căn hộ | Gộp hai cải tiến | 200 trên 200 | 0 | 0 | 1 006,7 | 1 074,9 | 1 920 |

- Bản cũ chỉ nhận được 5 đến 18 trên 100 khoảng ngày ở kịch bản 5 căn hộ, và 51 đến 62 trên 200 ở kịch bản 50 căn hộ, dù không có xung đột thật. Bản mới nhận đủ ở mọi lần đo.
- Không phiên bản nào có cặp đơn đặt trùng, nên tính đúng của dữ liệu được giữ.
- Ở kịch bản 50 căn hộ, API của bản mới nhanh hơn khoảng 40 phần trăm ở p95 vì request chỉ ghi đơn và hàng đợi rồi trả về, không còn kiểm tra trùng và tranh dòng căn hộ.
- Thời gian từ lúc gửi đến lúc có kết quả cuối có p95 khoảng 1,2 đến 2,5 giây, do job quét mỗi giây và mỗi lượt xử lý tối đa 20 căn hộ.
- Gửi lại cùng `Idempotency-Key` ở bản mới trả về đúng mã đơn cũ. Bản cũ không hỗ trợ, nên lần gửi thứ hai bị báo trùng lịch.

#### Điều kiện và giới hạn của phép đo

- Tầng CSDL của cải tiến 1 được đo trên CPU Kaggle. Độ trễ API, số lượt tìm mỗi giây và toàn bộ cải tiến 2 cần API, Keycloak và Redis chạy cùng lúc, trong khi notebook Kaggle không có Docker, nên các phần này đo trên máy cá nhân cố định.
- Mọi phiên bản được build nguyên trạng từ nhánh, bật kiểm tra định dạng như cấu hình gốc.
- Dữ liệu lịch sử được chèn thẳng vào CSDL nên bảng đọc được điền bằng script đo, giống bước điền dữ liệu trong migration.
- Mức ghi log được hạ xuống Warning cho mọi phiên bản để việc ghi log không làm nhiễu số liệu.
- Giới hạn kết nối PostgreSQL được nâng lên 300 cho mọi phiên bản.
