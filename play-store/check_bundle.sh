#!/usr/bin/env bash
# Checks a release app bundle against Google Play's rules and prints its size.
#   play-store/check_bundle.sh path/to/app-release.aab path/to/bundletool.jar
# Fails (exit 1) on: targetSdk below 36, a 64-bit native library not aligned for
# 16 KB pages, a debuggable build, or web-only model files / the unused GPU
# library inside the bundle. Needs java, unzip and readelf.
set -euo pipefail
AAB="$1"; BT="$2"
MIN_TARGET=36
fail=0
bt() { java -jar "$BT" "$@"; }
attr() { bt dump manifest --bundle "$AAB" --xpath "$1" 2>/dev/null | tr -d '\r' || true; }

echo "== Bundle: $AAB ($(du -h "$AAB" | cut -f1))"
pkg=$(attr /manifest/@package)
vc=$(attr /manifest/@android:versionCode)
vn=$(attr /manifest/@android:versionName)
minsdk=$(attr /manifest/uses-sdk/@android:minSdkVersion)
target=$(attr /manifest/uses-sdk/@android:targetSdkVersion)
dbg=$(attr /manifest/application/@android:debuggable)
echo "package $pkg, version $vn ($vc), minSdk $minsdk, targetSdk $target"
if [ -z "$target" ] || [ "$target" -lt "$MIN_TARGET" ]; then echo "FAIL: targetSdk must be >= $MIN_TARGET for Google Play"; fail=1; fi
if [ "$dbg" = "true" ]; then echo "FAIL: bundle is debuggable"; fail=1; fi

echo "== Permissions"
# Permissions the app is known to need (Firebase and AndroidX add the last three). A new one
# fails the check, so the Data safety answers and privacy.html get a look first.
allowed="android.permission.INTERNET android.permission.ACCESS_NETWORK_STATE
  com.google.android.providers.gsf.permission.READ_GSERVICES $pkg.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION"
perms=$(bt dump manifest --bundle "$AAB" | grep -oE '<uses-permission[^>]*android:name="[^"]*"' | sed -E 's/.*android:name="([^"]*)"/\1/' | sort -u || true)
for p in $perms; do
  if grep -qwF -- "$p" <<<"$allowed"; then echo "  $p"; else echo "FAIL: unexpected permission $p (check play-store/data-safety.md, then allow it here)"; fail=1; fi
done

echo "== 16 KB page alignment"
bt dump config --bundle "$AAB" | grep -i -A2 'alignment' || echo "  (no alignment entry in BundleConfig)"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
unzip -q -o "$AAB" 'base/lib/*' -d "$tmp" || true
for so in "$tmp"/base/lib/arm64-v8a/*.so "$tmp"/base/lib/x86_64/*.so; do
  [ -f "$so" ] || continue
  bad=""
  for al in $(readelf -lW "$so" | awk '$1=="LOAD" {print $NF}'); do
    if [ $((al)) -lt 16384 ]; then bad="$bad $al"; fi
  done
  printf '  %-12s %-40s %6s  %s\n' "$(basename "$(dirname "$so")")" "$(basename "$so")" "$(du -k "$so" | cut -f1)K" "${bad:+NOT 16 KB aligned:$bad}"
  if [ -n "$bad" ]; then fail=1; fi
done
ls "$tmp"/base/lib/ 2>/dev/null | sed 's/^/  ABI: /'

echo "== Contents"
listing=$(unzip -l "$AAB")
for f in model.json weights.json libtensorflowlite_gpu_jni.so; do
  if grep -q "/$f\$" <<<"$listing"; then echo "FAIL: $f should not be in the Android bundle"; fail=1; else echo "  $f left out: ok"; fi
done
for f in leaf.tflite labels.json libtensorflowlite_jni.so libflutter.so libapp.so; do
  if grep -q "/$f\$" <<<"$listing"; then echo "  $f present: ok"; else echo "FAIL: $f missing"; fail=1; fi
done
if grep -q 'BUNDLE-METADATA/com.android.tools.build.obfuscation/proguard.map' <<<"$listing"; then echo "  R8 mapping for Play crash reports: ok"; else echo "  NOTE: no R8 mapping in the bundle"; fi
nsym=$(grep -c 'BUNDLE-METADATA/com.android.tools.build.debugsymbols/' <<<"$listing" || true)
echo "  native debug symbol files for Play crash reports: $nsym"

echo "== Signing"
signer=$(keytool -printcert -jarfile "$AAB" 2>/dev/null | grep -m1 'Owner:' || true)
echo "  ${signer:-unsigned}"
if grep -q 'CN=Android Debug' <<<"$signer"; then echo "  NOTE: signed with the debug key; Google Play needs the release key"; fi

echo "== Download size from Google Play (per device, compressed)"
keytool -genkeypair -keystore "$tmp/size.jks" -storepass sizecheck -keypass sizecheck -alias s \
  -dname CN=size -keyalg RSA -keysize 2048 -validity 1 >/dev/null 2>&1
bt build-apks --bundle "$AAB" --output "$tmp/app.apks" --ks "$tmp/size.jks" --ks-pass pass:sizecheck --ks-key-alias s --key-pass pass:sizecheck >/dev/null
bt get-size total --apks "$tmp/app.apks" --dimensions=ABI | sed 's/,/\t/g; s/^/  /'

[ "$fail" = 0 ] && echo "== All Play checks passed" || { echo "== Play checks FAILED"; exit 1; }
