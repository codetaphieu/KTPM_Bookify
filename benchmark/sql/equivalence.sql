WITH ranges AS (
    SELECT date '2000-01-01' + (abs(hashtext(i::text)::bigint) % :maxdays)::int AS s,
           3 + i % 8 AS len
    FROM generate_series(1, 300) i
),
compared AS (
    SELECT
        (SELECT array_agg(a.id ORDER BY a.id) FROM apartments a
         WHERE NOT EXISTS (SELECT 1 FROM bookings b
                           WHERE b.apartment_id = a.id
                             AND b.duration_start <= r.s + r.len
                             AND b.duration_end >= r.s
                             AND b.status IN (1, 2, 5))) AS old_result,
        (SELECT array_agg(a.id ORDER BY a.id) FROM apartments a
         WHERE NOT EXISTS (SELECT 1 FROM apartment_booked_dates d
                           WHERE d.apartment_id = a.id
                             AND d.date >= r.s
                             AND d.date <= r.s + r.len)) AS new_result
    FROM ranges r
)
SELECT count(*) AS so_khoang_ngay,
       count(*) FILTER (WHERE old_result IS DISTINCT FROM new_result) AS so_khoang_ket_qua_khac
FROM compared;
