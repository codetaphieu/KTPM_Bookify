SELECT count(*) AS so_su_kien_dat_phong,
       count(*) FILTER (WHERE processed_on_utc IS NULL) AS chua_xu_ly,
       round(percentile_cont(0.5) WITHIN GROUP (ORDER BY ms)::numeric) AS p50_ms,
       round(percentile_cont(0.95) WITHIN GROUP (ORDER BY ms)::numeric) AS p95_ms,
       round(max(ms)::numeric) AS max_ms
FROM (
    SELECT processed_on_utc,
           extract(epoch FROM processed_on_utc - occurred_on_utc) * 1000 AS ms
    FROM outbox_messages
    WHERE type = 'BookingReservedDomainEvent'
) x;
