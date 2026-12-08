#!/bin/sh
set -eu

project_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$project_dir"

swift build --configuration release --disable-automatic-resolution
bin_dir=$(swift build --configuration release --show-bin-path)

dist_dir="$project_dir/.build/dist"
app="$dist_dir/输入法锁定.app"
signing_identity=${INPUT_SOURCE_LOCK_SIGNING_IDENTITY:--}
mkdir -p "$dist_dir"
staging_dir=$(mktemp -d "$dist_dir/.staging.XXXXXX")
staged_app="$staging_dir/输入法锁定.app"
previous_app="$staging_dir/previous.app"

cleanup() {
    if [ -e "$previous_app" ] && [ ! -e "$app" ]; then
        mv "$previous_app" "$app" || return
    fi
    rm -r "$staging_dir"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

mkdir -p "$staged_app/Contents/MacOS" "$staged_app/Contents/Resources"
install -m 755 "$bin_dir/input-source-lock" "$staged_app/Contents/MacOS/input-source-lock"
install -m 644 "$project_dir/Info.plist" "$staged_app/Contents/Info.plist"
install -m 644 "$project_dir/Resources/AppIcon.icns" "$staged_app/Contents/Resources/AppIcon.icns"
install -m 644 "$project_dir/LICENSE" "$staged_app/Contents/Resources/LICENSE"
codesign --force --sign "$signing_identity" "$staged_app"
codesign --verify --strict "$staged_app"
if [ -e "$app" ]; then
    mv "$app" "$previous_app"
fi
mv "$staged_app" "$app"
# Update the bundle timestamp so Launch Services picks up changed artwork.
touch -m "$app"
printf '%s\n' "$app"
