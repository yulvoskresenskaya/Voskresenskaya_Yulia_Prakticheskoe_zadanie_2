-- FOOD-102 и FOOD-103. Данные добавляются при каждом вызове без предварительной очистки.
SET search_path TO voskresenskaya_food, exts;

CREATE SEQUENCE phone_seq START WITH 1;

CREATE PROCEDURE erase_test_data()
LANGUAGE plpgsql SET search_path TO voskresenskaya_food, exts AS $$
BEGIN
    TRUNCATE TABLE review, payment, order_structure, courier_pay,
        "order", product, restaurant, client_address,
        product_category, courier, client, address RESTART IDENTITY CASCADE;
END;
$$;

CREATE PROCEDURE insert_test_data(value integer)
LANGUAGE plpgsql SET search_path TO voskresenskaya_food, exts AS $$
DECLARE
    v_tag text := replace(exts.uuid_generate_v4()::text, '-', '');
    v_clients uuid[] := ARRAY[]::uuid[];
    v_couriers uuid[] := ARRAY[]::uuid[];
    v_categories uuid[] := ARRAY[]::uuid[];
    v_restaurants uuid[] := ARRAY[]::uuid[];
    v_client_addresses uuid[] := ARRAY[]::uuid[];
    v_products uuid[] := ARRAY[]::uuid[];
    v_client_id uuid;
    v_courier_id uuid;
    v_category_id uuid;
    v_restaurant_id uuid;
    v_address_id uuid;
    v_product_id uuid;
    v_order_id uuid;
    v_order_ts timestamp;
    v_order_status order_status;
    v_review_type review_entity_type;
    v_review_id uuid;
    v_month date;
    v_month_count integer;
    v_commission_sum numeric;
    v_courier_statuses courier_status[] := enum_range(NULL::courier_status);
    v_restaurant_statuses restaurant_status[] := enum_range(NULL::restaurant_status);
    v_product_statuses product_status[] := enum_range(NULL::product_status);
    v_order_statuses order_status[] := enum_range(NULL::order_status);
    v_payment_types payment_type[] := enum_range(NULL::payment_type);
    v_payment_statuses payment_status[] := enum_range(NULL::payment_status);
    v_review_types review_entity_type[] := enum_range(NULL::review_entity_type);
    i integer;
    j integer;
BEGIN
    IF value IS NULL OR value < 1 THEN
        RAISE EXCEPTION 'value должно быть положительным целым числом';
    END IF;

    -- У каждого ресторана свой адрес.
    FOR i IN 1..value LOOP
        INSERT INTO address (street, house_number, apartment_office)
        VALUES ('Ресторанная ' || v_tag || ' ' || i, i::text, NULL)
        RETURNING address_id INTO v_address_id;

        INSERT INTO restaurant (restaurant_name, address_id, description,
                                work_start, work_end, company_details, status)
        VALUES ('Ресторан ' || i || ' ' || left(v_tag, 8), v_address_id,
                'Доставка готовых блюд', time '09:00', time '22:00',
                'Реквизиты ' || v_tag || ' ' || i,
                v_restaurant_statuses[((i - 1) % cardinality(v_restaurant_statuses)) + 1])
        RETURNING restaurant_id INTO v_restaurant_id;
        v_restaurants := array_append(v_restaurants, v_restaurant_id);
    END LOOP;

    FOR i IN 1..value LOOP
        INSERT INTO client (login, password, phone_number)
        VALUES ('user_' || v_tag || '_' || i, md5(random()::text),
                '7' || lpad(nextval('phone_seq')::text, 10, '0'))
        RETURNING client_id INTO v_client_id;
        v_clients := array_append(v_clients, v_client_id);

        INSERT INTO courier (fio, phone_number, status, hire_date, dismissal_date)
        VALUES ('Курьер ' || i || ' ' || left(v_tag, 8),
                '7' || lpad(nextval('phone_seq')::text, 10, '0'),
                v_courier_statuses[((i - 1) % cardinality(v_courier_statuses)) + 1],
                current_date - 179,
                CASE WHEN ((i - 1) % cardinality(v_courier_statuses)) + 1 = 4
                     THEN current_date ELSE NULL END)
        RETURNING courier_id INTO v_courier_id;
        v_couriers := array_append(v_couriers, v_courier_id);

        INSERT INTO product_category (product_category_name)
        VALUES ('Категория ' || v_tag || ' ' || i)
        RETURNING product_category_id INTO v_category_id;
        v_categories := array_append(v_categories, v_category_id);

        -- Четыре клиентских адреса на клиента, всего value * 4.
        FOR j IN 1..4 LOOP
            INSERT INTO address (street, house_number, apartment_office)
            VALUES ('Клиентская ' || v_tag || ' ' || i || ' ' || j,
                    i::text, j::text)
            RETURNING address_id INTO v_address_id;
            v_client_addresses := array_append(v_client_addresses, v_address_id);
            INSERT INTO client_address (client_id, address_id)
            VALUES (v_client_id, v_address_id);
        END LOOP;
    END LOOP;

    -- У каждого ресторана пять блюд и пять заказов.
    FOR i IN 1..value LOOP
        FOR j IN 1..5 LOOP
            INSERT INTO product (product_name, product_category_id, price,
                                 restaurant_id, photo_url, status, description)
            VALUES ('Блюдо ' || i || '-' || j || ' ' || left(v_tag, 8),
                    v_categories[((i + j - 2) % value) + 1], 1200,
                    v_restaurants[i], NULL,
                    v_product_statuses[((j - 1) % cardinality(v_product_statuses)) + 1],
                    'Блюдо ресторана ' || i)
            RETURNING product_id INTO v_product_id;
            v_products := array_append(v_products, v_product_id);
        END LOOP;
    END LOOP;

    FOR i IN 1..value LOOP
        FOR j IN 1..5 LOOP
            v_order_status := v_order_statuses[j];
            v_order_ts := localtimestamp - ((i * 17 + j) % 175) * interval '1 day';
            INSERT INTO "order" (courier_id, client_id, address_id, restaurant_id,
                                 order_timestamp, delivery_timestamp, order_amount,
                                 status, description)
            VALUES (v_couriers[i], v_clients[i],
                    v_client_addresses[(i - 1) * 4 + ((j - 1) % 4) + 1],
                    v_restaurants[i], v_order_ts,
                    CASE WHEN v_order_status = 'доставлен'
                         THEN v_order_ts + interval '1 hour' ELSE NULL END,
                    1200, v_order_status, 'Заказ ' || i || '-' || j)
            RETURNING order_id INTO v_order_id;

            v_product_id := v_products[(i - 1) * 5 + j];
            INSERT INTO order_structure (order_id, product_id, quantity)
            VALUES (v_order_id, v_product_id, 1);

            INSERT INTO payment (order_id, payment_type, amount, transaction_id,
                                 transaction_timestamp, status)
            VALUES (v_order_id,
                    v_payment_types[((j - 1) % cardinality(v_payment_types)) + 1],
                    1320, 'tx_' || v_tag || '_' || i || '_' || j,
                    v_order_ts + interval '5 minutes', v_payment_statuses[1]);

            v_review_type := v_review_types[((j - 1) % cardinality(v_review_types)) + 1];
            INSERT INTO review (client_id, review_timestamp, entity_id, entity_type,
                                order_id, description, photo_url, rating)
            VALUES (v_clients[i], v_order_ts + interval '2 hours',
                    CASE v_review_type
                        WHEN 'блюдо' THEN v_product_id
                        WHEN 'ресторан' THEN v_restaurants[i]
                        ELSE v_order_id
                    END,
                    v_review_type, v_order_id, 'Отзыв о заказе', NULL,
                    ((i + j - 2) % 5) + 1)
            RETURNING review_id INTO v_review_id;
        END LOOP;
    END LOOP;

    -- История выплат за шесть календарных месяцев, включая текущий.
    FOR i IN 1..value LOOP
        FOR j IN 0..5 LOOP
            v_month := (date_trunc('month', current_date) - j * interval '1 month')::date;
            SELECT count(*), coalesce(sum(o.commission), 0)
            INTO v_month_count, v_commission_sum
            FROM "order" o
            WHERE o.courier_id = v_couriers[i]
              AND o.status = 'доставлен'
              AND o.order_timestamp >= v_month
              AND o.order_timestamp < v_month + interval '1 month';

            INSERT INTO courier_pay (year, month, courier_id, amount, coefficient_used)
            VALUES (extract(year FROM v_month)::int,
                    extract(month FROM v_month)::int, v_couriers[i],
                    round(v_commission_sum * 0.1, 2), 0.1);

            IF j = 0 AND v_courier_statuses[((i - 1) % cardinality(v_courier_statuses)) + 1] <> 'уволен' THEN
                UPDATE courier SET coefficient = CASE
                    WHEN v_month_count <= 150 THEN 0.1
                    WHEN v_month_count <= 250 THEN 0.2
                    WHEN v_month_count <= 500 THEN 0.3
                    ELSE 0.5
                END
                WHERE courier_id = v_couriers[i];
            END IF;
        END LOOP;
    END LOOP;
END;
$$;
