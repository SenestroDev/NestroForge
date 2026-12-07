#!/system/bin/sh
# action.sh - runs when the user taps the Action button in the root manager app
# (Magisk 27+, recent KernelSU and APatch)
#
# Small menu driven with the volume keys:
#   Volume DOWN = move the arrow to the next entry
#   Volume UP   = select (run) the highlighted entry
# If the keys cannot be read (or nothing is pressed for 30 s at the start), the
# status is simply printed once.
#
# While this script runs the volume of the media/ring streams is pinned to the
# value it had at start, so the volume keys only act as menu keys.

MODDIR="${0%/*}"
. "$MODDIR/common.sh"
. "$MODDIR/doctor.sh"

VOLPID=""
LOCK=""
STREAMS="3 2"        # 3 = media, 2 = ring. Add 5 (notification) / 0 (call) if needed
VOL_POLL=0.3         # seconds between checks; every check starts a `cmd` process, keep it >= 0.2
TTY=0
[ -t 1 ] && TTY=1

# ---------------------------------------------------------------------------
# Volume lock
# ---------------------------------------------------------------------------
VOLCMD=""
if command -v cmd >/dev/null 2>&1 && cmd media_session volume --stream 3 --get 2>&1 | grep -q 'volume is'; then
  VOLCMD="cmd media_session"
elif command -v media >/dev/null 2>&1 && media volume --stream 3 --get 2>&1 | grep -q 'volume is'; then
  VOLCMD="media"
fi

vol_get() {
  $VOLCMD volume --stream "$1" --get 2>/dev/null | sed -n 's/.*volume is \([0-9][0-9]*\).*/\1/p' | head -n 1
}

vol_set() {
  $VOLCMD volume --stream "$1" --set "$2" >/dev/null 2>&1
}

lock_volume() {
  [ -n "$VOLCMD" ] || return
  for _S in $STREAMS; do
    _V="$(vol_get "$_S")"
    [ -n "$_V" ] && LOCK="$LOCK $_S:$_V"
  done
  [ -n "$LOCK" ] || return
  (
    while :; do
      for _P in $LOCK; do
        _S="${_P%%:*}"; _T="${_P##*:}"
        _C="$(vol_get "$_S")"
        [ -n "$_C" ] && [ "$_C" != "$_T" ] && vol_set "$_S" "$_T"
      done
      sleep "$VOL_POLL"
    done
  ) >/dev/null 2>&1 &
  VOLPID=$!
}

cleanup() {
  [ -n "$VOLPID" ] && kill "$VOLPID" 2>/dev/null
  VOLPID=""
  for _P in $LOCK; do vol_set "${_P%%:*}" "${_P##*:}"; done
  LOCK=""
}
# EXIT restores the volume. INT/TERM must also LEAVE: a trap alone would run cleanup and then
# carry on with the menu loop.
trap cleanup EXIT
trap 'cleanup; exit 130' INT TERM

# ---------------------------------------------------------------------------
# Key reading (chooseport method, chainfire / ianmacd)
# getevent runs for 1 second per round, grep stops at the first volume key DOWN
# event. Touch events are ignored. Sets KEY to UP, DOWN, TIMEOUT or NOKEY.
# ---------------------------------------------------------------------------
GE=/system/bin/getevent
[ -x "$GE" ] || GE="$(command -v getevent 2>/dev/null)"

read_key() {
  KEY=NOKEY
  [ -n "$GE" ] || return
  command -v timeout >/dev/null 2>&1 || return

  _PATTERN="KEY_VOLUMEUP.*DOWN|KEY_VOLUMEDOWN.*DOWN"
  _END=$(( $(date +%s) + $1 ))
  while [ "$(date +%s)" -lt "$_END" ]; do
    _LINE=$(timeout -s 2 1 "$GE" -lq 2>/dev/null | grep -m 1 -E "$_PATTERN")
    case "$_LINE" in
      *KEY_VOLUMEUP*DOWN*)   sleep 0.2; KEY=UP;   return ;;
      *KEY_VOLUMEDOWN*DOWN*) sleep 0.2; KEY=DOWN; return ;;
    esac
  done
  KEY=TIMEOUT
}

# ---------------------------------------------------------------------------
# Menu
# ---------------------------------------------------------------------------
NITEMS=10
EXIT_ITEM=9

opt_name() {
  case "$1" in
    0) echo "Status" ;;
    1) echo "Last log lines" ;;
    2) echo "Re-apply everything" ;;
    3) echo "Run doctor (check setup)" ;;
    4) if [ "$ENABLE_ADB_LOCAL" = "1" ]; then echo "Turn local ADB off"; else echo "Turn local ADB on"; fi ;;
    5) echo "Reset boot guard" ;;
    6) echo "Send sample notification" ;;
    7) if [ "$PHANTOM_PROTECTION" = "1" ]; then echo "Turn phantom protection off"; else echo "Turn phantom protection on"; fi ;;
    8) echo "Back up config" ;;
    9) echo "Exit" ;;
  esac
}

print_items() {
  [ "$TTY" = "1" ] && printf '\r\033[2K'
  echo "Vol DOWN = move   |   Vol UP = select"
  _I=0
  while [ "$_I" -lt "$NITEMS" ]; do
    [ "$TTY" = "1" ] && printf '\r\033[2K'
    if [ "$_I" = "$SEL" ]; then echo "  > $(opt_name $_I)"; else echo "    $(opt_name $_I)"; fi
    _I=$((_I + 1))
  done
}

draw_menu() {
  echo ""
  print_items
}

# Real terminal: the arrow moves in place. The root manager's output view cannot move the
# cursor, so there only the newly highlighted entry is printed (one line).
move_arrow() {
  if [ "$TTY" = "1" ]; then
    printf '\033[%dA' $((NITEMS + 1))
    print_items
  else
    echo "  > $(opt_name "$SEL")"
  fi
}

run_option() {
  echo ""
  case "$1" in
    0) nf_print_status ;;
    1) nf_show_log 15 ;;
    2) echo "Re-applying keybox, security patch, local ADB and description..."
       nf_apply_all
       nf_notify_changes
       echo "Done."
       nf_print_status ;;
    3) nf_doctor ;;
    4) if [ "$ENABLE_ADB_LOCAL" = "1" ]; then _N=0; else _N=1; fi
       echo "Switching local ADB $([ "$_N" = "1" ] && echo on || echo off) (this restarts adbd and drops open ADB sessions)..."
       nf_config_set ENABLE_ADB_LOCAL "$_N"
       nf_load_config
       nf_apply_all
       nf_notify_changes
       echo "Local ADB: $(nf_status_of ADB OFF)" ;;
    5) nf_bootloop_reset
       echo "Boot guard reset. The module runs again on the next boot." ;;
    6) if [ "$ENABLE_NOTIFICATIONS" = "1" ]; then
         nf_notify "NestroForge" "A sample notification from the Action menu." sample
         echo "Sample notification sent."
       else
         echo "Notifications are off (nf notify on)."
       fi ;;
    7) if [ "$PHANTOM_PROTECTION" = "1" ]; then _N=0; else _N=1; fi
       nf_config_set PHANTOM_PROTECTION "$_N"
       nf_load_config
       nf_phantom_early
       nf_phantom_apply
       nf_refresh_description
       echo "Phantom guard: $(nf_status_of PHANTOM OFF)" ;;
    8) _BF="$DATA_DIR/exports/NestroForge-backup-$(date +%Y%m%d-%H%M%S).tar"
       mkdir -p "$DATA_DIR/exports"
       if ( umask 077; tar -cf "$_BF" -C "$DATA_DIR" config.sh ) 2>/dev/null; then
         chmod 600 "$_BF"; nf_prune_all
         echo "Saved: $_BF (config only, no keybox)"
       else
         echo "Backup failed"
       fi ;;
  esac
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
SEL=0
USED=0
KEY=NOKEY

lock_volume
draw_menu
while true; do
  read_key 30
  case "$KEY" in
    DOWN) SEL=$(( (SEL + 1) % NITEMS ))
          move_arrow ;;
    UP)   [ "$SEL" = "$EXIT_ITEM" ] && break
          run_option "$SEL"
          USED=1
          draw_menu ;;
    *)    if [ "$USED" = "0" ]; then
            echo ""
            echo "(no key press detected - showing status)"
            run_option 0
          fi
          break ;;
  esac
done

cleanup
echo ""
echo "Tip: from Termux just type  nf help"
