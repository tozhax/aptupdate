# ADR-0005: Auth-Gated Concurrent Silent Flatpak Execution, Same-Repo Package Serialization, and Single-Pass APT Checks

**Date**: 2026-12-05
**Status**: accepted
**Deciders**: Project maintainer (approved during Tier 3 planning)
**Proposed By**: Model (Gemini 4 Neon, XHigh)
**Approved By**: User
**Authority**: User Constraint

## Context

Profiling the `v1.3.2` install and refresh flows across all three installable ecosystems (APT, Snap, Flatpak) identified three sources of avoidable latency and lock contention:

1. **Sequential silent Flatpak execution:** In `CommandBuilder.buildEffectiveSilentUpdateCmd()`, `flatpak update -y` ran strictly _after_ `pkexec` exited (i.e., after both `apt-get update && apt-get upgrade` and `snap refresh` completed) solely so the wrapper could inspect `pkstatus != 126` (Polkit cancellation). Because Flatpak operates against OSTree and user-session / `flatpak-system-helper` state independent of `dpkg` and `snapd`, waiting for APT and Snap to finish added the entire Flatpak duration onto multi-ecosystem background upgrades.
2. **Same-repo single-package concurrency:** `main.qml` `canUpdate(repo)` guarded against `isRepoBusy(repo)`, whereas `canUpdatePackage(repo, name, appId)` checked only `isPackageBusy(repo, name, appId)` and `Updater.qml` `launchOneUpdate()` called `canUpdatePackage(repo, ...)` before normalizing `targetRepo`. Triggering two single packages in the same repo sequentially launched concurrent `apt`/`apt-get` (or `snap`/`flatpak`) invocations that stalled on `DPkg::Lock::Timeout=10` and failed with lock conflicts.
3. **Duplicate `apt-get -s` simulations:** While Snap, Flatpak, and `fwupd` already used single-pass check commands (`countX()` -> `listX()`), `Updater.qml` `countArch()` still executed `apt-get -s --with-new-pkgs -o DPkg::Lock::Timeout=10 upgrade` once to count lines and a second time via `listArch()` whenever `count > 0`, adding redundant simulation overhead and requiring `pendingAptCount` split-brain bookkeeping.

## Decision

1. **Auth-Gated Concurrent Silent Flatpak via Bash Process Substitution (`CommandBuilder.js`, `Updater.qml`):**
   - Keep APT and Snap sequential inside a single root `pkexec` invocation (preventing conflicts when APT upgrades `snapd` or Ubuntu deb-to-snap transitional packages).
   - When silent `Update All` targets both `pkexec` (APT and/or Snap) and `flatpak`, prepend `echo __PK_OK__ || exit 1; exec >/dev/null; ` inside root `bash -c` before `safeInner`. Root never writes to any user filesystem path; it emits a single literal line to its inherited stdout pipe only after Polkit approves (failing closed on `EPIPE` if `SIGPIPE` is ignored after an abort), then immediately redirects stdout to `/dev/null` so no `apt-get`/`snap` output or rogue `.deb` `postinst` background daemon can hold the pipe open.
   - Inside the unprivileged `bash -c "$__pipe"` wrapper (avoiding `mkfifo` so minimal `PATH` harnesses remain supported), arm `EXIT`/`INT`/`TERM`/`HUP` cleanup traps **before** `mktemp` allocates the private Flatpak stderr file (`$__fe`), launch `exec 3< <(pkexec ... < /dev/null); __pk=$!`, read fd 3 until `__PK_OK__`, spawn `exec flatpak update -y --noninteractive < /dev/null >/dev/null 2>"$__fe" 3<&- & __fp=$!` (replacing the background subshell with `flatpak` directly so `$__fp` is the direct PID and closing fd 3 inside the child), close fd 3 once in the parent (`exec 3<&-`), and await `wait "$__pk"`.
   - On Polkit cancellation (`pkstatus == 126`), `__PK_OK__` is never emitted and Flatpak is never started. On non-126 `pkexec` failures where `__PK_OK__` was never emitted (e.g., `pkexec` missing / exit `127` or mock `pkexec`), Flatpak falls back asynchronously (`__rfp & __fp=$!`) and shares the single `wait "$__fp"` so `SIGTERM` is never deferred by a foreground child.
   - Trap cleanup conditionally reaps only killable PIDs (`kill -TERM "$_p" 2>/dev/null && wait "$_p" 2>/dev/null`) so unprivileged Flatpak is reaped cleanly under both direct `SIGTERM` and `setsid -w` PGID teardown without hanging on setuid-root `pkexec` (`EPERM`, per ADR-0003).
   - The parent shell is the sole writer to `$logfile` (via shared allowlisted `case $pkstatus` helper `buildPkexecLogRules`), flushes `$__fe` to stderr only when `fp_rc != 0` (bounded to `tail -n 4` on dual failure so benign or verbose Flatpak stderr never evicts APT/Snap errors from `tail -n 8`), passes `--noninteractive` across all silent Flatpak invocations (centralized via `buildSilentFlatpakStep`, placed before `--` on single-package targets), and preserves the concise `buildEffectiveSilentUpdatePreviewCmd()` string (`...; flatpak update -y` — the preview intentionally omits runtime wrapper plumbing and `--noninteractive` while the settings `InlineMessage` notes runtime wrapping and concurrent Flatpak execution).

2. **Repo-Level Single-Package Serialization (`main.qml`, `Updater.qml`):**
   - Guard `!repo || repo === "fwupd"` in `canUpdate(repo)` and delegate `canUpdatePackage(repo, name, appId)` directly to `canUpdate(repo)` (preventing guard drift), while keeping `isPackageBusy(repo, name, appId)` unchanged so row-level `BusyIndicator` spinners in `ListItem.qml` remain specific to the active package while sibling buttons in the same repo are disabled and other repos stay actionable.
   - Reject empty/whitespace repos and case-insensitive `"fwupd"` in `Updater.qml` `launchOneUpdate()` before normalizing `targetRepo = (rawRepo === "flatpak" || rawRepo === "snap") ? rawRepo : "apt"`, checking `canUpdatePackage`, validating `safePackageName`, and clearing pending retries.

3. **Single-Pass APT Update Check (`Updater.qml`, `main.qml`, `configCommand.qml`):**
   - Delegate `Updater.qml` `countArch()` directly to `listArch()`, matching Snap, Flatpak, and `fwupd`.
   - Commit `tApt` and `listApt` atomically from `cmdIsListArch` in `main.qml` (`main.listApt = aptLines.length > 0 ? outStr : ""`) and remove the obsolete `pendingAptCount` intermediary.
   - Unify the Settings read-only APT preview in `configCommand.qml` into a single `"Check APT command (preview): "` field displaying `getEffectiveListCommand()`, while preserving `CommandBuilder.buildCountArchCmd()` as an exported helper for backward compatibility.

## Alternatives Considered

### Alternative 1: Start Flatpak Immediately Alongside `pkexec` Without Waiting for Auth

- **Pros**: Simpler shell wrapper with no readiness pipe.
- **Cons**: Modifies installed Flatpak apps before the user approves (or after the user cancels) the Polkit prompt.
- **Why not**: Violates user cancellation (`pkstatus == 126`) and authorization intent.

### Alternative 2: Coordinate Readiness via `mkfifo` in `$logdir`

- **Pros**: POSIX-compatible without Bash process substitution.
- **Cons**: Requires external `mkfifo` binary and temporary directory creation/cleanup (`mktemp -d`), failing in minimal `PATH` environments without `mkfifo` and increasing wrapper length.
- **Why not**: `buildSilentWrapper` already executes `$__pipe` inside `bash -c`, making kernel-pipe `exec 3< <(...)` shorter, faster, and self-contained.

### Alternative 3: Run APT and Snap in Parallel Inside `pkexec`

- **Pros**: Shorter runtime when both APT and Snap have large updates.
- **Cons**: On Ubuntu/Kubuntu, APT upgrades to `snapd` or deb-to-snap transitional packages (`firefox`, `thunderbird`, `chromium`) invoke `snapd` during package maintainer scripts, risking daemon restart collisions or change conflicts.
- **Why not**: Safety outweighs the smaller marginal gain compared to parallelizing independent Flatpak.

## Consequences

### Positive

- Multi-ecosystem silent updates overlap Flatpak downloads/deployments with APT and Snap after a single Polkit approval while keeping cancellation (`126`), `pkexec` failure (`127`), error attribution, stderr capture, and PGID/scope abort guarantees intact.
- Eliminates same-repo single-package `DPkg::Lock::Timeout=10` stalls and lock collisions without reducing cross-repo concurrency.
- Halves `apt-get -s` executions whenever APT updates are pending and makes count/list split-brain structurally impossible.

### Negative

- Increases `CommandBuilder.js` silent multi-repo branch logic slightly (kept under the `< 3200`-char unwrapped `buildSilentWrapper` body budget; scoped `systemd-run` adds ~100–150 chars and `setsid` PGID wrapper adds ~600 chars).
- Required two authorized legacy test updates (`tests/tst_main_state_seams.qml:422` mock filter and `tests/tst_ac1_ac4_seams.qml:1013-1021` deduplicated single APT preview count assertion at `:1021`).

### Risks

- **Bash version differences in process-substitution `wait` exit status:** Verified across 480 stress iterations (`0`/`1`/`2`/`3`/`126`/`127`, fast exit and post-background-job exit) on host Bash 5.3 and enforced in `ubuntu:26.04` GitHub Actions CI via `tests/test_shell_seams.sh`.
