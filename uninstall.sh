#!/system/bin/sh
# uninstall.sh - runs when the root manager removes this module (early in the next boot)
# The module folder is still there, so ${0%/*} points at it.

MODDIR=${0%/*}
. "$MODDIR/common.sh"
. "$MODDIR/adb-local.sh"

# Drop the local ADB only if this module enabled it
adb_local_disable

# Remove the Termux 'nf' launcher (only if this module put it there)
nf_termux_unlink

# Phantom protection: drop the early-boot flag now. `settings` and `device_config` only
# work once Android is up and this folder is about to be deleted, so a self-contained
# background job puts those back after boot (only if this module had changed them).
if [ -f "$PHANTOM_MARKER" ]; then
  nf_delprop "$PHANTOM_PROP"
  M="$PHANTOM_MARKER"
  # the marker lists what this module changed (an empty one is from v1.9.0: all of it)
  PM="$(cat "$M" 2>/dev/null)"
  [ -n "$PM" ] || PM="prop settings maxproc sync"
  (
    i=0
    until [ "$(getprop sys.boot_completed)" = "1" ] || [ "$i" -ge 90 ]; do sleep 2; i=$((i + 1)); done
    case " $PM " in *" settings "*) settings delete global settings_enable_monitor_phantom_procs >/dev/null 2>&1 ;; esac
    case " $PM " in *" maxproc "*) device_config delete activity_manager max_phantom_processes >/dev/null 2>&1 ;; esac
    case " $PM " in *" sync "*) device_config set_sync_disabled_for_tests none >/dev/null 2>&1 ;; esac
    rm -f "$M"
  ) >/dev/null 2>&1 </dev/null &
fi

# Your own files in /data/adb/NestroForge (config.sh, keybox.xml, backups, log) are
# left in place on purpose. Delete that folder by hand for a full cleanup.
# The keybox already copied into Tricky Store is also left alone.
