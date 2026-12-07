#!/usr/bin/env bash
# Rebuild the shipping library when native fleet code changes.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# Compile and fingerprint the same immutable inputs. Publish shipping artifacts and
# their record only after the entire platform group builds successfully.
sources="$work/sources"
output="$work/output"
mkdir "$sources" "$output"
tar -C native/fleet --exclude ./bin -cf - . | tar -C "$sources" -xf -
source_file="$sources/fleet.cpp"
flags=(-std=c++17 -O3 -ffp-contract=off)
case "${1:-}" in
  linux)
    c++ "${flags[@]}" -fPIC -shared "$source_file" -o "$output/libharbor.so"
    ;;
  desktop)
    # Zig 0.15.2 supplies reproducible Linux and Windows cross toolchains.
    "${ZIG:-zig}" c++ -target x86_64-linux-gnu.2.28 -s "${flags[@]}" -fPIC -shared "$source_file" -o "$output/libharbor.so"
    "${ZIG:-zig}" c++ -target x86_64-windows-gnu -s "${flags[@]}" -shared "$source_file" -o "$work/harbor.dll"
    cp "$work/harbor.dll" "$output/harbor.dll"
    ;;
  apple)
    xcrun --sdk macosx clang++ "${flags[@]}" -arch arm64 -arch x86_64 -mmacosx-version-min=11.0 -dynamiclib -install_name native/fleet/bin/libharbor.dylib "$source_file" -o "$output/libharbor.dylib"
    for target in arm64-apple-ios15 arm64-apple-ios15-simulator x86_64-apple-ios15-simulator; do
      sdk=iphoneos
      [[ "$target" == *-simulator ]] && sdk=iphonesimulator
      xcrun --sdk "$sdk" clang++ -isysroot "$(xcrun --sdk "$sdk" --show-sdk-path)" -target "$target" "${flags[@]}" -c "$source_file" -o "$work/$target.o"
      xcrun libtool -static -D -o "$work/$target.a" "$work/$target.o"
    done
    mkdir "$work/phone" "$work/simulator"
    cp "$work/arm64-apple-ios15.a" "$work/phone/libharbor.a"
    xcrun lipo -create "$work/"*-simulator.a -output "$work/simulator/libharbor.a"
    xcodebuild -create-xcframework -library "$work/phone/libharbor.a" -library "$work/simulator/libharbor.a" -output "$work/libharbor.xcframework"
    mv "$work/libharbor.xcframework" "$output/"
    ;;
  *)
    echo "Usage: bash tools/build_fleet.sh apple|desktop|linux" >&2
    exit 2
    ;;
esac
# The native Linux build is for the local test runner. Only the desktop cross-build
# produces the shipping Linux and Windows pair.
if [[ "$1" != linux ]]; then
  python3 tools/fleet_provenance.py record "$1" "$sources" "$output"
fi
cp -R "$output/." native/fleet/bin/
