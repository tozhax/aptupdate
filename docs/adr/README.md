# Architecture Decision Records

| ADR                                                                | Title                                                                                                       | Status   | Date       |
| ------------------------------------------------------------------ | ----------------------------------------------------------------------------------------------------------- | -------- | ---------- |
| [0001](0001-xdg-cache-and-debug-log-storage.md)                    | Store volatile update cache and debug logs in `$XDG_CACHE_HOME` instead of KConfig                          | accepted | 2026-11-13 |
| [0002](0002-nala-no-autoremove-and-count-parity.md)                | Enforce `--no-autoremove` for Nala terminal upgrades while preserving `--with-new-pkgs` APT counts          | accepted | 2026-11-13 |
| [0003](0003-process-lifecycle-lock-and-reboot-safety.md)           | Isolate process lifecycle, PackageKit D-Bus locking, silent wrapper exits, and safe reboot prompting        | accepted | 2026-11-13 |
| [0004](0004-read-only-fwupd-and-cross-kf6-hardening.md)            | Add read-only `fwupd` firmware source, cross-KF6 pill badge compatibility, and audit remediation hardening  | accepted | 2026-11-29 |
| [0005](0005-parallel-silent-flatpak-and-single-pass-apt.md)        | Auth-gated concurrent silent Flatpak execution, same-repo package serialization, and single-pass APT checks | accepted | 2026-12-05 |
| [0006](0006-unprivileged-apt-list-refresh-via-packagekit.md)       | Refresh old APT lists through PackageKit before checking, without a password prompt                         | accepted | 2026-12-21 |
| [0007](0007-wall-clock-checks-job-results-and-per-widget-cache.md) | Check by wall-clock time, record every job result, and keep one cache per widget                            | accepted | 2026-12-28 |
