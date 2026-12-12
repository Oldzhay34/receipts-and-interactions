"""Static contract check: does the Flutter client only use what ``api/openapi.json`` offers?

The Dart sources are read as text (no Dart toolchain needed). From the data layer of every
feature (``lib/features/*/data/``) and the network core (``lib/core/network/``) it collects:

* HTTP calls ``dio.<method>(<path>, ...)``, including paths passed to a helper method
  (``_page('/me/history', ...)``) and interpolated path parameters (``'/recipes/$id'``);
* query parameter names of each call (``queryParameters: {...}``);
* JSON keys the client WRITES (map literals of request bodies, ``toJson``);
* JSON keys the client READS (``json['key']``, ``_field<T>(json, 'key')``) and whether it reads
  them as non-nullable (``as String`` instead of ``as String?``);
* wire values of enums mapped with ``wireValue`` (``MinutesBin``, ``RecommendationMode``).

:func:`check` compares them with the OpenAPI document and returns the problems found.
Run ``python -m e2e.flutter_contract --mobile <mobile dir>`` to print the report for any checkout
(e.g. a branch extracted with ``git archive``).
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from collections.abc import Iterable, Mapping
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parents[1]
OPENAPI_PATH = REPO_ROOT / "api" / "openapi.json"
MOBILE_DIR = REPO_ROOT / "mobile"

HTTP_METHODS = ("get", "post", "put", "patch", "delete")
_GENERIC = r"(?:<(?:[^<>]|<(?:[^<>]|<[^<>]*>)*>)*>)?"  # type arguments, nested twice
_CALL_RE = re.compile(
    r"\b_?\w*[dD]io\s*\.\s*(?P<method>get|post|put|patch|delete)\s*" + _GENERIC + r"\s*\(\s*"
    r"(?:'(?P<path>[^']*)'|(?P<var>[A-Za-z_]\w*))"
)
_FUNC_RE = re.compile(r"(?P<name>[A-Za-z_]\w*)\s*" + _GENERIC + r"\s*\(")
_QUERY_RE = re.compile(r"queryParameters\s*:\s*" + _GENERIC + r"\s*\{(?P<body>[^}]*)\}")
_MAP_KEY_RE = re.compile(r"'(?P<key>[a-z][a-z0-9_]*)'\s*:")
_READ_RE = re.compile(r"\b\w+\s*\[\s*'(?P<key>[a-z][a-z0-9_]*)'\s*\]")
_FIELD_RE = re.compile(r"_field\s*" + _GENERIC + r"\s*\(\s*\w+\s*,\s*'(?P<key>[a-z][a-z0-9_]*)'")
_CAST_RE = re.compile(
    r"\b\w+\s*\[\s*'(?P<key>[a-z][a-z0-9_]*)'\s*\]\s+as\s+(?P<type>[A-Za-z_][\w<>, ]*?)(?P<q>\?)?"
    r"(?=[\s).,;\]])"
)
_INTERP_RE = re.compile(r"\$\{[^}]*\}|\$[A-Za-z_]\w*")
_WIRE_RE = re.compile(r"^\s*\w+\(\s*'(?P<value>[^']*)'", re.MULTILINE)


@dataclass(frozen=True)
class Call:
    method: str
    path: str  # as written, interpolations replaced by {param}
    query: tuple[str, ...]
    source: str  # file:line


@dataclass
class ClientUsage:
    calls: list[Call] = field(default_factory=list)
    written_keys: dict[str, set[str]] = field(default_factory=dict)  # key -> files
    read_keys: dict[str, set[str]] = field(default_factory=dict)
    non_null_reads: dict[str, set[str]] = field(default_factory=dict)
    enums: dict[str, list[str]] = field(default_factory=dict)  # enum file stem -> wire values


# --------------------------------------------------------------------------- Dart side


def _line(text: str, pos: int) -> int:
    return text.count("\n", 0, pos) + 1


def _call_text(text: str, start: int) -> str:
    """The argument list of the call that starts at ``start`` (balanced parentheses)."""
    depth, i = 0, text.index("(", start)
    for j in range(i, len(text)):
        if text[j] == "(":
            depth += 1
        elif text[j] == ")":
            depth -= 1
            if depth == 0:
                return text[i : j + 1]
    return text[i:]


def _enclosing_function(text: str, pos: int) -> str | None:
    """Name of the method whose parameter list most recently opened before ``pos``."""
    head = text[:pos]
    names = [m.group("name") for m in _FUNC_RE.finditer(head)]
    keywords = {"if", "for", "while", "switch", "catch", "return", "await", "super", "this"}
    candidates = [n for n in names if n not in keywords and not n.startswith("_dio")]
    for name in reversed(candidates):
        if re.search(rf"(?:Future<[^\n]*>|[\w<>?]+)\s+{re.escape(name)}\s*\(", head):
            return name
    return None


def _template(path: str) -> str:
    return _INTERP_RE.sub("{param}", path)


def _add(target: dict[str, set[str]], key: str, where: str) -> None:
    target.setdefault(key, set()).add(where)


def scan(mobile_dir: Path) -> ClientUsage:
    lib = mobile_dir / "lib"
    files = sorted([*lib.glob("features/*/data/**/*.dart"), *lib.glob("core/network/**/*.dart")])
    usage = ClientUsage()
    for path in files:
        text = path.read_text(encoding="utf-8")
        rel = path.relative_to(mobile_dir).as_posix()
        for m in _CALL_RE.finditer(text):
            args = _call_text(text, m.start())
            query = tuple(
                k.group("key")
                for q in _QUERY_RE.finditer(args)
                for k in _MAP_KEY_RE.finditer(q.group("body"))
            )
            where = f"{rel}:{_line(text, m.start())}"
            if m.group("path") is not None:
                usage.calls.append(
                    Call(m.group("method"), _template(m.group("path")), query, where)
                )
                continue
            helper = _enclosing_function(text, m.start())
            if helper is None:
                continue
            for h in re.finditer(rf"\b{re.escape(helper)}\s*\(\s*'(?P<path>[^']*)'", text):
                usage.calls.append(
                    Call(
                        m.group("method"),
                        _template(h.group("path")),
                        query,
                        f"{rel}:{_line(text, h.start())}",
                    )
                )
        if "/data/" in rel:
            no_query = _QUERY_RE.sub("", text)
            for k in _MAP_KEY_RE.finditer(no_query):
                _add(usage.written_keys, k.group("key"), rel)
        for k in _READ_RE.finditer(text):
            _add(usage.read_keys, k.group("key"), rel)
        for k in _FIELD_RE.finditer(text):
            _add(usage.read_keys, k.group("key"), rel)
            _add(usage.non_null_reads, k.group("key"), rel)
        for c in _CAST_RE.finditer(text):
            key = c.group("key")
            # `json['k'] is String ? json['k'] as String : fallback` is a guarded read
            guarded = re.search(rf"\[\s*'{key}'\s*\]\s+is\s+", text) is not None
            if c.group("q") is None and c.group("type") != "dynamic" and not guarded:
                _add(usage.non_null_reads, key, rel)
    for enum_file in lib.glob("features/*/domain/entities/*.dart"):
        text = enum_file.read_text(encoding="utf-8")
        if "wireValue" in text and re.search(r"\benum\s+\w+", text):
            usage.enums[enum_file.stem] = [m.group("value") for m in _WIRE_RE.finditer(text)]
    return usage


# --------------------------------------------------------------------------- OpenAPI side


def _resolve(doc: Mapping[str, Any], node: Any) -> Any:
    while isinstance(node, Mapping) and "$ref" in node:
        name = node["$ref"].rsplit("/", 1)[-1]
        node = doc["components"]["schemas"][name]
    return node


def _schemas_under(doc: Mapping[str, Any], node: Any, seen: set[int] | None = None) -> list[Any]:
    """Every object schema reachable from ``node`` (refs, arrays, anyOf, properties)."""
    seen = set() if seen is None else seen
    node = _resolve(doc, node)
    if not isinstance(node, Mapping) or id(node) in seen:
        return []
    seen.add(id(node))
    out = [node] if "properties" in node else []
    for key in ("anyOf", "oneOf", "allOf"):
        for sub in node.get(key, []):
            out += _schemas_under(doc, sub, seen)
    if "items" in node:
        out += _schemas_under(doc, node["items"], seen)
    for prop in node.get("properties", {}).values():
        out += _schemas_under(doc, prop, seen)
    if isinstance(node.get("additionalProperties"), Mapping):
        out += _schemas_under(doc, node["additionalProperties"], seen)
    return out


def _nullable(doc: Mapping[str, Any], prop: Any) -> bool:
    prop = _resolve(doc, prop)
    if not isinstance(prop, Mapping):
        return True
    if prop.get("type") == "null":
        return True
    return any(_nullable(doc, sub) for sub in prop.get("anyOf", []) + prop.get("oneOf", []))


def _match(template: str, path: str) -> bool:
    pattern = "^" + re.sub(r"\\\{[^}]*\\\}", "[^/]+", re.escape(template)) + "$"
    return re.match(pattern, path.replace("{param}", "x")) is not None


@dataclass
class Report:
    operations: list[tuple[str, str, str]]  # (METHOD, openapi path, client source)
    problems: list[str]
    unused_operations: list[tuple[str, str]]
    checked_keys: dict[str, int]


def check(usage: ClientUsage, doc: Mapping[str, Any]) -> Report:
    problems: list[str] = []
    operations: list[tuple[str, str, str]] = []
    used_ops: list[Mapping[str, Any]] = []
    used_pairs: set[tuple[str, str]] = set()
    for call in usage.calls:
        hits = [
            (p, item[call.method])
            for p, item in doc["paths"].items()
            if call.method in item and _match(p, call.path)
        ]
        if not hits:
            problems.append(f"{call.source}: {call.method.upper()} {call.path} is not in openapi")
            continue
        path, op = hits[0]
        operations.append((call.method.upper(), path, call.source))
        used_ops.append(op)
        used_pairs.add((call.method, path))
        declared = {p["name"] for p in op.get("parameters", []) if p.get("in") == "query"}
        for name in call.query:
            if name not in declared:
                problems.append(
                    f"{call.source}: query parameter {name!r} is not declared for "
                    f"{call.method.upper()} {path} (declared: {sorted(declared)})"
                )

    request_props: dict[str, Any] = {}
    response_schemas: list[Any] = []
    for op in used_ops:
        body = op.get("requestBody", {}).get("content", {}).get("application/json", {})
        for schema in _schemas_under(doc, body.get("schema")):
            request_props.update(schema.get("properties", {}))
        for response in op.get("responses", {}).values():
            content = response.get("content", {}).get("application/json", {})
            response_schemas += _schemas_under(doc, content.get("schema"))

    for key, files in sorted(usage.written_keys.items()):
        if key not in request_props:
            problems.append(f"{sorted(files)}: request key {key!r} is in no request schema")

    response_props: dict[str, list[tuple[Mapping[str, Any], Any]]] = {}
    for schema in response_schemas:
        for name, prop in schema.get("properties", {}).items():
            response_props.setdefault(name, []).append((schema, prop))
    for key, files in sorted(usage.read_keys.items()):
        if key not in response_props:
            problems.append(f"{sorted(files)}: response key {key!r} is in no response schema")
    for key, files in sorted(usage.non_null_reads.items()):
        for schema, prop in response_props.get(key, []):
            title = schema.get("title", "?")
            if key not in schema.get("required", []):
                problems.append(f"{sorted(files)}: reads {key!r} as non-null; optional in {title}")
            elif _nullable(doc, prop):
                problems.append(f"{sorted(files)}: reads {key!r} as non-null; nullable in {title}")

    wire_enums = _enum_values(doc)
    for name, values in sorted(usage.enums.items()):
        matches = [allowed for allowed in wire_enums.values() if set(values) == set(allowed)]
        if not matches:
            problems.append(
                f"enum {name}: wire values {values} match no enum of the contract "
                f"({sorted(map(tuple, wire_enums.values()))})"
            )

    unused = sorted(
        (m.upper(), p)
        for p, item in doc["paths"].items()
        for m in item
        if m in HTTP_METHODS and (m, p) not in used_pairs
    )
    return Report(
        operations=sorted(set(operations)),
        problems=list(dict.fromkeys(problems)),  # one schema can be reached from many operations
        unused_operations=unused,
        checked_keys={
            "written": len(usage.written_keys),
            "read": len(usage.read_keys),
            "read_non_null": len(usage.non_null_reads),
            "enums": len(usage.enums),
        },
    )


def _enum_values(doc: Mapping[str, Any]) -> dict[str, list[str]]:
    out: dict[str, list[str]] = {}

    def walk(node: Any, name: str) -> None:
        if isinstance(node, Mapping):
            if "enum" in node and node.get("type") == "string":
                out[name] = list(node["enum"])
            for k, v in node.items():
                walk(v, f"{name}.{k}")
        elif isinstance(node, list):
            for i, v in enumerate(node):
                walk(v, f"{name}[{i}]")

    walk(doc.get("components", {}), "components")
    return out


def load_openapi(path: Path = OPENAPI_PATH) -> dict[str, Any]:
    return json.loads(path.read_text(encoding="utf-8"))


def format_report(report: Report, version: str) -> str:
    lines = [f"OpenAPI {version}: {len(report.operations)} client calls checked"]
    lines += [f"  {m:6} {p:28} <- {src}" for m, p, src in report.operations]
    lines.append(f"keys checked: {report.checked_keys}")
    lines.append(f"operations not used by the client: {report.unused_operations or 'none'}")
    lines.append(f"problems: {len(report.problems)}")
    lines += [f"  - {p}" for p in report.problems]
    return "\n".join(lines)


def main(argv: Iterable[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--mobile", type=Path, default=MOBILE_DIR)
    parser.add_argument("--openapi", type=Path, default=OPENAPI_PATH)
    args = parser.parse_args(list(argv) if argv is not None else None)
    doc = load_openapi(args.openapi)
    report = check(scan(args.mobile), doc)
    print(format_report(report, doc.get("info", {}).get("version", "?")))
    return 1 if report.problems else 0


if __name__ == "__main__":
    sys.exit(main())
