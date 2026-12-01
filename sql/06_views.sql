-- =============================================================================
-- 06_views.sql
-- Objetivo:
--   Crear la capa analytics: vistas de detalle y agregadas sobre core, con las
--   definiciones de negocio ya resueltas (qué es venta, ingreso neto, margen),
--   para que insights (08) y el dashboard (entrega 2) usen la misma lógica.
-- Dependencias:
--   05_transform_load.sql (core poblado).
-- Entradas:
--   core.*
-- Salidas:
--   analytics.v_sales_lines, v_orders_summary, v_monthly_kpis,
--   v_category_performance, v_channel_performance, v_carrier_performance,
--   v_payment_methods, v_customer_segments, v_returns_by_category_reason,
--   v_dq_summary.
-- Estado de la plantilla:
--   Sin TODO pendientes: script completado por el equipo.
-- Autoría / equipo:
--   Equipo XX · Javier Mora, Álvaro Cabello, Meysem, Mohammed Ghaith,
--   [integrante 5], [integrante 6]
-- Cómo ejecutarlo:
--   Query Tool de pgAdmin, después de 05. Re-ejecutable (CREATE OR REPLACE).
--
-- Definiciones de negocio (comunes a todas las vistas):
--   * Venta reconocida: pedido con estado paid, shipped, delivered o returned
--     y fecha dentro del periodo del caso (is_in_case_period). Se excluyen
--     cancelados, pendientes y pedidos sin estado.
--     Los devueltos SÍ cuentan como venta; las devoluciones se miden aparte.
--   * Línea válida: is_valid_line (cantidad y precio creíbles, ver 05).
--   * Ingreso neto de línea = line_total_clean * (1 - descuento del pedido).
--     (El descuento de pedido se aplica sobre la suma de líneas: así cuadran
--     el 97 de cada 100 totales de pedido del origen.)
--   * Coste = quantity * unit_cost del producto.
--   * Margen bruto = ingreso neto - coste. Solo se calcula si hay coste.
--   * Los gastos de envío no se incluyen en ingreso de producto.
--   * Series temporales: solo pedidos con is_date_reliable (ver 05).
-- =============================================================================

-- -----------------------------------------------------------------------------
-- v_sales_lines · grano: una línea válida de un pedido de venta reconocida.
-- Base de todas las vistas de ventas y margen.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE VIEW analytics.v_sales_lines AS
SELECT i.order_item_id,
       o.order_id,
       o.order_date,
       date_trunc('month', o.order_date)::DATE                   AS order_month,
       o.is_date_reliable,
       o.order_status,
       o.channel,
       o.customer_id,
       c.customer_segment,
       g.country_code,
       g.region_name,
       g.is_island,
       i.product_id,
       p.category_id,
       cat.category_name,
       cat.target_margin_pct,
       p.supplier_id,
       i.quantity,
       i.unit_price,
       p.list_price,
       i.line_discount_pct,
       o.discount_pct                                            AS order_discount_pct,
       i.line_total_clean,
       round(i.line_total_clean * (1 - o.discount_pct), 2)       AS net_revenue,
       round(i.quantity * p.unit_cost, 2)                        AS cost,
       round(i.line_total_clean * (1 - o.discount_pct) - i.quantity * p.unit_cost, 2) AS gross_margin,
       (r.return_id IS NOT NULL)                                 AS is_returned
FROM core.order_items i
JOIN core.orders o          ON o.order_id = i.order_id
LEFT JOIN core.products p   ON p.product_id = i.product_id
LEFT JOIN core.categories cat ON cat.category_id = p.category_id
LEFT JOIN core.customers c  ON c.customer_id = o.customer_id
LEFT JOIN core.geography g  ON g.geo_id = o.geo_id
LEFT JOIN core.returns r    ON r.order_item_id = i.order_item_id
WHERE i.is_valid_line
  AND o.is_in_case_period
  AND o.order_status IN ('paid', 'shipped', 'delivered', 'returned');

COMMENT ON VIEW analytics.v_sales_lines IS
    'Líneas válidas de pedidos de venta reconocida con ingreso neto, coste y margen. Grano: línea.';

-- -----------------------------------------------------------------------------
-- v_orders_summary · grano: un pedido (todos los estados, periodo del caso).
-- Une pedido, pago, envío y devoluciones: base para logística y fricción.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE VIEW analytics.v_orders_summary AS
WITH lines AS (
    SELECT order_id,
           count(*)                                          AS n_lines,
           count(*) FILTER (WHERE is_valid_line)             AS n_valid_lines,
           sum(line_total_clean)                             AS lines_total_clean
    FROM core.order_items
    GROUP BY order_id
), rets AS (
    SELECT order_id, count(*) AS n_returns, sum(refund_amount) AS refund_total
    FROM core.returns
    GROUP BY order_id
), pays AS (
    SELECT DISTINCT ON (order_id) order_id, payment_method, payment_status, amount, payment_date
    FROM core.payments
    ORDER BY order_id, payment_date DESC
)
SELECT o.order_id,
       o.order_date,
       date_trunc('month', o.order_date)::DATE          AS order_month,
       o.is_date_reliable,
       o.order_status,
       o.channel,
       o.customer_id,
       c.customer_segment,
       g.region_name,
       g.is_island,
       o.discount_pct,
       o.shipping_fee,
       o.order_total_reported,
       l.n_lines,
       l.n_valid_lines,
       round(l.lines_total_clean * (1 - o.discount_pct), 2) AS net_revenue,
       p.payment_method,
       p.payment_status,
       p.amount                                         AS payment_amount,
       s.carrier,
       s.shipment_status,
       s.shipped_date,
       s.delivered_date,
       s.delivery_days,
       coalesce(rt.n_returns, 0)                        AS n_returns,
       coalesce(rt.refund_total, 0)                     AS refund_total
FROM core.orders o
LEFT JOIN lines l     ON l.order_id = o.order_id
LEFT JOIN rets rt     ON rt.order_id = o.order_id
LEFT JOIN pays p      ON p.order_id = o.order_id
LEFT JOIN core.shipments s  ON s.order_id = o.order_id
LEFT JOIN core.customers c  ON c.customer_id = o.customer_id
LEFT JOIN core.geography g  ON g.geo_id = o.geo_id
WHERE o.is_in_case_period;

COMMENT ON VIEW analytics.v_orders_summary IS
    'Un pedido por fila con pago, envío y devoluciones. Todos los estados. Grano: pedido.';

-- -----------------------------------------------------------------------------
-- v_monthly_kpis · grano: mes × canal. Evolución de venta, margen y ticket.
-- Excluye pedidos con fecha no fiable (fecha por defecto 2026-06-30, ver 05).
-- -----------------------------------------------------------------------------
CREATE OR REPLACE VIEW analytics.v_monthly_kpis AS
SELECT order_month,
       coalesce(channel, 'sin_canal')                     AS channel,
       count(DISTINCT order_id)                            AS orders,
       count(DISTINCT customer_id)                         AS customers,
       sum(quantity)                                       AS units,
       sum(net_revenue)                                    AS net_revenue,
       sum(gross_margin)                                   AS gross_margin,
       round(sum(gross_margin) / nullif(sum(net_revenue), 0), 4) AS margin_pct,
       round(sum(net_revenue) / nullif(count(DISTINCT order_id), 0), 2) AS avg_order_value
FROM analytics.v_sales_lines
WHERE is_date_reliable
GROUP BY order_month, coalesce(channel, 'sin_canal');

-- -----------------------------------------------------------------------------
-- v_category_performance · grano: categoría. Venta, margen real vs objetivo
-- y tasa de devolución por línea.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE VIEW analytics.v_category_performance AS
SELECT coalesce(category_name, 'sin_categoria')                 AS category_name,
       max(target_margin_pct)                                    AS target_margin_pct,
       count(*)                                                  AS lines,
       sum(quantity)                                             AS units,
       sum(net_revenue)                                          AS net_revenue,
       round(sum(net_revenue) / nullif(sum(sum(net_revenue)) OVER (), 0), 4) AS revenue_share,
       sum(gross_margin)                                         AS gross_margin,
       round(sum(gross_margin) / nullif(sum(net_revenue) FILTER (WHERE gross_margin IS NOT NULL), 0), 4) AS margin_pct,
       round(avg(is_returned::INT), 4)                           AS return_rate_lines
FROM analytics.v_sales_lines
GROUP BY coalesce(category_name, 'sin_categoria');

-- -----------------------------------------------------------------------------
-- v_channel_performance · grano: canal. Incluye cancelación (sobre todos los
-- pedidos del periodo) y ticket medio (sobre venta reconocida).
-- -----------------------------------------------------------------------------
CREATE OR REPLACE VIEW analytics.v_channel_performance AS
WITH all_orders AS (
    SELECT coalesce(channel, 'sin_canal') AS channel,
           count(*)                                                    AS orders_all,
           round(avg((order_status = 'cancelled')::INT), 4)            AS cancel_rate,
           round(avg((n_returns > 0)::INT) FILTER (WHERE order_status IN ('delivered', 'returned')), 4) AS order_return_rate
    FROM analytics.v_orders_summary
    GROUP BY 1
), sales AS (
    SELECT coalesce(channel, 'sin_canal') AS channel,
           count(DISTINCT order_id)                                    AS orders_sold,
           sum(net_revenue)                                            AS net_revenue,
           sum(gross_margin)                                           AS gross_margin,
           round(sum(gross_margin) / nullif(sum(net_revenue) FILTER (WHERE gross_margin IS NOT NULL), 0), 4) AS margin_pct,
           round(sum(net_revenue) / count(DISTINCT order_id), 2)       AS avg_order_value
    FROM analytics.v_sales_lines
    GROUP BY 1
)
SELECT a.channel, a.orders_all, s.orders_sold, s.net_revenue, s.gross_margin, s.margin_pct,
       s.avg_order_value, a.cancel_rate, a.order_return_rate
FROM all_orders a
LEFT JOIN sales s USING (channel);

-- -----------------------------------------------------------------------------
-- v_carrier_performance · grano: transportista. Plazo de entrega (solo plazos
-- creíbles), retrasos y devoluciones por motivo 'delayed'.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE VIEW analytics.v_carrier_performance AS
SELECT coalesce(s.carrier, 'sin_transportista')                        AS carrier,
       count(*)                                                         AS shipments,
       round(avg(s.delivery_days), 2)                                   AS avg_delivery_days,
       percentile_cont(0.9) WITHIN GROUP (ORDER BY s.delivery_days)     AS p90_delivery_days,
       round(avg((s.shipment_status = 'delayed')::INT), 4)              AS delayed_rate,
       round(avg((s.shipment_status = 'returned_to_sender')::INT), 4)   AS returned_to_sender_rate,
       count(DISTINCT r.return_id) FILTER (WHERE r.return_reason = 'delayed') AS returns_reason_delayed,
       round(count(DISTINCT r.return_id) FILTER (WHERE r.return_reason = 'delayed')::NUMERIC
             / count(DISTINCT s.shipment_id), 4)                        AS delayed_returns_per_shipment
FROM core.shipments s
JOIN core.orders o    ON o.order_id = s.order_id AND o.is_in_case_period
LEFT JOIN core.returns r ON r.order_id = s.order_id
GROUP BY coalesce(s.carrier, 'sin_transportista');

-- -----------------------------------------------------------------------------
-- v_payment_methods · grano: método de pago × canal. Fricción en el pago.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE VIEW analytics.v_payment_methods AS
SELECT coalesce(payment_method, 'sin_metodo')                 AS payment_method,
       coalesce(channel, 'sin_canal')                          AS channel,
       count(*)                                                AS payments,
       round(avg((payment_status = 'failed')::INT), 4)         AS failed_rate,
       round(avg((payment_status = 'pending')::INT), 4)        AS pending_rate,
       round(avg((payment_status = 'refunded')::INT), 4)       AS refunded_rate,
       sum(payment_amount) FILTER (WHERE payment_status = 'completed') AS completed_amount
FROM analytics.v_orders_summary
WHERE payment_status IS NOT NULL
GROUP BY 1, 2;

-- -----------------------------------------------------------------------------
-- v_customer_segments · grano: segmento. Valor y frecuencia por cliente.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE VIEW analytics.v_customer_segments AS
WITH per_customer AS (
    SELECT customer_id, customer_segment,
           count(DISTINCT order_id) AS orders,
           sum(net_revenue)         AS net_revenue,
           sum(gross_margin)        AS gross_margin
    FROM analytics.v_sales_lines
    WHERE customer_id IS NOT NULL
    GROUP BY customer_id, customer_segment
)
SELECT customer_segment,
       count(*)                                         AS customers,
       sum(orders)                                      AS orders,
       round(avg(orders), 2)                            AS orders_per_customer,
       round(sum(net_revenue) / count(*), 2)            AS revenue_per_customer,
       round(sum(net_revenue) / sum(orders), 2)         AS avg_order_value,
       sum(net_revenue)                                 AS net_revenue,
       round(sum(net_revenue) / nullif(sum(sum(net_revenue)) OVER (), 0), 4) AS revenue_share,
       round(sum(gross_margin) / nullif(sum(net_revenue), 0), 4)  AS margin_pct
FROM per_customer
GROUP BY customer_segment;

-- -----------------------------------------------------------------------------
-- v_returns_by_category_reason · grano: categoría × motivo de devolución.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE VIEW analytics.v_returns_by_category_reason AS
SELECT coalesce(cat.category_name, 'sin_categoria')  AS category_name,
       coalesce(r.return_reason, 'sin_motivo')        AS return_reason,
       count(*)                                       AS returns,
       count(*) FILTER (WHERE r.return_status = 'refunded') AS refunded_returns,
       sum(r.refund_amount)                           AS refund_amount
FROM core.returns r
JOIN core.orders o            ON o.order_id = r.order_id AND o.is_in_case_period
LEFT JOIN core.order_items i  ON i.order_item_id = r.order_item_id
LEFT JOIN core.products p     ON p.product_id = i.product_id
LEFT JOIN core.categories cat ON cat.category_id = p.category_id
GROUP BY 1, 2;

-- -----------------------------------------------------------------------------
-- v_dq_summary · grano: entidad × incidencia. Cuadro de mando de calidad.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE VIEW analytics.v_dq_summary AS
SELECT d.entity,
       d.issue_code,
       d.action,
       count(*)                 AS affected_records
FROM core.dq_issues d
GROUP BY d.entity, d.issue_code, d.action;
