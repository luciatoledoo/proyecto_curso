-- =============================================================================
-- 08_eda_insights.sql
-- Objetivo:
--   Consultas reproducibles de los 8 insights de negocio del informe. Cada
--   bloque lleva su identificador (I1 ... I8), la pregunta de negocio y la
--   cautela de calidad. La interpretación completa está en el informe.
-- Dependencias:
--   06_views.sql (capa analytics) y 07 (controles que justifican las cautelas).
-- Entradas:
--   analytics.v_sales_lines, v_orders_summary, v_category_performance,
--   v_customer_segments, v_carrier_performance, v_payment_methods,
--   v_returns_by_category_reason; core.*.
-- Salidas:
--   Una tabla resumen por insight (pocas filas). Sin escrituras.
-- Estado de la plantilla:
--   Sin TODO pendientes: script completado por el equipo.
-- Autoría / equipo:
--   Equipo XX · Javier Mora, Álvaro Cabello, Meysem, Mohammed Ghaith,
--   [integrante 5], [integrante 6]
-- Cómo ejecutarlo:
--   pgAdmin: seleccionar el bloque del insight y ejecutar (F5).
--
-- Convenciones comunes (definidas en 06):
--   venta reconocida = pedidos paid/shipped/delivered/returned del periodo
--   2023-01-01 a 2026-06-30; solo líneas válidas; ingreso neto tras
--   descuento de línea y de pedido; margen = ingreso neto - coste.
--   Los porcentajes se expresan en tanto por uno (0,25 = 25 por ciento).
-- =============================================================================

-- -----------------------------------------------------------------------------
-- I1 · ¿Dónde se concentra la venta y qué categorías no llegan a su margen
--      objetivo?
-- Cautela: 2,6 por ciento del ingreso es de productos sin categoría; 14
--   productos sin coste fiable no aportan margen (ver 05, bloque 4).
-- -----------------------------------------------------------------------------
SELECT category_name,
       net_revenue,
       revenue_share,
       margin_pct,
       target_margin_pct,
       round(margin_pct - target_margin_pct, 4) AS gap_vs_target
FROM analytics.v_category_performance
ORDER BY net_revenue DESC;

-- -----------------------------------------------------------------------------
-- I2 · ¿Los descuentos de pedido compran volumen o solo erosionan margen?
-- Cautela: el descuento de pedido se aplica sobre la suma de líneas (así
--   cuadran casi 97 de cada 100 totales del origen); no tenemos el motivo
--   del descuento (campaña, cupón, negociación).
-- -----------------------------------------------------------------------------
WITH orders_disc AS (
    SELECT order_id,
           max(order_discount_pct)  AS discount_pct,
           sum(quantity)            AS units,
           sum(net_revenue)         AS net_revenue,
           sum(gross_margin)        AS gross_margin,
           sum(net_revenue) FILTER (WHERE gross_margin IS NOT NULL) AS revenue_with_cost
    FROM analytics.v_sales_lines
    GROUP BY order_id
)
SELECT CASE
         WHEN discount_pct = 0     THEN '1. sin descuento'
         WHEN discount_pct <= 0.05 THEN '2. hasta 5'
         WHEN discount_pct <= 0.10 THEN '3. 5 a 10'
         WHEN discount_pct <= 0.20 THEN '4. 10 a 20'
         ELSE '5. más de 20'
       END                                                  AS tramo_descuento_pct,
       count(*)                                             AS orders,
       round(avg(units), 2)                                 AS units_per_order,
       round(avg(net_revenue), 2)                           AS avg_order_value,
       sum(net_revenue)                                     AS net_revenue,
       round(sum(gross_margin) / nullif(sum(revenue_with_cost), 0), 4) AS margin_pct
FROM orders_disc
GROUP BY 1
ORDER BY 1;

-- -----------------------------------------------------------------------------
-- I3 · ¿Qué peso tienen los clientes premium frente a su número?
-- Cautela: se excluyen pedidos sin cliente válido (cliente vacío o
--   inexistente, 1,1 por ciento de los pedidos). La fecha de alta no es
--   fiable (en 7.575 clientes es posterior a su primer pedido), por eso no
--   analizamos antigüedad.
-- -----------------------------------------------------------------------------
SELECT customer_segment,
       customers,
       round(customers::NUMERIC / sum(customers) OVER (), 4) AS customer_share,
       net_revenue,
       revenue_share,
       orders_per_customer,
       avg_order_value,
       revenue_per_customer,
       margin_pct
FROM analytics.v_customer_segments
ORDER BY revenue_per_customer DESC;

-- -----------------------------------------------------------------------------
-- I4 · ¿Qué transportista genera fricción logística y devoluciones?
-- Cautela: delivery_days solo incluye plazos creíbles (0-30 días); se
--   excluyen 7.286 envíos con plazos negativos o con 90/140/220 días.
-- -----------------------------------------------------------------------------
SELECT carrier,
       shipments,
       round(shipments::NUMERIC / sum(shipments) OVER (), 4) AS volume_share,
       avg_delivery_days,
       p90_delivery_days,
       delayed_rate,
       returns_reason_delayed,
       delayed_returns_per_shipment
FROM analytics.v_carrier_performance
ORDER BY avg_delivery_days DESC;

-- -----------------------------------------------------------------------------
-- I5 · ¿Qué método de pago concentra los fallos de cobro?
-- Cautela: 2.346 pagos sin método (sin_metodo) muestran también alta tasa de
--   fallo; podría ser un problema de registro en el mismo sistema.
-- -----------------------------------------------------------------------------
SELECT payment_method,
       sum(payments)                                                AS payments,
       round(sum(failed_rate * payments) / nullif(sum(payments), 0), 4)        AS failed_rate,
       round(sum(pending_rate * payments) / nullif(sum(payments), 0), 4)       AS pending_rate,
       round(sum((failed_rate + pending_rate) * payments) / nullif(sum(payments), 0), 4) AS not_collected_rate
FROM analytics.v_payment_methods
GROUP BY payment_method
ORDER BY failed_rate DESC;

-- I5b · Comprobación: la tasa de fallo de la transferencia es igual en todos
--       los canales (el problema es el método, no el canal).
SELECT channel, payments, failed_rate, pending_rate
FROM analytics.v_payment_methods
WHERE payment_method = 'transfer'
ORDER BY channel;

-- -----------------------------------------------------------------------------
-- I6 · ¿Qué categoría devuelve más y por qué motivo?
-- Cautela: 203 devoluciones sin línea no se pueden asignar a categoría;
--   178 sin motivo declarado.
-- -----------------------------------------------------------------------------
WITH by_cat AS (
    SELECT category_name,
           sum(returns)                                          AS returns,
           sum(returns) FILTER (WHERE return_reason = 'size')    AS returns_size,
           sum(refund_amount)                                    AS refund_amount
    FROM analytics.v_returns_by_category_reason
    GROUP BY category_name
)
SELECT b.category_name,
       c.return_rate_lines,
       b.returns,
       round(b.returns_size::NUMERIC / nullif(b.returns, 0), 4)  AS share_reason_size,
       b.refund_amount
FROM by_cat b
JOIN analytics.v_category_performance c USING (category_name)
ORDER BY c.return_rate_lines DESC
LIMIT 6;

-- -----------------------------------------------------------------------------
-- I7 · ¿Crece el negocio? ¿Cómo es la estacionalidad?
-- Cautela PRINCIPAL: 51.164 pedidos llevan la fecha por defecto 2026-06-30
--   (ver 05 y 07). Sin excluirlos, junio de 2026 multiplica por 8 un junio
--   normal y parecería un crecimiento espectacular. Aquí se excluyen
--   (is_date_reliable). 2026 solo tiene enero-junio: se compara el primer
--   semestre de cada año.
-- -----------------------------------------------------------------------------
SELECT extract(YEAR FROM order_month)::INT                AS year,
       count(DISTINCT order_id) FILTER (WHERE NOT is_date_reliable) AS orders_with_default_date,
       sum(net_revenue) FILTER (WHERE extract(MONTH FROM order_month) <= 6) AS revenue_h1,
       sum(net_revenue)                                   AS revenue_year,
       count(DISTINCT order_id)                           AS orders,
       round(sum(gross_margin) / nullif(sum(net_revenue) FILTER (WHERE gross_margin IS NOT NULL), 0), 4) AS margin_pct
FROM analytics.v_sales_lines
WHERE is_date_reliable OR extract(YEAR FROM order_month) = 2026
GROUP BY 1
ORDER BY 1;

-- I7a · Mismo cálculo solo con fechas fiables (la cifra que usamos).
SELECT extract(YEAR FROM order_month)::INT                AS year,
       sum(net_revenue) FILTER (WHERE extract(MONTH FROM order_month) <= 6) AS revenue_h1,
       sum(net_revenue)                                   AS revenue_year,
       count(DISTINCT order_id)                           AS orders
FROM analytics.v_sales_lines
WHERE is_date_reliable
GROUP BY 1
ORDER BY 1;

-- I7b · Índice estacional por mes (media 2023-2025; 1,00 = mes medio).
WITH m AS (
    SELECT extract(MONTH FROM order_month)::INT AS month, sum(net_revenue) / 3 AS avg_revenue
    FROM analytics.v_sales_lines
    WHERE order_month < DATE '2026-01-01' AND is_date_reliable
    GROUP BY 1
)
SELECT month,
       round(avg_revenue, 0)                              AS avg_monthly_revenue,
       round(avg_revenue / nullif(avg(avg_revenue) OVER (), 0), 2)   AS seasonal_index
FROM m
ORDER BY month;

-- -----------------------------------------------------------------------------
-- I8 · ¿Cuesta más servir a las islas? (plazo y gastos de envío)
-- Cautela: 2.442 pedidos con geografía desconocida quedan fuera de la
--   comparación (is_island NULL).
-- -----------------------------------------------------------------------------
SELECT CASE WHEN is_island THEN 'islas' ELSE 'península' END AS zona,
       carrier,
       count(*)                                    AS shipments,
       round(avg(delivery_days), 2)                AS avg_delivery_days,
       round(avg(shipping_fee), 2)                 AS avg_shipping_fee
FROM analytics.v_orders_summary
WHERE carrier IS NOT NULL AND is_island IS NOT NULL
GROUP BY 1, 2
ORDER BY 2, 1;
