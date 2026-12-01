-- =============================================================================
-- 07_quality_checks.sql
-- Objetivo:
--   Controles de calidad reproducibles en dos niveles:
--     A) Diagnóstico del ORIGEN (staging): cuántas filas violan el contrato
--        del diccionario. Son los números que justifican las reglas de 05.
--     B) Verificación del RESULTADO (core): post-condiciones que deben dar 0
--        si la transformación ha funcionado.
--     C) Incoherencias que NO se corrigen (se conservan y se declaran como
--        cautela en los insights).
--   Este script solo consulta: no modifica datos.
-- Dependencias:
--   05_transform_load.sql (y 06 para el resumen final).
-- Entradas:
--   staging.*, core.*, analytics.v_dq_summary.
-- Salidas:
--   Tablas de resultados (una consulta por control). Ninguna escritura.
-- Estado de la plantilla:
--   Sin TODO pendientes: script completado por el equipo.
-- Autoría / equipo:
--   Equipo XX · Javier Mora, Álvaro Cabello, Meysem, Mohammed Ghaith,
--   [integrante 5], [integrante 6]
-- Cómo ejecutarlo:
--   En pgAdmin, seleccionar un bloque y ejecutar (F5) para ver su resultado,
--   o el archivo entero (pgAdmin muestra la última consulta). El pipeline
--   Python lo ejecuta para comprobar que todas las consultas son válidas.
-- =============================================================================

-- =============================================================================
-- A. DIAGNÓSTICO DEL ORIGEN (staging)
-- =============================================================================

-- A1. Completitud: campos obligatorios vacíos según el diccionario.
SELECT 'customers.email'          AS campo, count(*) AS filas_vacias FROM staging.customers   WHERE NULLIF(trim(email), '') IS NULL
UNION ALL SELECT 'customers.preferred_channel', count(*) FROM staging.customers   WHERE NULLIF(trim(preferred_channel), '') IS NULL
UNION ALL SELECT 'products.product_name',       count(*) FROM staging.products    WHERE NULLIF(trim(product_name), '') IS NULL
UNION ALL SELECT 'products.category_id',        count(*) FROM staging.products    WHERE NULLIF(trim(category_id), '') IS NULL
UNION ALL SELECT 'orders.customer_id',          count(*) FROM staging.orders      WHERE NULLIF(trim(customer_id), '') IS NULL
UNION ALL SELECT 'orders.order_status',         count(*) FROM staging.orders      WHERE NULLIF(trim(order_status), '') IS NULL
UNION ALL SELECT 'orders.channel',              count(*) FROM staging.orders      WHERE NULLIF(trim(channel), '') IS NULL
UNION ALL SELECT 'order_items.product_id',      count(*) FROM staging.order_items WHERE NULLIF(trim(product_id), '') IS NULL
UNION ALL SELECT 'order_items.quantity',        count(*) FROM staging.order_items WHERE NULLIF(trim(quantity), '') IS NULL
UNION ALL SELECT 'payments.amount',             count(*) FROM staging.payments    WHERE NULLIF(trim(amount), '') IS NULL
UNION ALL SELECT 'payments.payment_method',     count(*) FROM staging.payments    WHERE NULLIF(trim(payment_method), '') IS NULL
UNION ALL SELECT 'shipments.carrier',           count(*) FROM staging.shipments   WHERE NULLIF(trim(carrier), '') IS NULL
UNION ALL SELECT 'returns.order_item_id',       count(*) FROM staging.returns     WHERE NULLIF(trim(order_item_id), '') IS NULL
UNION ALL SELECT 'returns.return_reason',       count(*) FROM staging.returns     WHERE NULLIF(trim(return_reason), '') IS NULL
UNION ALL SELECT 'geography.city_name',         count(*) FROM staging.geography   WHERE NULLIF(trim(city_name), '') IS NULL
UNION ALL SELECT 'suppliers.supplier_name',     count(*) FROM staging.suppliers   WHERE NULLIF(trim(supplier_name), '') IS NULL
ORDER BY filas_vacias DESC;

-- A2. Unicidad: identificadores y claves de negocio repetidos.
SELECT 'orders.order_id (filas repetidas)' AS control, count(*) - count(DISTINCT order_id) AS duplicados FROM staging.orders
UNION ALL SELECT 'customers.email', count(email) - count(DISTINCT lower(trim(email))) FROM staging.customers
UNION ALL SELECT 'products.sku',    count(sku) - count(DISTINCT upper(trim(sku)))       FROM staging.products
UNION ALL SELECT 'customers.customer_id', count(*) - count(DISTINCT customer_id) FROM staging.customers
UNION ALL SELECT 'order_items.order_item_id', count(*) - count(DISTINCT order_item_id) FROM staging.order_items
UNION ALL SELECT 'shipments.order_id', count(*) - count(DISTINCT order_id) FROM staging.shipments;

-- A3. Formato: variantes de un mismo valor de dominio (mayúsculas, espacios).
SELECT 'customers.customer_segment' AS campo, customer_segment AS valor_origen, count(*) AS filas
FROM staging.customers
WHERE customer_segment <> lower(trim(customer_segment))
GROUP BY customer_segment
UNION ALL
SELECT 'customers.preferred_channel', preferred_channel, count(*)
FROM staging.customers
WHERE preferred_channel <> lower(trim(preferred_channel))
GROUP BY preferred_channel
ORDER BY 1, 3 DESC;

-- A4. Integridad referencial: claves que no existen en la tabla padre.
SELECT 'orders.customer_id -> customers' AS relacion, count(*) AS huerfanos
FROM staging.orders o
WHERE NULLIF(trim(o.customer_id), '') IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM staging.customers c WHERE c.customer_id = o.customer_id)
UNION ALL
SELECT 'orders.geo_id -> geography', count(*)
FROM staging.orders o
WHERE NOT EXISTS (SELECT 1 FROM staging.geography g WHERE g.geo_id = o.geo_id)
UNION ALL
SELECT 'customers.geo_id -> geography', count(*)
FROM staging.customers c
WHERE NOT EXISTS (SELECT 1 FROM staging.geography g WHERE g.geo_id = c.geo_id)
UNION ALL
SELECT 'order_items.product_id -> products', count(*)
FROM staging.order_items i
WHERE NULLIF(trim(i.product_id), '') IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM staging.products p WHERE p.product_id = i.product_id)
UNION ALL
SELECT 'returns.order_id -> orders', count(*)
FROM staging.returns r
WHERE NOT EXISTS (SELECT 1 FROM staging.orders o WHERE o.order_id = r.order_id)
UNION ALL
SELECT 'products.supplier_id -> suppliers', count(*)
FROM staging.products p
WHERE NOT EXISTS (SELECT 1 FROM staging.suppliers s WHERE s.supplier_id = p.supplier_id);

-- A5. Validez de rangos en líneas de pedido.
SELECT 'quantity <= 0'                AS control, count(*) AS filas FROM staging.order_items WHERE NULLIF(trim(quantity), '')::INTEGER <= 0
UNION ALL SELECT 'quantity > 100',     count(*) FROM staging.order_items WHERE NULLIF(trim(quantity), '')::INTEGER > 100
UNION ALL SELECT 'unit_price <= 0',    count(*) FROM staging.order_items WHERE NULLIF(trim(unit_price), '')::NUMERIC <= 0
UNION ALL SELECT 'payments.amount < 0', count(*) FROM staging.payments   WHERE NULLIF(trim(amount), '')::NUMERIC < 0
UNION ALL SELECT 'orders.order_total < 0', count(*) FROM staging.orders  WHERE NULLIF(trim(order_total), '')::NUMERIC < 0
UNION ALL SELECT 'returns.refund_amount < 0', count(*) FROM staging.returns WHERE NULLIF(trim(refund_amount), '')::NUMERIC < 0
UNION ALL SELECT 'suppliers.lead_time_days fuera de 0-120', count(*) FROM staging.suppliers
          WHERE NULLIF(trim(lead_time_days), '')::INTEGER NOT BETWEEN 0 AND 120;

-- A6. Precio de venta frente a precio de lista (detecta errores de escala).
SELECT CASE
         WHEN i.unit_price::NUMERIC / p.list_price::NUMERIC < 0.5 THEN '1. menos de 0,5x lista'
         WHEN i.unit_price::NUMERIC / p.list_price::NUMERIC <= 1.5 THEN '2. entre 0,5x y 1,5x (normal)'
         WHEN i.unit_price::NUMERIC / p.list_price::NUMERIC <= 20 THEN '3. entre 1,5x y 20x'
         ELSE '4. más de 20x lista'
       END                AS tramo_precio_vs_lista,
       count(*)           AS lineas
FROM staging.order_items i
JOIN staging.products p ON p.product_id = i.product_id
WHERE NULLIF(trim(p.list_price), '')::NUMERIC > 0
GROUP BY 1
ORDER BY 1;

-- A7. Consistencia interna: line_total frente a cantidad x precio x (1 - dto).
SELECT count(*)                                                       AS lineas,
       count(*) FILTER (WHERE abs(line_total::NUMERIC
              - round(quantity::NUMERIC * unit_price::NUMERIC * (1 - line_discount_pct::NUMERIC), 2)) > 0.05) AS lineas_incoherentes
FROM staging.order_items
WHERE NULLIF(trim(quantity), '') IS NOT NULL;

-- A8. Consistencia temporal.
SELECT 'pedido fuera del periodo 2023-01 a 2026-06' AS control, count(*) AS filas
FROM staging.orders WHERE order_date::DATE NOT BETWEEN DATE '2023-01-01' AND DATE '2026-06-30'
UNION ALL
SELECT 'entrega anterior a expedición', count(*)
FROM staging.shipments WHERE NULLIF(delivered_date, '')::DATE < NULLIF(shipped_date, '')::DATE
UNION ALL
SELECT 'plazo de entrega > 30 días', count(*)
FROM staging.shipments WHERE NULLIF(delivered_date, '')::DATE - NULLIF(shipped_date, '')::DATE > 30
UNION ALL
SELECT 'alta de cliente posterior a su primer pedido', count(*)
FROM staging.customers c
JOIN (SELECT customer_id, min(order_date::DATE) AS first_order
      FROM staging.orders GROUP BY customer_id) f ON f.customer_id = c.customer_id
WHERE c.registration_date::DATE > f.first_order
UNION ALL
SELECT 'día con volumen anómalo de pedidos (fecha por defecto)', count(*)
FROM staging.orders
WHERE order_date = '2026-06-30';

-- A8b. Pedidos por día alrededor del fin del periodo: el 2026-06-30 concentra
--      decenas de miles de pedidos y el 2026-06-29 ninguno (fecha de relleno).
SELECT order_date, count(*) AS pedidos
FROM staging.orders
WHERE order_date BETWEEN '2026-06-25' AND '2026-07-05'
GROUP BY order_date
ORDER BY order_date;

-- A9. Plazos de entrega extremos: distribución de los valores > 30 días.
SELECT NULLIF(delivered_date, '')::DATE - NULLIF(shipped_date, '')::DATE AS dias_entrega,
       count(*) AS envios
FROM staging.shipments
WHERE NULLIF(delivered_date, '')::DATE - NULLIF(shipped_date, '')::DATE > 30
GROUP BY 1
ORDER BY 1;

-- =============================================================================
-- B. VERIFICACIÓN DEL RESULTADO (core): todos los conteos deben ser 0
-- =============================================================================
SELECT 'clientes con email duplicado'         AS postcondicion,
       (SELECT count(*) FROM (SELECT email FROM core.customers WHERE email IS NOT NULL GROUP BY email HAVING count(*) > 1) x) AS debe_ser_0
UNION ALL SELECT 'pedidos duplicados',
       (SELECT count(*) - count(DISTINCT order_id) FROM core.orders)
UNION ALL SELECT 'líneas válidas sin importe limpio',
       (SELECT count(*) FROM core.order_items WHERE is_valid_line AND line_total_clean IS NULL)
UNION ALL SELECT 'líneas con cantidad fuera de 1-100',
       (SELECT count(*) FROM core.order_items WHERE quantity NOT BETWEEN 1 AND 100)
UNION ALL SELECT 'pagos con importe negativo',
       (SELECT count(*) FROM core.payments WHERE amount < 0)
UNION ALL SELECT 'envíos con plazo fuera de 0-30',
       (SELECT count(*) FROM core.shipments WHERE delivery_days NOT BETWEEN 0 AND 30)
UNION ALL SELECT 'devoluciones cuyo pedido no coincide con el de la línea',
       (SELECT count(*) FROM core.returns r JOIN core.order_items i USING (order_item_id) WHERE i.order_id <> r.order_id)
UNION ALL SELECT 'productos con coste incoherente con la lista',
       (SELECT count(*) FROM core.products WHERE unit_cost NOT BETWEEN 0.3 * list_price AND list_price);

-- B2. Conciliación de volúmenes staging -> core (qué se ha excluido y por qué).
SELECT 'customers' AS tabla, (SELECT count(*) FROM staging.customers) AS filas_staging, (SELECT count(*) FROM core.customers) AS filas_core,
       'clones por email excluidos' AS motivo_diferencia
UNION ALL SELECT 'products', (SELECT count(*) FROM staging.products), (SELECT count(*) FROM core.products), 'clones por SKU excluidos'
UNION ALL SELECT 'orders', (SELECT count(*) FROM staging.orders), (SELECT count(*) FROM core.orders), 'filas idénticas repetidas'
UNION ALL SELECT 'order_items', (SELECT count(*) FROM staging.order_items), (SELECT count(*) FROM core.order_items), 'sin exclusiones (líneas no válidas marcadas)'
UNION ALL SELECT 'payments', (SELECT count(*) FROM staging.payments), (SELECT count(*) FROM core.payments), 'sin exclusiones'
UNION ALL SELECT 'shipments', (SELECT count(*) FROM staging.shipments), (SELECT count(*) FROM core.shipments), 'sin exclusiones'
UNION ALL SELECT 'returns', (SELECT count(*) FROM staging.returns), (SELECT count(*) FROM core.returns), 'sin pedido ni línea resolubles';

-- B3. Peso de las líneas no válidas sobre el total de líneas.
SELECT count(*)                                              AS lineas_total,
       count(*) FILTER (WHERE NOT is_valid_line)             AS lineas_no_validas,
       round(100.0 * count(*) FILTER (WHERE NOT is_valid_line) / nullif(count(*), 0), 2) AS pct_no_validas
FROM core.order_items;

-- =============================================================================
-- C. INCOHERENCIAS CONSERVADAS (no se corrigen; se declaran como cautela)
-- =============================================================================

-- C1. Estado del pedido frente a estado del envío.
SELECT coalesce(o.order_status, 'sin_estado')     AS estado_pedido,
       coalesce(s.shipment_status, 'sin_envio')    AS estado_envio,
       count(*)                                    AS pedidos
FROM core.orders o
LEFT JOIN core.shipments s ON s.order_id = o.order_id
WHERE (o.order_status = 'cancelled' AND s.shipment_status IS NOT NULL)
   OR (o.order_status = 'delivered' AND coalesce(s.shipment_status, '') <> 'delivered')
   OR (o.order_status = 'paid' AND s.shipment_status = 'delivered')
GROUP BY 1, 2
ORDER BY 3 DESC;

-- C2. Importe pagado (completado) frente al total de pedido.
SELECT count(*)                                                                AS pagos_completados,
       count(*) FILTER (WHERE abs(p.amount - o.order_total_reported) > 0.05)   AS importe_distinto_al_total
FROM core.payments p
JOIN core.orders o ON o.order_id = p.order_id
WHERE p.payment_status = 'completed' AND p.amount IS NOT NULL;

-- =============================================================================
-- D. RESUMEN DE LA BITÁCORA DE CALIDAD (core.dq_issues)
-- =============================================================================
SELECT entity, issue_code, action, affected_records
FROM analytics.v_dq_summary
ORDER BY entity, affected_records DESC;
