-- =============================================================================
-- 04_constraints_indexes.sql
-- Objetivo:
--   Añadir integridad referencial (FK), unicidad de claves de negocio (UNIQUE)
--   e índices sobre las columnas de unión y de filtro más usadas.
-- Dependencias:
--   03_create_core_tables.sql (tablas core creadas y VACÍAS).
-- Entradas:
--   Tablas core.
-- Salidas:
--   FK, UNIQUE e índices en core.
-- Estado de la plantilla:
--   Sin TODO pendientes: script completado por el equipo.
-- Autoría / equipo:
--   Equipo XX · Javier Mora, Álvaro Cabello, Meysem, Mohammed Ghaith,
--   [integrante 5], [integrante 6]
-- Cómo ejecutarlo:
--   Query Tool de pgAdmin, después de 03 y ANTES de 05.
--
-- Por qué 04 va ANTES de 05 (orden razonado):
--   Aplicamos las restricciones sobre tablas vacías y después cargamos. Si una
--   fila que nuestras reglas de 05 no han limpiado viola una FK o un UNIQUE,
--   la carga falla y lo vemos en ese momento, en vez de descubrir datos
--   incoherentes en los insights. Es la prueba de que 05 deja core íntegro.
--   El coste (FK comprobada fila a fila al insertar ~870.000 líneas) es de
--   pocos segundos en este volumen, así que compensa.
--
-- Cardinalidades que implementan estas FK:
--   geography 1 ─ N customers / orders      categories 1 ─ N products
--   categories 1 ─ N categories (jerarquía)  suppliers 1 ─ N products
--   customers 1 ─ N orders                   orders 1 ─ N order_items
--   products 1 ─ N order_items               orders 1 ─ N payments (hoy 1:1)
--   orders 1 ─ 0..1 shipments (UNIQUE)       orders 1 ─ N returns
--   order_items 1 ─ 0..1 returns (UNIQUE)
-- =============================================================================

-- ---------- Claves foráneas ----------
ALTER TABLE core.customers
    ADD CONSTRAINT fk_customers_geo FOREIGN KEY (geo_id) REFERENCES core.geography (geo_id);

ALTER TABLE core.categories
    ADD CONSTRAINT fk_categories_parent FOREIGN KEY (parent_category_id) REFERENCES core.categories (category_id);

ALTER TABLE core.products
    ADD CONSTRAINT fk_products_category FOREIGN KEY (category_id) REFERENCES core.categories (category_id);

ALTER TABLE core.products
    ADD CONSTRAINT fk_products_supplier FOREIGN KEY (supplier_id) REFERENCES core.suppliers (supplier_id);

ALTER TABLE core.orders
    ADD CONSTRAINT fk_orders_customer FOREIGN KEY (customer_id) REFERENCES core.customers (customer_id);

ALTER TABLE core.orders
    ADD CONSTRAINT fk_orders_geo FOREIGN KEY (geo_id) REFERENCES core.geography (geo_id);

ALTER TABLE core.order_items
    ADD CONSTRAINT fk_items_order FOREIGN KEY (order_id) REFERENCES core.orders (order_id);

ALTER TABLE core.order_items
    ADD CONSTRAINT fk_items_product FOREIGN KEY (product_id) REFERENCES core.products (product_id);

ALTER TABLE core.payments
    ADD CONSTRAINT fk_payments_order FOREIGN KEY (order_id) REFERENCES core.orders (order_id);

ALTER TABLE core.shipments
    ADD CONSTRAINT fk_shipments_order FOREIGN KEY (order_id) REFERENCES core.orders (order_id);

ALTER TABLE core.returns
    ADD CONSTRAINT fk_returns_order FOREIGN KEY (order_id) REFERENCES core.orders (order_id);

ALTER TABLE core.returns
    ADD CONSTRAINT fk_returns_item FOREIGN KEY (order_item_id) REFERENCES core.order_items (order_item_id);

-- ---------- Unicidad de claves de negocio ----------
-- El diccionario dice que email y SKU deberían ser únicos. Tras deduplicar
-- en 05 lo exigimos: si vuelve a aparecer un duplicado, la carga falla.
ALTER TABLE core.customers ADD CONSTRAINT uq_customers_email UNIQUE (email);
ALTER TABLE core.products  ADD CONSTRAINT uq_products_sku    UNIQUE (sku);
-- Un pedido tiene como mucho un envío y una línea como mucho una devolución.
ALTER TABLE core.shipments ADD CONSTRAINT uq_shipments_order UNIQUE (order_id);
ALTER TABLE core.returns   ADD CONSTRAINT uq_returns_item    UNIQUE (order_item_id);

-- ---------- Índices ----------
-- PostgreSQL no indexa automáticamente las FK. Indexamos las columnas de JOIN
-- que usan las vistas e insights, y las de filtro temporal o por estado.
-- (Las columnas con UNIQUE ya tienen índice: shipments.order_id, returns.order_item_id.)
CREATE INDEX IF NOT EXISTS ix_orders_customer      ON core.orders (customer_id);
CREATE INDEX IF NOT EXISTS ix_orders_date          ON core.orders (order_date);
CREATE INDEX IF NOT EXISTS ix_orders_geo           ON core.orders (geo_id);
CREATE INDEX IF NOT EXISTS ix_items_order          ON core.order_items (order_id);
CREATE INDEX IF NOT EXISTS ix_items_product        ON core.order_items (product_id);
CREATE INDEX IF NOT EXISTS ix_payments_order       ON core.payments (order_id);
CREATE INDEX IF NOT EXISTS ix_returns_order        ON core.returns (order_id);
CREATE INDEX IF NOT EXISTS ix_products_category    ON core.products (category_id);
CREATE INDEX IF NOT EXISTS ix_products_supplier    ON core.products (supplier_id);
CREATE INDEX IF NOT EXISTS ix_customers_geo        ON core.customers (geo_id);
CREATE INDEX IF NOT EXISTS ix_dq_issues_entity_code ON core.dq_issues (entity, issue_code);
