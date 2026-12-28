# APT Update Counter - KDE Plasma 6 Widget

<img alt="Platform" src="https://img.shields.io/badge/Platform-KDE%20Plasma%206-blue"> <img alt="Distro" src="https://img.shields.io/badge/Distro-Kubuntu%20%7C%20Ubuntu%20%7C%20Debian-E95420"> <img alt="Version" src="https://img.shields.io/badge/Version-1.3.5-brightgreen"> <img alt="License" src="https://img.shields.io/badge/License-GPL--3.0-green"> [![CI](https://github.com/tozhax/aptupdate/actions/workflows/ci.yml/badge.svg)](https://github.com/tozhax/aptupdate/actions/workflows/ci.yml)

A KDE Plasma 6 panel widget and system tray applet for monitoring and applying **APT**, **Snap**, and **Flatpak** updates, plus strictly read-only **Firmware (`fwupd`)** update awareness, on Kubuntu, Ubuntu, and Debian systems. Derived with gratitude from [bouteillerAlan/archupdate](https://github.com/bouteillerAlan/archupdate).

![APT Update Counter Preview](git-assets/img/allalt.png)

1 - Custom icon color | 2 - Custom dot color | 3 - Default dot | 4 - Label with separator | 5 - Label without separator | 6 - In the system tray | 7 - Package list popup

---

## Features

- **Multi-Ecosystem Tracking (APT, Snap, Flatpak & Read-Only `fwupd` Firmware):** Monitors APT packages alongside Snap, Flatpak, and LVFS firmware (`fwupdmgr get-updates --json`), with independent toggles to disable unneeded backends, per-branch Flatpak OSTree commit tracking (`active`/`commit` 7-character hashes for rebuilds, runtimes, and stale AppStream metadata), and relative `"Last check"` timestamps (`Today` / `Yesterday` with full date+time tooltips and midnight rollover).
- **Read-Only Firmware Guidance (`fwupd`):** Passively reads cached LVFS metadata (`fwupdmgr get-updates --json`, compatible with both `fwupd` 1.9.x exit `2` and 2.x exit `0` empty responses) without running `fwupdmgr refresh` or silently flashing firmware via `pkexec`. Pending firmware updates appear in a dedicated read-only card with one-click actions to open **KDE Discover** (`plasma-discover --mode update`) or fall back to an interactive terminal, without blocking **Install all updates** for APT/Snap/Flatpak.
- **Cross-KF6 Compatibility (Plasma 6.0 / KF 6.24+):** Uses self-contained QtQuick / KF 6.0 primitives for the panel pill badge and Qt 6 `Qt.locale()` date/time formatting, enforced by GitHub Actions CI.
- **Ubuntu & Debian Distribution Awareness:** Reads `/etc/os-release` to route APT package info links to `packages.ubuntu.com` or `packages.debian.org` and hides Ubuntu-only `do-release-upgrade` banners on Debian.
- **Phased Updates Control:** Filters out deferred Ubuntu phased updates by default or optionally includes them via `-o APT::Get::Always-Include-Phased-Updates=true`.
- **Safe Silent Background Updates (`pkexec`) & Terminal Upgrades (`konsole`):** Runs non-interactive `apt-get` upgrades cleanly (`--force-confdef`, `--force-confold`, closed stdin) under `systemd-inhibit` and isolated user scopes—launching `flatpak update -y --noninteractive` concurrently once `pkexec` authorization succeeds while keeping APT and Snap safely serialized inside root—or launches interactive upgrades in Konsole (optionally with `nala`). Single-package actions serialize per repository to prevent same-backend lock collisions while allowing independent repos to run concurrently.
- **Package Manager Lock & Connectivity Resilience:** Detects active `dpkg`, `apt`, and `org.freedesktop.PackageKit` D-Bus transactions cleanly without false positives on idle `packagekitd`, warns when local `/var/lib/apt/lists` metadata becomes stale, and preserves cached updates while offline.
- **Clear Error & Status Visibility:** Displays negative theme error indicators on both badge and dot modes, surfaces diagnostic summaries in tooltips, and isolates partial repository errors without hiding healthy package lists.
- **Repository-Grouped Popup with Adaptive Accordion:** Groups pending updates into per-repository cards that reopen in their default state on every popup open (all collapsed, or auto-expanded at or below the configurable threshold when the adaptive accordion is enabled) and expand/collapse on click with a lightweight clipped-height animation that follows Plasma's animation speed setting.
- **Reboot & Desktop Notifications:** Detects `/var/run/reboot-required`, prompts through KDE's Session D-Bus (`org.kde.LogoutPrompt`), and delivers origin-aware security update notifications with configurable thresholds.
- **Clean XDG Storage:** Stores volatile update cache (`<widget id>.cache.json`) and capped debug logs (`debug.log`) in `$XDG_CACHE_HOME/tozhax.aptupdate.plasmoid/` and transient failure/exit/process-group logs in `$XDG_RUNTIME_DIR/aptupdate` (falling back to `$XDG_CACHE_HOME/tozhax.aptupdate.plasmoid/logs`) with private `0700`/`0600` permissions rather than polluting KDE configuration files.

---

## How Update Checking Works (Explanation)

### Refreshing old APT package lists without a password

Passive update checks run unprivileged: they never use `sudo` or `pkexec` and never open a password prompt. The check itself is an `apt-get -s` simulation, so it only sees updates that are already in `/var/lib/apt/lists`. `apt-daily.timer` refreshes those lists about once a day, which would hide an update published during the day.

Before each check, the widget therefore asks PackageKit to refresh the lists when they are older than a threshold:

- **Threshold:** 60 minutes by default. With a check interval of an hour or more, every check sees current lists; with the default 30-minute interval, repositories are contacted at most about once an hour. Two minutes of slack keep an interval equal to the threshold from skipping every second refresh.
- **No prompt:** `pkcheck` first asks polkit, without user interaction, whether your session may refresh the lists. The refresh (`pkgcli`, or `pkcon` on older PackageKit versions) starts only if polkit says yes. PackageKit's own policy allows it for local users (verified on Kubuntu 26.10); your distribution may be stricter.
- **Skipped when it cannot work:** offline, while `dpkg`, `apt` or PackageKit is busy, without a PackageKit client or `pkcheck`, or when polkit wants a password. A failed or slow refresh (35-second limit) is not repeated until the threshold has passed again. If a proxy variable such as `http_proxy` is set, polkit must also allow setting the PackageKit proxy without a password. In all these cases the check continues with the existing lists, and the reason is written to the debug log when **Debug** is on.
- **Turning it off:** clear **Refresh old APT package lists before checking** in the settings, for example on a metered connection. The widget then relies on `apt-daily.timer`, KDE Discover or manual upgrades.

### Coexistence with KDE Discover Notifier & `apt-daily.timer`

- When you run a full upgrade from the widget, it runs `apt-get -o DPkg::Lock::Timeout=10 update` before upgrading packages.
- If local APT metadata (the newest of `/var/lib/apt/periodic/update-success-stamp` and the files in `/var/lib/apt/lists`) has not been updated for more than 3 days (or the configured refresh age, if longer), the popup displays an informational notice reminding you that local APT package metadata is stale. With the automatic refresh on, this means that the computer was off or refreshing has not worked for days; the limit is not lower so that systems relying only on the daily `apt-daily.timer` are not warned needlessly.
- Passive firmware checks similarly rely on `fwupd-refresh.timer` and never invoke `fwupdmgr refresh` or unattended firmware installation.
- Because the widget probes `org.freedesktop.PackageKit` over D-Bus in addition to `dpkg` frontend locks, running upgrades concurrently with KDE Discover disables APT install triggers until Discover finishes. The widget looks for it at every check, when the popup opens and every 5 seconds while it is open; if both start at the same moment, APT waits 10 seconds for its lock and then reports an error.

### Nala `--no-autoremove` & `--with-new-pkgs` Behavior

When **Use Nala for APT upgrades (terminal mode only)** is enabled, interactive full upgrades invoke `sudo nala upgrade --no-autoremove -o DPkg::Lock::Timeout=10` and single-package installs invoke `sudo nala install --no-autoremove -o DPkg::Lock::Timeout=10 -y`. Silent background upgrades (`pkexec`) and passive update checks always remain on deterministic `apt-get` (`apt-get -s --with-new-pkgs upgrade`) so count and list parsing match reliably across releases; because `nala upgrade` may defer upgrades requiring brand-new dependency packages compared to `apt-get --with-new-pkgs`, the number of packages upgraded by Nala can occasionally be lower than the listed count.

---

## Installation & Upgrade (How-To)

### 1. Prerequisites

Install the required runtime packages for Kubuntu, Ubuntu, or Debian (most are pre-installed on KDE Plasma desktops):

```bash
sudo apt install konsole pkexec psmisc procps iproute2 systemd libglib2.0-bin dbus-bin libnotify-bin
```

Optional integrations supported when installed: `packagekit` with `polkitd` (automatic APT list refresh; older releases also need `packagekit-tools`), `nala`, `snapd`, `flatpak`, `fwupd` (`fwupdmgr`), `plasma-discover`, `network-manager` (`nmcli`), `qdbus-qt6`, `kdialog`, and `ubuntu-release-upgrader-core`.

### 2. Install via `kpackagetool6` (Recommended)

Download the pre-built `tozhax.aptupdate.plasmoid-v1.3.5.plasmoid` package from [GitHub Releases](https://github.com/tozhax/aptupdate/releases), or build a clean release archive from source and install or upgrade using KDE's package manager:

```bash
# Clone the repository
git clone https://github.com/tozhax/aptupdate.git /tmp/aptupdate
cd /tmp/aptupdate

# Build and verify the clean .plasmoid archive under dist/
./scripts/package.sh

# Install (first time, or migrating from <= v1.3.1 after KPlugin.Id rename)
kpackagetool6 --type Plasma/Applet --install dist/tozhax.aptupdate.plasmoid-v1.3.5.plasmoid
# To upgrade an existing tozhax.aptupdate.plasmoid install instead:
# kpackagetool6 --type Plasma/Applet --upgrade dist/tozhax.aptupdate.plasmoid-v1.3.5.plasmoid

# Restart Plasmashell to reload QML/service components
systemctl --user restart plasma-plasmashell.service
```

> **Migrating from `<= v1.3.1`:** Because `v1.3.2` renamed `KPlugin.Id` to `tozhax.aptupdate.plasmoid`, `kpackagetool6 --upgrade` will not replace older `<= v1.3.1` installs. Use `--install` above, re-add **APT Update Counter** to your panel, and remove the old package via `kpackagetool6 --type Plasma/Applet --remove hadbilen.aptupdate.plasmoid`.

To verify installation or uninstall later:

```bash
kpackagetool6 --type Plasma/Applet --show tozhax.aptupdate.plasmoid
kpackagetool6 --type Plasma/Applet --remove tozhax.aptupdate.plasmoid
```

### 3. Direct User Directory Install

If you prefer copying the widget directory directly from a source checkout:

```bash
mkdir -p ~/.local/share/plasma/plasmoids
cp -a tozhax.aptupdate.plasmoid ~/.local/share/plasma/plasmoids/
kbuildsycoca6 --noincremental
systemctl --user restart plasma-plasmashell.service
```

### 4. Add to Panel or System Tray

1. **On a Panel:** Right-click the panel, choose **Add Widgets...**, search for **APT Update Counter**, and drag it into place.
2. **In the System Tray:** Right-click the System Tray arrow, select **Configure System Tray...** -> **Entries**, and set **APT Update Counter** to _Shown when relevant_ or _Always shown_.

---

## Default Configuration & Commands (Reference)

Defaults defined in `contents/config/main.xml` and generated by `contents/service/CommandBuilder.js`:

| Setting / Operation                      | Default Value or Command                                                                                                                                                          | Notes                                                                                                                                                                         |
| :--------------------------------------- | :-------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | :---------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Enable Snap Updates**                  | `true`                                                                                                                                                                            | Disabled automatically if `snap` is absent                                                                                                                                    |
| **Enable Flatpak Updates**               | `true`                                                                                                                                                                            | Disabled automatically if `flatpak` is absent                                                                                                                                 |
| **Enable Firmware (`fwupd`) Updates**    | `true`                                                                                                                                                                            | Read-only; probed at runtime (`hasFwupd`, default `false`) and never included in `pkexec` or `Update All`                                                                     |
| **Include Phased Updates**               | `false`                                                                                                                                                                           | Appends `-o APT::Get::Always-Include-Phased-Updates=true`                                                                                                                     |
| **Silent Background Updates**            | `false`                                                                                                                                                                           | Executes via `pkexec` under `systemd-inhibit` and `< /dev/null`                                                                                                               |
| **Use Nala (Terminal Only)**             | `false`                                                                                                                                                                           | Uses `sudo nala upgrade --no-autoremove -o DPkg::Lock::Timeout=10` when installed                                                                                             |
| **Refresh Old APT Lists**                | `true`, older than `60` minutes                                                                                                                                                   | Unprivileged PackageKit refresh before the check (`pkgcli --yes --background refresh force`, or `pkcon`); minimum `10` minutes                                                |
| **APT Check (internal)**                 | `LC_ALL=C apt-get -s --with-new-pkgs -o DPkg::Lock::Timeout=10 upgrade`                                                                                                           | Single-pass read-only pipeline with `set -o pipefail` (derives count and package list atomically)                                                                             |
| **Snap / Flatpak Check (internal)**      | `snap refresh --list` / `flatpak remote-ls --updates`                                                                                                                             | Single-pass `timeout --kill-after=5s 20s` queries; Flatpak tracks `<appId>//<branch>` and short 7-char OSTree commits (`active`/`commit`)                                     |
| **Firmware Check (internal, read-only)** | `LC_ALL=C timeout --kill-after=5s 20s fwupdmgr get-updates --json`                                                                                                                | Accepts exit `0` (`fwupd 2.x`) and `2` (`fwupd 1.9.x`); guidance opens `plasma-discover --mode update` or falls back to terminal                                              |
| **Full Upgrade (Terminal)**              | `sudo apt -o DPkg::Lock::Timeout=10 update && sudo apt -o DPkg::Lock::Timeout=10 upgrade`                                                                                         | Appends `sudo snap refresh` and `flatpak update -y` for active pending backends                                                                                               |
| **Full Upgrade (Silent `pkexec`)**       | `apt-get -o DPkg::Lock::Timeout=10 update && apt-get -o DPkg::Lock::Timeout=10 -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold upgrade -yq --with-new-pkgs` | Sets `DEBIAN_FRONTEND=noninteractive`, `APT_LISTCHANGES_FRONTEND=none`, `NEEDRESTART_MODE=a`; runs `flatpak update -y --noninteractive` concurrently once `pkexec` authorizes |
| **Update One Package Command**           | `sudo apt install --only-upgrade`                                                                                                                                                 | Injects `-o DPkg::Lock::Timeout=10 --no-remove -y -- <pkg>` for `apt`/`apt-get` (or routes Nala/Snap/Flatpak directly)                                                        |
| **Terminal Command**                     | `konsole -e bash -c`                                                                                                                                                              | Configurable terminal launcher                                                                                                                                                |
| **Cache & Debug Log Directory**          | `$XDG_CACHE_HOME/tozhax.aptupdate.plasmoid/`                                                                                                                                      | Stores `<widget id>.cache.json`, `apt-refresh.stamp` (time of the last list refresh attempt) and capped 200-line `debug.log` (migrated out of KConfig)                        |
| **Transient Runtime Log Directory**      | `$XDG_RUNTIME_DIR/aptupdate` (fallback: `$XDG_CACHE_HOME/tozhax.aptupdate.plasmoid/logs`)                                                                                         | Stores `0700` per-run failure, exit-code (`rc`), and process-group (`pgid`) logs                                                                                              |

---

## Development, Testing & Translations

### Run Automated Checks

Requires Qt 6 (`qmllint`, `qmltestrunner`), `xmllint`, `msgfmt`, and `zip`:

```bash
xmllint --noout tozhax.aptupdate.plasmoid/contents/config/main.xml
/usr/lib/qt6/bin/qmllint --unqualified disable $(find tozhax.aptupdate.plasmoid -name '*.qml' | sort)
QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -import tests/mocks -input tests/tst_ac1_ac4_seams.qml
./tests/mocks_exec/build.sh
QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -import tests/mocks_exec -input tests/tst_main_state_seams.qml
QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -import tests/mocks_exec -input tests/tst_update_flows.qml
bash tests/test_shell_seams.sh
./scripts/package.sh
```

> **Upgrade / Migration Note (`<= v1.3.1 -> >= v1.3.2`):** `v1.3.2` renamed `KPlugin.Id` to `tozhax.aptupdate.plasmoid` and moved XDG cache/log storage to `$XDG_CACHE_HOME/tozhax.aptupdate.plasmoid/`. Existing `<= v1.3.1` installations must use `kpackagetool6 --type Plasma/Applet --install dist/tozhax.aptupdate.plasmoid-v1.3.5.plasmoid` (not `--upgrade`), re-add and reconfigure the widget on the panel, remove the previous package with `kpackagetool6 --type Plasma/Applet --remove hadbilen.aptupdate.plasmoid`, and may optionally delete the legacy cache directory `$XDG_CACHE_HOME/hadbilen.aptupdate.plasmoid/`.
>
> **Upgrade / Rollback Note (`<= v1.2.1 <-> v1.2.2`):** Deprecated KConfig keys (`cached*`, `debugLog`) inside `plasma-org.kde.plasma.desktop-appletsrc` are no longer written or read. Cached counts reset cleanly until the next check runs.

### Update Translations

Translations use GNU Gettext under `translate/`:

```bash
./translate/build.sh
msgfmt --check --statistics -o /dev/null translate/tr.po
```

To add a language, copy `translate/template.pot` to `translate/<lang>.po`, translate the entries, and run `./translate/build.sh` to compile `contents/locale/<lang>/LC_MESSAGES/plasma_applet_tozhax.aptupdate.plasmoid.mo`.

---

## Credits & License

- **Original Creator & UI Design:** [Alan Bouteiller (A2N)](https://github.com/bouteillerAlan) ([bouteillerAlan/archupdate](https://github.com/bouteillerAlan/archupdate)).
- **Ubuntu / Debian / Snap / Flatpak Port & Maintainer:** [tozhax](https://github.com/tozhax) ([tozhax/aptupdate](https://github.com/tozhax/aptupdate)).
- **Trademarks:** Debian/APT, Canonical/Snapcraft, and Flatpak marks belong to their respective owners and are referenced strictly for identification.
- **License:** GNU General Public License v3.0 or later (`GPL-3.0+`). See [LICENSE](LICENSE).
