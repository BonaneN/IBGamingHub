#!/usr/bin/env bash
# Builds the Android app and puts it where the website serves it:  scripts/build_apk.sh https://your-site.vercel.app
set -euo pipefail
site="${1:?Give your website address, e.g. https://ib-hub.vercel.app}"
site="${site%/}"
cd "$(dirname "$0")/../.."
flutter build apk --release --target-platform android-arm,android-arm64 --dart-define=IBG_API="$site/api/rpc"
cp build/app/outputs/flutter-apk/app-release.apk backend/public/ibg-hub.apk
ls -lh backend/public/ibg-hub.apk
