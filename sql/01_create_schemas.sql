-- =============================================================================
-- 01_create_schemas.sql
-- Objetivo:
--   Crear los esquemas por capas: staging (recepción fiel), core (entidades
--   limpias y relacionadas) y analytics (vistas y agregados).
-- Dependencias:
--   00_reset.sql si se parte de un estado previo; si no, base vacía.
-- Entradas:
--   Ninguna tabla. Solo crea esquemas.
-- Salidas:
--   Esquemas staging, core y analytics disponibles.
-- Estado de la plantilla:
--   Sin TODO pendientes: script completado por el equipo.
-- Autoría / equipo:
--   Equipo XX · Javier Mora, Álvaro Cabello, Meysem, Mohammed Ghaith,
--   [integrante 5], [integrante 6]
-- Cómo ejecutarlo:
--   Query Tool de pgAdmin. Script autocontenido, sin metacomandos de psql.
-- =============================================================================

CREATE SCHEMA IF NOT EXISTS staging;
CREATE SCHEMA IF NOT EXISTS core;
CREATE SCHEMA IF NOT EXISTS analytics;

-- No se crean esquemas adicionales: las tres capas cubren recepción,
-- modelo y consumo. Las incidencias de calidad se registran en core.dq_issues
-- (ver 05) para no mezclar datos de negocio con metadatos de calidad en staging.

COMMENT ON SCHEMA staging IS 'Recepción fiel de ficheros fuente; todas las columnas TEXT.';
COMMENT ON SCHEMA core IS 'Entidades limpiadas, tipadas y relacionadas (PK/FK/CHECK).';
COMMENT ON SCHEMA analytics IS 'Vistas de detalle y agregadas para SQL analítico y Streamlit.';
