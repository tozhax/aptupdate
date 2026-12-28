import QtQuick
import QtTest
import org.kde.plasma.plasmoid as PlasmoidMod
import "../../tozhax.aptupdate.plasmoid/contents/service/CommandBuilder.js" as CmdBuilder

Item {
    id: root
    width: 480
    height: 480

    function i18n(text) {
        var out = String(text)
        for (var i = 1; i < arguments.length; i++) {
            out = out.replace("%" + i, String(arguments[i]))
        }
        return out
    }
    function i18np(singular, plural, count) {
        var out = (Number(count) === 1) ? String(singular) : String(plural)
        for (var i = 2; i < arguments.length; i++) {
            out = out.replace("%" + (i - 1), String(arguments[i]))
        }
        return out
    }
    function i18nc(ctx, text) {
        var args = [text]
        for (var i = 2; i < arguments.length; i++) args.push(arguments[i])
        return i18n.apply(this, args)
    }

    property var plasmoid: QtObject {
        property string id: "test-1"
        property int formFactor: 2
        property var configuration: PlasmoidMod.Plasmoid.configuration
    }

    property var cmd: QtObject {
        signal sourceConnected(string source)
        signal isUpdating(bool status)
        signal errorStatus(bool err)
        signal exited(string cmd, int exitCode, int exitStatus, string stdout, string stderr)
        signal totalApt(string count)
        signal totalSnap(string count)
        signal totalFlatpak(string count)
        signal updateRunning(bool busy)
        property var executed: []
        function exec(command) {
            executed.push(String(command))
        }
        function reset() {
            executed = []
        }
    }

    property var dbg: QtObject {
        property var logs: []
        function log(msg, err) { logs.push({ msg: msg, err: Boolean(err) }) }
    }

    property var main: QtObject {
        property string logDir: "/tmp/aptupdate-export-logdir"
        property string osId: "ubuntu"
        property string osIdLike: "debian"
        property bool hasSystemdScope: false
        property string tApt: "1"
        property string tSnap: "1"
        property string tFlatpak: "0"
        property string listApt: ""
        property string listSnap: ""
        property string listFlatpak: ""
        property string lastCheckTime: "2026-11-13 10:00"
        property bool isChecking: false
        property bool isInstalling: false
        property bool isOnUpdate: false
        property bool isOnDebug: false
        property bool isUpdatingAll: false
        property bool hasError: false
        property bool updateError: false
        property bool hasCheckedOnce: true
        property bool isStartupDelaying: false
        property bool isPkgManagerBusy: false
        property bool lockBlockedUpdate: false
        property bool expanded: false
        property bool isPrewarmed: false
        property bool rebootRequired: true
        property bool releaseUpgradeAvailable: false
        property string releaseUpgradeVersion: ""
        property bool isConnected: true
        property string lastErrorMessage: ""
        property var repoErrors: ({ apt: false, snap: false, flatpak: false })
        property var activeUpdateJobs: ({})
        property bool enableSnapUpdates: PlasmoidMod.Plasmoid.configuration.enableSnapUpdates
        property bool enableFlatpakUpdates: PlasmoidMod.Plasmoid.configuration.enableFlatpakUpdates
        property bool hasSnap: PlasmoidMod.Plasmoid.configuration.hasSnap
        property bool hasFlatpak: PlasmoidMod.Plasmoid.configuration.hasFlatpak
        property var registeredJobs: []
        readonly property var startupDelayTimer: null

        function canUpdateAll() { return true }
        function canUpdate(repo) { return true }
        function canUpdatePackage(repo, pkg, appId) { return true }
        function isPackageBusy(repo, pkg, appId) { return false }
        function clearPendingRetries() {}
        function clearRepoErrors() {}
        function hasUpdate() { return (parseInt(tApt, 10) || 0) > 0 }
        function refreshAll() {}
        function abortUpdate() {}
        function isHelperCommand(s) { return false }
        function registerUpdateJob(c, type, repo, pkg, appId, branch) {
            registeredJobs.push({ cmd: c, type: type, repo: repo, pkg: pkg, appId: appId, branch: branch })
        }
    }

    property var updater: null

    function findActionByText(item, fragment) {
        if (!item) return null
        if (item.actions && item.actions.length !== undefined) {
            for (var i = 0; i < item.actions.length; i++) {
                var act = item.actions[i]
                if (act && act.text && String(act.text).indexOf(fragment) !== -1) {
                    return act
                }
            }
        }
        var lists = []
        if (item.children) lists.push(item.children)
        if (item.contentData) lists.push(item.contentData)
        for (var l = 0; l < lists.length; l++) {
            var arr = lists[l]
            for (var j = 0; j < arr.length; j++) {
                var found = findActionByText(arr[j], fragment)
                if (found) return found
            }
        }
        return null
    }

    TestCase {
        name: "ExportCommands"
        function test_export() {
            var cfg = PlasmoidMod.Plasmoid.configuration
            cfg.hasSnap = true
            cfg.hasFlatpak = true
            cfg.hasNala = true
            cfg.useNala = true
            cfg.enableSnapUpdates = true
            cfg.enableFlatpakUpdates = true
            cfg.silentUpdate = true
            cfg.includePhasedUpdates = false
            cfg.notCloseCommand = true
            cfg.termNoCloseCmd = "sh -c"
            cfg.termNoCloseSuffix = "; echo DONE"

            var uComp = Qt.createComponent(Qt.resolvedUrl("../../tozhax.aptupdate.plasmoid/contents/service/Updater.qml"))
            compare(uComp.status, Component.Ready, uComp.errorString())
            var u = uComp.createObject(root)
            verify(u !== null)
            root.updater = u

            var fComp = Qt.createComponent(Qt.resolvedUrl("../../tozhax.aptupdate.plasmoid/contents/ui/Full.qml"))
            compare(fComp.status, Component.Ready, fComp.errorString())
            var f = fComp.createObject(root, { width: 400, height: 500 })
            verify(f !== null)

            cmd.reset()
            var restartAct = findActionByText(f, "Restart")
            verify(restartAct !== null)
            restartAct.trigger()
            console.log("EXPORT_CMD|reboot|" + JSON.stringify(cmd.executed[0] || ""))

            var silentWrapErr = u.buildSilentWrapper("apt_empty_test.log", "exit 7", "Test fail")
            console.log("EXPORT_CMD|silent_empty_fail|" + JSON.stringify(silentWrapErr))

            var silentAptSnap = u.getEffectiveSilentUpdateCommand(true, true, false)
            console.log("EXPORT_CMD|silent_apt_snap|" + JSON.stringify(silentAptSnap))

            var silentAptOnly = u.getEffectiveSilentUpdateCommand(true, false, false)
            console.log("EXPORT_CMD|silent_apt_only|" + JSON.stringify(silentAptOnly))

            var termNotClose = u.buildTerminalCommand("false")
            console.log("EXPORT_CMD|term_notclose_fail|" + JSON.stringify(termNotClose))

            var flatpakListCmd = u.getListFlatpakCmd()
            console.log("EXPORT_CMD|list_flatpak|" + JSON.stringify(flatpakListCmd))

            cmd.reset()
            u.checkLock()
            console.log("EXPORT_CMD|check_lock|" + JSON.stringify(cmd.executed[0] || ""))

            console.log("EXPORT_CMD|connectivity|" + JSON.stringify(u.connectivityCmd))

            cmd.reset()
            u.sendNotify("Alert Title", "Alert Body", "dialog-error", "critical")
            console.log("EXPORT_CMD|send_notify|" + JSON.stringify(cmd.executed[0] || ""))

            console.log("EXPORT_CMD|count_apt|" + JSON.stringify(CmdBuilder.buildCountArchCmd(false)))
            console.log("EXPORT_CMD|list_apt|" + JSON.stringify(CmdBuilder.buildListArchCmd(false)))

            cfg.hasSnap = true
            cfg.enableSnapUpdates = true
            console.log("EXPORT_CMD|list_snap|" + JSON.stringify(u.getListSnapCmd()))

            cmd.reset()
            u.sendNotify("-u", "--urgency=critical", "dialog-warning", "critical")
            console.log("EXPORT_CMD|send_notify_dash|" + JSON.stringify(cmd.executed[0] || ""))

            var silentAllThree = u.getEffectiveSilentUpdateCommand(true, true, true, "", "aptupdate_all_pk_fp.log", "")
            console.log("EXPORT_CMD|silent_all_three|" + JSON.stringify(silentAllThree))

            var silentPgidWrap = u.buildSilentWrapper("pgid_test.log", "sleep 20", "Test PGID", "", "/tmp/ignored/test.pgid")
            console.log("EXPORT_CMD|silent_pgid_wrap|" + JSON.stringify(silentPgidWrap))
            console.log("EXPORT_CMD|kill_pgid_cmd|" + JSON.stringify(CmdBuilder.buildSafeKillPgidAndRemoveCmd(["__RUNTIME_DIR__/aptupdate/test.pgid"])))

            cfg.notCloseCommand = true
            cfg.termNoCloseCmd = "konsole --noclose -e"
            cfg.termNoCloseSuffix = "; exec $SHELL"
            var termExecShell = u.buildTerminalCommand("false", "/tmp/ignored/term_rc_exec", "", "")
            console.log("EXPORT_CMD|term_exec_shell|" + JSON.stringify(termExecShell))

            cfg.notCloseCommand = false
            cfg.termCmd = "sh -c"
            var termPauseFail = u.buildTerminalCommand("exit 7", "", "", "")
            console.log("EXPORT_CMD|term_pause_fail|" + JSON.stringify(termPauseFail))

            var termSymlinkDir = CmdBuilder.buildTerminalCommand({
                innerCmd: "true",
                notCloseCommand: true,
                termCmd: "sh -c",
                termNoCloseCmd: "sh -c",
                termNoCloseSuffix: "",
                errPrompt: "err",
                logDir: "/__SYMLINK_LOGDIR__",
                rcFile: "/__SYMLINK_LOGDIR__/term_rc_sym",
                useScope: false
            })
            console.log("EXPORT_CMD|term_symlink_logdir|" + JSON.stringify(termSymlinkDir))

            console.log("EXPORT_CMD|safe_read_payload|" + JSON.stringify(CmdBuilder.buildSafeReadAndRemoveCmd("__PAYLOAD_DIR__/x\"$(touch pwned_read)\"y.txt")))
            console.log("EXPORT_CMD|safe_remove_payload|" + JSON.stringify(CmdBuilder.buildSafeRemoveCmd("__PAYLOAD_DIR__/x\"$(touch pwned_rm)\"y.txt")))

            console.log("EXPORT_CMD|apt_index_probe|" + JSON.stringify(CmdBuilder.buildAptIndexProbeCmd("__STAMP_PATH__", "__LISTS_DIR__")))

            var bigPayloadArr = []
            for (var bi = 0; bi < 4500; bi++) {
                bigPayloadArr.push("pkg-" + bi + "'quote' 1.0 -> 2.0 üñîçødé")
            }
            var bigPayloadStr = JSON.stringify({ listApt: bigPayloadArr.join("\n"), lastNotifiedReleaseUpgradeVersion: "26.04" })
            var chunkPlan = CmdBuilder.buildCacheWriteCommands("__CACHE_DIR__", "__CACHE_DIR__/cache.json", bigPayloadStr, "seam1")
            console.log("EXPORT_CMD|chunked_cache_expected|" + JSON.stringify(bigPayloadStr))
            console.log("EXPORT_CMD|chunked_cache_cmds|" + JSON.stringify(chunkPlan.commands))

            var missingTermScoped = CmdBuilder.buildTerminalCommand({
                innerCmd: "true",
                notCloseCommand: false,
                termCmd: "nonexistent-term-bin-xyz -e bash -c",
                termNoCloseCmd: "",
                termNoCloseSuffix: "",
                errPrompt: "err",
                logDir: "/__LOG_DIR__",
                rcFile: "",
                unitName: "aptupdate-missing-term-test",
                useScope: true
            })
            console.log("EXPORT_CMD|missing_term_scoped|" + JSON.stringify(missingTermScoped))

            var atomicNotCloseCmd = CmdBuilder.buildTerminalCommand({
                innerCmd: "sleep 0.25; exit 0",
                notCloseCommand: true,
                termCmd: "sh -c",
                termNoCloseCmd: "sh -c",
                termNoCloseSuffix: "; sleep 0.6",
                errPrompt: "err",
                logDir: "/__LOG_DIR__",
                rcFile: "/__LOG_DIR__/atomic_rc_test",
                useScope: false
            })
            console.log("EXPORT_CMD|atomic_notclose_cmd|" + JSON.stringify(atomicNotCloseCmd))

            console.log("EXPORT_CMD|list_fwupd|" + JSON.stringify(CmdBuilder.buildListFwupdCmd()))
            console.log("EXPORT_CMD|fwupd_guidance_discover|" + JSON.stringify(CmdBuilder.buildFwupdGuidanceCmd({
                preferTerminal: false,
                termCmd: "konsole -e bash -c",
                guidancePrompt: "Run sudo fwupdmgr update",
                closePrompt: "Press Enter"
            })))
            console.log("EXPORT_CMD|fwupd_guidance_terminal|" + JSON.stringify(CmdBuilder.buildFwupdGuidanceCmd({
                preferTerminal: true,
                termCmd: "konsole -e bash -c",
                guidancePrompt: "Run sudo fwupdmgr update",
                closePrompt: "Press Enter"
            })))
            console.log("EXPORT_CMD|fwupd_guidance_missing|" + JSON.stringify(CmdBuilder.buildFwupdGuidanceCmd({
                preferTerminal: false,
                termCmd: "nonexistent-fwupd-term-xyz -e bash -c",
                guidancePrompt: "Run sudo fwupdmgr update",
                closePrompt: "Press Enter"
            })))
            console.log("EXPORT_CMD|fwupd_guidance_dash_term|" + JSON.stringify(CmdBuilder.buildFwupdGuidanceCmd({
                preferTerminal: true,
                termCmd: "-p bash -c",
                guidancePrompt: "Run sudo fwupdmgr update",
                closePrompt: "Press Enter"
            })))
            var singleCachePlan = CmdBuilder.buildCacheWriteCommands("__CACHE_DIR__", "__CACHE_DIR__/cache.json", '{"tApt":"0"}', "single1")
            console.log("EXPORT_CMD|single_cache_write|" + JSON.stringify(singleCachePlan.commands[0] || ""))

            var silentDedupEnvCheck = CmdBuilder.buildSilentWrapper(
                "",
                "m58_dedup_env.log",
                "if env | grep -qE '^(__pipe|__pg_cmd)='; then echo LEAKED_ENV >&2; exit 42; fi; printf '%s\\n' 'literal $NOT_EXPANDED `uname`'",
                "Install 'safe' $updates $(id)",
                "",
                false,
                ""
            )
            console.log("EXPORT_CMD|silent_dedup_env|" + JSON.stringify(silentDedupEnvCheck))

            var silentPgidEnvCheck = CmdBuilder.buildSilentWrapper(
                "",
                "m58_pgid_env.log",
                "if env | grep -qE '^(__pipe|__pg_cmd)='; then echo LEAKED_ENV >&2; exit 42; fi; printf '%s\\n' 'literal $NOT_EXPANDED `uname`'",
                "Install 'safe' $updates",
                "",
                false,
                "/tmp/ignored/m58_env.pgid"
            )
            console.log("EXPORT_CMD|silent_pgid_env|" + JSON.stringify(silentPgidEnvCheck))

            var silentScopedEnvCheck = CmdBuilder.buildSilentWrapper(
                "",
                "m58_scoped_env.log",
                "if env | grep -qE '^(__pipe|__pg_cmd)='; then echo LEAKED_ENV >&2; exit 42; fi; printf '%s\\n' 'literal $NOT_EXPANDED `uname`'",
                "Install 'safe' $updates $(id)",
                "aptupdate-job-m58-scope",
                true,
                ""
            )
            console.log("EXPORT_CMD|silent_scoped_env|" + JSON.stringify(silentScopedEnvCheck))

            var silentSnapOnly = u.getEffectiveSilentUpdateCommand(false, true, false, "", "aptupdate_snap_only.log", "")
            console.log("EXPORT_CMD|silent_snap_only|" + JSON.stringify(silentSnapOnly))

            var silentAptFlatpak = u.getEffectiveSilentUpdateCommand(true, false, true, "", "aptupdate_apt_fp.log", "")
            console.log("EXPORT_CMD|silent_apt_flatpak|" + JSON.stringify(silentAptFlatpak))

            var silentAllThreePgid = u.getEffectiveSilentUpdateCommand(true, true, true, "", "aptupdate_all3_pgid.log", "/tmp/ignored/all3.pgid")
            console.log("EXPORT_CMD|silent_all_three_pgid|" + JSON.stringify(silentAllThreePgid))
            console.log("EXPORT_CMD|kill_all3_pgid_cmd|" + JSON.stringify(CmdBuilder.buildSafeKillPgidAndRemoveCmd(["__RUNTIME_DIR__/aptupdate/all3.pgid"])))

            var silentFlatpakOnly = u.getEffectiveSilentUpdateCommand(false, false, true, "", "aptupdate_fp_only.log", "")
            console.log("EXPORT_CMD|silent_flatpak_only|" + JSON.stringify(silentFlatpakOnly))

            var silentSingleFlatpak = u.buildSilentWrapper("aptupdate_fp_one.log", CmdBuilder.buildSilentFlatpakStep("org.example.App//stable"), "Installing org.example.App//stable", "", "")
            console.log("EXPORT_CMD|silent_single_flatpak|" + JSON.stringify(silentSingleFlatpak))

            console.log("EXPORT_CMD|apt_refresh|" + JSON.stringify(CmdBuilder.buildAptRefreshCmd({
                maxAgeMinutes: 60,
                stampDir: "/__STATE_DIR__",
                stampPath: "__STAMP_PATH__",
                listsDir: "__LISTS_DIR__"
            })))

            console.log("EXPORT_CMD|term_default_multi|" + JSON.stringify(CmdBuilder.buildTerminalCommand({
                innerCmd: CmdBuilder.buildEffectiveUpdateCmd({ aptCount: 1, snapCount: 1, flatpakCount: 1, enableSnapUpdates: true, hasSnap: true, enableFlatpakUpdates: true, hasFlatpak: true }),
                termCmd: "faketerm -e zsh -c",
                logDir: "/__LOG_DIR__",
                rcFile: "/__LOG_DIR__/rc36"
            })))
            console.log("EXPORT_CMD|term_release_upgrade|" + JSON.stringify(CmdBuilder.buildTerminalCommand({
                innerCmd: "sudo do-release-upgrade",
                termCmd: "faketerm -e bash -c",
                errPrompt: "CLOSE36",
                alwaysPause: true,
                logDir: "/__LOG_DIR__",
                rcFile: "/__LOG_DIR__/rc36"
            })))

            for (const widget of ["7", "8"]) {
                console.log("EXPORT_CMD|notify_shared_" + widget + "|" + JSON.stringify(CmdBuilder.buildSharedNotifyCmd("System Updates", "3 updates available: it's 3 APT", "x", "normal", "/__STATE_DIR__", widget, "vim 2")))
            }
            console.log("EXPORT_CMD|notify_shared_other|" + JSON.stringify(CmdBuilder.buildSharedNotifyCmd("System Updates", "3 updates available: it's 3 APT", "x", "normal", "/__STATE_DIR__", "8", "vim 3")))
            console.log("EXPORT_CMD|cache_read|" + JSON.stringify(CmdBuilder.buildCacheReadCmd("/__STATE_DIR__/7.cache.json", "/__STATE_DIR__/cache.json")))
            console.log("EXPORT_CMD|results_clean|" + JSON.stringify(CmdBuilder.buildCleanOldResultsCmd("/__STATE_DIR__", "7")))
            console.log("EXPORT_CMD|job_log_read|" + JSON.stringify(CmdBuilder.buildReadJobLogCmd("/__STATE_DIR__", "7_100_1")))

            f.destroy()
            u.destroy()
        }
    }
}
