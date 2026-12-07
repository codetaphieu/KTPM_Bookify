EXPLAIN (ANALYZE, BUFFERS)
SELECT a.id
FROM apartments AS a
WHERE NOT EXISTS (
    SELECT 1
    FROM apartment_booked_dates AS abd
    WHERE abd.apartment_id = a.id
      AND abd.date >= :'s'
      AND abd.date <= :'e'
);
