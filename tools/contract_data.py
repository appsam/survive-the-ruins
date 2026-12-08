"""Read the approved JSON blocks and provide their validation primitives."""

import hashlib
import json
import math
from collections.abc import Collection
from dataclasses import dataclass
from pathlib import Path
from typing import Final

type Json = str | int | float | bool | None | list[Json] | dict[str, Json]
type Record = dict[str, Json]
type Index = dict[str, Record]

SOURCE_NAMES: Final = (
    "achievements.json", "content.json", "loot.json", "map-buildings.json",
    "map-loot-site-refs.json", "map-nodes.json", "products.json", "recipes.json",
    "repair.json", "rules.json", "validation.json",
)


@dataclass(frozen=True, slots=True)
class ContractError(Exception):
    location: str
    reason: str

    def __str__(self) -> str:
        return f"{self.location}: {self.reason}"


def require(condition: bool, location: str, reason: str) -> None:
    if not condition:
        raise ContractError(location, reason)


def record(value: Json, location: str) -> Record:
    if not isinstance(value, dict):
        raise ContractError(location, "expected an object")
    return value


def array(value: Json, location: str) -> list[Json]:
    if not isinstance(value, list):
        raise ContractError(location, "expected an array")
    return value


def string(value: Json, location: str) -> str:
    if not isinstance(value, str) or not value.strip():
        raise ContractError(location, "expected a nonempty string")
    return value


def integer(value: Json, location: str) -> int:
    if not isinstance(value, int) or isinstance(value, bool):
        raise ContractError(location, "expected an integer")
    return value


def rows(document: Record, field: str) -> list[Record]:
    return [record(value, f"{field}[{i}]") for i, value in enumerate(array(document.get(field), field))]


def indexed(records: list[Record], field: str, location: str) -> Index:
    result: Index = {}
    for row in records:
        key = string(row.get(field), f"{location}.{field}")
        require(key not in result, location, f"duplicate {field} {key}")
        result[key] = row
    return result


def reference(value: Json, allowed: Collection[str], location: str) -> str:
    key = string(value, location)
    require(key in allowed, location, f"unknown or ineligible reference {key}")
    return key


def _decode(raw: bytes, location: str) -> Record:
    def unique_pairs(pairs: list[tuple[str, Json]]) -> Record:
        result: Record = {}
        for key, value in pairs:
            require(key not in result, location, f"duplicate JSON key {key}")
            result[key] = value
        return result

    def finite_float(token: str) -> float:
        value = float(token)
        require(math.isfinite(value), location, f"invalid JSON number {token}")
        return value

    try:
        decoded: Json = json.loads(
            raw.decode("utf-8"), object_pairs_hook=unique_pairs,
            parse_float=finite_float, parse_constant=finite_float,
        )
    except (json.JSONDecodeError, UnicodeDecodeError) as error:
        raise ContractError(location, str(error)) from error
    return record(decoded, location)


def load_sources(spec: Path) -> Index:
    manifest_path = spec / "data-sources.json"
    manifest = _decode(manifest_path.read_bytes(), manifest_path.name)
    require(manifest.get("contract") == "STR-CONTRACT", manifest_path.name, "unexpected contract")
    entries = indexed(rows(manifest, "files"), "file", manifest_path.name)
    require(set(entries) == set(SOURCE_NAMES), manifest_path.name, "expected all 11 source blocks")

    sources: Index = {}
    for filename in SOURCE_NAMES:
        raw = (spec / "data" / filename).read_bytes()
        entry = entries[filename]
        require(len(raw) == entry.get("byteLength"), filename, "source byte length differs from manifest")
        require(hashlib.sha256(raw).hexdigest() == entry.get("sha256"), filename, "source SHA-256 differs from manifest")
        data = _decode(raw, filename)
        versions = {k: v for k, v in data.items() if k.endswith("Version")}
        require(versions == entry.get("versions"), filename, "source versions differ from manifest")
        sources[filename] = data
    return sources
