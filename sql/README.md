# Scripts SQL del proyecto · Equipo XX · AlbaMarket

Los archivos están **numerados** y se ejecutan en orden. Cada uno se puede abrir y ejecutar **por separado** en el Query Tool de pgAdmin, y también con `python scripts/run_sql_pipeline.py`. No usan metacomandos de psql.

## Qué hace cada script

| Archivo | Qué hace | Tiempo aprox. |
| --- | --- | --- |
| `00_reset.sql` | Borra los esquemas `core` y `analytics` (**no** `staging`) | < 1 s |
| `01_create_schemas.sql` | Crea `staging`, `core` y `analytics` | < 1 s |
| `02_create_staging_tables.sql` | Crea 10 tablas de recepción con todas las columnas TEXT (`IF NOT EXISTS`: no borra lo importado) | < 1 s |
| `03_create_core_tables.sql` | Entidades tipadas con PK, NOT NULL y CHECK + bitácora `core.dq_issues` | < 1 s |
| `04_constraints_indexes.sql` | FK, UNIQUE (email, SKU, envío por pedido, devolución por línea) e índices | < 1 s |
| `05_transform_load.sql` | Limpieza staging → core con reglas explícitas; registra cada incidencia en `core.dq_issues` | ~30 s |
| `06_views.sql` | 10 vistas `analytics.v_*` con las definiciones de negocio (venta reconocida, ingreso neto, margen) | < 1 s |
| `07_quality_checks.sql` | Controles de calidad: diagnóstico del origen (A), postcondiciones de core, que deben dar 0 (B), incoherencias conservadas (C) | ~3 s |
| `08_eda_insights.sql` | Consultas de los insights I1–I8 del informe | ~10 s |

## Cómo reconstruir la base desde cero

1. Crear la base vacía `ecommerce_course` y configurar `.env` (ver `.env.example`).
2. Copiar los ficheros fuente a `data/raw/`: `geography.csv`, `customers.csv`, `suppliers.xlsx`, `categories.csv`, `products.csv`, `orders.csv`, `order_items.csv`, `payments.csv`, `shipments.xlsx`, `returns.csv` (y `data_dictionary.xlsx`).
3. `python scripts/run_sql_pipeline.py`: crea esquemas y tablas (core queda vacío porque aún no hay datos).
4. `python scripts/load_raw_data.py`: importa CSV y Excel a `staging`.
   - Alternativa en pgAdmin: en cada tabla de `staging`, Import/Export Data (CSV, cabecera, UTF-8, coma). Los `.xlsx` hay que guardarlos antes como CSV.
5. `python scripts/run_sql_pipeline.py`: reconstruye `core` y `analytics` y ejecuta los controles y los insights.

En pgAdmin equivale a: 00 → 01 → 02 → *importar ficheros* → 03 → 04 → 05 → 06 → 07 → 08.

El pipeline es **idempotente**: se puede relanzar cuantas veces haga falta y siempre reconstruye core y analytics desde staging. Para un reseteo total (borrando también staging), descomentad la última línea de `00_reset.sql` y volved a importar.

## Por qué 04 va antes que 05

Las restricciones se crean sobre tablas vacías y después se carga. Si una fila que las reglas de 05 no han limpiado viola una FK o un UNIQUE, la carga falla en ese momento y no aparece después como un dato incoherente en los insights. Comprobar las FK al insertar ~870.000 líneas cuesta solo unos segundos.

## Por qué 00 no borra staging

La importación a staging no es SQL (pgAdmin o `load_raw_data.py`). Si 00 borrase staging, cada ejecución del pipeline dejaría la base sin datos.

## Notas técnicas para mantener los scripts compatibles con el pipeline

- El ejecutor (`src/course_project/sql_runner.py`) separa las sentencias por `;` al final de línea. No pongáis comentarios después de `;` en la misma línea ni bloques `DO $$ … $$`.
- SQLAlchemy interpreta `:palabra` como parámetro y `%` como marcador. No los uséis (tampoco en comentarios): los porcentajes se expresan en tanto por uno.
- `load_raw_data.py` necesita `src/course_project/data_generation/schema.py` (orden de tablas y cuáles son Excel). Lo hemos añadido porque no venía en la plantilla.
