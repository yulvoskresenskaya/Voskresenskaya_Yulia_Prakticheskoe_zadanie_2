SET search_path TO voskresenskaya_food, exts;

-- FOOD-104. Параметры соответствуют атрибутам product, кроме product_id.
CREATE PROCEDURE add_product(
    p_restaurant_id uuid,
    p_product_category_id uuid,
    p_name varchar,
    p_price numeric,
    p_rating numeric,
    p_status product_status,
    p_description text,
    p_photo_url text DEFAULT NULL
)
LANGUAGE plpgsql SET search_path TO voskresenskaya_food, exts AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM restaurant WHERE restaurant_id = p_restaurant_id) THEN
        RAISE EXCEPTION 'Ресторан с ID % не найден', p_restaurant_id;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM product_category WHERE product_category_id = p_product_category_id) THEN
        RAISE EXCEPTION 'Категория с ID % не найдена', p_product_category_id;
    END IF;
    IF p_rating IS NOT NULL AND (p_rating < 0 OR p_rating > 5) THEN
        RAISE EXCEPTION 'Рейтинг должен быть от 0 до 5';
    END IF;
    INSERT INTO product (restaurant_id, product_category_id, product_name,
                         price, rating, status, description, photo_url)
    VALUES (p_restaurant_id, p_product_category_id, p_name,
            p_price, NULL, p_status, p_description, p_photo_url);
    -- По BR-9.7 без отзывов рейтинг NULL. Параметр оставлен в контракте FOOD-104;
    -- после первого отзыва рейтинг будет вычислен триггером rating_change.
END;
$$;

-- FOOD-106. Заказы читаются один раз и переиспользуются в последующих CTE.
CREATE FUNCTION get_statistic()
RETURNS TABLE (
    restaurant_name varchar,
    best_product_name varchar,
    total_amount numeric,
    avg_amount numeric,
    best_user varchar
)
LANGUAGE sql VOLATILE SET search_path TO voskresenskaya_food, exts AS $$
WITH delivered AS MATERIALIZED (
    SELECT o.order_id, o.restaurant_id, o.client_id, o.total_amount
    FROM "order" o WHERE o.status = 'доставлен'
),
amounts AS (
    SELECT d.restaurant_id, sum(d.total_amount) AS total_amount,
           avg(d.total_amount) AS avg_amount
    FROM delivered d GROUP BY d.restaurant_id
),
product_counts AS (
    SELECT d.restaurant_id, p.product_name, sum(os.quantity) AS quantity
    FROM delivered d
    JOIN order_structure os ON os.order_id = d.order_id
    JOIN product p ON p.product_id = os.product_id
    GROUP BY d.restaurant_id, p.product_id, p.product_name
),
best_products AS (
    SELECT DISTINCT ON (restaurant_id) restaurant_id, product_name
    FROM product_counts
    ORDER BY restaurant_id, quantity DESC, random()
),
client_counts AS (
    SELECT d.restaurant_id, c.login, count(*) AS orders_count
    FROM delivered d
    JOIN client c ON c.client_id = d.client_id
    GROUP BY d.restaurant_id, c.client_id, c.login
),
best_clients AS (
    SELECT DISTINCT ON (restaurant_id) restaurant_id, login
    FROM client_counts
    ORDER BY restaurant_id, orders_count DESC, random()
)
SELECT r.restaurant_name, bp.product_name,
       coalesce(a.total_amount, 0), coalesce(a.avg_amount, 0), bc.login
FROM restaurant r
LEFT JOIN amounts a ON a.restaurant_id = r.restaurant_id
LEFT JOIN best_products bp ON bp.restaurant_id = r.restaurant_id
LEFT JOIN best_clients bc ON bc.restaurant_id = r.restaurant_id;
$$;

-- FOOD-107. Если процедура вызывается повторно за месяц, берём
-- коэффициент из уже созданной записи courier_pay.
CREATE PROCEDURE courier_salary()
LANGUAGE plpgsql SET search_path TO voskresenskaya_food, exts AS $$
DECLARE
    v_month date := date_trunc('month', current_date)::date;
    v_item record;
    v_coefficient numeric(3,2);
    v_next_coefficient numeric(3,2);
BEGIN
    FOR v_item IN
        SELECT c.courier_id, c.status, c.coefficient,
               cp.coefficient_used AS stored_coefficient,
               count(o.order_id) AS deliveries,
               coalesce(sum(o.commission), 0) AS commission_sum
        FROM courier c
        LEFT JOIN courier_pay cp
          ON cp.courier_id = c.courier_id
         AND cp.year = extract(year FROM v_month)::int
         AND cp.month = extract(month FROM v_month)::int
        LEFT JOIN "order" o
          ON o.courier_id = c.courier_id
         AND o.status = 'доставлен'
         AND o.order_timestamp >= v_month
         AND o.order_timestamp < v_month + interval '1 month'
        GROUP BY c.courier_id, c.status, c.coefficient, cp.coefficient_used
    LOOP
        v_coefficient := coalesce(v_item.stored_coefficient, v_item.coefficient);
        v_next_coefficient := CASE
            WHEN v_item.deliveries <= 150 THEN 0.1
            WHEN v_item.deliveries <= 250 THEN 0.2
            WHEN v_item.deliveries <= 500 THEN 0.3
            ELSE 0.5
        END;

        INSERT INTO courier_pay (year, month, courier_id, amount, coefficient_used)
        VALUES (extract(year FROM v_month)::int,
                extract(month FROM v_month)::int,
                v_item.courier_id,
                round(v_item.commission_sum * v_coefficient, 2),
                v_coefficient)
        ON CONFLICT (year, month, courier_id)
        DO UPDATE SET amount = excluded.amount;

        IF v_item.status <> 'уволен' THEN
            UPDATE courier SET coefficient = v_next_coefficient
            WHERE courier_id = v_item.courier_id;
        END IF;
    END LOOP;
END;
$$;

-- FOOD-108. Рекурсия формирует непрерывную последовательность месяцев.
CREATE VIEW how_much_money AS
WITH RECURSIVE bounds AS (
    SELECT date_trunc('month', min(order_timestamp))::date AS first_month,
           date_trunc('month', max(order_timestamp))::date AS last_month
    FROM "order" WHERE status = 'доставлен'
),
months(month_start) AS (
    SELECT first_month FROM bounds WHERE first_month IS NOT NULL
    UNION ALL
    SELECT (m.month_start + interval '1 month')::date
    FROM months m CROSS JOIN bounds b
    WHERE m.month_start < b.last_month
),
order_totals AS (
    SELECT date_trunc('month', o.order_timestamp)::date AS month_start,
           sum(o.order_amount) AS sum_no_commission,
           sum(o.total_amount) AS sum_with_commission
    FROM "order" o WHERE o.status = 'доставлен'
    GROUP BY 1
),
pay_totals AS (
    SELECT make_date(cp.year, cp.month, 1) AS month_start,
           sum(cp.amount) AS courier_pay
    FROM courier_pay cp GROUP BY 1
),
monthly AS (
    SELECT m.month_start,
           coalesce(ot.sum_no_commission, 0)::numeric AS sum_no_commission,
           coalesce(ot.sum_with_commission, 0)::numeric AS sum_with_commission,
           (coalesce(ot.sum_with_commission, 0) - coalesce(ot.sum_no_commission, 0))::numeric AS commission,
           coalesce(pt.courier_pay, 0)::numeric AS courier_pay
    FROM months m
    LEFT JOIN order_totals ot ON ot.month_start = m.month_start
    LEFT JOIN pay_totals pt ON pt.month_start = m.month_start
),
with_previous AS (
    SELECT *, lag(commission) OVER (ORDER BY month_start) AS prev_commission
    FROM monthly
)
SELECT to_char(month_start, 'YYYY-MM')::text AS year_month,
       sum_no_commission, sum_with_commission, commission,
       prev_commission,
       (commission - prev_commission)::numeric AS commission_diff,
       courier_pay,
       (commission - courier_pay)::numeric AS net_profit
FROM with_previous;
