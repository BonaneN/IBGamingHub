#!/usr/bin/env bash
# Builds the website (Flutter web) into public/, keeping the owner pages and the Android file that live there.
set -euo pipefail
cd "$(dirname "$0")/../.."
flutter build web --release
cd backend
keep=$(mktemp -d)
for f in predictions admin ibg-hub.apk; do [ -e "public/$f" ] && cp -r "public/$f" "$keep/"; done
rm -rf public && mkdir public
cp -r ../build/web/. public/
cp -r "$keep"/. public/
rm -rf "$keep"
echo "Website is in backend/public"
