# ADR-0007: Wall-Clock Check Schedule, Recorded Job Results and One Cache per Widget

**Date**: 2026-12-28
**Status**: accepted
**Deciders**: Project maintainer (startup rule, icon colours, scope), implementation choices proposed by the model
**Proposed By**: Model (Claude Opus 5.6)
**Approved By**: User (approved plan)

## Context

A whole-tree audit found states in which the widget showed something that was not true: a failed terminal update counted as a success because Konsole exits 0 whatever the command inside it returned; a widget on the desktop never checked by itself; a one-day interval never elapsed on a computer that is switched off every night; an update that outlived a plasmashell restart was invisible; and a failed source looked healthy after a restart.

## Decision

1. **Results:** a terminal update always writes its exit code to the job's result file, in both terminal modes. An update of several sources uses one bit per source (APT 1, Snap 2, Flatpak 4). Without a result and with a terminal exit code of 0 the outcome is unknown: the widget neither reports success nor failure and checks the list again. Exit code 1 from `apt` is worded as "declined or did not start", because `apt` and `sudo` also use it when the user answers "no" or gives no password. Nala and custom commands also use 1 for real failures, so there it stays a failure. Terminals such as `gnome-terminal` hand the window to a running process and always end this way.
2. **Shell:** the update scripts are bash scripts, so `zsh -c`, `fish -c` and similar at the end of the terminal command are replaced by `bash -c`.
3. **Schedule:** a one-minute tick compares the wall clock with the last attempt, so suspended and powered-off hours count. If checking at startup is off, an overdue check still waits 10 minutes, or one interval if that is shorter.
4. **Popup:** only an open popup defers a check, and for one interval at most. On the desktop the widget is always expanded, which does not count as open.
5. **Rechecks:** a cancelled update, a package manager that finishes outside the widget, and a returning network each cause a new check.
6. **Restarts:** the systemd unit name carries the job kind (`silent`, `term`, `hold`). At startup the widget tracks its own running `silent` and `term` units again until they end. `hold` terminals stay open after the update and are not tracked, so they cannot block the widget (see ADR-0004, decision 3). Without systemd user scopes there is nothing to find, and only APT is protected, by its lock.
7. **Cache:** each widget has its own `<id>.cache.json`, because two widgets can have different sources enabled. It also stores which sources failed. If every source failed, only that is stored: the counts and the time of the last good check stay as they were. The shared `cache.json` of 1.3.5 and older is read once if it is less than 7 days old.
8. **Stale list notice (amends ADR-0006, decision 7):** the limit is 3 days or the configured refresh age, whichever is longer. Lists younger than the refresh age are left alone on purpose, and Refresh would not change them.
9. **Two widgets:** news about the system (pending updates, a required restart, a new release) is shown once. The notification command skips news that another widget has shown since the computer started. News is identified by the pending packages and versions, not by the text, because "1 update available" can be about another package. It is recorded only after it was shown. A widget is never silenced by its own notification, and if the shared directory cannot be used, the notification is shown. Results of an update are not affected.

## Alternatives Considered

- **Treating a missing result as a failure:** rejected for terminals that close by themselves; every update in `gnome-terminal` would be reported as failed. Terminals that stay open keep this rule.
- **Trusting the terminal's exit code, or adding `--separate` for Konsole:** rejected. Konsole still exits 0, and the terminal is configurable.
- **Running the script in the configured shell:** rejected. fish cannot run it.
- **One shared notification state for all widgets:** rejected. Widgets can have different sources and thresholds, and one could silence the other for good.

## Consequences

- In terminals set to stay open, a terminal that hands its window to a running process and exits at once is still reported as "Could not read terminal update exit status", as in 1.3.5.
- Going back to 1.3.5 shows the shared `cache.json` from the day of the upgrade until the next check. Removing a widget leaves its small cache file behind.
- Two widgets with different sources enabled count different totals and still notify separately.
- With an open popup the widget looks for a running package manager every 5 seconds.
- After a restart the result of a running update is known only if its log or result file was written; otherwise the new check shows what is left.
- A root `snap refresh` that goes on after a cancel cannot be detected. The notification says that a started operation may still finish.
- Log and cache contents are passed as command arguments and are visible to other local users in `/proc` for a few milliseconds, unless it is mounted with `hidepid`. Credentials in URLs are masked first.
