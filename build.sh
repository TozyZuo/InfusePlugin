#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"
version=1.0
package=com.tozy.infuseplugin
build_dir=$(mktemp -d)
trap 'rm -rf "$build_dir"' EXIT
stage="$build_dir/data/var/jb/Library/MobileSubstrate/DynamicLibraries"
mkdir -p "$stage" "$build_dir/control" dist

xcrun --sdk iphoneos clang -arch arm64 -miphoneos-version-min=17.0 \
    -fobjc-arc -fblocks -Wall -Wextra -Werror -dynamiclib \
    -framework Foundation -o dist/InfusePlugin.dylib InfusePlugin.m
codesign --force --sign - dist/InfusePlugin.dylib
codesign --verify dist/InfusePlugin.dylib
cp dist/InfusePlugin.dylib "$stage/"
printf '%s\n' '{ Filter = { Bundles = ("com.firecore.infuse"); }; }' > "$stage/InfusePlugin.plist"

cat > "$build_dir/control/control" <<CONTROL
Package: $package
Name: Infuse Plugin
Version: $version
Architecture: iphoneos-arm64
Maintainer: TozyZuo
Author: TozyZuo
Depends: firmware (>= 17.0), mobilesubstrate
Conflicts: local.tozy.infusetrackdiagnostics
Replaces: local.tozy.infusetrackdiagnostics
Section: Tweaks
Description: Refreshes Infuse Blu-ray audio and subtitle tracks when new streams appear.
CONTROL

printf '2.0\n' > "$build_dir/debian-binary"
for part in control data; do
    LC_ALL=C COPYFILE_DISABLE=1 tar --uid 0 --gid 0 --uname root --gname wheel \
        -czf "$build_dir/$part.tar.gz" -C "$build_dir/$part" .
done

deb="$build_dir/${package}_${version}_iphoneos-arm64.deb"
ar -rc "$deb" "$build_dir/debian-binary" "$build_dir/control.tar.gz" "$build_dir/data.tar.gz"
mv "$deb" dist/
