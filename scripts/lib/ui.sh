#!/usr/bin/env bash
# Shared CLI UI helpers for scripts/ (banner, colors, marks, kv, die/usage).
# Sourced by scripts; not meant to be executed directly.
# shellcheck shell=bash

# Caller may set QUIET=0|1 before sourcing or after.
: "${QUIET:=0}"
: "${UI_MARK_WIDTH:=2}"
: "${UI_LABEL_WIDTH:=10}"
: "${UI_VALUE_WIDTH:=52}"
: "${UI_BANNER_MIN_WIDTH:=46}"
: "${UI_TITLE:=}"
# Back-compat alias used by older call sites.
: "${UI_KV_WIDTH:=${UI_LABEL_WIDTH}}"

ui_use_color() {
  [[ -t 1 && -z "${NO_COLOR:-}" ]]
}

# Strip CSI/ANSI color sequences (for width math only).
ui_strip_ansi() {
  # shellcheck disable=SC2001
  printf '%s' "$1" | sed 's/\x1b\[[0-9;]*m//g'
}

# Visible column width (ANSI-stripped byte length; ASCII-only UI).
ui_visible_width() {
  local plain
  plain="$(ui_strip_ansi "$1")"
  printf '%s' "${#plain}"
}

# Colorize when stdout is a TTY and NO_COLOR is unset.
ui_colorize() {
  local code="$1"
  shift
  if ui_use_color; then
    printf '\033[%sm%s\033[0m' "${code}" "$*"
  else
    printf '%s' "$*"
  fi
}

ui_say() {
  if [[ "${QUIET}" -eq 1 ]]; then
    return 0
  fi
  printf '%s\n' "$*"
}

ui_warn() {
  printf '%s\n' "$*" >&2
}

ui_die() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

# Usage errors: one line on stderr ending with "Try --help." and exit 2.
ui_usage_err() {
  printf 'error: %s Try --help.\n' "$*" >&2
  exit 2
}

# Plain mark text (fixed visible width UI_MARK_WIDTH).
ui_mark_plain() {
  local kind="$1"
  case "${kind}" in
    ok) printf 'ok' ;;
    no) printf 'no' ;;
    warn | '!!') printf '!!' ;;
    info | 'i') printf 'i' ;;
    *)
      # Truncate/pad externally; keep short.
      printf '%s' "${kind}"
      ;;
  esac
}

# Marks: ok / no / !! (warning) / i (info). Optional ANSI on the mark only.
ui_mark() {
  local kind="$1"
  local plain
  plain="$(ui_mark_plain "${kind}")"
  case "${kind}" in
    ok) printf '%s' "$(ui_colorize 32 "${plain}")" ;;
    no) printf '%s' "$(ui_colorize 31 "${plain}")" ;;
    warn | '!!') printf '%s' "$(ui_colorize 33 "${plain}")" ;;
    info | 'i') printf '%s' "$(ui_colorize 36 "${plain}")" ;;
    *) printf '%s' "${plain}" ;;
  esac
}

# Print "  [mark] label value" with fixed-width mark/label; value is unpadded
# (no trailing spaces; long values may extend past the label column).
# Color applies only to the mark glyphs; padding uses ANSI-stripped width so
# [ok]/[no]/[!!]/[i ] columns stay aligned under a TTY.
ui_row() {
  local mark="$1"
  local label="$2"
  local value="$3"
  local plain_mark colored visible pad
  if [[ "${QUIET}" -eq 1 ]]; then
    return 0
  fi
  plain_mark="$(ui_mark_plain "${mark}")"
  visible="$(ui_visible_width "${plain_mark}")"
  colored="$(ui_mark "${mark}")"
  if [[ "${visible}" -lt "${UI_MARK_WIDTH}" ]]; then
    pad=$((UI_MARK_WIDTH - visible))
    colored="${colored}$(printf '%*s' "${pad}" '')"
  fi
  printf '  [%s] %-*s %s\n' "${colored}" "${UI_LABEL_WIDTH}" "${label}" "${value}"
}

# Print an indented label/value row (no mark). Optional ANSI code colors value.
# Value is unpadded (no trailing spaces).
ui_kv() {
  local label="$1"
  local value="$2"
  local code="${3:-}"
  local shown
  if [[ "${QUIET}" -eq 1 ]]; then
    return 0
  fi
  if [[ -n "${code}" ]]; then
    shown="$(ui_colorize "${code}" "${value}")"
  else
    shown="${value}"
  fi
  printf '  %-*s %s\n' "${UI_LABEL_WIDTH}" "${label}" "${shown}"
}

# Label/value aligned to ui_row columns (blank mark slot: same indent as "  [ok] ").
ui_note_row() {
  local label="$1"
  local value="$2"
  local prefix
  if [[ "${QUIET}" -eq 1 ]]; then
    return 0
  fi
  # Width of "  [mark] " in ui_row: 2 + 1 + UI_MARK_WIDTH + 1 + 1.
  prefix=$((5 + UI_MARK_WIDTH))
  printf '%*s%-*s %s\n' "${prefix}" '' "${UI_LABEL_WIDTH}" "${label}" "${value}"
}

# ASCII banner. Borders are '+' / '|'; inner width is box_width - 2.
# Title is centered in the inner field (ANSI-stripped length). Skipped if --quiet.
ui_banner() {
  local title="${1:-${UI_TITLE}}"
  local title_len inner pad_left pad_right bar content
  if [[ "${QUIET}" -eq 1 ]]; then
    return 0
  fi
  title_len="$(ui_visible_width "${title}")"
  inner="${UI_BANNER_MIN_WIDTH}"
  if [[ "${title_len}" -gt "${inner}" ]]; then
    inner="${title_len}"
  fi
  pad_left=$(((inner - title_len) / 2))
  pad_right=$((inner - title_len - pad_left))
  # Exactly `inner` visible columns between the side borders.
  content="$(printf '%*s%s%*s' "${pad_left}" '' "${title}" "${pad_right}" '')"
  bar="$(printf '%*s' "${inner}" '' | tr ' ' '-')"
  ui_say "+${bar}+"
  printf '|%s|\n' "${content}"
  ui_say "+${bar}+"
}
