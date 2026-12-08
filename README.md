# E-Commerce Books Analytics: Arquitectura Medallion & Modelo Dimensional (PostgreSQL / Supabase)

Pipeline analítico *end-to-end* orientado a la optimización de **pricing, merchandising y estrategia de marketing** de un catálogo de e-commerce editorial. El proyecto combina datos propios obtenidos mediante *web scraping* (**Books to Scrape**) con metadatos externos de mercado (**Kaggle Book-Crossing Dataset**), estructurados bajo una **arquitectura Medallion (`bronze` → `silver` → `gold`)** en PostgreSQL (Supabase).

---

## 1. Resumen Ejecutivo

### Planteamiento del Problema Comercial
Un catálogo propio de e-commerce suele carecer de metadatos históricos y editoriales suficientes (autor, editorial, año de publicación, ISBN) para tomar decisiones estratégicas de surtido, negociación con proveedores y segmentación de campañas. Este proyecto resuelve esa brecha cruzando el catálogo activo con una base de datos externa de mercado, sin sesgar las métricas operativas del inventario propio.

### KPIs Principales del Catálogo (Capa Gold)

| Métrica de Negocio | Valor Exacto |
| :--- | :---: |
| **Total de Libros en Catálogo** | `1,000` |
| **Libros Disponibles (In Stock)** | `1,000` (`100.0%`) |
| **Valor Total Activo del Catálogo** | `£35,070.35` |
| **Precio Promedio / Mediano** | `£35.07` / `£35.98` |
| **Rating Promedio (escala 1–5)** | `2.92 / 5.0` |
| **Tasa de Cruce Inicial con Kaggle (Exploración)** | `29.60%` (`296` libros) |
| **Libros Enriquecidos en Gold (tras deduplicación)** | `295` (`29.50%`) |
| **Editoriales Únicas Identificadas** | `171` |

---

## 2. Arquitectura Medallion y Flujo ETL

El flujo de datos separa la ingesta cruda, la estandarización/cruce y el modelado dimensional analítico:

```mermaid
flowchart LR
    A["Web Scraping\nBooks to Scrape\n(1,000 libros)"] --> C["Python ETL\nload_bronze.py\n(COPY masivo)"]
    B["Dataset Externo\nKaggle Book-Crossing\n(Metadatos ISBN/Autor/Editorial)"] --> C
    C --> D[("PostgreSQL Supabase\nCapa BRONZE\nDatos crudos inmutables")]
    D --> E[("Capa SILVER\nLimpieza, deduplicación\ny LEFT JOIN")]
    E --> F[("Capa GOLD\nModelo Estrella\nKPIs de Negocio")]
```

- **Ingesta (`src/books_scraper.py`, `src/kaggle_books.py`, `src/load_bronze.py`):** Extracción del catálogo HTML y descarga del dataset externo hacia `temp_data/`, seguido de carga masiva en PostgreSQL mediante `COPY FROM STDIN`.
- **Transformación (`sql/02_silver_transformations.sql`):** Limpieza de precios (`£` a `NUMERIC`), mapeo de ratings textuales a enteros (`1–5`), normalización de títulos y enriquecimiento con Kaggle.
- **Consumo (`sql/03_gold_star_model.sql`, `sql/04_business_kpis.sql`):** Construcción del modelo estrella y consultas analíticas para BI y notebooks.

---

## 3. Modelado Dimensional (Capa Gold)

```mermaid
erDiagram
    FCT_CATALOG_SNAPSHOT {
        bigserial snapshot_id PK
        int book_key FK
        int publisher_key FK
        int date_key FK
        numeric price_gbp
        text price_tier
        int rating_score
        boolean is_in_stock
        numeric active_catalog_value_gbp
    }
    DIM_BOOKS {
        serial book_key PK
        int source_book_id UK
        text title
        text title_clean
        text isbn
        text author
        int publication_year
        text publication_era
        text product_url
        boolean has_external_metadata
    }
    DIM_PUBLISHERS {
        serial publisher_key PK
        text publisher_name UK
        boolean is_known_publisher
    }
    DIM_DATE {
        int date_key PK
        date full_date UK
        int year
        int quarter
        int month
        text month_name
        int week_of_year
        int day_of_week
        text day_name
        boolean is_weekend
    }

    DIM_BOOKS ||--o{ FCT_CATALOG_SNAPSHOT : "book_key"
    DIM_PUBLISHERS ||--o{ FCT_CATALOG_SNAPSHOT : "publisher_key"
    DIM_DATE ||--o{ FCT_CATALOG_SNAPSHOT : "date_key"
```

### Reglas de Calidad e Integridad
- **Deduplicación:** En `silver`, los metadatos de Kaggle se deduplican por título normalizado priorizando registros con año de publicación válido e ISBN completo, evitando explosión de filas en el cruce.
- **Preservación del Catálogo (`LEFT JOIN`):** El cruce entre el catálogo propio y Kaggle se realiza estrictamente mediante `LEFT JOIN`. Los `705` libros sin coincidencia externa se conservan con `publisher_name = 'Unmatched / Unknown'` y `has_external_metadata = FALSE`, garantizando que el valor total del catálogo (`£35,070.35`) y los KPIs de pricing no queden sesgados al `29.50%` enriquecido.

---

## 4. Hallazgos Clave y Decisiones de Negocio

### KPI 2: Estrategia de Pricing vs. Percepción de Calidad
![Pricing vs Rating](docs/charts/kpi2_pricing_vs_rating.png)

- **Distribución de valor:** El segmento **Premium (> £40)** representa el `40.30%` del catálogo (`403` libros) pero concentra el **`57.35%` del valor activo (`£20,114.54`)**, con un precio promedio de `£49.91`. El segmento **Mid-Range (£20 - £40)** aporta el `34.37%` (`£12,055.29`, `401` libros) y **Budget (< £20)** solo el `8.27%` (`£2,900.52`, `196` libros).
- **Fricción precio-valor:** El rating promedio es prácticamente plano entre segmentos (`2.96` en Budget, `2.85` en Mid-Range y `2.98` en Premium), lo que demuestra que **un precio alto no garantiza mejor valoración percibida**.
- **Acción recomendada:** Implementar auditorías de elasticidad y calidad en el segmento Premium, ya que concentra más de la mitad del valor en riesgo ante posibles devoluciones o baja conversión.

### KPI 3: Concentración Pareto por Editorial (Editoriales Conocidas)
![Pareto por Editorial](docs/charts/kpi3_pareto_publishers.png)

- **Liderazgo en valor y volumen:** Entre las editoriales identificadas, **Pocket** (`£297.94`, `8` libros) y **Bantam Books** (`£295.73`, `10` libros, rating `3.80`) lideran el valor acumulado, seguidas por **Penguin Books** (`£247.81`, `8` libros) y **Little, Brown** (`£244.17`, `6` libros).
- **Oportunidad de margen vs. calidad:** Editoriales como **Simon & Schuster** (`£57.06` promedio, rating `4.33`) y **St. Martin's Press** (`£34.34` promedio, rating `4.20`) combinan alta valoración con ticket elevado, mientras que **Doubleday** (`£44.86` promedio, rating `1.33`) presenta alto precio con muy baja satisfacción.
- **Acción recomendada:** Priorizar acuerdos de reposición y visibilidad destacada con **Bantam Books**, **Simon & Schuster** y **St. Martin's Press**, y revisar el surtido de **Doubleday**.

### KPI 6: Matriz de Acción de Marketing y Merchandising
![Matriz de Acción de Marketing](docs/charts/kpi6_marketing_action_matrix.png)

La segmentación cruza precio y rating para definir acciones comerciales concretas:

| Segmento | Libros | % Catálogo | Precio Promedio | Rating Promedio | Acción Comercial Recomendada |
| :--- | :---: | :---: | :---: | :---: | :--- |
| **1. Hidden Gems (Promocionar / Hook)** | `114` | `11.40%` | `£17.05` | `4.52` | Usar como productos gancho (*loss leaders*) en campañas de adquisición, *cross-selling* y email marketing. |
| **2. Star Premium (Margen Alto)** | `162` | `16.20%` | `£50.39` | `4.49` | Proteger margen (sin descuentos agresivos) y posicionar en *homepage* y recomendaciones premium. |
| **3. Overpriced Risk (Revisar Pricing)** | `160` | `16.00%` | `£49.31` | `1.44` | Aplicar descuentos tácticos, *bundling* o liquidación controlada para reducir riesgo de inventario estancado. |
| **4. Core Catalog (Estándar)** | `564` | `56.40%` | `£30.27` | `2.57` | Mantener estrategia estándar de catálogo y monitorear evolución de reseñas. |

---

## 5. Estructura del Proyecto y Guía de Reproducción

### Estructura de Directorios
```text
ecommerce-books-medallion-sql/
├── docs/
│   ├── charts/                  # Gráficos exportados de los KPIs
│   └── data_dictionary.md       # Diccionario de datos del modelo
├── notebooks/
│   ├── 00_exploration_and_matching.ipynb
│   └── 01_business_kpis_analysis.ipynb
├── sql/
│   ├── 01_setup_schemas.sql     # Creación de esquemas bronze, silver, gold
│   ├── 02_silver_transformations.sql
│   ├── 03_gold_star_model.sql   # Modelo estrella (dim_* y fct_*)
│   └── 04_business_kpis.sql     # Consultas analíticas (KPI 1 al KPI 6)
├── src/
│   ├── books_scraper.py         # Scraping de Books to Scrape
│   ├── kaggle_books.py          # Descarga de Kaggle Book-Crossing
│   └── load_bronze.py           # Carga masiva a PostgreSQL (COPY)
├── .env.example                 # Plantilla de variables de entorno
├── .gitignore
└── requirements.txt
```

### Guía de Reproducción

1. **Configurar entorno y dependencias:**
   ```powershell
   cp .env.example .env
   pip install -r requirements.txt
   ```
   Edita `.env` con tus credenciales reales:
   - `KAGGLE_API_TOKEN`: Token de API de Kaggle utilizado por `kagglehub` en `src/kaggle_books.py` para descargar el dataset *Books-Dataset*.
   - `DATABASE_URL`: Cadena de conexión PostgreSQL (Session/Transaction Pooler de Supabase) utilizada por `src/load_bronze.py` y los notebooks para cargar y consultar las capas Medallion.

2. **Extraer datos y cargar capa Bronze:**
   ```powershell
   python src/books_scraper.py
   python src/kaggle_books.py
   python src/load_bronze.py
   ```

3. **Ejecutar transformaciones SQL en orden (Supabase SQL Editor o `psql`):**
   1. `sql/01_setup_schemas.sql`
   2. `sql/02_silver_transformations.sql`
   3. `sql/03_gold_star_model.sql`
   4. `sql/04_business_kpis.sql`

4. **Ejecutar notebooks de análisis:**
   - [notebooks/00_exploration_and_matching.ipynb](notebooks/00_exploration_and_matching.ipynb)
   - [notebooks/01_business_kpis_analysis.ipynb](notebooks/01_business_kpis_analysis.ipynb)
