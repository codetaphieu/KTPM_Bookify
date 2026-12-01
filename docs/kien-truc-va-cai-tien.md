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
| Nhánh | `feature/optimize-apartment-search` | `feature/booking-queue-per-apartment` |
| Bài toán | Tìm phòng phải suy ra kết quả từ toàn bộ booking mỗi lần tìm | Đặt hai khoảng ngày khác nhau của cùng căn hộ vẫn bị báo trùng lịch |
| Gốc vấn đề | Tìm kiếm phụ thuộc vào bảng `bookings` của phía ghi | Khóa lạc quan đặt trên cả căn hộ, không theo khoảng ngày |
| Hướng giải quyết | Thêm bảng đọc tính sẵn ngày bận, cập nhật qua Outbox | Đặt phòng bất đồng bộ qua hàng đợi chia theo căn hộ |
| Cái giá phải trả | Kết quả tìm kiếm có thể chậm hơn dữ liệu gốc | Client phải xử lý trạng thái chờ và hệ thống có thêm job nền |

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

Bảng đọc được cập nhật bất đồng bộ. Khi đơn được tạo, domain event đi qua Outbox, và `BookingReservedDomainEventHandler` ghi từng ngày bận vào bảng đọc.

```mermaid
flowchart TD
    C["Client"]
    S["GET /api/v1/apartments<br/>NOT EXISTS trên bảng đọc"]
    B["POST /api/v1/bookings<br/>Vẫn kiểm tra trùng trên dữ liệu gốc"]
    O["Outbox và Quartz job<br/>BookingReservedDomainEventHandler"]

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

#### Hạn chế của bản hiện thực

- Bảng đọc nằm trong cùng PostgreSQL, nên cải tiến giảm chi phí mỗi lần tìm nhưng chưa tách tài nguyên giữa đọc và ghi.
- Nhánh chưa có migration tạo `apartment_booked_dates` và `apartment_daily_availability`, nên phải tạo bảng thủ công trước khi chạy.
- Bảng `apartment_daily_availability` mới chỉ được ghi và chưa có truy vấn nào đọc.
- Chưa có handler xóa ngày bận khi đơn bị từ chối hoặc bị hủy, nên các ngày đó vẫn hiển thị là bận.
- Outbox chạy 10 giây một lần với mỗi lần 10 message, nên bảng đọc có thể chậm hơn dữ liệu gốc khi tải cao.
- Nhánh này đang gắn `[AllowAnonymous]` cho `POST /api/v1/bookings`, cần gỡ trước khi merge.

### Cải tiến 2: Đặt phòng qua hàng đợi theo từng căn hộ

#### Bài toán cần giải quyết

Mỗi lần đặt phòng, `Booking.Reserve` cập nhật `LastBookedOnUtc` của căn hộ, và dòng căn hộ có cột phiên bản `Version`. Hai request đọc cùng phiên bản thì request lưu sau bị từ chối. `ReserveBookingCommandHandler` biến lỗi này thành `Booking.Overlap`, nên người thua nhận lỗi trùng lịch dù ngày không hề trùng.

Với căn hộ nhiều người quan tâm, nhiều request bị lỗi oan sau khi hệ thống đã xử lý xong. Mỗi request còn giữ kết nối CSDL suốt thời gian xử lý, nên đợt đặt phòng dồn dập dễ làm nghẽn API.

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

#### Hạn chế của bản hiện thực

- `GetBookingQuery` vẫn được cache 1 phút, nên client hỏi lại có thể đọc phải trạng thái `Processing` đã cũ. Cần bỏ cache cho truy vấn này.
- Hàng đợi là bảng trong PostgreSQL, nên đơn giản khi vận hành nhưng vẫn dùng chung tài nguyên với CSDL chính.
- Job quét định kỳ nên mỗi đơn có thể chờ thêm đến khoảng một giây trước khi được xử lý.
- Đặt phòng không còn hoàn tất ngay, client phải xử lý trạng thái chờ.

### Kết quả đánh giá

Môi trường đo là một máy MacBook Pro chip Intel Core i9-9880H, 32 GB RAM. Mọi phiên bản chạy trong Docker với cùng cấu hình: API có 4 CPU và 2 GB RAM, PostgreSQL 16 có 4 CPU và 2 GB RAM. Mỗi số liệu là trung vị của 3 lần đo. Script, cách chạy và số liệu gốc nằm trong thư mục `benchmark`.

#### Cải tiến 1

Kịch bản gồm 50 người dùng ảo tìm kiếm liên tục với khoảng ngày ngẫu nhiên trong 45 giây, đồng thời có 2 lượt đặt phòng mỗi giây. Dữ liệu có 100 căn hộ và 3 mức booking lịch sử.

| Số booking | Phiên bản | Thời gian SQL ms | Tìm kiếm p50 ms | Tìm kiếm p95 ms | Lượt tìm mỗi giây |
|---|---|---|---|---|---|
| 10 000 | Trước | 3,16 | 94,2 | 189,2 | 553 |
| 10 000 | Sau | 0,65 | 9,7 | 54,9 | 2 975 |
| 100 000 | Trước | 31,26 | 717,1 | 1 793,5 | 60 |
| 100 000 | Sau | 0,69 | 9,5 | 59,6 | 2 763 |
| 1 000 000 | Trước | 382,49 | 9 673,8 | 28 004,9 | 4 |
| 1 000 000 | Sau | 0,69 | 11,9 | 69,8 | 2 002 |

- Truy vấn mới giữ quanh 0,7 ms ở mọi mức dữ liệu, còn truy vấn cũ tăng gần tuyến tính từ 3 ms lên 382 ms. Ở mức 1 triệu booking, truy vấn cũ đọc khoảng 506 nghìn block bộ đệm, truy vấn mới chỉ đọc 402 block.
- Ở mức 1 triệu booking, bản cũ chỉ phục vụ 4 lượt tìm mỗi giây và có 12 lượt tìm thất bại, còn bản mới phục vụ khoảng 2 000 lượt mỗi giây.
- Kết quả tìm kiếm của bản mới giống hệt bản cũ trên 300 khoảng ngày thử ở cả ba mức dữ liệu.
- Outbox chỉ xử lý khoảng 1 sự kiện mỗi giây, thấp hơn tốc độ đặt phòng trong kịch bản. Khi kết thúc đo còn khoảng 150 trên 300 sự kiện chưa xử lý, và bảng đọc chậm hơn dữ liệu gốc khoảng 40 giây ở trung vị, 74 giây ở p95. Cần tăng `BatchSize` hoặc rút ngắn chu kỳ Outbox.
- Ở mức 1 triệu booking, đặt phòng mất khoảng 480 đến 560 ms ở trung vị trong cả hai phiên bản, so với khoảng 80 ms ở mức 10 nghìn. Phía ghi vẫn kiểm tra trùng trên bảng `bookings` chỉ có chỉ mục theo `apartment_id`, nên cải tiến 1 không tác động tới phần này.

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

Kịch bản gửi cùng lúc 200 yêu cầu đặt phòng vào 5 căn hộ. Mỗi căn hộ có 20 khoảng ngày không giao nhau, mỗi khoảng có 2 yêu cầu giống hệt nhau. Kết quả đúng là 100 đơn được nhận, 100 đơn bị từ chối và không có đơn đặt trùng.

| Phiên bản | Đơn được nhận | Khoảng ngày không ai đặt được | Cặp đơn đặt trùng | API p50 ms | API p95 ms | Đến kết quả cuối p95 ms |
|---|---|---|---|---|---|---|
| Trước | 8 trên 100 | 92 | 0 | 776,8 | 878,9 | Bằng thời gian API |
| Sau | 100 trên 100 | 0 | 0 | 750,6 | 815,1 | 1 648 |

- Bản cũ chỉ nhận được 5 đến 17 khoảng ngày trong mỗi lần đo, dù không có xung đột thật. Bản mới nhận đủ 100 trên 100 ở cả 3 lần đo.
- Cả hai phiên bản đều không có cặp đơn đặt trùng, nên tính đúng của dữ liệu được giữ.
- Độ trễ API trong đợt dồn tải gần như không đổi, vì 200 yêu cầu đến cùng lúc vẫn phải tranh CPU và kết nối CSDL. Ở bản mới, thời gian từ lúc gửi đến lúc có kết quả cuối có p95 khoảng 1,6 giây, do job quét hàng đợi mỗi giây.
- Gửi lại cùng `Idempotency-Key` ở bản mới trả về đúng mã đơn cũ. Bản cũ không hỗ trợ, nên lần gửi thứ hai bị báo trùng lịch.
- Trong đợt dồn tải, bản cũ dùng hết 100 kết nối mặc định của PostgreSQL.

#### Điều kiện và giới hạn của phép đo

- Tầng CSDL của cải tiến 1 được đo trên CPU Kaggle. Độ trễ API, số lượt tìm mỗi giây và toàn bộ cải tiến 2 cần API, Keycloak và Redis chạy cùng lúc, trong khi notebook Kaggle không có Docker, nên các phần này đo trên máy cá nhân cố định.
- Nhánh cải tiến 1 không biên dịch được do lỗi định dạng IDE0037. Khi đo, việc kiểm tra định dạng lúc build được tắt cho cả ba phiên bản, không ảnh hưởng hành vi chạy.
- Nhánh cải tiến 1 chưa có migration, nên bảng đọc và khóa chính `apartment_id`, `date` được tạo bằng script đo.
- Mức ghi log được hạ xuống Warning cho mọi phiên bản để việc ghi log không làm nhiễu số liệu.
- Giới hạn kết nối PostgreSQL được nâng lên 300 cho phần đo cải tiến 2.
