-- Проверки связей, которые нельзя выразить простым внешним ключом.
SET search_path TO voskresenskaya_food, exts;

CREATE FUNCTION check_order_product() RETURNS trigger LANGUAGE plpgsql
SET search_path TO voskresenskaya_food, exts AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM "order" o
        JOIN product p ON p.product_id = NEW.product_id
        WHERE o.order_id = NEW.order_id
          AND o.restaurant_id = p.restaurant_id
    ) THEN
        RAISE EXCEPTION 'Блюдо должно принадлежать ресторану заказа';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER order_product_check
BEFORE INSERT OR UPDATE OF order_id, product_id ON order_structure
FOR EACH ROW EXECUTE FUNCTION check_order_product();

CREATE FUNCTION keep_reviewed_product_in_order() RETURNS trigger LANGUAGE plpgsql
SET search_path TO voskresenskaya_food, exts AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        IF EXISTS (
            SELECT 1 FROM review r
            WHERE r.order_id = OLD.order_id
              AND r.entity_type = 'блюдо'
              AND r.entity_id = OLD.product_id
        ) THEN
            RAISE EXCEPTION 'Нельзя убрать из заказа блюдо, на которое уже есть отзыв';
        END IF;
        RETURN OLD;
    END IF;
    IF OLD.order_id <> NEW.order_id OR OLD.product_id <> NEW.product_id THEN
        IF EXISTS (
            SELECT 1 FROM review r
            WHERE r.order_id = OLD.order_id
              AND r.entity_type = 'блюдо'
              AND r.entity_id = OLD.product_id
        ) THEN
            RAISE EXCEPTION 'Нельзя убрать из заказа блюдо, на которое уже есть отзыв';
        END IF;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER reviewed_product_check
BEFORE UPDATE OR DELETE ON order_structure
FOR EACH ROW EXECUTE FUNCTION keep_reviewed_product_in_order();

CREATE FUNCTION keep_order_restaurant_consistent() RETURNS trigger LANGUAGE plpgsql
SET search_path TO voskresenskaya_food, exts AS $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM order_structure os
        JOIN product p ON p.product_id = os.product_id
        WHERE os.order_id = NEW.order_id AND p.restaurant_id <> NEW.restaurant_id
    ) THEN
        RAISE EXCEPTION 'Ресторан заказа нельзя изменить: позиции относятся к другому ресторану';
    END IF;
    IF EXISTS (
        SELECT 1 FROM review r
        WHERE r.order_id = NEW.order_id AND r.entity_type = 'ресторан'
          AND r.entity_id <> NEW.restaurant_id
    ) THEN
        RAISE EXCEPTION 'Ресторан заказа нельзя изменить: на прежний ресторан есть отзыв';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER order_restaurant_change_check
BEFORE UPDATE OF restaurant_id ON "order"
FOR EACH ROW EXECUTE FUNCTION keep_order_restaurant_consistent();

CREATE FUNCTION keep_product_restaurant_consistent() RETURNS trigger LANGUAGE plpgsql
SET search_path TO voskresenskaya_food, exts AS $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM order_structure os
        JOIN "order" o ON o.order_id = os.order_id
        WHERE os.product_id = NEW.product_id AND o.restaurant_id <> NEW.restaurant_id
    ) THEN
        RAISE EXCEPTION 'Ресторан блюда нельзя изменить: блюдо уже есть в заказах';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER product_restaurant_change_check
BEFORE UPDATE OF restaurant_id ON product
FOR EACH ROW EXECUTE FUNCTION keep_product_restaurant_consistent();

CREATE FUNCTION ensure_order_has_items() RETURNS trigger LANGUAGE plpgsql
SET search_path TO voskresenskaya_food, exts AS $$
DECLARE
    v_order_id uuid;
BEGIN
    IF TG_TABLE_NAME = 'order_structure' THEN
        v_order_id := OLD.order_id;
    ELSE
        v_order_id := NEW.order_id;
    END IF;
    IF EXISTS (SELECT 1 FROM "order" WHERE order_id = v_order_id)
       AND NOT EXISTS (SELECT 1 FROM order_structure WHERE order_id = v_order_id) THEN
        RAISE EXCEPTION 'Заказ % должен содержать хотя бы одно блюдо', v_order_id;
    END IF;
    RETURN NULL;
END;
$$;

CREATE CONSTRAINT TRIGGER order_has_items
AFTER INSERT ON "order"
DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW EXECUTE FUNCTION ensure_order_has_items();

CREATE CONSTRAINT TRIGGER order_structure_last_item_check
AFTER DELETE OR UPDATE OF order_id ON order_structure
DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW EXECUTE FUNCTION ensure_order_has_items();

CREATE FUNCTION check_payment_amount() RETURNS trigger LANGUAGE plpgsql
SET search_path TO voskresenskaya_food, exts AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM "order" o
        WHERE o.order_id = NEW.order_id AND o.total_amount = NEW.amount
    ) THEN
        RAISE EXCEPTION 'Сумма платежа должна совпадать с суммой заказа';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER payment_amount_check
BEFORE INSERT OR UPDATE OF order_id, amount ON payment
FOR EACH ROW EXECUTE FUNCTION check_payment_amount();

CREATE FUNCTION keep_order_amount_consistent() RETURNS trigger LANGUAGE plpgsql
SET search_path TO voskresenskaya_food, exts AS $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM payment p
        WHERE p.order_id = NEW.order_id
          AND p.amount <> NEW.order_amount + round(NEW.order_amount * 0.1, 2)
    ) THEN
        RAISE EXCEPTION 'Сумму заказа нельзя изменить без изменения платежей';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER order_amount_change_check
BEFORE UPDATE OF order_amount ON "order"
FOR EACH ROW EXECUTE FUNCTION keep_order_amount_consistent();

CREATE FUNCTION update_order_pay_status() RETURNS trigger LANGUAGE plpgsql
SET search_path TO voskresenskaya_food, exts AS $$
DECLARE
    v_order_id uuid;
BEGIN
    IF TG_OP = 'DELETE' THEN
        v_order_id := OLD.order_id;
    ELSE
        v_order_id := NEW.order_id;
    END IF;
    UPDATE "order" o
    SET pay_status = CASE
        WHEN EXISTS (SELECT 1 FROM payment p WHERE p.order_id = v_order_id AND p.status = 'успех')
            THEN 'оплачен'::order_pay_status
        WHEN EXISTS (SELECT 1 FROM payment p WHERE p.order_id = v_order_id AND p.status = 'в_обработке')
            THEN 'ожидает'::order_pay_status
        WHEN EXISTS (SELECT 1 FROM payment p WHERE p.order_id = v_order_id)
            THEN 'ошибка'::order_pay_status
        ELSE 'ожидает'::order_pay_status
    END
    WHERE o.order_id = v_order_id;

    IF TG_OP = 'UPDATE' AND OLD.order_id <> NEW.order_id THEN
        UPDATE "order" o
        SET pay_status = CASE
            WHEN EXISTS (SELECT 1 FROM payment p WHERE p.order_id = OLD.order_id AND p.status = 'успех')
                THEN 'оплачен'::order_pay_status
            WHEN EXISTS (SELECT 1 FROM payment p WHERE p.order_id = OLD.order_id AND p.status = 'в_обработке')
                THEN 'ожидает'::order_pay_status
            WHEN EXISTS (SELECT 1 FROM payment p WHERE p.order_id = OLD.order_id)
                THEN 'ошибка'::order_pay_status
            ELSE 'ожидает'::order_pay_status
        END
        WHERE o.order_id = OLD.order_id;
    END IF;
    RETURN NULL;
END;
$$;

CREATE TRIGGER payment_status_change
AFTER INSERT OR UPDATE OR DELETE ON payment
FOR EACH ROW EXECUTE FUNCTION update_order_pay_status();

CREATE FUNCTION check_order_pay_status() RETURNS trigger LANGUAGE plpgsql
SET search_path TO voskresenskaya_food, exts AS $$
DECLARE
    v_expected order_pay_status;
BEGIN
    v_expected := CASE
        WHEN EXISTS (SELECT 1 FROM payment p WHERE p.order_id = NEW.order_id AND p.status = 'успех')
            THEN 'оплачен'::order_pay_status
        WHEN EXISTS (SELECT 1 FROM payment p WHERE p.order_id = NEW.order_id AND p.status = 'в_обработке')
            THEN 'ожидает'::order_pay_status
        WHEN EXISTS (SELECT 1 FROM payment p WHERE p.order_id = NEW.order_id)
            THEN 'ошибка'::order_pay_status
        ELSE 'ожидает'::order_pay_status
    END;
    IF NEW.pay_status <> v_expected THEN
        RAISE EXCEPTION 'Статус оплаты заказа должен соответствовать платёжным попыткам';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER order_pay_status_check
BEFORE INSERT OR UPDATE OF pay_status ON "order"
FOR EACH ROW EXECUTE FUNCTION check_order_pay_status();

CREATE FUNCTION check_review_object() RETURNS trigger LANGUAGE plpgsql
SET search_path TO voskresenskaya_food, exts AS $$
BEGIN
    IF NEW.entity_type = 'блюдо' THEN
        IF NOT EXISTS (
            SELECT 1 FROM order_structure os
            WHERE os.order_id = NEW.order_id AND os.product_id = NEW.entity_id
        ) THEN
            RAISE EXCEPTION 'Отзыв на блюдо возможен только после его заказа';
        END IF;
    ELSIF NEW.entity_type = 'ресторан' THEN
        IF NOT EXISTS (
            SELECT 1 FROM "order" o
            WHERE o.order_id = NEW.order_id AND o.restaurant_id = NEW.entity_id
        ) THEN
            RAISE EXCEPTION 'Отзыв на ресторан должен относиться к ресторану заказа';
        END IF;
    ELSIF NEW.entity_type = 'заказ' THEN
        IF NEW.entity_id <> NEW.order_id THEN
            RAISE EXCEPTION 'Идентификатор объекта отзыва должен совпадать с заказом';
        END IF;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER review_object_check
BEFORE INSERT OR UPDATE OF entity_id, entity_type, order_id ON review
FOR EACH ROW EXECUTE FUNCTION check_review_object();

CREATE FUNCTION rating_change() RETURNS trigger LANGUAGE plpgsql
SET search_path TO voskresenskaya_food, exts AS $$
DECLARE
    v_old_rating numeric(3,2);
    v_new_rating numeric(3,2);
BEGIN
    IF TG_OP <> 'INSERT' THEN
        IF OLD.entity_type = 'блюдо' THEN
            SELECT round(avg(r.rating), 2) INTO v_old_rating
            FROM review r WHERE r.entity_type = 'блюдо' AND r.entity_id = OLD.entity_id;
            UPDATE product SET rating = v_old_rating WHERE product_id = OLD.entity_id;
        ELSIF OLD.entity_type = 'ресторан' THEN
            SELECT round(avg(r.rating), 2) INTO v_old_rating
            FROM review r WHERE r.entity_type = 'ресторан' AND r.entity_id = OLD.entity_id;
            UPDATE restaurant SET rating = v_old_rating WHERE restaurant_id = OLD.entity_id;
        END IF;
    END IF;

    IF TG_OP <> 'DELETE' THEN
        IF NEW.entity_type = 'блюдо' THEN
            SELECT round(avg(r.rating), 2) INTO v_new_rating
            FROM review r WHERE r.entity_type = 'блюдо' AND r.entity_id = NEW.entity_id;
            UPDATE product SET rating = v_new_rating WHERE product_id = NEW.entity_id;
        ELSIF NEW.entity_type = 'ресторан' THEN
            SELECT round(avg(r.rating), 2) INTO v_new_rating
            FROM review r WHERE r.entity_type = 'ресторан' AND r.entity_id = NEW.entity_id;
            UPDATE restaurant SET rating = v_new_rating WHERE restaurant_id = NEW.entity_id;
        END IF;
    END IF;
    RETURN NULL;
END;
$$;

CREATE TRIGGER review_rating_change
AFTER INSERT OR UPDATE OR DELETE ON review
FOR EACH ROW EXECUTE FUNCTION rating_change();
