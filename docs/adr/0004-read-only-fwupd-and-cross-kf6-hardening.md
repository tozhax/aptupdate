# ADR-0004: Read-Only `fwupd` Firmware Source, Cross-KF6 Badge Compatibility, and Audit Remediation Hardening

**Date**: 2026-11-29
**Status**: accepted (job results and cache file amended by [ADR-0007](0007-wall-clock-checks-job-results-and-per-widget-cache.md))
**Deciders**: Project maintainer (approved during Tier 3 scoping)
**Proposed By**: Model (Gemini 4 Neon, XHigh)
**Approved By**: User
**Authority**: User Constraint

## Context

An independent external review of `v1.2.3` (`1424378`), verified empirically against the codebase, git history, and host Ubuntu 26.10 / Qt 6.11.2 / KF 6.29.0 runtime, confirmed 2 high-severity, 6 medium-severity, and 8 low-severity defects—most critically that `Compact.qml` (`Kirigami.Badge`, introduced in `v1.2.1`) requires KDE Frameworks 6.25 and breaks applet loading on Kubuntu 26.04 LTS (KF 6.24.0) despite declaring `X-Plasma-API-Minimum-Version: 6.0`. At the same time, the maintainer evaluated expanding package-source coverage beyond APT, Snap, and Flatpak to firmware and developer package managers (`fwupd`, `brew`, `mise`, `npm`, `bun`, `pnpm`, `uv`, `pipx`, `pip`, `rustup`, `cargo-update`).

## Decision

1. **Add `fwupd` as the 4th Source — Strictly Read-Only with Discover/Terminal Guidance:** Probe `command -v fwupdmgr` and check pending firmware via unprivileged `LC_ALL=C timeout --kill-after=5s 20s fwupdmgr get-updates --json` without invoking `fwupdmgr refresh` during passive checks (relying on `fwupd-refresh.timer`, matching how passive APT checks rely on `apt-daily.timer`; because `fwupdmgr get-updates --json` reads local LVFS metadata without network I/O, it runs independently of the online connectivity probe and participates in total update counts and desktop notification counts while remaining strictly advisory). Treat both exit code `0` (`fwupd >= 2.0` returns `{"Devices": []}` with exit `0`) and exit code `2` (`fwupd 1.9.x` "no updates available") as valid non-error outcomes. Never install or flash firmware silently via `pkexec`; surface pending firmware updates read-only with an action to open KDE Discover (`plasma-discover --mode update`) or fall back to an interactive terminal (`fwupdmgr refresh; fwupdmgr get-updates` / `sudo fwupdmgr update`). Park developer package managers (`brew`, `mise`, `rustup`, `npm`, `bun`, `pnpm`, `uv`, `pipx`, `pip`, `cargo-update`) out of scope for V1 (recommend `topgrade` in terminal).
2. **Self-Contained Cross-KF6 Panel Badge & GitHub Actions CI:** Replace `Kirigami.Badge` in `Compact.qml` with a self-contained pill component built strictly from KF 6.0 / QtQuick primitives (`Rectangle`, `RowLayout`, `Kirigami.Icon`, `Controls.Label`) exposing `customColor` and `text` so it renders identically from Plasma 6.0 / KF 6.24 through KF 6.29+ without depending on KF 6.25 or `WorkspaceComponents.BadgeOverlay` internals. Add `.github/workflows/ci.yml` running `qmllint`, `qmltestrunner`, `tests/test_shell_seams.sh`, `xmllint`, `msgfmt --check`, `scripts/package.sh`, and a static KF 6.25+ API guard.
3. **Process Lifecycle, Safety, and Observability Hardening:**
   - Replace the 10-minute silent `installWatchdogTimer` auto-abort with a non-destructive "background update is still running (>10 min)" warning/status banner; add an inline confirmation step before terminal-mode `abortUpdate()` terminates an active Konsole scope.
   - Enforce `--no-remove` on single-package `apt` and `apt-get` commands (both terminal and silent) to match ADR-0002's no-unannounced-removal invariant, explicitly excluding `nala` (which does not support `--no-remove` and keeps `--no-autoremove`).
   - Capture sanitized `stderr` summaries (`<= 4` lines, `<= 320` characters, Qt/KF/sandbox noise stripped) on silent update failures (persisted in the job error log or passed directly from `DataSource` `stderr`) so users see the root failure reason even with `debugMode: false`.
   - Avoid Linux's 128 KiB `MAX_ARG_STRLEN` (`E2BIG`) in `flushCacheWrite()` by chunking serialized `cache.json` payloads exceeding `48 KiB` into staged sequential writes to a `0600` temp file before atomic `mv -f`.
   - Keep `notCloseCommand` from stalling `isInstalling` forever by writing `rcFile` atomically right after `( innerCmd )` finishes (before `termNoCloseSuffix`) and polling read-only every `1500 ms` for its completion to clear `isInstalling` and trigger post-update refresh without closing the user's open Konsole window.
   - Detect missing terminal binaries even when wrapped in `systemd-run --user --scope` (which exits `1` rather than `127`) via a pre-check or `stderr` / command-availability check.
4. **Check Ordering, Staleness, Notification Persistence, and Repo Hygiene:**
   - Decouple `saveCache()` / `lastCheckTime` and notification dispatch from preserved `updateErrors` and source completion order: when all active check jobs finish, advance `lastCheckIso` / `saveCache()` whenever check jobs succeeded (preserving unrelated `updateErrors`), and always re-evaluate `notifyDebounceTimer` once `activeCheckJobs === 0` if any healthy source succeeded.
   - Measure APT index staleness using `/var/lib/apt/periodic/update-success-stamp` when present (Ubuntu/Kubuntu `update-notifier-common`), falling back to `/var/lib/apt/lists` (and `/var/lib/apt/lists/partial`) directory `mtime` on Debian systems lacking `update-notifier-common`.
   - Persist `lastNotifiedReleaseUpgradeVersion` in `cache.json` so distribution upgrade notifications fire once per target version across logins; keep security update notifications bypassing `notificationThreshold` and `notifyOnStartup` with `critical` urgency and document that behavior explicitly in `configNotification.qml`.
   - Replace removed Qt 5 `Qt.DefaultLocaleShortDate` with explicit Qt 6 `Qt.locale()` / `Locale.ShortFormat` formatting; preserve the legacy `KPlugin.Id` in `v1.3.0` (subsequently renamed to `"tozhax.aptupdate.plasmoid"` in `v1.3.2`) while updating repository links to `tozhax/aptupdate`, remove the non-receiving GitHub noreply email address from `SECURITY.md` in favor of GitHub Private Security Advisories, remove ignored `Depends` from `metadata.json` and unnecessary `gawk` from `README.md`, switch `translate/build.sh` to relative paths, eliminate hardcoded `<repo-root>/...` test paths via `Qt.resolvedUrl(...)`, and sync `ConfigDefaults.qml` with `main.xml`.

## Alternatives Considered

### Alternative 1: Revert `Compact.qml` to `WorkspaceComponents.BadgeOverlay`

- **Pros**: One-component swap back to `v1.2.0`.
- **Cons**: `BadgeOverlay.qml` is a workspace-private component whose implementation changed in Plasma 6.7 (now wrapping `Kirigami.Badge`) and lacks `type: Error`, `icon.name`, and `customTextColor` in Plasma 6.0–6.6, reintroducing the `MISTAKES.md` (2026-11-13) glyph right-shift and losing error-badge styling.
- **Why not**: A 35-line self-contained QtQuick `Rectangle` + `Kirigami.Icon` + `Label` pill avoids both KF 6.25 breakage and Plasma workspace private-API drift.

### Alternative 2: Include Developer Package Managers (`brew`, `mise`, `rustup`, `npm`, `bun`, `pnpm`, `uv`, `pipx`, `pip`, `cargo-update`) in V1

- **Pros**: Single UI surface for OS and developer toolchains.
- **Cons**: Non-interactive Plasma shells do not source `~/.bashrc` (`nvm`/`bun`/`mise`/`cargo` `PATH` gaps), `uv`/`pipx` lack fast offline `outdated` APIs, `pip` is PEP-668-blocked on Debian/Ubuntu with no `$VIRTUAL_ENV`, `npm`/`cargo`/`brew` execute third-party install/build scripts under the user account (different trust boundary from signed OS repositories), and hardcoding 10 more sources would require a full plugin-registry rewrite first.
- **Why not**: High failure/security/maintenance cost for a Plasma update counter when `topgrade` already solves developer-tool upgrades in terminal.

### Alternative 3: Use `/var/lib/apt/periodic/update-success-stamp` Exclusively Without Fallback

- **Pros**: Simple single-file `stat` on Ubuntu/Kubuntu.
- **Cons**: `/etc/apt/apt.conf.d/15update-stamp` is owned by `update-notifier-common`, which is absent on vanilla Debian; pure Debian users would always read `0` and silently lose stale-index warnings.
- **Why not**: Violates the widget's documented Kubuntu/Ubuntu/Debian support contract.

## Consequences

### Positive

- Restores Plasma 6.0–6.6 / Kubuntu 26.04 LTS compatibility and adds CI enforcement to catch future API regressions before release.
- Adds safe, read-only LVFS firmware awareness (`fwupd`) with zero risk of unconfirmed firmware flashing.
- Closes every verified High, Medium, and Low audit defect while keeping existing user widget IDs and configurations intact.

### Negative

- Increases `CommandBuilder.js`, `Checker.qml`, `Updater.qml`, `main.qml`, `Full.qml`, and `configCommand.qml` complexity moderately to support the 4th (`fwupd`) source and chunked cache writes.
- Existing tests pinned to removed `Qt.DefaultLocaleShortDate`, drifted `ConfigDefaults.qml`, hardcoded `<repo-root>/...` paths, and the superseded 10-minute auto-abort watchdog require authorized contract updates (recorded in `tasks.md`).

### Risks

- **`fwupdmgr get-updates --json` schema differences across `fwupd` 1.9.x vs 2.x:** Mitigated by parsing defensively in `CommandBuilder.js` (handling both exit `0` and `2`, missing `Releases`, and empty `Devices`) and covering both `1.9.x` and `2.x` fixture payloads in `tests/test_shell_seams.sh` and `tests/tst_ac1_ac4_seams.qml`.
- **Discover absent on minimal Debian/Ubuntu KDE installs:** Mitigated by checking `command -v plasma-discover` before launching `plasma-discover --mode update`, falling back to the configured terminal with `fwupdmgr refresh; fwupdmgr get-updates`.
