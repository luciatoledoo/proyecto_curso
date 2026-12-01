-- =============================================================================
-- 00_reset.sql
-- Objetivo:
--   Vaciar de forma controlada las capas core y analytics para recrear el
--   modelo desde cero a partir de staging. Ejecutar este script implica
--   perder las tablas core y las vistas analytics (no los datos de origen).
-- Dependencias:
--   Ninguna. Es el primer paso de cada reconstrucción.
-- Entradas:
--   No lee tablas. Opera sobre los esquemas core y analytics si existen.
-- Salidas:
--   Esquemas core y analytics eliminados (CASCADE). La base no se borra.
-- Estado de la plantilla:
--   Sin TODO pendientes: script completado por el equipo.
-- Autoría / equipo:
--   Equipo XX · Javier Mora, Álvaro Cabello, Meysem, Mohammed Ghaith,
--   [integrante 5], [integrante 6]
--   Repositorio: [URL del repo del equipo]
-- Cómo ejecutarlo:
--   Query Tool de pgAdmin sobre la base ecommerce_course, o
--   python scripts/run_sql_pipeline.py. Sin metacomandos de psql.
--
-- Decisión de diseño (importante para la reproducibilidad):
--   staging NO se borra aquí. La importación de ficheros a staging es un paso
--   manual (asistente de pgAdmin o scripts/load_raw_data.py) que no vive en
--   SQL. Si 00 borrase staging, el pipeline Python dejaría la base vacía en
--   cada ejecución. Así, el pipeline es idempotente: se puede relanzar cuantas
--   veces se quiera y siempre reconstruye core y analytics desde staging.
--   Para un reseteo TOTAL (incluido staging) descomentad la línea marcada y
--   volved a importar los ficheros después de ejecutar 02.
-- =============================================================================

DROP SCHEMA IF EXISTS analytics CASCADE;
DROP SCHEMA IF EXISTS core CASCADE;

-- Reseteo total (opcional, borra también los datos importados):
-- DROP SCHEMA IF EXISTS staging CASCADE;
