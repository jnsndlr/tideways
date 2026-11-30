#!/usr/bin/env bash
# Rebuild the shipping library when native fleet code changes.
set -euo pipefail
cd "$(dirname "$0")/.."
source_file=native/fleet/fleet.cpp
output=native/fleet/bin
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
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
    xcrun --sdk macosx clang++ "${flags[@]}" -arch arm64 -arch x86_64 -mmacosx-version-min=11.0 -dynamiclib "$source_file" -o "$output/libharbor.dylib"
    for target in arm64-apple-ios15 arm64-apple-ios15-simulator x86_64-apple-ios15-simulator; do
      sdk=iphoneos
      [[ "$target" == *-simulator ]] && sdk=iphonesimulator
      xcrun --sdk "$sdk" clang++ -isysroot "$(xcrun --sdk "$sdk" --show-sdk-path)" -target "$target" "${flags[@]}" -c "$source_file" -o "$work/$target.o"
      xcrun libtool -static -o "$work/$target.a" "$work/$target.o"
    done
    mkdir "$work/phone" "$work/simulator"
    cp "$work/arm64-apple-ios15.a" "$work/phone/libharbor.a"
    xcrun lipo -create "$work/"*-simulator.a -output "$work/simulator/libharbor.a"
    xcodebuild -create-xcframework -library "$work/phone/libharbor.a" -library "$work/simulator/libharbor.a" -output "$work/libharbor.xcframework"
    mkdir -p "$output/libharbor.xcframework"
    cp -R "$work/libharbor.xcframework/." "$output/libharbor.xcframework/"
    ;;
  *)
    echo "Usage: bash tools/build_fleet.sh apple|desktop|linux" >&2
    exit 2
    ;;
esac
