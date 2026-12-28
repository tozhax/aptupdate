.pragma library

var SILENT_APT_OPTS = "-o DPkg::Lock::Timeout=10 -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold"
var SILENT_APT_ENV = "DEBIAN_FRONTEND=noninteractive APT_LISTCHANGES_FRONTEND=none NEEDRESTART_MODE=a"

function bashEscape(value) {
    return ("" + (value === undefined || value === null ? "" : value)).replace(/'/g, "'\\''")
}

function parseNonNegativeInt(val) {
    var n = parseInt(val, 10)
    return (isNaN(n) || n < 0) ? 0 : n
}

// A trailing "-" means "remove" to APT and is stripped. A trailing "+" stays: it is part of real names (g++, memtest86+).
function sanitizePackageToken(name) {
    return String(name || "").replace(/[^a-zA-Z0-9.+:_-]/g, "").replace(/^-+/, "").replace(/-+$/, "")
}

function sanitizeBranchToken(branch) {
    return String(branch || "").replace(/[^a-zA-Z0-9.+_-]/g, "").replace(/^-+/, "")
}

function stripFlatpakBranch(appId) {
    var raw = String(appId || "").trim()
    var idx = raw.indexOf("//")
    return idx !== -1 ? raw.slice(0, idx) : raw
}

function buildFlatpakTarget(appId, branch) {
    var base = sanitizePackageToken(stripFlatpakBranch(appId))
    if (!base) return ""
    var cleanBranch = sanitizeBranchToken(branch)
    return cleanBranch ? (base + "//" + cleanBranch) : base
}

function isDebianFamilyNonUbuntu(osId, osIdLike) {
    var id = String(osId || "").trim().toLowerCase()
    var like = String(osIdLike || "").trim().toLowerCase()
    if (id === "ubuntu" || like.indexOf("ubuntu") !== -1) {
        return false
    }
    return id === "debian" || like.indexOf("debian") !== -1
}

function sanitizeHttpUrl(rawUrl) {
    var raw = String(rawUrl === undefined || rawUrl === null ? "" : rawUrl).trim()
    if (!raw || /[\x00-\x1f\x7f\\]/.test(raw)) return ""
    var m = raw.match(/^https:\/\/([^\/\s"'<>?#]+)(?:[\/?#][^\s"'<>]*)?$/i)
    if (!m) return ""
    var authority = m[1]
    if (!authority || authority.indexOf("@") !== -1) return ""
    var host = authority.replace(/:\d+$/, "").toLowerCase()
    if (!host || host === "localhost" || /\.localhost$/.test(host) ||
        host === "[::1]" || host === "::1" ||
        /^127\./.test(host) || /^0\./.test(host) || /^169\.254\./.test(host)) {
        return ""
    }
    return raw
}

function getPackageInfoUrl(repoType, pkgName, appId, osId, osIdLike) {
    var cleanName = String(pkgName || "").trim()
    if (repoType === "fwupd") {
        return ""
    }
    if (repoType === "snap") {
        return "https://snapcraft.io/" + encodeURIComponent(cleanName)
    }
    if (repoType === "flatpak") {
        var cleanApp = stripFlatpakBranch(appId || cleanName)
        return "https://flathub.org/apps/details/" + encodeURIComponent(cleanApp)
    }
    if (isDebianFamilyNonUbuntu(osId, osIdLike)) {
        return "https://packages.debian.org/search?keywords=" + encodeURIComponent(cleanName)
    }
    return "https://packages.ubuntu.com/search?keywords=" + encodeURIComponent(cleanName)
}

function parseOsRelease(text) {
    var out = { id: "", idLike: "" }
    var lines = String(text || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
        var line = lines[i].trim()
        if (line.indexOf("ID=") === 0) {
            out.id = line.slice(3).replace(/^["']|["']$/g, "").trim().toLowerCase()
        } else if (line.indexOf("ID_LIKE=") === 0) {
            out.idLike = line.slice(8).replace(/^["']|["']$/g, "").trim().toLowerCase()
        }
    }
    return out
}

function buildNalaTerminalCmd(subcommand, includePhasedUpdates) {
    var sub = (subcommand === "install") ? "install" : "upgrade"
    var phased = includePhasedUpdates ? " -o APT::Get::Always-Include-Phased-Updates=true" : ""
    return "sudo nala " + sub + " --no-autoremove -o DPkg::Lock::Timeout=10" + phased
}

function buildTerminalAptUpgradeCmd(opts) {
    var useNala = Boolean(opts && opts.useNala)
    var hasNala = Boolean(opts && opts.hasNala)
    var includePhased = Boolean(opts && opts.includePhasedUpdates)
    if (useNala && hasNala) {
        return buildNalaTerminalCmd("upgrade", includePhased)
    }
    var phased = includePhased ? " -o APT::Get::Always-Include-Phased-Updates=true" : ""
    return "sudo apt -o DPkg::Lock::Timeout=10 update && sudo apt -o DPkg::Lock::Timeout=10" + phased + " upgrade"
}

function injectAptOptions(rawCmd, includePhasedUpdates, forceNoAutoremoveNala, forceNoRemoveApt) {
    var out = String(rawCmd || "").trim()
    if (!out) return ""
    var hasLockOpt = /\bDPkg::Lock::Timeout\b/.test(out)
    var hasPhasedOpt = /\bAPT::Get::Always-Include-Phased-Updates\b/.test(out)
    var phasedFlag = (includePhasedUpdates && !hasPhasedOpt) ? " -o APT::Get::Always-Include-Phased-Updates=true" : ""

    if (/(^|\s)(?:sudo\s+)?nala(?:\s+-[a-zA-Z0-9-]+)*\s+(?:install|upgrade)(?=\s|$)/.test(out)) {
        var nalaAdditions = ""
        if (forceNoAutoremoveNala && !/(^|\s)--no-autoremove(?=\s|$)/.test(out)) {
            nalaAdditions += " --no-autoremove"
        }
        if (!hasLockOpt) {
            nalaAdditions += " -o DPkg::Lock::Timeout=10"
        }
        nalaAdditions += phasedFlag
        if (nalaAdditions) {
            out = out.replace(/(\bnala(?:\s+-[a-zA-Z0-9-]+)*\s+(?:install|upgrade))(?=\s|$)/, "$1" + nalaAdditions)
        }
        return out
    }

    var baseAptAdditions = (!hasLockOpt ? " -o DPkg::Lock::Timeout=10" : "") + phasedFlag
    var wantsNoRemove = Boolean(forceNoRemoveApt && !/(^|\s)--no-remove(?=\s|$)/.test(out))

    if (wantsNoRemove && /(^|\s)(?:sudo\s+)?apt(?:-get)?(?:\s+(?:-o\s+\S+|-[a-zA-Z0-9-]+))*\s+(?:install|upgrade)(?=\s|$)/.test(out)) {
        out = out.replace(/((?:^|\s)(?:sudo\s+)?apt(?:-get)?(?:\s+(?:-o\s+\S+|-[a-zA-Z0-9-]+))*\s+(?:install|upgrade))(?=\s|$)/g, "$1" + baseAptAdditions + " --no-remove")
        return out
    }

    var isDirectApt = /(^|\s)(?:sudo\s+)?apt(?:-get)?(?=\s|$)/.test(out)
    var aptAdditions = baseAptAdditions
    if (wantsNoRemove && isDirectApt && !/(^|\s)(?:sudo\s+)?apt(?:-get)?\s+update(?=\s|$)/.test(out)) {
        aptAdditions += " --no-remove"
    }
    if (aptAdditions) {
        out = out.replace(/(^|\s)((?:sudo\s+)?apt(?:-get|-fast)?)(?=\s|$)/, "$1$2" + aptAdditions)
    }
    return out
}

// The update scripts are written for bash, so another shell at the end of the launcher is replaced by it.
function ensureShellDashC(baseTerm) {
    var trimmed = String(baseTerm || "").trim()
        .replace(/(^|\s)(?:[^\s]*\/)?(?:zsh|dash|ash|m?ksh|fish|t?csh)\s+-[^\s]*c$/, "$1bash -c")
    if (!trimmed) return ""
    if (!/(^|\s)(?:[^\s]*\/)?(?:bash|sh)\s+-[^\s]*c(?=\s|$)/.test(trimmed)) {
        return trimmed + " bash -c"
    }
    return trimmed
}

function ensureStandaloneYesFlag(rawCmd) {
    var out = String(rawCmd || "").trim()
    if (!out) return ""
    if (/(^|\s)(?:-y|--yes|--assume-yes)(?=\s|$)/.test(out)) {
        return out
    }
    return out + " -y"
}

function buildTerminalSingleAptCmd(opts, safePkgToken) {
    var cleanPkg = sanitizePackageToken(safePkgToken)
    if (!cleanPkg) return ""
    var raw = String((opts && opts.updateCommandOne) || "sudo apt install --only-upgrade").trim()
    var useNala = Boolean(opts && opts.useNala)
    var hasNala = Boolean(opts && opts.hasNala)
    var includePhased = Boolean(opts && opts.includePhasedUpdates)
    var baseCmd = ""

    if (useNala && hasNala && raw === "sudo apt install --only-upgrade") {
        baseCmd = buildNalaTerminalCmd("install", includePhased)
    } else {
        baseCmd = injectAptOptions(raw, includePhased, true, true)
    }
    baseCmd = ensureStandaloneYesFlag(baseCmd)
    return baseCmd + " -- " + cleanPkg
}

function buildEffectiveUpdateCmd(opts) {
    var aptCount = parseNonNegativeInt(opts && opts.aptCount)
    var enableSnap = Boolean(opts && opts.enableSnapUpdates && opts.hasSnap)
    var enableFlatpak = Boolean(opts && opts.enableFlatpakUpdates && opts.hasFlatpak)
    var snapCount = enableSnap ? parseNonNegativeInt(opts && opts.snapCount) : 0
    var flatpakCount = enableFlatpak ? parseNonNegativeInt(opts && opts.flatpakCount) : 0

    var parts = []
    if (aptCount > 0 || (snapCount === 0 && flatpakCount === 0)) {
        parts.push({ repo: "apt", cmd: buildTerminalAptUpgradeCmd(opts) })
    }
    if (enableSnap && snapCount > 0) {
        parts.push({ repo: "snap", cmd: "sudo snap refresh" })
    }
    if (enableFlatpak && flatpakCount > 0) {
        parts.push({ repo: "flatpak", cmd: "flatpak update -y" })
    }
    if (parts.length === 0) return ""
    if (parts.length === 1) return parts[0].cmd
    var wrapped = []
    for (var i = 0; i < parts.length; i++) {
        wrapped.push("(" + parts[i].cmd + ") || err=$((err | " + TERMINAL_REPO_BITS[parts[i].repo] + "))")
    }
    return "err=0; " + wrapped.join("; ") + "; (exit $err)"
}

// Exit code bits of a terminal update that covers more than one source.
var TERMINAL_REPO_BITS = { "apt": 1, "snap": 2, "flatpak": 4 }

// Which of the targeted sources failed, or [] when the exit code does not say (signal, terminal crash).
function failedReposFromExitCode(exitCode, targets) {
    var list = targets || []
    if (exitCode === 0) return []
    if (list.length < 2) return list
    if (exitCode < 0 || exitCode > 7) return []
    return list.filter(function (repo) { return (exitCode & TERMINAL_REPO_BITS[repo]) !== 0 })
}

function repoDisplayNames(repos) {
    var names = { "apt": "APT", "snap": "Snap", "flatpak": "Flatpak" }
    return (repos || []).map(function (repo) { return names[repo] || repo }).join(", ")
}

function buildSilentAptUpgradeCmd(includePhasedUpdates, singlePkgToken) {
    var phased = includePhasedUpdates ? " -o APT::Get::Always-Include-Phased-Updates=true" : ""
    if (singlePkgToken) {
        var cleanPkg = sanitizePackageToken(singlePkgToken)
        if (!cleanPkg) return ""
        return "apt-get " + SILENT_APT_OPTS + phased + " install --only-upgrade --no-remove -yq -- " + cleanPkg
    }
    return "apt-get -o DPkg::Lock::Timeout=10 update && apt-get " + SILENT_APT_OPTS + phased + " upgrade -yq --with-new-pkgs"
}

function normalizePkexecInner(innerCmd, failKind) {
    // Normalize single-repo child non-zero exit codes (e.g. apt-get exit 100) to 1 inside root bash
    // so exit codes 126 (cancelled) and 127 (pkexec/helper failure) remain unambiguous pkexec states.
    return (failKind === "both") ? innerCmd : ("( " + innerCmd + " ) || exit 1")
}

function buildPkexecLogRules(failKind) {
    var safeKind = (failKind === "both" || failKind === "snap") ? failKind : "apt"
    if (safeKind === "both") {
        return "case $pkstatus in " +
            "0);; " +
            "126) echo \"[CANCELLED]\">>\"$logfile\";; " +
            "1) echo \"[FAILED] apt\">>\"$logfile\";; " +
            "2) echo \"[FAILED] snap\">>\"$logfile\";; " +
            "3) printf \"[FAILED] apt\\n[FAILED] snap\\n\">>\"$logfile\";; " +
            "*) echo \"[PKEXEC_FAILED] code=$pkstatus\">>\"$logfile\";; " +
            "esac"
    }
    return "case $pkstatus in " +
        "0);; " +
        "126) echo \"[CANCELLED]\">>\"$logfile\";; " +
        "1) echo \"[FAILED] " + safeKind + "\">>\"$logfile\";; " +
        "*) echo \"[PKEXEC_FAILED] code=$pkstatus\">>\"$logfile\";; " +
        "esac"
}

function buildPkexecStep(innerCmd, failKind) {
    var safeInner = normalizePkexecInner(innerCmd, failKind)
    var logRules = buildPkexecLogRules(failKind)
    return "pkexec env " + SILENT_APT_ENV + " bash -c '" + bashEscape(safeInner) + "' < /dev/null; pkstatus=$?; " + logRules +
        "; if [ $pkstatus -eq 126 ]; then (exit 126); elif [ $pkstatus -ne 0 ]; then (exit 1); fi"
}

function buildSilentFlatpakStep(singleTarget) {
    var targetArgs = singleTarget ? (" -- " + singleTarget) : ""
    return "flatpak update -y --noninteractive" + targetArgs + " || { fp_rc=$?; echo \"[FAILED] flatpak\" >> \"$logfile\"; exit $fp_rc; }"
}

function resolveSafeLogDir(preferredLogDir) {
    var dir = String(preferredLogDir || "").trim()
    if (!dir || dir.charAt(0) !== "/") {
        return ""
    }
    var normalized = dir.replace(/\/+/g, "/")
    if (normalized.length > 1 && normalized.charAt(normalized.length - 1) === "/") {
        normalized = normalized.slice(0, -1)
    }
    var segs = normalized.split("/")
    for (var i = 0; i < segs.length; i++) {
        if (segs[i] === ".." || segs[i] === ".") return ""
    }
    if (normalized === "/tmp" || normalized.indexOf("/tmp/") === 0 ||
        normalized === "/var/tmp" || normalized.indexOf("/var/tmp/") === 0 ||
        normalized === "/dev/shm" || normalized.indexOf("/dev/shm/") === 0) {
        return ""
    }
    return normalized
}

function buildSafeDirInit(dirExpr, dirVar) {
    var safeDir = resolveSafeLogDir(dirExpr)
    var assign = safeDir
        ? (dirVar + "='" + bashEscape(safeDir) + "'")
        : (dirVar + "=\"${XDG_RUNTIME_DIR:+$XDG_RUNTIME_DIR/aptupdate}\"; [ -n \"$" + dirVar + "\" ] || " + dirVar + "=\"${XDG_CACHE_HOME:-$HOME/.cache}/tozhax.aptupdate.plasmoid/logs\"")
    var verify =
        "mkdir -p -m 0700 \"$" + dirVar + "\" 2>/dev/null && " +
        "test -d \"$" + dirVar + "\" && test -O \"$" + dirVar + "\" && ! test -L \"$" + dirVar + "\" && " +
        "chmod 0700 \"$" + dirVar + "\" 2>/dev/null"
    return { assign: assign, verify: verify }
}

function wrapWithSystemdScope(shellCmd, unitName, useScope) {
    if (!useScope || !unitName) {
        return shellCmd
    }
    return "systemd-run --user --scope --quiet --unit='" + bashEscape(unitName) + "' -- " + shellCmd
}

function wrapWithProcessGroup(shellCmd, pgidFile) {
    if (!pgidFile) {
        return shellCmd
    }
    var dirPart = ""
    var idx = String(pgidFile).lastIndexOf("/")
    if (idx > 0) {
        dirPart = String(pgidFile).slice(0, idx)
    }
    var safeDir = resolveSafeLogDir(dirPart)
    var pgGuard = buildSafeDirInit(safeDir, "__pdir")
    var safeFileName = String(pgidFile).slice(idx + 1).replace(/[^a-zA-Z0-9._-]/g, "_")
    var innerWithPid =
        pgGuard.assign + "; " +
        "if [ \"$1\" = \"1\" ] && " + pgGuard.verify + "; then " +
          "__pfile=\"$__pdir/" + safeFileName + "\"; " +
          "__ptmp=\"$(mktemp \"$__pdir/aptupdate_pgid_tmp.XXXXXX\" 2>/dev/null)\" && { printf '%s\\n' \"$$\" > \"$__ptmp\" && chmod 0600 \"$__ptmp\" && mv -f \"$__ptmp\" \"$__pfile\"; } || rm -f \"$__ptmp\" 2>/dev/null; " +
        "fi; " +
        shellCmd
    return "unset __pg_cmd; __pg_cmd='" + bashEscape(innerWithPid) + "'; " +
        "if command -v setsid >/dev/null 2>&1 && setsid -w true >/dev/null 2>&1; then " +
        "setsid -w bash -c \"$__pg_cmd\" _ 1; " +
        "else bash -c \"$__pg_cmd\" _ 0; fi"
}

function buildSilentWrapper(logDir, logFileName, innerScript, inhibitReason, unitName, useScope, pgidFile) {
    var dirGuard = buildSafeDirInit(logDir, "logdir")
    var safeName = String(logFileName || "aptupdate_last_error.log").replace(/[^a-zA-Z0-9._-]/g, "_")

    var wrappedPipeline =
        "umask 077; " +
        dirGuard.assign + "; " +
        "logfile=\"$logdir/" + safeName + "\"; " +
        "( " + dirGuard.verify + " ) || exit 1; " +
        "_t=\"$(mktemp \"$logdir/tmp_" + safeName + ".XXXXXX\")\" || exit 1; " +
        "mv -f \"$_t\" \"$logfile\" || { rm -f \"$_t\"; exit 1; }; " +
        "[ ! -L \"$logfile\" ] && [ -O \"$logfile\" ] && [ -f \"$logfile\" ] || exit 1; " +
        "errtmp=\"\"; __re(){ [ -n \"$errtmp\" ] && rm -f \"$errtmp\"; }; " +
        "trap __re EXIT; trap \"__re;exit 130\" INT; trap \"__re;exit 143\" TERM; trap \"__re;exit 129\" HUP; " +
        "errtmp=\"$(mktemp \"$logdir/err_" + safeName + ".XXXXXX\")\" || exit 1; " +
        "( " + innerScript + " ) < /dev/null 2>\"$errtmp\"; " +
        "_ir=$?; [ -s \"$errtmp\" ] && cat \"$errtmp\" >&2; _rc=$_ir; " +
        "if [ -s \"$logfile\" ]; then " +
            "if grep -qE \"\\[(PKEXEC_FAILED|FAILED)\\]\" \"$logfile\"; then _rc=1; " +
            "elif grep -q \"\\[CANCELLED\\]\" \"$logfile\"; then _rc=126; " +
            "else _rc=1; fi; " +
        "fi; " +
        "[ $_rc -ne 0 ] && [ $_rc -ne 126 ] && [ -s \"$errtmp\" ] && { printf \"[STDERR]\\n\">>\"$logfile\"; tail -n 8 \"$errtmp\">>\"$logfile\"; }; " +
        "exit $_rc"

    var assignPipeline = "unset __pipe; __pipe='" + bashEscape(wrappedPipeline) + "'"
    var runInhibit = "exec systemd-inhibit --what=shutdown:sleep --who='APT Update Counter' --why='" + bashEscape(inhibitReason) + "' bash -c \"$__pipe\""
    var checkInhibit = "systemd-inhibit --what=shutdown:sleep --who='APT Update Counter' --why='check' true >/dev/null 2>&1"
    var body = assignPipeline + "; if " + checkInhibit + "; then " + runInhibit + "; else exec bash -c \"$__pipe\"; fi"
    if (useScope && unitName) {
        return wrapWithSystemdScope("bash -c '" + bashEscape(body) + "'", unitName, true)
    }
    if (pgidFile) {
        return wrapWithProcessGroup(body, pgidFile)
    }
    return body
}

function resolveSilentUpdatePlan(opts) {
    var aptCount = parseNonNegativeInt(opts && opts.aptCount)
    var enableSnap = Boolean(opts && opts.enableSnapUpdates && opts.hasSnap)
    var enableFlatpak = Boolean(opts && opts.enableFlatpakUpdates && opts.hasFlatpak)
    var snapCount = enableSnap ? parseNonNegativeInt(opts && opts.snapCount) : 0
    var flatpakCount = enableFlatpak ? parseNonNegativeInt(opts && opts.flatpakCount) : 0

    var hasExplicitRunFlags = (opts && (typeof opts.runApt === "boolean" || typeof opts.runSnap === "boolean" || typeof opts.runFlatpak === "boolean"))
    var runApt = hasExplicitRunFlags ? Boolean(opts.runApt) : ((aptCount > 0) || (snapCount === 0 && flatpakCount === 0))
    var runSnap = hasExplicitRunFlags ? Boolean(opts.runSnap) : (enableSnap && snapCount > 0)
    var runFlatpak = hasExplicitRunFlags ? Boolean(opts.runFlatpak) : (enableFlatpak && flatpakCount > 0)

    var includePhased = Boolean(opts && opts.includePhasedUpdates)
    var aptFullCmd = buildSilentAptUpgradeCmd(includePhased, "")
    var pkexecInner = ""
    var failKind = ""

    if (runApt && runSnap) {
        pkexecInner = "rc=0; (" + aptFullCmd + ") || rc=$((rc | 1)); snap refresh || rc=$((rc | 2)); exit $rc"
        failKind = "both"
    } else if (runApt) {
        pkexecInner = aptFullCmd
        failKind = "apt"
    } else if (runSnap) {
        pkexecInner = "snap refresh"
        failKind = "snap"
    }

    return {
        pkexecInner: pkexecInner,
        failKind: failKind,
        runFlatpak: runFlatpak
    }
}

function buildEffectiveSilentUpdatePreviewCmd(opts) {
    var plan = resolveSilentUpdatePlan(opts)
    var parts = []

    if (plan.pkexecInner) {
        parts.push("pkexec env " + SILENT_APT_ENV + " bash -c '" + bashEscape(plan.pkexecInner) + "' < /dev/null")
    }
    if (plan.runFlatpak) {
        parts.push("flatpak update -y")
    }

    return parts.join("; ")
}

function buildEffectiveSilentUpdateCmd(opts) {
    var plan = resolveSilentUpdatePlan(opts)
    var subshellCmd = ""

    if (plan.pkexecInner && plan.runFlatpak) {
        var safeInner = normalizePkexecInner(plan.pkexecInner, plan.failKind)
        var authInner = "echo __PK_OK__ || exit 1; exec >/dev/null; " + safeInner
        var logRules = buildPkexecLogRules(plan.failKind)
        subshellCmd =
            "__fe=\"\"; __fp=\"\"; __pk=\"\"; " +
            "__rm(){ [ -n \"$__fe\" ] && rm -f \"$__fe\"; }; " +
            "__cl(){ for _p in $__fp $__pk; do kill -TERM \"$_p\" 2>/dev/null && wait \"$_p\" 2>/dev/null; done; __rm; }; " +
            "__rfp(){ exec flatpak update -y --noninteractive < /dev/null >/dev/null 2>\"$__fe\" 3<&-; }; " +
            "trap __rm EXIT; trap \"__cl;exit 130\" INT; trap \"__cl;exit 143\" TERM; trap \"__cl;exit 129\" HUP; " +
            "__fe=\"$(mktemp \"$logdir/fe.XXXXXX\")\" || exit 1; " +
            "exec 3< <(pkexec env " + SILENT_APT_ENV + " bash -c '" + bashEscape(authInner) + "' < /dev/null); __pk=$!; " +
            "while IFS= read -r __l <&3; do [ \"$__l\" = \"__PK_OK__\" ] && { __rfp & __fp=$!; break; }; done; " +
            "exec 3<&-; wait \"$__pk\"; pkstatus=$?; __pk=\"\"; " +
            logRules + "; " +
            "fp_rc=0; [ -z \"$__fp\" ] && [ $pkstatus -ne 126 ] && { __rfp & __fp=$!; }; " +
            "[ -n \"$__fp\" ] && { wait \"$__fp\"; fp_rc=$?; __fp=\"\"; }; " +
            "if [ $fp_rc -ne 0 ]; then echo \"[FAILED] flatpak\">>\"$logfile\"; [ -s \"$__fe\" ] && { [ $pkstatus -ne 0 ] && tail -n 4 \"$__fe\" || cat \"$__fe\"; } >&2; fi; " +
            "[ $pkstatus -eq 126 ] && exit 126; { [ $pkstatus -ne 0 ] || [ $fp_rc -ne 0 ]; } && exit 1; exit 0"
    } else if (plan.pkexecInner) {
        subshellCmd = buildPkexecStep(plan.pkexecInner, plan.failKind)
    } else if (plan.runFlatpak) {
        subshellCmd = buildSilentFlatpakStep("")
    }

    if (!subshellCmd) return ""
    var logName = (opts && opts.logFileName) ? opts.logFileName : "aptupdate_last_error_all.log"
    return buildSilentWrapper(opts ? opts.logDir : "", logName, subshellCmd, (opts && opts.inhibitReason) || "Installing system updates", opts ? opts.unitName : "", Boolean(opts && opts.useScope), opts ? opts.pgidFile : "")
}

function hasLeadingEnvAssignment(cmdStr) {
    return /^[A-Za-z_][A-Za-z0-9_]*=/.test(String(cmdStr || "").trim())
}

function extractExecutableToken(cmdStr) {
    var s = String(cmdStr || "").trim()
    while (s) {
        var envMatch = s.match(/^[A-Za-z_][A-Za-z0-9_]*=(?:'[^']*'|"[^"]*"|\S+)(?:\s+|$)/)
        if (!envMatch) break
        s = s.slice(envMatch[0].length).trim()
    }
    if (!s) return ""
    var token = ""
    var first = s.charAt(0)
    if (first === "'" || first === '"') {
        var endIdx = s.indexOf(first, 1)
        token = endIdx > 1 ? s.slice(1, endIdx) : ""
    } else {
        var m = s.match(/^([^\s]+)/)
        token = m ? m[1] : ""
    }
    if (!token || token.charAt(0) === "-") return ""
    return token
}

function isMissingTerminalExit(exitCode, stderrStr, usedScope) {
    if (exitCode === 127) return true
    if (exitCode === 1 && usedScope) {
        var filtered = sanitizeStderrSummary(stderrStr, 8, 512)
        if (!filtered) return false
        return /failed to (?:execute|start transient scope|spawn)|executable .* not found|systemd-run.*no such file or directory/i.test(filtered)
    }
    return false
}

function canPrecheckCommandToken(token) {
    return Boolean(token && token.charAt(0) !== "~" && token.charAt(0) !== "$" && token.charAt(0) !== "-")
}

function buildTerminalCommand(opts) {
    var innerCmd = String((opts && opts.innerCmd) || "")
    var notClose = Boolean(opts && opts.notCloseCommand)
    var rawTerm = notClose ? ((opts && opts.termNoCloseCmd) || "") : ((opts && opts.termCmd) || "")
    var baseTerm = ensureShellDashC(rawTerm)
    if (!baseTerm) return ""

    var rcFile = String((opts && opts.rcFile) || "").trim()
    var setupRc = ""
    var saveRc = "; __rc=$?"
    if (rcFile) {
        var dirInit = buildSafeDirInit(opts ? opts.logDir : "", "__rcdir")
        var rcIdx = rcFile.lastIndexOf("/")
        var rcBaseName = (rcIdx !== -1 ? rcFile.slice(rcIdx + 1) : rcFile).replace(/[^a-zA-Z0-9._-]/g, "_")
        setupRc = dirInit.assign + "; "
        saveRc =
            "; __rc=$?; " +
            "if " + dirInit.verify + "; then " +
              "__rc_target=\"$__rcdir/" + rcBaseName + "\"; " +
              "if ! test -L \"$__rc_target\" && ! test -d \"$__rc_target\"; then " +
                "__rctmp=\"$(mktemp \"$__rcdir/aptupdate_rc_tmp.XXXXXX\" 2>/dev/null)\" && { printf '%s\\n' \"$__rc\" > \"$__rctmp\" && chmod 0600 \"$__rctmp\" && mv -f \"$__rctmp\" \"$__rc_target\"; } || rm -f \"$__rctmp\" 2>/dev/null; " +
              "fi; " +
            "fi"
    }

    var ending = ""
    if (notClose) {
        var suffix = String((opts && opts.termNoCloseSuffix) || "").trim()
        if (/^(?:&&|\|\|)/.test(suffix)) {
            ending = "; (exit $__rc) " + suffix
        } else if (suffix) {
            ending = /^[;|&]/.test(suffix) ? (" " + suffix) : ("; " + suffix)
        }
    } else {
        var prompt = String((opts && opts.errPrompt) || "An error occurred during update. Press Enter to close...")
        var pause = "echo ''; echo '" + bashEscape(prompt) + "'; read -r"
        ending = (opts && opts.alwaysPause) ? ("; " + pause) : ("; if [ $__rc -ne 0 ]; then " + pause + "; fi")
    }
    var script = setupRc + "( " + innerCmd + " )" + saveRc + ending + "; exit $__rc"

    var fullCmd = baseTerm + " '" + bashEscape(script) + "'"
    var termBin = extractExecutableToken(baseTerm)
    if (opts && opts.useScope && opts.unitName) {
        var scopedTarget = hasLeadingEnvAssignment(baseTerm) ? ("env -- " + fullCmd) : fullCmd
        var scopedCmd = wrapWithSystemdScope(scopedTarget, opts.unitName, true)
        if (canPrecheckCommandToken(termBin)) {
            return "if ! command -v -- '" + bashEscape(termBin) + "' >/dev/null 2>&1; then exit 127; fi; " + scopedCmd
        }
        return scopedCmd
    }
    if (opts && opts.pgidFile) {
        var pgTarget = hasLeadingEnvAssignment(baseTerm) ? ("exec env -- " + fullCmd) : ("exec " + fullCmd)
        return wrapWithProcessGroup(pgTarget, opts.pgidFile)
    }
    return fullCmd
}

function buildCheckLockCmd() {
    var psExpr = "ps -u 0 -o comm=,args= 2>/dev/null | awk 'BEGIN{l=0} {c=$1; a=$0; sub(/^[^ ]+[ ]*/, \"\", a); if(c~/^(dpkg|synaptic|aptitude|aptd)$/){l=1;exit} if(a~/(unattended-upgrade|aptd)( |$)/){l=1;exit} if(c~/^(apt|apt-get|apt-fast|nala)$/ || a~/(^|\\/)nala( |$)/){if(a!~/( -s| --simulate| --dry-run| --just-print| --no-act)( |$)/){l=1;exit}}} END{exit !l}'"
    var pkExpr = "if pgrep -x packagekitd >/dev/null 2>&1; then " +
        "if command -v gdbus >/dev/null 2>&1; then " +
          "_pk_tx=\"$(gdbus call --system --dest org.freedesktop.PackageKit --object-path /org/freedesktop/PackageKit --method org.freedesktop.PackageKit.GetTransactionList 2>/dev/null || true)\"; " +
          "printf '%s' \"$_pk_tx\" | grep -q \"'/\" && exit 0; " +
          "_pk_lk=\"$(gdbus call --system --dest org.freedesktop.PackageKit --object-path /org/freedesktop/PackageKit --method org.freedesktop.DBus.Properties.Get org.freedesktop.PackageKit Locked 2>/dev/null || true)\"; " +
          "printf '%s' \"$_pk_lk\" | grep -qi \"true\" && exit 0; " +
        "elif command -v busctl >/dev/null 2>&1; then " +
          "_pk_tx=\"$(busctl --system call org.freedesktop.PackageKit /org/freedesktop/PackageKit org.freedesktop.PackageKit GetTransactionList 2>/dev/null || true)\"; " +
          "printf '%s' \"$_pk_tx\" | grep -qE \"/[0-9]+\" && exit 0; " +
          "_pk_lk=\"$(busctl --system get-property org.freedesktop.PackageKit /org/freedesktop/PackageKit org.freedesktop.PackageKit Locked 2>/dev/null || true)\"; " +
          "printf '%s' \"$_pk_lk\" | grep -qi \"true\" && exit 0; " +
        "elif command -v qdbus6 >/dev/null 2>&1; then " +
          "_pk_tx=\"$(qdbus6 --system org.freedesktop.PackageKit /org/freedesktop/PackageKit org.freedesktop.PackageKit.GetTransactionList 2>/dev/null || true)\"; " +
          "printf '%s' \"$_pk_tx\" | grep -q \"/\" && exit 0; " +
          "_pk_lk=\"$(qdbus6 --system org.freedesktop.PackageKit /org/freedesktop/PackageKit org.freedesktop.DBus.Properties.Get org.freedesktop.PackageKit Locked 2>/dev/null || true)\"; " +
          "printf '%s' \"$_pk_lk\" | grep -qi \"true\" && exit 0; " +
        "fi; " +
      "fi; exit 1"
    return "(fuser /var/lib/dpkg/lock-frontend >/dev/null 2>&1 || (" + psExpr + ") || (bash -c '" + bashEscape(pkExpr) + "')) && echo 1 || echo 0"
}

function buildConnectivityCmd() {
    return "((command -v ip >/dev/null 2>&1 && (" +
        "(ip -o route get 1.1.1.1 2>/dev/null | grep -q 'dev ' && ! ip -o route get 1.1.1.1 2>/dev/null | grep -Eq '(^|[[:space:]])dev lo([[:space:]]|$)') || " +
        "(ip -6 -o route get 2606:4700:4700::1111 2>/dev/null | grep -q 'dev ' && ! ip -6 -o route get 2606:4700:4700::1111 2>/dev/null | grep -Eq '(^|[[:space:]])dev lo([[:space:]]|$)') || " +
        "ip route show default 2>/dev/null | grep -q default || " +
        "ip -6 route show default 2>/dev/null | grep -q default)) || " +
        "(command -v nmcli >/dev/null 2>&1 && [ \"$(nmcli -t -f CONNECTIVITY general 2>/dev/null)\" = \"full\" ])) && echo 1 || echo 0"
}

function buildRebootPromptCmd() {
    return "(command -v qdbus6 >/dev/null 2>&1 && qdbus6 org.kde.LogoutPrompt /LogoutPrompt promptReboot >/dev/null 2>&1) || " +
        "(command -v qdbus >/dev/null 2>&1 && qdbus org.kde.LogoutPrompt /LogoutPrompt promptReboot >/dev/null 2>&1) || " +
        "(command -v gdbus >/dev/null 2>&1 && gdbus call --session --dest org.kde.LogoutPrompt --object-path /LogoutPrompt --method org.kde.LogoutPrompt.promptReboot >/dev/null 2>&1) || " +
        "(command -v dbus-send >/dev/null 2>&1 && dbus-send --session --type=method_call --print-reply --dest=org.kde.LogoutPrompt /LogoutPrompt org.kde.LogoutPrompt.promptReboot >/dev/null 2>&1)"
}

function escapeNotifyHtml(text) {
    return String(text === undefined || text === null ? "" : text)
        .replace(/&/g, "&amp;")
        .replace(/</g, "&lt;")
        .replace(/>/g, "&gt;")
        .replace(/"/g, "&quot;")
        .replace(/'/g, "&#39;")
}

function buildNotifyCmd(title, message, icon, urgency) {
    var safeTitle = bashEscape(escapeNotifyHtml(title))
    var safeMsg = bashEscape(escapeNotifyHtml(message))
    var safeIcon = bashEscape(icon || "dialog-information")
    var safeUrgency = (urgency === "low" || urgency === "critical") ? urgency : "normal"
    var uByte = (safeUrgency === "critical") ? "2" : (safeUrgency === "low" ? "0" : "1")

    return "if command -v notify-send >/dev/null 2>&1; then " +
        "notify-send -u " + safeUrgency + " -a 'APT Update Counter' -i '" + safeIcon + "' -- '" + safeTitle + "' '" + safeMsg + "'; " +
        "elif command -v gdbus >/dev/null 2>&1; then " +
        "gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications --method org.freedesktop.Notifications.Notify -- 'APT Update Counter' 0 '" + safeIcon + "' '" + safeTitle + "' '" + safeMsg + "' '[]' \"{'urgency': <byte " + uByte + ">}\" 5000 >/dev/null; " +
        "elif command -v kdialog >/dev/null 2>&1; then " +
        "kdialog --passivepopup -- '" + safeTitle + ": " + safeMsg + "' 5 >/dev/null; " +
        "else exit 1; fi"
}

// Like buildNotifyCmd, but says nothing if another widget has already shown the news identified by newsKey since the
// computer started. A widget is never silenced by its own notification. The record is written only after the
// notification was shown, under a lock, so a failure leaves the news to the other widget.
function buildSharedNotifyCmd(title, message, icon, urgency, sharedDir, widgetId, newsKey) {
    var dir = buildSafeDirInit(sharedDir, "__nd")
    var inner = dir.assign + "; __me='" + bashEscape(widgetId) + "'; __nf=''; " +
        "if " + dir.verify + "; then " +
          "__nf=\"$__nd/notified-$(printf '%s' \"$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)\" '" + bashEscape(title + "\n" + newsKey) + "' | cksum | tr -dc 0-9)\"; " +
          "exec 9>>\"$__nd/notify.lock\"; flock -w 10 9 2>/dev/null; " +
          "[ -f \"$__nf\" ] && [ \"$(cat \"$__nf\")\" != \"$__me\" ] && exit 0; " +
        "fi; ( exec 9>&-; " + buildNotifyCmd(title, message, icon, urgency) + " ) || exit $?; " +
        "if [ -n \"$__nf\" ]; then printf '%s' \"$__me\" > \"$__nf\"; find \"$__nd\" -maxdepth 1 -type f -name 'notified-*' -mtime +30 -delete 2>/dev/null; fi; exit 0"
    return "bash -c '" + bashEscape(inner) + "'"
}

function buildCountArchCmd(includePhasedUpdates) {
    var phased = includePhasedUpdates ? " -o APT::Get::Always-Include-Phased-Updates=true" : ""
    var inner = "set -o pipefail; errf=$(mktemp) || exit 1; trap 'rm -f \"$errf\"' EXIT; trap 'rm -f \"$errf\"; exit 130' INT; trap 'rm -f \"$errf\"; exit 143' TERM; trap 'rm -f \"$errf\"; exit 129' HUP; " +
        "LC_ALL=C apt-get -s --with-new-pkgs -o DPkg::Lock::Timeout=10 upgrade" + phased + " 2>\"$errf\" | " +
        "awk '/^Inst [^ ]+ \\[/ {c++} END {print c+0}'; " +
        "rc=$?; if [ $rc -ne 0 ]; then tail -n 8 \"$errf\" >&2; fi; exit $rc"
    return "bash -c '" + bashEscape(inner) + "'"
}

function buildListArchCmd(includePhasedUpdates) {
    var phased = includePhasedUpdates ? " -o APT::Get::Always-Include-Phased-Updates=true" : ""
    var inner = "set -o pipefail; errf=$(mktemp) || exit 1; trap 'rm -f \"$errf\"' EXIT; trap 'rm -f \"$errf\"; exit 130' INT; trap 'rm -f \"$errf\"; exit 143' TERM; trap 'rm -f \"$errf\"; exit 129' HUP; " +
        "LC_ALL=C apt-get -s --with-new-pkgs -o DPkg::Lock::Timeout=10 upgrade" + phased + " 2>\"$errf\" | " +
        "awk '/^Inst [^ ]+ \\[/ {gsub(/[][()]/, \"\"); $1=$1; origins=\"\"; for(i=5;i<=NF;i++) origins=(origins==\"\" ? $i : origins \" \" $i); print $2, $3, \"->\", $4, origins}'; " +
        "rc=$?; if [ $rc -ne 0 ]; then tail -n 8 \"$errf\" >&2; fi; exit $rc"
    return "bash -c '" + bashEscape(inner) + "'"
}

function buildListSnapCmd() {
    var inner = "set -o pipefail; errf=$(mktemp) || exit 1; trap 'rm -f \"$errf\"' EXIT; trap 'rm -f \"$errf\"; exit 130' INT; trap 'rm -f \"$errf\"; exit 143' TERM; trap 'rm -f \"$errf\"; exit 129' HUP; " +
        "(LANG=C LC_MESSAGES=C LC_ALL=C snap list 2>/dev/null || true; echo '---SEP---'; LANG=C LC_MESSAGES=C LC_ALL=C timeout --kill-after=5s 20s snap refresh --list 2>\"$errf\") | " +
        "awk 'BEGIN { in_up=0 } $0 == \"---SEP---\" { in_up=1; next } !in_up { if ($1 != \"Name\" && NF>=2) { inst[$1]=$2 } next } in_up { if ($1 != \"Name\" && $1 != \"All\" && NF>=2 && $1 != \"\") { name=$1; tv=$2; fv=(name in inst ? inst[name] : \"-\"); print name \"\\t\" name \"\\tsnap\\t\" fv \"\\t\" tv } }'; " +
        "rc=$?; if [ $rc -ne 0 ]; then tail -n 8 \"$errf\" >&2; fi; exit $rc"
    return "bash -c '" + bashEscape(inner) + "'"
}

function buildListFlatpakCmd() {
    var inner = "set -o pipefail; errf=$(mktemp) || exit 1; trap 'rm -f \"$errf\"' EXIT; trap 'rm -f \"$errf\"; exit 130' INT; trap 'rm -f \"$errf\"; exit 143' TERM; trap 'rm -f \"$errf\"; exit 129' HUP; " +
        "(LC_ALL=C flatpak list --columns=application,branch,version,active 2>/dev/null || true; echo '---SEP---'; LC_ALL=C timeout --kill-after=5s 20s flatpak remote-ls --updates --columns=application,name,branch,version,commit 2>\"$errf\") | " +
        "awk -F'\\t' 'BEGIN { in_up=0 } $0 == \"---SEP---\" { in_up=1; next } !in_up { if (NF>=2) { ver=($3 != \"\" ? $3 : $2); c=($4 != \"\" ? $4 : \"\"); inst[$1 \"/\" $2]=ver; inst_app[$1]=ver; inst_c[$1 \"/\" $2]=c; inst_app_c[$1]=c } next } in_up { if (NF>=1 && $1 != \"\") { app=$1; name=($2 != \"\" ? $2 : $1); branch=$3; tv=($4 != \"\" ? $4 : branch); key=app \"/\" branch; fv=(key in inst ? inst[key] : (app in inst_app ? inst_app[app] : \"-\")); fc=(key in inst ? inst_c[key] : (app in inst_app ? inst_app_c[app] : \"\")); tc=($5 != \"\" ? $5 : \"\"); base=app \"\\t\" name \"\\tflatpak\\t\" fv \"\\t\" tv \"\\t\" branch; if (fc != \"\" || tc != \"\") { print base \"\\t\" fc \"\\t\" tc } else { print base } } }'; " +
        "rc=$?; if [ $rc -ne 0 ]; then tail -n 8 \"$errf\" >&2; fi; exit $rc"
    return "bash -c '" + bashEscape(inner) + "'"
}

function buildListFwupdCmd() {
    var inner =
        "umask 077; errf=$(mktemp) || exit 1; outf=$(mktemp) || { rm -f \"$errf\"; exit 1; }; " +
        "trap 'rm -f \"$errf\" \"$outf\"' EXIT; trap 'rm -f \"$errf\" \"$outf\"; exit 130' INT; trap 'rm -f \"$errf\" \"$outf\"; exit 143' TERM; trap 'rm -f \"$errf\" \"$outf\"; exit 129' HUP; " +
        "LC_ALL=C timeout --kill-after=5s 20s fwupdmgr get-updates --json >\"$outf\" 2>\"$errf\"; " +
        "rc=$?; " +
        "if [ $rc -eq 0 ]; then cat \"$outf\"; exit 0; fi; " +
        "if [ $rc -eq 2 ]; then printf '{\"Devices\":[]}\\n'; exit 0; fi; " +
        "if [ -s \"$errf\" ]; then tail -n 8 \"$errf\" >&2; elif [ -s \"$outf\" ]; then tail -n 8 \"$outf\" >&2; fi; exit $rc"
    return "bash -c '" + bashEscape(inner) + "'"
}

function sanitizeTsvField(val) {
    return String(val === undefined || val === null ? "" : val).replace(/[\t\r\n]+/g, " ").trim()
}

function parseFwupdJson(rawStdout) {
    var text = String(rawStdout === undefined || rawStdout === null ? "" : rawStdout).trim()
    if (!text) {
        return { ok: false, items: [], tsv: "", error: "Empty firmware JSON output" }
    }
    var data = null
    try {
        data = JSON.parse(text)
    } catch (e) {
        return { ok: false, items: [], tsv: "", error: "Malformed firmware JSON: " + String(e) }
    }
    if (!data || typeof data !== "object" || Array.isArray(data) || !Array.isArray(data.Devices)) {
        return { ok: false, items: [], tsv: "", error: "Unexpected firmware JSON schema" }
    }
    var items = []
    var lines = []
    var seenIds = Object.create(null)
    for (var i = 0; i < data.Devices.length; i++) {
        var dev = data.Devices[i]
        if (!dev || typeof dev !== "object") continue
        if (!Array.isArray(dev.Releases) || dev.Releases.length === 0) continue

        var chosenRel = null
        for (var r = 0; r < dev.Releases.length; r++) {
            var cand = dev.Releases[r]
            if (!cand || typeof cand !== "object") continue
            if (!chosenRel) chosenRel = cand
            if (sanitizeTsvField(cand.Version) !== "") {
                chosenRel = cand
                break
            }
        }
        if (!chosenRel) continue

        var devName = sanitizeTsvField(dev.Name) || sanitizeTsvField(dev.Summary) || sanitizeTsvField(dev.DeviceId) || "Firmware"
        var devId = sanitizeTsvField(dev.DeviceId) || sanitizeTsvField(chosenRel.AppstreamId) || devName
        if (devId && seenIds[devId]) continue
        if (devId) seenIds[devId] = true

        var fv = sanitizeTsvField(dev.Version) || "-"
        var tv = sanitizeTsvField(chosenRel.Version) || "-"
        var infoUrl = sanitizeHttpUrl(chosenRel.Homepage) || sanitizeHttpUrl(chosenRel.DetailsUrl)

        items.push({
            id: devId,
            name: devName,
            fv: fv,
            tv: tv,
            url: infoUrl
        })
        lines.push(devId + "\t" + devName + "\tfwupd\t" + fv + "\t" + tv + "\t" + infoUrl)
    }
    return {
        ok: true,
        items: items,
        tsv: lines.join("\n"),
        error: ""
    }
}

function buildFwupdGuidanceCmd(opts) {
    var preferTerminal = Boolean(opts && opts.preferTerminal)
    var baseTerm = ensureShellDashC((opts && opts.termCmd) || "")
    var termBin = extractExecutableToken(baseTerm)
    var guidancePrompt = String((opts && opts.guidancePrompt) || "Review available firmware updates above. To install interactively, run: sudo fwupdmgr update")
    var closePrompt = String((opts && opts.closePrompt) || "Press Enter to close...")

    var termInner =
        "fwupdmgr refresh || true; " +
        "fwupdmgr get-updates; rc=$?; " +
        "if [ $rc -ne 0 ] && [ $rc -ne 2 ]; then echo ''; echo 'fwupdmgr get-updates exited with code '\"$rc\"; fi; " +
        "echo ''; echo '" + bashEscape(guidancePrompt) + "'; " +
        "echo '" + bashEscape(closePrompt) + "'; read -r"

    var launchHelper =
        "__launch() { " +
          "_ef=$(mktemp 2>/dev/null) || _ef=/dev/null; " +
          "nohup -- \"$@\" >/dev/null 2>\"$_ef\" </dev/null & " +
          "_p=$!; " +
          "if command -v sleep >/dev/null 2>&1; then sleep 0.15; fi; " +
          "if kill -0 \"$_p\" 2>/dev/null; then [ \"$_ef\" != /dev/null ] && rm -f \"$_ef\" 2>/dev/null; return 0; fi; " +
          "wait \"$_p\"; _rc=$?; " +
          "if [ $_rc -ne 0 ] && [ \"$_ef\" != /dev/null ] && [ -s \"$_ef\" ]; then cat \"$_ef\" >&2 2>/dev/null || true; fi; " +
          "[ \"$_ef\" != /dev/null ] && rm -f \"$_ef\" 2>/dev/null; return $_rc; " +
        "}; "

    var termLaunch = "exit 127"
    if (baseTerm && termBin) {
        var termExec = hasLeadingEnvAssignment(baseTerm)
            ? ("__launch env -- " + baseTerm + " '" + bashEscape(termInner) + "'")
            : ("__launch " + baseTerm + " '" + bashEscape(termInner) + "'")
        if (canPrecheckCommandToken(termBin)) {
            termLaunch =
                "if command -v -- '" + bashEscape(termBin) + "' >/dev/null 2>&1; then " +
                  termExec + "; exit $?; " +
                "fi; exit 127"
        } else {
            termLaunch = termExec + "; exit $?"
        }
    }

    if (preferTerminal) {
        return "bash -c '" + bashEscape(launchHelper + termLaunch) + "'"
    }

    var fullInner =
        launchHelper +
        "if command -v plasma-discover >/dev/null 2>&1; then " +
          "if __launch plasma-discover --mode update; then exit 0; fi; " +
        "fi; " +
        termLaunch
    return "bash -c '" + bashEscape(fullInner) + "'"
}

function isSecurityUpdateList(listAptText) {
    var lines = String(listAptText || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
        var line = lines[i].trim()
        if (!line) continue
        var arrowIdx = line.indexOf(" -> ")
        if (arrowIdx === -1) continue
        var afterArrow = line.slice(arrowIdx + 4).trim()
        var originPart = afterArrow.replace(/^\S+\s*/, "")
        if (originPart && /security/i.test(originPart)) {
            return true
        }
    }
    return false
}

function evaluateNotification(state) {
    var counts = {
        apt: parseNonNegativeInt(state.numApt),
        snap: state.enableSnap && state.hasSnap ? parseNonNegativeInt(state.numSnap) : 0,
        flatpak: state.enableFlatpak && state.hasFlatpak ? parseNonNegativeInt(state.numFlatpak) : 0,
        fwupd: state.enableFwupd && state.hasFwupd ? parseNonNegativeInt(state.numFwupd) : 0
    }
    // A source whose check failed keeps its last known count in the total. Counting it as 0 would announce the same
    // updates again once it recovers. The notification itself names only what this check has verified.
    var failed = state.failed || {}
    var currentTotal = 0
    var verified = { total: 0 }
    for (var repo in counts) {
        currentTotal += counts[repo]
        verified[repo] = failed[repo] ? 0 : counts[repo]
        verified.total += verified[repo]
    }

    if (!state.notifyOnUpdates || state.busy) {
        return { action: "skip", previousTotal: state.previousTotal }
    }
    if (state.expanded) {
        return {
            action: "expanded_suppress",
            previousTotal: state.previousTotal,
            lastNotifiedTotal: state.lastNotifiedTotal,
            lastNotifiedHasSecurity: state.lastNotifiedHasSecurity
        }
    }

    var rawThresh = parseInt(state.threshold, 10)
    var threshold = (!isNaN(rawThresh) && rawThresh >= 1) ? rawThresh : 1
    var isStartup = (state.previousTotal < 0)
    var hasSecurity = isSecurityUpdateList(state.listApt)
    var lastHasSec = hasSecurity ? Boolean(state.lastNotifiedHasSecurity) : false

    if (currentTotal === 0) {
        return {
            action: "reset",
            previousTotal: 0,
            lastNotifiedTotal: 0,
            lastNotifiedHasSecurity: false
        }
    }
    if (currentTotal < threshold && !hasSecurity) {
        return {
            action: "below_threshold",
            previousTotal: currentTotal,
            lastNotifiedTotal: 0,
            lastNotifiedHasSecurity: false
        }
    }

    var shouldNotify = false
    var isCritical = false
    if (verified.total === 0) {
        shouldNotify = false
    } else if (hasSecurity && !lastHasSec && !failed.apt) {
        shouldNotify = true
        isCritical = true
    } else if (isStartup) {
        if (state.notifyOnStartup && currentTotal >= threshold) {
            shouldNotify = true
        }
    } else if (currentTotal > state.previousTotal) {
        if (state.lastNotifiedTotal <= 0) {
            shouldNotify = (currentTotal >= threshold)
        } else if (currentTotal >= state.lastNotifiedTotal + 5) {
            shouldNotify = true
        }
    }

    var lastNotifiedTotal = shouldNotify ? currentTotal : Math.min(state.lastNotifiedTotal, currentTotal)
    return {
        action: shouldNotify ? (isCritical ? "notify_critical" : "notify_normal") : "noop",
        shouldNotify: shouldNotify,
        isCritical: isCritical,
        hasSecurity: hasSecurity,
        currentTotal: currentTotal,
        verified: verified,
        // A first check that verified nothing is not the startup check yet.
        previousTotal: (isStartup && verified.total === 0) ? state.previousTotal : currentTotal,
        lastNotifiedTotal: lastNotifiedTotal,
        lastNotifiedHasSecurity: (shouldNotify && isCritical) ? true : lastHasSec
    }
}

function buildSafeReadCmd(filePath, tag) {
    var tagSuffix = tag ? (" # " + String(tag).replace(/[^a-zA-Z0-9._:-]/g, "_")) : ""
    var inner = "f='" + bashEscape(filePath) + "'; if [ -f \"$f\" ] && [ ! -L \"$f\" ] && [ -O \"$f\" ]; then cat \"$f\" 2>/dev/null || true; fi" + tagSuffix
    return "bash -c '" + bashEscape(inner) + "'"
}

function buildSafeReadAndRemoveCmd(filePath, tag) {
    var tagSuffix = tag ? (" # " + String(tag).replace(/[^a-zA-Z0-9._:-]/g, "_")) : ""
    var inner = "f='" + bashEscape(filePath) + "'; if [ -f \"$f\" ] && [ ! -L \"$f\" ] && [ -O \"$f\" ]; then cat \"$f\" 2>/dev/null || true; rm -f \"$f\" 2>/dev/null || true; fi" + tagSuffix
    return "bash -c '" + bashEscape(inner) + "'"
}

// Reads and removes the error log of a job that is only known by the nonce in its unit name.
function buildReadJobLogCmd(logDir, nonce) {
    var inner = "for f in '" + bashEscape(logDir) + "'/aptupdate_*_" + String(nonce).replace(/[^a-zA-Z0-9_-]/g, "") + ".log; do " +
        "if [ -f \"$f\" ] && [ ! -L \"$f\" ] && [ -O \"$f\" ]; then cat \"$f\"; rm -f \"$f\"; fi; done"
    return "bash -c '" + bashEscape(inner) + "'"
}

// Terminals that return at once leave their result file unread.
function buildCleanOldResultsCmd(logDir, instanceId) {
    var inner = "find '" + bashEscape(logDir) + "' -maxdepth 1 -type f -name 'aptupdate_rc_" + String(instanceId).replace(/[^a-zA-Z0-9_-]/g, "") + "_*' -mtime +0 -delete 2>/dev/null"
    return "bash -c '" + bashEscape(inner) + "'"
}

function buildSafeRemoveCmd(filePath) {
    var inner = "f='" + bashEscape(filePath) + "'; if [ -e \"$f\" ] && [ ! -L \"$f\" ] && [ -O \"$f\" ]; then rm -f \"$f\" 2>/dev/null || true; fi"
    return "bash -c '" + bashEscape(inner) + "'"
}

function buildSafeKillPgidAndRemoveCmd(pgidFiles) {
    var files = (pgidFiles && pgidFiles.length) ? pgidFiles : []
    var parts = []
    for (var i = 0; i < files.length; i++) {
        if (files[i]) parts.push("'" + bashEscape(files[i]) + "'")
    }
    if (parts.length === 0) return ""
    var inner = "for f in " + parts.join(" ") + "; do " +
        "if [ -f \"$f\" ] && [ ! -L \"$f\" ] && [ -O \"$f\" ]; then " +
          "_pg=\"$(cat \"$f\" 2>/dev/null | tr -cd '0-9')\"; " +
          "if [ -n \"$_pg\" ] && [ \"$_pg\" -gt 1 ] 2>/dev/null; then kill -TERM -\"$_pg\" 2>/dev/null || true; fi; " +
          "rm -f \"$f\" 2>/dev/null || true; " +
        "fi; " +
        "done"
    return "bash -c '" + bashEscape(inner) + "'"
}

function maskUrlCredentials(text) {
    return String(text === undefined || text === null ? "" : text).replace(/:\/\/[^\/@\s]+@/g, "://***@")
}

function sanitizeStderrSummary(rawErr, maxLines, maxChars) {
    var limitLines = (maxLines && maxLines > 0) ? maxLines : 4
    var limitChars = (maxChars && maxChars > 0) ? maxChars : 320
    var cleaned = maskUrlCredentials(rawErr)
        .replace(/\x1b\[[0-9;?]*[ -/]*[@-~]/g, "")
        .replace(/[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]/g, "")
    var lines = cleaned.split(/\r?\n/)
    var kept = []
    for (var i = 0; i < lines.length; i++) {
        var line = lines[i].trim()
        if (!line) continue
        if (line.indexOf("qt.core.qobject") !== -1) continue
        if (line.indexOf("kf.") !== -1) continue
        if (line.indexOf("This plugin does not support") !== -1) continue
        if (line.indexOf("Failed to create secure directory") !== -1) continue
        kept.push(line)
    }
    if (kept.length === 0) return ""
    var tail = kept.slice(Math.max(0, kept.length - limitLines))
    var summary = tail.join("\n")
    if (summary.length > limitChars) {
        summary = summary.slice(0, limitChars - 1).replace(/\s+$/, "") + "…"
    }
    return summary
}

function classifySilentLog(output) {
    var fullText = String(output || "")
    var markerMatch = fullText.match(/(?:^|\r?\n)\[STDERR\](?:\r?\n|$)/)
    var headerText = (markerMatch ? fullText.slice(0, markerMatch.index) : fullText).trim()
    var stderrPart = (markerMatch ? fullText.slice(markerMatch.index + markerMatch[0].length) : "").trim()
    var detail = sanitizeStderrSummary(stderrPart)
    if (headerText.indexOf("[CANCELLED]") !== -1) {
        return { status: "cancelled", failedRepos: [], pkexecFailed: false, raw: headerText, detail: "" }
    }
    var failed = []
    if (headerText.indexOf("[FAILED] apt") !== -1) failed.push("APT")
    if (headerText.indexOf("[FAILED] snap") !== -1) failed.push("Snap")
    if (headerText.indexOf("[FAILED] flatpak") !== -1) failed.push("Flatpak")
    if (headerText.indexOf("[PKEXEC_FAILED]") !== -1) {
        var m = headerText.match(/\[PKEXEC_FAILED\]\s*code=(\d+)/)
        return { status: "pkexec_failed", code: m ? parseInt(m[1], 10) : 127, failedRepos: failed, pkexecFailed: true, raw: headerText, detail: detail }
    }
    return { status: "failed", failedRepos: failed, pkexecFailed: false, raw: headerText, detail: detail }
}

function buildAptIndexProbeCmd(stampPath, listsDir) {
    var stamp = stampPath || "/var/lib/apt/periodic/update-success-stamp"
    var lists = listsDir || "/var/lib/apt/lists"
    var inner =
        "stamp='" + bashEscape(stamp) + "'; lists='" + bashEscape(lists) + "'; " +
        "ts=$(stat -c %Y \"$stamp\" \"$lists\" \"$lists/partial\" \"$lists\"/*_InRelease \"$lists\"/*_Packages 2>/dev/null | sort -nr | head -n1); " +
        "echo ${ts:-0}"
    return "bash -c '" + bashEscape(inner) + "'"
}

// Must stay below main.qml's 45s check watchdog, kill-after grace included.
var APT_REFRESH_TIMEOUT_SEC = 35
// The check timer and the threshold can be equal; without slack a few seconds of drift would skip every second refresh.
var APT_REFRESH_TIMER_SLACK_SEC = 120
var APT_REFRESH_MIN_AGE_MINUTES = 10

// Refreshes the APT lists through PackageKit when they are older than maxAgeMinutes, without ever prompting.
// The last output line is the status ("fresh: ...", "skipped: ...", "refreshed: ...", "failed: ..."), with exit 0.
// Exit 124/137 means timeout; the last line is then "started: <client>" if the refresh had begun.
// gdbus/busctl/qdbus6 cannot do this: PackageKit rejects RefreshCache unless it comes from the D-Bus connection that
// created the transaction, and each of those tools opens a new connection per call.
function buildAptRefreshCmd(opts) {
    var rawAge = parseInt(opts && opts.maxAgeMinutes, 10)
    var ageMinutes = isNaN(rawAge) ? 60 : Math.max(APT_REFRESH_MIN_AGE_MINUTES, rawAge)
    var maxAgeSec = ageMinutes * 60 - APT_REFRESH_TIMER_SLACK_SEC
    var stampDir = buildSafeDirInit(opts ? opts.stampDir : "", "__sd")
    var inner =
        "umask 077; say() { printf '%s\\n' \"$1\"; exit 0; }; " +
        // Client errors can quote repository URLs with credentials, and the status ends up in the debug log.
        "brief() { tail -n 3 | tr '\\n' ' ' | sed -E 's#://[^/@ ]+@#://***@#g'; }; " +
        "allowed() { err=$(pkcheck --action-id \"org.freedesktop.packagekit.$1\" --process $$ </dev/null 2>&1 >/dev/null); rc=$?; " +
          "case $rc in 0) ;; 1|2|3) say \"skipped: polkit requires authentication for $1\";; " +
          "*) say \"skipped: pkcheck exit $rc: $(printf '%s' \"$err\" | brief)\";; esac; }; " +
        "now=$(date +%s); max=" + maxAgeSec + "; " +
        "ts=$(" + buildAptIndexProbeCmd(opts && opts.stampPath, opts && opts.listsDir) + "); " +
        "[ \"$ts\" -le \"$now\" ] 2>/dev/null || ts=0; " +
        stampDir.assign + "; " +
        "{ " + stampDir.verify + "; } || say 'skipped: attempt stamp directory is not usable'; " +
        // The attempt stamp limits a permanently failing repository to one refresh per threshold window.
        "stamp=\"$__sd/apt-refresh.stamp\"; [ ! -L \"$stamp\" ] || say 'skipped: attempt stamp is a symlink'; " +
        "st=$(stat -c %Y \"$stamp\" 2>/dev/null || echo 0); " +
        "[ \"$st\" -le \"$now\" ] || st=0; " +
        "age=$((now - ts)); [ \"$age\" -ge \"$max\" ] || say \"fresh: last refresh ${age}s ago\"; " +
        "age=$((now - st)); [ \"$age\" -ge \"$max\" ] || say \"skipped: last attempt was ${age}s ago\"; " +
        "[ \"$(" + buildConnectivityCmd() + ")\" = 1 ] || say 'skipped: offline'; " +
        "if command -v pkgcli >/dev/null 2>&1; then set -- pkgcli --yes --background refresh force; " +
        "elif command -v pkcon >/dev/null 2>&1; then set -- pkcon --noninteractive --background --plain refresh force; " +
        "else say 'skipped: no PackageKit client (pkgcli or pkcon)'; fi; " +
        "command -v pkcheck >/dev/null 2>&1 || say 'skipped: pkcheck not found, cannot rule out a password prompt'; " +
        "allowed system-sources-refresh; " +
        // With a proxy variable set, the client also calls SetProxy, which has its own, stricter polkit action.
        "if env | grep -qiE '^[a-z]+_proxy=.'; then allowed system-network-proxy-configure; fi; " +
        "[ \"$(" + buildCheckLockCmd() + ")\" = 0 ] || say 'skipped: package manager is busy'; " +
        "touch \"$stamp\" 2>/dev/null || say 'skipped: attempt stamp is not writable'; " +
        "printf 'started: %s\\n' \"$1\"; " +
        "out=$(LC_ALL=C \"$@\" </dev/null 2>&1); rc=$?; " +
        "[ $rc -eq 0 ] && say \"refreshed: $1\"; " +
        "say \"failed: $1 exit $rc: $(printf '%s' \"$out\" | brief)\""
    return "timeout --kill-after=5s " + APT_REFRESH_TIMEOUT_SEC + "s bash -c '" + bashEscape(inner) + "'"
}

// legacyPath: versions up to 1.3.5 shared one cache between all widgets. A widget without its own cache may start from
// it, but not from one so old that it lists packages long since updated.
function buildCacheReadCmd(cacheFilePath, legacyPath) {
    var inner = "f='" + bashEscape(cacheFilePath) + "'; old='" + bashEscape(legacyPath) + "'; " +
        "if [ ! -e \"$f\" ] && [ -n \"$(find \"$old\" -maxdepth 0 -mtime -7 2>/dev/null)\" ]; then f=\"$old\"; fi; " +
        "if [ -f \"$f\" ] && [ ! -L \"$f\" ] && [ -O \"$f\" ]; then cat \"$f\" 2>/dev/null || true; fi"
    return "bash -c '" + bashEscape(inner) + "'"
}

var CACHE_CHUNK_MAX_BYTES = 49152

function splitPayloadChunks(payload, maxEscapedBytes) {
    var text = String(payload || "")
    var limit = (maxEscapedBytes && maxEscapedBytes >= 1024) ? maxEscapedBytes : CACHE_CHUNK_MAX_BYTES
    if (!text) return [""]
    var chunks = []
    var start = 0
    var curBytes = 0
    var i = 0
    while (i < text.length) {
        var code = text.charCodeAt(i)
        var step = 1
        var addBytes = 1
        if (code === 39) {
            // Single quote expands across two nested bashEscape passes (' -> '\'' -> '\''\'\'''\'')
            addBytes = 13
        } else if (code < 0x80) {
            addBytes = 1
        } else if (code < 0x800) {
            addBytes = 2
        } else if (code >= 0xD800 && code <= 0xDBFF && (i + 1) < text.length) {
            var next = text.charCodeAt(i + 1)
            if (next >= 0xDC00 && next <= 0xDFFF) {
                step = 2
                addBytes = 4
            } else {
                addBytes = 3
            }
        } else {
            addBytes = 3
        }
        if (curBytes > 0 && (curBytes + addBytes) > limit) {
            chunks.push(text.slice(start, i))
            start = i
            curBytes = 0
        }
        curBytes += addBytes
        i += step
    }
    if (start < text.length || chunks.length === 0) {
        chunks.push(text.slice(start))
    }
    return chunks
}

function buildCacheWriteCommands(cacheDir, cacheFilePath, payloadJson, stageId, maxChunkBytes) {
    var dir = String(cacheDir || "")
    var file = String(cacheFilePath || "")
    if (!dir || !file) return { stageFile: "", commands: [] }
    var chunks = splitPayloadChunks(payloadJson, maxChunkBytes)
    var safeDir = bashEscape(dir)
    var safeFile = bashEscape(file)

    var dirVerify = "if ! test -d \"$cachedir\" || ! test -O \"$cachedir\" || test -L \"$cachedir\"; then exit 1; fi; "
    var stageVerify = "if test -L \"$stagefile\" || test -d \"$stagefile\" || ! test -O \"$stagefile\" || ! test -f \"$stagefile\"; then exit 1; fi; "

    if (chunks.length <= 1) {
        var safePayload = bashEscape(chunks[0])
        var singleScript =
            "umask 077; cachedir='" + safeDir + "'; cachefile='" + safeFile + "'; " +
            "mkdir -p -m 0700 \"$cachedir\" 2>/dev/null || exit 1; " +
            dirVerify +
            "chmod 0700 \"$cachedir\" 2>/dev/null || exit 1; " +
            "if test -L \"$cachefile\" || test -d \"$cachefile\"; then exit 1; fi; " +
            "tmpfile=\"$(mktemp \"$cachedir/cache.XXXXXX\")\" || exit 1; " +
            "printf '%s' '" + safePayload + "' > \"$tmpfile\" && chmod 0600 \"$tmpfile\" && mv -f \"$tmpfile\" \"$cachefile\" || { rm -f \"$tmpfile\"; exit 1; }"
        return {
            stageFile: "",
            commands: ["bash -c '" + bashEscape(singleScript) + "'"]
        }
    }

    var safeStageName = "cache.stage." + String(stageId || "1").replace(/[^a-zA-Z0-9._-]/g, "_")
    var stageFilePath = dir + "/" + safeStageName
    var safeStage = bashEscape(stageFilePath)
    var cmds = []
    for (var idx = 0; idx < chunks.length; idx++) {
        var safeChunk = bashEscape(chunks[idx])
        var script = ""
        if (idx === 0) {
            script =
                "umask 077; cachedir='" + safeDir + "'; stagefile='" + safeStage + "'; " +
                "mkdir -p -m 0700 \"$cachedir\" 2>/dev/null || exit 1; " +
                dirVerify +
                "chmod 0700 \"$cachedir\" 2>/dev/null || exit 1; " +
                "if test -L \"$stagefile\" || test -d \"$stagefile\"; then exit 1; fi; " +
                "tmpfile=\"$(mktemp \"$cachedir/cache.XXXXXX\")\" || exit 1; " +
                "printf '%s' '" + safeChunk + "' > \"$tmpfile\" && chmod 0600 \"$tmpfile\" && mv -f \"$tmpfile\" \"$stagefile\" || { rm -f \"$tmpfile\"; exit 1; }"
        } else if (idx < chunks.length - 1) {
            script =
                "umask 077; cachedir='" + safeDir + "'; stagefile='" + safeStage + "'; " +
                dirVerify +
                stageVerify +
                "printf '%s' '" + safeChunk + "' >> \"$stagefile\" || { rm -f \"$stagefile\"; exit 1; }"
        } else {
            script =
                "umask 077; cachedir='" + safeDir + "'; stagefile='" + safeStage + "'; cachefile='" + safeFile + "'; " +
                dirVerify +
                stageVerify +
                "if test -L \"$cachefile\" || test -d \"$cachefile\"; then rm -f \"$stagefile\"; exit 1; fi; " +
                "printf '%s' '" + safeChunk + "' >> \"$stagefile\" && chmod 0600 \"$stagefile\" && mv -f \"$stagefile\" \"$cachefile\" || { rm -f \"$stagefile\"; exit 1; }"
        }
        cmds.push("bash -c '" + bashEscape(script + " # chunk " + idx) + "'")
    }
    return {
        stageFile: stageFilePath,
        commands: cmds
    }
}

function parseIsoDate(isoStr) {
    var raw = String(isoStr || "").trim()
    if (!raw) return null
    var d = new Date(raw)
    return isNaN(d.getTime()) ? null : d
}

function localCalendarDayDiff(targetDate, refDate) {
    if (!targetDate || !refDate || isNaN(targetDate.getTime()) || isNaN(refDate.getTime())) {
        return NaN
    }
    // Compare local calendar dates in UTC so DST transitions (23h/25h days) cannot skew day counts.
    var tUtc = Date.UTC(targetDate.getFullYear(), targetDate.getMonth(), targetDate.getDate())
    var rUtc = Date.UTC(refDate.getFullYear(), refDate.getMonth(), refDate.getDate())
    return Math.round((rUtc - tUtc) / 86400000)
}

function shortCommitHash(commit) {
    var c = String(commit || "").trim()
    if (!c || c === "-") return ""
    return c.slice(0, 7)
}

function compareAppVersions(a, b) {
    var sa = String(a || "").trim()
    var sb = String(b || "").trim()
    if (!sa || !sb || sa === "-" || sb === "-") return null
    if (sa === sb) return 0
    var na = sa.replace(/^[vV](?=\d)/, "")
    var nb = sb.replace(/^[vV](?=\d)/, "")
    if (!/^\d/.test(na) || !/^\d/.test(nb)) return null
    var pa = na.split(/[.+~_-]+/)
    var pb = nb.split(/[.+~_-]+/)
    var len = Math.max(pa.length, pb.length)
    for (var i = 0; i < len; i++) {
        if (i >= pa.length) {
            var remB = pb[i]
            if (/^\d+$/.test(remB)) {
                if (parseInt(remB, 10) > 0) return -1
                continue
            }
            return 1
        }
        if (i >= pb.length) {
            var remA = pa[i]
            if (/^\d+$/.test(remA)) {
                if (parseInt(remA, 10) > 0) return 1
                continue
            }
            return -1
        }
        var ta = pa[i]
        var tb = pb[i]
        var isNumA = /^\d+$/.test(ta)
        var isNumB = /^\d+$/.test(tb)
        if (isNumA && isNumB) {
            var va = parseInt(ta, 10)
            var vb = parseInt(tb, 10)
            if (va !== vb) return va > vb ? 1 : -1
        } else if (ta !== tb) {
            var mA = ta.match(/^(\d+)([a-zA-Z].*)$/)
            var mB = tb.match(/^(\d+)([a-zA-Z].*)$/)
            var da = mA ? parseInt(mA[1], 10) : (isNumA ? parseInt(ta, 10) : NaN)
            var db = mB ? parseInt(mB[1], 10) : (isNumB ? parseInt(tb, 10) : NaN)
            if (!isNaN(da) && !isNaN(db) && da !== db) return da > db ? 1 : -1
            if (isNumA && !isNumB) return 1
            if (!isNumA && isNumB) return -1
            return ta > tb ? 1 : -1
        }
    }
    return 0
}

function formatFlatpakVersions(fv, tv, branch, fromCommit, toCommit) {
    var baseFv = String(fv || "").trim() || "-"
    var baseTv = String(tv || "").trim() || "-"
    var fc = shortCommitHash(fromCommit)
    var tc = shortCommitHash(toCommit)
    if (!fc && !tc) {
        return { fv: baseFv, tv: baseTv }
    }
    var branchStr = String(branch || "").trim()
    var effFv = (baseFv !== "-" ? baseFv : "-")
    var effTv = (baseTv !== "-" ? baseTv : (branchStr || "-"))
    var cmp = (effFv !== "-" && effTv !== "-") ? compareAppVersions(effFv, effTv) : null
    var outFv = (effFv !== "-") ? (fc ? effFv + " (" + fc + ")" : effFv) : (fc || "-")
    if (cmp !== null && cmp > 0) {
        var staleTv = tc ? (tc + " (meta: " + effTv + ")") : (effTv + " (meta)")
        return { fv: outFv, tv: staleTv }
    }
    var outTv = (effTv !== "-") ? (tc ? effTv + " (" + tc + ")" : effTv) : (tc || "-")
    return { fv: outFv, tv: outTv }
}

function parseFlatpakStaleMetadata(fv, tv) {
    var rawTv = String(tv || "").trim()
    var rawFv = String(fv || "").trim()
    if (!rawTv || rawTv.indexOf("<") !== -1 || rawTv.indexOf(">") !== -1 || rawFv.indexOf("<") !== -1 || rawFv.indexOf(">") !== -1) {
        return null
    }
    var m = rawTv.match(/^([a-zA-Z0-9._-]+)\s+\(meta:\s*([^()<>]+)\)$/)
    if (!m) return null
    var remoteVer = m[2].trim()
    if (!remoteVer) return null
    var installedVer = rawFv.replace(/\s+\([a-zA-Z0-9._-]+\)$/, "").trim() || rawFv
    return {
        commit: m[1],
        remoteMetaVer: remoteVer,
        installedVer: installedVer
    }
}
