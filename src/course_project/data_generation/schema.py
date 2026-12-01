"""Orden de carga y formato de los ficheros fuente de AlbaMarket.

scripts/load_raw_data.py importa TABLE_ORDER y EXCEL_TABLES desde este módulo,
que no venía incluido en la plantilla del alumnado. Lo añade el equipo para que
el cargador funcione. Los nombres coinciden con las tablas de
sql/02_create_staging_tables.sql y con los ficheros de data/raw/.
"""

# Tablas padre antes que hijas (en staging no hay FK, pero así el orden es legible).
TABLE_ORDER: list[str] = [
    "geography",
    "customers",
    "suppliers",
    "categories",
    "products",
    "orders",
    "order_items",
    "payments",
    "shipments",
    "returns",
]

# Ficheros que llegan en Excel (una sola hoja, con el mismo nombre que la tabla).
EXCEL_TABLES: set[str] = {"suppliers", "shipments"}


from dataclasses import dataclass


@dataclass(frozen=True)
class ColumnSpec:
    """Columna esperada de un fichero fuente (contrato de data_dictionary.xlsx)."""

    column_name: str


def _cols(*names: str) -> list[ColumnSpec]:
    return [ColumnSpec(name) for name in names]


# Cabeceras esperadas por fichero, en el orden del diccionario de datos.
# Las usa scripts/validate_project.py para comprobar los ficheros de data/raw.
SCHEMAS: dict[str, list[ColumnSpec]] = {
    "geography": _cols("geo_id", "country_code", "country_name", "region_code",
                       "region_name", "city_name", "postal_code", "is_island"),
    "customers": _cols("customer_id", "first_name", "last_name", "email", "phone",
                       "customer_segment", "registration_date", "geo_id", "is_active",
                       "preferred_channel"),
    "suppliers": _cols("supplier_id", "supplier_name", "country_code", "contact_email",
                       "lead_time_days", "reliability_score", "is_active"),
    "categories": _cols("category_id", "category_name", "parent_category_id", "target_margin_pct"),
    "products": _cols("product_id", "product_name", "sku", "category_id", "supplier_id",
                      "unit_cost", "list_price", "is_active", "created_date"),
    "orders": _cols("order_id", "customer_id", "order_date", "order_status", "channel",
                    "geo_id", "discount_pct", "shipping_fee", "order_total"),
    "order_items": _cols("order_item_id", "order_id", "product_id", "quantity", "unit_price",
                         "line_discount_pct", "line_total"),
    "payments": _cols("payment_id", "order_id", "payment_date", "payment_method",
                      "payment_status", "amount", "currency"),
    "shipments": _cols("shipment_id", "order_id", "shipped_date", "delivered_date", "carrier",
                       "shipment_status", "tracking_code"),
    "returns": _cols("return_id", "order_id", "order_item_id", "return_date", "return_reason",
                     "return_status", "refund_amount"),
}
