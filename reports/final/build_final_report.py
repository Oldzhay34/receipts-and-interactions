"""Fill the final report template with numbers read from the pipeline's artefacts.

Every number in ``reports/final/report_template.md`` is a token; nothing is typed by hand. A token
names the artefact it comes from, so the filled report also carries the source of every number
(an HTML comment next to the value and the "Number sources" appendix).

Token syntax::

    {{num:STAGE@SEL/OBJECT?COL=VAL&COL=VAL#FIELD|FMT}}   a value
    {{ver:STAGE@SEL}}                                    the resolved version, e.g. v34

* ``SEL``: ``vN``, ``LATEST``, or ``kind=<params.kind>`` (the newest version whose manifest has
  that kind, e.g. ``kind=final_test``, ``kind=selection``, ``kind=model``).
* ``OBJECT``: an object of the version (table -> DataFrame, json -> dict) or ``manifest``.
* ``?COL=VAL&...`` (tables only): selects exactly one row.
* ``#FIELD``: the column of that row, or a dotted path in a dict (``classification.k``).
* ``|FMT``: a Python format spec (``,d``, ``.4f``, ``.1%``); omitted -> ``str(value)``.

Usage::

    python reports/final/build_final_report.py --outputs <DATA_ROOT>/outputs [--strict]

Writes ``Final_Report.md`` and ``Final_Report_sources.csv`` next to the template (or ``--out``).
With ``--strict`` an unresolved token is an error (exit code 1); otherwise it is rendered as
``[n/a: ...]`` and listed at the end.
"""

from __future__ import annotations

import argparse
import csv
import re
import sys
from collections.abc import Iterable, Mapping
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import pandas as pd

from recsys.io.artifact_store import ArtifactError, read_artifact_dir

HERE = Path(__file__).resolve().parent
TEMPLATE = HERE / "report_template.md"
TOKEN_RE = re.compile(r"\{\{(?P<kind>num|ver):(?P<body>[^}]+)\}\}")
_SPEC_RE = re.compile(
    r"^(?P<stage>[a-z_]+)@(?P<sel>[^/#|?]+)"
    r"(?:/(?P<object>[A-Za-z0-9_]+))?"
    r"(?:\?(?P<filter>[^#|]+))?"
    r"(?:#(?P<field>[^|]+))?"
    r"(?:\|(?P<fmt>.+))?$"
)
_VERSION_RE = re.compile(r"^v(\d+)$")


class TokenError(ValueError):
    pass


@dataclass(frozen=True)
class Source:
    token: str
    value: str
    path: str  # outputs/<stage>/<vN>/<file>
    detail: str  # row filter and field


class OutputsReader:
    """Read-only access to ``<outputs>/<stage>/<vN>`` folders (manifests verified on read)."""

    def __init__(self, outputs: Path) -> None:
        self.outputs = outputs
        self._manifests: dict[tuple[str, str], dict[str, Any]] = {}
        self._objects: dict[tuple[str, str, str], Any] = {}

    def versions(self, stage: str) -> list[str]:
        d = self.outputs / stage
        if not d.is_dir():
            return []
        found = [(int(m.group(1)), p.name) for p in d.iterdir() if (m := _VERSION_RE.match(p.name))]
        return [name for _, name in sorted(found)]

    def manifest(self, stage: str, version: str) -> dict[str, Any]:
        key = (stage, version)
        if key not in self._manifests:
            path = self.outputs / stage / version
            self._manifests[key] = read_artifact_dir(path, names=[]).manifest
        return self._manifests[key]

    def resolve(self, stage: str, selector: str) -> str:
        versions = self.versions(stage)
        if not versions:
            raise TokenError(f"no versions of stage {stage!r} under {self.outputs}")
        if _VERSION_RE.match(selector):
            if selector not in versions:
                raise TokenError(f"{stage}/{selector} does not exist")
            return selector
        if selector == "LATEST":
            latest = (self.outputs / stage / "LATEST").read_text(encoding="utf-8").strip()
            return latest
        if selector.startswith("kind="):
            kind = selector.removeprefix("kind=")
            for version in reversed(versions):
                if self.manifest(stage, version).get("params", {}).get("kind") == kind:
                    return version
            raise TokenError(f"no {stage} version with params.kind == {kind!r}")
        raise TokenError(f"bad version selector {selector!r}")

    def obj(self, stage: str, version: str, name: str) -> tuple[Any, str]:
        manifest = self.manifest(stage, version)
        if name == "manifest":
            return manifest, f"outputs/{stage}/{version}/manifest.json"
        files = manifest["files"]
        if name not in files:
            raise TokenError(f"{stage}/{version} has no object {name!r}")
        key = (stage, version, name)
        if key not in self._objects:
            art = read_artifact_dir(self.outputs / stage / version, names=[name])
            self._objects[key] = art[name]
        return self._objects[key], f"outputs/{stage}/{version}/{files[name]['file']}"


def _pick_row(df: pd.DataFrame, filters: str) -> pd.Series:
    mask = pd.Series(True, index=df.index)
    for part in filters.split("&"):
        col, _, want = part.partition("=")
        if col not in df.columns:
            raise TokenError(f"no column {col!r} (columns: {list(df.columns)})")
        mask &= df[col].astype(str) == want
    rows = df[mask]
    if len(rows) != 1:
        raise TokenError(f"filter {filters!r} selects {len(rows)} rows, expected 1")
    return rows.iloc[0]


def _dig(value: Any, path: str) -> Any:
    for part in path.split("."):
        if isinstance(value, Mapping):
            if part not in value:
                raise TokenError(f"no key {part!r} (keys: {sorted(value)[:20]})")
            value = value[part]
        elif isinstance(value, list) and part.isdigit():
            value = value[int(part)]
        else:
            raise TokenError(f"cannot read {part!r} from {type(value).__name__}")
    return value


def _format(value: Any, fmt: str | None) -> str:
    if hasattr(value, "item"):  # numpy scalar
        value = value.item()
    if fmt is None:
        return str(value)
    if fmt.endswith("d") and isinstance(value, float) and value.is_integer():
        value = int(value)
    return format(value, fmt)


def resolve_token(reader: OutputsReader, kind: str, body: str) -> Source:
    m = _SPEC_RE.match(body.strip())
    if m is None:
        raise TokenError(f"cannot parse token {body!r}")
    stage, version = m.group("stage"), reader.resolve(m.group("stage"), m.group("sel"))
    if kind == "ver":
        return Source(body, version, f"outputs/{stage}/{version}", "version")
    if m.group("object") is None or m.group("field") is None:
        raise TokenError(f"num token needs /OBJECT and #FIELD: {body!r}")
    value, path = reader.obj(stage, version, m.group("object"))
    detail = m.group("field")
    if isinstance(value, pd.DataFrame):
        if m.group("filter"):
            row = _pick_row(value, m.group("filter"))
            detail = f"{m.group('filter')} -> {m.group('field')}"
        elif len(value) == 1:
            row = value.iloc[0]
        else:
            raise TokenError(f"{path} has {len(value)} rows; add ?COL=VAL")
        if m.group("field") not in row.index:
            raise TokenError(f"no column {m.group('field')!r} in {path}")
        raw = row[m.group("field")]
    else:
        if m.group("filter"):
            raise TokenError("row filters apply to tables only")
        raw = _dig(value, m.group("field"))
    return Source(body, _format(raw, m.group("fmt")), path, detail)


@dataclass
class BuildResult:
    text: str
    sources: list[Source]
    problems: list[str]


def build(template: str, reader: OutputsReader) -> BuildResult:
    sources: list[Source] = []
    problems: list[str] = []

    def replace(m: re.Match[str]) -> str:
        try:
            src = resolve_token(reader, m.group("kind"), m.group("body"))
        except (TokenError, ArtifactError, OSError, KeyError) as exc:
            problems.append(f"{m.group(0)}: {exc}")
            return f"[n/a: {m.group('body')}]"
        sources.append(src)
        if m.group("kind") == "ver":
            return src.value
        return f"{src.value}<!-- src: {src.path} ({src.detail}) -->"

    text = TOKEN_RE.sub(replace, template)
    appendix = ["", "## Appendix B. Number sources", "", "| # | Value | Source | Selection |"]
    appendix.append("|---|---|---|---|")
    numbered = [s for s in sources if s.detail != "version"]
    appendix += [
        f"| {i} | {s.value} | `{s.path}` | {s.detail} |" for i, s in enumerate(numbered, 1)
    ]
    if problems:
        appendix += ["", "## Unresolved tokens", ""] + [f"- `{p}`" for p in problems]
    return BuildResult(text.rstrip() + "\n" + "\n".join(appendix) + "\n", sources, problems)


def write_sources(path: Path, sources: Iterable[Source]) -> None:
    with path.open("w", newline="", encoding="utf-8") as f:
        writer = csv.writer(f)
        writer.writerow(["token", "value", "source", "selection"])
        for s in sources:
            writer.writerow([s.token, s.value, s.path, s.detail])


def main(argv: Iterable[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--outputs", type=Path, required=True, help="<DATA_ROOT>/outputs")
    parser.add_argument("--template", type=Path, default=TEMPLATE)
    parser.add_argument("--out", type=Path, default=HERE / "Final_Report.md")
    parser.add_argument("--strict", action="store_true")
    args = parser.parse_args(list(argv) if argv is not None else None)
    result = build(args.template.read_text(encoding="utf-8"), OutputsReader(args.outputs))
    args.out.write_text(result.text, encoding="utf-8")
    write_sources(args.out.with_name(args.out.stem + "_sources.csv"), result.sources)
    print(f"wrote {args.out} ({len(result.sources)} values, {len(result.problems)} unresolved)")
    for problem in result.problems:
        print(f"  unresolved: {problem}")
    return 1 if (args.strict and result.problems) else 0


if __name__ == "__main__":
    sys.exit(main())
