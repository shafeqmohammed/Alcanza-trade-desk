#!/bin/sh
# Copies the current web app (../supabase) into the iOS project. Run this before building in Xcode after the app changes.
set -e
HERE=$(cd "$(dirname "$0")" && pwd); WEB=$HERE/../supabase; OUT=$HERE/AlcanzaTradeDesk/web
rm -rf "$OUT"; mkdir -p "$OUT/vendor"
cp "$WEB/index.html" "$WEB/config.js" "$WEB/favicon.ico" "$OUT/"
cp "$WEB/vendor/supabase.js" "$WEB/vendor/xlsx.full.min.js" "$WEB/vendor/pdf.min.js" "$WEB/vendor/pdf.worker.min.js" "$OUT/vendor/"
echo "Copied the web app into $OUT"
