#!/system/bin/sh
# common.sh - shared helpers for every NestroForge script.
# SOURCED by the other scripts (never executed, never calls exit).
# Callers set MODDIR first (MODDIR=${0%/*} at boot, MODDIR=$MODPATH while installing).

DATA_DIR=/data/adb/NestroForge          # survives module updates / reinstalls
CONFIG_FILE="$DATA_DIR/config.sh"
LOGFILE="$DATA_DIR/NestroForge.log"
LOG_MAX_BYTES=102400                    # rotate the log after ~100 KB
TS_MODULE_DIR=/data/adb/modules/tricky_store
TS_TARGET_DIR=/data/adb/tricky_store
BOOT_COUNT_FILE="$DATA_DIR/.BOOT_COUNT"
TRIP_FILE="$DATA_DIR/.BOOTLOOP_TRIPPED"
TERMUX_DIR=/data/data/com.termux
TERMUX_BIN="$TERMUX_DIR/files/usr/bin"
TERMUX_LINK="$TERMUX_BIN/nf"            # the launcher the module puts in Termux
NF_LAUNCHER_MARK="NestroForge-launcher" # identifies OUR launcher (never touch a foreign nf)

mkdir -p "$DATA_DIR" 2>/dev/null
chmod 700 "$DATA_DIR" 2>/dev/null

# ── Logging ──────────────────────────────────────────────────────────────────
# nf_log <tag> <message> - timestamped log line, with simple size-based rotation
nf_log() {
  if [ -f "$LOGFILE" ]; then
    _SZ=$(( $(wc -c < "$LOGFILE" 2>/dev/null) + 0 ))
    [ "$_SZ" -gt "$LOG_MAX_BYTES" ] && mv -f "$LOGFILE" "$LOGFILE.old"
  fi
  [ -f "$LOGFILE" ] || { ( umask 077; : > "$LOGFILE" ) 2>/dev/null; }
  echo "$(date '+%Y-%m-%d %H:%M:%S') [$1] $2" >> "$LOGFILE"
}

# ── Config ───────────────────────────────────────────────────────────────────
# nf_cfg_add <KEY> <default> <comment, lines separated by \n and starting with "# ">
# Appends the key only if it is missing, so existing configs are upgraded in place.
nf_cfg_add() {
  grep -q "^$1=" "$CONFIG_FILE" 2>/dev/null && return 0
  printf '\n%b\n%s=%s\n' "$3" "$1" "$2" >> "$CONFIG_FILE"
}

# Create the config on first run and add any keys introduced by newer versions.
# Never changes a value the user already set.
nf_write_default_config() {
  if [ ! -f "$CONFIG_FILE" ]; then
    ( umask 077
      printf '%s\n%s\n' \
        "# NestroForge config - edit, then reboot (or run: su -c nf apply)." \
        "# Values are plain shell: KEY=value, no spaces around the equals sign." > "$CONFIG_FILE" )
    chmod 600 "$CONFIG_FILE"
  fi
  nf_cfg_add ENABLE_KEYBOX 1 "# 1 = copy the keybox into Tricky Store at boot, 0 = never touch it."
  nf_cfg_add KEYBOX_OVERWRITE_EXISTING 0 "# Your keybox goes at /data/adb/NestroForge/keybox.xml and is always applied.\n# A bundled keybox will NOT replace a Tricky Store keybox this module did not\n# write, unless this is 1 (the old one is then backed up to .../backup/)."
  nf_cfg_add ENABLE_ADB_LOCAL 0 "# 1 = let adbd listen on localhost only (Termux: adb connect localhost:5555).\n# OFF by default. Needs the IPv4 AND IPv6 firewall rules, otherwise it stays closed."
  nf_cfg_add ADB_LOCAL_PORT 5555 "# Port for local ADB (1024-65535)."
  nf_cfg_add ADB_WATCHDOG 1 "# 1 = while local ADB is on, re-check its firewall rule every 30 s, restore it,\n# and close ADB again if it cannot be restored."
  nf_cfg_add ENABLE_DESCRIPTION 1 "# 1 = show live status in the module description inside the Magisk app."
  nf_cfg_add SECURITY_PATCH '""' "# Spoofed security patch level for Tricky Store, as YYYY-MM-DD, or auto = the device's own\n# patch level (empty = off).\n# Written to /data/adb/tricky_store/security_patch.txt as all=YYYY-MM-DD.\n# Example: SECURITY_PATCH=2026-11-05"
  nf_cfg_add ENABLE_TERMUX_LINK 1 "# 1 = keep an 'nf' command in Termux so you can run: nf status  (no su -c needed).\n# Only added when Termux is installed. Removed again when the module is uninstalled."
  nf_cfg_add ENABLE_NOTIFICATIONS 1 "# 1 = post a notification after boot when the status changed or something is wrong."
  nf_cfg_add BOOTLOOP_PROTECTION 1 "# 1 = disable this module automatically after too many unfinished boots in a row."
  nf_cfg_add PHANTOM_PROTECTION 1 "# 1 = (Android 12+) stop the system from killing child processes of Termux, chroot and\n# Redroid sessions. 0 = off, and the settings this module changed are put back."
  nf_cfg_add BOOTLOOP_MAX 2 "# Allowed unfinished boots in a row (1-20). The next one disables the module.\n# A boot counts as finished 45 s after Android reports boot completed."
  nf_cfg_add PHANTOM_PIN_FLAGS 1 "# 1 = also pin device_config so Google Play Services cannot reset the phantom value.\n# NOTE: this freezes ALL device_config syncing system-wide. Set 0 if you want other\n# flags to keep updating (the phantom value may then be reset now and then)."
  nf_cfg_add BACKUP_KEEP 10 "# How many files to keep in backup/ and exports/ (oldest are deleted). 0 = keep all."
  nf_cfg_add ENABLE_BOOT_HOOKS 0 "# 1 = after boot, run your own scripts from /data/adb/NestroForge/boot.d/*.sh as root.\n# OFF by default. Only root-owned files that nobody else can write are run."
}

# Load config with safe defaults. A syntax error must not kill the calling script
# (a failed `.` aborts a non-interactive sh), so the file is checked first.
nf_load_config() {
  ENABLE_KEYBOX=1
  KEYBOX_OVERWRITE_EXISTING=0
  ENABLE_ADB_LOCAL=0
  ADB_LOCAL_PORT=5555
  ADB_WATCHDOG=1
  ENABLE_DESCRIPTION=1
  ENABLE_TERMUX_LINK=1
  SECURITY_PATCH=""
  ENABLE_NOTIFICATIONS=1
  BOOTLOOP_PROTECTION=1
  BOOTLOOP_MAX=2
  PHANTOM_PROTECTION=1
  PHANTOM_PIN_FLAGS=1
  BACKUP_KEEP=10
  ENABLE_BOOT_HOOKS=0
  if [ -f "$CONFIG_FILE" ]; then
    if sh -n "$CONFIG_FILE" 2>/dev/null; then
      . "$CONFIG_FILE"
    else
      nf_log COMMON "config.sh has a syntax error, using defaults"
    fi
  fi
  # A bad value must never change behaviour silently in a risky direction: fall back to the
  # default. (`nf doctor` / `nf config check` still report the bad line.)
  for _K in $NF_CFG_KEYS; do
    eval "_V=\$$_K"
    nf_cfg_valid "$_K" "$_V" >/dev/null 2>&1 && continue
    case "$_K" in
      SECURITY_PATCH) SECURITY_PATCH="" ;;
      ADB_LOCAL_PORT) ADB_LOCAL_PORT=5555 ;;
      BOOTLOOP_MAX) BOOTLOOP_MAX=2 ;;
      BACKUP_KEEP) BACKUP_KEEP=10 ;;
      ENABLE_ADB_LOCAL|ENABLE_BOOT_HOOKS|KEYBOX_OVERWRITE_EXISTING) eval "$_K=0" ;;
      *) eval "$_K=1" ;;
    esac
  done
}

NF_CFG_KEYS="ENABLE_KEYBOX KEYBOX_OVERWRITE_EXISTING ENABLE_ADB_LOCAL ADB_LOCAL_PORT ADB_WATCHDOG ENABLE_DESCRIPTION ENABLE_TERMUX_LINK SECURITY_PATCH ENABLE_NOTIFICATIONS BOOTLOOP_PROTECTION BOOTLOOP_MAX PHANTOM_PROTECTION PHANTOM_PIN_FLAGS BACKUP_KEEP ENABLE_BOOT_HOOKS"

# nf_date_valid <YYYY-MM-DD> - prints the reason and returns 1 if it is not a real date
# (shared by config validation, nf patch and patch.sh)
nf_date_valid() {
  case "$1" in
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) ;;
    *) echo "'$1' is not YYYY-MM-DD"; return 1 ;;
  esac
  _DM="${1#*-}"; _DM="${_DM%-*}"
  _DD="${1##*-}"
  case "$_DM" in 0[1-9]|1[0-2]) ;; *) echo "bad month in '$1'"; return 1 ;; esac
  case "$_DD" in 0[1-9]|[12][0-9]|3[01]) ;; *) echo "bad day in '$1'"; return 1 ;; esac
  _DY=$(( 1${1%%-*} - 10000 ))    # leading 1 keeps sh from reading 0800 as octal
  case "$_DM" in
    02) _DX=28
        if [ $((_DY % 4)) -eq 0 ] && { [ $((_DY % 100)) -ne 0 ] || [ $((_DY % 400)) -eq 0 ]; }; then _DX=29; fi ;;
    04|06|09|11) _DX=30 ;;
    *) _DX=31 ;;
  esac
  [ "${_DD#0}" -le "$_DX" ] || { echo "day $_DD does not exist in month $_DM ('$1')"; return 1; }
  return 0
}

# nf_cfg_valid <KEY> <value> - prints the reason and returns 1 if the value is not acceptable
nf_cfg_valid() {
  case "$1" in
    ENABLE_KEYBOX|KEYBOX_OVERWRITE_EXISTING|ENABLE_ADB_LOCAL|ADB_WATCHDOG|ENABLE_DESCRIPTION|\
    ENABLE_TERMUX_LINK|ENABLE_NOTIFICATIONS|BOOTLOOP_PROTECTION|PHANTOM_PROTECTION|PHANTOM_PIN_FLAGS|ENABLE_BOOT_HOOKS)
      case "$2" in 0|1) ;; *) echo "must be 0 or 1"; return 1 ;; esac ;;
    ADB_LOCAL_PORT)
      case "$2" in ''|*[!0-9]*) echo "must be a number from 1024 to 65535"; return 1 ;; esac
      { [ "$2" -ge 1024 ] && [ "$2" -le 65535 ]; } || { echo "must be from 1024 to 65535"; return 1; } ;;
    BOOTLOOP_MAX)
      case "$2" in ''|*[!0-9]*) echo "must be a whole number from 1 to 20"; return 1 ;; esac
      { [ "$2" -ge 1 ] && [ "$2" -le 20 ]; } || { echo "must be from 1 to 20 (0 would disable the module on the next boot)"; return 1; } ;;
    BACKUP_KEEP)
      case "$2" in ''|*[!0-9]*) echo "must be a whole number (0 = keep all)"; return 1 ;; esac
      [ "$2" -le 1000 ] || { echo "must be 1000 or less"; return 1; } ;;
    SECURITY_PATCH)
      case "$2" in ''|0|off|auto) ;;
        *) nf_date_valid "$2" >/dev/null || { echo "must be a real date YYYY-MM-DD, auto, off or empty"; return 1; } ;;
      esac ;;
  esac
  return 0
}

# nf_config_problems - reads config.sh as TEXT (nothing is executed), prints one line per
# problem and returns 1 if there is any. Keys that are missing are fine (defaults apply).
nf_config_problems() {
  if [ ! -f "$CONFIG_FILE" ]; then echo "config.sh is missing"; return 1; fi
  if ! sh -n "$CONFIG_FILE" 2>/dev/null; then
    echo "config.sh has a syntax error (defaults are in use until it is fixed)"
    return 1
  fi
  _PB=0
  for _K in $NF_CFG_KEYS; do
    _L="$(grep "^$_K=" "$CONFIG_FILE" 2>/dev/null | tail -n 1 | tr -d '\r')"
    [ -n "$_L" ] || continue
    _VAL="${_L#*=}"; _VAL="${_VAL#\"}"; _VAL="${_VAL%\"}"
    _R="$(nf_cfg_valid "$_K" "$_VAL")" || { echo "$_K=$_VAL : $_R"; _PB=$((_PB + 1)); }
  done
  [ "$_PB" -eq 0 ]
}

# Property helpers: resetprop exists on Magisk and APatch (and recent KernelSU),
# setprop is the fallback.
nf_setprop() {
  if command -v resetprop >/dev/null 2>&1; then resetprop "$1" "$2"; else setprop "$1" "$2"; fi
}
nf_delprop() {
  if command -v resetprop >/dev/null 2>&1; then
    resetprop --delete "$1" 2>/dev/null || resetprop "$1" 0
  else
    setprop "$1" ""
  fi
}

# nf_config_set <KEY> <value> - change one known key from the command line.
# Only a fixed list of keys and only safe characters are accepted.
nf_config_set() {
  case " $NF_CFG_KEYS " in *" $1 "*) ;; *) echo "unknown key: $1" >&2; return 1 ;; esac
  case "$2" in *[!A-Za-z0-9._:-]*) echo "value has characters that are not allowed" >&2; return 1 ;; esac
  _M="$(nf_cfg_valid "$1" "$2")" || { echo "$1: $_M" >&2; return 1; }
  _CT="$CONFIG_FILE.nf.tmp"
  if grep -q "^$1=" "$CONFIG_FILE"; then
    sed "s|^$1=.*|$1=\"$2\"|" "$CONFIG_FILE" > "$_CT"
  else
    { cat "$CONFIG_FILE"; echo "$1=\"$2\""; } > "$_CT"
  fi
  chmod 600 "$_CT" && mv -f "$_CT" "$CONFIG_FILE"
}

nf_write_default_config
nf_load_config

# ── Small helpers ────────────────────────────────────────────────────────────
# nf_sum <file> - checksum used to tell "our" files from someone else's
nf_sum() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" 2>/dev/null | cut -d' ' -f1
  else
    cksum "$1" 2>/dev/null | cut -d' ' -f1,2 | tr ' ' '-'
  fi
}

# nf_ts_state - prints: OK | DISABLED | MISSING
nf_ts_state() {
  if [ ! -d "$TS_MODULE_DIR" ]; then
    echo MISSING
  elif [ -f "$TS_MODULE_DIR/disable" ] || [ -f "$TS_MODULE_DIR/remove" ]; then
    echo DISABLED
  else
    echo OK
  fi
}

# nf_status_of <name> <default> - read $DATA_DIR/.<NAME>_STATUS (name is case-insensitive)
nf_status_of() {
  _SN="$(echo "$1" | tr 'a-z' 'A-Z')"
  _V="$(cat "$DATA_DIR/.${_SN}_STATUS" 2>/dev/null)"
  echo "${_V:-$2}"
}

# nf_install_cli - keep /data/adb/NestroForge/bin/nf in sync with the module's copy
nf_install_cli() {
  [ -f "$MODDIR/nf.sh" ] || return 0
  mkdir -p "$DATA_DIR/bin"
  cmp -s "$MODDIR/nf.sh" "$DATA_DIR/bin/nf" 2>/dev/null || cp -f "$MODDIR/nf.sh" "$DATA_DIR/bin/nf"
  chmod 755 "$DATA_DIR/bin/nf"
}

# ── Termux integration ───────────────────────────────────────────────────────
# /data/adb is root-only, so a plain symlink from Termux to the real nf would end in
# "Permission denied" for Termux's (non-root) user. Instead a tiny launcher script is
# placed in Termux's bin folder: it runs the real nf through su, so `nf status` just works.

# nf_termux_state - prints: absent | not-initialised | unlinked | linked | foreign
#   absent          Termux is not installed
#   not-initialised Termux is installed but was never opened (no usr/bin yet)
#   unlinked        Termux is ready, no nf there
#   linked          our launcher is in place
#   foreign         an "nf" that is NOT ours is already there (never touched)
nf_termux_state() {
  if [ ! -d "$TERMUX_DIR" ]; then
    echo ABSENT
  elif [ ! -d "$TERMUX_BIN" ]; then
    echo NOT-INITIALISED
  elif [ ! -e "$TERMUX_LINK" ] && [ ! -L "$TERMUX_LINK" ]; then
    echo UNLINKED
  elif grep -q "$NF_LAUNCHER_MARK" "$TERMUX_LINK" 2>/dev/null; then
    echo LINKED
  else
    echo FOREIGN
  fi
}

# nf_termux_link - create/refresh the launcher. Return codes:
#   0 = launcher in place   2 = Termux not installed   3 = Termux never opened
#   4 = a foreign nf is in the way (left alone)   1 = error
nf_termux_link() {
  case "$(nf_termux_state)" in
    ABSENT)          return 2 ;;
    NOT-INITIALISED) return 3 ;;
    FOREIGN)         nf_log TERMUX "A different 'nf' exists in Termux, left alone"; return 4 ;;
  esac

  _OWNER="$(stat -c '%u:%g' "$TERMUX_DIR/files" 2>/dev/null)"
  [ -n "$_OWNER" ] || { nf_log TERMUX "Cannot read Termux owner"; return 1; }

  _TMP="$TERMUX_BIN/.NF-LAUNCHER.$$"
  cat > "$_TMP" <<'NFLAUNCHER'
#!/data/data/com.termux/files/usr/bin/sh
# NestroForge-launcher
# Put here by the NestroForge Magisk module and removed when the module is uninstalled.
# Runs the root-only nf tool through su, so `nf status` works without typing su -c.
NF=/data/adb/NestroForge/bin/nf
# Termux's library paths can break the su binary
unset LD_PRELOAD LD_LIBRARY_PATH
if [ "$(id -u)" = "0" ]; then
  exec "$NF" "$@"
fi
CMD="$NF"
for a in "$@"; do
  q=$(printf '%s' "$a" | sed "s/'/'\\\\''/g")
  CMD="$CMD '$q'"
done
exec su -c "$CMD"
NFLAUNCHER

  # Already identical? Then there is nothing to do (no rewrite on every boot).
  if [ -f "$TERMUX_LINK" ] && cmp -s "$_TMP" "$TERMUX_LINK"; then
    rm -f "$_TMP"
    return 0
  fi

  # Same owner and SELinux label as Termux's own files, otherwise Termux cannot run it
  _CTX="$(stat -c %C "$TERMUX_BIN" 2>/dev/null)"
  if chown "$_OWNER" "$_TMP" && chmod 755 "$_TMP"; then
    [ -n "$_CTX" ] && [ "$_CTX" != "?" ] && chcon "$_CTX" "$_TMP" 2>/dev/null
    if mv -f "$_TMP" "$TERMUX_LINK"; then
      nf_log TERMUX "Launcher installed at $TERMUX_LINK"
      return 0
    fi
  fi
  rm -f "$_TMP"
  nf_log TERMUX "Failed to install the launcher"
  return 1
}

# nf_termux_unlink - remove the launcher, but only if it is ours
nf_termux_unlink() {
  [ "$(nf_termux_state)" = "LINKED" ] || return 0
  rm -f "$TERMUX_LINK" && nf_log TERMUX "Launcher removed from $TERMUX_LINK"
  return 0
}

nf_quote() {
  printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"
}

# ── Notifications ────────────────────────────────────────────────────────────
# nf_notify <title> <text> [tag] - posts through `cmd notification` (as the shell
# package). Runs in the background with a timeout so it can never stall a script.
nf_notify() {
  [ "$ENABLE_NOTIFICATIONS" = "1" ] || return 0
  command -v cmd >/dev/null 2>&1 || return 0
  
  _title=$(nf_quote "$1")
  _body=$(nf_quote "$2")
  _tag=$(nf_quote "${3:-nestroforge}")
  notif="cmd notification post -S bigtext -t $_title $_tag $_body"
  
  (
    if [ "$(id -u)" = "2000" ]; then
      set -- sh -c "$notif"
    else
      set -- su 2000 -c "$notif"
    fi
    if command -v timeout >/dev/null 2>&1; then
      timeout 15 "$@"
    else
      "$@"
    fi
  ) >/dev/null 2>&1 &
}

# nf_summary - one-line state used by the description and the notification
nf_summary() {
  _P="$(nf_status_of PATCH OFF)"
  _S="Keybox: $(nf_status_of KEYBOX UNKNOWN) | Tricky Store: $(nf_ts_state) | ADB: $(nf_status_of ADB OFF)"
  [ "$_P" = "OFF" ] || _S="$_S | Patch: $_P"
  echo "$_S"
}

# nf_has_problem - return 0 if something needs attention
nf_has_problem() {
  _KB="$(nf_status_of KEYBOX UNKNOWN)"
  if [ "$ENABLE_KEYBOX" = "1" ]; then
    case "$_KB" in OK) ;; *) return 0 ;; esac
    [ "$(nf_ts_state)" = "OK" ] || return 0
  fi
  [ "$(nf_status_of ADB OFF)" = "BLOCKED" ] && return 0
  case "$(nf_status_of PATCH OFF)" in INVALID|ERROR) return 0 ;; esac
  [ "$(nf_status_of PHANTOM OFF)" = "ERROR" ] && return 0
  return 1
}

# nf_notify_changes - notify only when the overall state differs from the last
# notification, so a healthy device is not nagged on every boot.
nf_notify_changes() {
  _STATE="$(nf_summary)"
  [ "$_STATE" = "$(cat "$DATA_DIR/.LAST_NOTIFIED" 2>/dev/null)" ] && return 0
  echo "$_STATE" > "$DATA_DIR/.LAST_NOTIFIED"
  if nf_has_problem; then
    nf_notify "NestroForge: Needs attention" "$_STATE" status
  else
    nf_notify "NestroForge: All OK" "$_STATE" status
  fi
}

# ── Description ──────────────────────────────────────────────────────────────
# nf_refresh_description - write the live status into module.prop.
# update-description.sh keeps the ORIGINAL description in module.prop.bak, so
# running this on every boot never stacks text.
nf_refresh_description() {
  [ "$ENABLE_DESCRIPTION" = "1" ] || return 0
  [ -f "$MODDIR/update-description.sh" ] || return 0
  _ICON="✅"
  nf_has_problem && _ICON="⚠️"
  sh "$MODDIR/update-description.sh" -backup -prepend -desc "$_ICON $(nf_summary) |"
}

# ── Boot-loop protection ─────────────────────────────────────────────────────
# post-fs-data.sh calls nf_bootloop_check at every boot; service.sh calls
# nf_bootloop_ok 45 s after Android finished booting. If the counter is not
# cleared BOOTLOOP_MAX times in a row, the module disables itself (creates
# <module>/disable) and stays out of the next boot.
# Returns 0 = carry on, 1 = tripped (caller must stop).
nf_bootloop_check() {
  if [ "$BOOTLOOP_PROTECTION" != "1" ]; then
    rm -f "$BOOT_COUNT_FILE"
    return 0
  fi
  if [ -f "$TRIP_FILE" ]; then
    # Same boot that tripped: the disable file is still there
    [ -f "$MODDIR/disable" ] && return 1
    # The user re-enabled the module: start counting from zero again
    rm -f "$TRIP_FILE"
    echo 0 > "$BOOT_COUNT_FILE"
    nf_log BOOTLOOP "Module re-enabled, boot-loop counter reset"
  fi
  _N=$(( $(cat "$BOOT_COUNT_FILE" 2>/dev/null) + 0 ))
  _N=$((_N + 1))
  echo "$_N" > "$BOOT_COUNT_FILE"
  if [ "$_N" -gt "$BOOTLOOP_MAX" ]; then
    touch "$MODDIR/disable"
    echo "$(date '+%Y-%m-%d %H:%M:%S') unfinished boots: $_N" > "$TRIP_FILE"
    echo 0 > "$BOOT_COUNT_FILE"
    nf_log BOOTLOOP "TRIPPED after $_N unfinished boots - module disabled"
    return 1
  fi
  nf_log BOOTLOOP "Boot attempt $_N of $BOOTLOOP_MAX allowed"
  return 0
}

# nf_bootloop_ok - the boot finished and stayed up: clear the counter
nf_bootloop_ok() {
  [ "$BOOTLOOP_PROTECTION" = "1" ] || return 0
  echo 0 > "$BOOT_COUNT_FILE"
  nf_log BOOTLOOP "Boot finished, counter cleared"
}

# nf_bootloop_reset - used by `nf bootloop reset`: re-enable and clear everything
nf_bootloop_reset() {
  rm -f "$TRIP_FILE" "$MODDIR/disable"
  echo 0 > "$BOOT_COUNT_FILE"
  nf_log BOOTLOOP "Reset by user (module re-enabled for the next boot)"
}

# ── Phantom process protection (Android 12+) ────────────────────────────────
# The marker file exists only while THIS module changed settings, and lists what it changed
# (settings, maxproc, sync), so turning the feature off (or uninstalling) puts back exactly
# that and nothing else. It is written BEFORE anything is changed, so a half-applied state is
# still undone later. An empty marker (written by v1.9.0) means all three.
PHANTOM_MARKER="$DATA_DIR/.PHANTOM_APPLIED"
PHANTOM_PROP=persist.sys.fflag.override.settings_enable_monitor_phantom_procs

# nf_phantom_early - post-fs-data: set the early-boot flag (or drop it when switched off)
nf_phantom_early() {
  [ "$(getprop ro.build.version.sdk)" -ge 31 ] 2>/dev/null || return 0
  if [ "$PHANTOM_PROTECTION" = "1" ]; then
    nf_setprop "$PHANTOM_PROP" false
    # remember that we set it, so switching the feature off later removes it again
    [ -f "$PHANTOM_MARKER" ] || echo "prop" > "$PHANTOM_MARKER"
  elif [ -f "$PHANTOM_MARKER" ]; then
    nf_delprop "$PHANTOM_PROP"
  fi
}

# nf_phantom_apply - after boot: apply or revert, verify, record the status
nf_phantom_apply() {
  if [ "$(getprop ro.build.version.sdk)" -lt 31 ] 2>/dev/null; then
    echo UNSUPPORTED > "$DATA_DIR/.PHANTOM_STATUS"; return 0
  fi
  if [ "$PHANTOM_PROTECTION" != "1" ]; then
    if [ -f "$PHANTOM_MARKER" ]; then
      nf_phantom_revert
    fi
    echo OFF > "$DATA_DIR/.PHANTOM_STATUS"; return 0
  fi
  # What an earlier run recorded (an empty marker is the one v1.9.0 wrote: all three)
  if [ -f "$PHANTOM_MARKER" ]; then
    _OLDPM="$(cat "$PHANTOM_MARKER" 2>/dev/null)"
    [ -n "$_OLDPM" ] || _OLDPM="prop settings maxproc sync"
  else
    _OLDPM=""
  fi
  _PM="prop settings maxproc"
  [ "$PHANTOM_PIN_FLAGS" = "1" ] && _PM="$_PM sync"
  echo "$_PM" > "$PHANTOM_MARKER"            # record first, change second
  settings put global settings_enable_monitor_phantom_procs false 2>/dev/null
  device_config put activity_manager max_phantom_processes 2147483647 2>/dev/null
  if [ "$PHANTOM_PIN_FLAGS" = "1" ]; then
    # Without this, Google Play Services can push the defaults back
    device_config set_sync_disabled_for_tests persistent 2>/dev/null
  else
    case " $_OLDPM " in *" sync "*) device_config set_sync_disabled_for_tests none >/dev/null 2>&1 ;; esac
  fi
  if [ "$(settings get global settings_enable_monitor_phantom_procs 2>/dev/null)" = "false" ] &&
     [ "$(device_config get activity_manager max_phantom_processes 2>/dev/null)" = "2147483647" ]; then
    echo ON > "$DATA_DIR/.PHANTOM_STATUS"
    nf_log PHANTOM "Phantom process killer disabled (verified)"
  else
    echo ERROR > "$DATA_DIR/.PHANTOM_STATUS"
    nf_log PHANTOM "Could not verify the phantom process settings (see: nf phantom status)"
  fi
}

# nf_phantom_revert - undo only what this module did
nf_phantom_revert() {
  _PM="$(cat "$PHANTOM_MARKER" 2>/dev/null)"
  [ -n "$_PM" ] || _PM="prop settings maxproc sync"      # marker from v1.9.0
  case " $_PM " in *" settings "*) settings delete global settings_enable_monitor_phantom_procs >/dev/null 2>&1 ;; esac
  case " $_PM " in *" maxproc "*) device_config delete activity_manager max_phantom_processes >/dev/null 2>&1 ;; esac
  case " $_PM " in *" sync "*) device_config set_sync_disabled_for_tests none >/dev/null 2>&1 ;; esac
  nf_delprop "$PHANTOM_PROP"
  rm -f "$PHANTOM_MARKER"
  nf_log PHANTOM "Reverted: settings and device_config sync restored to system defaults"
}

# ── Housekeeping ─────────────────────────────────────────────────────────────
# nf_migrate_legacy - v1.9.0 renamed every hidden state file to upper case. Carry old
# lowercase ones over (or drop them when the new one already exists) and remove stale temp files.
nf_migrate_legacy() {
  rm -rf "$DATA_DIR"/.restore.* "$DATA_DIR"/.doctor_cert.* 2>/dev/null
  rm -f "$TERMUX_BIN"/.nf-launcher.* 2>/dev/null
  for _OF in "$DATA_DIR"/.[a-z]*; do
    [ -f "$_OF" ] || continue
    _BN="${_OF##*/}"
    _NN="$(echo "$_BN" | tr 'a-z' 'A-Z')"
    [ "$_NN" != "$_BN" ] || continue
    if [ -e "$DATA_DIR/$_NN" ]; then rm -f "$_OF"; else mv -f "$_OF" "$DATA_DIR/$_NN"; fi
  done
  return 0
}

# nf_prune_group <dir> <name prefix> - keep only the newest BACKUP_KEEP files with that prefix
nf_prune_group() {
  [ "$BACKUP_KEEP" -gt 0 ] 2>/dev/null || return 0
  [ -d "$1" ] || return 0
  ls -1t "$1" 2>/dev/null | grep "^$2" | tail -n +$((BACKUP_KEEP + 1)) | while IFS= read -r _PF; do
    rm -f "$1/$_PF"
  done
  return 0
}

# nf_prune_all - every kind of backup / export is pruned separately, so many keybox backups
# can never push out your config backups
nf_prune_all() {
  for _G in keybox.xml. config.sh. security_patch.txt.; do nf_prune_group "$DATA_DIR/backup" "$_G"; done
  nf_prune_group "$DATA_DIR/exports" NestroForge-backup-
  nf_prune_group "$DATA_DIR/exports" NestroForge-report-
  return 0
}

# ── Boot hooks (optional, off by default) ────────────────────────────────────
# Your own scripts in $DATA_DIR/boot.d/*.sh run as root after boot when ENABLE_BOOT_HOOKS=1,
# in name order, each limited to 60 s. A script is only run if it is a regular file (no symlink),
# owned by root and not writable by group/other. Output goes to $DATA_DIR/hooks.log.
HOOKS_DIR="$DATA_DIR/boot.d"
HOOKS_LOG="$DATA_DIR/hooks.log"
HOOK_TIMEOUT=60

# nf_hook_ok <file> - 0 if it is safe to run as root
nf_hook_ok() {
  [ -f "$1" ] && [ ! -L "$1" ] || return 1
  _HS="$(stat -c '%u %A' "$1" 2>/dev/null)" || return 1
  [ "${_HS%% *}" = "0" ] || return 1
  _HP="${_HS#* }"
  [ "$(echo "$_HP" | cut -c6)" = "-" ] && [ "$(echo "$_HP" | cut -c9)" = "-" ]
}

# nf_hooks_list - one line per script
nf_hooks_list() {
  _HN=0
  for _H in "$HOOKS_DIR"/*.sh; do
    [ -e "$_H" ] || continue
    _HN=$((_HN + 1))
    if nf_hook_ok "$_H"; then echo "  ok       ${_H##*/}"; else echo "  SKIPPED  ${_H##*/}  (needs: root-owned, no symlink, not writable by group/other)"; fi
  done
  [ "$_HN" -gt 0 ] || echo "  (no scripts in $HOOKS_DIR)"
  if [ "$ENABLE_BOOT_HOOKS" = "1" ]; then echo "Boot hooks are ON (ENABLE_BOOT_HOOKS=1)"; else echo "Boot hooks are OFF (nf config set ENABLE_BOOT_HOOKS 1)"; fi
}

# nf_run_hooks [force] - run the scripts (force = also when ENABLE_BOOT_HOOKS is 0)
nf_run_hooks() {
  [ "$ENABLE_BOOT_HOOKS" = "1" ] || [ "$1" = "force" ] || return 0
  [ -d "$HOOKS_DIR" ] || return 0
  : > "$HOOKS_LOG"; chmod 600 "$HOOKS_LOG" 2>/dev/null
  for _H in "$HOOKS_DIR"/*.sh; do
    [ -e "$_H" ] || continue
    if ! nf_hook_ok "$_H"; then
      nf_log HOOKS "Skipped ${_H##*/}: must be a root-owned regular file that group/other cannot write"
      continue
    fi
    nf_log HOOKS "Running ${_H##*/}"
    echo "=== ${_H##*/} $(date '+%H:%M:%S')" >> "$HOOKS_LOG"
    if command -v timeout >/dev/null 2>&1; then
      timeout "$HOOK_TIMEOUT" sh "$_H" >> "$HOOKS_LOG" 2>&1
    else
      sh "$_H" >> "$HOOKS_LOG" 2>&1
    fi
    nf_log HOOKS "${_H##*/} finished (exit $?)"
  done
  return 0
}

# ── Apply everything / status / log (shared by service.sh, action.sh, nf) ────
nf_apply_all() {
  nf_phantom_apply
  # keybox.sh handles ENABLE_KEYBOX=0 itself (it records "disabled"), so the
  # status never goes stale after the switch is turned off.
  sh "$MODDIR/keybox.sh"
  sh "$MODDIR/patch.sh"
  . "$MODDIR/adb-local.sh"
  if [ "$ENABLE_ADB_LOCAL" = "1" ]; then
    adb_local_enable
    adb_watchdog_start
  elif [ -f "$ADB_LOCAL_MARKER" ]; then
    adb_local_disable
  else
    adb_set_status OFF
  fi
  if [ "$ENABLE_TERMUX_LINK" = "1" ]; then
    nf_termux_link
  else
    nf_termux_unlink
  fi
  nf_refresh_description
}

nf_print_status() {
  echo "NestroForge $(grep -m1 '^version=' "$MODDIR/module.prop" 2>/dev/null | cut -d= -f2-)"
  echo "------------------------------"
  echo "Tricky Store  : $(nf_ts_state)"
  echo "Keybox        : $(nf_status_of KEYBOX UNKNOWN)"
  echo "Security patch: $(nf_status_of PATCH OFF)"
  _AS="$(nf_status_of ADB OFF)"
  echo "Local ADB     : $_AS"
  case "$_AS" in LOOPBACK:*) echo "                (Termux: adb connect localhost:${_AS#LOOPBACK:})" ;; esac
  echo "Termux nf     : $(nf_termux_state)"
  echo "Phantom guard : $(nf_status_of PHANTOM OFF)"
  [ "$ENABLE_BOOT_HOOKS" = "1" ] && _BH=on || _BH=off
  echo "Boot hooks    : $_BH"
  [ "$ENABLE_NOTIFICATIONS" = "1" ] && _NT=on || _NT=off
  echo "Notifications : $_NT"
  if [ "$BOOTLOOP_PROTECTION" = "1" ]; then
    _BG="on, unfinished boots $(cat "$BOOT_COUNT_FILE" 2>/dev/null || echo 0)/$BOOTLOOP_MAX"
    [ -f "$TRIP_FILE" ] && _BG="$_BG, TRIPPED ($(cat "$TRIP_FILE"))"
  else
    _BG=off
  fi
  echo "Boot guard    : $_BG"
  echo "Data folder   : $DATA_DIR"
}

# nf_show_log [lines]
nf_show_log() {
  tail -n "${1:-15}" "$LOGFILE" 2>/dev/null || echo "(No log yet)"
}
