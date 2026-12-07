#!/system/bin/sh
# patch.sh - security patch spoofing for Tricky Store.
# Run with `sh` by post-fs-data.sh, nf and nf_apply_all.
#
# config.sh: SECURITY_PATCH=2026-11-05 (or auto = device patch level)  ->  /data/adb/tricky_store/security_patch.txt
#            containing the line  all=2026-11-05
# Empty / off removes the file again, but only if THIS module wrote it.
# A security_patch.txt written by someone else is backed up before it is replaced.

MODDIR=${0%/*}
. "$MODDIR/common.sh"

STATUS_FILE="$DATA_DIR/.PATCH_STATUS"
SUM_FILE="$DATA_DIR/.PATCH_LAST_SUM"
DST="$TS_TARGET_DIR/security_patch.txt"

set_status() {
  echo "$1" > "$STATUS_FILE"
  nf_log PATCH "$2"
}

V="$SECURITY_PATCH"

# ── Off: clean up what we wrote ──────────────────────────────────────────────
case "$V" in
  ''|off|0)
    if [ -f "$DST" ] && [ "$(nf_sum "$DST")" = "$(cat "$SUM_FILE" 2>/dev/null)" ]; then
      rm -f "$DST"
      nf_log PATCH "Spoofing turned off, removed $DST"
    fi
    rm -f "$SUM_FILE"
    echo OFF > "$STATUS_FILE"
    exit 0
    ;;
esac

# ── auto: follow the device's own patch level ────────────────────────────────
if [ "$V" = "auto" ]; then
  V="$(getprop ro.build.version.security_patch)"
  [ -n "$V" ] || { set_status INVALID "SECURITY_PATCH=auto but ro.build.version.security_patch is empty"; exit 1; }
fi

# ── Validate YYYY-MM-DD ──────────────────────────────────────────────────────
_WHY="$(nf_date_valid "$V")" || { set_status INVALID "SECURITY_PATCH: $_WHY, nothing written"; exit 1; }

# ── Write ────────────────────────────────────────────────────────────────────
mkdir -p "$TS_TARGET_DIR"
TMP="$DST.nf.tmp"
echo "all=$V" > "$TMP" || { rm -f "$TMP"; set_status ERROR "Cannot write $TMP"; exit 1; }

if [ -f "$DST" ]; then
  if cmp -s "$TMP" "$DST"; then
    rm -f "$TMP"
    nf_sum "$DST" > "$SUM_FILE"
    set_status "$V" "Already up to date ($V)"
    exit 0
  fi
  # Different content: ours from an earlier setting, or somebody else's?
  if [ "$(nf_sum "$DST")" != "$(cat "$SUM_FILE" 2>/dev/null)" ]; then
    mkdir -p "$DATA_DIR/backup"
    BK="$DATA_DIR/backup/security_patch.txt.$(date +%Y%m%d-%H%M%S)"
    cp -f "$DST" "$BK" && nf_log PATCH "Backed up existing security_patch.txt to $BK"
  fi
fi

if chmod 0644 "$TMP" && chown 0:0 "$TMP" && mv -f "$TMP" "$DST"; then
  nf_sum "$DST" > "$SUM_FILE"
  set_status "$V" "Security patch set to $V"
else
  rm -f "$TMP"
  set_status ERROR "Failed to write $DST"
  exit 1
fi
