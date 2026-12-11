#!/bin/sh
# Use a host-local cache so Xcode can execute the signed tool even when the checkout is on SMB.
set -eu
version=8.351.1.1004
checksum=9c24e2b93b301c4c59242d7eebbe1aa9d123751a8d8710f9f841c2b3d64fe369
if [ -n "${HOME:-}" ]; then
    base="$HOME/Library/Caches"
else
    base="${TMPDIR:-/tmp}/salesdrone-$(id -u)"
fi
cache="${SALESDRONE_DYNATRACE_TOOL_CACHE:-$base/SalesDrone/Dynatrace}/$version"
tool="$cache/DTSwiftInstrumentor"
if [ ! -x "$tool" ]; then
    mkdir -p "$cache"
    staging=$(mktemp -d "$cache/download.XXXXXX")
    trap 'rm -r "$staging"' EXIT
    curl --proto '=https' --fail --location --silent --show-error --retry 2 \
        "https://mobileagent.downloads.dynatrace.com/ios/$version/dynatrace-mobile-agent-ios-$version-swift-instrumentor.zip" -o "$staging/tool.zip"
    (cd "$staging" && echo "$checksum  tool.zip" | shasum -a 256 -c -)
    unzip -q "$staging/tool.zip" DTSwiftInstrumentor -d "$staging"
    chmod +x "$staging/DTSwiftInstrumentor"
    mv "$staging/DTSwiftInstrumentor" "$tool"
fi

# The vendor binary is compiled with LLVM profiling. Keep its tool profile out of the project.
export LLVM_PROFILE_FILE="$cache/tool.profraw"
case "${1:-}" in
    instrument)
        # Xcode's generic destinations omit the active device deployment target.
        export DEPLOYMENT_TARGET="${IPHONEOS_DEPLOYMENT_TARGET:?}"
        export TARGET_DEVICE_PLATFORM_NAME="${TARGET_DEVICE_PLATFORM_NAME:-${PLATFORM_NAME:?}}"
        "$tool" instrument "${SRCROOT:?}" --skip-updater
        ;;
    messages) "$tool" get-forward-messages "${SRCROOT:?}" ;;
    restore) "$tool" restore "${SRCROOT:?}" ;;
    *) echo "Usage: $0 instrument|messages|restore" >&2; exit 2 ;;
esac
