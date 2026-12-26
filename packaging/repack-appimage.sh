#!/bin/sh
# After building, repack an existing compatible AppDir with its dependencies.
set -eu
if [ "$#" -ne 4 ]; then
  echo "Usage: $0 BUILD_DIR AppDir appimagetool OUTPUT.AppImage" >&2
  exit 2
fi
build_dir=$1
appdir=$2
tool=$3
output=$4
lib="$appdir/usr/lib/x86_64-linux-gnu"
for dep in libseccomp.so.2 libcurl-gnutls.so.4 libcjson.so.1; do
  test -f "$lib/$dep" || { echo "Missing $dep" >&2; exit 1; }
done
install -m755 "$build_dir/src/g4music" "$appdir/usr/bin/g4music"
install -m755 "$(dirname "$0")/AppRun" "$appdir/AppRun"
ARCH=x86_64 "$tool" "$appdir" "$output"
