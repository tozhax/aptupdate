# ADR-0006: Refresh Old APT Lists Through PackageKit Before Checking

**Date**: 2026-12-21
**Status**: accepted (decision 7 amended by [ADR-0007](0007-wall-clock-checks-job-results-and-per-widget-cache.md))
**Deciders**: Project maintainer (requirements), implementation choices proposed by the model
**Proposed By**: Model (Claude Opus 5.6)
**Approved By**: User (merged in PR #1)

## Context

The APT check is an `apt-get -s` simulation and never refreshes `/var/lib/apt/lists`. `apt-daily.service` skips its refresh while `update-stamp` is younger than 24 hours, so an update published at 13:06 was still missing from a check at 21:50. The check path must stay free of `sudo`, `pkexec` and password prompts.

## Decision

1. `Updater.countAll()` starts one tracked `apt-refresh` job. When it exits, with any result, `main.qml` runs the APT simulation. All conditions live in one shell command (`CommandBuilder.buildAptRefreshCmd`), checked in this order: age, connectivity, client, polkit, package manager lock.
2. `pkcheck` without `--allow-user-interaction` decides whether the refresh may run. The client is also started non-interactively. If `pkcheck` is missing, the refresh is skipped. When a proxy variable is set, the client also calls `SetProxy`, so `system-network-proxy-configure` must be allowed as well.
3. The client is `pkgcli` (PackageKit 1.3+, which no longer ships `pkcon` on Ubuntu 26.10), then `pkcon`.
4. The default threshold is 60 minutes, minus 2 minutes of slack for timer drift.
5. An attempt stamp in the widget's cache directory allows one attempt per window, so a permanently failing repository is not retried on every check. A short network failure also uses up the window.
6. The limit is 35 seconds plus 5 seconds kill grace, below the 45-second check watchdog. PackageKit keeps running a transaction after its client exits, so a slow refresh still helps the next check.
7. The "stale index" banner stays at more than 3 days. It now means that the computer was off or refreshing has not worked for days.

## Alternatives Considered

- **`gdbus` / `busctl` / `qdbus6` calls:** rejected. PackageKit refuses `RefreshCache` unless it comes from the D-Bus connection that created the transaction, and these tools open a new connection per call.
- **Threshold equal to the check interval:** rejected. The default interval is 30 minutes, which would double the repository traffic for little gain.
- **Changing `APT::Periodic`, or `pkexec`:** out of scope by requirement.

## Consequences

- An update shows up at the first check after the lists are older than the threshold.
- A check can take up to 40 seconds longer; other sources are checked in parallel.
- While the refresh runs, `sudo apt update` in a terminal can report that the list directory is locked.
- After a timeout the simulation can run while PackageKit is still writing the lists, as it already could next to `apt-daily`. A resulting error or old count is corrected by the next check.
- PackageKit reports success when only some repositories fail, so the debug log cannot name them.
- Metered connections are not detected; the setting must be turned off.
- Systems without PackageKit, or with a stricter polkit policy, behave as before.
