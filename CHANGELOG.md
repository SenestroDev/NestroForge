# Changelog

All notable changes to NestroForge are listed here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [2.0.0] - 2026-12-04

### Fixed
- `nf status`, the Action menu and `nf doctor` showed `off` (lowercase) for local ADB when it was off, and `nf doctor` printed nothing at all for the Local ADB section. The status is now always `OFF`.
- `BOOTLOOP_MAX=0` was accepted and made the boot guard disable the module on the very next boot. The allowed range is now 1-20, in `nf config set`, `nf config check` and when the config is loaded.
- A bad value in `config.sh` no longer changes behaviour silently: invalid values fall back to the safe default at load time (`nf doctor` and `nf config check` still point at the line).
- `SECURITY_PATCH` accepted 29 February in years that are not leap years. The date check now knows leap years (and no longer trips over years with leading zeros).
- Phantom protection only wrote its marker after the settings were verified, so a half-applied state was never undone by `off`, `nf clean` or uninstall. The marker is now written first and lists what was changed (`prop`, `settings`, `maxproc`, `sync`); only those are put back.
- `nf backup mybackup.tar` and `nf log export report.txt` (a bare file name) created a *directory* with that name and then failed. They now write the file in the current folder.
- `nf restore` accepted archives whose `config.sh` had well-formed lines with invalid values (for example `BOOTLOOP_MAX=0`). Values are now validated before anything is replaced.
- Action menu: Ctrl+C / TERM ran the cleanup and then carried on with the menu loop. It now exits.
- `nf log abc` is refused instead of failing inside `tail`.
- Local ADB: the "IPv6 is active but ip6tables is missing" check counted the loopback `::1` address, so a device with only loopback IPv6 was treated as exposed. Only real interfaces count now.
- The lowercase hidden files from before 1.9.0 were never cleaned up (the 1.9.0 notes said they were). They are now renamed or removed at install and at every boot.
- A leftover `system.prop` in the repo/zip forced the phantom flag at early boot regardless of `PHANTOM_PROTECTION=0`. The installer drops it, `nf doctor` warns about it, and `build.sh` refuses to build with active lines in it.

### Added
- `nf version`, `nf status --short` (one line, handy for widgets/Tasker), `nf log clear`.
- `nf target find WORD`: lists installed packages containing WORD, to copy into `nf target add`.
- `nf config reset --yes`: saves `config.sh` to `backup/` and writes fresh defaults.
- Boot hooks (off by default): `ENABLE_BOOT_HOOKS=1` runs your scripts from `/data/adb/NestroForge/boot.d/*.sh` as root after boot, in the background, 60 s limit each. Only root-owned regular files that group/other cannot write are run. `nf hooks [list|run]`, output in `hooks.log`.
- `BACKUP_KEEP` (default `10`): old files in `backup/` and `exports/` are deleted, each kind separately, so keybox backups can never push out config backups. `0` keeps everything.
- `PHANTOM_PIN_FLAGS` (default `1`): the `device_config` sync pin that stops Google Play Services resetting the phantom value freezes *all* device_config syncing. Set it to `0` to leave that alone; the pin is released again if it was set before.
- Action menu: turn phantom protection on/off, back up the config.
- `nf status` shows the `adb connect localhost:PORT` line while local ADB is on.
- `nf doctor`: boot-hook check, config file permissions, stale `system.prop`.
- `build.sh`: refuses a lower `versionCode` than the last release, and writes `dist/<zip>.sha256`.

### Changed
- `nf config set` / `nf config check` know the three new keys.

## [1.9.0] - 2026-11-30

### Fixed
- Termux launcher: the state checks compared lowercase names against the uppercase values `nf_termux_state` prints, so a foreign `nf` in Termux could be overwritten and "Termux not installed" was reported as an error. Return codes 2, 3 and 4 now work as documented.
- `nf keybox status`, `nf patch show`, `nf adb status` and the Action menu read status files with the wrong letter case and always showed `unknown` / `off`. `nf_status_of` is now case-insensitive and every caller uses the real names.
- A security-patch `ERROR` or `INVALID` status is now really counted as a problem (notification, description, doctor). `nf patch set` exits 1 on bad input.
- `nf doctor` no longer reports a missing firewall rule when local ADB is on (the port was parsed from `LOOPBACK:<port>` with the wrong case).
- The reinstall step now clears `.LAST_NOTIFIED` (it used a different spelling).
- `nf patch set` checks the date before saving it, so a bad date never reaches `config.sh`.

### Changed
- Phantom process protection is now controlled by `PHANTOM_PROTECTION` (default `1`) and `nf phantom [on|off|status]`. It records what it changed, verifies the values after setting them, and the log no longer claims success when it failed. Android 11 and older are skipped.
- Turning it off, `nf clean`, and uninstalling put back `settings_enable_monitor_phantom_procs`, `max_phantom_processes` and the `device_config` sync switch, but only if this module changed them.
- `system.prop` is gone: the early-boot flag is set from `post-fs-data.sh`, so it follows the config key. The 230 lines of commented-out device tweaks were removed.
- `nf config set` writes atomically; the config file and log are created with mode 600; one shared key list and one shared date validator replace three copies.
- Local ADB watchdog checks every 30 s and is started with `setsid` so it survives a `su -c` session.
- `build.sh` no longer requires `system.prop` or `system/etc/hosts`. `keybox.xml` stays bundled; a keybox at `/data/adb/NestroForge/keybox.xml` still wins.
- Every hidden file the module creates now has an uppercase name (`.BOOT_COUNT`, `.BOOTLOOP_TRIPPED`, `.DOCTOR_CERT.*`, `.NF-LAUNCHER.*`, `.RESTORE.*`); the old lowercase ones are removed on update.

### Added
- `nf target export [file]` and `nf target import FILE`.
- `nf clean [--yes]`: undo local ADB, the Termux launcher and the phantom settings without touching your files.

## [1.8.0] - 2026-11-29

### Added
- Phantom process protection for Android 12+. Android normally caps the child processes an app can spawn and kills the oldest ones, which hits Termux sessions, chroot environments and Redroid helpers. The module now turns this off:
  - `system.prop`: `persist.sys.fflag.override.settings_enable_monitor_phantom_procs=false`, applied at early boot.
  - `service.sh`: after boot completes it sets `settings_enable_monitor_phantom_procs` to `false`, raises `max_phantom_processes` to the maximum, and sets `device_config set_sync_disabled_for_tests persistent` so Google Play Services cannot reset the value.
  - Runs after the boot-loop guard check and independently of `nf_apply_all`, so it is skipped when the module is disabled but never blocked by a failure in the other steps.
  - Always on for now; there is no config key for it yet.

## [1.7.0] - 2026-11-27

### Added
- `nf` works directly inside Termux. The installer adds a small launcher to Termux's bin folder that runs the root-only tool through `su`, so `su -c "nf ..."` is no longer needed.
  - Only added when Termux is installed; never overwrites a different `nf`; removed again on uninstall.
- `nf termux [link|unlink|status]`, the `ENABLE_TERMUX_LINK` key and a `Termux nf` line in `nf status`.
- `nf doctor`: checks root manager, SELinux, config, Tricky Store, target apps, keybox (structure, permissions, certificate expiry when `openssl` exists), patch, local ADB (firewall rule, adbd, watchdog), Termux and the boot guard.
- `nf target [list|add|remove|path]`: manage Tricky Store's `target.txt`.
- `nf backup [file] [--with-keybox]` and `nf restore FILE`. A restore refuses archives with unexpected files or config lines that are not plain `KEY=value`, and keeps the old files in `backup/`.
- `nf log export [file]`: saves status, doctor output and the log in one report (no key material).
- `nf config check`: validates every value in `config.sh` without executing it.
- `SECURITY_PATCH=auto` follows the device's own patch level.
- Local ADB firewall watchdog (`ADB_WATCHDOG`, default `1`): re-checks the firewall rule every 60 s, restores it, and closes ADB again if that fails.
- Action menu: run doctor, turn local ADB on/off, reset boot guard, send test notification.
- `updateJson` in `module.prop` plus `update.json`, so the root manager shows updates.
- `build.sh` (builds the zip and refreshes `update.json`) and a GitHub Actions release workflow.
- KernelSU and APatch support in the installer; `resetprop` falls back to `setprop`.
- `README.md` and `CHANGELOG.md`.

### Changed
- Install and `nf help` messages point to the plain `nf` command.
- The Action menu polls the volume at 0.3 s instead of 0.1 s (much less CPU).
- The `system.prop` / MT6768 warning is only shown when the zip actually contains a `system.prop`.
- The "Action button not available" and "Magisk 24 required" checks only apply to real Magisk (KernelSU and APatch report a fake Magisk version).

### Fixed
- Local ADB: if the firewall rule could not be re-applied while ADB over TCP was already open, the port stayed open to the network. It is now closed and the status shows `blocked`.
- Local ADB: changing `ADB_LOCAL_PORT` and running `nf apply` was ignored. The old port is now closed and the new one opened.
- Keybox status no longer goes stale after `ENABLE_KEYBOX=0` (it now shows `disabled`).
- A patch `error` status now counts as a problem in the notification and module description.
- `nf patch set` with no date no longer silently turns spoofing off, and `nf config set KEY` with no value is refused.
- `nf config set` validates values (0/1 switches, port range, numbers, patch format).
- `SECURITY_PATCH` rejects dates that do not exist (for example 2026-02-31).
- `nf termux link` / `unlink` also set `ENABLE_TERMUX_LINK`, so the next boot or `nf apply` does not undo them.

## Before 1.7.0

- Keybox placement into Tricky Store with validation, checksums, atomic writes, backups and a `KEYBOX_OVERWRITE_EXISTING` safety switch.
- Security patch spoofing through `security_patch.txt`.
- Local ADB over localhost with IPv4 and IPv6 firewall rules (off by default).
- Boot-loop protection with automatic self-disable and `nf bootloop reset`.
- Notifications on status changes and problems.
- Live status in the module description.
- Action button menu.
- `nf` command line tool and a persistent data folder that survives updates.
