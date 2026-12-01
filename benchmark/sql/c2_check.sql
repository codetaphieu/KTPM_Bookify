WITH b AS (
    SELECT * FROM bookings WHERE duration_start BETWEEN :'lo' AND :'hi'
)
SELECT count(*) AS don_trong_csdl,
       count(*) FILTER (WHERE status IN (1, 2, 5)) AS don_duoc_nhan,
       count(*) FILTER (WHERE status = 3) AS don_bi_tu_choi,
       count(*) FILTER (WHERE status = 0) AS don_dang_xu_ly,
       :slots - count(DISTINCT (apartment_id, duration_start)) FILTER (WHERE status IN (1, 2, 5)) AS khoang_ngay_khong_ai_dat_duoc
FROM b;

SELECT count(*) AS cap_don_dat_trung
FROM bookings x
JOIN bookings y
  ON x.apartment_id = y.apartment_id
 AND x.id < y.id
 AND x.duration_start <= y.duration_end
 AND x.duration_end >= y.duration_start
WHERE x.status IN (1, 2, 5) AND y.status IN (1, 2, 5)
  AND x.duration_start BETWEEN :'lo' AND :'hi'
  AND y.duration_start BETWEEN :'lo' AND :'hi';
