#!/usr/bin/env bash
set -euo pipefail

mode="${1:-run}"
case "$mode" in
    run|--build-only|--verify) ;;
    *) echo "Usage: $0 [--build-only|--verify]" >&2; exit 2 ;;
esac

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"
mkdir -p .build/module-cache
export CLANG_MODULE_CACHE_PATH="$root/.build/module-cache"
swift_options=(
    --disable-sandbox --manifest-cache none
    --cache-path "$root/.build/cache"
    --config-path "$root/.build/config"
    --security-path "$root/.build/security"
)

swift build "${swift_options[@]}" -c release --product ScrollCapture
bin="$(swift build "${swift_options[@]}" -c release --show-bin-path)"
bundle="${SCROLL_CAPTURE_APP_PATH:-$root/dist/Scroll Capture.app}"
mkdir -p "$bundle/Contents/MacOS"
install -m 755 "$bin/ScrollCapture" "$bundle/Contents/MacOS/ScrollCapture"
install -m 644 Info.plist "$bundle/Contents/Info.plist"
/usr/bin/codesign --force --sign - "$bundle"
/usr/bin/codesign --verify "$bundle"

if [[ "$mode" != --build-only ]]; then
    /usr/bin/open "$bundle"
fi
if [[ "$mode" == --verify ]]; then
    for attempt in {1..10}; do
        if /usr/bin/pgrep -x ScrollCapture >/dev/null; then exit 0; fi
        sleep 0.5
    done
    echo "Scroll Capture did not stay running." >&2
    exit 1
fi
