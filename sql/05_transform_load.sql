-- =============================================================================
-- 05_transform_load.sql
-- Objetivo:
--   Limpiar, tipar y cargar staging -> core aplicando reglas explícitas, y
--   dejar constancia de cada incidencia en core.dq_issues.
-- Dependencias:
--   02 (staging con los ficheros importados), 03 y 04 (core vacío con
--   restricciones).
-- Entradas:
--   staging.* (todas las columnas TEXT, tal cual el fichero fuente).
-- Salidas:
--   core.* poblado e íntegro; core.dq_issues con la bitácora de calidad.
-- Estado de la plantilla:
--   Sin TODO pendientes: script completado por el equipo.
-- Autoría / equipo:
--   Equipo XX · Javier Mora, Álvaro Cabello, Meysem, Mohammed Ghaith,
--   [integrante 5], [integrante 6]
-- Cómo ejecutarlo:
--   Query Tool de pgAdmin (todo el archivo de una vez) o pipeline Python.
--   Es re-ejecutable: empieza vaciando core con TRUNCATE.
--
-- Principios de limpieza (resumen; detalle en cada bloque):
--   R1  Formato: trim + minúsculas en dominios (estado, canal, segmento...);
--       cadena vacía -> NULL.
--   R2  Duplicados exactos (pedidos repetidos): se carga una sola copia.
--   R3  Duplicados de entidad (mismo email / mismo SKU con otro id, sin uso
--       en pedidos): se excluye el registro "clon" y se conserva el original.
--   R4  Referencias huérfanas (cliente, producto, geografía inexistentes):
--       la FK se pone a NULL y la fila se conserva (la venta existió).
--   R5  Valores no creíbles (cantidad <= 0 o 2500, precio fuera de 0,5x-1,5x
--       el precio de lista, importes negativos, entregas > 30 días o
--       negativas): el valor se pone a NULL y la fila se conserva.
--   R6  Valores derivados: line_total_clean se recalcula desde cantidad,
--       precio y descuento; el total "reportado" se guarda aparte.
--   R7  Nada se borra en silencio: toda regla que cambia un dato inserta una
--       fila en core.dq_issues (entidad, id, código, acción).
--   Las incoherencias que no se pueden corregir con seguridad (fechas de pago
--   anteriores al pedido, estados contradictorios...) se conservan y se
--   miden en 07; los insights declaran la cautela.
-- =============================================================================

TRUNCATE core.returns, core.shipments, core.payments, core.order_items,
         core.orders, core.products, core.customers, core.categories,
         core.suppliers, core.geography, core.dq_issues RESTART IDENTITY CASCADE;

-- ============================================================================
-- 1. GEOGRAPHY  (R1: country_code a mayúsculas, trim de textos)
--   Ciudad o código postal vacíos: se conservan como NULL (la región y el
--   país siguen siendo válidos para el análisis geográfico).
-- ============================================================================
INSERT INTO core.dq_issues (entity, record_id, issue_code, action, detail)
SELECT 'geography', geo_id, 'country_code_case', 'normalized', country_code
FROM staging.geography
WHERE country_code <> upper(trim(country_code))
UNION ALL
SELECT 'geography', geo_id, 'missing_city_name', 'flagged', region_name
FROM staging.geography WHERE NULLIF(trim(city_name), '') IS NULL
UNION ALL
SELECT 'geography', geo_id, 'missing_postal_code', 'flagged', city_name
FROM staging.geography WHERE NULLIF(trim(postal_code), '') IS NULL;

INSERT INTO core.geography
SELECT DISTINCT ON (trim(geo_id))
       trim(geo_id),
       upper(trim(country_code)),
       trim(country_name),
       trim(region_code),
       trim(region_name),
       NULLIF(trim(city_name), ''),
       NULLIF(trim(postal_code), ''),
       lower(trim(is_island)) = 'true'
FROM staging.geography
WHERE NULLIF(trim(geo_id), '') IS NOT NULL
ORDER BY trim(geo_id);

-- ============================================================================
-- 2. CATEGORIES  (R1: trim del nombre, p. ej. ' toys')
-- ============================================================================
INSERT INTO core.dq_issues (entity, record_id, issue_code, action, detail)
SELECT 'categories', category_id, 'name_whitespace', 'normalized', category_name
FROM staging.categories
WHERE category_name <> trim(category_name);

INSERT INTO core.categories
SELECT trim(category_id),
       lower(trim(category_name)),
       NULLIF(trim(parent_category_id), ''),
       NULLIF(trim(target_margin_pct), '')::NUMERIC(5,4)
FROM staging.categories;

-- ============================================================================
-- 3. SUPPLIERS
--   Fuente principal: staging.suppliers (suppliers.xlsx).
--   Si un producto referencia un proveedor sin ficha, se crea un registro
--   "stub" (is_stub = TRUE) para no perder la relación producto-proveedor.
--   Así el script funciona también si suppliers.xlsx no se ha importado.
--   R1: country_code a mayúsculas ('it'). Nombre vacío -> NULL.
--   R5: lead_time_days negativo (-1, -3) o absurdo (2500) -> NULL; se acepta
--       0-120 días como plazo de aprovisionamiento creíble.
-- ============================================================================
INSERT INTO core.dq_issues (entity, record_id, issue_code, action, detail)
SELECT 'suppliers', trim(supplier_id), 'invalid_lead_time', 'set_null', lead_time_days
FROM staging.suppliers
WHERE CASE WHEN trim(lead_time_days) ~ '^[0-9]+$' THEN trim(lead_time_days)::INTEGER > 120 ELSE TRUE END
UNION ALL
SELECT 'suppliers', trim(supplier_id), 'missing_supplier_name', 'flagged', NULL
FROM staging.suppliers WHERE NULLIF(trim(supplier_name), '') IS NULL
UNION ALL
SELECT 'suppliers', trim(supplier_id), 'country_code_case', 'normalized', country_code
FROM staging.suppliers WHERE country_code <> upper(trim(country_code));

INSERT INTO core.suppliers (supplier_id, supplier_name, country_code, contact_email,
                            lead_time_days, reliability_score, is_active, is_stub)
SELECT DISTINCT ON (trim(supplier_id))
       trim(supplier_id),
       NULLIF(trim(supplier_name), ''),
       upper(NULLIF(trim(country_code), '')),
       lower(NULLIF(trim(contact_email), '')),
       CASE WHEN trim(lead_time_days) ~ '^[0-9]+$'
            THEN CASE WHEN trim(lead_time_days)::INTEGER <= 120 THEN trim(lead_time_days)::INTEGER END
       END,
       CASE WHEN trim(reliability_score) ~ '^[0-9]+(\.[0-9]+)?$'
             AND NULLIF(trim(reliability_score), '')::NUMERIC BETWEEN 0 AND 1
            THEN NULLIF(trim(reliability_score), '')::NUMERIC(4,3) END,
       CASE lower(trim(is_active)) WHEN 'true' THEN TRUE WHEN 'false' THEN FALSE END,
       FALSE
FROM staging.suppliers
WHERE NULLIF(trim(supplier_id), '') IS NOT NULL
ORDER BY trim(supplier_id);

INSERT INTO core.suppliers (supplier_id, is_stub)
SELECT DISTINCT trim(p.supplier_id), TRUE
FROM staging.products p
WHERE NULLIF(trim(p.supplier_id), '') IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM core.suppliers s WHERE s.supplier_id = trim(p.supplier_id));

INSERT INTO core.dq_issues (entity, record_id, issue_code, action, detail)
SELECT 'suppliers', supplier_id, 'supplier_without_master_record', 'stub_created',
       'Proveedor referenciado por productos sin ficha en suppliers.xlsx'
FROM core.suppliers
WHERE is_stub;

-- ============================================================================
-- 4. PRODUCTS
--   R3: mismo SKU con dos product_id. Se conserva el id menor (el original,
--       PRD-000xxx) y se excluye el clon (PRD-77xxxxxx), que no aparece en
--       ninguna línea de pedido.
--   R4: category_id vacío -> NULL (10 productos sin categoría); nombre vacío
--       -> NULL (5 productos). Se conservan: tienen ventas y SKU válido.
--   R5: unit_cost negativo -> NULL.
--   R5: coherencia coste / precio de lista. En el catálogo sano el coste está
--       entre el 52 y el 89 por ciento del precio de lista. Hay productos con
--       coste centinela (2500 EUR para un artículo de 17 EUR), con precio de
--       lista dividido por 100 (0,24 EUR) o con coste casi cero. Si el coste
--       no está entre 0,3x y 1,0x el precio de lista, no sabemos cuál de los
--       dos datos está mal: unit_cost -> NULL (el margen de ese producto no se
--       calcula) y en 7 sus líneas se validan sin precio de referencia.
-- ============================================================================
DROP TABLE IF EXISTS tmp_products;
CREATE TEMP TABLE tmp_products AS
SELECT trim(p.product_id)                       AS product_id,
       NULLIF(trim(p.product_name), '')          AS product_name,
       upper(trim(p.sku))                         AS sku,
       NULLIF(trim(p.category_id), '')            AS category_id,
       NULLIF(trim(p.supplier_id), '')            AS supplier_id,
       NULLIF(trim(p.unit_cost), '')::NUMERIC(12,2) AS unit_cost,
       NULLIF(trim(p.list_price), '')::NUMERIC(12,2) AS list_price,
       lower(trim(p.is_active)) = 'true'          AS is_active,
       NULLIF(trim(p.created_date), '')::DATE AS created_date,
       row_number() OVER (PARTITION BY upper(trim(p.sku))
                          ORDER BY (u.product_id IS NOT NULL) DESC, trim(p.product_id)) AS sku_rank
FROM staging.products p
LEFT JOIN (SELECT DISTINCT trim(product_id) AS product_id FROM staging.order_items) u
       ON u.product_id = trim(p.product_id);

INSERT INTO core.dq_issues (entity, record_id, issue_code, action, detail)
SELECT 'products', product_id, 'duplicate_sku', 'deduplicated', sku FROM tmp_products WHERE sku_rank > 1
UNION ALL
SELECT 'products', product_id, 'missing_category', 'flagged', NULL FROM tmp_products WHERE sku_rank = 1 AND category_id IS NULL
UNION ALL
SELECT 'products', product_id, 'missing_product_name', 'flagged', NULL FROM tmp_products WHERE sku_rank = 1 AND product_name IS NULL
UNION ALL
SELECT 'products', product_id, 'negative_unit_cost', 'set_null', unit_cost::TEXT FROM tmp_products WHERE sku_rank = 1 AND unit_cost < 0
UNION ALL
SELECT 'products', product_id, 'implausible_cost_ratio', 'set_null', unit_cost || ' / ' || list_price
FROM tmp_products
WHERE sku_rank = 1 AND unit_cost >= 0
  AND unit_cost NOT BETWEEN 0.3 * list_price AND list_price;

INSERT INTO core.products
SELECT product_id, product_name, sku,
       category_id, supplier_id,
       CASE WHEN unit_cost BETWEEN 0.3 * list_price AND list_price THEN unit_cost END,
       list_price, is_active, created_date
FROM tmp_products
WHERE sku_rank = 1;

-- ============================================================================
-- 5. CUSTOMERS
--   R1: segmento y canal preferido en minúsculas sin espacios ('  Standard').
--   R3: mismo email con dos customer_id: se excluye el clon sin pedidos
--       (CUST-77xxxxxx) y se conserva el original.
--   R4: geo_id inexistente en geography (GEO-9xxx) -> NULL.
--   Email vacío (23 clientes): se conserva el cliente con email NULL; esos
--   registros no entran en la deduplicación por email.
-- ============================================================================
DROP TABLE IF EXISTS tmp_customers;
CREATE TEMP TABLE tmp_customers AS
SELECT trim(c.customer_id)                           AS customer_id,
       trim(c.first_name)                            AS first_name,
       trim(c.last_name)                             AS last_name,
       NULLIF(lower(trim(c.email)), '')              AS email,
       NULLIF(trim(c.phone), '')                     AS phone,
       lower(trim(c.customer_segment))               AS customer_segment,
       c.customer_segment                            AS segment_raw,
       NULLIF(trim(c.registration_date), '')::DATE               AS registration_date,
       NULLIF(trim(c.geo_id), '')                    AS geo_id,
       lower(trim(c.is_active)) = 'true'             AS is_active,
       NULLIF(lower(trim(c.preferred_channel)), '')  AS preferred_channel,
       c.preferred_channel                           AS channel_raw,
       row_number() OVER (PARTITION BY coalesce(lower(trim(c.email)), trim(c.customer_id))
                          ORDER BY (u.customer_id IS NOT NULL) DESC, trim(c.customer_id)) AS email_rank
FROM staging.customers c
LEFT JOIN (SELECT DISTINCT trim(customer_id) AS customer_id FROM staging.orders) u
       ON u.customer_id = trim(c.customer_id);

INSERT INTO core.dq_issues (entity, record_id, issue_code, action, detail)
SELECT 'customers', customer_id, 'duplicate_email', 'deduplicated', email FROM tmp_customers WHERE email_rank > 1
UNION ALL
SELECT 'customers', customer_id, 'missing_email', 'flagged', NULL FROM tmp_customers WHERE email IS NULL
UNION ALL
SELECT 'customers', customer_id, 'segment_format', 'normalized', segment_raw
FROM tmp_customers WHERE email_rank = 1 AND segment_raw <> customer_segment
UNION ALL
SELECT 'customers', customer_id, 'channel_format', 'normalized', channel_raw
FROM tmp_customers WHERE email_rank = 1 AND channel_raw <> preferred_channel
UNION ALL
SELECT 'customers', customer_id, 'missing_preferred_channel', 'flagged', NULL
FROM tmp_customers WHERE email_rank = 1 AND preferred_channel IS NULL
UNION ALL
SELECT 'customers', t.customer_id, 'unknown_geo_id', 'set_null', t.geo_id
FROM tmp_customers t
WHERE t.email_rank = 1 AND t.geo_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM core.geography g WHERE g.geo_id = t.geo_id);

INSERT INTO core.customers
SELECT t.customer_id, t.first_name, t.last_name, t.email, t.phone,
       t.customer_segment, t.registration_date,
       CASE WHEN EXISTS (SELECT 1 FROM core.geography g WHERE g.geo_id = t.geo_id) THEN t.geo_id END,
       t.is_active, t.preferred_channel
FROM tmp_customers t
WHERE t.email_rank = 1;

-- ============================================================================
-- 6. ORDERS
--   R2: 1.942 order_id aparecen dos veces con la fila idéntica -> DISTINCT.
--   R1: estado y canal vacíos -> NULL (no se inventa el valor).
--   R4: cliente inexistente (CUST-88xxxxxx) o vacío -> NULL;
--       geo_id inexistente -> NULL. Se conserva el pedido: tiene líneas,
--       pago y envío, y su venta cuenta en los totales por producto.
--   Fechas fuera del periodo del caso (2021, o posteriores a 2026-06-30):
--       se cargan y se marcan con is_in_case_period = FALSE; las vistas
--       analíticas las excluyen.
--   Fecha por defecto: el 2026-06-30 (fecha del extracto) acumula 51.164
--       pedidos, frente a unos 250 diarios, y el 2026-06-29 ninguno. Es un
--       valor de relleno, no la fecha real, y no se puede recuperar (el pago
--       también está fechado en 2026). Regla genérica: un día con más de 10
--       veces la mediana de pedidos diarios es una fecha no fiable
--       (is_date_reliable = FALSE). Esos pedidos SÍ cuentan en análisis por
--       categoría, cliente o logística, pero NO en series temporales.
--   order_total incoherente o negativo: se conserva como
--       order_total_reported y se registra; el análisis usa las líneas.
-- ============================================================================
DROP TABLE IF EXISTS tmp_orders;
CREATE TEMP TABLE tmp_orders AS
SELECT DISTINCT
       trim(order_id)                          AS order_id,
       NULLIF(trim(customer_id), '')           AS customer_id,
       NULLIF(trim(order_date), '')::DATE                  AS order_date,
       NULLIF(lower(trim(order_status)), '')   AS order_status,
       NULLIF(lower(trim(channel)), '')        AS channel,
       NULLIF(trim(geo_id), '')                AS geo_id,
       NULLIF(trim(discount_pct), '')::NUMERIC(5,4)        AS discount_pct,
       NULLIF(trim(shipping_fee), '')::NUMERIC(10,2)       AS shipping_fee,
       NULLIF(trim(order_total), '')::NUMERIC(12,2)        AS order_total
FROM staging.orders;

INSERT INTO core.dq_issues (entity, record_id, issue_code, action, detail)
SELECT 'orders', trim(order_id), 'exact_duplicate_row', 'deduplicated', count(*)::TEXT || ' copias'
FROM staging.orders GROUP BY trim(order_id) HAVING count(*) > 1
UNION ALL
SELECT 'orders', order_id, 'missing_customer_id', 'flagged', NULL FROM tmp_orders WHERE customer_id IS NULL
UNION ALL
SELECT 'orders', o.order_id, 'unknown_customer_id', 'set_null', o.customer_id
FROM tmp_orders o
WHERE o.customer_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM core.customers c WHERE c.customer_id = o.customer_id)
UNION ALL
SELECT 'orders', o.order_id, 'unknown_geo_id', 'set_null', o.geo_id
FROM tmp_orders o
WHERE o.geo_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM core.geography g WHERE g.geo_id = o.geo_id)
UNION ALL
SELECT 'orders', order_id, 'missing_status', 'flagged', NULL FROM tmp_orders WHERE order_status IS NULL
UNION ALL
SELECT 'orders', order_id, 'missing_channel', 'flagged', NULL FROM tmp_orders WHERE channel IS NULL
UNION ALL
SELECT 'orders', order_id, 'date_out_of_case_period', 'flagged', order_date::TEXT
FROM tmp_orders WHERE order_date NOT BETWEEN DATE '2023-01-01' AND DATE '2026-06-30'
UNION ALL
SELECT 'orders', order_id, 'negative_order_total', 'flagged', order_total::TEXT
FROM tmp_orders WHERE order_total < 0;

DROP TABLE IF EXISTS tmp_spike_days;
CREATE TEMP TABLE tmp_spike_days AS
WITH daily AS (
    SELECT order_date, count(*) AS n FROM tmp_orders GROUP BY order_date
)
SELECT order_date, n
FROM daily
WHERE n > 10 * (SELECT percentile_cont(0.5) WITHIN GROUP (ORDER BY n) FROM daily);

INSERT INTO core.dq_issues (entity, record_id, issue_code, action, detail)
SELECT 'orders', o.order_id, 'order_date_default_value', 'flagged',
       o.order_date::TEXT || ' (' || d.n || ' pedidos ese día)'
FROM tmp_orders o
JOIN tmp_spike_days d USING (order_date);

INSERT INTO core.orders
SELECT o.order_id,
       CASE WHEN EXISTS (SELECT 1 FROM core.customers c WHERE c.customer_id = o.customer_id) THEN o.customer_id END,
       o.order_date, o.order_status, o.channel,
       CASE WHEN EXISTS (SELECT 1 FROM core.geography g WHERE g.geo_id = o.geo_id) THEN o.geo_id END,
       o.discount_pct, o.shipping_fee, o.order_total,
       o.order_date BETWEEN DATE '2023-01-01' AND DATE '2026-06-30',
       NOT EXISTS (SELECT 1 FROM tmp_spike_days d WHERE d.order_date = o.order_date)
FROM tmp_orders o;

-- ============================================================================
-- 7. ORDER_ITEMS
--   R4: product_id vacío o inexistente (PRD-88xxxx) -> NULL.
--   R5: quantity válida solo entre 1 y 100 (aparecen -3, -1, 0 y 2500).
--   R5: unit_price válido si > 0 y, cuando conocemos el producto, entre 0,5x
--       y 1,5x su list_price. Fuera de ese rango hay precios x0,1 y x10-x1000
--       (errores de escala). Para productos desconocidos, o cuyo par
--       coste/precio de lista no es fiable (ver 4), no hay precio de
--       referencia: se acepta > 0 y <= 1.000 EUR (umbral conservador; esas
--       líneas no entran en análisis por categoría porque no tienen producto).
--   R6: line_total_clean = round(qty * price * (1 - dto), 2) si ambos válidos.
--       Si no, NULL e is_valid_line = FALSE: la línea existe pero no se usa
--       para importes.
-- ============================================================================
DROP TABLE IF EXISTS tmp_items;
CREATE TEMP TABLE tmp_items AS
SELECT trim(i.order_item_id)                      AS order_item_id,
       trim(i.order_id)                           AS order_id,
       NULLIF(trim(i.product_id), '')             AS product_id_raw,
       p.product_id                               AS product_id,
       CASE WHEN p.unit_cost IS NOT NULL THEN p.list_price END AS list_price,
       NULLIF(trim(i.quantity), '')::INTEGER                  AS quantity_raw,
       NULLIF(trim(i.unit_price), '')::NUMERIC(12,2)          AS unit_price_raw,
       NULLIF(trim(i.line_discount_pct), '')::NUMERIC(5,4)    AS line_discount_pct,
       NULLIF(trim(i.line_total), '')::NUMERIC(12,2)          AS line_total_reported
FROM staging.order_items i
LEFT JOIN core.products p ON p.product_id = trim(i.product_id);

ALTER TABLE tmp_items ADD COLUMN quantity INTEGER;
ALTER TABLE tmp_items ADD COLUMN unit_price NUMERIC(12,2);

UPDATE tmp_items
SET quantity   = CASE WHEN quantity_raw BETWEEN 1 AND 100 THEN quantity_raw END,
    unit_price = CASE
                   WHEN unit_price_raw <= 0 THEN NULL
                   WHEN list_price IS NOT NULL
                        AND unit_price_raw BETWEEN 0.5 * list_price AND 1.5 * list_price THEN unit_price_raw
                   WHEN list_price IS NULL AND unit_price_raw <= 1000 THEN unit_price_raw
                 END;

INSERT INTO core.dq_issues (entity, record_id, issue_code, action, detail)
SELECT 'order_items', order_item_id, 'missing_product_id', 'flagged', NULL
FROM tmp_items WHERE product_id_raw IS NULL
UNION ALL
SELECT 'order_items', order_item_id, 'unknown_product_id', 'set_null', product_id_raw
FROM tmp_items WHERE product_id_raw IS NOT NULL AND product_id IS NULL
UNION ALL
SELECT 'order_items', order_item_id, 'invalid_quantity', 'set_null', quantity_raw::TEXT
FROM tmp_items WHERE quantity IS NULL
UNION ALL
SELECT 'order_items', order_item_id, 'implausible_unit_price', 'set_null',
       unit_price_raw::TEXT || ' vs lista ' || coalesce(list_price::TEXT, 'desconocida')
FROM tmp_items WHERE unit_price IS NULL
UNION ALL
SELECT 'order_items', order_item_id, 'line_total_mismatch', 'derived',
       line_total_reported::TEXT || ' vs ' || round(quantity * unit_price * (1 - line_discount_pct), 2)::TEXT
FROM tmp_items
WHERE quantity IS NOT NULL AND unit_price IS NOT NULL
  AND abs(line_total_reported - round(quantity * unit_price * (1 - line_discount_pct), 2)) > 0.05;

INSERT INTO core.order_items
SELECT order_item_id, order_id, product_id, quantity, unit_price, line_discount_pct,
       line_total_reported,
       round(quantity * unit_price * (1 - line_discount_pct), 2),
       quantity IS NOT NULL AND unit_price IS NOT NULL
FROM tmp_items;

-- ============================================================================
-- 8. PAYMENTS
--   R1: método vacío -> NULL.
--   R5: importe negativo -> NULL (los importes 0 en pagos fallidos son
--       coherentes y se conservan).
--   Pago anterior al pedido: se conserva y se marca (no sabemos qué fecha
--   está mal).
-- ============================================================================
INSERT INTO core.dq_issues (entity, record_id, issue_code, action, detail)
SELECT 'payments', trim(payment_id), 'negative_amount', 'set_null', amount
FROM staging.payments WHERE NULLIF(trim(amount), '')::NUMERIC < 0
UNION ALL
SELECT 'payments', trim(payment_id), 'missing_amount', 'flagged', payment_status
FROM staging.payments WHERE NULLIF(trim(amount), '') IS NULL
UNION ALL
SELECT 'payments', trim(payment_id), 'missing_payment_method', 'flagged', NULL
FROM staging.payments WHERE NULLIF(trim(payment_method), '') IS NULL
UNION ALL
SELECT 'payments', trim(p.payment_id), 'payment_before_order', 'flagged', p.payment_date || ' < ' || o.order_date
FROM staging.payments p
JOIN core.orders o ON o.order_id = trim(p.order_id)
WHERE NULLIF(trim(p.payment_date), '')::DATE < o.order_date;

INSERT INTO core.payments
SELECT trim(payment_id),
       trim(order_id),
       NULLIF(trim(payment_date), '')::DATE,
       NULLIF(lower(trim(payment_method)), ''),
       lower(trim(payment_status)),
       CASE WHEN NULLIF(trim(amount), '')::NUMERIC >= 0 THEN NULLIF(trim(amount), '')::NUMERIC(12,2) END,
       upper(trim(currency))
FROM staging.payments;

-- ============================================================================
-- 9. SHIPMENTS  (procede de shipments.xlsx)
--   R1: transportista vacío -> NULL.
--   R5: delivery_days = entregado - expedido solo si está entre 0 y 30 días.
--       Aparecen plazos negativos (entrega antes de expedir) y valores fijos
--       de 90, 140 y 220 días que no son creíbles para paquetería.
-- ============================================================================
INSERT INTO core.dq_issues (entity, record_id, issue_code, action, detail)
SELECT 'shipments', trim(shipment_id), 'missing_carrier', 'flagged', NULL
FROM staging.shipments WHERE NULLIF(trim(carrier), '') IS NULL
UNION ALL
SELECT 'shipments', trim(shipment_id), 'delivered_before_shipped', 'set_null', shipped_date || ' / ' || delivered_date
FROM staging.shipments WHERE NULLIF(trim(delivered_date), '')::DATE < NULLIF(trim(shipped_date), '')::DATE
UNION ALL
SELECT 'shipments', trim(shipment_id), 'implausible_delivery_time', 'set_null',
       (NULLIF(trim(delivered_date), '')::DATE - NULLIF(trim(shipped_date), '')::DATE)::TEXT || ' días'
FROM staging.shipments WHERE NULLIF(trim(delivered_date), '')::DATE - NULLIF(trim(shipped_date), '')::DATE > 30
UNION ALL
SELECT 'shipments', trim(s.shipment_id), 'shipped_before_order', 'flagged', s.shipped_date || ' < ' || o.order_date
FROM staging.shipments s
JOIN core.orders o ON o.order_id = trim(s.order_id)
WHERE NULLIF(trim(s.shipped_date), '')::DATE < o.order_date;

INSERT INTO core.shipments
SELECT trim(shipment_id),
       trim(order_id),
       NULLIF(trim(shipped_date), '')::DATE,
       NULLIF(trim(delivered_date), '')::DATE,
       NULLIF(lower(trim(carrier)), ''),
       lower(trim(shipment_status)),
       NULLIF(trim(tracking_code), ''),
       CASE WHEN NULLIF(trim(delivered_date), '')::DATE - NULLIF(trim(shipped_date), '')::DATE BETWEEN 0 AND 30
            THEN NULLIF(trim(delivered_date), '')::DATE - NULLIF(trim(shipped_date), '')::DATE END
FROM staging.shipments;

-- ============================================================================
-- 10. RETURNS
--   R4/R6: 403 devoluciones apuntan a un order_id inexistente (ORD-88xxxxxx).
--       390 de ellas tienen una línea válida: el pedido se deriva de la
--       línea devuelta (la línea es el dato más granular). Las 13 que no
--       tienen ni pedido ni línea válidos se excluyen.
--   R5: refund negativo -> NULL. Refund mayor que la línea: se marca.
--   R1: motivo vacío -> NULL.
-- ============================================================================
DROP TABLE IF EXISTS tmp_returns;
CREATE TEMP TABLE tmp_returns AS
SELECT trim(r.return_id)                       AS return_id,
       trim(r.order_id)                        AS order_id_raw,
       i.order_item_id                         AS order_item_id,
       coalesce(i.order_id, o.order_id)        AS order_id,
       NULLIF(trim(r.return_date), '')::DATE               AS return_date,
       NULLIF(lower(trim(r.return_reason)), '') AS return_reason,
       lower(trim(r.return_status))            AS return_status,
       NULLIF(trim(r.refund_amount), '')::NUMERIC(12,2)    AS refund_raw,
       i.line_total_reported                   AS line_total
FROM staging.returns r
LEFT JOIN core.order_items i ON i.order_item_id = NULLIF(trim(r.order_item_id), '')
LEFT JOIN core.orders o      ON o.order_id = trim(r.order_id);

INSERT INTO core.dq_issues (entity, record_id, issue_code, action, detail)
SELECT 'returns', return_id, 'unresolvable_order', 'excluded', order_id_raw
FROM tmp_returns WHERE order_id IS NULL
UNION ALL
SELECT 'returns', return_id, 'order_id_derived_from_item', 'derived', order_id_raw || ' -> ' || order_id
FROM tmp_returns WHERE order_id IS NOT NULL AND order_id <> order_id_raw
UNION ALL
SELECT 'returns', return_id, 'missing_order_item_id', 'flagged', NULL
FROM tmp_returns WHERE order_item_id IS NULL AND order_id IS NOT NULL
UNION ALL
SELECT 'returns', return_id, 'negative_refund', 'set_null', refund_raw::TEXT
FROM tmp_returns WHERE refund_raw < 0 AND order_id IS NOT NULL
UNION ALL
SELECT 'returns', return_id, 'refund_above_line_total', 'flagged', refund_raw || ' > ' || line_total
FROM tmp_returns WHERE refund_raw > line_total + 0.01 AND order_id IS NOT NULL
UNION ALL
SELECT 'returns', return_id, 'missing_return_reason', 'flagged', NULL
FROM tmp_returns WHERE return_reason IS NULL AND order_id IS NOT NULL;

INSERT INTO core.returns
SELECT return_id, order_id, order_item_id, return_date, return_reason, return_status,
       CASE WHEN refund_raw >= 0 THEN refund_raw END
FROM tmp_returns
WHERE order_id IS NOT NULL;

DROP TABLE IF EXISTS tmp_products;
DROP TABLE IF EXISTS tmp_customers;
DROP TABLE IF EXISTS tmp_orders;
DROP TABLE IF EXISTS tmp_items;
DROP TABLE IF EXISTS tmp_returns;
DROP TABLE IF EXISTS tmp_spike_days;

ANALYZE core.orders;
ANALYZE core.order_items;
ANALYZE core.payments;
ANALYZE core.shipments;
ANALYZE core.returns;
