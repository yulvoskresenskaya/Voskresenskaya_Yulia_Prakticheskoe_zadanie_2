# Обоснование ограничений FoodExpress

## Типы

В `01_structure.sql` созданы восемь типов `ENUM`: `restaurant_status` (BR-4.3),
`product_status` (BR-5.5), `courier_status` (BR-6.2), `order_status` (BR-7.7),
`order_pay_status` (BR-7.9), `payment_status` и `payment_type` (BR-8.2),
`review_entity_type` (BR-9.1). Их значения совпадают с перечислениями в правилах.

## Уникальность

| Ограничение | Причина |
|---|---|
| `client.login`, `client.phone_number` | BR-2.2: у клиентов не должно быть одинаковых логинов и телефонов. |
| `address(street, house_number, apartment_office) NULLS NOT DISTINCT` | BR-3.1 и BR-3.3: один физический адрес представлен одной строкой. `NULLS NOT DISTINCT` учитывает дома без квартиры. |
| `client_address(client_id, address_id)` — первичный ключ | BR-2.5: адрес нельзя привязать к клиенту дважды. |
| `restaurant.address_id` | BR-3.3: один физический адрес не делят два ресторана. |
| `courier_pay(year, month, courier_id)` — первичный ключ | BR-10.3: одна выплата курьеру за месяц. |
| `product_category.product_category_name` | BR-5.7: категории составляют справочник без дублирующих названий. |
| `order(order_id, client_id)` | Технический ключ для составного FK от `review` по BR-9.2. |
| `payment.transaction_id` | BR-8.3: внешний идентификатор транзакции уникален. |
| Частичный индекс `payment(order_id) WHERE status = 'успех'` | BR-8.1: для заказа не бывает двух успешных попыток. Отсутствие успешной попытки допустимо, пока оплата идёт или все попытки ошибочны (BR-8.7). |
| `order_structure(order_id, product_id)` — первичный ключ | BR-7.16: блюдо в заказе не повторяется. |
| `review(order_id, entity_type, entity_id)` | BR-9.5: один отзыв на объект в рамках заказа. |

## Проверки `CHECK`

| Таблица, поле | Условие | Правило и причина |
|---|---|---|
| `client.login` | непустая строка | BR-2.1, BR-11.3: логин обязателен. |
| `client.password` | 32 строчных шестнадцатеричных символа | BR-2.3: хранится MD5. |
| `client.phone_number` | 11 цифр | BR-2.1: телефон клиента; формат выбран для единообразия тестовых данных. |
| `address.street`, `address.house_number` | непустые | BR-3.1: без них адрес неполный. |
| `address.apartment_office` | `NULL` или непустая | BR-3.2: квартира не обязательна, пустая строка не используется. |
| `restaurant.restaurant_name`, `description`, `company_details` | непустые | BR-4.1 и BR-4.5: обязательные сведения о ресторане. |
| `restaurant.rating` | от 0 до 5 | BR-4.2. |
| `restaurant.work_end > work_start` | время закрытия позже открытия | BR-4.4. |
| `courier.fio` | непустое | BR-6.1. |
| `courier.phone_number` | 11 цифр | BR-6.1; единый формат тестовых данных. |
| `courier.coefficient` | от 0.1 до 0.5 | BR-6.4. |
| `courier.status`, `dismissal_date`, `hire_date` | дата увольнения есть только у уволенного, не раньше найма | BR-6.3. |
| `courier_pay.year`, `month` | год 2000–9999, месяц 1–12 | BR-10.1: выплата относится к календарному месяцу. |
| `courier_pay.amount` | неотрицательная | BR-10.4. |
| `courier_pay.coefficient_used` | от 0.1 до 0.5 | BR-6.4, BR-10.2. |
| `product_category.product_category_name` | непустая | BR-5.7. |
| `product.product_name`, `description` | непустые | BR-5.2. |
| `product.price` | неотрицательная | BR-5.3. |
| `product.rating` | от 0 до 5 | BR-5.4. |
| `order.order_amount` | неотрицательная | BR-7.10. |
| `order.total_amount` | не менее 1000 | BR-1.8, BR-7.11. |
| `order.delivery_timestamp` | заполнена ровно при статусе «доставлен», не раньше создания | BR-7.12, BR-7.13. |
| `order.description` | непустая | BR-11.3: NULL только в разрешённых случаях. |
| `payment.amount` | неотрицательная | BR-8.2; равенство сумме заказа проверяет триггер. |
| `payment.transaction_id` | непустой | BR-8.2, BR-8.3. |
| `order_structure.quantity` | больше 0 | BR-7.15. |
| `review.description` | непустая | BR-9.3. |
| `review.rating` | от 1 до 5 | BR-9.4. |

## Внешние ключи

| Связь | Правило |
|---|---|
| `client_address.client_id → client`, `client_address.address_id → address` | BR-2.4: связь клиента с адресами. |
| `restaurant.address_id → address` | BR-3.3: адрес ресторана. |
| `courier_pay.courier_id → courier` | BR-10.1: выплата курьеру. |
| `product.product_category_id → product_category`, `product.restaurant_id → restaurant` | BR-5.1: блюдо относится к категории и ресторану. |
| `order.courier_id → courier` | BR-7.5: курьер выполняет доставку. |
| `order.client_id → client`, `order.restaurant_id → restaurant` | BR-7.2: заказ оформлен клиентом в ресторане. |
| `order.address_id → address` | BR-7.4: адрес доставки существует. |
| `order(client_id, address_id) → client_address` | BR-7.4: адрес доставки принадлежит клиенту. |
| `payment.order_id → order` | BR-8.1: попытка относится к заказу. |
| `order_structure.order_id → order`, `order_structure.product_id → product` | BR-7.14: позиция соединяет заказ и блюдо. |
| `review.client_id → client`, `review.order_id → order` | BR-9.2: отзыв клиента о заказанном. |
| `review(order_id, client_id) → order` | BR-9.2: отзыв может оставить только клиент этого заказа. |

## Проверки, для которых одного FK недостаточно

- `check_order_product` сверяет ресторан блюда и заказа. Триггеры при изменении ресторана блюда или заказа сохраняют это условие (BR-7.3).
- Отложенный `ensure_order_has_items` проверяет наличие позиции к концу транзакции. Это позволяет вставить заказ, а затем его позиции в одной транзакции (BR-7.14).
- `check_payment_amount` и `keep_order_amount_consistent` проверяют равенство попытки оплаты полной сумме заказа (BR-8.4). `update_order_pay_status` пересчитывает статус заказа по попыткам, а `check_order_pay_status` не допускает ручной записи неверного статуса (BR-8.7).
- `check_review_object` проверяет, что `entity_id` указывает на блюдо из заказа, ресторан заказа или сам заказ. Проверка дополняет FK отзыва (BR-9.1, BR-9.2). Полиморфное поле `entity_id` не может иметь один FK сразу на три таблицы.
- `keep_reviewed_product_in_order` не даёт удалить или заменить позицию, на которую уже оставлен отзыв (BR-9.2).
- `rating_change` обновляет агрегированный рейтинг блюда или ресторана при вставке, изменении и удалении отзыва (BR-9.6, BR-9.7).

## Обязательные и необязательные значения

`NOT NULL` у идентификаторов и связей следует из обязательности сущностей в BR-2.1,
BR-3.1, BR-4.1, BR-5.1, BR-6.1, BR-7.2, BR-8.2, BR-9.2, BR-10.1.
`address.apartment_office` допускает NULL по BR-3.2; `product.photo_url` по BR-5.6;
`review.photo_url` по BR-9.3; `courier.dismissal_date` у работающих по BR-6.3;
`order.delivery_timestamp` до доставки по BR-7.12; `restaurant.rating` и
`product.rating` до первого отзыва по BR-9.7.

`add_product` принимает `p_rating`, чтобы сохранить сигнатуру FOOD-104, и
проверяет диапазон переданного значения. Новое блюдо получает `rating = NULL`:
по BR-9.7 до первого отзыва агрегированный рейтинг отсутствует. После первого
отзыва значение устанавливает `rating_change`. Эти два требования оставляют
неоднозначность относительно использования переданного `p_rating`.

Все ID — UUID с `DEFAULT exts.uuid_generate_v4()` (BR-11.1). `courier.coefficient`
по умолчанию 0.1 (BR-6.5). `order.commission` и `order.total_amount` — вычисляемые
столбцы: 10% и полная сумма (BR-1.4, BR-7.10). `order.pay_status` по умолчанию
«ожидает» до появления платёжных попыток (BR-8.7).

## Нормализация

У таблиц связей составные ключи; остальные неключевые поля зависят от ID своей
строки. Отдельные `client_address` и `order_structure` устраняют списки адресов
и блюд внутри одной записи. Тип и статус оплаты принадлежат `payment`, а не
`order` (BR-8.6). `payment` дополнена типом, суммой, транзакцией, временем и
статусом (BR-8.2). Вычисляемые суммы заказа не хранятся независимо от
`order_amount`. Рейтинги блюда и ресторана — агрегаты, поддерживаемые
триггером ради быстрого чтения (BR-9.6). Это осознанное исключение из строгой
нормализации. Полиморфный `review.entity_id` проверяется триггером.

`insert_test_data(n)` добавляет новый набор строк при каждом вызове; он не
удаляет предыдущие данные (FOOD-102). `erase_test_data()` очищает таблицы,
не удаляя их определения и программные объекты (FOOD-103).
