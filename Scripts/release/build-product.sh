#!/bin/bash
set -euo pipefail

usage() {
  echo "usage: $0 PRODUCT VERSION OUTPUT_DIR [--dry-run]" >&2
  exit 64
}

[[ $# -ge 3 ]] || usage
product=$1
version=$2
output_dir=$3
dry_run=${4:-}
repo_root=$(cd "$(dirname "$0")/../.." && pwd)
plan=$(python3 "$repo_root/Scripts/release/release.py" plan --product "$product" --version "$version")
read_plan() { python3 -c 'import json,sys; print(json.load(sys.stdin)[sys.argv[1]])' "$1" <<<"$plan"; }
scheme=$(read_plan scheme)
build=$(read_plan build)
project_flag=$(read_plan project_flag)
project=$(read_plan project)
app_name=$(read_plan app_name)
bundle_id=$(read_plan bundle_id)
filename=$(read_plan filename)

archive="$output_dir/$product.xcarchive"
exported="$output_dir/export"
derived_data="$output_dir/DerivedData"
app="$exported/$app_name"
zip="$output_dir/$filename"
export_options="$output_dir/ExportOptions.plist"

commands=(
  "xcodebuild $project_flag '$project' -scheme '$scheme' -configuration Release -archivePath '$archive' -derivedDataPath '$derived_data' MARKETING_VERSION='$version' CURRENT_PROJECT_VERSION='$build' -onlyUsePackageVersionsFromResolvedFile DEVELOPMENT_TEAM=7XRF3J9RS4 CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY='Developer ID Application' archive"
  "xcodebuild -exportArchive -archivePath '$archive' -exportPath '$exported' -exportOptionsPlist '$export_options'"
  "ditto -c -k --sequesterRsrc --keepParent '$app' '$output_dir/notarization.zip'"
  "xcrun notarytool submit '$output_dir/notarization.zip' --keychain-profile DialRelease --wait"
  "xcrun stapler staple '$app'"
  "ditto -c -k --sequesterRsrc --keepParent '$app' '$zip'"
  "codesign --verify --deep --strict --verbose=2 '$app'"
  "codesign -dv --verbose=4 '$app' 2>&1 | grep 'Authority=Developer ID Application:'"
  "spctl --assess --type execute --verbose=2 '$app'"
  "xcrun stapler validate '$app'"
)
if [[ $dry_run == --dry-run ]]; then
  printf '%s\n' "${commands[@]}"
  exit 0
elif [[ -n $dry_run ]]; then
  usage
fi

mkdir -p "$output_dir"
cat >"$export_options" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>developer-id</string>
  <key>signingStyle</key><string>manual</string>
  <key>teamID</key><string>7XRF3J9RS4</string>
  <key>signingCertificate</key><string>Developer ID Application</string>
  <key>stripSwiftSymbols</key><true/>
</dict></plist>
PLIST

cd "$repo_root"
xcodebuild "$project_flag" "$project" -scheme "$scheme" -configuration Release \
  -archivePath "$archive" -derivedDataPath "$derived_data" MARKETING_VERSION="$version" CURRENT_PROJECT_VERSION="$build" \
  -onlyUsePackageVersionsFromResolvedFile DEVELOPMENT_TEAM=7XRF3J9RS4 CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY="Developer ID Application" archive
xcodebuild -exportArchive -archivePath "$archive" -exportPath "$exported" -exportOptionsPlist "$export_options"
python3 Scripts/release/release.py verify-app "$app" --bundle-id "$bundle_id" --version "$version"

# Notarize an exact copy of the signed app, then staple the ticket before making the public archive.
ditto -c -k --sequesterRsrc --keepParent "$app" "$output_dir/notarization.zip"
xcrun notarytool submit "$output_dir/notarization.zip" --keychain-profile DialRelease --wait
xcrun stapler staple "$app"
rm -f "$output_dir/notarization.zip"
rm -f "$zip"
ditto -c -k --sequesterRsrc --keepParent "$app" "$zip"

codesign --verify --deep --strict --verbose=2 "$app"
identity=$(codesign -dv --verbose=4 "$app" 2>&1)
grep -q '^Authority=Developer ID Application:' <<<"$identity"
spctl --assess --type execute --verbose=2 "$app"
xcrun stapler validate "$app"
python3 Scripts/release/release.py verify-app "$app" --bundle-id "$bundle_id" --version "$version"
