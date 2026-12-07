EXPLAIN (ANALYZE, BUFFERS)
SELECT a.id
FROM apartments AS a
WHERE NOT EXISTS (
    SELECT 1
    FROM bookings AS b
    WHERE b.apartment_id = a.id
      AND b.duration_start <= :'e'
      AND b.duration_end >= :'s'
      AND b.status = ANY ('{1,2,5}'::int[])
);
