"""Figure of the personalised vs non-personalised comparison (computation lives elsewhere)."""

from __future__ import annotations

import matplotlib.pyplot as plt
import numpy as np
import pandas as pd
from matplotlib.figure import Figure

from recsys.viz.style import PALETTE, apply_style

#: Fixed colour per system (validated pair: primary / secondary of the project palette).
SYSTEM_COLORS: dict[str, str] = {
    "not_personalized": PALETTE["primary"],
    "personalized": PALETTE["secondary"],
}
_LABELS = {"not_personalized": "Not personalised", "personalized": "Personalised"}
_METRICS = (("precision", "Precision@k"), ("recall", "Recall@k"), ("ndcg", "NDCG@k"))


def plot_ranking_comparison(summary: pd.DataFrame, title: str | None = None) -> Figure:
    """One panel per metric; bars per k, one bar per system (labelled with its value)."""
    apply_style()
    ks = sorted(summary["k"].unique())
    systems = [s for s in SYSTEM_COLORS if s in set(summary["system"])]
    fig, axes = plt.subplots(1, len(_METRICS), figsize=(12.0, 4.2), sharey=False)
    x = np.arange(len(ks))
    width = 0.8 / max(len(systems), 1)
    for ax, (col, name) in zip(axes, _METRICS, strict=True):
        for i, system in enumerate(systems):
            vals = summary[summary["system"] == system].set_index("k").reindex(ks)[col].to_numpy()
            bars = ax.bar(
                x + (i - (len(systems) - 1) / 2) * width,
                vals,
                width * 0.92,  # small gap between adjacent bars
                color=SYSTEM_COLORS[system],
                label=_LABELS[system],
            )
            ax.bar_label(bars, fmt="%.3f", fontsize=7, padding=1, color="#334155")
        ax.set_xticks(x, [f"k={k}" for k in ks])
        ax.set_title(name)
        ax.set_ylim(0, max(float(summary[col].max()) * 1.2, 1e-3))
    axes[0].set_ylabel("mean over evaluated users")
    axes[-1].legend(loc="upper left", fontsize=8)
    split = ", ".join(sorted(summary["split"].unique()))
    n = int(summary["n_users"].max())
    fig.suptitle(title or f"Ranking quality on the temporal {split} split ({n} users)")
    fig.tight_layout()
    return fig


__all__ = ["SYSTEM_COLORS", "plot_ranking_comparison"]
