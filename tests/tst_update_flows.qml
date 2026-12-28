import QtQuick
import QtTest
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
            compare(sent("Update Failed").length, data.error ? 1 : 0)
            verify(!m.isInstalling)
            verify(sent("apt-get -s").length >= 1, "The list must be checked again")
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
                { tag: "cancelled", exit: 126, failed: false, text: "" },
                { tag: "success", exit: 0, failed: false, text: "All system updates were installed successfully." },
                { tag: "source skipped", exit: 0, failed: true, text: "Skipped because the last check failed: APT" }
            ]
        }
        function test_silent_result_notifications(data) {
            var m = start({ silentUpdate: true, notifyOnSilentUpdate: true }, [["aptupdate-job-silent-", { exitCode: data.exit }]])
            m.tSnap = "1"
            if (data.failed) m.setCheckError("apt", true, "mirror down")
            m.updaterService.launchUpdate()
            wait(60)
            var notes = sent("notify-send").filter(function(s) { return s.indexOf("System Updates") !== -1 })
            compare(notes.length, data.text ? 1 : 0, notes.join("\n"))
            if (data.text) verify(notes[0].indexOf(data.text) !== -1, notes[0])
            verify(!m.updateError)
        }

        // --- Distribution upgrade ---------------------------------------------------------------------------------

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
