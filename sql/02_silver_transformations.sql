-- ============================================================================
-- 02_silver_transformations.sql
-- Propósito: Limpiar, estandarizar, deduplicar y cruzar las fuentes de Bronze
--            para construir las tablas maestras de la capa Silver.
-- Motor: PostgreSQL (Supabase)
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Limpieza y tipado de Books to Scrape -> silver.scraped_books_clean
-- ----------------------------------------------------------------------------
DROP TABLE IF EXISTS silver.scraped_books_clean CASCADE;

CREATE TABLE silver.scraped_books_clean AS
WITH cleaned AS (
    SELECT
        id AS bronze_id,
        -- Extrae el identificador numérico al final de la URL (ej. _1000 -> 1000)
        COALESCE(
            (REGEXP_MATCH(product_url, '_([0-9]+)/index\.html$'))[1]::INTEGER,
            id
        ) AS source_book_id,
        TRIM(title) AS title,
        -- Normalización de título replicando la lógica validada en Python
        TRIM(
            REGEXP_REPLACE(
                REGEXP_REPLACE(
                    SPLIT_PART(SPLIT_PART(SPLIT_PART(LOWER(title), ':', 1), '(', 1), '[', 1),
                    '[^a-z0-9\s]', '', 'g'
                ),
                '\s+', ' ', 'g'
            )
        ) AS title_clean,
        -- Limpieza de moneda (£51.77 -> 51.77)
        NULLIF(REGEXP_REPLACE(price, '[^0-9.]', '', 'g'), '')::NUMERIC(10, 2) AS price_gbp,
        -- Conversión de disponibilidad a booleano
        CASE
            WHEN LOWER(TRIM(availability)) LIKE '%in stock%' THEN TRUE
            ELSE FALSE
        END AS is_in_stock,
        TRIM(availability) AS availability_raw,
        -- Mapeo de rating textual a escala numérica 1-5
        CASE LOWER(TRIM(rating))
            WHEN 'one'   THEN 1
            WHEN 'two'   THEN 2
            WHEN 'three' THEN 3
            WHEN 'four'  THEN 4
            WHEN 'five'  THEN 5
            ELSE NULL
        END AS rating_score,
        TRIM(product_url) AS product_url,
        page AS catalog_page,
        scraped_at,
        ROW_NUMBER() OVER (
            PARTITION BY product_url
            ORDER BY scraped_at DESC, id DESC
        ) AS rn
    FROM bronze.scraped_books_raw
    WHERE title IS NOT NULL
)
SELECT
    source_book_id,
    title,
    title_clean,
    price_gbp,
    is_in_stock,
    availability_raw,
    rating_score,
    product_url,
    catalog_page,
    scraped_at,
    NOW() AS processed_at
FROM cleaned
WHERE rn = 1;

ALTER TABLE silver.scraped_books_clean ADD PRIMARY KEY (source_book_id);
CREATE INDEX idx_silver_scraped_title_clean ON silver.scraped_books_clean (title_clean);


-- ----------------------------------------------------------------------------
-- 2. Limpieza y deduplicación de Kaggle -> silver.kaggle_books_dedup
-- ----------------------------------------------------------------------------
DROP TABLE IF EXISTS silver.kaggle_books_dedup CASCADE;

CREATE TABLE silver.kaggle_books_dedup AS
WITH parsed AS (
    SELECT
        TRIM(isbn) AS isbn,
        TRIM(book_title) AS book_title,
        TRIM(
            REGEXP_REPLACE(
                REGEXP_REPLACE(
                    SPLIT_PART(SPLIT_PART(SPLIT_PART(LOWER(book_title), ':', 1), '(', 1), '[', 1),
                    '[^a-z0-9\s]', '', 'g'
                ),
                '\s+', ' ', 'g'
            )
        ) AS title_clean,
        NULLIF(TRIM(book_author), '') AS author,
        -- Valida que el año sea exactamente numérico de 4 dígitos y esté en rango lógico
        CASE
            WHEN TRIM(year_of_publication) ~ '^[0-9]{4}$'
                 AND TRIM(year_of_publication)::INTEGER BETWEEN 1800 AND 2026
            THEN TRIM(year_of_publication)::INTEGER
            ELSE NULL
        END AS publication_year,
        NULLIF(TRIM(publisher), '') AS publisher
    FROM bronze.kaggle_books_raw
    WHERE book_title IS NOT NULL
      AND TRIM(book_title) <> ''
),
ranked AS (
    SELECT
        isbn,
        book_title,
        title_clean,
        author,
        publication_year,
        publisher,
        -- Prioriza la edición original más antigua y con datos completos
        ROW_NUMBER() OVER (
            PARTITION BY title_clean
            ORDER BY
                publication_year ASC NULLS LAST,
                (CASE WHEN author IS NOT NULL THEN 0 ELSE 1 END),
                isbn ASC
        ) AS rn
    FROM parsed
    WHERE title_clean <> ''
)
SELECT
    title_clean,
    isbn,
    book_title AS external_title,
    COALESCE(author, 'Unknown') AS author,
    publication_year,
    COALESCE(publisher, 'Unknown') AS publisher,
    NOW() AS processed_at
FROM ranked
WHERE rn = 1;

ALTER TABLE silver.kaggle_books_dedup ADD PRIMARY KEY (title_clean);


-- ----------------------------------------------------------------------------
-- 3. Integración y enriquecimiento (LEFT JOIN) -> silver.books_enriched
-- ----------------------------------------------------------------------------
DROP TABLE IF EXISTS silver.books_enriched CASCADE;

CREATE TABLE silver.books_enriched AS
SELECT
    s.source_book_id,
    s.title,
    s.title_clean,
    s.price_gbp,
    -- Segmentación de precios para análisis comercial
    CASE
        WHEN s.price_gbp < 20.00 THEN 'Budget (< £20)'
        WHEN s.price_gbp BETWEEN 20.00 AND 40.00 THEN 'Mid-Range (£20 - £40)'
        ELSE 'Premium (> £40)'
    END AS price_tier,
    s.is_in_stock,
    s.rating_score,
    s.catalog_page,
    s.product_url,
    s.scraped_at,
    -- Campos enriquecidos desde Kaggle
    k.isbn,
    COALESCE(k.author, 'Unmatched / Unknown') AS author,
    k.publication_year,
    CASE
        WHEN k.publication_year IS NULL THEN 'Unknown Era'
        WHEN k.publication_year < 1990 THEN 'Classic (< 1990)'
        WHEN k.publication_year BETWEEN 1990 AND 1999 THEN '1990s'
        ELSE '2000s+'
    END AS publication_era,
    COALESCE(k.publisher, 'Unmatched / Unknown') AS publisher,
    (k.isbn IS NOT NULL) AS has_external_metadata,
    NOW() AS enriched_at
FROM silver.scraped_books_clean s
LEFT JOIN silver.kaggle_books_dedup k
    ON s.title_clean = k.title_clean;

ALTER TABLE silver.books_enriched ADD PRIMARY KEY (source_book_id);