#!/bin/bash
# Builds and runs the voice-follow test against the sample script.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$HERE/../.."
OUT="${TMPDIR:-/tmp}/cue-voicefollow"
mkdir -p "$OUT"
swiftc -O -swift-version 5 -o "$OUT/voicefollow" "$HERE/main.swift" \
  "$ROOT/Sources/Shared/VoiceTracker.swift" "$ROOT/Sources/Shared/PrompterLayout.swift" \
  "$ROOT/Sources/Shared/PrompterSettings.swift" "$ROOT/Sources/Shared/Script.swift" \
  "$ROOT/Sources/Shared/Platform.swift" "$ROOT/Sources/Shared/CameraRecorder.swift" 2>&1 | grep -v warning || true
# A reading with real-life slips: an ad-lib and a skipped sentence.
TEXT="$(cat "$HERE/reading.txt")"
say -r 175 -o "$OUT/reading.aiff" "$TEXT"
echo "== English (sample script)"
"$OUT/voicefollow" "$OUT/reading.aiff" || FAIL=1
# Turkish: read by the Turkish system voice "Yelda" (install it in System Settings › Accessibility › Spoken Content).
if say -v '?' | grep -q '^Yelda'; then
  say -v Yelda -r 170 -o "$OUT/okuma.aiff" "$(cat "$HERE/turkish_reading.txt")"
  echo "== Turkish"
  "$OUT/voicefollow" "$OUT/okuma.aiff" "$HERE/turkish_script.txt" tr-TR || FAIL=1
fi
exit ${FAIL:-0}
