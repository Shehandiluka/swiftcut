#!/bin/sh
# Deploys the server. The first time, it also makes the secret that scrambles addresses and signs links: here, in the build itself, so nobody ever sees it.
set -eu
npx wrangler deploy
if ! npx wrangler secret list | grep -q '"HASH_SECRET"'; then
  node -e 'process.stdout.write(require("node:crypto").randomBytes(32).toString("hex"))' | npx wrangler secret put HASH_SECRET >/dev/null
  echo "HASH_SECRET was made"
fi
