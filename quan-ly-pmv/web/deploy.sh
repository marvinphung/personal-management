#!/usr/bin/env bash
# Builds here and runs the container on the server: ./deploy.sh user@host
set -euo pipefail
cd "$(dirname "$0")"
host=${1:?Usage: ./deploy.sh user@host}
npm run build
ssh "$host" 'mkdir -p -m 700 ~/pmv-calendar'
# The server keeps its own .env; it is never copied or replaced from here.
tar cz package.json Dockerfile compose.yaml account.sh dist dist-server |
  ssh "$host" 'cd ~/pmv-calendar && rm -rf dist dist-server && tar xz && docker compose up -d --build --quiet-pull'
