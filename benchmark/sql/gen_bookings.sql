INSERT INTO users (id, first_name, last_name, email, identity_id)
VALUES ('00000000-0000-0000-0000-000000000001', 'Bench', 'History', 'history@bench.local', 'bench-history')
ON CONFLICT DO NOTHING;

INSERT INTO bookings (
    id, apartment_id, user_id, duration_start, duration_end,
    price_for_period_amount, price_for_period_currency,
    cleaning_fee_amount, cleaning_fee_currency,
    amenities_up_charge_amount, amenities_up_charge_currency,
    total_price_amount, total_price_currency,
    status, created_on_utc)
SELECT
    md5(a.id::text || '-' || g)::uuid,
    a.id,
    '00000000-0000-0000-0000-000000000001',
    date '2000-01-01' + g * 7,
    date '2000-01-01' + g * 7 + 1 + (abs(hashtext(a.id::text || g)::bigint) % 5)::int,
    a.price_amount, 'USD',
    a.cleaning_fee_amount, 'USD',
    0, 'USD',
    a.price_amount + a.cleaning_fee_amount, 'USD',
    CASE abs(hashtext(g || a.id::text)::bigint) % 10
        WHEN 7 THEN 1
        WHEN 5 THEN 2 WHEN 6 THEN 2
        WHEN 8 THEN 3
        WHEN 9 THEN 4
        ELSE 5
    END,
    now()
FROM apartments a
CROSS JOIN generate_series(0, (:n / (SELECT count(*) FROM apartments))::int - 1) g;

SELECT count(*) AS so_booking, count(DISTINCT apartment_id) AS so_can_ho FROM bookings;
