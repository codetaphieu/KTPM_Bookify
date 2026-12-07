SELECT count(*) AS so_don_qua_hang_doi,
       round(percentile_cont(0.5) WITHIN GROUP (ORDER BY ms)::numeric) AS p50_den_ket_qua_ms,
       round(percentile_cont(0.95) WITHIN GROUP (ORDER BY ms)::numeric) AS p95_den_ket_qua_ms,
       round(max(ms)::numeric) AS max_den_ket_qua_ms
FROM (
    SELECT extract(epoch FROM q.processed_on_utc - q.created_on_utc) * 1000 AS ms
    FROM booking_queue q
    JOIN bookings b ON b.id = q.booking_id
    WHERE b.duration_start BETWEEN :'lo' AND :'hi'
      AND q.processed_on_utc IS NOT NULL
) x;
