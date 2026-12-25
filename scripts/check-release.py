#!/usr/bin/env python3
"""Check the release inputs without Xcode or App Store Connect credentials."""

import ast
import json
from pathlib import Path
import plistlib
import re
import struct
import sys
from urllib.parse import urlsplit
from xml.parsers.expat import ExpatError

from store_copy import LIMITS, listing_field, newest_release


ROOT = Path(__file__).resolve().parents[1]
URL_FIELDS = ("Support URL", "Marketing URL", "Privacy Policy URL")
VERSION_KEYS = {
    "CFBundleShortVersionString": "MARKETING_VERSION",
    "CFBundleVersion": "CURRENT_PROJECT_VERSION",
}


def read_text(path, errors):
    try:
        return (ROOT / path).read_text(encoding="utf-8")
    except (OSError, UnicodeError) as error:
        errors.append(f"{path}: {error}")
        return None


def check_length(value, limit, label, errors):
    if not value.strip():
        errors.append(f"{label} is empty")
    if len(value) > limit:
        errors.append(f"{label} is {len(value)} characters (limit {limit})")


def is_https(value):
    try:
        url = urlsplit(value)
        return url.scheme == "https" and bool(url.hostname) and not any(c.isspace() for c in value)
    except ValueError:
        return False


def uploader_literals(source):
    """Inspect the uploader's literal values without running its API calls."""
    tree = ast.parse(source, filename="scripts/asc-fill.py")
    fields = {}
    for statement in tree.body:
        if not isinstance(statement, ast.Assign) or not isinstance(statement.value, ast.Dict):
            continue
        if any(isinstance(target, ast.Name) and target.id in ("attrs", "iattrs")
               for target in statement.targets):
            fields.update(
                (key.value, value.value)
                for key, value in zip(statement.value.keys, statement.value.values)
                if isinstance(key, ast.Constant) and isinstance(value, ast.Constant)
            )

    for node in ast.walk(tree):
        if not isinstance(node, ast.Call) or not isinstance(node.func, ast.Name):
            continue
        if node.func.id != "call" or len(node.args) != 3:
            continue
        method, endpoint, payload = node.args
        if not (isinstance(method, ast.Constant) and method.value == "POST"
                and isinstance(endpoint, ast.Constant) and endpoint.value == "/appInfoLocalizations"):
            continue
        for keyword in ast.walk(payload):
            if isinstance(keyword, ast.keyword) and keyword.arg == "name":
                if isinstance(keyword.value, ast.Constant):
                    fields["name"] = keyword.value.value
    return fields


def check_listing(errors):
    path = "docs/store/listing.md"
    listing = read_text(path, errors)
    if listing is None:
        return
    fields = {}
    for field in (*LIMITS, *URL_FIELDS):
        try:
            value = fields[field] = listing_field(listing, field)
        except ValueError as error:
            errors.append(f"{path}: {error}")
            continue
        if field in LIMITS:
            check_length(value, LIMITS[field], f"{path}: {field}", errors)
        elif not is_https(value):
            errors.append(f"{path}: {field} must be an HTTPS URL")

    uploader = read_text("scripts/asc-fill.py", errors)
    if uploader is None:
        return
    try:
        literals = uploader_literals(uploader)
    except SyntaxError as error:
        errors.append(str(error))
        return
    for field, key in zip(("Name", "Subtitle", *URL_FIELDS),
                          ("name", "subtitle", "supportUrl", "marketingUrl", "privacyPolicyUrl")):
        if field in fields and literals.get(key) != fields[field]:
            errors.append(f"scripts/asc-fill.py: {key} must match {path}'s {field} ({fields[field]!r})")


def project_entries(text):
    """Index Mina's indented mapping keys. Skip sequences and other YAML syntax."""
    entries = {}
    parents = []
    for line in text.splitlines():
        match = re.fullmatch(r"( *)([\w.-]+):(?:[ \t]+(.*))?", line.rstrip())
        if not match:
            continue
        indent, key, value = match.groups()
        depth = len(indent)
        while parents and parents[-1][0] >= depth:
            parents.pop()
        path = tuple(parent for _, parent in parents) + (key,)
        entries[path] = re.sub(r"(?:^|\s+)#.*", "", value or "").strip()
        if not entries[path]:
            parents.append((depth, key))
    return entries


def unquote(value):
    if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
        return value[1:-1]
    return value


def check_project(errors):
    text = read_text("project.yml", errors)
    if text is None:
        return None
    entries = project_entries(text)
    project_settings = ("settings", "base")
    version = unquote(entries.get((*project_settings, "MARKETING_VERSION"), ""))
    build = unquote(entries.get((*project_settings, "CURRENT_PROJECT_VERSION"), ""))
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version):
        errors.append("project.yml: MARKETING_VERSION must be X.Y.Z")
    if not re.fullmatch(r"[0-9]+(?:\.[0-9]+){0,2}", build):
        errors.append("project.yml: CURRENT_PROJECT_VERSION must be a build number")

    for path in entries:
        if len(path) != 2 or path[0] != "targets":
            continue
        _, target = path
        properties = (*path, "info", "properties")
        settings = (*path, "settings", "base")
        # Xcode fills both version keys from the inherited settings for test bundles.
        generated = (
            entries.get((*path, "type")) in ("bundle.unit-test", "bundle.ui-testing")
            and entries.get((*settings, "GENERATE_INFOPLIST_FILE")) == "YES"
            and (*settings, "INFOPLIST_FILE") not in entries
            and (*path, "info") not in entries
        )
        for key, setting in VERSION_KEYS.items():
            expected = f"$({setting})"
            value = unquote(entries.get((*properties, key), expected if generated else ""))
            if value != expected:
                errors.append(f"project.yml: {target} {key} must use {expected}")
            if (*settings, setting) in entries:
                errors.append(f"project.yml: {target} must inherit {setting} from the project")
            override = (*settings, f"INFOPLIST_KEY_{key}")
            if override in entries and unquote(entries[override]) != expected:
                errors.append(f"project.yml: {target} {override[-1]} must use {expected}")

    app = ("targets", "Mina", "info", "properties")
    if entries.get((*app, "ITSAppUsesNonExemptEncryption")) != "false":
        errors.append("project.yml: Mina ITSAppUsesNonExemptEncryption must be false")
    for key in ("NSCameraUsageDescription", "NSMicrophoneUsageDescription",
                "NSSpeechRecognitionUsageDescription", "NSAlarmKitUsageDescription",
                "NSPhotoLibraryAddUsageDescription"):
        value = entries.get((*app, key), "")
        if not unquote(value).strip() or value.lower() in ("null", "~", "false", "true", "[]", "{}"):
            errors.append(f"project.yml: Mina {key} must be a non-empty usage string")
    return version


def check_changelog(version, errors):
    text = read_text("CHANGELOG.md", errors)
    if text is None:
        return
    try:
        heading, whats_new = newest_release(text)
    except ValueError as error:
        errors.append(f"CHANGELOG.md: {error}")
        return
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", heading):
        errors.append(f"CHANGELOG.md: newest release heading must be X.Y.Z (found {heading!r})")
    elif version and heading != version:
        errors.append(f"CHANGELOG.md: newest release {heading} does not match MARKETING_VERSION {version}")
    check_length(whats_new, 4000, "CHANGELOG.md: What's New from release bullets", errors)


def check_schema_list(errors):
    """The owner compares iCloud's Production with this list, by hand and once a year."""
    model = read_text("Mina/Data/MinaModel.swift", errors)
    page = read_text("docs/TESTFLIGHT.md", errors)
    if model is None or page is None:
        return
    for record, properties in (("Baby", "baby"), ("LogEntry", "entry")):
        block = re.search(rf"^ *{properties}\.properties = \[(.*?)^ *\]", model, re.M | re.S)
        listed = re.search(rf"- `CD_{record}`:(.*?)^ *- ", page, re.M | re.S)
        if not block or not listed:
            errors.append(f"docs/TESTFLIGHT.md: no list of the fields of CD_{record}")
            continue
        fields = set(re.findall(r'attribute\("(\w+)"', block[1])) | ({"baby"} if record == "LogEntry" else set())
        named = set(re.findall(r"`CD_(\w+)`", listed[1]))
        if fields != named:
            errors.append(f"docs/TESTFLIGHT.md: CD_{record} differs from Mina/Data/MinaModel.swift in {', '.join(sorted(fields ^ named))}")


def check_privacy_manifest(path, errors):
    try:
        with (ROOT / path).open("rb") as manifest:
            data = plistlib.load(manifest)
    except (OSError, ValueError, ExpatError, plistlib.InvalidFileException) as error:
        errors.append(f"{path}: cannot read privacy manifest ({error})")
        return
    if not isinstance(data, dict) or data.get("NSPrivacyTracking") is not False:
        errors.append(f"{path}: NSPrivacyTracking must be false")


def check_icon(path, errors):
    try:
        contents = json.loads((ROOT / path / "Contents.json").read_text(encoding="utf-8"))
        filename = next(image["filename"] for image in contents["images"]
                        if image.get("size") == "1024x1024" and image.get("filename"))
        if Path(filename).name != filename:
            raise ValueError("icon filename must be inside its app icon set")
        icon = ROOT / path / filename
        with icon.open("rb") as png:
            header = png.read(33)
    except (OSError, ValueError, KeyError, TypeError, AttributeError, StopIteration) as error:
        detail = str(error) or "no 1024x1024 icon assigned in Contents.json"
        errors.append(f"{path}: cannot read app icon ({detail})")
        return
    label = icon.relative_to(ROOT)
    if len(header) != 33 or header[:16] != b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR":
        errors.append(f"{label}: expected a PNG with an IHDR chunk")
        return
    width, height, _, color_type = struct.unpack_from(">IIBB", header, 16)
    if (width, height) != (1024, 1024):
        errors.append(f"{label}: expected 1024x1024 pixels (found {width}x{height})")
    if color_type in (4, 6):
        errors.append(f"{label}: PNG must have no alpha channel")


def main():
    errors = []
    check_listing(errors)
    version = check_project(errors)
    check_changelog(version, errors)
    check_schema_list(errors)
    for path in ("Mina/Resources/PrivacyInfo.xcprivacy", "MinaWidgets/PrivacyInfo.xcprivacy"):
        check_privacy_manifest(path, errors)
    if not (ROOT / "docs/privacy.html").is_file():
        errors.append("docs/privacy.html: published privacy policy file is missing")
    for path in ("Mina/Resources/Assets.xcassets", "MinaWatch/Assets.xcassets"):
        check_icon(f"{path}/AppIcon.appiconset", errors)

    if errors:
        for error in errors:
            print(f"Error: {error}", file=sys.stderr)
        return 1
    print(f"Release {version}: store copy, changelog, bundle settings, privacy and app icons pass")
    return 0


if __name__ == "__main__":
    sys.exit(main())
