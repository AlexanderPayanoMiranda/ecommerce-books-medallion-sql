import io
import os
from pathlib import Path
import pandas as pd
import psycopg2
from dotenv import load_dotenv

load_dotenv()
DATABASE_URL = os.getenv("DATABASE_URL")

BASE_DIR = Path(__file__).resolve().parent.parent
SCRAPED_CSV = BASE_DIR / "temp_data" / "scraped_books.csv"
KAGGLE_CSV = BASE_DIR / "temp_data" / "kaggle_books.csv"


def copy_dataframe_to_postgres(conn, df: pd.DataFrame, table_name: str, columns: list[str]) -> None:
    """Inserta un DataFrame en PostgreSQL usando COPY FROM STDIN (alta velocidad)."""
    buffer = io.StringIO()
    df[columns].to_csv(buffer, index=False, header=False, sep="\t", na_rep="\\N")
    buffer.seek(0)

    cols_str = ", ".join(columns)
    copy_sql = f"COPY {table_name} ({cols_str}) FROM STDIN WITH (FORMAT csv, DELIMITER E'\\t', NULL '\\N')"

    with conn.cursor() as cur:
        cur.execute(f"TRUNCATE TABLE {table_name} RESTART IDENTITY;")
        cur.copy_expert(copy_sql, buffer)
    conn.commit()
    print(f"[OK] {len(df):,} filas cargadas en {table_name}")


def main() -> None:
    if not DATABASE_URL:
        raise ValueError("Falta la variable DATABASE_URL en el archivo .env")
    
    df_scraped = pd.read_csv(SCRAPED_CSV, encoding="utf-8")
    scraped_cols = ["title", "price", "availability", "rating", "product_url", "page", "scraped_at"]

    df_kaggle = pd.read_csv(KAGGLE_CSV, encoding="latin-1", low_memory=False)
    df_kaggle = df_kaggle.rename(
        columns={
            "ISBN": "isbn",
            "Book-Title": "book_title",
            "Book-Author": "book_author",
            "Year-Of-Publication": "year_of_publication",
            "Publisher": "publisher",
            "Image-URL-S": "image_url_s",
            "Image-URL-M": "image_url_m",
            "Image-URL-L": "image_url_l",
        }
    )
    kaggle_cols = [
        "isbn",
        "book_title",
        "book_author",
        "year_of_publication",
        "publisher",
        "image_url_s",
        "image_url_m",
        "image_url_l",
    ]

    for col in kaggle_cols:
        df_kaggle[col] = (
            df_kaggle[col]
            .astype(str)
            .replace({"nan": None, "None": None})
            .str.replace(r"[\t\r\n]+", " ", regex=True)
        )

    print("Conectando a Supabase...")
    with psycopg2.connect(DATABASE_URL) as conn:
        copy_dataframe_to_postgres(conn, df_scraped, "bronze.scraped_books_raw", scraped_cols)
        copy_dataframe_to_postgres(conn, df_kaggle, "bronze.kaggle_books_raw", kaggle_cols)

    print("Ingesta a capa Bronze finalizada con éxito.")


if __name__ == "__main__":
    main()