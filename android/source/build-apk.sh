#!/bin/sh
# Builds Alcanza-Trade-Desk-Android-<version>.apk from ../supabase (needs: aapt2, javac, dx, zipalign, apksigner, android-all.jar)
# Usage: sh build-apk.sh <version> <versionCode> <android-all.jar> <keystore> <password-file>
set -e
export PATH="$PATH:/usr/lib/android-sdk/build-tools/debian"
V=$1; VC=$2; AJ=$3; KS=$4; PWF=$5; HERE=$(cd "$(dirname "$0")" && pwd); WEB=$HERE/../../supabase
cd "$HERE"; rm -rf build assets; mkdir -p build/gen build/obj assets/vendor
cp "$WEB/index.html" "$WEB/config.js" "$WEB/favicon.ico" assets/; cp "$WEB/vendor/supabase.js" "$WEB/vendor/xlsx.full.min.js" "$WEB/vendor/pdf.min.js" "$WEB/vendor/pdf.worker.min.js" assets/vendor/
sed -i "s/android:versionCode=\"[0-9]*\"/android:versionCode=\"$VC\"/; s/android:versionName=\"[^\"]*\"/android:versionName=\"$V\"/" AndroidManifest.xml
sed -i "s/VERSION = \"[^\"]*\"/VERSION = \"$V\"/" src/com/alcanzaglobalexim/tradedesk/BuildInfo.java
aapt2 compile --dir res -o build/res.zip
aapt2 link -o build/base.apk -I "$AJ" --manifest AndroidManifest.xml -A assets --java build/gen --min-sdk-version 24 --target-sdk-version 34 --version-code "$VC" --version-name "$V" build/res.zip
javac -nowarn --release 8 -classpath "$AJ" -d build/obj src/com/alcanzaglobalexim/tradedesk/*.java build/gen/com/alcanzaglobalexim/tradedesk/R.java
dx --dex --min-sdk-version=24 --output=build/classes.dex build/obj
cp build/base.apk build/unsigned.apk; (cd build && zip -q unsigned.apk classes.dex)
zipalign -f -p 4 build/unsigned.apk build/aligned.apk
apksigner sign --ks "$KS" --ks-pass "file:$PWF" --ks-key-alias alcanza --min-sdk-version 24 --out "build/Alcanza-Trade-Desk-Android-$V.apk" build/aligned.apk
apksigner verify "build/Alcanza-Trade-Desk-Android-$V.apk" && echo "built build/Alcanza-Trade-Desk-Android-$V.apk"
