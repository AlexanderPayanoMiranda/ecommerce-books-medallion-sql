-- ============================================================================
-- 04_business_kpis.sql
-- Propósito: Consultas analíticas de negocio, pricing y marketing sobre
--            el modelo estrella de la capa Gold.
-- Motor: PostgreSQL (Supabase)
-- ============================================================================

-- ----------------------------------------------------------------------------
-- KPI 1: Resumen Ejecutivo del Catálogo (Baseline Metrics)
-- ----------------------------------------------------------------------------
SELECT
    COUNT(*) AS total_books,
    COUNT(*) FILTER (WHERE f.is_in_stock) AS books_in_stock,
    SUM(f.active_catalog_value_gbp) AS total_catalog_value_gbp,
    ROUND(AVG(f.price_gbp), 2) AS avg_price_gbp,
    PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY f.price_gbp)::NUMERIC(10,2) AS median_price_gbp,
    ROUND(AVG(f.rating_score), 2) AS avg_rating,
    COUNT(*) FILTER (WHERE b.has_external_metadata) AS enriched_books,
    ROUND(100.0 * COUNT(*) FILTER (WHERE b.has_external_metadata) / COUNT(*), 2) AS enrichment_coverage_pct
FROM gold.fct_catalog_snapshot f
INNER JOIN gold.dim_books b
    ON f.book_key = b.book_key;


-- ----------------------------------------------------------------------------
-- KPI 2: Estrategia de Pricing vs. Percepción de Calidad (Rating)
-- Pregunta: ¿Los libros más caros tienen mejor valoración o existe fricción precio-valor?
-- ----------------------------------------------------------------------------
SELECT
    f.price_tier,
    COUNT(*) AS total_books,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2) AS catalog_share_pct,
    SUM(f.active_catalog_value_gbp) AS segment_value_gbp,
    ROUND(100.0 * SUM(f.active_catalog_value_gbp) / SUM(SUM(f.active_catalog_value_gbp)) OVER (), 2) AS revenue_share_pct,
    ROUND(AVG(f.price_gbp), 2) AS avg_price_gbp,
    ROUND(AVG(f.rating_score), 2) AS avg_rating,
    COUNT(*) FILTER (WHERE f.rating_score >= 4) AS high_rated_books
FROM gold.fct_catalog_snapshot f
GROUP BY f.price_tier
ORDER BY avg_price_gbp ASC;


-- ----------------------------------------------------------------------------
-- KPI 3: Análisis Pareto (80/20) de Concentración por Editorial
-- Pregunta: ¿Qué editoriales conocidas concentran el mayor valor de catálogo?
-- ----------------------------------------------------------------------------
WITH publisher_metrics AS (
    SELECT
        p.publisher_name,
        COUNT(*) AS book_count,
        SUM(f.active_catalog_value_gbp) AS total_value_gbp,
        ROUND(AVG(f.price_gbp), 2) AS avg_price_gbp,
        ROUND(AVG(f.rating_score), 2) AS avg_rating
    FROM gold.fct_catalog_snapshot f
    INNER JOIN gold.dim_publishers p
        ON f.publisher_key = p.publisher_key
    WHERE p.is_known_publisher = TRUE
    GROUP BY p.publisher_name
),
pareto_calc AS (
    SELECT
        publisher_name,
        book_count,
        total_value_gbp,
        avg_price_gbp,
        avg_rating,
        SUM(total_value_gbp) OVER (ORDER BY total_value_gbp DESC) AS cumulative_value_gbp,
        SUM(total_value_gbp) OVER () AS known_publishers_total_gbp
    FROM publisher_metrics
)
SELECT
    publisher_name,
    book_count,
    total_value_gbp,
    avg_price_gbp,
    avg_rating,
    ROUND(100.0 * cumulative_value_gbp / known_publishers_total_gbp, 2) AS cumulative_value_pct
FROM pareto_calc
ORDER BY total_value_gbp DESC
LIMIT 15;


-- ----------------------------------------------------------------------------
-- KPI 4: Rendimiento por Época de Publicación (Catalog Aging & Era)
-- Pregunta: ¿Cómo se comportan en precio y rating los clásicos vs. ediciones recientes?
-- ----------------------------------------------------------------------------
SELECT
    b.publication_era,
    COUNT(*) AS total_books,
    ROUND(AVG(f.price_gbp), 2) AS avg_price_gbp,
    MIN(f.price_gbp) AS min_price_gbp,
    MAX(f.price_gbp) AS max_price_gbp,
    ROUND(AVG(f.rating_score), 2) AS avg_rating
FROM gold.fct_catalog_snapshot f
INNER JOIN gold.dim_books b
    ON f.book_key = b.book_key
GROUP BY b.publication_era
ORDER BY total_books DESC;


-- ----------------------------------------------------------------------------
-- KPI 5: Top 3 Libros Insignia por Segmento de Precio (Window Function Ranking)
-- Pregunta: ¿Qué títulos lideran cada rango de precio combinando máximo rating y valor?
-- ----------------------------------------------------------------------------
WITH ranked_books AS (
    SELECT
        f.price_tier,
        b.title,
        b.author,
        p.publisher_name,
        f.price_gbp,
        f.rating_score,
        DENSE_RANK() OVER (
            PARTITION BY f.price_tier
            ORDER BY f.rating_score DESC, f.price_gbp DESC
        ) AS tier_rank
    FROM gold.fct_catalog_snapshot f
    INNER JOIN gold.dim_books b
        ON f.book_key = b.book_key
    INNER JOIN gold.dim_publishers p
        ON f.publisher_key = p.publisher_key
)
SELECT
    price_tier,
    tier_rank,
    title,
    author,
    publisher_name,
    price_gbp,
    rating_score
FROM ranked_books
WHERE tier_rank <= 3
ORDER BY price_tier, tier_rank, price_gbp DESC;


-- ----------------------------------------------------------------------------
-- KPI 6: Matriz de Acción Comercial y Marketing (Promoción vs. Ajuste de Precio)
-- Pregunta: ¿Qué libros son "Joyas Ocultas" (alto rating, bajo precio) para campañas
--           de adquisición y cuáles tienen riesgo de sobreprecio (alto precio, bajo rating)?
-- ----------------------------------------------------------------------------
WITH catalog_segments AS (
    SELECT
        b.source_book_id,
        b.title,
        b.author,
        f.price_gbp,
        f.rating_score,
        CASE
            WHEN f.rating_score >= 4 AND f.price_gbp < 25.00
                THEN '1. Hidden Gems (Promocionar / Hook)'
            WHEN f.rating_score >= 4 AND f.price_gbp >= 40.00
                THEN '2. Star Premium (Margen Alto)'
            WHEN f.rating_score <= 2 AND f.price_gbp >= 40.00
                THEN '3. Overpriced Risk (Revisar Pricing / Descuento)'
            ELSE '4. Core Catalog (Estándar)'
        END AS marketing_action_segment
    FROM gold.fct_catalog_snapshot f
    INNER JOIN gold.dim_books b
        ON f.book_key = b.book_key
)
SELECT
    marketing_action_segment,
    COUNT(*) AS total_books,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2) AS pct_of_catalog,
    ROUND(AVG(price_gbp), 2) AS avg_price_gbp,
    ROUND(AVG(rating_score), 2) AS avg_rating
FROM catalog_segments
GROUP BY marketing_action_segment
ORDER BY marketing_action_segment;