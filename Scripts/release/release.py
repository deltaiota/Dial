#!/usr/bin/env python3
"""Release planning and artifact/appcast policy checks for Dial products."""

from __future__ import annotations

import argparse
import json
import os
import plistlib
import re
import sys
import urllib.parse
import xml.etree.ElementTree as ET
from dataclasses import asdict, dataclass
from pathlib import Path

REPOSITORY = "deltaiota/Dial"
SEMVER = r"(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)"
SPARKLE_NS = "http://www.andymatuschak.org/xml-namespaces/sparkle"


@dataclass(frozen=True)
class Product:
    key: str
    tag_prefix: str
    scheme: str
    project_flag: str
    project: str
    app_name: str
    bundle_id: str
    asset_prefix: str
    feed_asset: str
    config_path: str

    def plan(self, version: str) -> dict[str, str | bool]:
        tag = f"{self.tag_prefix}{version}"
        filename = f"{self.asset_prefix}-{version}.zip"
        feed_url = (
            f"https://github.com/{REPOSITORY}/releases/latest/download/appcast.xml"
            if self.key == "dial"
            else f"https://github.com/{REPOSITORY}/releases/download/feeds/{self.feed_asset}"
        )
        return {
            **asdict(self),
            "version": version,
            # Development builds shipped with CFBundleVersion 1, even for 0.x.
            "build": f"{int(version.split('.')[0]) + 2}.{version.split('.', 1)[1]}",
            "tag": tag,
            "filename": filename,
            "download_url": f"https://github.com/{REPOSITORY}/releases/download/{tag}/{filename}",
            "feed_url": feed_url,
            "is_main": self.key == "dial",
        }


PRODUCTS = {
    product.key: product
    for product in (
        Product("dial", "v", "Dial", "-workspace", "Dial.xcworkspace", "Dial.app", "d.iota.Dial", "Dial", "appcast.xml", "Config/Updates.plist"),
        Product("phonebook", "phonebook-v", "DialCommonAdapter", "-workspace", "Dial.xcworkspace", "The Phonebook.app", "d.iota.Dial.CommonAdapter", "The-Phonebook", "phonebook.xml", "Adapters/Common/Config/Updates.plist"),
        Product("krita", "krita-v", "DialKritaAdapter", "-workspace", "Dial.xcworkspace", "Dial Krita Adapter.app", "d.iota.Dial.KritaAdapter", "Dial-Krita-Adapter", "krita.xml", "Adapters/Krita/Config/Updates.plist"),
        Product("resolve", "resolve-v", "DialResolveAdapter", "-workspace", "Dial.xcworkspace", "Dial Resolve Adapter.app", "d.iota.Dial.ResolveAdapter", "Dial-Resolve-Adapter", "resolve.xml", "Adapters/Resolve/Config/Updates.plist"),
    )
}


def stable_version(value: str) -> str:
    if not re.fullmatch(SEMVER, value):
        raise ValueError(f"only stable MAJOR.MINOR.PATCH versions are publishable: {value!r}")
    return value


def plan_for_tag(tag: str) -> dict[str, str | bool]:
    for product in sorted(PRODUCTS.values(), key=lambda item: len(item.tag_prefix), reverse=True):
        match = re.fullmatch(re.escape(product.tag_prefix) + f"({SEMVER})", tag)
        if match:
            return product.plan(match.group(1))
    raise ValueError(f"tag does not identify a stable Dial product release: {tag!r}")


def plan_for_product(product: str, version: str) -> dict[str, str | bool]:
    try:
        selected = PRODUCTS[product]
    except KeyError as error:
        raise ValueError(f"unknown product: {product!r}") from error
    return selected.plan(stable_version(version))


def emit_github_output(plan: dict[str, str | bool], destination: Path) -> None:
    with destination.open("a", encoding="utf-8") as output:
        for key, value in plan.items():
            output.write(f"{key}={str(value).lower() if isinstance(value, bool) else value}\n")


def verify_configs(root: Path) -> None:
    for product in PRODUCTS.values():
        path = root / product.config_path
        with path.open("rb") as plist_file:
            config = plistlib.load(plist_file)
        expected_feed = product.plan("0.0.0")["feed_url"]
        if config.get("SUFeedURL") != expected_feed:
            raise ValueError(f"{path} points at another product's feed")
        if config.get("SURequireSignedFeed") is not True:
            raise ValueError(f"{path} must require a signed feed")
        if config.get("SUVerifyUpdateBeforeExtraction") is not True:
            raise ValueError(f"{path} must verify updates before extraction")


def verify_app(app: Path, expected_bundle_id: str, expected_version: str) -> None:
    info_path = app / "Contents" / "Info.plist"
    if not app.is_dir() or not info_path.is_file():
        raise ValueError(f"missing application Info.plist: {info_path}")
    with info_path.open("rb") as info_file:
        info = plistlib.load(info_file)
    actual_id = info.get("CFBundleIdentifier")
    actual_version = info.get("CFBundleShortVersionString")
    if actual_id != expected_bundle_id:
        raise ValueError(f"bundle identifier mismatch: expected {expected_bundle_id}, got {actual_id}")
    if actual_version != expected_version:
        raise ValueError(f"bundle version mismatch: expected {expected_version}, got {actual_version}")


def verify_appcast(path: Path, plan: dict[str, str | bool]) -> None:
    raw = path.read_text(encoding="utf-8")
    if "sparkle-signatures:" not in raw:
        raise ValueError("appcast is not signed")
    root = ET.fromstring(raw)
    enclosures = root.findall("./channel/item/enclosure")
    if len(enclosures) != 1:
        raise ValueError(f"expected exactly one enclosure, found {len(enclosures)}")
    enclosure = enclosures[0]
    if enclosure.get("url") != plan["download_url"]:
        raise ValueError(f"unexpected enclosure URL: {enclosure.get('url')!r}")
    if not enclosure.get(f"{{{SPARKLE_NS}}}edSignature"):
        raise ValueError("enclosure has no EdDSA signature")
    build_versions = root.findall(f"./channel/item/{{{SPARKLE_NS}}}version")
    if len(build_versions) != 1 or build_versions[0].text != plan["build"]:
        actual = build_versions[0].text if build_versions else None
        raise ValueError(f"unexpected build version: {actual!r}")
    short_versions = root.findall(f"./channel/item/{{{SPARKLE_NS}}}shortVersionString")
    if len(short_versions) != 1 or short_versions[0].text != plan["version"]:
        actual = short_versions[0].text if short_versions else None
        raise ValueError(f"unexpected short version: {actual!r}")
    filename = urllib.parse.unquote(urllib.parse.urlparse(enclosure.get("url", "")).path).rsplit("/", 1)[-1]
    if filename != plan["filename"]:
        raise ValueError(f"cross-product enclosure rejected: {filename!r}")


def catalog(plan: dict[str, str | bool]) -> dict[str, object]:
    result: dict[str, object] = {
        "product": str(plan["key"]),
        "version": str(plan["version"]),
        "tag": str(plan["tag"]),
        "bundleIdentifier": str(plan["bundle_id"]),
        "downloadURL": str(plan["download_url"]),
        "feedURL": str(plan["feed_url"]),
    }
    if plan["key"] != "dial":
        result["catalogPatch"] = {
            "id": str(plan["bundle_id"]),
            "release": {"version": str(plan["version"]), "asset": str(plan["filename"])},
        }
    return result


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    subparsers = parser.add_subparsers(dest="command", required=True)
    plan_parser = subparsers.add_parser("plan")
    source = plan_parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--tag")
    source.add_argument("--product", choices=PRODUCTS)
    plan_parser.add_argument("--version")
    plan_parser.add_argument("--github-output", type=Path)

    app_parser = subparsers.add_parser("verify-app")
    app_parser.add_argument("app", type=Path)
    app_parser.add_argument("--bundle-id", required=True)
    app_parser.add_argument("--version", required=True)

    appcast_parser = subparsers.add_parser("verify-appcast")
    appcast_parser.add_argument("appcast", type=Path)
    appcast_parser.add_argument("--product", choices=PRODUCTS, required=True)
    appcast_parser.add_argument("--version", required=True)

    catalog_parser = subparsers.add_parser("catalog")
    catalog_parser.add_argument("--product", choices=PRODUCTS, required=True)
    catalog_parser.add_argument("--version", required=True)
    catalog_parser.add_argument("--output", type=Path, required=True)

    key_parser = subparsers.add_parser("verify-public-key")
    key_parser.add_argument("plist", type=Path, nargs="+")

    config_parser = subparsers.add_parser("verify-config")
    config_parser.add_argument("--root", type=Path, default=Path("."))
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    try:
        if args.command == "plan":
            if args.tag:
                plan = plan_for_tag(args.tag)
            else:
                if not args.version:
                    raise ValueError("--version is required with --product")
                plan = plan_for_product(args.product, args.version)
            print(json.dumps(plan, indent=2, sort_keys=True))
            if args.github_output:
                emit_github_output(plan, args.github_output)
        elif args.command == "verify-app":
            verify_app(args.app, args.bundle_id, stable_version(args.version))
        elif args.command == "verify-appcast":
            verify_appcast(args.appcast, plan_for_product(args.product, args.version))
        elif args.command == "catalog":
            data = catalog(plan_for_product(args.product, args.version))
            args.output.parent.mkdir(parents=True, exist_ok=True)
            args.output.write_text(json.dumps(data, indent=2, sort_keys=True) + "\n", encoding="utf-8")
        elif args.command == "verify-config":
            verify_configs(args.root)
        elif args.command == "verify-public-key":
            expected = os.environ.get("SPARKLE_PUBLIC_ED_KEY")
            if not expected:
                raise ValueError("SPARKLE_PUBLIC_ED_KEY is empty")
            for path in args.plist:
                with path.open("rb") as plist_file:
                    actual = plistlib.load(plist_file).get("SUPublicEDKey")
                if actual != expected.strip():
                    raise ValueError(f"SPARKLE_PUBLIC_ED_KEY does not match {path}")
        return 0
    except (OSError, ValueError, ET.ParseError) as error:
        print(f"release.py: {error}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
