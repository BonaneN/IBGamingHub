#!/usr/bin/env bash
# Deploys the site to Cloudflare: copies backend/public (+ headers) into edge/dist, then wrangler deploy.
set -euo pipefail
cd "$(dirname "$0")"
rm -rf dist && mkdir dist
cp -r ../backend/public/. dist/
cp _headers dist/_headers
exec npx --yes wrangler@4 deploy "$@"
