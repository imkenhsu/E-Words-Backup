#!/bin/zsh
set -euo pipefail

project_dir="${0:A:h}"
app_dir="$project_dir/build/BrowserPage.app"
macos_dir="$app_dir/Contents/MacOS"
resources_dir="$app_dir/Contents/Resources"
archive_path="$project_dir/../output/qieman-post-details.html"
icon_source="$project_dir/Assets/AppIcon.svg"
iconset_dir="$project_dir/build/AppIcon.iconset"
asset_catalog_dir="$project_dir/build/Assets.xcassets"
app_icon_dir="$asset_catalog_dir/AppIcon.appiconset"
asset_info_plist="$project_dir/build/asset-info.plist"

mkdir -p "$macos_dir" "$resources_dir"
if [[ ! -f "$archive_path" ]]; then
  print -u2 "Missing archive: $archive_path"
  exit 1
fi
if [[ ! -f "$icon_source" ]]; then
  print -u2 "Missing icon source: $icon_source"
  exit 1
fi
cp "$project_dir/Info.plist" "$app_dir/Contents/Info.plist"
cp "$archive_path" "$resources_dir/qieman-post-details.html"
mkdir -p "$iconset_dir"
mkdir -p "$app_icon_dir"
cp "$project_dir/Assets/AppIconContents.json" "$app_icon_dir/Contents.json"
for size in 16 32 128 256 512; do
  sips -s format png -z "$size" "$size" "$icon_source" --out "$iconset_dir/icon_${size}x${size}.png" >/dev/null
  doubled_size=$((size * 2))
  sips -s format png -z "$doubled_size" "$doubled_size" "$icon_source" --out "$iconset_dir/icon_${size}x${size}@2x.png" >/dev/null
done
cp "$iconset_dir"/*.png "$app_icon_dir/"
iconutil -c icns "$iconset_dir" -o "$resources_dir/AppIcon.icns"
xcrun actool \
  --compile "$resources_dir" \
  --platform macosx \
  --minimum-deployment-target 13.0 \
  --app-icon AppIcon \
  --output-partial-info-plist "$asset_info_plist" \
  "$asset_catalog_dir"
/usr/libexec/PlistBuddy -c "Merge $asset_info_plist" "$app_dir/Contents/Info.plist"

swiftc \
  -parse-as-library \
  -framework AppKit \
  -framework WebKit \
  "$project_dir/BrowserPage.swift" \
  -o "$macos_dir/BrowserPage"

codesign --force --sign - "$app_dir" >/dev/null
printf 'Built: %s\n' "$app_dir"
