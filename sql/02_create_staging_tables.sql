-- =============================================================================
-- 02_create_staging_tables.sql
-- Objetivo:
--   Definir una tabla staging por fichero fuente, con las MISMAS columnas y el
--   mismo orden que el fichero, todas de tipo TEXT. Así cualquier fila se
--   puede importar aunque traiga fechas mal formadas, números con coma,
--   espacios o mayúsculas. La validación ocurre después, en 05 y 07.
-- Dependencias:
--   01_create_schemas.sql
-- Entradas:
--   Contrato de columnas de data/raw/data_dictionary.xlsx.
-- Salidas:
--   staging.geography, customers, suppliers, categories, products, orders,
--   order_items, payments, shipments, returns (vacías hasta importar).
-- Estado de la plantilla:
--   Sin TODO pendientes: script completado por el equipo.
-- Autoría / equipo:
--   Equipo XX · Javier Mora, Álvaro Cabello, Meysem, Mohammed Ghaith,
--   [integrante 5], [integrante 6]
-- Cómo ejecutarlo:
--   Query Tool de pgAdmin, después de 01. Después, importad los ficheros:
--     a) python scripts/load_raw_data.py   (recomendado; lee también .xlsx)
--     b) pgAdmin > tabla > Import/Export Data (CSV, cabecera, UTF-8, coma).
--        Los .xlsx (suppliers, shipments) hay que guardarlos antes como CSV.
--   CREATE TABLE IF NOT EXISTS: relanzar este script no borra lo importado.
--   Sin claves, sin restricciones: staging debe aceptar el fichero tal cual.
-- =============================================================================

CREATE TABLE IF NOT EXISTS staging.geography (
    geo_id        TEXT,
    country_code  TEXT,
    country_name  TEXT,
    region_code   TEXT,
    region_name   TEXT,
    city_name     TEXT,
    postal_code   TEXT,
    is_island     TEXT
);

CREATE TABLE IF NOT EXISTS staging.customers (
    customer_id        TEXT,
    first_name         TEXT,
    last_name          TEXT,
    email              TEXT,
    phone              TEXT,
    customer_segment   TEXT,
    registration_date  TEXT,
    geo_id             TEXT,
    is_active          TEXT,
    preferred_channel  TEXT
);

CREATE TABLE IF NOT EXISTS staging.suppliers (
    supplier_id        TEXT,
    supplier_name      TEXT,
    country_code       TEXT,
    contact_email      TEXT,
    lead_time_days     TEXT,
    reliability_score  TEXT,
    is_active          TEXT
);

CREATE TABLE IF NOT EXISTS staging.categories (
    category_id         TEXT,
    category_name       TEXT,
    parent_category_id  TEXT,
    target_margin_pct   TEXT
);

CREATE TABLE IF NOT EXISTS staging.products (
    product_id    TEXT,
    product_name  TEXT,
    sku           TEXT,
    category_id   TEXT,
    supplier_id   TEXT,
    unit_cost     TEXT,
    list_price    TEXT,
    is_active     TEXT,
    created_date  TEXT
);

CREATE TABLE IF NOT EXISTS staging.orders (
    order_id      TEXT,
    customer_id   TEXT,
    order_date    TEXT,
    order_status  TEXT,
    channel       TEXT,
    geo_id        TEXT,
    discount_pct  TEXT,
    shipping_fee  TEXT,
    order_total   TEXT
);

CREATE TABLE IF NOT EXISTS staging.order_items (
    order_item_id      TEXT,
    order_id           TEXT,
    product_id         TEXT,
    quantity           TEXT,
    unit_price         TEXT,
    line_discount_pct  TEXT,
    line_total         TEXT
);

CREATE TABLE IF NOT EXISTS staging.payments (
    payment_id      TEXT,
    order_id        TEXT,
    payment_date    TEXT,
    payment_method  TEXT,
    payment_status  TEXT,
    amount          TEXT,
    currency        TEXT
);

CREATE TABLE IF NOT EXISTS staging.shipments (
    shipment_id      TEXT,
    order_id         TEXT,
    shipped_date     TEXT,
    delivered_date   TEXT,
    carrier          TEXT,
    shipment_status  TEXT,
    tracking_code    TEXT
);

CREATE TABLE IF NOT EXISTS staging.returns (
    return_id      TEXT,
    order_id       TEXT,
    order_item_id  TEXT,
    return_date    TEXT,
    return_reason  TEXT,
    return_status  TEXT,
    refund_amount  TEXT
);
