import kagglehub
from kagglehub import KaggleDatasetAdapter

df = kagglehub.dataset_load(
  KaggleDatasetAdapter.PANDAS,
  "saurabhbagchi/books-dataset",
  "books_data/books.csv",
  pandas_kwargs={
      "sep": ";",
      "encoding": "latin-1",
      "dtype": {"ISBN": str, "Year-Of-Publication": str},
      "on_bad_lines": "skip",
  }
)

path = "temp_data/kaggle_books.csv"

df.to_csv(path, index=False)