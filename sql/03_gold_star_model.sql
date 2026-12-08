-- ============================================================================
-- 03_gold_star_model.sql
-- Propósito: Construir el Modelo Estrella (Dimensiones y Tabla de Hechos)
--            en la capa Gold a partir de silver.books_enriched.
-- Motor: PostgreSQL (Supabase)
-- ============================================================================

-- Limpieza previa respetando dependencias de llaves foráneas
DROP TABLE IF EXISTS gold.fct_catalog_snapshot CASCADE;
DROP TABLE IF EXISTS gold.dim_books CASCADE;
DROP TABLE IF EXISTS gold.dim_publishers CASCADE;
DROP TABLE IF EXISTS gold.dim_date CASCADE;

-- ----------------------------------------------------------------------------
-- 1. Dimensión Editorial -> gold.dim_publishers
-- ----------------------------------------------------------------------------
CREATE TABLE gold.dim_publishers (
    publisher_key        SERIAL PRIMARY KEY,
    publisher_name       TEXT NOT NULL UNIQUE,
    is_known_publisher   BOOLEAN NOT NULL
);

INSERT INTO gold.dim_publishers (publisher_name, is_known_publisher)
SELECT DISTINCT
    publisher AS publisher_name,
    (publisher <> 'Unmatched / Unknown' AND publisher <> 'Unknown') AS is_known_publisher
FROM silver.books_enriched
ORDER BY publisher;


-- ----------------------------------------------------------------------------
-- 2. Dimensión Libro -> gold.dim_books
-- ----------------------------------------------------------------------------
CREATE TABLE gold.dim_books (
    book_key               SERIAL PRIMARY KEY,
    source_book_id         INTEGER NOT NULL UNIQUE,
    title                  TEXT NOT NULL,
    title_clean            TEXT NOT NULL,
    isbn                   TEXT,
    author                 TEXT NOT NULL,
    publication_year       INTEGER,
    publication_era        TEXT NOT NULL,
    product_url            TEXT NOT NULL,
    has_external_metadata  BOOLEAN NOT NULL
);

INSERT INTO gold.dim_books (
    source_book_id,
    title,
    title_clean,
    isbn,
    author,
    publication_year,
    publication_era,
    product_url,
    has_external_metadata
)
SELECT
    source_book_id,
    title,
    title_clean,
    isbn,
    author,
    publication_year,
    publication_era,
    product_url,
    has_external_metadata
FROM silver.books_enriched
ORDER BY source_book_id;


-- ----------------------------------------------------------------------------
-- 3. Dimensión Fecha -> gold.dim_date
-- ----------------------------------------------------------------------------
CREATE TABLE gold.dim_date (
    date_key        INTEGER PRIMARY KEY, -- Formato YYYYMMDD
    full_date       DATE NOT NULL UNIQUE,
    year            INTEGER NOT NULL,
    quarter         INTEGER NOT NULL,
    month           INTEGER NOT NULL,
    month_name      TEXT NOT NULL,
    week_of_year    INTEGER NOT NULL,
    day_of_week     INTEGER NOT NULL,
    day_name        TEXT NOT NULL,
    is_weekend      BOOLEAN NOT NULL
);

INSERT INTO gold.dim_date (
    date_key,
    full_date,
    year,
    quarter,
    month,
    month_name,
    week_of_year,
    day_of_week,
    day_name,
    is_weekend
)
SELECT DISTINCT
    TO_CHAR(scraped_at::DATE, 'YYYYMMDD')::INTEGER AS date_key,
    scraped_at::DATE AS full_date,
    EXTRACT(YEAR FROM scraped_at)::INTEGER AS year,
    EXTRACT(QUARTER FROM scraped_at)::INTEGER AS quarter,
    EXTRACT(MONTH FROM scraped_at)::INTEGER AS month,
    TRIM(TO_CHAR(scraped_at, 'Month')) AS month_name,
    EXTRACT(WEEK FROM scraped_at)::INTEGER AS week_of_year,
    EXTRACT(ISODOW FROM scraped_at)::INTEGER AS day_of_week,
    TRIM(TO_CHAR(scraped_at, 'Day')) AS day_name,
    (EXTRACT(ISODOW FROM scraped_at) IN (6, 7)) AS is_weekend
FROM silver.books_enriched
WHERE scraped_at IS NOT NULL;


-- ----------------------------------------------------------------------------
-- 4. Tabla de Hechos -> gold.fct_catalog_snapshot
-- ----------------------------------------------------------------------------
CREATE TABLE gold.fct_catalog_snapshot (
    snapshot_id               BIGSERIAL PRIMARY KEY,
    book_key                  INTEGER NOT NULL REFERENCES gold.dim_books(book_key),
    publisher_key             INTEGER NOT NULL REFERENCES gold.dim_publishers(publisher_key),
    date_key                  INTEGER NOT NULL REFERENCES gold.dim_date(date_key),
    price_gbp                 NUMERIC(10, 2) NOT NULL,
    price_tier                TEXT NOT NULL,
    rating_score              INTEGER,
    is_in_stock               BOOLEAN NOT NULL,
    catalog_page              INTEGER NOT NULL,
    -- Métrica derivada: valor activo disponible en catálogo (0 si está agotado)
    active_catalog_value_gbp  NUMERIC(10, 2) NOT NULL,
    loaded_at                 TIMESTAMPTZ DEFAULT NOW(),
    CONSTRAINT uq_book_date_snapshot UNIQUE (book_key, date_key)
);

INSERT INTO gold.fct_catalog_snapshot (
    book_key,
    publisher_key,
    date_key,
    price_gbp,
    price_tier,
    rating_score,
    is_in_stock,
    catalog_page,
    active_catalog_value_gbp
)
SELECT
    b.book_key,
    p.publisher_key,
    TO_CHAR(s.scraped_at::DATE, 'YYYYMMDD')::INTEGER AS date_key,
    s.price_gbp,
    s.price_tier,
    s.rating_score,
    s.is_in_stock,
    s.catalog_page,
    CASE WHEN s.is_in_stock THEN s.price_gbp ELSE 0.00 END AS active_catalog_value_gbp
FROM silver.books_enriched s
INNER JOIN gold.dim_books b
    ON s.source_book_id = b.source_book_id
INNER JOIN gold.dim_publishers p
    ON s.publisher = p.publisher_name;

-- Índices en llaves foráneas para optimizar consultas analíticas y BI
CREATE INDEX idx_fct_book_key ON gold.fct_catalog_snapshot (book_key);
CREATE INDEX idx_fct_publisher_key ON gold.fct_catalog_snapshot (publisher_key);
CREATE INDEX idx_fct_date_key ON gold.fct_catalog_snapshot (date_key);