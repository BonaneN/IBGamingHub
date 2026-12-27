#!/usr/bin/env bash
# Deploys the site to Cloudflare Pages (https://ibg-hub.pages.dev): backend/public + the /api front door -> edge/dist.
set -euo pipefail
cd "$(dirname "$0")"
rm -rf dist && mkdir dist
cp -r ../backend/public/. dist/
cp _headers _routes.json _worker.js dist/
exec npx --yes wrangler@4 pages deploy dist --project-name ibg-hub --branch main --commit-dirty=true "$@"
