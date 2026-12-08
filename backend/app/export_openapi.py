"""Write the API contract to ``api/openapi.json`` (repository root), used by the Flutter client.

Run from ``backend/``: ``python -m app.export_openapi`` (``--check`` fails if the file is stale).
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path
from typing import Any

from app.core.config import BACKEND_DIR, Settings
from app.main import create_app
from app.repositories.protocols import UnitOfWork

OPENAPI_PATH = BACKEND_DIR.parent / "api" / "openapi.json"


def _no_database() -> UnitOfWork:
    raise RuntimeError("the schema export does not touch a database")


def openapi_document() -> dict[str, Any]:
    """The OpenAPI document. Building it needs no database and no real secret."""
    settings = Settings(
        jwt_secret="x" * 32, database_url="sqlite://", recsys_data_root=None
    )  # schema only, never served
    return create_app(settings, uow_factory=_no_database).openapi()


def render() -> str:
    return json.dumps(openapi_document(), indent=2, ensure_ascii=False, sort_keys=True) + "\n"


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="fail if api/openapi.json is stale")
    parser.add_argument("--output", type=Path, default=OPENAPI_PATH)
    args = parser.parse_args(argv)
    text = render()
    if args.check:
        current = args.output.read_text(encoding="utf-8") if args.output.is_file() else ""
        if current != text:
            print(f"{args.output} is stale; run python -m app.export_openapi", file=sys.stderr)
            return 1
        print(f"{args.output} is up to date")
        return 0
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(text, encoding="utf-8", newline="\n")
    print(f"wrote {args.output}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
