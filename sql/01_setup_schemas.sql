-- ============================================================================
-- 01_setup_schemas.sql
-- Propósito: Inicializar la arquitectura Medallion (bronze, silver, gold)
--            y definir las tablas crudas (staging) para la ingesta desde Python.
-- Motor: PostgreSQL (Supabase)
-- ============================================================================

-- 1. Creación de esquemas por capa
CREATE SCHEMA IF NOT EXISTS bronze;
CREATE SCHEMA IF NOT EXISTS silver;
CREATE SCHEMA IF NOT EXISTS gold;

-- 2. Tabla cruda: Libros extraídos mediante Web Scraping (Books to Scrape)
-- Nota: Se usan tipos TEXT para evitar fallos de ingesta por formatos sucios
-- (ej. símbolos de moneda '£' o textos en rating/availability).
DROP TABLE IF EXISTS bronze.scraped_books_raw CASCADE;

CREATE TABLE bronze.scraped_books_raw (
    id              BIGSERIAL PRIMARY KEY,
    title           TEXT,
    price           TEXT,
    availability    TEXT,
    rating          TEXT,
    product_url     TEXT,
    page            INTEGER,
    scraped_at      TIMESTAMPTZ,
    ingested_at     TIMESTAMPTZ DEFAULT NOW()
);

-- 3. Tabla cruda: Catálogo histórico externo (Kaggle Book-Crossing)
-- Nota: year_of_publication se define como TEXT porque el CSV original
-- contiene registros desplazados con texto en esa columna.
DROP TABLE IF EXISTS bronze.kaggle_books_raw CASCADE;

CREATE TABLE bronze.kaggle_books_raw (
    id                   BIGSERIAL PRIMARY KEY,
    isbn                 TEXT,
    book_title           TEXT,
    book_author          TEXT,
    year_of_publication  TEXT,
    publisher            TEXT,
    image_url_s          TEXT,
    image_url_m          TEXT,
    image_url_l          TEXT,
    ingested_at          TIMESTAMPTZ DEFAULT NOW()
);

-- 4. Comentarios de documentación en el catálogo de PostgreSQL
COMMENT ON SCHEMA bronze IS 'Capa cruda: datos inalterados provenientes de scraping y fuentes externas.';
COMMENT ON SCHEMA silver IS 'Capa limpia: datos tipados, deduplicados, estandarizados y cruzados.';
COMMENT ON SCHEMA gold   IS 'Capa analítica: modelo estrella (hechos y dimensiones) listo para KPIs y BI.';