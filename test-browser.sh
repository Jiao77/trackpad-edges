#!/bin/sh
set -eu

cd "$(dirname "$0")"
test_dir="$PWD/build/browser-test"
mkdir -p "$test_dir"

ffmpeg -hide_banner -loglevel error -y -f lavfi -i testsrc2=size=320x180:rate=24 \
    -t 30 -pix_fmt yuv420p -c:v libvpx-vp9 -deadline realtime -g 24 build/preview.webm
npm install --prefix "$test_dir" --no-audit --no-fund playwright@1.65.1
export PLAYWRIGHT_BROWSERS_PATH="$test_dir/browsers"
node "$test_dir/node_modules/playwright/cli.js" install chromium --no-shell
NODE_PATH="$test_dir/node_modules" node tests/preview.cjs
