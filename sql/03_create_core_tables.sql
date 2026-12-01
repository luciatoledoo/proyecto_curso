-- =============================================================================
-- 03_create_core_tables.sql
-- Objetivo:
--   Crear las entidades tipadas del modelo core: una tabla por entidad de
--   negocio, con tipos reales (DATE, NUMERIC, BOOLEAN), clave primaria,
--   NOT NULL y CHECK de dominio. Además, core.dq_issues: registro de todas
--   las incidencias de calidad detectadas al transformar.
-- Dependencias:
--   01_create_schemas.sql
-- Entradas:
--   Ninguna (solo DDL). Los datos se cargan en 05.
-- Salidas:
--   core.geography, customers, suppliers, categories, products, orders,
--   order_items, payments, shipments, returns, dq_issues (vacías).
-- Estado de la plantilla:
--   Sin TODO pendientes: script completado por el equipo.
-- Autoría / equipo:
--   Equipo XX · Javier Mora, Álvaro Cabello, Meysem, Mohammed Ghaith,
--   [integrante 5], [integrante 6]
-- Cómo ejecutarlo:
--   Query Tool de pgAdmin, después de 00 y 01. Sin metacomandos de psql.
--
-- Criterios de diseño:
--   * Importes en NUMERIC (no FLOAT) para evitar errores de redondeo en EUR.
--   * Las columnas que el origen trae sucias son NULLABLE en core: cuando un
--     valor no es creíble se guarda NULL y la incidencia queda en dq_issues,
--     en vez de borrar la fila entera (no perdemos el resto de la información).
--   * Los CHECK validan SOLO lo que 05 garantiza; así la base rechaza cualquier
--     fila que nuestras reglas de limpieza no hayan tratado.
--   * Las claves foráneas, UNIQUE e índices se añaden en 04.
-- =============================================================================

CREATE TABLE IF NOT EXISTS core.geography (
    geo_id        VARCHAR(12)  PRIMARY KEY,
    country_code  CHAR(2)      NOT NULL CHECK (country_code = upper(country_code)),
    country_name  VARCHAR(60)  NOT NULL,
    region_code   VARCHAR(10)  NOT NULL,
    region_name   VARCHAR(80)  NOT NULL,
    city_name     VARCHAR(80),
    postal_code   VARCHAR(12),
    is_island     BOOLEAN      NOT NULL
);

CREATE TABLE IF NOT EXISTS core.customers (
    customer_id        VARCHAR(16)  PRIMARY KEY,
    first_name         VARCHAR(60)  NOT NULL,
    last_name          VARCHAR(60)  NOT NULL,
    email              VARCHAR(120),
    phone              VARCHAR(30),
    customer_segment   VARCHAR(12)  NOT NULL
        CHECK (customer_segment IN ('premium', 'standard', 'occasional')),
    registration_date  DATE         NOT NULL,
    geo_id             VARCHAR(12),
    is_active          BOOLEAN      NOT NULL,
    preferred_channel  VARCHAR(12)
        CHECK (preferred_channel IN ('web', 'mobile_app', 'marketplace'))
);

CREATE TABLE IF NOT EXISTS core.suppliers (
    supplier_id        VARCHAR(12)  PRIMARY KEY,
    supplier_name      VARCHAR(120),
    country_code       CHAR(2),
    contact_email      VARCHAR(120),
    lead_time_days     INTEGER      CHECK (lead_time_days >= 0),
    reliability_score  NUMERIC(4,3) CHECK (reliability_score BETWEEN 0 AND 1),
    is_active          BOOLEAN,
    is_stub            BOOLEAN      NOT NULL DEFAULT FALSE
);
COMMENT ON COLUMN core.suppliers.is_stub IS
    'TRUE si el proveedor solo se conoce por products.supplier_id (sin ficha en suppliers.xlsx).';

CREATE TABLE IF NOT EXISTS core.categories (
    category_id         VARCHAR(8)   PRIMARY KEY,
    category_name       VARCHAR(40)  NOT NULL,
    parent_category_id  VARCHAR(8),
    target_margin_pct   NUMERIC(5,4) NOT NULL CHECK (target_margin_pct BETWEEN 0 AND 1)
);

CREATE TABLE IF NOT EXISTS core.products (
    product_id    VARCHAR(16)   PRIMARY KEY,
    product_name  VARCHAR(120),
    sku           VARCHAR(24)   NOT NULL,
    category_id   VARCHAR(8),
    supplier_id   VARCHAR(12),
    unit_cost     NUMERIC(12,2) CHECK (unit_cost >= 0),
    list_price    NUMERIC(12,2) NOT NULL CHECK (list_price > 0),
    is_active     BOOLEAN       NOT NULL,
    created_date  DATE          NOT NULL
);

CREATE TABLE IF NOT EXISTS core.orders (
    order_id              VARCHAR(16)   PRIMARY KEY,
    customer_id           VARCHAR(16),
    order_date            DATE          NOT NULL,
    order_status          VARCHAR(12)
        CHECK (order_status IN ('pending', 'paid', 'shipped', 'delivered', 'cancelled', 'returned')),
    channel               VARCHAR(12)
        CHECK (channel IN ('web', 'mobile_app', 'marketplace')),
    geo_id                VARCHAR(12),
    discount_pct          NUMERIC(5,4)  NOT NULL CHECK (discount_pct BETWEEN 0 AND 1),
    shipping_fee          NUMERIC(10,2) NOT NULL CHECK (shipping_fee >= 0),
    order_total_reported  NUMERIC(12,2) NOT NULL,
    is_in_case_period     BOOLEAN       NOT NULL,
    is_date_reliable      BOOLEAN       NOT NULL
);
COMMENT ON COLUMN core.orders.order_total_reported IS
    'Total tal cual llega del origen (puede ser negativo o incoherente). Para análisis usar las líneas limpias.';
COMMENT ON COLUMN core.orders.is_in_case_period IS
    'TRUE si order_date está dentro del periodo del caso (2023-01-01 a 2026-06-30).';
COMMENT ON COLUMN core.orders.is_date_reliable IS
    'FALSE si order_date cae en un día con un volumen anómalo (más de 10 veces la mediana diaria): fecha por defecto, no real.';

CREATE TABLE IF NOT EXISTS core.order_items (
    order_item_id        VARCHAR(16)   PRIMARY KEY,
    order_id             VARCHAR(16)   NOT NULL,
    product_id           VARCHAR(16),
    quantity             INTEGER       CHECK (quantity BETWEEN 1 AND 100),
    unit_price           NUMERIC(12,2) CHECK (unit_price > 0),
    line_discount_pct    NUMERIC(5,4)  NOT NULL CHECK (line_discount_pct BETWEEN 0 AND 1),
    line_total_reported  NUMERIC(12,2) NOT NULL,
    line_total_clean     NUMERIC(12,2) CHECK (line_total_clean >= 0),
    is_valid_line        BOOLEAN       NOT NULL,
    CHECK (is_valid_line = (line_total_clean IS NOT NULL))
);
COMMENT ON COLUMN core.order_items.line_total_clean IS
    'quantity * unit_price * (1 - line_discount_pct) recalculado; NULL si cantidad o precio no son creíbles.';

CREATE TABLE IF NOT EXISTS core.payments (
    payment_id      VARCHAR(16)   PRIMARY KEY,
    order_id        VARCHAR(16)   NOT NULL,
    payment_date    DATE          NOT NULL,
    payment_method  VARCHAR(10)
        CHECK (payment_method IN ('card', 'paypal', 'transfer', 'bizum')),
    payment_status  VARCHAR(10)   NOT NULL
        CHECK (payment_status IN ('pending', 'completed', 'failed', 'refunded')),
    amount          NUMERIC(12,2) CHECK (amount >= 0),
    currency        CHAR(3)       NOT NULL
);

CREATE TABLE IF NOT EXISTS core.shipments (
    shipment_id      VARCHAR(16)  PRIMARY KEY,
    order_id         VARCHAR(16)  NOT NULL,
    shipped_date     DATE,
    delivered_date   DATE,
    carrier          VARCHAR(12)
        CHECK (carrier IN ('rapidex', 'correosnube', 'lentolog')),
    shipment_status  VARCHAR(20)  NOT NULL
        CHECK (shipment_status IN ('pending', 'in_transit', 'delivered', 'delayed', 'returned_to_sender')),
    tracking_code    VARCHAR(20),
    delivery_days    INTEGER      CHECK (delivery_days BETWEEN 0 AND 30)
);
COMMENT ON COLUMN core.shipments.delivery_days IS
    'delivered_date - shipped_date solo si está entre 0 y 30 días; NULL si falta una fecha o no es creíble.';

CREATE TABLE IF NOT EXISTS core.returns (
    return_id      VARCHAR(16)   PRIMARY KEY,
    order_id       VARCHAR(16)   NOT NULL,
    order_item_id  VARCHAR(16),
    return_date    DATE          NOT NULL,
    return_reason  VARCHAR(20)
        CHECK (return_reason IN ('size', 'damaged', 'delayed', 'not_as_described', 'other')),
    return_status  VARCHAR(10)   NOT NULL
        CHECK (return_status IN ('requested', 'approved', 'rejected', 'refunded')),
    refund_amount  NUMERIC(12,2) CHECK (refund_amount >= 0)
);

CREATE TABLE IF NOT EXISTS core.dq_issues (
    issue_id    BIGSERIAL     PRIMARY KEY,
    entity      VARCHAR(20)   NOT NULL,
    record_id   VARCHAR(20),
    issue_code  VARCHAR(40)   NOT NULL,
    action      VARCHAR(20)   NOT NULL
        CHECK (action IN ('excluded', 'set_null', 'derived', 'flagged', 'normalized', 'deduplicated', 'stub_created')),
    detail      TEXT
);
COMMENT ON TABLE core.dq_issues IS
    'Bitácora de calidad: una fila por registro e incidencia detectada en 05. Permite medir el impacto de cada regla.';
