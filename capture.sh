#!/usr/bin/env bash
set -euo pipefail

: "${CAPTURE_URL:?CAPTURE_URL is required}"
: "${CAPTURE_DIR:?CAPTURE_DIR is required}"

run_timed() {
  /usr/bin/time -p "$@"
}

run_timed mkdir -p "$CAPTURE_DIR"

SESSION_DESKTOP="capture-desktop-$$"
SESSION_MOBILE="capture-mobile-$$"
DESKTOP_OPEN=false
MOBILE_OPEN=false

cleanup() {
  local result=$?
  if [[ "$DESKTOP_OPEN" == true ]]; then
    run_timed playwright-cli -s="$SESSION_DESKTOP" close >/dev/null 2>&1 || true
    DESKTOP_OPEN=false
  fi
  if [[ "$MOBILE_OPEN" == true ]]; then
    run_timed playwright-cli -s="$SESSION_MOBILE" close >/dev/null 2>&1 || true
    MOBILE_OPEN=false
  fi
  return "$result"
}
trap cleanup EXIT

capture_view() {
  local session="$1"
  local mode="$2"
  local filename="$3"
  local output
  local script

  script='async (page) => {
    await page.waitForTimeout(1600);
    const state = await page.evaluate(() => {
      const canvas = document.querySelector("canvas#game");
      if (!canvas) return { ok: false, reason: "missing game canvas" };
      const rect = canvas.getBoundingClientRect();
      if (rect.width < 200 || rect.height < 200 || getComputedStyle(canvas).display === "none") {
        return { ok: false, reason: "game canvas is not visibly sized", width: rect.width, height: rect.height };
      }
      const ctx = canvas.getContext("2d");
      if (!ctx || canvas.width < 200 || canvas.height < 200) {
        return { ok: false, reason: "game canvas has no drawable surface", width: canvas.width, height: canvas.height };
      }
      const colors = new Set();
      for (const y of [0.12, 0.35, 0.58, 0.82]) {
        for (const x of [0.12, 0.35, 0.58, 0.82]) {
          const px = ctx.getImageData(Math.floor(canvas.width * x), Math.floor(canvas.height * y), 1, 1).data;
          colors.add(`${px[0]},${px[1]},${px[2]},${px[3]}`);
        }
      }
      if (colors.size < 3) return { ok: false, reason: "game canvas appears blank", distinctPixels: colors.size };
      if (document.title !== "BLOCKHAVEN") return { ok: false, reason: "unexpected page title", title: document.title };
      return { ok: true, title: document.title, viewport: `${innerWidth}x${innerHeight}`, distinctPixels: colors.size };
    });
    if (!state.ok) return `RENDERING_DEFECT:${JSON.stringify(state)}`;
    await page.waitForTimeout(100);
    return `RENDERED_OK:${JSON.stringify(state)}`;
  }'

  if output=$(run_timed playwright-cli -s="$session" run-code "$script" 2>&1); then
    printf '%s\n' "$output"
    if [[ "$output" != *RENDERED_OK:* ]]; then
      echo "Capture rendering validation failed for $mode view." >&2
      return 1
    fi
    if ! run_timed playwright-cli -s="$session" screenshot --filename="$filename"; then
      echo "Temporary browser or screenshot infrastructure failure in $mode view." >&2
      return 75
    fi
  else
    local status=$?
    printf '%s\n' "$output" >&2
    echo "Temporary browser or capture infrastructure failure in $mode view (status $status)." >&2
    return 75
  fi
}

if ! run_timed playwright-cli -s="$SESSION_DESKTOP" open "$CAPTURE_URL" --headed; then
  echo "Temporary browser/navigation infrastructure failure opening desktop view." >&2
  exit 75
fi
DESKTOP_OPEN=true
capture_view "$SESSION_DESKTOP" desktop "$CAPTURE_DIR/final-desktop.png" || exit $?
run_timed playwright-cli -s="$SESSION_DESKTOP" close
DESKTOP_OPEN=false

if ! run_timed playwright-cli -s="$SESSION_MOBILE" open "$CAPTURE_URL" --headed --device="iPhone 15"; then
  echo "Temporary browser/navigation infrastructure failure opening mobile view." >&2
  exit 75
fi
MOBILE_OPEN=true
capture_view "$SESSION_MOBILE" mobile "$CAPTURE_DIR/final-mobile.png" || exit $?
run_timed playwright-cli -s="$SESSION_MOBILE" close
MOBILE_OPEN=false

for image in "$CAPTURE_DIR/final-desktop.png" "$CAPTURE_DIR/final-mobile.png"; do
  if [[ ! -s "$image" ]]; then
    echo "Capture rendering defect: missing $image" >&2
    exit 1
  fi
done
