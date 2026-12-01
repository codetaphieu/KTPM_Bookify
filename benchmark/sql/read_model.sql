CREATE TABLE IF NOT EXISTS apartment_booked_dates (
    apartment_id uuid NOT NULL,
    date date NOT NULL,
    booking_id uuid NOT NULL,
    PRIMARY KEY (apartment_id, date)
);

CREATE TABLE IF NOT EXISTS apartment_daily_availability (
    apartment_id uuid NOT NULL,
    date date NOT NULL,
    is_available boolean NOT NULL DEFAULT TRUE,
    booking_id uuid,
    PRIMARY KEY (apartment_id, date)
);

INSERT INTO apartment_booked_dates (apartment_id, date, booking_id)
SELECT b.apartment_id, d::date, b.id
FROM bookings b
CROSS JOIN LATERAL generate_series(b.duration_start, b.duration_end, interval '1 day') d
WHERE b.status IN (1, 2, 5)
ON CONFLICT DO NOTHING;

SELECT count(*) AS so_dong_bang_doc FROM apartment_booked_dates;
