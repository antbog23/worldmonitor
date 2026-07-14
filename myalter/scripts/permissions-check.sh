#!/usr/bin/env bash
# MyAlter — macOS permissions preflight.
# Checks the three TCC permissions the app needs and tells you how to grant
# each one. Safe to re-run any time.
set -euo pipefail

BOLD=$(tput bold 2>/dev/null || true)
GREEN=$(tput setaf 2 2>/dev/null || true)
RED=$(tput setaf 1 2>/dev/null || true)
YELLOW=$(tput setaf 3 2>/dev/null || true)
RESET=$(tput sgr0 2>/dev/null || true)

pass() { echo "  ${GREEN}✔${RESET} $1"; }
fail() { echo "  ${RED}✘${RESET} $1"; FAILED=1; }
note() { echo "    ${YELLOW}→${RESET} $1"; }

FAILED=0
echo "${BOLD}MyAlter permissions check${RESET}"

if [[ "$(uname)" != "Darwin" ]]; then
  echo "${RED}This script must run on macOS.${RESET}"
  exit 1
fi

# ── 1. Accessibility (AX tree walk + synthesized ⌘V) ─────────────────────────
echo
echo "${BOLD}1. Accessibility${RESET} (Appsense context capture, AutoInsert ⌘V)"
AX_TRUSTED=$(osascript -e 'tell application "System Events" to return UI elements enabled' 2>/dev/null || echo "false")
if [[ "$AX_TRUSTED" == "true" ]]; then
  pass "Accessibility access enabled"
else
  fail "Accessibility access not granted"
  note "System Settings → Privacy & Security → Accessibility → add MyAlter (or your terminal during development)"
  note "open 'x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility'"
fi

# ── 2. Screen Recording (ScreenVision screenshots + system-audio tap) ────────
echo
echo "${BOLD}2. Screen Recording${RESET} (ScreenVision fallback, MeetingRecorder system audio)"
# CGWindowListCopyWindowInfo returns window *names* only when the caller has
# Screen Recording permission — a reliable, prompt-free probe.
SCREEN_OK=$(osascript -l JavaScript -e '
  ObjC.import("CoreGraphics");
  const list = $.CGWindowListCopyWindowInfo($.kCGWindowListOptionOnScreenOnly, $.kCGNullWindowID);
  const windows = ObjC.deepUnwrap(list) || [];
  windows.some(w => w.kCGWindowName && w.kCGWindowName.length > 0) ? "true" : "false";
' 2>/dev/null || echo "false")
if [[ "$SCREEN_OK" == "true" ]]; then
  pass "Screen Recording access enabled"
else
  fail "Screen Recording access not granted (or no titled windows visible)"
  note "System Settings → Privacy & Security → Screen & System Audio Recording → add MyAlter"
  note "open 'x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture'"
fi

# ── 3. Microphone (MeetingRecorder mic capture, STT) ─────────────────────────
echo
echo "${BOLD}3. Microphone${RESET} (MeetingRecorder, speech-to-text)"
if [[ -x /usr/bin/tccutil ]] || command -v sqlite3 >/dev/null; then
  MIC_ROW=$(sqlite3 "$HOME/Library/Application Support/com.apple.TCC/TCC.db" \
    "SELECT auth_value FROM access WHERE service='kTCCServiceMicrophone' AND client LIKE '%MyAlter%' LIMIT 1;" 2>/dev/null || echo "")
  if [[ "$MIC_ROW" == "2" ]]; then
    pass "Microphone access enabled"
  elif [[ -z "$MIC_ROW" ]]; then
    fail "Microphone permission not yet requested (macOS will prompt on first recording)"
    note "System Settings → Privacy & Security → Microphone"
  else
    fail "Microphone access denied"
    note "open 'x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone'"
  fi
else
  fail "Could not probe microphone permission"
  note "Check manually: System Settings → Privacy & Security → Microphone"
fi

echo
if [[ "$FAILED" == "0" ]]; then
  echo "${GREEN}${BOLD}All permissions look good — MyAlter is ready.${RESET}"
else
  echo "${RED}${BOLD}Some permissions are missing — grant them above, then re-run.${RESET}"
  exit 1
fi
