"""Item vectors used by the user profiles: binary ingredients and binary tags of every recipe.

* Ingredients: the 1.9 catalogue matrix (``splits/ingredient_matrix``, rows = catalogue recipes,
  vocab learned on TRAIN recipes), binarised.
* Tags: RAW_recipes ``tags``. The vocabulary keeps tags used by at least ``min_count`` catalogue
  recipes and by at most ``max_df`` of them: near-universal tags such as ``preparation`` or
  ``time-to-make`` say nothing about taste and would dominate a cosine similarity. Tags are
  recipe descriptors, not targets, so the vocabulary is learned on the catalogue (RAW_recipes is
  never split, 4.2).
"""

from __future__ import annotations

from collections import Counter
from collections.abc import Iterable, Sequence
from typing import Any

import numpy as np
import pandas as pd
from scipy import sparse


def _as_list(x: Any) -> list[str]:
    if isinstance(x, (list, tuple, np.ndarray)):
        return [str(t) for t in x]
    return []


def tag_vocabulary(tags: Iterable[Any], min_count: int, max_df: float) -> pd.DataFrame:
    """Tags kept for the profiles.

    Args:
        tags: One list of tags per catalogue recipe.
        min_count: Minimum number of recipes using a tag.
        max_df: Maximum share of recipes using a tag, in (0, 1].

    Returns:
        Columns tag, n_recipes, share; sorted by tag (the column order of the tag matrix).
    """
    if min_count < 1:
        raise ValueError("min_count must be >= 1")
    if not 0.0 < max_df <= 1.0:
        raise ValueError("max_df must be in (0, 1]")
    lists = [set(_as_list(t)) for t in tags]
    n = len(lists)
    if n == 0:
        raise ValueError("no recipes to learn the tag vocabulary from")
    counts = Counter(t for s in lists for t in s)
    rows = [
        {"tag": t, "n_recipes": c, "share": c / n}
        for t, c in counts.items()
        if c >= min_count and c / n <= max_df
    ]
    out = pd.DataFrame(rows, columns=["tag", "n_recipes", "share"])
    out["n_recipes"] = out["n_recipes"].astype("int64")
    out["share"] = out["share"].astype("float64")
    return out.sort_values("tag", kind="mergesort").reset_index(drop=True)


def encode_tags(tags: Iterable[Any], vocab: Sequence[str]) -> sparse.csr_matrix:
    """Binary ``(n_recipes, len(vocab))`` matrix; tags outside ``vocab`` are ignored."""
    index = {t: j for j, t in enumerate(vocab)}
    rows: list[int] = []
    cols: list[int] = []
    n = 0
    for r, ts in enumerate(tags):
        n = r + 1
        for c in sorted({index[t] for t in _as_list(ts) if t in index}):
            rows.append(r)
            cols.append(c)
    data = np.ones(len(rows), dtype=np.float32)
    return sparse.csr_matrix((data, (rows, cols)), shape=(n, len(vocab)))


class ItemFeatures:
    """Binary ingredient and tag vectors of the catalogue, looked up by recipe id.

    Args:
        catalogue_ids: Recipe id of every row (the row order of ``ingredient_matrix``).
        ingredient_matrix: Catalogue ingredient matrix (any non-zero = present).
        tag_matrix: Binary tag matrix with the same rows.
        tag_vocab: Column names of ``tag_matrix``.
    """

    def __init__(
        self,
        catalogue_ids: Sequence[int],
        ingredient_matrix: Any,
        tag_matrix: Any,
        tag_vocab: Sequence[str],
    ) -> None:
        ids = np.asarray(catalogue_ids, dtype=np.int64)
        ing = (sparse.csr_matrix(ingredient_matrix) != 0).astype(np.float32).tocsr()
        tag = (sparse.csr_matrix(tag_matrix) != 0).astype(np.float32).tocsr()
        if ing.shape[0] != len(ids) or tag.shape[0] != len(ids):
            raise ValueError(
                f"{len(ids)} ids but {ing.shape[0]} ingredient / {tag.shape[0]} tag rows"
            )
        if tag.shape[1] != len(tag_vocab):
            raise ValueError("tag matrix columns do not match the tag vocabulary")
        self.catalogue_ids = ids
        self.ingredients = ing
        self.tags = tag
        self.tag_vocab = list(tag_vocab)
        self._row = pd.Series(np.arange(len(ids)), index=pd.Index(ids))
        if self._row.index.has_duplicates:
            raise ValueError("catalogue ids are not unique")
        # binary rows: ||x|| = sqrt(number of ones), computed in float64
        self.ingredient_norms = np.sqrt(np.diff(ing.indptr).astype(np.float64))
        self.tag_norms = np.sqrt(np.diff(tag.indptr).astype(np.float64))

    @classmethod
    def from_catalogue(
        cls,
        catalogue_ids: Sequence[int],
        ingredient_matrix: Any,
        recipes: pd.DataFrame,
        min_count: int,
        max_df: float,
    ) -> ItemFeatures:
        """Build the tag vocabulary and matrix from ``recipes`` (``id``, ``tags``), aligned to
        ``catalogue_ids``."""
        tags = recipes.set_index("id")["tags"].reindex(pd.Index(catalogue_ids))
        if tags.index.has_duplicates:
            raise ValueError("recipe ids are not unique")
        vocab = tag_vocabulary(tags.to_list(), min_count, max_df)
        return cls(
            catalogue_ids,
            ingredient_matrix,
            encode_tags(tags.to_list(), vocab["tag"].to_list()),
            vocab["tag"].to_list(),
        )

    @property
    def n_ingredients(self) -> int:
        return int(self.ingredients.shape[1])

    @property
    def n_tags(self) -> int:
        return int(self.tags.shape[1])

    def rows(self, recipe_ids: Sequence[int]) -> np.ndarray:
        """Row positions of ``recipe_ids``.

        Raises:
            KeyError: an id is not in the catalogue.
        """
        idx = pd.Index(np.asarray(recipe_ids, dtype=np.int64))
        missing = idx.difference(self._row.index)
        if len(missing):
            raise KeyError(
                f"{len(missing)} ids are not in the catalogue (e.g. {list(missing[:5])})"
            )
        return self._row.loc[idx].to_numpy()

    def contains(self, recipe_ids: Sequence[int]) -> np.ndarray:
        return pd.Index(np.asarray(recipe_ids, dtype=np.int64)).isin(self._row.index)


__all__ = ["ItemFeatures", "encode_tags", "tag_vocabulary"]
