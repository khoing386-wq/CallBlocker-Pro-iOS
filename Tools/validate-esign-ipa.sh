#!/bin/bash
set -euo pipefail

IPA="${1:-CallBlocker.ipa}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

unzip -q "$IPA" -d "$WORK"
APP="$WORK/Payload/CallBlocker.app"

if [[ ! -d "$APP" ]]; then
  echo "Không tìm thấy Payload/CallBlocker.app" >&2
  exit 1
fi

failed=0
bundles=(
  "$APP"
  "$APP/PlugIns/CallBlockerExtension.appex"
)
if [[ -d "$APP/PlugIns/CallBlockerSMSFilter.appex" ]]; then
  bundles+=("$APP/PlugIns/CallBlockerSMSFilter.appex")
fi

for bundle in "${bundles[@]}"; do
  echo "===== $bundle ====="
  if ! codesign -d --entitlements :- "$bundle" 2>&1 | grep -Fq 'group.com.callblocker.app'; then
    echo "THIẾU App Group: group.com.callblocker.app" >&2
    failed=1
  else
    echo "OK: App Group đã được ký"
  fi
done

if (( failed )); then
  echo "IPA chưa tương thích CallBlocker + ESign: hãy ký lại cả app và hai extension với App Group." >&2
  exit 2
fi

echo "IPA có đủ App Group cho cả ba bundle."
