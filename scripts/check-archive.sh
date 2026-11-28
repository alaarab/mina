#!/usr/bin/env bash
set -euo pipefail

fail() {
    printf 'Error: %s\n' "$*" >&2
    exit 1
}

require_project_build_number=false
if [[ ${1:-} == --project-build-number ]]; then
    require_project_build_number=true
    shift
fi
if [[ $# -ne 1 || $1 == -* ]]; then
    fail "Usage: $0 [--project-build-number] <archive-path>"
fi

project="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/project.yml"
app="$1/Products/Applications/Mina.app"
widgets="$app/PlugIns/MinaWidgets.appex"
watch="$app/Watch/MinaWatch.app"

project_version() {
    local setting="$1" value
    value=$(sed -nE "s/^    $setting:[[:space:]]*[\"']?([0-9]+(\.[0-9]+)*)[\"']?[[:space:]]*(#.*)?$/\1/p" "$project")
    [[ -n "$value" && "$value" != *$'\n'* ]] || fail "$project must define one $setting"
    printf '%s\n' "$value"
}

plist_value() {
    local bundle="$1" key="$2" type="$3" value
    [[ -f "$bundle/Info.plist" ]] || fail "Missing $bundle/Info.plist"
    value=$(plutil -extract "$key" raw -expect "$type" -o - "$bundle/Info.plist" 2>&1) ||
        fail "$bundle/Info.plist: cannot read $key as $type ($value)"
    printf '%s\n' "$value"
}

expect_value() {
    local bundle="$1" key="$2" type="$3" expected="$4" actual
    actual=$(plist_value "$bundle" "$key" "$type")
    [[ "$actual" == "$expected" ]] ||
        fail "$bundle/Info.plist: $key is '$actual' (expected '$expected')"
}

for bundle in "$app" "$widgets" "$watch"; do
    [[ -d "$bundle" ]] || fail "Missing archive bundle $bundle"
done

marketing_version=$(project_version MARKETING_VERSION)
if [[ "$require_project_build_number" == true ]]; then
    build_version=$(project_version CURRENT_PROJECT_VERSION)
else
    # release.py assigns a separate build number for each upload.
    build_version=$(plist_value "$app" CFBundleVersion string)
fi
[[ "$build_version" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]] || fail "Invalid build number '$build_version'"
for bundle in "$app" "$widgets" "$watch"; do
    expect_value "$bundle" CFBundleShortVersionString string "$marketing_version"
    expect_value "$bundle" CFBundleVersion string "$build_version"
done
expect_value "$app" ITSAppUsesNonExemptEncryption bool false

for bundle in "$app" "$widgets"; do
    [[ -f "$bundle/PrivacyInfo.xcprivacy" ]] || fail "Missing $bundle/PrivacyInfo.xcprivacy"
done

printf 'Archive %s (%s): app, widget, watch, encryption and privacy manifests pass\n' \
    "$marketing_version" "$build_version"
