#!/usr/bin/env bash
set -euo pipefail

: "${CAPTURE_URL:?CAPTURE_URL is required}"
: "${CAPTURE_DIR:?CAPTURE_DIR is required}"
mkdir -p "$CAPTURE_DIR"

run_timed() {
  /usr/bin/time -p "$@"
}

cleanup() {
  run_timed playwright-cli close >/dev/null 2>&1 || true
}
trap cleanup EXIT

SESSION_DESKTOP="capture-desktop-$$"
SESSION_MOBILE="capture-mobile-$$"

if ! run_timed playwright-cli -s="$SESSION_DESKTOP" open "$CAPTURE_URL" --headed; then
  echo "Browser navigation infrastructure failure" >&2
  exit 75
fi
sleep 3
run_timed playwright-cli -s="$SESSION_DESKTOP" screenshot --filename="$CAPTURE_DIR/final-desktop.png"
run_timed playwright-cli -s="$SESSION_DESKTOP" close

if ! run_timed playwright-cli -s="$SESSION_MOBILE" open "$CAPTURE_URL" --headed --device="iPhone 15"; then
  echo "Browser navigation infrastructure failure" >&2
  exit 75
fi
sleep 3
run_timed playwright-cli -s="$SESSION_MOBILE" screenshot --filename="$CAPTURE_DIR/final-mobile.png"
run_timed playwright-cli -s="$SESSION_MOBILE" close

trap - EXIT

for image in "$CAPTURE_DIR/final-desktop.png" "$CAPTURE_DIR/final-mobile.png"; do
  if [[ ! -s "$image" ]]; then
    echo "Capture rendering defect: missing $image" >&2
    exit 1
  fi
done

exit 0
