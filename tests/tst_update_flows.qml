import QtQuick
import QtQuick.Layouts
import QtTest
import org.kde.kirigami as Kirigami
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasmoid as PlasmoidMod
import org.kde.plasma.plasma5support as P5S
import "mocks/org/kde/plasma/plasmoid" as MockCfg
import "../tozhax.aptupdate.plasmoid/contents/service/CommandBuilder.js" as CmdBuilder

// Runs main.qml with its real services against a scripted command engine.
// A command that no rule below knows fails the test, so a wrong or malformed command cannot pass as a success.
Item {
    id: harness
    width: 480
    height: 520

    function i18n(text) {
        var out = String(text)
        for (var i = 1; i < arguments.length; i++) out = out.replace("%" + i, String(arguments[i]))
        return out
    }
    function i18np(singular, plural, count) {
        var out = (Number(count) === 1) ? String(singular) : String(plural)
        for (var i = 2; i < arguments.length; i++) out = out.replace("%" + (i - 1), String(arguments[i]))
        return out
    }
    function i18nc(ctx, text) { return i18n(text) }

    // The settings pages read the running widget's configuration
    property QtObject plasmoid: QtObject {
        property var configuration: tc.env ? tc.env.cfg : null
        property int formFactor: 2
    }

    Component {
        id: configFactory
        MockCfg.ConfigDefaults {}
    }

    TestCase {
        id: tc
        name: "UpdateFlows"
        when: windowShown

        property var env: null
        property var unknown: []
        readonly property var log: P5S.DataSourceRegistry

        // Replies in order; the first rule whose text occurs in the command wins.
        readonly property var baseRules: [
            ["notify-send", { stdout: "" }],
            ["debug.log", { stdout: "" }],
            ["-mtime +0 -delete", { stdout: "" }],
            ["cache.json", { stdout: "" }],
            ["rm -f \"$f\"", { stdout: "" }],
            ["system-sources-refresh", { stdout: "fresh: last refresh 60s ago\n" }],
            ["command -v snap ", { stdout: "1\n" }],
            ["command -v flatpak ", { stdout: "1\n" }],
            ["command -v fwupdmgr ", { stdout: "0\n" }],
            ["command -v nala ", { stdout: "0\n" }],
            ["--scope --quiet -- true", { stdout: "1\n" }],
            ["/etc/os-release", { stdout: "ID=ubuntu\n" }],
            ["update-success-stamp", { stdout: String(Math.floor(Date.now() / 1000) - 60) + "\n" }],
            ["ip -o route get", { stdout: "1\n" }],
            ["lock-frontend", { stdout: "0\n" }],
            ["reboot-required", { stdout: "0\n" }],
            ["release-upgrade-available", { stdout: "" }],
            ["list-units", { stdout: "" }],
            ["systemctl --user stop", { stdout: "" }],
            ["apt-get -s", { stdout: "" }],
            ["snap refresh --list", { stdout: "" }],
            ["flatpak remote-ls", { stdout: "" }]
        ]

        function reply(src, rules) {
            for (var i = 0; i < rules.length; i++) {
                if (src.indexOf(rules[i][0]) === -1) continue
                var r = rules[i][1]
                return (typeof r === "function") ? r(src) : Object.assign({ exitCode: 0 }, r)
            }
            return null
        }

        function start(config, rules) {
            log.reset()
            unknown = []
            var cfg = configFactory.createObject(harness, Object.assign({ startupCheckMode: 0, hasSnap: true, hasFlatpak: true }, config))
            PlasmoidMod.PlasmoidHarness.setConfiguration(cfg)
            log.handler = function(src) {
                var r = tc.reply(src, rules || []) || tc.reply(src, tc.baseRules)
                if (!r) tc.unknown.push(src)
                return r || { exitCode: 99 }
            }
            var comp = Qt.createComponent(Qt.resolvedUrl("../tozhax.aptupdate.plasmoid/contents/ui/main.qml"))
            compare(comp.status, Component.Ready, comp.errorString())
            env = { main: comp.createObject(harness), cfg: cfg }
            wait(40)
            log.history = []
            return env.main
        }

        function init() {
            failOnWarning(/Binding loop|TypeError|ReferenceError|Cannot assign|Unable to assign/)
        }

        function cleanup() {
            var bad = unknown
            unknown = []
            if (env) {
                env.main.destroy()
                env.cfg.destroy()
                env = null
            }
            log.reset()
            compare(bad.join("\n"), "", "Commands without a scripted reply")
        }

        function sent(text) {
            return log.history.map(function(h) { return h.source }).filter(function(s) { return s.indexOf(text) !== -1 })
        }

        function timerNamed(name) {
            var hits = [].concat(Array.from(env.main.data)).filter(function(o) { return o && o.objectName === name })
            compare(hits.length, 1, "Timer " + name + " must exist")
            return hits[0]
        }

        // --- Terminal updates -------------------------------------------------------------------------------------

        function test_default_terminal_reports_the_inner_result_data() {
            return [
                { tag: "declined", rc: "1\n", outer: 0, error: true, text: "declined or did not start (exit code 1)", declined: true },
                { tag: "failure", rc: "100\n", outer: 0, error: true, text: "exit code 100" },
                { tag: "success", rc: "0\n", outer: 0, error: false, text: "" },
                { tag: "no result, terminal ok", rc: "", outer: 0, error: false, text: "" },
                { tag: "no result, terminal failed", rc: "", outer: 3, error: true, text: "exit code 3" }
            ]
        }
        function test_default_terminal_reports_the_inner_result(data) {
            var m = start({ notCloseCommand: false }, [
                ["aptupdate_rc_", function(src) { return { exitCode: src.indexOf("konsole") !== -1 ? data.outer : 0, stdout: src.indexOf("konsole") !== -1 ? "" : data.rc } }]
            ])
            m.tApt = "1"
            m.updaterService.launchGroupUpdate("apt")
            verify(!m.hasPendingRcPollJobs, "A terminal that closes by itself needs no polling")
            wait(80)
            compare(m.updateErrors.apt, data.error)
            if (data.error) verify(m.lastErrorMessage.indexOf(data.text) !== -1, m.lastErrorMessage)
            else compare(m.lastErrorMessage, "")
            compare(sent("Update Failed").length, data.error && !data.declined ? 1 : 0)
            compare(sent("-u normal").filter(function(c) { return c.indexOf("Update Not Completed") !== -1 }).length, data.declined ? 1 : 0)
            verify(!m.isInstalling)
            verify(sent("apt-get -s").length >= 1, "The list must be checked again")
        }

        function test_exit_code_one_means_declined_only_for_apt_data() {
            return [
                { tag: "apt", config: {}, one: false, declined: true },
                { tag: "nala", config: { useNala: true, hasNala: true }, one: false, declined: false },
                { tag: "custom command", config: { updateCommandOne: "my-updater" }, one: true, declined: false }
            ]
        }
        function test_exit_code_one_means_declined_only_for_apt(data) {
            var m = start(data.config, [["konsole", {}], ["aptupdate_rc_", { stdout: "1\n" }], ["command -v nala ", { stdout: data.config.hasNala ? "1\n" : "0\n" }]])
            if (data.one) m.updaterService.launchOneUpdate("vim", "apt", "vim")
            else m.updaterService.launchGroupUpdate("apt")
            wait(80)
            verify(m.updateErrors.apt)
            compare(sent("Update Not Completed").length, data.declined ? 1 : 0)
            compare(sent("Update Failed").length, data.declined ? 0 : 1)
        }

        function test_terminal_update_all_blames_only_the_failed_source() {
            var m = start({}, [
                ["konsole", { stdout: "" }],
                ["aptupdate_rc_", { stdout: "2\n" }]
            ])
            m.tApt = "1"
            m.tSnap = "1"
            m.tFlatpak = "1"
            m.updaterService.launchUpdate()
            var c = sent("konsole")[0]
            verify(c.indexOf("(sudo apt -o DPkg::Lock::Timeout=10 update && sudo apt -o DPkg::Lock::Timeout=10 upgrade) || err=$((err | 1))") !== -1, c)
            verify(c.indexOf("(sudo snap refresh) || err=$((err | 2)); (flatpak update -y) || err=$((err | 4)); (exit $err)") !== -1, c)
            wait(80)
            compare(JSON.stringify(m.updateErrors), JSON.stringify({ apt: false, snap: true, flatpak: false }))
            verify(m.lastErrorMessage.indexOf("Update failed for: Snap") !== -1, m.lastErrorMessage)
            m.tSnap = "1"
            log.handler = function(src) { return reply(src, [["konsole", {}], ["aptupdate_rc_", { stdout: "0\n" }]]) || reply(src, baseRules) }
            m.updaterService.launchGroupUpdate("snap")
            wait(80)
            verify(!m.hasError, "A later success of the same source must clear its error")
        }

        function test_group_commands_data() {
            return [
                { tag: "terminal apt", silent: false, repo: "apt", expect: "( sudo apt -o DPkg::Lock::Timeout=10 update && sudo apt -o DPkg::Lock::Timeout=10 upgrade )" },
                { tag: "terminal apt phased", silent: false, phased: true, repo: "apt", expect: "( sudo apt -o DPkg::Lock::Timeout=10 update && sudo apt -o DPkg::Lock::Timeout=10 -o APT::Get::Always-Include-Phased-Updates=true upgrade )" },
                { tag: "terminal snap", silent: false, repo: "snap", expect: "( sudo snap refresh )" },
                { tag: "terminal flatpak", silent: false, repo: "flatpak", expect: "( flatpak update -y )" },
                { tag: "silent apt", silent: true, repo: "apt", expect: " upgrade -yq --with-new-pkgs ) || exit 1" },
                { tag: "silent snap", silent: true, repo: "snap", expect: "( snap refresh ) || exit 1" }
            ]
        }
        function test_group_commands(data) {
            var m = start({ silentUpdate: data.silent, includePhasedUpdates: Boolean(data.phased) }, [["aptupdate-job-", { hold: true }]])
            m.updaterService.launchGroupUpdate(data.repo)
            var c = sent("aptupdate-job-")[0]
            verify(c.indexOf(data.expect) !== -1, c)
            compare(c.indexOf("pkexec") !== -1, data.silent)
            var others = ["apt", "snap", "flatpak"].filter(function(r) { return r !== data.repo })
            var verbs = { apt: "apt-get", snap: "snap refresh", flatpak: "flatpak update" }
            if (data.silent) others.forEach(function(r) { compare(c.indexOf(verbs[r]), -1, "Must not run " + verbs[r]) })
            verify(c.indexOf("aptupdate-job-" + (data.silent ? "silent" : "term") + "-") !== -1, "The unit name carries the job kind")
        }

        // --- Silent updates ---------------------------------------------------------------------------------------

        function test_pkexec_failure_is_cleared_by_a_successful_retry() {
            var fail = true
            var m = start({ silentUpdate: true }, [
                ["cat \"$f\"", { stdout: "[PKEXEC_FAILED] code=127\n" }],
                ["aptupdate-job-silent-", function() { return { exitCode: fail ? 1 : 0 } }]
            ])
            m.updaterService.launchGroupUpdate("apt")
            wait(80)
            compare(JSON.stringify(m.updateErrors), JSON.stringify({ apt: true, snap: false, flatpak: false }))
            compare(m.genericUpdateErrorMessage, "")
            compare(m.lastErrorMessage.split("pkexec exit code 127").length, 2, "The failure is shown once: " + m.lastErrorMessage)
            compare(m.lastErrorMessage.indexOf("An error occurred"), -1, "The first generic message must be replaced")
            fail = false
            m.updaterService.launchGroupUpdate("apt")
            wait(80)
            verify(!m.hasError, "Left over: " + m.lastErrorMessage)
        }

        function test_pkexec_failure_never_blames_flatpak() {
            var m = start({ silentUpdate: true }, [
                ["cat \"$f\"", { stdout: "[PKEXEC_FAILED] code=127\n" }],
                ["aptupdate-job-silent-", { exitCode: 1 }]
            ])
            m.tApt = "1"
            m.tFlatpak = "1"
            m.updaterService.launchUpdate()
            wait(80)
            compare(JSON.stringify(m.updateErrors), JSON.stringify({ apt: true, snap: false, flatpak: false }))
        }

        function test_silent_result_notifications_data() {
            return [
                { tag: "cancelled", exit: 126, failed: "", text: "" },
                { tag: "success", exit: 0, failed: "", text: "All system updates were installed successfully." },
                { tag: "APT skipped", exit: 0, failed: "apt", text: "Skipped because the last check failed: APT" },
                { tag: "Snap skipped", exit: 0, failed: "snap", text: "Skipped because the last check failed: Snap" },
                { tag: "Flatpak skipped", exit: 0, failed: "flatpak", text: "Skipped because the last check failed: Flatpak" }
            ]
        }
        function test_silent_result_notifications(data) {
            var m = start({ silentUpdate: true, notifyOnSilentUpdate: true }, [["aptupdate-job-silent-", { exitCode: data.exit }]])
            m.tApt = "1"
            m.tSnap = "1"
            if (data.failed) m.setCheckError(data.failed, true, "mirror down")
            m.updaterService.launchUpdate()
            wait(60)
            var notes = sent("notify-send").filter(function(s) { return s.indexOf("System Updates") !== -1 })
            compare(notes.length, data.text ? 1 : 0, notes.join("\n"))
            if (data.text) verify(notes[0].indexOf(data.text) !== -1, notes[0])
            verify(!m.updateError)
        }

        // --- Distribution upgrade ---------------------------------------------------------------------------------

        function test_release_upgrade_success_is_quiet_data() {
            return [{ tag: "finished", rc: "0\n" }, { tag: "no result", rc: "" }]
        }
        function test_release_upgrade_success_is_quiet(data) {
            var m = start({}, [["konsole", {}], ["aptupdate_rc_", { stdout: data.rc }]])
            m.updaterService.launchReleaseUpgrade()
            wait(60)
            verify(sent("cat \"$f\"").length >= 1, "Premise: the result was read")
            verify(!m.helperError)
            compare(sent("Upgrade Error").length, 0)
        }

        function test_release_upgrade_failure_is_reported_and_survives_cancel() {
            var m = start({ silentUpdate: true }, [
                ["do-release-upgrade", { hold: true }],
                ["aptupdate_rc_", { stdout: "1\n" }],
                ["aptupdate-job-silent-", { hold: true }]
            ])
            m.updaterService.launchReleaseUpgrade()
            var c = sent("do-release-upgrade")[0]
            verify(c.indexOf("konsole -e bash -c") === 0, c)
            compare(c.indexOf("aptupdate-job-"), -1, "Must not look like an update job")
            m.updaterService.launchGroupUpdate("snap")
            m.abortUpdate()
            wait(30)
            verify(log.pendingList().some(function(s) { return s.indexOf("do-release-upgrade") !== -1 }), "Cancelling an update must not close the upgrade terminal")
            verify(!m.helperError)
            log.completeMatching("do-release-upgrade", 0, "", "")
            wait(60)
            verify(m.helperError)
            verify(m.lastErrorMessage.indexOf("did not complete (exit code 1)") !== -1, m.lastErrorMessage)
        }

        // --- When a check runs ------------------------------------------------------------------------------------

        readonly property int minute: 60000

        function test_periodic_check_follows_the_configured_interval_data() {
            return [
                { tag: "30 minutes", unit: 0, value: 30, ms: 30 * minute },
                { tag: "2 hours", unit: 1, value: 2, ms: 120 * minute },
                { tag: "1 day", unit: 2, value: 1, ms: 1440 * minute }
            ]
        }
        function test_periodic_check_follows_the_configured_interval(data) {
            var m = start({ updateInterval: data.value, updateIntervalUnit: data.unit })
            var t = timerNamed("checkTimer")
            verify(t.running && t.repeat, "Without this timer the widget never checks by itself")
            compare(t.interval, minute)
            m.startedMs = Date.now() - 20 * 1440 * minute
            m.lastCheckAttemptMs = Date.now() - data.ms + minute
            t.triggered()
            compare(sent("apt-get -s").length, 0, "Not due yet")
            m.lastCheckAttemptMs = Date.now() - data.ms - 1000
            t.triggered()
            wait(40)
            compare(sent("apt-get -s").length, 1)
            t.triggered()
            wait(40)
            compare(sent("apt-get -s").length, 1, "The attempt itself restarts the interval")
        }

        function test_failed_checks_do_not_repeat_every_minute() {
            var m = start({ startupCheckMode: 0 }, [["apt-get -s", { exitCode: 100 }], ["ip -o route get", { stdout: "0\n" }]])
            m.startedMs = 1
            m.lastCheckAttemptMs = 1
            var t = timerNamed("checkTimer")
            t.triggered()
            wait(40)
            t.triggered()
            wait(40)
            compare(sent("apt-get -s").length, 1)
        }

        function test_overdue_check_without_startup_check_waits_ten_minutes() {
            var old = JSON.stringify({ tApt: "1", listApt: "a 1 -> 2 x", lastCheckIso: new Date(Date.now() - 3 * 1440 * minute).toISOString() })
            var m = start({ startupCheckMode: 0, updateInterval: 1, updateIntervalUnit: 2 }, [["cache.json", { stdout: old }]])
            var t = timerNamed("checkTimer")
            t.triggered()
            m.startedMs = Date.now() - 9 * minute
            t.triggered()
            compare(sent("apt-get -s").length, 0)
            m.startedMs = Date.now() - 10 * minute - 1000
            t.triggered()
            wait(40)
            compare(sent("apt-get -s").length, 1)
        }

        function test_clock_set_back_does_not_stop_checks() {
            var m = start({})
            m.startedMs = Date.now() + 1440 * minute
            m.lastCheckAttemptMs = Date.now() + 1440 * minute
            timerNamed("checkTimer").triggered()
            wait(40)
            compare(sent("apt-get -s").length, 1)
        }

        function test_startup_delay_runs_one_check_data() {
            return [{ tag: "refused update", launch: "all" }, { tag: "group update", launch: "group" }, { tag: "single update", launch: "one" }]
        }
        function test_startup_delay_runs_one_check(data) {
            var m = start({ startupCheckMode: 2, startupDelaySeconds: 1, silentUpdate: true }, [["aptupdate-job-silent-", {}]])
            verify(m.isStartupDelaying)
            if (data.launch === "all") m.updaterService.launchUpdate()
            if (data.launch === "group") m.updaterService.launchGroupUpdate("snap")
            if (data.launch === "one") m.updaterService.launchOneUpdate("fox", "snap", "fox")
            compare(sent("aptupdate-job-silent-").length, data.launch === "all" ? 0 : 1)
            verify(m.isStartupDelaying)
            tryVerify(function() { return sent("apt-get -s").length === 1 }, 3000)
        }

        function test_check_missed_during_an_update_runs_afterwards() {
            var m = start({ silentUpdate: true }, [["aptupdate-job-silent-", { hold: true }]])
            m.updaterService.launchGroupUpdate("snap")
            m.triggerAutoCheck()
            wait(30)
            compare(sent("apt-get -s").length, 0)
            log.completeMatching("aptupdate-job-silent-", 0, "", "")
            tryVerify(function() { return sent("apt-get -s").length === 1 }, 1000)
        }

        function test_enabling_a_source_during_a_check_checks_it_data() {
            return [{ tag: "snap", key: "enableSnapUpdates", cmd: "snap refresh --list" }, { tag: "flatpak", key: "enableFlatpakUpdates", cmd: "flatpak remote-ls" }]
        }
        function test_enabling_a_source_during_a_check_checks_it(data) {
            var config = {}
            config[data.key] = false
            var m = start(config, [["apt-get -s", { hold: true }]])
            m.refreshAll()
            wait(30)
            verify(m.isChecking)
            env.cfg[data.key] = true
            wait(10)
            compare(sent(data.cmd).length, 0)
            log.handler = function(src) { return reply(src, baseRules) }
            log.completeMatching("apt-get -s", 0, "", "")
            tryVerify(function() { return sent(data.cmd).length === 1 }, 1000)
        }

        function test_open_popup_defers_the_check_for_one_interval() {
            var m = start({ updateInterval: 30, updateIntervalUnit: 0 })
            m.expanded = true
            verify(m.popupOpen)
            m.triggerAutoCheck()
            wait(30)
            compare(sent("apt-get -s").length, 0)
            m.deferredSinceMs = Date.now() - 31 * minute
            m.triggerAutoCheck()
            wait(30)
            compare(sent("apt-get -s").length, 1, "A pinned popup must not stop checks for good")
            m.triggerAutoCheck()
            m.expanded = false
            wait(30)
            compare(sent("apt-get -s").length, 2, "Closing the popup runs the deferred check")
        }

        function test_desktop_widget_checks_and_notifies_although_expanded() {
            var m = start({ notifyOnUpdates: true }, [["apt-get -s", { stdout: "vim 1 -> 2 Ubuntu amd64\n" }], ["reboot-required", { stdout: "1\n" }]])
            m.formFactor = 0
            m.expanded = true
            m.previousTotal = 0
            verify(!m.popupOpen)
            m.triggerAutoCheck()
            tryVerify(function() { return sent("1 update available").length === 1 }, 3000)
            compare(m.tApt, "1")
            compare(sent("System Restart Required").length, 1)
        }

        // --- Offline, locks, cancel -------------------------------------------------------------------------------

        function test_check_runs_when_the_network_returns() {
            var online = false
            var m = start({}, [["ip -o route get", function() { return { exitCode: 0, stdout: online ? "1\n" : "0\n" } }]])
            var t = timerNamed("offlinePollTimer")
            verify(!t.running)
            m.startedMs = 1
            m.refreshAll()
            wait(40)
            verify(m.lastCheckOffline && t.running)
            log.history = []
            t.triggered()
            wait(40)
            compare(sent("apt-get -s").length, 0)
            online = true
            t.triggered()
            wait(60)
            verify(!m.lastCheckOffline && !t.running)
            compare(sent("apt-get -s").length, 1)
        }

        function test_offline_poll_cannot_take_over_the_probe_of_a_check() {
            var m = start({}, [["# offline-poll", { hold: true }]])
            m.lastCheckOffline = true
            timerNamed("offlinePollTimer").triggered()
            m.refreshAll()
            wait(60)
            verify(!m.connectivityProbePending && !m.isChecking)
            compare(sent("snap refresh --list").length, 1)
        }

        function test_lock_result_blocks_and_releases_apt() {
            var locked = true
            var m = start({}, [["lock-frontend", function() { return { exitCode: 0, stdout: locked ? "1\n" : "0\n" } }]])
            m.tApt = "1"
            verify(m.canUpdate("apt"))
            m.expanded = true
            wait(30)
            compare(sent("lock-frontend").length, 1, "Opening the popup looks for a running package manager")
            verify(!m.canUpdate("apt") && !m.canUpdateAll())
            verify(m.canUpdate("snap"))
            var poll = timerNamed("busyPollTimer")
            verify(poll.running)
            locked = false
            poll.triggered()
            wait(30)
            verify(m.canUpdate("apt"))
            var recheck = timerNamed("recheckTimer")
            verify(recheck.running, "The other package manager may have installed the updates")
            recheck.triggered()
            wait(30)
            compare(sent("apt-get -s").length, 1)
        }

        function test_lock_seen_during_a_check_data() {
            return [
                { tag: "foreign, at its start", start: "1\n", later: "", recheck: true },
                { tag: "its own PackageKit refresh", start: "0\n", later: "1\n", recheck: false }
            ]
        }
        function test_lock_seen_during_a_check(data) {
            var m = start({}, [["system-sources-refresh", { stdout: "" }], ["# check-start", { stdout: data.start }], ["apt-get -s", { hold: true }], ["lock-frontend", { hold: true }]])
            m.refreshAll()
            wait(30)
            verify(m.isChecking)
            if (data.later) {
                m.updaterService.checkLock()
                log.completeMatching("lock-frontend", 0, data.later, "")
            }
            verify(m.isPkgManagerBusy, "Premise: a lock was seen during the check")
            log.completeMatching("apt-get -s", 0, "", "")
            tryVerify(function() { return !m.isChecking }, 1000)
            log.completeMatching("lock-frontend", 0, "0\n", "")
            verify(!m.isPkgManagerBusy)
            compare(timerNamed("recheckTimer").running, data.recheck)
        }

        function test_manual_refresh_replaces_the_pending_recheck() {
            var m = start({ silentUpdate: true }, [["aptupdate-job-silent-", { hold: true }]])
            m.updaterService.launchGroupUpdate("snap")
            m.abortUpdate()
            var recheck = timerNamed("recheckTimer")
            verify(recheck.running)
            m.refreshAll()
            verify(!recheck.running, "One check is enough")
        }

        function test_recheck_missed_during_an_update_ignores_the_open_popup() {
            var m = start({ silentUpdate: true }, [["aptupdate-job-silent-", { hold: true }]])
            m.expanded = true
            m.updaterService.launchGroupUpdate("snap")
            timerNamed("recheckTimer").triggered()
            wait(20)
            compare(sent("apt-get -s").length, 0)
            log.completeMatching("aptupdate-job-silent-", 0, "", "")
            tryVerify(function() { return sent("apt-get -s").length === 1 }, 1000)
        }

        function test_cancel_stops_the_scope_and_rechecks() {
            var m = start({ silentUpdate: true }, [["aptupdate-job-silent-", { hold: true }]])
            m.updaterService.launchGroupUpdate("apt")
            var unit = sent("systemd-run")[0].match(/--unit='([^']+)'/)[1]
            log.handler = function(src) { return reply(src, baseRules) }
            m.abortUpdate()
            compare(sent("systemctl --user stop").join(), "systemctl --user stop --no-block '" + unit + ".scope' 2>/dev/null || true")
            compare(sent("may still finish").length, 1, "Root APT can go on after a cancel")
            var recheck = timerNamed("recheckTimer")
            verify(recheck.running)
            recheck.triggered()
            wait(30)
            compare(sent("apt-get -s").length, 1)
        }

        function test_cancelled_flatpak_update_does_not_go_on_data() {
            return [{ tag: "group" }, { tag: "all" }]
        }
        function test_cancelled_flatpak_update_does_not_go_on(data) {
            var m = start({ silentUpdate: true }, [["aptupdate-job-silent-", { hold: true }]])
            m.tFlatpak = "1"
            if (data.tag === "all") m.updaterService.launchUpdate()
            else m.updaterService.launchGroupUpdate("flatpak")
            verify(m.isInstalling)
            m.abortUpdate()
            compare(sent("Update operation was cancelled.").length, 1)
            compare(sent("may still finish").length, 0)
        }

        // --- Restarted plasmashell --------------------------------------------------------------------------------

        function test_launched_jobs_are_found_again_after_a_restart_data() {
            return [
                { tag: "silent", config: { silentUpdate: true }, tracked: true, file: "aptupdate_*_", content: "[FAILED] apt\n", error: "Update failed for: APT" },
                { tag: "terminal", config: {}, tracked: true, file: "aptupdate_rc_", content: "100\n", error: "exit code 100" },
                { tag: "kept-open terminal", config: { notCloseCommand: true }, tracked: false }
            ]
        }
        // The launcher names the unit and its files, the restarted widget has to recognise both.
        function test_launched_jobs_are_found_again_after_a_restart(data) {
            var m = start(data.config, [["aptupdate-job-", { hold: true }]])
            m.updaterService.launchGroupUpdate("apt")
            var launched = sent("aptupdate-job-")[0]
            var unit = launched.match(/--unit='([^']+)'/)[1]
            var nonce = unit.replace(/^aptupdate-job-[a-z]+-/, "")
            if (data.tag === "terminal") verify(launched.indexOf("aptupdate_rc_" + nonce) !== -1, "Premise: the result file carries the same id")
            if (data.tag === "silent") verify(launched.indexOf("_" + nonce + ".log") !== -1, "Premise: the log carries the same id")
            cleanup()
            var alive = true
            m = start(data.config, [
                ["list-units", function() { return { exitCode: 0, stdout: alive ? unit + ".scope loaded active running x\n" : "" } }],
                [String(data.file) + nonce, { stdout: data.content || "" }]
            ])
            compare(m.isInstalling, data.tracked)
            if (!data.tracked) return
            alive = false
            timerNamed("adoptedPollTimer").triggered()
            wait(80)
            verify(m.lastErrorMessage.indexOf(data.error) !== -1, m.lastErrorMessage)
        }

        function test_two_running_updates_after_a_restart() {
            var units = ["aptupdate-job-silent-main_1_1", "aptupdate-job-silent-main_1_2"]
            var m = start({}, [
                ["list-units", function() { return { exitCode: 0, stdout: units.map(function(u) { return u + ".scope loaded active running x\n" }).join("") } }],
                ["main_1_", { stdout: "" }]
            ])
            verify(m.adoptScanCmd.indexOf("--state=active,activating,deactivating ") !== -1, "A failed unit is listed for good and must not count as running")
            units = [units[1]]
            timerNamed("adoptedPollTimer").triggered()
            wait(40)
            verify(m.isInstalling && !m.canUpdate("flatpak"), "The second update is still running")
            compare(sent("apt-get -s").length, 0)
            units = []
            timerNamed("adoptedPollTimer").triggered()
            wait(60)
            verify(!m.isInstalling)
            compare(sent("apt-get -s").length, 1)
        }

        function test_update_from_before_the_restart_ends_during_a_check() {
            var alive = true
            var m = start({ startupCheckMode: 1 }, [
                ["list-units", function() { return alive ? { hold: true } : { exitCode: 0, stdout: "" } }],
                ["main_1_1", { stdout: "" }],
                ["apt-get -s", { hold: true }]
            ])
            log.completeMatching("list-units", 0, "aptupdate-job-silent-main_1_1.scope loaded active running x\n", "")
            verify(m.isChecking && m.isInstalling, "Premise: both run at once")
            alive = false
            timerNamed("adoptedPollTimer").triggered()
            wait(30)
            log.handler = function(src) { return reply(src, baseRules) }
            log.completeMatching("apt-get -s", 0, "", "")
            tryVerify(function() { return sent("snap refresh --list").length >= 1 && sent("apt-get -s").length === 1 }, 1000)
        }

        function test_failed_unit_query_does_not_end_a_running_update() {
            var fail = false
            var m = start({}, [["list-units", function() {
                return fail ? { exitCode: 1, stdout: "", stderr: "Failed to connect to bus" } : { exitCode: 0, stdout: "aptupdate-job-silent-main_1_1.scope loaded active running x\n" }
            }]])
            fail = true
            timerNamed("adoptedPollTimer").triggered()
            wait(40)
            verify(m.isInstalling)
            compare(sent(".log").length, 0, "The log of a running update must stay")
        }

        function test_running_update_is_tracked_after_a_restart_data() {
            return [
                { tag: "silent ok", unit: "aptupdate-job-silent-main_1_1", tracked: true, log: "", error: "" },
                { tag: "silent failed", unit: "aptupdate-job-silent-main_1_1", tracked: true, log: "[FAILED] apt\n", error: "Update failed for: APT" },
                { tag: "terminal failed", unit: "aptupdate-job-term-main_1_1", tracked: true, log: "100\n", error: "exit code 100" },
                { tag: "kept-open terminal", unit: "aptupdate-job-hold-main_1_1", tracked: false },
                { tag: "other widget", unit: "aptupdate-job-silent-9_1_1", tracked: false }
            ]
        }
        function test_running_update_is_tracked_after_a_restart(data) {
            var alive = true
            var m = start({}, [
                ["list-units", function() { return { exitCode: 0, stdout: alive ? data.unit + ".scope loaded active running x\n" : "" } }],
                ["main_1_1", { stdout: data.log || "" }]
            ])
            compare(m.isInstalling, data.tracked)
            compare(timerNamed("adoptedPollTimer").running, data.tracked)
            if (!data.tracked) return
            verify(!m.canUpdate("snap"), "A second update must not start next to it")
            verify(m.hasActiveTerminalUpdate, "Cancel must ask first")
            timerNamed("adoptedPollTimer").triggered()
            wait(30)
            verify(m.isInstalling)
            alive = false
            timerNamed("adoptedPollTimer").triggered()
            wait(80)
            verify(!m.isInstalling)
            compare(sent("apt-get -s").length, 1)
            compare(m.hasError, data.error !== "")
            if (data.error) verify(m.lastErrorMessage.indexOf(data.error) !== -1, m.lastErrorMessage)
        }

        function test_cancel_stops_an_update_from_before_the_restart() {
            var m = start({}, [["list-units", { stdout: "aptupdate-job-silent-main_1_1.scope loaded active running x\n" }]])
            m.abortUpdate()
            compare(sent("systemctl --user stop")[0].indexOf("'aptupdate-job-silent-main_1_1.scope'") !== -1, true)
            verify(!m.isInstalling)
        }

        // --- Errors, cache, notifications -------------------------------------------------------------------------

        function test_update_during_a_retry_keeps_the_failed_check_data() {
            return [{ tag: "group" }, { tag: "single" }]
        }
        function test_update_during_a_retry_keeps_the_failed_check(data) {
            var m = start({ retryMode: true, silentUpdate: true }, [["apt-get -s", { exitCode: 100, stderr: "mirror down" }], ["aptupdate-job-silent-", {}]])
            m.refreshAll()
            wait(60)
            verify(m.isRetrying)
            var retry = Array.from(m.data).filter(function(o) { return o && o.pendingJobs !== undefined })[0]
            verify(retry.running, "The retry must really be scheduled")
            verify(!m.checkErrors.apt)
            if (data.tag === "group") m.updaterService.launchGroupUpdate("snap")
            else m.updaterService.launchOneUpdate("fox", "snap", "fox")
            wait(80)
            verify(m.checkErrors.apt, "The APT list is still unverified")
            verify(m.lastErrorMessage.indexOf("mirror down") !== -1)
        }

        function test_failed_source_survives_a_restart() {
            var m = start({}, [["apt-get -s", { exitCode: 100 }]])
            m.refreshAll()
            wait(60)
            var write = sent("cache.XXXXXX")[0]
            verify(write.indexOf("/main.cache.json") !== -1, "Each widget has its own cache")
            var json = write.match(/\{"tApt".*?"\}/)[0]
            compare(JSON.parse(json).checkErrors.apt, true)
            cleanup()
            m = start({}, [["cache.json", { stdout: json }]])
            verify(m.checkErrors.apt && !m.checkErrors.snap)
            verify(m.hasError)
        }

        function test_cache_written_during_a_check_keeps_the_failed_sources_data() {
            return [{ tag: "failed", rule: { exitCode: 1 } }, { tag: "timed out", rule: { hold: true } }]
        }
        function test_cache_written_during_a_check_keeps_the_failed_sources(data) {
            var m = start({}, [["snap refresh --list", data.rule]])
            m.refreshAll()
            wait(60)
            if (data.rule.hold) Array.from(m.data).filter(function(o) { return o && o.interval === 45000 })[0].triggered()
            tryVerify(function() { return !m.isBusy && m.checkErrors.snap }, 1000)
            wait(60)
            log.history = []
            log.handler = function(src) { return reply(src, [["snap refresh --list", { hold: true }], ["release-upgrade-available", { stdout: "New release '26.10' available.\n" }]]) || reply(src, baseRules) }
            m.refreshAll()
            wait(60)
            verify(m.isChecking && !m.checkErrors.snap, "Premise: the running check has cleared the error")
            verify(sent("cache.XXXXXX")[0].indexOf('"snap":true') !== -1)
        }

        function test_single_source_check_does_not_postpone_the_full_one() {
            var full = Date.now() - 23 * 60 * minute
            var json = JSON.stringify({ tApt: "0", lastCheckIso: new Date().toISOString(), lastFullCheckMs: full })
            var m = start({ updateInterval: 1, updateIntervalUnit: 2 }, [["cache.json", { stdout: json }]])
            compare(m.lastCheckAttemptMs, full)
            m.updaterService.countSnap()
            tryVerify(function() { return sent("cache.XXXXXX").length === 1 }, 1000)
            verify(sent("cache.XXXXXX")[0].indexOf('"lastFullCheckMs":' + full) !== -1)
        }

        function test_fully_failed_check_survives_a_restart_data() {
            return [{ tag: "failed", rule: { exitCode: 100 } }, { tag: "timed out", rule: { hold: true } }]
        }
        function test_fully_failed_check_survives_a_restart(data) {
            var good = Date.now() - 2 * 60 * minute
            var known = {
                tApt: "2", tSnap: "1", tFlatpak: "1", tFwupd: "1",
                listApt: "a 1 -> 2 x\nb 1 -> 2 x\n", listSnap: "s\ts\tsnap\t1\t2\n", listFlatpak: "f\tf\tflatpak\t1\t2\n", listFwupd: "d\tD\tfwupd\t1\t2\n",
                lastCheckIso: new Date(good).toISOString(), lastFullCheckMs: good
            }
            var config = { hasFwupd: true, enableFwupdUpdates: true }
            var fwupd = ["command -v fwupdmgr ", { stdout: "1\n" }]
            var m = start(config, [fwupd, ["cache.json", { stdout: JSON.stringify(known) }]].concat(
                ["apt-get -s", "snap refresh --list", "flatpak remote-ls", "fwupdmgr get-updates"].map(function(c) { return [c, data.rule] })))
            m.refreshAll()
            wait(60)
            if (data.rule.hold) Array.from(m.data).filter(function(o) { return o && o.interval === 45000 })[0].triggered()
            wait(40)
            compare(sent("cache.XXXXXX").length, 1)
            var json = sent("cache.XXXXXX")[0].match(/\{"tApt".*?"\}/)[0]
            for (const key in known) compare(JSON.parse(json)[key], known[key], key)
            cleanup()
            m = start(config, [fwupd, ["cache.json", { stdout: json }]])
            verify(m.checkErrors.apt && m.checkErrors.snap && m.checkErrors.flatpak && m.checkErrors.fwupd && m.hasError, "The widget must not look healthy")
            compare(new Date(m.lastCheckIso).getTime(), good)
            compare(m.lastCheckAttemptMs, good, "After a restart the failed check is overdue, not done")
        }

        function test_failed_check_never_replaces_a_cache_it_has_not_read() {
            var m = start({ startupCheckMode: 1 }, [["cache.json", { hold: true }], ["release-upgrade-available", { stdout: "New release '26.10' available.\n" }], ["apt-get -s", { exitCode: 100 }], ["snap refresh --list", { exitCode: 1 }], ["flatpak remote-ls", { exitCode: 1 }]])
            tryVerify(function() { return m.checkErrors.apt && !m.isBusy }, 4000)
            compare(sent("cache.XXXXXX").length, 0, "Nothing is known that could be stored")
        }

        function test_good_check_moves_the_full_check_time() {
            var old = Date.now() - 3 * 60 * minute
            var m = start({}, [["cache.json", { stdout: JSON.stringify({ tApt: "0", lastCheckIso: new Date(old).toISOString(), lastFullCheckMs: old }) }]])
            m.refreshAll()
            tryVerify(function() { return sent("cache.XXXXXX").length === 1 }, 1000)
            verify(m.lastCheckAttemptMs > old + minute, "Premise")
            verify(sent("cache.XXXXXX")[0].indexOf('"lastFullCheckMs":' + m.lastCheckAttemptMs + ",") !== -1)
        }

        function test_lost_connectivity_probe_is_not_stored_as_a_failed_source() {
            var m = start({}, [["ip -o route get", { hold: true }], ["apt-get -s", { exitCode: 100 }], ["snap refresh --list", { exitCode: 1 }]])
            m.refreshAll()
            wait(60)
            Array.from(m.data).filter(function(o) { return o && o.interval === 45000 })[0].triggered()
            wait(40)
            verify(m.connectivityError)
            compare(sent("cache.XXXXXX").length, 0)
        }

        function test_announcements_are_shared_between_widgets_data() {
            return [{ tag: "updates" }, { tag: "security updates" }, { tag: "restart" }, { tag: "release" }, { tag: "own update failed" }]
        }
        function test_announcements_are_shared_between_widgets(data) {
            var m = start({ updateInterval: 30, silentUpdate: true, notifyOnUpdates: true, notifyOnRebootRequired: true, notifyOnReleaseUpgrade: true }, [
                ["reboot-required", { stdout: "1\n" }],
                ["release-upgrade-available", { stdout: "New release '26.10' available.\n" }],
                ["cat \"$f\"", { stdout: "[FAILED] apt\n" }],
                ["aptupdate-job-silent-", { exitCode: 1 }]
            ])
            if (data.tag === "updates") { m.previousTotal = 0; m.tApt = "2"; m.checkNotification() }
            if (data.tag === "security updates") { m.tApt = "1"; m.listApt = "x 1 -> 2 Ubuntu:26.04/resolute-security amd64"; m.checkNotification() }
            if (data.tag === "restart") m.updaterService.checkReboot()
            if (data.tag === "release") m.updaterService.checkReleaseUpgrade()
            if (data.tag === "own update failed") m.updaterService.launchGroupUpdate("apt")
            wait(60)
            var note = sent("notify-send")[0]
            var shared = note.indexOf("notified-") !== -1 && note.indexOf("__me='\\''main") !== -1
            compare(shared, data.tag !== "own update failed", note)
            compare(note.indexOf("Critical System Updates") !== -1, data.tag === "security updates")
        }

        // Another widget has announced "1 update available" for one package. The same words about the next one are news.
        function test_announcement_is_recognised_by_its_packages_not_its_words() {
            var m = start({ notifyOnUpdates: true, enableSnapUpdates: false })
            m.listSnap = "leftover of a disabled source"
            var notes = ["vim 1 -> 2 x", "nano 1 -> 2 x", "vim 1 -> 2 x"].map(function(list) {
                log.history = []
                m.previousTotal = 0
                m.lastNotifiedTotal = 0
                m.tApt = "1"
                m.listApt = list
                m.checkNotification()
                wait(20)
                return sent("1 update available: 1 APT")[0]
            })
            verify(notes[0] !== notes[1])
            compare(notes[0], notes[2])
            var key = m.pendingUpdatesKey()
            compare(key.indexOf("leftover"), -1)
            m.setCheckError("apt", true, "x")
            compare(m.pendingUpdatesKey().indexOf("vim"), -1, "Unverified packages are not part of the news")
        }

        function test_stored_failure_survives_a_check_that_ends_offline() {
            var json = JSON.stringify({ tApt: "0", lastCheckIso: new Date().toISOString(), checkErrors: { apt: true } })
            var m = start({}, [["cache.json", { stdout: json }], ["ip -o route get", { stdout: "0\n" }], ["release-upgrade-available", { stdout: "New release '26.10' available.\n" }], ["apt-get -s", { hold: true }]])
            m.refreshAll()
            wait(60)
            verify(m.isChecking && !m.checkErrors.apt, "Premise")
            verify(sent("cache.XXXXXX")[0].indexOf('"apt":true') !== -1)
        }

        function test_disabled_source_cannot_raise_an_error() {
            var m = start({}, [["snap refresh --list", { hold: true }]])
            m.refreshAll()
            wait(30)
            env.cfg.enableSnapUpdates = false
            log.completeMatching("snap refresh --list", 1, "", "snapd down")
            wait(30)
            verify(!m.checkErrors.snap && !m.hasError)
        }

        function test_restart_notification_waits_for_the_popup_to_close() {
            var m = start({}, [["reboot-required", { stdout: "1\n" }]])
            m.expanded = true
            m.updaterService.checkReboot()
            wait(20)
            verify(m.rebootRequired)
            compare(sent("System Restart Required").length, 0)
            m.expanded = false
            m.updaterService.checkReboot()
            wait(20)
            m.updaterService.checkReboot()
            wait(20)
            compare(sent("System Restart Required").length, 1)
        }

        function notifySequence(steps, previousTotal) {
            var state = { previousTotal: previousTotal || 0, lastNotifiedTotal: 0, lastNotifiedHasSecurity: false }
            return steps.map(function(step) {
                var r = CmdBuilder.evaluateNotification(Object.assign({
                    notifyOnUpdates: true, busy: false, expanded: false, threshold: 1, listApt: ""
                }, step, state))
                state = { previousTotal: r.previousTotal, lastNotifiedTotal: r.lastNotifiedTotal, lastNotifiedHasSecurity: r.lastNotifiedHasSecurity }
                return r.action.replace("notify_", "")
            }).join()
        }

        function test_notifications_follow_a_falling_total() {
            compare(notifySequence([{ numApt: 20 }, { numApt: 1 }, { numApt: 5 }, { numApt: 11 }]), "normal,noop,noop,normal")
        }

        function test_failed_source_neither_repeats_nor_silences_notifications() {
            var sec = "x 1 -> 2 Ubuntu:26.04/resolute-security amd64"
            var apt = { apt: true }
            compare(notifySequence([{ numApt: 3, listApt: sec }, { numApt: 3, listApt: sec, failed: apt }, { numApt: 3, listApt: sec }]), "critical,noop,noop")
            // Unverified packages are not announced, but they are once APT answers again
            compare(notifySequence([{ numApt: 3, listApt: sec, failed: apt }, { numApt: 3, listApt: sec }]), "noop,critical")
            // A failed first check does not use up the notification at startup
            var startup = { notifyOnStartup: true, numApt: 2 }
            compare(notifySequence([Object.assign({ failed: apt }, startup), startup, startup], -1), "noop,normal,noop")
            // Another source that fails at every check must not hold back new security updates
            var fw = { enableFwupd: true, hasFwupd: true, numFwupd: 0, failed: { fwupd: true } }
            compare(notifySequence([{ numApt: 10, listApt: sec }, { numApt: 0 }, { numApt: 4, listApt: sec }].map(function(step) { return Object.assign({}, fw, step) })), "critical,reset,critical")
        }

        function test_notification_names_only_verified_sources() {
            var m = start({ notifyOnUpdates: true }, [["snap refresh --list", { stdout: "a\ta\tsnap\t1\t2\n" }], ["apt-get -s", { exitCode: 100 }]])
            m.previousTotal = 0
            m.tApt = "7"
            m.refreshAll(true)
            tryVerify(function() { return sent("available: ").length === 1 }, 3000)
            verify(sent("available: ")[0].indexOf("1 update available: 1 Snap") !== -1, sent("available: ")[0])
        }

        function test_failed_check_does_not_announce_known_updates_again() {
            var fail = false
            var m = start({ notifyOnUpdates: true }, [
                ["apt-get -s", function() { return { exitCode: fail ? 100 : 0, stdout: fail ? "" : "vim 1 -> 2 Ubuntu:26.04/resolute-security amd64\n" } }]
            ])
            for (const step of [false, true, false]) {
                fail = step
                m.refreshAll(true)
                tryVerify(function() { return !m.isBusy }, 1000)
                compare(m.checkErrors.apt, step)
                var debounce = Array.from(m.data).filter(function(o) { return o && o.interval === 500 && o.triggered })[0]
                verify(debounce.running || step)
                debounce.stop()
                m.checkNotification()
            }
            compare(sent("Critical System Updates").length, 1)
        }

        function test_stale_list_limit_respects_the_refresh_age_data() {
            return [
                { tag: "default, just over 3 days", max: 60, ageH: 73, stale: true },
                { tag: "default, just under 3 days", max: 60, ageH: 71, stale: false },
                { tag: "refresh age of 7 days", max: 10080, ageH: 120, stale: false }
            ]
        }
        function test_stale_list_limit_respects_the_refresh_age(data) {
            var ts = Math.floor(Date.now() / 1000) - data.ageH * 3600
            var m = start({ aptListMaxAgeMinutes: data.max }, [["update-success-stamp", { stdout: ts + "\n" }]])
            compare(m.aptIndexStale, data.stale)
        }

        function test_panel_status_and_menu() {
            var m = start({})
            var attached = m.PlasmoidMod.Plasmoid
            var active = PlasmaCore.Types.ActiveStatus
            var passive = PlasmaCore.Types.PassiveStatus
            var actions = Array.from(attached.contextualActions)
            compare(actions.map(function(a) { return a.text }).join(), "Update,Refresh")
            compare(attached.status, passive, "Nothing to show: the tray may hide the widget")
            verify(!actions[0].enabled)
            m.tApt = "1"
            compare(attached.status, active)
            verify(actions[0].enabled)
            m.tApt = "0"
            m.rebootRequired = true
            compare(attached.status, active)
            actions[1].trigger()
            wait(30)
            compare(sent("apt-get -s").length, 1)
        }

        // --- Popup, panel and settings ----------------------------------------------------------------------------

        function walk(item, pred, out) {
            out = out || []
            if (!item) return out
            if (pred(item) && out.indexOf(item) === -1) out.push(item)
            for (const list of [item.children, item.contentData]) {
                for (var i = 0; list && i < list.length; i++) walk(list[i], pred, out)
            }
            return out
        }
        function showPopup(m, width, height) {
            var loader = m.fullRepresentation
            loader.parent = harness
            loader.width = width || 440
            loader.height = height || 500
            m.expanded = true
            tryVerify(function() { return loader.item !== null })
            wait(50)
            return loader.item
        }
        function shown(root, text) {
            return walk(root, function(it) { return it.visible && it.text !== undefined && String(it.text) === text }).length > 0
        }
        function card(full, repo) { return walk(full, function(it) { return it.repo === repo && it.openFraction !== undefined })[0] }
        function rows(full) { return walk(full, function(it) { return typeof it.updateOne === "function" }) }
        function aptList(n) {
            var lines = []
            for (var i = 0; i < n; i++) lines.push("pkg" + i + " 1 -> 2 Ubuntu amd64")
            return lines.join("\n")
        }

        function test_popup_size_hints_reach_plasma() {
            var hints = start({}).fullRepresentation.Layout
            var unit = Kirigami.Units.gridUnit
            compare([hints.minimumWidth, hints.minimumHeight, hints.preferredWidth, hints.preferredHeight, hints.maximumWidth].join(),
                [18 * unit, 12 * unit, 24 * unit, 24 * unit, 35 * unit].join())
        }

        function test_package_name_is_never_markup() {
            var m = start({})
            var name = "X<img src=\"http://127.0.0.1:9/x.png\">"
            m.tFlatpak = "1"
            m.listFlatpak = "org.x.App\t" + name + "\tflatpak\t1\t2\tstable"
            var full = showPopup(m)
            var row = rows(full)[0]
            compare(row.name, name)
            var button = walk(row, function(it) { return it.icon && it.icon.name === "system-run-symbolic" })[0]
            compare(button.text, "Update")
            compare(button.Accessible.name, "Update " + name)
            var raw = walk(full, function(it) { return it.text !== undefined && String(it.text).indexOf("<img") !== -1 && it.textFormat !== Text.PlainText })
            compare(raw.length, 0)
        }

        function test_rows_belong_to_the_source_that_listed_them() {
            var m = start({})
            m.tApt = "1"
            m.listApt = "foo 1 -> 2 Acme snap tools:1.0/stable flatpak amd64"
            compare(rows(showPopup(m)).map(function(r) { return r.repo }).join(), "apt")
        }

        function test_group_header_works_with_the_keyboard() {
            var m = start({ adaptiveGrouping: false })
            m.tApt = "2"
            m.listApt = aptList(2)
            var full = showPopup(m)
            var apt = card(full, "apt")
            var header = walk(apt, function(it) { return it.activeFocusOnTab && it.Accessible.role === Accessible.Button && it.Accessible.name === "APT (2)" })[0]
            verify(header, "The header must be reachable with Tab and named for screen readers")
            compare(header.Accessible.description, "Collapsed")
            header.forceActiveFocus()
            keyClick(Qt.Key_Space)
            verify(apt.isExpanded)
            compare(header.Accessible.description, "Expanded")
            keyClick(Qt.Key_Return)
            verify(!apt.isExpanded)
        }

        function test_reloaded_list_keeps_the_groups_the_user_opened() {
            var m = start({ adaptiveGroupingThreshold: 5 })
            m.tApt = "20"
            m.listApt = aptList(20)
            var full = showPopup(m)
            var apt = card(full, "apt")
            verify(!apt.isExpanded)
            apt.toggleExpanded()
            m.listApt = aptList(19)
            verify(apt.isExpanded, "Updating one package must not close the group")
            m.listSnap = "a\ta\tsnap\t1\t2"
            verify(apt.isExpanded)
            verify(card(full, "snap").isExpanded, "Untouched groups still follow the threshold")
            m.expanded = false
            verify(!apt.isExpanded, "Closing the popup resets every group")
        }

        function test_banners_leave_room_for_the_list() {
            var m = start({})
            m.tApt = "3"
            m.listApt = aptList(3)
            m.rebootRequired = true
            m.releaseUpgradeAvailable = true
            m.aptIndexStale = true
            m.setCheckError("snap", true, new Array(9).join("a long mirror error message that needs its own line\n"))
            m.setCheckError("flatpak", true, new Array(9).join("another long error message that needs its own line\n"))
            var full = showPopup(m, 330, 300)
            wait(400)
            var list = walk(full, function(it) { return it.flickable !== undefined && it.visible })[0]
            verify(list.height >= 80, "Room for the list: " + list.height)
            var error = walk(full, function(it) { return it.maximumLineCount === 6 })[0]
            verify(error.truncated, "A long error is shortened")
        }

        function test_narrow_popup_elides_instead_of_overflowing() {
            var m = start({ hasFwupd: true, enableFwupdUpdates: true }, [["command -v fwupdmgr ", { stdout: "1\n" }]])
            m.lastCheckIso = new Date().toISOString()
            m.lastCheckTime = "a very long localised date and time that does not fit into the narrow header of the popup"
            m.listFwupd = "d\tDevice\tfwupd\t1\t2"
            m.setCheckError("fwupd", true, "x")
            var full = showPopup(m, 18 * Kirigami.Units.gridUnit, 300)
            wait(50)
            var over = walk(full, function(it) {
                return it.visible && it.text && it.width > 0 && it.parent && it.mapToItem(full, 0, 0).x + it.width > full.width + 1
            }).map(function(it) { return String(it.text) })
            compare(over.join("|"), "")
        }

        function test_up_to_date_needs_a_finished_online_check_data() {
            return [
                { tag: "checked", prop: "", visible: true },
                { tag: "offline", prop: "lastCheckOffline", visible: false },
                { tag: "checking", prop: "isChecking", visible: false },
                { tag: "installing", prop: "isInstalling", visible: false }
            ]
        }
        function test_up_to_date_needs_a_finished_online_check(data) {
            var m = start({})
            m.hasCheckedOnce = true
            if (data.prop) m[data.prop] = true
            compare(shown(showPopup(m), "You're up-to-date !"), data.visible)
        }

        function test_tooltip_does_not_claim_an_unmade_check() {
            var m = start({})
            verify(!m.hasCheckedOnce)
            var tip = m.toolTipItem.item
            m.toolTipItem.parent = harness
            verify(shown(tip, "Waiting for update check…") && !shown(tip, "No updates available"))
            m.hasCheckedOnce = true
            verify(shown(tip, "No updates available"))
        }

        function test_row_button_explains_a_running_check() {
            var m = start({})
            m.tApt = "1"
            m.listApt = aptList(1)
            var row = rows(showPopup(m))[0]
            var tips = function() { return walk(row, function(it) { return it.icon && it.icon.name === "system-run-symbolic" })[0].resources }
            var texts = function() {
                return Array.from(tips()).filter(function(o) { return o && o.text !== undefined }).map(function(o) { return String(o.text) }).join("|")
            }
            compare(texts(), "Update pkg0")
            m.isChecking = true
            compare(texts(), "Checking for updates…")
        }

        function test_release_banner_starts_the_upgrade_terminal() {
            var m = start({}, [["do-release-upgrade", { hold: true }]])
            m.releaseUpgradeAvailable = true
            var full = showPopup(m)
            var banner = walk(full, function(it) { return it.actions && it.actions.length === 1 && it.actions[0].text === "Open in Terminal" })[0]
            banner.actions[0].trigger()
            compare(sent("sudo do-release-upgrade").length, 1)
        }

        function test_separate_counts_get_their_own_room() {
            var m = start({ separateResult: true, separator: " ~ " })
            m.tApt = "128"
            m.tSnap = "12"
            m.tFlatpak = "14"
            var compact = m.compactRepresentation
            compact.parent = harness
            compact.height = 32
            compact.width = 32
            wait(20)
            var badge = walk(compact, function(it) { return it.isSeparateBadge !== undefined })[0]
            verify(badge.implicitWidth > 32, "Premise: the counts are wider than the icon")
            verify(badge.width <= 32, "Must not draw over the neighbours")
            verify(compact.Layout.minimumWidth >= badge.implicitWidth, "The panel is asked for the room")
            compact.width = compact.Layout.minimumWidth
            wait(20)
            compare(badge.width, badge.implicitWidth)
            var room = compact.Layout.minimumWidth
            m.isChecking = true
            compare(compact.Layout.minimumWidth, room, "The panel must not move while a check runs")
            m.isChecking = false
            env.cfg.separateResult = false
            verify(compact.Layout.minimumWidth <= 0, "One number needs no extra room")
        }

        function test_theme_icons_keep_their_colours_data() {
            return [
                { tag: "bundled", src: "software-update-available.svg", custom: false, mask: true },
                { tag: "symbolic", src: "view-refresh-symbolic", custom: false, mask: true },
                { tag: "app icon", src: "org.kde.discover", custom: false, mask: false },
                { tag: "app icon with a custom colour", src: "org.kde.discover", custom: true, mask: true }
            ]
        }
        function test_theme_icons_keep_their_colours(data) {
            var compact = start({ icon: data.src, iconUseCustomColor: data.custom }).compactRepresentation
            compare(walk(compact, function(it) { return it.isMask !== undefined && it.smooth && it.parent.iconColor !== undefined })[0].isMask, data.mask)
        }

        function test_colour_setting_changes_only_when_picked() {
            var comp = Qt.createComponent(Qt.resolvedUrl("../tozhax.aptupdate.plasmoid/contents/ui/config/ConfigColorButton.qml"))
            var button = createTemporaryObject(comp, harness, { value: "white", label: "Icon" })
            compare(button.value, "white", "Loading a page must not count as a change")
            verify(Qt.colorEqual(button.color, "white"))
            compare(button.Accessible.name, "Icon")
            button.accepted("#ff0000")
            compare(button.value, "#ff0000")
            button.value = "blue"
            verify(Qt.colorEqual(button.color, "blue"))
        }

        function test_colour_settings_stay_as_configured_data() {
            return [
                { tag: "configDisplay", keys: ["cfg_iconColor", "cfg_mainDotColor", "cfg_secondDotColor"] },
                { tag: "configPopup", keys: ["cfg_nameColor", "cfg_sourceColor", "cfg_fvColor", "cfg_separatorColor", "cfg_tvColor"] }
            ]
        }
        function test_colour_settings_stay_as_configured(data) {
            start({})
            var comp = Qt.createComponent(Qt.resolvedUrl("../tozhax.aptupdate.plasmoid/contents/ui/config/" + data.tag + ".qml"))
            compare(comp.status, Component.Ready, comp.errorString())
            var page = createTemporaryObject(comp, harness)
            for (const key of data.keys) {
                page[key] = "white"
                compare(String(page[key]), "white", key)
                page[key] = "red"
                compare(String(page[key]), "red", key)
            }
            page.destroy()
            wait(0)
        }

        function test_error_details_hide_url_credentials() {
            var secret = "https://user:secret@example.org/x"
            compare(CmdBuilder.sanitizeStderrSummary("Failed to fetch " + secret), "Failed to fetch https://***@example.org/x")
            var cut = CmdBuilder.sanitizeStderrSummary(new Array(301).join("x") + " " + secret)
            compare(cut.indexOf("secre"), -1, "Shortening must not cut the text before it is masked")
        }

        function test_debug_log_hides_url_credentials() {
            var m = start({})
            m.debugService.log("fetch https://user:secret@example.org/x failed", true)
            verify(m.debugService.getFormattedLog().indexOf("https://***@example.org/x") !== -1)
            wait(200)
        }

        // --- Command text -----------------------------------------------------------------------------------------

        function test_terminal_launcher_always_ends_in_bash_data() {
            return [
                { tag: "zsh", from: "konsole -e zsh -c", to: "konsole -e bash -c" },
                { tag: "path and flags", from: "kitty /usr/bin/fish -ic", to: "kitty bash -c" },
                { tag: "dash", from: "dash -c", to: "bash -c" },
                { tag: "no shell", from: "konsole -e", to: "konsole -e bash -c" },
                { tag: "bash", from: "konsole -e bash -lc", to: "konsole -e bash -lc" }
            ]
        }
        function test_terminal_launcher_always_ends_in_bash(data) {
            compare(CmdBuilder.ensureShellDashC(data.from), data.to)
        }

        function test_plus_in_package_names_reaches_apt() {
            var c = CmdBuilder.buildSilentAptUpgradeCmd(false, "g++")
            compare(c.slice(c.indexOf(" -- ")), " -- g++")
            compare(CmdBuilder.sanitizePackageToken("memtest86+"), "memtest86+")
            compare(CmdBuilder.sanitizePackageToken("bash-"), "bash")
        }

        function test_failed_sources_from_exit_code() {
            var all = ["apt", "snap", "flatpak"]
            compare(CmdBuilder.failedReposFromExitCode(5, all).join(), "apt,flatpak")
            compare(CmdBuilder.failedReposFromExitCode(130, all).join(), "", "A signal says nothing about the sources")
            compare(CmdBuilder.failedReposFromExitCode(100, ["apt"]).join(), "apt")
            compare(CmdBuilder.failedReposFromExitCode(0, all).join(), "")
        }
    }
}
