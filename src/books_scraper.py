from datetime import datetime, timezone
from pathlib import Path
from urllib.parse import urljoin

import pandas as pd
import requests
from bs4 import BeautifulSoup

BASE_URL = "https://books.toscrape.com/"


def scrape_books(
    base_url: str = BASE_URL,
    max_pages: int | None = None,
    timeout: int = 15,
) -> pd.DataFrame:
    session = requests.Session()
    next_url: str | None = urljoin(base_url, "catalogue/page-1.html")
    records: list[dict[str, str | int]] = []
    page_num = 0
    scraped_at = datetime.now(timezone.utc).isoformat()

    while next_url:
        page_num += 1
        if max_pages is not None and page_num > max_pages:
            break

        response = session.get(next_url, timeout=timeout)
        response.raise_for_status()
        response.encoding = "utf-8"

        soup = BeautifulSoup(response.text, "html.parser")
        books = soup.select("article.product_pod")

        for book in books:
            title_tag = book.select_one("h3 a")
            price_tag = book.select_one("p.price_color")
            availability_tag = book.select_one("p.instock.availability")
            rating_tag = book.select_one("p.star-rating")

            rating_classes = rating_tag.get("class", []) if rating_tag else []
            rating = next((c for c in rating_classes if c != "star-rating"), "")

            href = title_tag.get("href", "") if title_tag else ""
            product_url = urljoin(next_url, href) if href else ""

            records.append(
                {
                    "title": title_tag.get("title", "").strip() if title_tag else "",
                    "price": price_tag.get_text(strip=True) if price_tag else "",
                    "availability": (
                        availability_tag.get_text(strip=True)
                        if availability_tag
                        else ""
                    ),
                    "rating": rating,
                    "product_url": product_url,
                    "page": page_num,
                    "scraped_at": scraped_at,
                }
            )

        next_link = soup.select_one("li.next a")
        next_url = urljoin(next_url, next_link["href"]) if next_link else None

    return pd.DataFrame(records)


if __name__ == "__main__":
    df_books = scrape_books()
    output_dir = Path(__file__).resolve().parent.parent / "temp_data"
    output_dir.mkdir(parents=True, exist_ok=True)
    output_file = output_dir / "scraped_books.csv"
    df_books.to_csv(output_file, index=False)
    print(f"Total libros scrapeados: {len(df_books)}")
    print(f"Guardado en: {output_file}")
    print(df_books.head())
