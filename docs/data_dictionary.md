# Diccionario de Datos — Capa Gold (Modelo Estrella)

Documentación de las tablas dimensionales y de hechos en el esquema `gold` (PostgreSQL / Supabase), generadas por `sql/03_gold_star_model.sql` a partir de `silver.books_enriched`.

---

## 1. Tabla de Hechos: `gold.fct_catalog_snapshot`
Registra el estado diario de precio, disponibilidad y valoración de cada libro del catálogo.  
**Granularidad:** 1 fila por libro y fecha de extracción (`UNIQUE (book_key, date_key)`).

| Columna | Tipo | Restricción | Descripción |
| :--- | :--- | :--- | :--- |
| `snapshot_id` | `BIGSERIAL` | `PK` | Identificador único del registro de snapshot. |
| `book_key` | `INTEGER` | `FK → dim_books(book_key)` | Llave subrogada del libro. |
| `publisher_key` | `INTEGER` | `FK → dim_publishers(publisher_key)` | Llave subrogada de la editorial. |
| `date_key` | `INTEGER` | `FK → dim_date(date_key)` | Llave de fecha en formato `YYYYMMDD`. |
| `price_gbp` | `NUMERIC(10, 2)` | `NOT NULL` | Precio del libro en libras esterlinas (£). |
| `price_tier` | `TEXT` | `NOT NULL` | Segmento de precio (`Budget (< £20)`, `Mid-Range (£20 - £40)`, `Premium (> £40)`). |
| `rating_score` | `INTEGER` | Nullable | Calificación numérica del libro (`1` a `5`). |
| `is_in_stock` | `BOOLEAN` | `NOT NULL` | Indica si el libro está disponible (`TRUE`) o agotado (`FALSE`). |
| `catalog_page` | `INTEGER` | `NOT NULL` | Número de página del catálogo donde fue extraído. |
| `active_catalog_value_gbp` | `NUMERIC(10, 2)` | `NOT NULL` | Métrica derivada: `price_gbp` si `is_in_stock = TRUE`, `0.00` en caso contrario. |
| `loaded_at` | `TIMESTAMPTZ` | `DEFAULT NOW()` | Marca de tiempo de carga en la capa Gold. |

---

## 2. Dimensión Libro: `gold.dim_books`
Catálogo maestro de títulos propios enriquecido mediante `LEFT JOIN` con metadatos externos de Kaggle.

| Columna | Tipo | Restricción | Descripción |
| :--- | :--- | :--- | :--- |
| `book_key` | `SERIAL` | `PK` | Llave subrogada de la dimensión libro. |
| `source_book_id` | `INTEGER` | `NOT NULL, UNIQUE` | Identificador de origen proveniente de la capa Silver. |
| `title` | `TEXT` | `NOT NULL` | Título original extraído del catálogo. |
| `title_clean` | `TEXT` | `NOT NULL` | Título normalizado (minúsculas, sin puntuación) usado para el cruce. |
| `isbn` | `TEXT` | Nullable | Código ISBN obtenido de Kaggle (nulo si no hubo coincidencia). |
| `author` | `TEXT` | `NOT NULL` | Autor del libro (`Unmatched / Unknown` si no hubo coincidencia). |
| `publication_year` | `INTEGER` | Nullable | Año de publicación validado. |
| `publication_era` | `TEXT` | `NOT NULL` | Época de publicación (`Classic (< 1990)`, `1990s`, `2000s+`, `Unknown Era`). |
| `product_url` | `TEXT` | `NOT NULL` | URL del producto en Books to Scrape. |
| `has_external_metadata` | `BOOLEAN` | `NOT NULL` | `TRUE` si el libro cruzó con Kaggle, `FALSE` en caso contrario. |

---

## 3. Dimensión Editorial: `gold.dim_publishers`
Catálogo único de editoriales identificadas tras el enriquecimiento.

| Columna | Tipo | Restricción | Descripción |
| :--- | :--- | :--- | :--- |
| `publisher_key` | `SERIAL` | `PK` | Llave subrogada de la dimensión editorial. |
| `publisher_name` | `TEXT` | `NOT NULL, UNIQUE` | Nombre de la editorial (`Unmatched / Unknown` o `Unknown` para no identificados). |
| `is_known_publisher` | `BOOLEAN` | `NOT NULL` | `TRUE` si la editorial es conocida; `FALSE` para desconocidas/no cruzadas. |

---

## 4. Dimensión Fecha: `gold.dim_date`
Dimensión calendario generada a partir de las fechas de extracción (`scraped_at`).

| Columna | Tipo | Restricción | Descripción |
| :--- | :--- | :--- | :--- |
| `date_key` | `INTEGER` | `PK` | Llave primaria en formato `YYYYMMDD`. |
| `full_date` | `DATE` | `NOT NULL, UNIQUE` | Fecha calendario completa. |
| `year` | `INTEGER` | `NOT NULL` | Año. |
| `quarter` | `INTEGER` | `NOT NULL` | Trimestre (`1`–`4`). |
| `month` | `INTEGER` | `NOT NULL` | Mes numérico (`1`–`12`). |
| `month_name` | `TEXT` | `NOT NULL` | Nombre del mes. |
| `week_of_year` | `INTEGER` | `NOT NULL` | Número de semana ISO del año. |
| `day_of_week` | `INTEGER` | `NOT NULL` | Día de la semana ISO (`1` = Lunes, `7` = Domingo). |
| `day_name` | `TEXT` | `NOT NULL` | Nombre del día. |
| `is_weekend` | `BOOLEAN` | `NOT NULL` | `TRUE` si corresponde a sábado o domingo. |
