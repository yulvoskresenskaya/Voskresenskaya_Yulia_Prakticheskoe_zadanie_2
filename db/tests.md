# Протокол проверки FoodExpress

Проверено 06.12.2026 в отдельном контейнере PostgreSQL 17. Расширение
`uuid-ossp` заранее установлено в `exts`, как предусмотрено BR-13.3.
Скрипты запускались по порядку: `01_structure.sql`, `02_integrity.sql`,
`03_test_data.sql`, `04_functions_reports.sql`, `grants.sql`.
Проверки функций выполнялись после `SET ROLE inspector` и
`SET search_path TO voskresenskaya_food, exts`.

| Проверка | Факт | Вердикт |
|---|---|---|
| Создание схемы | Все пять SQL-файлов выполнились без ошибок | OK |
| Схема | `voskresenskaya_food` | OK |
| Enum-типы | 8 | OK |
| Таблицы | 12 | OK |
| `CALL insert_test_data(10)` на пустой схеме | 10 клиентов, курьеров, категорий и ресторанов; 50 адресов, блюд, заказов, платежей и отзывов | OK |
| Связи | Нарушений FK, адреса клиента, ресторана блюда нет | OK |
| Суммы заказов | Нарушений комиссии 10% и полной суммы нет | OK |
| Суммы платежей | Все равны полной сумме заказа | OK |
| Зарплаты | Все строки `courier_pay` равны комиссии доставленных заказов месяца, умноженной на `coefficient_used` | OK |
| Повторный `insert_test_data(10)` | Без ошибок, заказов стало 100 | OK |
| `CALL erase_test_data()` | Все таблицы очищены; повторный вызов без ошибок | OK |
| `add_product` под `inspector` | Блюдо добавилось; без отзывов его рейтинг `NULL` | OK |
| `rating_change` | Рейтинг ресторана пересчитался после добавления отзыва и восстановился после удаления | OK |
| Неверный платёж / блюдо другого ресторана | Оба варианта отклонены триггерами | OK |
| Удаление блюда из заказа при существующем отзыве | Отклонено триггером | OK |
| `courier_salary()` дважды | Выполняется, не создаёт дубликаты за месяц; некорректных сумм нет | OK |
| `get_statistic()` | Одна строка на каждый из 10 ресторанов | OK |
| `how_much_money` | 6 последовательных месяцев; при искусственном пропуске июля за этот месяц выведены нулевые суммы и `net_profit = 0` | OK |
| Роль `inspector` | Все указанные вызовы выполнились после `SET ROLE inspector` | OK |
| Каталоги под `inspector` | `information_schema.tables` видит 13 объектов (12 таблиц и представление), `pg_catalog.pg_tables` — 12 таблиц | OK |
| Резервная копия | Архив только схемы `voskresenskaya_food`, восстановление в пустую БД без ошибок | OK |
| Генерация после восстановления | `insert_test_data(10)` дал 50 заказов, `get_statistic()` — 10 строк | OK |

Проверка количества после одного вызова:

```sql
SET ROLE inspector;
SET search_path TO voskresenskaya_food, exts;
CALL erase_test_data();
CALL insert_test_data(10);

SELECT 'client' AS tbl, count(*) FROM client
UNION ALL SELECT 'courier', count(*) FROM courier
UNION ALL SELECT 'product_category', count(*) FROM product_category
UNION ALL SELECT 'restaurant', count(*) FROM restaurant
UNION ALL SELECT 'address', count(*) FROM address
UNION ALL SELECT 'product', count(*) FROM product
UNION ALL SELECT 'order', count(*) FROM "order"
UNION ALL SELECT 'review', count(*) FROM review
UNION ALL SELECT 'payment', count(*) FROM payment
ORDER BY tbl;
```

В PostgreSQL нельзя передать подзапрос непосредственно как аргумент `CALL`.
Для проверки `add_product` сначала получены идентификаторы:

```sql
DO $$
DECLARE v_restaurant uuid; v_category uuid;
BEGIN
    SELECT restaurant_id INTO v_restaurant FROM restaurant LIMIT 1;
    SELECT product_category_id INTO v_category FROM product_category LIMIT 1;
    CALL add_product(v_restaurant, v_category, 'Проверочное блюдо',
                     250, 4.5, 'доступно', 'Описание');
END $$;

SELECT count(*) FROM product WHERE product_name = 'Проверочное блюдо';
-- 1
```

Перед созданием архива данные очищены через `CALL erase_test_data()`.
Команда архивации:

```bash
pg_dump -Fc -n voskresenskaya_food --no-owner --no-acl \
  -f db/foodexpress_voskresenskaya.backup postgres
```

Для проверки архив восстановлен в отдельную пустую базу, где уже были
`exts` и `uuid-ossp`, затем применён `db/schema/grants.sql`. Под ролью
`inspector` `CALL insert_test_data(10)` выполнился без ошибки, после чего
`SELECT count(*) FROM "order"` вернул `50`.

Проверка месяца без заказов выполнялась внутри транзакции с `ROLLBACK`:
доставленные заказы июля временно переведены в другой статус, а выплаты
за этот месяц установлены в 0. Представление вернуло июль с нулевыми
`sum_no_commission`, `sum_with_commission`, `commission` и `net_profit`.
