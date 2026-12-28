#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EXPORT_QML="$ROOT_DIR/tests/helpers/ExportCommandsTest.qml"
MOCKS_DIR="$ROOT_DIR/tests/mocks"

TMP_ROOT="$(mktemp -d)"
trap 'rm -rf "$TMP_ROOT" /tmp/aptupdate-export-logdir' EXIT

EXPORT_OUT="$TMP_ROOT/exports.txt"
export XDG_CACHE_HOME="$TMP_ROOT/xdg_cache"
export XDG_RUNTIME_DIR="$TMP_ROOT/xdg_runtime"
mkdir -p "$XDG_CACHE_HOME" "$XDG_RUNTIME_DIR"
chmod 0700 "$XDG_RUNTIME_DIR"

if ! QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -import "$MOCKS_DIR" -input "$EXPORT_QML" >"$EXPORT_OUT" 2>&1; then
	cat "$EXPORT_OUT"
	echo "FAIL: ExportCommandsTest.qml failed to export commands from QML components"
	exit 1
fi

get_cmd() {
	local key="$1"
	python3 - "$EXPORT_OUT" "$key" <<'PY'
import json, sys
path, key = sys.argv[1], sys.argv[2]
prefix = f"EXPORT_CMD|{key}|"
with open(path, "r", encoding="utf-8", errors="replace") as fh:
    for line in fh:
        idx = line.find(prefix)
        if idx != -1:
            print(json.loads(line[idx + len(prefix):].strip()))
            sys.exit(0)
sys.exit(1)
PY
}

FAILURES=0
pass() { echo "PASS: $1"; }
fail() {
	echo "FAIL: $1"
	FAILURES=$((FAILURES + 1))
}

# Test 1 (AC-1): Reboot command must never fall back to systemctl reboot when qdbus is missing and D-Bus fails
mkdir -p "$TMP_ROOT/bin1" "$TMP_ROOT/log1"
for b in bash sh rm mkdir mkdir chmod cat env timeout grep awk fuser pgrep; do
	if command -v "$b" >/dev/null 2>&1; then
		ln -sf "$(command -v "$b")" "$TMP_ROOT/bin1/$b"
	fi
done
cat >"$TMP_ROOT/bin1/systemctl" <<EOF
#!/usr/bin/env bash
echo "SYSTEMCTL_INVOKED:\$*" >"$TMP_ROOT/systemctl_called"
exit 0
EOF
cat >"$TMP_ROOT/bin1/qdbus6" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
cat >"$TMP_ROOT/bin1/dbus-send" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
cat >"$TMP_ROOT/bin1/gdbus" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
cat >"$TMP_ROOT/bin1/busctl" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
chmod +x "$TMP_ROOT/bin1/systemctl" "$TMP_ROOT/bin1/qdbus6" "$TMP_ROOT/bin1/dbus-send" "$TMP_ROOT/bin1/gdbus" "$TMP_ROOT/bin1/busctl"

REBOOT_CMD="$(get_cmd reboot)"
set +e
PATH="$TMP_ROOT/bin1" bash -c "$REBOOT_CMD" >/dev/null 2>&1
REBOOT_RC=$?
set -e
if [[ -e "$TMP_ROOT/systemctl_called" ]] || [[ "$REBOOT_RC" -eq 0 ]]; then
	fail "AC-1 reboot command invoked systemctl reboot or succeeded despite absent/failing D-Bus (rc=$REBOOT_RC, cmd=$REBOOT_CMD)"
else
	pass "AC-1 reboot command exited non-zero without invoking systemctl"
fi

# Test 2 (AC-2): buildSilentWrapper preserves innerScript non-zero exit when log file is empty
SILENT_EMPTY_CMD="$(get_cmd silent_empty_fail)"
set +e
bash -c "$SILENT_EMPTY_CMD" >/dev/null 2>&1
WRAP_RC=$?
set -e
if [[ "$WRAP_RC" -ne 7 ]]; then
	fail "AC-2 buildSilentWrapper masked empty-log failure exit 7 as rc=$WRAP_RC"
else
	pass "AC-2 buildSilentWrapper preserved empty-log failure exit 7"
fi

# Test 3 (AC-2): pkexec exit 127 must not misattribute failure to both apt and snap bitmasks; 126 maps to CANCELLED
mkdir -p "$TMP_ROOT/bin3"
cp -a "$TMP_ROOT/bin1/." "$TMP_ROOT/bin3/" 2>/dev/null || true
cat >"$TMP_ROOT/bin3/pkexec" <<'EOF'
#!/usr/bin/env bash
exit 127
EOF
chmod +x "$TMP_ROOT/bin3/pkexec"
rm -rf /tmp/aptupdate-export-logdir "$XDG_RUNTIME_DIR/aptupdate" "$XDG_CACHE_HOME/tozhax.aptupdate.plasmoid/logs"
SILENT_BOTH_CMD="$(get_cmd silent_apt_snap)"
set +e
PATH="$TMP_ROOT/bin3:/usr/bin:/bin" bash -c "$SILENT_BOTH_CMD" >/dev/null 2>&1
PK127_RC=$?
set -e
LOG_PATH=""
for candidate in \
	"$XDG_RUNTIME_DIR/aptupdate/aptupdate_last_error_all.log" \
	"$XDG_CACHE_HOME/tozhax.aptupdate.plasmoid/logs/aptupdate_last_error_all.log" \
	"/tmp/aptupdate-export-logdir/aptupdate_last_error_all.log" \
	"$XDG_RUNTIME_DIR/aptupdate/aptupdate_last_error.log" \
	"$XDG_CACHE_HOME/tozhax.aptupdate.plasmoid/logs/aptupdate_last_error.log" \
	"/tmp/aptupdate-export-logdir/aptupdate_last_error.log"; do
	if [[ -f "$candidate" ]]; then
		LOG_PATH="$candidate"
		break
	fi
done
LOG_CONTENT=""
if [[ -n "$LOG_PATH" ]]; then
	LOG_CONTENT="$(cat "$LOG_PATH")"
fi
if [[ -z "$LOG_PATH" ]] || [[ "$PK127_RC" -eq 0 ]] || ! grep -q '\[PKEXEC_FAILED\]' <<<"$LOG_CONTENT" || (grep -q '\[FAILED\] apt' <<<"$LOG_CONTENT" && grep -q '\[FAILED\] snap' <<<"$LOG_CONTENT"); then
	fail "AC-2 pkexec exit 127 misattributed failure or missing [PKEXEC_FAILED] marker (rc=$PK127_RC, log_path='$LOG_PATH', log='$LOG_CONTENT')"
else
	pass "AC-2 pkexec exit 127 logged [PKEXEC_FAILED] and separated from apt/snap bitmask (rc=$PK127_RC)"
fi

# Also test pkexec exit 126 -> exit 126 + [CANCELLED]
cat >"$TMP_ROOT/bin3/pkexec" <<'EOF'
#!/usr/bin/env bash
exit 126
EOF
chmod +x "$TMP_ROOT/bin3/pkexec"
set +e
PATH="$TMP_ROOT/bin3:/usr/bin:/bin" bash -c "$SILENT_BOTH_CMD" >/dev/null 2>&1
PK126_RC=$?
set -e
LOG_126=""
if [[ -n "$LOG_PATH" ]] && [[ -f "$LOG_PATH" ]]; then
	LOG_126="$(cat "$LOG_PATH")"
fi
if [[ "$PK126_RC" -ne 126 ]] || ! grep -q '\[CANCELLED\]' <<<"$LOG_126"; then
	fail "AC-2 pkexec exit 126 failed cancellation contract (rc=$PK126_RC, log='$LOG_126')"
else
	pass "AC-2 pkexec exit 126 preserved [CANCELLED] and exit 126"
fi

# Test 4 (AC-2): Silent APT command runs with conffile options + env + closed stdin (< /dev/null)
SILENT_APT_CMD="$(get_cmd silent_apt_only)"
cat >"$TMP_ROOT/bin3/pkexec" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >"$TMP_ROOT/pkexec_argv"
if [ -t 0 ]; then
    echo "STDIN_IS_TTY" >"$TMP_ROOT/pkexec_stdin"
else
    stdin_bytes=\$(cat | wc -c)
    echo "STDIN_BYTES=\$stdin_bytes" >"$TMP_ROOT/pkexec_stdin"
fi
exit 0
EOF
chmod +x "$TMP_ROOT/bin3/pkexec"
set +e
printf 'fake_stdin_payload\n' | PATH="$TMP_ROOT/bin3:/usr/bin:/bin" bash -c "$SILENT_APT_CMD" >/dev/null 2>&1
set -e
PK_ARGS="$(cat "$TMP_ROOT/pkexec_argv" 2>/dev/null || true)"
PK_STDIN="$(cat "$TMP_ROOT/pkexec_stdin" 2>/dev/null || true)"
if [[ "$PK_ARGS" != *"--force-confdef"* ]] || [[ "$PK_ARGS" != *"--force-confold"* ]] || [[ "$PK_ARGS" != *"APT_LISTCHANGES_FRONTEND=none"* ]] || [[ "$PK_ARGS" != *"NEEDRESTART_MODE=a"* ]] || [[ "$PK_STDIN" != "STDIN_BYTES=0" ]]; then
	fail "AC-2 silent APT missing conffile/env/stdin guards (args='$PK_ARGS', stdin='$PK_STDIN')"
else
	pass "AC-2 silent APT enforced Dpkg::Options, env vars, and </dev/null"
fi

# Test 5 (AC-2): notCloseCommand preserves inner exit code instead of masking it with suffix exit 0
TERM_FAIL_CMD="$(get_cmd term_notclose_fail)"
set +e
bash -c "$TERM_FAIL_CMD" >/dev/null 2>&1
TERM_RC=$?
set -e
if [[ "$TERM_RC" -ne 1 ]]; then
	fail "AC-2 notCloseCommand masked inner failure exit 1 as rc=$TERM_RC (cmd=$TERM_FAIL_CMD)"
else
	pass "AC-2 notCloseCommand preserved inner failure exit 1"
fi

# Test 6 (AC-3): getListFlatpakCmd outputs 6 tab-separated fields ending with branch
mkdir -p "$TMP_ROOT/bin6"
cat >"$TMP_ROOT/bin6/flatpak" <<'EOF'
#!/usr/bin/env bash
if [[ "$1" == "list" ]]; then
    printf 'org.gnome.Platform\t46\t46\n'
    printf 'org.gnome.Platform\t47\t47\n'
else
    printf 'org.gnome.Platform\tGNOME Platform\t46\t46\n'
    printf 'org.gnome.Platform\tGNOME Platform\t47\t47\n'
fi
EOF
chmod +x "$TMP_ROOT/bin6/flatpak"
FLATPAK_CMD="$(get_cmd list_flatpak)"
FLATPAK_OUT="$(PATH="$TMP_ROOT/bin6:/usr/bin:/bin" bash -c "$FLATPAK_CMD" || true)"
if ! grep -q $'^org\.gnome\.Platform\tGNOME Platform\tflatpak\t46\t46\t46$' <<<"$FLATPAK_OUT" || ! grep -q $'^org\.gnome\.Platform\tGNOME Platform\tflatpak\t47\t47\t47$' <<<"$FLATPAK_OUT"; then
	fail "AC-3 getListFlatpakCmd missing 6th branch field (out='$FLATPAK_OUT')"
else
	pass "AC-3 getListFlatpakCmd outputs 6 fields including branch"
fi

# Test 7 (AC-3): checkLock detects active PackageKit D-Bus transaction while ignoring idle packagekitd
mkdir -p "$TMP_ROOT/bin7"
for b in bash sh awk grep echo; do
	ln -sf "$(command -v "$b")" "$TMP_ROOT/bin7/$b"
done
cat >"$TMP_ROOT/bin7/fuser" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
cat >"$TMP_ROOT/bin7/ps" <<'EOF'
#!/usr/bin/env bash
echo "packagekitd     /usr/libexec/packagekitd"
EOF
cat >"$TMP_ROOT/bin7/pgrep" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
cat >"$TMP_ROOT/bin7/gdbus" <<'EOF'
#!/usr/bin/env bash
if [[ "$*" == *"GetTransactionList"* ]]; then
    echo "(['/123_abc'],)"
    exit 0
fi
echo "(<false>,)"
EOF
chmod +x "$TMP_ROOT/bin7/fuser" "$TMP_ROOT/bin7/ps" "$TMP_ROOT/bin7/pgrep" "$TMP_ROOT/bin7/gdbus"
LOCK_CMD="$(get_cmd check_lock)"
LOCK_ACTIVE="$(PATH="$TMP_ROOT/bin7:/usr/bin:/bin" bash -c "$LOCK_CMD" || true)"

cat >"$TMP_ROOT/bin7/gdbus" <<'EOF'
#!/usr/bin/env bash
if [[ "$*" == *"GetTransactionList"* ]]; then
    echo "(@ao [],)"
    exit 0
fi
echo "(<false>,)"
EOF
chmod +x "$TMP_ROOT/bin7/gdbus"
LOCK_IDLE="$(PATH="$TMP_ROOT/bin7:/usr/bin:/bin" bash -c "$LOCK_CMD" || true)"

if [[ "$LOCK_ACTIVE" != "1" ]] || [[ "$LOCK_IDLE" != "0" ]]; then
	fail "AC-3 checkLock PackageKit D-Bus detection failed (active='$LOCK_ACTIVE', idle='$LOCK_IDLE')"
else
	pass "AC-3 checkLock detects active PackageKit D-Bus lock and ignores idle packagekitd"
fi

# Test 8 (AC-3): connectivityCmd supports split-tunnel VPN (ip route get succeeds when default route is empty)
mkdir -p "$TMP_ROOT/bin8"
for b in bash sh grep echo; do
	ln -sf "$(command -v "$b")" "$TMP_ROOT/bin8/$b"
done
cat >"$TMP_ROOT/bin8/ip" <<'EOF'
#!/usr/bin/env bash
if [[ "$*" == *"route get"* ]]; then
    echo "1.1.1.1 dev tun0 src 10.8.0.2 uid 1000"
    exit 0
fi
exit 0
EOF
cat >"$TMP_ROOT/bin8/nmcli" <<'EOF'
#!/usr/bin/env bash
echo "none"
EOF
chmod +x "$TMP_ROOT/bin8/ip" "$TMP_ROOT/bin8/nmcli"
CONN_CMD="$(get_cmd connectivity)"
CONN_VPN="$(PATH="$TMP_ROOT/bin8:/usr/bin:/bin" bash -c "$CONN_CMD" || true)"
if [[ "$CONN_VPN" != "1" ]]; then
	fail "AC-3 connectivityCmd failed split-tunnel VPN detection (got='$CONN_VPN')"
else
	pass "AC-3 connectivityCmd detected split-tunnel VPN connectivity"
fi

# Test 9 (AC-4): sendNotify falls back cleanly to org.freedesktop.Notifications D-Bus when notify-send is absent
mkdir -p "$TMP_ROOT/bin9"
for b in bash sh echo env; do
	ln -sf "$(command -v "$b")" "$TMP_ROOT/bin9/$b"
done
cat >"$TMP_ROOT/bin9/gdbus" <<EOF
#!/usr/bin/env bash
echo "GDBUS_NOTIFY:\$*" >"$TMP_ROOT/notify_fallback"
exit 0
EOF
chmod +x "$TMP_ROOT/bin9/gdbus"
NOTIFY_CMD="$(get_cmd send_notify)"
set +e
PATH="$TMP_ROOT/bin9" bash -c "$NOTIFY_CMD" >/dev/null 2>&1
NOTIFY_RC=$?
set -e
if [[ "$NOTIFY_RC" -ne 0 ]] || ! grep -q "org.freedesktop.Notifications.Notify" "$TMP_ROOT/notify_fallback" 2>/dev/null; then
	fail "AC-4 sendNotify D-Bus fallback failed when notify-send is absent (rc=$NOTIFY_RC)"
else
	pass "AC-4 sendNotify D-Bus fallback succeeded when notify-send is absent"
fi

# Test 10 (AC-4): Debug.qml writes debug.log under $XDG_CACHE_HOME with 0700 dir / 0600 file and 200-line cap
cat >"$TMP_ROOT/tst_debug_disk.qml" <<'EOF'
import QtQuick
import QtTest
import org.kde.plasma.plasmoid as PlasmoidMod

Item {
    width: 64
    height: 64
    property var plasmoid: QtObject {
        property string id: "test-debug"
        property var configuration: PlasmoidMod.Plasmoid.configuration
    }
    TestCase {
        name: "DebugDisk"
        when: windowShown
        function test_200_line_cap_and_permissions() {
            var comp = Qt.createComponent("file://__ROOT_DIR__/tozhax.aptupdate.plasmoid/contents/service/Debug.qml")
            compare(comp.status, Component.Ready, comp.errorString())
            var d = comp.createObject(parent)
            verify(d !== null)
            for (var i = 1; i <= 215; i++) {
                d.log("line-" + i, false)
            }
            d.flushNow()
            var waited = 0
            while (d.isFlushing && waited < 4000) {
                wait(50)
                waited += 50
            }
            wait(100)
            verify(!d.isFlushing, "Debug flush timed out")
            d.destroy()
        }
    }
}
EOF
python3 - "$TMP_ROOT/tst_debug_disk.qml" "$ROOT_DIR" <<'PY'
import sys
p, root = sys.argv[1], sys.argv[2]
txt = open(p, "r", encoding="utf-8").read().replace("__ROOT_DIR__", root)
open(p, "w", encoding="utf-8").write(txt)
PY

rm -rf "$XDG_CACHE_HOME/tozhax.aptupdate.plasmoid"
if ! QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -import "$MOCKS_DIR" -input "$TMP_ROOT/tst_debug_disk.qml" >"$TMP_ROOT/debug_test.out" 2>&1; then
	fail "AC-4 Debug.qml disk flush test runner failed: $(cat "$TMP_ROOT/debug_test.out")"
else
	DBG_DIR="$XDG_CACHE_HOME/tozhax.aptupdate.plasmoid"
	DBG_FILE="$DBG_DIR/debug.log"
	if [[ ! -f "$DBG_FILE" ]]; then
		fail "AC-4 Debug.qml did not create $DBG_FILE"
	else
		DIR_MODE="$(stat -c '%a' "$DBG_DIR")"
		FILE_MODE="$(stat -c '%a' "$DBG_FILE")"
		LINE_COUNT="$(wc -l <"$DBG_FILE")"
		if [[ "$DIR_MODE" != "700" ]] || [[ "$FILE_MODE" != "600" ]] || [[ "$LINE_COUNT" -ne 200 ]] || grep -q 'line-1$' "$DBG_FILE" || ! grep -q 'line-215$' "$DBG_FILE"; then
			fail "AC-4 Debug.qml violated permissions/200-line cap (dir=$DIR_MODE file=$FILE_MODE lines=$LINE_COUNT)"
		else
			pass "AC-4 Debug.qml enforces 0700 dir, 0600 file, and 200-line cap under XDG_CACHE_HOME"
		fi
	fi
fi

# Test 11 (AC-3): count_apt & list_apt awk filter matches live apt-get -s --with-new-pkgs upgrade output
mkdir -p "$TMP_ROOT/bin11"
for b in bash sh awk tail cat rm mktemp grep; do
	ln -sf "$(command -v "$b")" "$TMP_ROOT/bin11/$b"
done
cat >"$TMP_ROOT/bin11/apt-get" <<'EOF'
#!/usr/bin/env bash
cat <<'OUT'
Reading package lists...
Building dependency tree...
Reading state information...
The following packages will be upgraded:
  bash libssl3t64
Inst bash [5.2-1ubuntu1] (5.2-2ubuntu1 Ubuntu:24.04/noble-updates [amd64])
Inst libssl3t64 [3.0.13-0ubuntu3.4] (3.0.13-0ubuntu3.5 Ubuntu:24.04/noble-security [amd64])
Conf bash (5.2-2ubuntu1 Ubuntu:24.04/noble-updates [amd64])
Conf libssl3t64 (3.0.13-0ubuntu3.5 Ubuntu:24.04/noble-security [amd64])
OUT
EOF
chmod +x "$TMP_ROOT/bin11/apt-get"
COUNT_APT_CMD="$(get_cmd count_apt)"
LIST_APT_CMD="$(get_cmd list_apt)"
APT_CNT_OUT="$(PATH="$TMP_ROOT/bin11:/usr/bin:/bin" bash -c "$COUNT_APT_CMD" || true)"
APT_LST_OUT="$(PATH="$TMP_ROOT/bin11:/usr/bin:/bin" bash -c "$LIST_APT_CMD" || true)"
if [[ "$APT_CNT_OUT" != "2" ]] || ! grep -q '^bash 5.2-1ubuntu1 -> 5.2-2ubuntu1 Ubuntu:24.04/noble-updates amd64$' <<<"$APT_LST_OUT" || ! grep -q '^libssl3t64 3.0.13-0ubuntu3.4 -> 3.0.13-0ubuntu3.5 Ubuntu:24.04/noble-security amd64$' <<<"$APT_LST_OUT"; then
	fail "AC-3 buildCountArchCmd/buildListArchCmd awk filter mismatch (cnt='$APT_CNT_OUT', list='$APT_LST_OUT')"
else
	pass "AC-3 buildCountArchCmd and buildListArchCmd awk filters match apt-get -s output cleanly"
fi

# Test 12 (AC-1): buildRebootPromptCmd positive tests (qdbus6 & dbus-send --print-reply) without systemctl
mkdir -p "$TMP_ROOT/bin12a" "$TMP_ROOT/bin12b"
for b in bash sh; do
	ln -sf "$(command -v "$b")" "$TMP_ROOT/bin12a/$b"
	ln -sf "$(command -v "$b")" "$TMP_ROOT/bin12b/$b"
done
cat >"$TMP_ROOT/bin12a/systemctl" <<EOF
#!/usr/bin/env bash
touch "$TMP_ROOT/systemctl_pos_called"
exit 0
EOF
cat >"$TMP_ROOT/bin12a/qdbus6" <<EOF
#!/usr/bin/env bash
echo "\$*" >"$TMP_ROOT/qdbus6_reboot_args"
exit 0
EOF
chmod +x "$TMP_ROOT/bin12a/systemctl" "$TMP_ROOT/bin12a/qdbus6"
if ! PATH="$TMP_ROOT/bin12a" bash -c "$REBOOT_CMD" >/dev/null 2>&1 || [[ -e "$TMP_ROOT/systemctl_pos_called" ]] || ! grep -q "org.kde.LogoutPrompt /LogoutPrompt promptReboot" "$TMP_ROOT/qdbus6_reboot_args" 2>/dev/null; then
	fail "AC-1 buildRebootPromptCmd qdbus6 positive invocation failed"
else
	pass "AC-1 buildRebootPromptCmd invokes qdbus6 LogoutPrompt cleanly without systemctl"
fi

cat >"$TMP_ROOT/bin12b/dbus-send" <<EOF
#!/usr/bin/env bash
echo "\$*" >"$TMP_ROOT/dbus_send_args"
exit 0
EOF
chmod +x "$TMP_ROOT/bin12b/dbus-send"
if ! PATH="$TMP_ROOT/bin12b" bash -c "$REBOOT_CMD" >/dev/null 2>&1 || ! grep -q -- "--print-reply" "$TMP_ROOT/dbus_send_args" 2>/dev/null; then
	fail "AC-1 buildRebootPromptCmd dbus-send fallback missing --print-reply"
else
	pass "AC-1 buildRebootPromptCmd dbus-send fallback enforces --print-reply"
fi

# Test 13 (AC-2): apt-get exit 100 under silent_apt_only logs [FAILED] apt (NOT [PKEXEC_FAILED])
SILENT_APT_CMD="$(get_cmd silent_apt_only)"
mkdir -p "$TMP_ROOT/bin13"
for b in bash sh grep rm mktemp mv chmod stat cat tail env; do
	if command -v "$b" >/dev/null 2>&1; then
		ln -sf "$(command -v "$b")" "$TMP_ROOT/bin13/$b"
	fi
done
cat >"$TMP_ROOT/bin13/pkexec" <<'EOF'
#!/usr/bin/env bash
while [[ "$#" -gt 0 ]]; do
    if [[ "$1" == "bash" ]] && [[ "${2:-}" == "-c" ]]; then
        shift
        exec bash "$@"
    fi
    shift
done
exit 127
EOF
cat >"$TMP_ROOT/bin13/apt-get" <<'EOF'
#!/usr/bin/env bash
exit 100
EOF
chmod +x "$TMP_ROOT/bin13/pkexec" "$TMP_ROOT/bin13/apt-get"
rm -f "$XDG_RUNTIME_DIR/aptupdate/aptupdate_last_error_all.log" "$XDG_CACHE_HOME/tozhax.aptupdate.plasmoid/logs/aptupdate_last_error_all.log"
set +e
PATH="$TMP_ROOT/bin13:/usr/bin:/bin" bash -c "$SILENT_APT_CMD" >/dev/null 2>&1
APT100_RC=$?
set -e
LOG13="$XDG_RUNTIME_DIR/aptupdate/aptupdate_last_error_all.log"
[[ -f "$LOG13" ]] || LOG13="$XDG_CACHE_HOME/tozhax.aptupdate.plasmoid/logs/aptupdate_last_error_all.log"
if [[ "$APT100_RC" -eq 0 ]] || ! grep -q '\[FAILED\] apt' "$LOG13" 2>/dev/null || grep -q '\[PKEXEC_FAILED\]' "$LOG13" 2>/dev/null; then
	fail "AC-2 apt-get exit 100 misclassified (rc=$APT100_RC log=$(cat "$LOG13" 2>/dev/null || true))"
else
	pass "AC-2 apt-get exit 100 logs [FAILED] apt cleanly instead of [PKEXEC_FAILED]"
fi

# Test 14 (AC-2): multi-repo silent_all_three with pkexec=127 + flatpak fail preserves [FAILED] flatpak
SILENT_ALL_THREE_CMD="$(get_cmd silent_all_three)"
mkdir -p "$TMP_ROOT/bin14"
cp -a "$TMP_ROOT/bin13/." "$TMP_ROOT/bin14/" 2>/dev/null || true
cat >"$TMP_ROOT/bin14/pkexec" <<'EOF'
#!/usr/bin/env bash
exit 127
EOF
cat >"$TMP_ROOT/bin14/flatpak" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
chmod +x "$TMP_ROOT/bin14/pkexec" "$TMP_ROOT/bin14/flatpak"
rm -f "$XDG_RUNTIME_DIR/aptupdate/aptupdate_all_pk_fp.log" "$XDG_CACHE_HOME/tozhax.aptupdate.plasmoid/logs/aptupdate_all_pk_fp.log"
set +e
PATH="$TMP_ROOT/bin14:/usr/bin:/bin" bash -c "$SILENT_ALL_THREE_CMD" >/dev/null 2>&1
PKFP_RC=$?
set -e
LOG14="$XDG_RUNTIME_DIR/aptupdate/aptupdate_all_pk_fp.log"
[[ -f "$LOG14" ]] || LOG14="$XDG_CACHE_HOME/tozhax.aptupdate.plasmoid/logs/aptupdate_all_pk_fp.log"
if [[ "$PKFP_RC" -eq 0 ]] || ! grep -q '\[PKEXEC_FAILED\]' "$LOG14" 2>/dev/null || ! grep -q '\[FAILED\] flatpak' "$LOG14" 2>/dev/null; then
	fail "AC-2 multi-repo pkexec=127 + flatpak fail lost [FAILED] flatpak (rc=$PKFP_RC log=$(cat "$LOG14" 2>/dev/null || true))"
else
	pass "AC-2 multi-repo silent update preserves both [PKEXEC_FAILED] and [FAILED] flatpak"
fi

# Test 15 (AC-2): default '; exec $SHELL' with failing innerCmd writes rc=1 while outer exits 0; notClose=false fails with 7
TERM_EXEC_SHELL_CMD="$(get_cmd term_exec_shell)"
TERM_PAUSE_FAIL_CMD="$(get_cmd term_pause_fail)"
mkdir -p "$TMP_ROOT/bin15"
for b in bash sh env mktemp mv chmod mkdir test rm cat printf; do
	if command -v "$b" >/dev/null 2>&1; then
		ln -sf "$(command -v "$b")" "$TMP_ROOT/bin15/$b"
	fi
done
cat >"$TMP_ROOT/bin15/konsole" <<'EOF'
#!/usr/bin/env bash
while [[ "$#" -gt 0 ]]; do
    case "$1" in
        -e) shift; exec "$@" ;;
        *) shift ;;
    esac
done
exit 127
EOF
chmod +x "$TMP_ROOT/bin15/konsole"
rm -f "$XDG_RUNTIME_DIR/aptupdate/term_rc_exec"
set +e
SHELL=/bin/true PATH="$TMP_ROOT/bin15:/usr/bin:/bin" bash -c "$TERM_EXEC_SHELL_CMD" >/dev/null 2>&1
EXEC_SHELL_OUTER_RC=$?
set -e
RC_EXEC_FILE="$XDG_RUNTIME_DIR/aptupdate/term_rc_exec"
[[ -f "$RC_EXEC_FILE" ]] || RC_EXEC_FILE="$XDG_CACHE_HOME/tozhax.aptupdate.plasmoid/logs/term_rc_exec"
RC_VAL="$(cat "$RC_EXEC_FILE" 2>/dev/null | tr -d '[:space:]' || true)"
set +e
printf '\n' | PATH="$TMP_ROOT/bin15:/usr/bin:/bin" bash -c "$TERM_PAUSE_FAIL_CMD" >/dev/null 2>&1
PAUSE_FAIL_RC=$?
set -e
if [[ "$EXEC_SHELL_OUTER_RC" -ne 0 ]] || [[ "$RC_VAL" != "1" ]] || [[ "$PAUSE_FAIL_RC" -ne 7 ]]; then
	fail "AC-2 terminal rc preservation failed (execShellOuter=$EXEC_SHELL_OUTER_RC rcVal='$RC_VAL' pauseRc=$PAUSE_FAIL_RC)"
else
	pass "AC-2 '; exec \$SHELL' preserves failing exit code 1 in rcFile and pause mode returns 7"
fi

# Test 16 (AC-3): setsid -w PGID tracking and buildSafeKillPgidAndRemoveCmd cleanup
PGID_WRAP_CMD="$(get_cmd silent_pgid_wrap)"
KILL_PGID_CMD="$(get_cmd kill_pgid_cmd)"
KILL_PGID_CMD="${KILL_PGID_CMD//__RUNTIME_DIR__/$XDG_RUNTIME_DIR}"
rm -f "$XDG_RUNTIME_DIR/aptupdate/test.pgid"
timeout 10 bash -c "$PGID_WRAP_CMD" >/dev/null 2>&1 &
PGID_BG_PID=$!
WAITED_PG=0
while [[ ! -s "$XDG_RUNTIME_DIR/aptupdate/test.pgid" ]] && [[ "$WAITED_PG" -lt 40 ]]; do
	sleep 0.05
	WAITED_PG=$((WAITED_PG + 1))
done
TRACKED_PGID="$(cat "$XDG_RUNTIME_DIR/aptupdate/test.pgid" 2>/dev/null | tr -cd '0-9' || true)"
if [[ -z "$TRACKED_PGID" ]] || [[ "$TRACKED_PGID" -le 1 ]]; then
	kill "$PGID_BG_PID" >/dev/null 2>&1 || true
	fail "AC-3 silent_pgid_wrap did not record valid PGID in test.pgid"
else
	bash -c "$KILL_PGID_CMD" >/dev/null 2>&1
	wait "$PGID_BG_PID" >/dev/null 2>&1 || true
	if [[ -e "$XDG_RUNTIME_DIR/aptupdate/test.pgid" ]] || kill -0 -- "-$TRACKED_PGID" 2>/dev/null; then
		fail "AC-3 kill_pgid_cmd left pgid file or live process group (-$TRACKED_PGID)"
	else
		pass "AC-3 setsid -w records PGID and buildSafeKillPgidAndRemoveCmd terminates group and deletes file"
	fi
fi

# Test 17 (AC-4): Symlink logDir refusal + Debug.qml dangling debug.log refusal & clear()
SYM_TARGET="$TMP_ROOT/sym_target"
SYM_LINK="$TMP_ROOT/sym_logdir"
mkdir -p "$SYM_TARGET"
ln -s "$SYM_TARGET" "$SYM_LINK"
TERM_SYM_CMD="$(get_cmd term_symlink_logdir)"
TERM_SYM_CMD="${TERM_SYM_CMD//__SYMLINK_LOGDIR__/$SYM_LINK}"
set +e
bash -c "$TERM_SYM_CMD" >/dev/null 2>&1
TERM_SYM_RC=$?
set -e
if [[ -e "$SYM_TARGET/term_rc_sym" ]] || [[ -n "$(ls -A "$SYM_TARGET")" ]]; then
	fail "AC-4 terminal command wrote into symlinked logDir (rc=$TERM_SYM_RC)"
else
	pass "AC-4 buildTerminalCommand refuses symlinked logDir cleanly"
fi

mkdir -p "$XDG_CACHE_HOME/tozhax.aptupdate.plasmoid"
rm -f "$XDG_CACHE_HOME/tozhax.aptupdate.plasmoid/debug.log" "$TMP_ROOT/victim_canary"
ln -s "$TMP_ROOT/victim_canary" "$XDG_CACHE_HOME/tozhax.aptupdate.plasmoid/debug.log"
cat >"$TMP_ROOT/tst_debug_sym_clear.qml" <<'EOF'
import QtQuick
import QtTest
import org.kde.plasma.plasmoid as PlasmoidMod

Item {
    width: 64
    height: 64
    property var plasmoid: QtObject {
        property string id: "test-debug-sym"
        property var configuration: PlasmoidMod.Plasmoid.configuration
    }
    TestCase {
        name: "DebugSymClear"
        when: windowShown
        function test_dangling_symlink_and_clear() {
            var comp = Qt.createComponent("file://__ROOT_DIR__/tozhax.aptupdate.plasmoid/contents/service/Debug.qml")
            compare(comp.status, Component.Ready, comp.errorString())
            var d = comp.createObject(parent)
            verify(d !== null)
            d.log("should-not-follow-symlink", false)
            d.flushNow()
            var w = 0
            while (d.isFlushing && w < 3000) { wait(50); w += 50 }
            wait(80)
            d.destroy()
        }
    }
}
EOF
python3 - "$TMP_ROOT/tst_debug_sym_clear.qml" "$ROOT_DIR" <<'PY'
import sys
p, root = sys.argv[1], sys.argv[2]
txt = open(p, "r", encoding="utf-8").read().replace("__ROOT_DIR__", root)
open(p, "w", encoding="utf-8").write(txt)
PY
QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -import "$MOCKS_DIR" -input "$TMP_ROOT/tst_debug_sym_clear.qml" >/dev/null 2>&1 || true
if [[ -e "$TMP_ROOT/victim_canary" ]]; then
	fail "AC-4 Debug.qml followed dangling debug.log symlink!"
else
	pass "AC-4 Debug.qml refuses dangling debug.log symlink cleanly"
fi

rm -f "$XDG_CACHE_HOME/tozhax.aptupdate.plasmoid/debug.log"
cat >"$TMP_ROOT/tst_debug_clear.qml" <<'EOF'
import QtQuick
import QtTest
import org.kde.plasma.plasmoid as PlasmoidMod

Item {
    width: 64
    height: 64
    property var plasmoid: QtObject {
        property string id: "test-debug-clear"
        property var configuration: PlasmoidMod.Plasmoid.configuration
    }
    TestCase {
        name: "DebugClear"
        when: windowShown
        function test_write_then_clear() {
            var comp = Qt.createComponent("file://__ROOT_DIR__/tozhax.aptupdate.plasmoid/contents/service/Debug.qml")
            compare(comp.status, Component.Ready, comp.errorString())
            var d = comp.createObject(parent)
            verify(d !== null)
            d.log("entry-before-clear", false)
            d.flushNow()
            var w = 0
            while (d.isFlushing && w < 3000) { wait(50); w += 50 }
            wait(50)
            d.clear()
            w = 0
            while (d.isFlushing && w < 3000) { wait(50); w += 50 }
            wait(50)
            d.destroy()
        }
    }
}
EOF
python3 - "$TMP_ROOT/tst_debug_clear.qml" "$ROOT_DIR" <<'PY'
import sys
p, root = sys.argv[1], sys.argv[2]
txt = open(p, "r", encoding="utf-8").read().replace("__ROOT_DIR__", root)
open(p, "w", encoding="utf-8").write(txt)
PY
if ! QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -import "$MOCKS_DIR" -input "$TMP_ROOT/tst_debug_clear.qml" >"$TMP_ROOT/dbg_clr.out" 2>&1 || [[ ! -f "$XDG_CACHE_HOME/tozhax.aptupdate.plasmoid/debug.log" ]] || [[ -s "$XDG_CACHE_HOME/tozhax.aptupdate.plasmoid/debug.log" ]]; then
	fail "AC-4 Debug.qml.clear() did not truncate debug.log to 0 bytes ($(cat "$TMP_ROOT/dbg_clr.out" 2>/dev/null || true))"
else
	pass "AC-4 Debug.qml.clear() empties debug.log with atomic rewrite"
fi

# Test 18 (Security): Double-quote & command substitution isolation in buildSafeReadAndRemoveCmd & buildSafeRemoveCmd
mkdir -p "$TMP_ROOT/payload_dir"
SAFE_READ_CMD="$(get_cmd safe_read_payload)"
SAFE_READ_CMD="${SAFE_READ_CMD//__PAYLOAD_DIR__/$TMP_ROOT/payload_dir}"
SAFE_RM_CMD="$(get_cmd safe_remove_payload)"
SAFE_RM_CMD="${SAFE_RM_CMD//__PAYLOAD_DIR__/$TMP_ROOT/payload_dir}"
WEIRD_READ_FILE="$TMP_ROOT/payload_dir/x\"\$(touch pwned_read)\"y.txt"
WEIRD_RM_FILE="$TMP_ROOT/payload_dir/x\"\$(touch pwned_rm)\"y.txt"
printf 'literal-safe-ok\n' >"$WEIRD_READ_FILE"
printf 'literal-rm-ok\n' >"$WEIRD_RM_FILE"
READ_PAYLOAD_OUT="$(cd "$TMP_ROOT/payload_dir" && bash -c "$SAFE_READ_CMD")"
(cd "$TMP_ROOT/payload_dir" && bash -c "$SAFE_RM_CMD")
if [[ "$READ_PAYLOAD_OUT" != "literal-safe-ok" ]] || [[ -e "$TMP_ROOT/payload_dir/pwned_read" ]] || [[ -e "$TMP_ROOT/payload_dir/pwned_rm" ]] || [[ -e "$WEIRD_READ_FILE" ]] || [[ -e "$WEIRD_RM_FILE" ]]; then
	fail "Security: safe read/remove payload isolation failed (out='$READ_PAYLOAD_OUT')"
else
	pass "Security: buildSafeReadAndRemoveCmd and buildSafeRemoveCmd treat quotes and \$() strictly literally"
fi

# Test 19 (AC-3): connectivityCmd rejects loopback 'dev lo' as offline '0'
mkdir -p "$TMP_ROOT/bin19"
for b in bash sh grep echo; do
	ln -sf "$(command -v "$b")" "$TMP_ROOT/bin19/$b"
done
cat >"$TMP_ROOT/bin19/ip" <<'EOF'
#!/usr/bin/env bash
if [[ "$*" == *"route get 1.1.1.1"* ]]; then
    echo "1.1.1.1 dev lo src 127.0.0.1 uid 1000"
    exit 0
fi
exit 1
EOF
cat >"$TMP_ROOT/bin19/nmcli" <<'EOF'
#!/usr/bin/env bash
echo "none"
EOF
chmod +x "$TMP_ROOT/bin19/ip" "$TMP_ROOT/bin19/nmcli"
CONN_LO="$(PATH="$TMP_ROOT/bin19:/usr/bin:/bin" bash -c "$CONN_CMD" || true)"
if [[ "$CONN_LO" != "0" ]]; then
	fail "AC-3 connectivityCmd treated loopback dev lo as online (got='$CONN_LO')"
else
	pass "AC-3 connectivityCmd treats loopback 'dev lo' as offline ('0')"
fi

# Test 20 (AC-3): checkLock ps -u 0 active vs -s simulation + PackageKit Locked=true across gdbus/busctl/qdbus6
mkdir -p "$TMP_ROOT/bin20"
for b in bash sh awk grep echo; do
	ln -sf "$(command -v "$b")" "$TMP_ROOT/bin20/$b"
done
cat >"$TMP_ROOT/bin20/fuser" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
cat >"$TMP_ROOT/bin20/pgrep" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
cat >"$TMP_ROOT/bin20/ps" <<'EOF'
#!/usr/bin/env bash
echo "apt-get         apt-get -s --with-new-pkgs upgrade"
EOF
chmod +x "$TMP_ROOT/bin20/fuser" "$TMP_ROOT/bin20/pgrep" "$TMP_ROOT/bin20/ps"
PS_SIM="$(PATH="$TMP_ROOT/bin20:/usr/bin:/bin" bash -c "$LOCK_CMD" || true)"
cat >"$TMP_ROOT/bin20/ps" <<'EOF'
#!/usr/bin/env bash
echo "apt-get         apt-get upgrade"
EOF
chmod +x "$TMP_ROOT/bin20/ps"
PS_ACT="$(PATH="$TMP_ROOT/bin20:/usr/bin:/bin" bash -c "$LOCK_CMD" || true)"

cat >"$TMP_ROOT/bin20/ps" <<'EOF'
#!/usr/bin/env bash
echo "packagekitd     /usr/libexec/packagekitd"
EOF
cat >"$TMP_ROOT/bin20/pgrep" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
cat >"$TMP_ROOT/bin20/gdbus" <<'EOF'
#!/usr/bin/env bash
if [[ "$*" == *"GetTransactionList"* ]]; then echo "(@ao [],)"; else echo "(<true>,)"; fi
EOF
chmod +x "$TMP_ROOT/bin20/ps" "$TMP_ROOT/bin20/pgrep" "$TMP_ROOT/bin20/gdbus"
PK_LOCK_GDBUS="$(PATH="$TMP_ROOT/bin20" bash -c "$LOCK_CMD" || true)"

rm -f "$TMP_ROOT/bin20/gdbus"
cat >"$TMP_ROOT/bin20/busctl" <<'EOF'
#!/usr/bin/env bash
if [[ "$*" == *"GetTransactionList"* ]]; then echo "ao 0"; else echo "b true"; fi
EOF
chmod +x "$TMP_ROOT/bin20/busctl"
PK_LOCK_BUSCTL="$(PATH="$TMP_ROOT/bin20" bash -c "$LOCK_CMD" || true)"

rm -f "$TMP_ROOT/bin20/busctl"
cat >"$TMP_ROOT/bin20/qdbus6" <<'EOF'
#!/usr/bin/env bash
if [[ "$*" == *"GetTransactionList"* ]]; then echo ""; else echo "true"; fi
EOF
chmod +x "$TMP_ROOT/bin20/qdbus6"
PK_LOCK_QDBUS6="$(PATH="$TMP_ROOT/bin20" bash -c "$LOCK_CMD" || true)"

if [[ "$PS_SIM" != "0" ]] || [[ "$PS_ACT" != "1" ]] || [[ "$PK_LOCK_GDBUS" != "1" ]] || [[ "$PK_LOCK_BUSCTL" != "1" ]] || [[ "$PK_LOCK_QDBUS6" != "1" ]]; then
	fail "AC-3 checkLock matrix failed (sim=$PS_SIM act=$PS_ACT gdbus=$PK_LOCK_GDBUS busctl=$PK_LOCK_BUSCTL qdbus6=$PK_LOCK_QDBUS6)"
else
	pass "AC-3 checkLock distinguishes ps -u 0 active vs -s and checks PackageKit Locked=true via gdbus/busctl/qdbus6"
fi

# Test 21 (AC-3): count_apt/list_apt pipefail exit 100 + new-dep exclusion + buildListSnapCmd formatting
mkdir -p "$TMP_ROOT/bin21"
for b in bash sh awk tail cat rm mktemp grep; do
	ln -sf "$(command -v "$b")" "$TMP_ROOT/bin21/$b"
done
cat >"$TMP_ROOT/bin21/apt-get" <<'EOF'
#!/usr/bin/env bash
echo "E: Could not open lock file" >&2
exit 100
EOF
chmod +x "$TMP_ROOT/bin21/apt-get"
set +e
PATH="$TMP_ROOT/bin21:/usr/bin:/bin" bash -c "$COUNT_APT_CMD" >/dev/null 2>&1
CNT_ERR_RC=$?
PATH="$TMP_ROOT/bin21:/usr/bin:/bin" bash -c "$LIST_APT_CMD" >/dev/null 2>&1
LST_ERR_RC=$?
set -e

cat >"$TMP_ROOT/bin21/apt-get" <<'EOF'
#!/usr/bin/env bash
cat <<'OUT'
Inst bash [5.2-1] (5.2-2 Ubuntu:24.04/noble-updates [amd64])
Inst libnewdep (1.0-1 Ubuntu:24.04/noble [amd64])
Conf libnewdep (1.0-1 Ubuntu:24.04/noble [amd64])
Conf bash (5.2-2 Ubuntu:24.04/noble-updates [amd64])
OUT
EOF
cat >"$TMP_ROOT/bin21/snap" <<'EOF'
#!/usr/bin/env bash
cat <<'OUT'
Name     Version   Rev   Tracking       Publisher  Notes
firefox  130.0-1   5000  latest/stable  mozilla    -
OUT
EOF
chmod +x "$TMP_ROOT/bin21/apt-get" "$TMP_ROOT/bin21/snap"
NEWDEP_CNT="$(PATH="$TMP_ROOT/bin21:/usr/bin:/bin" bash -c "$COUNT_APT_CMD" || true)"
NEWDEP_LST="$(PATH="$TMP_ROOT/bin21:/usr/bin:/bin" bash -c "$LIST_APT_CMD" || true)"
SNAP_LIST_CMD="$(get_cmd list_snap)"
SNAP_LST_OUT="$(PATH="$TMP_ROOT/bin21:/usr/bin:/bin" bash -c "$SNAP_LIST_CMD" || true)"
if [[ "$CNT_ERR_RC" -ne 100 ]] || [[ "$LST_ERR_RC" -ne 100 ]] || [[ "$NEWDEP_CNT" != "1" ]] || grep -q "libnewdep" <<<"$NEWDEP_LST" || ! grep -q $'^firefox\tfirefox\tsnap\t130\.0-1\t130\.0-1$' <<<"$SNAP_LST_OUT"; then
	fail "AC-3 count/list pipefail or newdep/snap failed (cntRc=$CNT_ERR_RC lstRc=$LST_ERR_RC cnt='$NEWDEP_CNT' snap='$SNAP_LST_OUT')"
else
	pass "AC-3 count_apt/list_apt preserve pipefail exit 100, exclude new-install deps, and format list_snap"
fi

# Test 22 (AC-4): sendNotify '--' delimiter before leading-dash args in notify-send and gdbus
NOTIFY_DASH_CMD="$(get_cmd send_notify_dash)"
mkdir -p "$TMP_ROOT/bin22"
for b in bash sh echo env; do
	ln -sf "$(command -v "$b")" "$TMP_ROOT/bin22/$b"
done
cat >"$TMP_ROOT/bin22/notify-send" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$@" >"$TMP_ROOT/notify_args"
exit 0
EOF
chmod +x "$TMP_ROOT/bin22/notify-send"
PATH="$TMP_ROOT/bin22" bash -c "$NOTIFY_DASH_CMD" >/dev/null 2>&1
if ! grep -q -- '-- ' <<<"$NOTIFY_CMD" || ! grep -Fxq -- "--" "$TMP_ROOT/notify_args" || ! grep -q -- "Notify -- 'APT Update Counter'" <<<"$NOTIFY_DASH_CMD"; then
	fail "AC-4 sendNotify missing '--' delimiter guard for notify-send or gdbus"
else
	pass "AC-4 sendNotify passes '--' delimiter before leading-dash arguments cleanly"
fi

# Test 23 (Packaging): scripts/package.sh with relative ./rel_out and __pycache__ pruning
mkdir -p "$TMP_ROOT/pkg_repo"
cp -a "$ROOT_DIR/scripts" "$TMP_ROOT/pkg_repo/"
cp -a "$ROOT_DIR/tozhax.aptupdate.plasmoid" "$TMP_ROOT/pkg_repo/"
mkdir -p "$TMP_ROOT/pkg_repo/tozhax.aptupdate.plasmoid/contents/__pycache__"
touch "$TMP_ROOT/pkg_repo/tozhax.aptupdate.plasmoid/contents/__pycache__/junk.pyc"
(cd "$TMP_ROOT" && "$TMP_ROOT/pkg_repo/scripts/package.sh" ./rel_out >/dev/null 2>&1)
PKG_OUT_FILE="$(ls "$TMP_ROOT/rel_out"/*.plasmoid 2>/dev/null | head -n1 || true)"
if [[ -z "$PKG_OUT_FILE" ]] || ! unzip -tq "$PKG_OUT_FILE" >/dev/null 2>&1 || unzip -Z1 "$PKG_OUT_FILE" | grep -q "__pycache__"; then
	fail "Packaging relative OUT_DIR or __pycache__ exclusion failed (file='$PKG_OUT_FILE')"
else
	pass "Packaging supports relative ./rel_out and prunes __pycache__"
fi

# Test 24 (Milestone 56 AC-2): getListFlatpakCmd queries active/commit without download-size and emits 8-col output when commits exist
mkdir -p "$TMP_ROOT/bin24"
cat >"$TMP_ROOT/bin24/flatpak" <<'EOF'
#!/usr/bin/env bash
if [[ "$1" == "list" ]]; then
    printf 'org.blender.Blender\tstable\t5.2\tf97247d9e87d0000111122223333444455556666\n'
    printf 'org.blender.Blender.Codecs\tstable\t\t2bbd555a9031aaaabbbbccccddddeeeeffff0000\n'
    printf 'org.telegram.desktop\tstable\t7.4.3\t3da0f2a359b01111222233334444555566667777\n'
    printf 'org.gnome.Platform\t46\t46\taaa111122223333\n'
    printf 'org.gnome.Platform\t47\t47\tbbb222233334444\n'
else
    printf 'org.blender.Blender\tBlender\tstable\t5.2\t3e510e350730aaaabbbbccccddddeeeeffff1111\n'
    printf 'org.blender.Blender.Codecs\tCodecs\tstable\t\t102459c033d41111222233334444555566667777\n'
    printf 'org.telegram.desktop\tTelegram Desktop\tstable\t7.4.1\t9fe9eee3feec1111222233334444555566667777\n'
    printf 'org.gnome.Platform\tGNOME Platform\t46\t46\tddd444455556666\n'
    printf 'org.gnome.Platform\tGNOME Platform\t47\t47\tccc333344445555\n'
    printf 'org.remoteonly.App\tRemoteOnly\tstable\t2.0\teee555566667777\n'
fi
EOF
chmod +x "$TMP_ROOT/bin24/flatpak"
FLATPAK_COMMIT_CMD="$(get_cmd list_flatpak)"
FLATPAK_COMMIT_OUT="$(PATH="$TMP_ROOT/bin24:/usr/bin:/bin" bash -c "$FLATPAK_COMMIT_CMD" || true)"
if [[ "$FLATPAK_COMMIT_CMD" != *"--columns=application,branch,version,active"* ]] ||
	[[ "$FLATPAK_COMMIT_CMD" != *"--columns=application,name,branch,version,commit"* ]] ||
	[[ "$FLATPAK_COMMIT_CMD" == *"download-size"* ]] ||
	! grep -q $'^org\.blender\.Blender\tBlender\tflatpak\t5\.2\t5\.2\tstable\tf97247d9e87d0000111122223333444455556666\t3e510e350730aaaabbbbccccddddeeeeffff1111$' <<<"$FLATPAK_COMMIT_OUT" ||
	! grep -q $'^org\.blender\.Blender\.Codecs\tCodecs\tflatpak\tstable\tstable\tstable\t2bbd555a9031aaaabbbbccccddddeeeeffff0000\t102459c033d41111222233334444555566667777$' <<<"$FLATPAK_COMMIT_OUT" ||
	! grep -q $'^org\.telegram\.desktop\tTelegram Desktop\tflatpak\t7\.4\.3\t7\.4\.1\tstable\t3da0f2a359b01111222233334444555566667777\t9fe9eee3feec1111222233334444555566667777$' <<<"$FLATPAK_COMMIT_OUT" ||
	! grep -q $'^org\.gnome\.Platform\tGNOME Platform\tflatpak\t46\t46\t46\taaa111122223333\tddd444455556666$' <<<"$FLATPAK_COMMIT_OUT" ||
	! grep -q $'^org\.gnome\.Platform\tGNOME Platform\tflatpak\t47\t47\t47\tbbb222233334444\tccc333344445555$' <<<"$FLATPAK_COMMIT_OUT" ||
	! grep -q $'^org\.remoteonly\.App\tRemoteOnly\tflatpak\t-\t2\.0\tstable\t\teee555566667777$' <<<"$FLATPAK_COMMIT_OUT"; then
	fail "Milestone 56 AC-2 getListFlatpakCmd commit extraction or download-size exclusion failed (cmd='$FLATPAK_COMMIT_CMD', out='$FLATPAK_COMMIT_OUT')"
else
	pass "Milestone 56 AC-2 getListFlatpakCmd queries active/commit without download-size and preserves per-branch commits"
fi

# Test 25 (Milestone 57 AC-2): buildSilentWrapper captures sanitized stderr into logfile and echoes stderr on failure
mkdir -p "$TMP_ROOT/bin25"
cp -a "$TMP_ROOT/bin13/." "$TMP_ROOT/bin25/" 2>/dev/null || true
cat >"$TMP_ROOT/bin25/apt-get" <<'EOF'
#!/usr/bin/env bash
echo "E: Unable to locate package broken-demo-pkg" >&2
exit 100
EOF
chmod +x "$TMP_ROOT/bin25/apt-get"
rm -f "$XDG_RUNTIME_DIR/aptupdate/aptupdate_last_error_all.log" "$XDG_CACHE_HOME/tozhax.aptupdate.plasmoid/logs/aptupdate_last_error_all.log"
set +e
STDERR25="$(PATH="$TMP_ROOT/bin25:/usr/bin:/bin" bash -c "$SILENT_APT_CMD" 2>&1 >/dev/null)"
RC25=$?
set -e
LOG25="$XDG_RUNTIME_DIR/aptupdate/aptupdate_last_error_all.log"
[[ -f "$LOG25" ]] || LOG25="$XDG_CACHE_HOME/tozhax.aptupdate.plasmoid/logs/aptupdate_last_error_all.log"
if [[ "$RC25" -ne 1 ]] || ! grep -q '\[FAILED\] apt' "$LOG25" 2>/dev/null || ! grep -q '\[STDERR\]' "$LOG25" 2>/dev/null || ! grep -q 'Unable to locate package broken-demo-pkg' "$LOG25" 2>/dev/null || [[ "$STDERR25" != *"Unable to locate package broken-demo-pkg"* ]]; then
	fail "Milestone 57 AC-2 silent stderr capture failed (rc=$RC25 stderr='$STDERR25' log='$(cat "$LOG25" 2>/dev/null || true)')"
else
	pass "Milestone 57 AC-2 buildSilentWrapper captures failure stderr into logfile and preserves stderr stream"
fi

# Test 26 (Milestone 57 AC-3): aptIndexProbeCmd prefers Ubuntu update-success-stamp and falls back to Debian lists/partial mtime
APT_PROBE_TPL="$(get_cmd apt_index_probe)"
mkdir -p "$TMP_ROOT/apt_ubuntu/lists/partial" "$TMP_ROOT/apt_debian/lists/partial"
NOW_EPOCH="$(date +%s)"
ONE_DAY_AGO=$((NOW_EPOCH - 86400))
TEN_DAYS_AGO=$((NOW_EPOCH - 864000))
touch -d "@$TEN_DAYS_AGO" "$TMP_ROOT/apt_ubuntu/lists/repo_InRelease" "$TMP_ROOT/apt_ubuntu/lists/partial" "$TMP_ROOT/apt_ubuntu/lists"
touch -d "@$ONE_DAY_AGO" "$TMP_ROOT/apt_ubuntu/update-success-stamp"
UBUNTU_PROBE_CMD="${APT_PROBE_TPL//__STAMP_PATH__/$TMP_ROOT/apt_ubuntu/update-success-stamp}"
UBUNTU_PROBE_CMD="${UBUNTU_PROBE_CMD//__LISTS_DIR__/$TMP_ROOT/apt_ubuntu/lists}"
UBUNTU_TS="$(bash -c "$UBUNTU_PROBE_CMD" | tr -d '[:space:]')"

touch -d "@$TEN_DAYS_AGO" "$TMP_ROOT/apt_debian/lists/repo_InRelease" "$TMP_ROOT/apt_debian/lists"
touch -d "@$ONE_DAY_AGO" "$TMP_ROOT/apt_debian/lists/partial"
DEBIAN_PROBE_CMD="${APT_PROBE_TPL//__STAMP_PATH__/$TMP_ROOT/apt_debian/update-success-stamp}"
DEBIAN_PROBE_CMD="${DEBIAN_PROBE_CMD//__LISTS_DIR__/$TMP_ROOT/apt_debian/lists}"
DEBIAN_TS="$(bash -c "$DEBIAN_PROBE_CMD" | tr -d '[:space:]')"

if [[ "$UBUNTU_TS" != "$ONE_DAY_AGO" ]] || [[ "$DEBIAN_TS" != "$ONE_DAY_AGO" ]]; then
	fail "Milestone 57 AC-3 aptIndexProbeCmd Ubuntu/Debian timestamp mismatch (expected=$ONE_DAY_AGO ubuntu='$UBUNTU_TS' debian='$DEBIAN_TS')"
else
	pass "Milestone 57 AC-3 aptIndexProbeCmd prefers Ubuntu update-success-stamp and falls back to Debian lists/partial mtime"
fi

# Test 27 (Milestone 57 AC-4): Chunked cache.json write (>150 KiB with quotes & Unicode) avoids E2BIG and writes atomically
CHUNK_CACHE_DIR="$TMP_ROOT/chunk_cache"
mkdir -p "$CHUNK_CACHE_DIR"
chmod 0700 "$CHUNK_CACHE_DIR"
set +e
python3 - "$EXPORT_OUT" "$CHUNK_CACHE_DIR" <<'PY' >"$TMP_ROOT/chunk_test.out" 2>&1
import json, os, stat, subprocess, sys

export_path, cache_dir = sys.argv[1], sys.argv[2]
expected = None
cmds = None
with open(export_path, "r", encoding="utf-8", errors="replace") as fh:
    for line in fh:
        if "EXPORT_CMD|chunked_cache_expected|" in line:
            expected = json.loads(line.split("EXPORT_CMD|chunked_cache_expected|", 1)[1].strip())
        elif "EXPORT_CMD|chunked_cache_cmds|" in line:
            cmds = json.loads(line.split("EXPORT_CMD|chunked_cache_cmds|", 1)[1].strip())

assert expected and len(expected.encode("utf-8")) > 150000, f"Expected >150 KiB payload, got {len((expected or '').encode('utf-8'))}"
assert cmds and len(cmds) >= 4, f"Expected >= 4 chunks, got {len(cmds or [])}"

for idx, c in enumerate(cmds):
    real_c = c.replace("__CACHE_DIR__", cache_dir)
    byte_len = len(real_c.encode("utf-8"))
    assert byte_len < 65536, f"Chunk {idx} exceeded 64 KiB budget ({byte_len} bytes)"
    res = subprocess.run(["bash", "-c", real_c], capture_output=True, text=True)
    assert res.returncode == 0, f"Chunk {idx} failed rc={res.returncode}: {res.stderr}"

out_file = os.path.join(cache_dir, "cache.json")
assert os.path.isfile(out_file), "cache.json missing"
mode = stat.S_IMODE(os.stat(out_file).st_mode)
assert mode == 0o600, f"Expected 0600, got {oct(mode)}"
actual = open(out_file, "r", encoding="utf-8").read()
assert actual == expected, f"Chunked payload mismatch ({len(actual)} vs {len(expected)})"
leftovers = [f for f in os.listdir(cache_dir) if f.startswith("cache.stage.")]
assert not leftovers, f"Leftover stage files: {leftovers}"
print("CHUNK_OK")
PY
set -e
if [[ "$(cat "$TMP_ROOT/chunk_test.out" 2>/dev/null || true)" != "CHUNK_OK" ]]; then
	fail "Milestone 57 AC-4 chunked cache.json write failed: $(cat "$TMP_ROOT/chunk_test.out" 2>/dev/null || true)"
else
	pass "Milestone 57 AC-4 chunked cache.json write (>150 KiB with quotes & Unicode) succeeded atomically without E2BIG"
fi

# Test 28 (Milestone 57 AC-4): Missing terminal under systemd-run exits 127 & atomic notCloseCommand rcFile appears before suffix ends
MISSING_TERM_CMD="$(get_cmd missing_term_scoped)"
MISSING_TERM_CMD="${MISSING_TERM_CMD//__LOG_DIR__/$XDG_RUNTIME_DIR/aptupdate}"
set +e
bash -c "$MISSING_TERM_CMD" >/dev/null 2>&1
MISSING_TERM_RC=$?
set -e

ATOMIC_NC_CMD="$(get_cmd atomic_notclose_cmd)"
ATOMIC_NC_DIR="$TMP_ROOT/atomic_rc_dir"
mkdir -p "$ATOMIC_NC_DIR"
chmod 0700 "$ATOMIC_NC_DIR"
ATOMIC_NC_CMD="${ATOMIC_NC_CMD//__LOG_DIR__/$ATOMIC_NC_DIR}"
bash -c "$ATOMIC_NC_CMD" >/dev/null 2>&1 &
ATOMIC_BG_PID=$!
sleep 0.08
EXISTED_EARLY=0
[[ -e "$ATOMIC_NC_DIR/atomic_rc_test" ]] && EXISTED_EARLY=1
WAITED_RC=0
while [[ ! -f "$ATOMIC_NC_DIR/atomic_rc_test" ]] && [[ "$WAITED_RC" -lt 25 ]]; do
	sleep 0.05
	WAITED_RC=$((WAITED_RC + 1))
done
STILL_ALIVE=0
kill -0 "$ATOMIC_BG_PID" 2>/dev/null && STILL_ALIVE=1
ATOMIC_RC_VAL="$(cat "$ATOMIC_NC_DIR/atomic_rc_test" 2>/dev/null | tr -d '[:space:]' || true)"
wait "$ATOMIC_BG_PID" >/dev/null 2>&1 || true

if [[ "$MISSING_TERM_RC" -ne 127 ]] || [[ "$EXISTED_EARLY" -ne 0 ]] || [[ "$ATOMIC_RC_VAL" != "0" ]] || [[ "$STILL_ALIVE" -ne 1 ]]; then
	fail "Milestone 57 AC-4 missing terminal / atomic notClose rcFile failed (missingRc=$MISSING_TERM_RC early=$EXISTED_EARLY rcVal='$ATOMIC_RC_VAL' alive=$STILL_ALIVE)"
else
	pass "Milestone 57 AC-4 missing terminal exits 127 under systemd-run and atomic rcFile appears before notClose suffix ends"
fi

# Test 29 (Milestone 57 AC-4): ConfigDefaults.qml 100% parity with main.xml & repo hygiene invariants
set +e
python3 - "$ROOT_DIR" <<'PY' >"$TMP_ROOT/parity_test.out" 2>&1
import json, os, re, sys, xml.etree.ElementTree as ET

root = sys.argv[1]
ns = {"k": "http://www.kde.org/standards/kcfg/1.0"}
tree = ET.parse(os.path.join(root, "tozhax.aptupdate.plasmoid/contents/config/main.xml"))
xml_entries = {}
for entry in tree.findall(".//k:entry", ns):
    name = entry.attrib["name"]
    typ = entry.attrib["type"]
    default_el = entry.find("k:default", ns)
    default_val = default_el.text if (default_el is not None and default_el.text is not None) else ""
    if typ == "Bool":
        expected = default_val.strip().lower()
    elif typ in ("Int", "Enum"):
        expected = default_val.strip()
    else:
        expected = f'"{default_val}"'
    xml_entries[name] = expected

qml_text = open(os.path.join(root, "tests/mocks/org/kde/plasma/plasmoid/ConfigDefaults.qml"), "r", encoding="utf-8").read()
qml_entries = {m.group(2): m.group(3).strip() for m in re.finditer(r"property\s+(\w+)\s+(\w+)\s*:\s*(.+)", qml_text)}
assert xml_entries == qml_entries, f"ConfigDefaults parity drift: xml_only={set(xml_entries)-set(qml_entries)} qml_only={set(qml_entries)-set(xml_entries)}"

meta = json.load(open(os.path.join(root, "tozhax.aptupdate.plasmoid/metadata.json"), "r", encoding="utf-8"))
kp = meta.get("KPlugin") or {}
assert kp.get("Id") == "tozhax.aptupdate.plasmoid", f"KPlugin.Id changed: {kp.get('Id')}"
assert "Depends" not in kp, "metadata.json must not declare Depends"
print(f"PARITY_OK:{len(xml_entries)}")
PY
set -e
if [[ "$(cat "$TMP_ROOT/parity_test.out" 2>/dev/null || true)" != PARITY_OK:* ]]; then
	fail "Milestone 57 AC-4 ConfigDefaults/metadata parity failed: $(cat "$TMP_ROOT/parity_test.out" 2>/dev/null || true)"
else
	pass "Milestone 57 AC-4 ConfigDefaults.qml matches main.xml 100% ($(cat "$TMP_ROOT/parity_test.out")) and metadata.json invariants hold"
fi

# Test 30 (Milestone 57 AC-5): buildListFwupdCmd handles 1.9.x exit 2, 2.x exit 0 empty, pending JSON, real failures, and never runs refresh
LIST_FWUPD_CMD="$(get_cmd list_fwupd)"
mkdir -p "$TMP_ROOT/bin30"
for b in bash sh timeout mktemp cat rm tail printf; do
	ln -sf "$(command -v "$b")" "$TMP_ROOT/bin30/$b"
done
cat >"$TMP_ROOT/bin30/fwupdmgr" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"$TMP_ROOT/fwupd_calls.log"
case "\${FWUPD_TEST_MODE:-2x_empty}" in
    19x_exit2)
        echo "Devices with no available firmware updates: System Firmware" >&2
        exit 2
        ;;
    2x_empty)
        printf '{"Devices": []}\n'
        exit 0
        ;;
    pending)
        printf '{"Devices":[{"DeviceId":"dev-bios-1","Name":"System Firmware","Version":"0.1.32","Releases":[{"Version":"0.1.35","Homepage":"https://fwupd.org/lvfs/devices/dev-bios-1"}]}]}\n'
        exit 0
        ;;
    fail_daemon)
        echo "Failed to connect to daemon: timeout" >&2
        exit 1
        ;;
esac
EOF
chmod +x "$TMP_ROOT/bin30/fwupdmgr"
rm -f "$TMP_ROOT/fwupd_calls.log"
set +e
FW19_OUT="$(FWUPD_TEST_MODE=19x_exit2 PATH="$TMP_ROOT/bin30" bash -c "$LIST_FWUPD_CMD" 2>"$TMP_ROOT/fw19.err")"
FW19_RC=$?
FW20_OUT="$(FWUPD_TEST_MODE=2x_empty PATH="$TMP_ROOT/bin30" bash -c "$LIST_FWUPD_CMD" 2>"$TMP_ROOT/fw20.err")"
FW20_RC=$?
FWPEND_OUT="$(FWUPD_TEST_MODE=pending PATH="$TMP_ROOT/bin30" bash -c "$LIST_FWUPD_CMD" 2>"$TMP_ROOT/fwpend.err")"
FWPEND_RC=$?
FWFAIL_OUT="$(FWUPD_TEST_MODE=fail_daemon PATH="$TMP_ROOT/bin30" bash -c "$LIST_FWUPD_CMD" 2>"$TMP_ROOT/fwfail.err")"
FWFAIL_RC=$?
set -e
if [[ "$LIST_FWUPD_CMD" != *"LC_ALL=C timeout --kill-after=5s 20s fwupdmgr get-updates --json"* ]] ||
	[[ "$LIST_FWUPD_CMD" == *"refresh"* ]] ||
	[[ "$LIST_FWUPD_CMD" == *"pkexec"* ]] ||
	grep -q "refresh" "$TMP_ROOT/fwupd_calls.log" ||
	[[ "$FW19_RC" -ne 0 ]] || [[ "$FW19_OUT" != '{"Devices":[]}' ]] || [[ -s "$TMP_ROOT/fw19.err" ]] ||
	[[ "$FW20_RC" -ne 0 ]] || [[ "$FW20_OUT" != '{"Devices": []}' ]] ||
	[[ "$FWPEND_RC" -ne 0 ]] || [[ "$FWPEND_OUT" != *"System Firmware"* ]] ||
	[[ "$FWFAIL_RC" -ne 1 ]] || ! grep -q "Failed to connect to daemon" "$TMP_ROOT/fwfail.err"; then
	fail "Milestone 57 AC-5 buildListFwupdCmd matrix failed (rc19=$FW19_RC out19='$FW19_OUT' rc20=$FW20_RC pendRc=$FWPEND_RC failRc=$FWFAIL_RC failErr='$(cat "$TMP_ROOT/fwfail.err")')"
else
	pass "Milestone 57 AC-5 buildListFwupdCmd handles 1.9.x exit 2, 2.x exit 0, pending JSON, failure exit 1, and never calls refresh"
fi

# Test 31 (Milestone 57 AC-5): buildFwupdGuidanceCmd launches Discover, falls back to terminal, honors preferTerminal, and exits 127 when both missing
FW_DISC_CMD="$(get_cmd fwupd_guidance_discover)"
FW_TERM_CMD="$(get_cmd fwupd_guidance_terminal)"
FW_MISS_CMD="$(get_cmd fwupd_guidance_missing)"
mkdir -p "$TMP_ROOT/bin31_both" "$TMP_ROOT/bin31_term" "$TMP_ROOT/bin31_none" "$TMP_ROOT/cwd31"
for d in "$TMP_ROOT/bin31_both" "$TMP_ROOT/bin31_term" "$TMP_ROOT/bin31_none"; do
	for b in bash sh nohup echo; do
		ln -sf "$(command -v "$b")" "$d/$b"
	done
done
cat >"$TMP_ROOT/bin31_both/plasma-discover" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >"$TMP_ROOT/disc_called"
EOF
cat >"$TMP_ROOT/bin31_both/konsole" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >"$TMP_ROOT/term_called_both"
EOF
cat >"$TMP_ROOT/bin31_term/konsole" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >"$TMP_ROOT/term_called_fallback"
EOF
chmod +x "$TMP_ROOT/bin31_both/plasma-discover" "$TMP_ROOT/bin31_both/konsole" "$TMP_ROOT/bin31_term/konsole"
rm -f "$TMP_ROOT/disc_called" "$TMP_ROOT/term_called_both" "$TMP_ROOT/term_called_fallback" "$TMP_ROOT/cwd31/nohup.out"

set +e
(cd "$TMP_ROOT/cwd31" && PATH="$TMP_ROOT/bin31_both" bash -c "$FW_DISC_CMD")
DISC_RC=$?
for _ in $(seq 1 20); do
	[[ -f "$TMP_ROOT/disc_called" ]] && break
	sleep 0.05
done

(cd "$TMP_ROOT/cwd31" && PATH="$TMP_ROOT/bin31_term" bash -c "$FW_DISC_CMD")
FALLBACK_RC=$?
for _ in $(seq 1 20); do
	[[ -f "$TMP_ROOT/term_called_fallback" ]] && break
	sleep 0.05
done

(cd "$TMP_ROOT/cwd31" && PATH="$TMP_ROOT/bin31_both" bash -c "$FW_TERM_CMD")
PREF_TERM_RC=$?
for _ in $(seq 1 20); do
	[[ -f "$TMP_ROOT/term_called_both" ]] && break
	sleep 0.05
done

(cd "$TMP_ROOT/cwd31" && PATH="$TMP_ROOT/bin31_none" bash -c "$FW_MISS_CMD")
MISS_RC=$?
set -e

DISC_ARGS="$(cat "$TMP_ROOT/disc_called" 2>/dev/null || true)"
FB_ARGS="$(cat "$TMP_ROOT/term_called_fallback" 2>/dev/null || true)"
PT_ARGS="$(cat "$TMP_ROOT/term_called_both" 2>/dev/null || true)"
if [[ "$DISC_RC" -ne 0 ]] || [[ "$DISC_ARGS" != "--mode update" ]] ||
	[[ "$FALLBACK_RC" -ne 0 ]] || [[ "$FB_ARGS" != *"fwupdmgr refresh"* ]] || [[ "$FB_ARGS" != *"fwupdmgr get-updates"* ]] ||
	[[ "$PREF_TERM_RC" -ne 0 ]] || [[ "$PT_ARGS" != *"fwupdmgr get-updates"* ]] ||
	[[ "$MISS_RC" -ne 127 ]] ||
	[[ -e "$TMP_ROOT/cwd31/nohup.out" ]] ||
	[[ "$FW_DISC_CMD" == *"pkexec"* ]]; then
	fail "Milestone 57 AC-5 buildFwupdGuidanceCmd failed (discRc=$DISC_RC disc='$DISC_ARGS' fbRc=$FALLBACK_RC fb='$FB_ARGS' ptRc=$PREF_TERM_RC missRc=$MISS_RC)"
else
	pass "Milestone 57 AC-5 buildFwupdGuidanceCmd launches Discover, falls back to terminal, honors preferTerminal, and exits 127 when unavailable"
fi

# Test 32 (Tier-3 Audit Remediations): Discover crash fallback, leading-dash termCmd, max-mtime APT probe, dir cache refusal, fwupd SIGTERM cleanup, 6-page KConfig parity
mkdir -p "$TMP_ROOT/bin32_crash" "$TMP_ROOT/cwd32"
for b in bash sh nohup echo sleep mktemp rm cat; do
	ln -sf "$(command -v "$b")" "$TMP_ROOT/bin32_crash/$b"
done
cat >"$TMP_ROOT/bin32_crash/plasma-discover" <<'EOF'
#!/usr/bin/env bash
echo "plasma-discover: fatal missing Qt plugin" >&2
exit 1
EOF
cat >"$TMP_ROOT/bin32_crash/konsole" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >"$TMP_ROOT/crash_fallback_term"
EOF
chmod +x "$TMP_ROOT/bin32_crash/plasma-discover" "$TMP_ROOT/bin32_crash/konsole"
rm -f "$TMP_ROOT/crash_fallback_term"
set +e
(cd "$TMP_ROOT/cwd32" && PATH="$TMP_ROOT/bin32_crash" bash -c "$FW_DISC_CMD") >/dev/null 2>&1
CRASH_FB_RC=$?
for _ in $(seq 1 20); do
	[[ -f "$TMP_ROOT/crash_fallback_term" ]] && break
	sleep 0.05
done

FW_DASH_CMD="$(get_cmd fwupd_guidance_dash_term)"
bash -c "$FW_DASH_CMD" >/dev/null 2>&1
DASH_TERM_RC=$?
set -e
CRASH_FB_ARGS="$(cat "$TMP_ROOT/crash_fallback_term" 2>/dev/null || true)"

# Max-mtime APT probe when lists/*_InRelease is newer than update-success-stamp
mkdir -p "$TMP_ROOT/apt_newer/lists/partial"
touch -d "@$ONE_DAY_AGO" "$TMP_ROOT/apt_newer/lists/archive_InRelease"
touch -d "@$TEN_DAYS_AGO" "$TMP_ROOT/apt_newer/update-success-stamp" "$TMP_ROOT/apt_newer/lists" "$TMP_ROOT/apt_newer/lists/partial"
NEWER_PROBE_CMD="${APT_PROBE_TPL//__STAMP_PATH__/$TMP_ROOT/apt_newer/update-success-stamp}"
NEWER_PROBE_CMD="${NEWER_PROBE_CMD//__LISTS_DIR__/$TMP_ROOT/apt_newer/lists}"
NEWER_TS="$(bash -c "$NEWER_PROBE_CMD" | tr -d '[:space:]')"

# Single-chunk cache write refuses directory cache.json
DIR_CACHE_BASE="$TMP_ROOT/dir_cache_refuse"
mkdir -p "$DIR_CACHE_BASE/cache.json"
chmod 0700 "$DIR_CACHE_BASE"
SINGLE_CACHE_CMD="$(get_cmd single_cache_write)"
SINGLE_CACHE_CMD="${SINGLE_CACHE_CMD//__CACHE_DIR__/$DIR_CACHE_BASE}"
set +e
bash -c "$SINGLE_CACHE_CMD" >/dev/null 2>&1
DIR_CACHE_RC=$?
set -e
DIR_CACHE_LEFTOVERS="$(find "$DIR_CACHE_BASE" -maxdepth 1 -name 'cache.XXXXXX' -o -name 'cache.*' | grep -v '/cache\.json$' || true)"

# buildListFwupdCmd SIGTERM leaks zero temp files in TMPDIR
SIG_TMP="$TMP_ROOT/sig_fwupd_tmp"
mkdir -p "$SIG_TMP" "$TMP_ROOT/bin32_sig"
for b in bash sh timeout mktemp cat rm tail printf sleep; do
	ln -sf "$(command -v "$b")" "$TMP_ROOT/bin32_sig/$b"
done
cat >"$TMP_ROOT/bin32_sig/fwupdmgr" <<'EOF'
#!/usr/bin/env bash
sleep 1
EOF
chmod +x "$TMP_ROOT/bin32_sig/fwupdmgr"
TMPDIR="$SIG_TMP" PATH="$TMP_ROOT/bin32_sig" bash -c "$LIST_FWUPD_CMD" >/dev/null 2>&1 &
SIG_PID=$!
sleep 0.15
kill -TERM "$SIG_PID" 2>/dev/null || true
wait "$SIG_PID" >/dev/null 2>&1 || true
SIG_LEFTOVERS="$(ls -A "$SIG_TMP" 2>/dev/null || true)"

# All 6 ConfigCategory pages declared in config.qml declare every cfg_<key> and cfg_<key>Default for main.xml
set +e
python3 - "$ROOT_DIR" <<'PY' >"$TMP_ROOT/cfg6_parity.out" 2>&1
import os, re, sys, xml.etree.ElementTree as ET
root = sys.argv[1]
ns = {"k": "http://www.kde.org/standards/kcfg/1.0"}
tree = ET.parse(os.path.join(root, "tozhax.aptupdate.plasmoid/contents/config/main.xml"))
keys = {e.attrib["name"] for e in tree.findall(".//k:entry", ns)}
cfg_qml = open(os.path.join(root, "tozhax.aptupdate.plasmoid/contents/config/config.qml"), "r", encoding="utf-8").read()
sources = re.findall(r'source:\s*"([^"]+)"', cfg_qml)
assert len(sources) == 6, f"Expected 6 ConfigCategory pages, got {len(sources)}: {sources}"
for rel in sources:
    p = os.path.join(root, "tozhax.aptupdate.plasmoid/contents/ui", rel)
    txt = open(p, "r", encoding="utf-8").read()
    for k in sorted(keys):
        assert re.search(rf'\bproperty\s+\w+\s+cfg_{re.escape(k)}\b', txt), f"{os.path.basename(p)} missing cfg_{k}"
        assert re.search(rf'\bproperty\s+\w+\s+cfg_{re.escape(k)}Default\b', txt), f"{os.path.basename(p)} missing cfg_{k}Default"
print(f"CFG6_OK:{len(sources)}x{len(keys)}")
PY
set -e
CFG6_RES="$(cat "$TMP_ROOT/cfg6_parity.out" 2>/dev/null || true)"

if [[ "$CRASH_FB_RC" -ne 0 ]] || [[ "$CRASH_FB_ARGS" != *"fwupdmgr get-updates"* ]] ||
	[[ "$DASH_TERM_RC" -ne 127 ]] ||
	[[ "$NEWER_TS" != "$ONE_DAY_AGO" ]] ||
	[[ "$DIR_CACHE_RC" -eq 0 ]] || [[ -n "$DIR_CACHE_LEFTOVERS" ]] ||
	[[ -n "$SIG_LEFTOVERS" ]] ||
	[[ "$CFG6_RES" != CFG6_OK:6x* ]]; then
	fail "Tier-3 audit shell remediations failed (crashRc=$CRASH_FB_RC crashArgs='$CRASH_FB_ARGS' dashRc=$DASH_TERM_RC newerTs='$NEWER_TS' dirCacheRc=$DIR_CACHE_RC leftovers='$DIR_CACHE_LEFTOVERS' sigLeft='$SIG_LEFTOVERS' cfg6='$CFG6_RES')"
else
	pass "Tier-3 audit remediations: Discover crash fallback, dash-term refusal, max-mtime APT probe, dir cache refusal, SIGTERM cleanup, and 6-page KConfig parity ($CFG6_RES)"
fi

# Test 33 (Milestone 58 AC-1 & Audit Hardening): Deduplicated __pipe / __pg_cmd wrappers under /bin/sh across direct, systemd-run scope, and setsid/no-setsid PGID modes, inherited-export unset, fail-closed bitmask/ENOSPC exits, and fork+wait systemd-inhibit PGID teardown
DEDUP_ENV_CMD="$(get_cmd silent_dedup_env)"
PGID_ENV_CMD="$(get_cmd silent_pgid_env)"
SCOPED_ENV_CMD="$(get_cmd silent_scoped_env)"
SNAP_ONLY_CMD="$(get_cmd silent_snap_only)"
mkdir -p "$TMP_ROOT/bin33_inhibit" "$TMP_ROOT/bin33_noinhibit" "$TMP_ROOT/bin33_nosetsid"
for b in bash sh mktemp mv rm grep cat tail printf env chmod mkdir test sleep setsid kill ps timeout true; do
	bp33="$(type -P "$b" || true)"
	if [[ -n "$bp33" ]]; then
		ln -sf "$bp33" "$TMP_ROOT/bin33_inhibit/$b"
		ln -sf "$bp33" "$TMP_ROOT/bin33_noinhibit/$b"
		if [[ "$b" != "setsid" ]]; then
			ln -sf "$bp33" "$TMP_ROOT/bin33_nosetsid/$b"
		fi
	fi
done
cat >"$TMP_ROOT/bin33_inhibit/systemd-inhibit" <<EOF
#!/usr/bin/env bash
WHY=""
while [[ \$# -gt 0 ]]; do
    case "\$1" in
        --why=*) WHY="\${1#--why=}"; shift ;;
        --what=*|--who=*) shift ;;
        *) break ;;
    esac
done
if [[ "\$WHY" != "check" ]]; then
    printf '%s\n' "\$WHY" >"$TMP_ROOT/inhibit33_why.log"
fi
"\$@" &
child=\$!
trap 'kill -TERM "\$child" 2>/dev/null || true; wait "\$child" 2>/dev/null || true; exit 143' TERM
wait "\$child"
EOF
cat >"$TMP_ROOT/bin33_inhibit/systemd-run" <<EOF
#!/usr/bin/env bash
UNIT=""
while [[ \$# -gt 0 ]]; do
    case "\$1" in
        --unit=*) UNIT="\${1#--unit=}"; shift ;;
        --) shift; break ;;
        *) shift ;;
    esac
done
printf '%s\n' "\$UNIT" >"$TMP_ROOT/scope33_unit.log"
exec "\$@"
EOF
chmod +x "$TMP_ROOT/bin33_inhibit/systemd-inhibit" "$TMP_ROOT/bin33_inhibit/systemd-run"

EXPECTED_LIT='literal $NOT_EXPANDED `uname`'
rm -f "$TMP_ROOT/inhibit33_why.log" "$TMP_ROOT/scope33_unit.log"
set +e
# 33a: Direct /bin/sh with pre-exported __pipe, both with & without systemd-inhibit
OUT33_INH="$(env __pipe=preexisting PATH="$TMP_ROOT/bin33_inhibit" /bin/sh -c "$DEDUP_ENV_CMD" 2>"$TMP_ROOT/err33_inh")"
RC33_INH=$?
WHY33_LOG="$(cat "$TMP_ROOT/inhibit33_why.log" 2>/dev/null || true)"
OUT33_NOINH="$(env __pipe=preexisting PATH="$TMP_ROOT/bin33_noinhibit" /bin/sh -c "$DEDUP_ENV_CMD" 2>"$TMP_ROOT/err33_noinh")"
RC33_NOINH=$?

# 33b: Scoped (useScope=true) 3-layer quoting execution under /bin/sh
rm -f "$TMP_ROOT/inhibit33_why.log" "$TMP_ROOT/scope33_unit.log"
OUT33_SCOPE="$(env __pipe=preexisting PATH="$TMP_ROOT/bin33_inhibit" /bin/sh -c "$SCOPED_ENV_CMD" 2>"$TMP_ROOT/err33_scope")"
RC33_SCOPE=$?
SCOPE33_UNIT="$(cat "$TMP_ROOT/scope33_unit.log" 2>/dev/null || true)"
SCOPE33_WHY="$(cat "$TMP_ROOT/inhibit33_why.log" 2>/dev/null || true)"

# 33c: wrapWithProcessGroup with setsid present (writes PGID) AND absent (omits bogus PGID), both with pre-exported env
rm -f "$XDG_RUNTIME_DIR/aptupdate/m58_env.pgid"
OUT33_PG_WITH="$(env __pipe=preexisting __pg_cmd=preexisting PATH="$TMP_ROOT/bin33_noinhibit" /bin/sh -c "$PGID_ENV_CMD" 2>"$TMP_ROOT/err33_pgw")"
RC33_PG_WITH=$?
PG33_WITH_FILE_OK=0
[[ -s "$XDG_RUNTIME_DIR/aptupdate/m58_env.pgid" ]] && PG33_WITH_FILE_OK=1
rm -f "$XDG_RUNTIME_DIR/aptupdate/m58_env.pgid"
OUT33_PG_WITHOUT="$(env __pipe=preexisting __pg_cmd=preexisting PATH="$TMP_ROOT/bin33_nosetsid" /bin/sh -c "$PGID_ENV_CMD" 2>"$TMP_ROOT/err33_pgwo")"
RC33_PG_WITHOUT=$?
PG33_WITHOUT_ABSENT_OK=0
[[ ! -e "$XDG_RUNTIME_DIR/aptupdate/m58_env.pgid" ]] && PG33_WITHOUT_ABSENT_OK=1

# 33d: Non-zero exits under /bin/sh (empty fail rc=7; apt+snap pkstatus=2/3; snap-only rc=1; multi-repo pkexec fail + flatpak ok with failing grep)
PATH="$TMP_ROOT/bin33_inhibit" /bin/sh -c "$SILENT_EMPTY_CMD" >/dev/null 2>&1
RC33_EMPTY_INH=$?
PATH="$TMP_ROOT/bin33_noinhibit" /bin/sh -c "$SILENT_EMPTY_CMD" >/dev/null 2>&1
RC33_EMPTY_NOINH=$?

mkdir -p "$TMP_ROOT/bin33_pk"
cp -a "$TMP_ROOT/bin33_noinhibit/." "$TMP_ROOT/bin33_pk/"
cat >"$TMP_ROOT/bin33_pk/pkexec" <<'EOF'
#!/usr/bin/env bash
exit "${MOCK_PK_RC:-1}"
EOF
cat >"$TMP_ROOT/bin33_pk/flatpak" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
chmod +x "$TMP_ROOT/bin33_pk/pkexec" "$TMP_ROOT/bin33_pk/flatpak"

rm -f "$XDG_RUNTIME_DIR/aptupdate/aptupdate_last_error_all.log"
MOCK_PK_RC=2 PATH="$TMP_ROOT/bin33_pk" /bin/sh -c "$SILENT_BOTH_CMD" >/dev/null 2>&1
RC33_PK2=$?
LOG33_PK2="$(cat "$XDG_RUNTIME_DIR/aptupdate/aptupdate_last_error_all.log" 2>/dev/null || true)"

rm -f "$XDG_RUNTIME_DIR/aptupdate/aptupdate_last_error_all.log"
MOCK_PK_RC=3 PATH="$TMP_ROOT/bin33_pk" /bin/sh -c "$SILENT_BOTH_CMD" >/dev/null 2>&1
RC33_PK3=$?
LOG33_PK3="$(cat "$XDG_RUNTIME_DIR/aptupdate/aptupdate_last_error_all.log" 2>/dev/null || true)"

rm -f "$XDG_RUNTIME_DIR/aptupdate/aptupdate_snap_only.log"
MOCK_PK_RC=1 PATH="$TMP_ROOT/bin33_pk" /bin/sh -c "$SNAP_ONLY_CMD" >/dev/null 2>&1
RC33_SNAP1=$?
LOG33_SNAP1="$(cat "$XDG_RUNTIME_DIR/aptupdate/aptupdate_snap_only.log" 2>/dev/null || true)"

# Fail-closed check: pkexec fails (rc=1) or cancels (rc=126), flatpak succeeds (0), and grep fails (simulating missing grep / unmatched log)
mkdir -p "$TMP_ROOT/bin33_nogrep"
cp -a "$TMP_ROOT/bin33_pk/." "$TMP_ROOT/bin33_nogrep/"
rm -f "$TMP_ROOT/bin33_nogrep/grep"
cat >"$TMP_ROOT/bin33_nogrep/grep" <<'EOF'
#!/usr/bin/env bash
exit 2
EOF
chmod +x "$TMP_ROOT/bin33_nogrep/grep"
SILENT_ALL3_CMD="$(get_cmd silent_all_three)"
MOCK_PK_RC=1 PATH="$TMP_ROOT/bin33_nogrep" /bin/sh -c "$SILENT_ALL3_CMD" >/dev/null 2>&1
RC33_FAILCLOSED1=$?
MOCK_PK_RC=126 PATH="$TMP_ROOT/bin33_pk" /bin/sh -c "$SILENT_ALL3_CMD" >/dev/null 2>&1
RC33_ALL3_CANCEL=$?
set -e

# 33e: PGID teardown (asserting live PGID + created errtmp before kill, zero leaks after kill) both without systemd-inhibit (3x) and with fork+wait systemd-inhibit (2x)
PG33_OK=1
for _path33 in "$TMP_ROOT/bin33_noinhibit" "$TMP_ROOT/bin33_noinhibit" "$TMP_ROOT/bin33_noinhibit" "$TMP_ROOT/bin33_inhibit" "$TMP_ROOT/bin33_inhibit"; do
	rm -f "$XDG_RUNTIME_DIR/aptupdate/test.pgid" "$XDG_RUNTIME_DIR/aptupdate/err_pgid_test.log."*
	PATH="$_path33" timeout 10 /bin/sh -c "$PGID_WRAP_CMD" >/dev/null 2>&1 &
	PG33_BG_PID=$!
	WAITED33=0
	while [[ ! -s "$XDG_RUNTIME_DIR/aptupdate/test.pgid" ]] && [[ "$WAITED33" -lt 40 ]]; do
		sleep 0.05
		WAITED33=$((WAITED33 + 1))
	done
	while ! ls "$XDG_RUNTIME_DIR/aptupdate/err_pgid_test.log."* >/dev/null 2>&1 && [[ "$WAITED33" -lt 60 ]]; do
		sleep 0.05
		WAITED33=$((WAITED33 + 1))
	done
	sleep 0.05
	TRACKED33_PGID="$(cat "$XDG_RUNTIME_DIR/aptupdate/test.pgid" 2>/dev/null | tr -cd '0-9' || true)"
	PRE_ERR33="$(ls "$XDG_RUNTIME_DIR/aptupdate/err_pgid_test.log."* 2>/dev/null || true)"
	if [[ -n "$TRACKED33_PGID" ]] && [[ "$TRACKED33_PGID" -gt 1 ]] && [[ -n "$PRE_ERR33" ]] && kill -0 -- "-$TRACKED33_PGID" 2>/dev/null; then
		bash -c "$KILL_PGID_CMD" >/dev/null 2>&1
		wait "$PG33_BG_PID" >/dev/null 2>&1 || true
		LEFTOVER_ERR33="$(ls "$XDG_RUNTIME_DIR/aptupdate/err_pgid_test.log."* 2>/dev/null || true)"
		if [[ -e "$XDG_RUNTIME_DIR/aptupdate/test.pgid" ]] || kill -0 -- "-$TRACKED33_PGID" 2>/dev/null || [[ -n "$LEFTOVER_ERR33" ]]; then
			PG33_OK=0
			break
		fi
	else
		kill "$PG33_BG_PID" >/dev/null 2>&1 || true
		wait "$PG33_BG_PID" >/dev/null 2>&1 || true
		PG33_OK=0
		break
	fi
done

if [[ "$RC33_INH" -ne 0 ]] || [[ "$OUT33_INH" != "$EXPECTED_LIT" ]] || [[ "$WHY33_LOG" != "Install 'safe' \$updates \$(id)" ]] ||
	[[ "$RC33_NOINH" -ne 0 ]] || [[ "$OUT33_NOINH" != "$EXPECTED_LIT" ]] ||
	[[ "$RC33_SCOPE" -ne 0 ]] || [[ "$OUT33_SCOPE" != "$EXPECTED_LIT" ]] || [[ "$SCOPE33_UNIT" != "aptupdate-job-m58-scope" ]] || [[ "$SCOPE33_WHY" != "Install 'safe' \$updates \$(id)" ]] ||
	[[ "$RC33_PG_WITH" -ne 0 ]] || [[ "$OUT33_PG_WITH" != "$EXPECTED_LIT" ]] || [[ "$PG33_WITH_FILE_OK" -ne 1 ]] ||
	[[ "$RC33_PG_WITHOUT" -ne 0 ]] || [[ "$OUT33_PG_WITHOUT" != "$EXPECTED_LIT" ]] || [[ "$PG33_WITHOUT_ABSENT_OK" -ne 1 ]] ||
	[[ "$RC33_EMPTY_INH" -ne 7 ]] || [[ "$RC33_EMPTY_NOINH" -ne 7 ]] ||
	[[ "$RC33_PK2" -ne 1 ]] || ! grep -q '\[FAILED\] snap' <<<"$LOG33_PK2" || grep -q '\[FAILED\] apt' <<<"$LOG33_PK2" || grep -q '\[PKEXEC_FAILED\]' <<<"$LOG33_PK2" ||
	[[ "$RC33_PK3" -ne 1 ]] || ! grep -q '\[FAILED\] apt' <<<"$LOG33_PK3" || ! grep -q '\[FAILED\] snap' <<<"$LOG33_PK3" || grep -q '\[PKEXEC_FAILED\]' <<<"$LOG33_PK3" ||
	[[ "$RC33_SNAP1" -ne 1 ]] || ! grep -q '\[FAILED\] snap' <<<"$LOG33_SNAP1" ||
	[[ "$RC33_FAILCLOSED1" -ne 1 ]] || [[ "$RC33_ALL3_CANCEL" -ne 126 ]] ||
	[[ "$PG33_OK" -ne 1 ]]; then
	fail "Milestone 58 AC-1 hardened wrapper check failed (inh=$RC33_INH why='$WHY33_LOG' noinh=$RC33_NOINH scope=$RC33_SCOPE unit='$SCOPE33_UNIT' pgw=$RC33_PG_WITH/$PG33_WITH_FILE_OK pgwo=$RC33_PG_WITHOUT/$PG33_WITHOUT_ABSENT_OK e7=$RC33_EMPTY_INH/$RC33_EMPTY_NOINH pk2=$RC33_PK2 pk3=$RC33_PK3 snap1=$RC33_SNAP1 fc=$RC33_FAILCLOSED1/$RC33_ALL3_CANCEL pg33=$PG33_OK)"
else
	pass "Milestone 58 AC-1 hardened __pipe/__pg_cmd wrappers pass across /bin/sh direct, systemd-run scope, setsid/no-setsid PGID, inherited-export unset, pkstatus bitmasks, fail-closed exits, and fork+wait inhibit PGID teardown"
fi

# Test 34 (Milestone 60 AC-2): Comprehensive mutation-resilient concurrent silent Flatpak, single-repo/both log rules, failure-only stderr, SIGPIPE fail-closed, rogue postinst, direct & PGID SIGTERM, and non-concurrent Flatpak verification
SILENT_APT_FP_CMD="$(get_cmd silent_apt_flatpak)"
SILENT_ALL3_PGID_CMD="$(get_cmd silent_all_three_pgid)"
KILL_ALL3_PGID_CMD="$(get_cmd kill_all3_pgid_cmd)"
KILL_ALL3_PGID_CMD="${KILL_ALL3_PGID_CMD//__RUNTIME_DIR__/$XDG_RUNTIME_DIR}"
SILENT_FP_ONLY_CMD="$(get_cmd silent_flatpak_only)"
SILENT_FP_ONE_CMD="$(get_cmd silent_single_flatpak)"
mkdir -p "$TMP_ROOT/bin34" "$TMP_ROOT/m34"
for b in bash sh mktemp mv rm grep cat tail printf env chmod mkdir test sleep setsid kill ps timeout true date touch wc; do
	bp34="$(type -P "$b" || true)"
	if [[ -n "$bp34" ]]; then
		ln -sf "$bp34" "$TMP_ROOT/bin34/$b"
	fi
done

# 34a: Pre-auth gating + mutual concurrency overlap + single Flatpak invocation + fd 3 closed + stdout suppressed
cat >"$TMP_ROOT/bin34/pkexec" <<EOF
#!/usr/bin/env bash
sleep 0.2
if [[ -e "$TMP_ROOT/m34/fp_started" ]]; then
    echo "PREMATURE_FP" >"$TMP_ROOT/m34/premature"
fi
while [[ "\$#" -gt 0 ]]; do
    if [[ "\$1" == "bash" ]] && [[ "\${2:-}" == "-c" ]]; then
        shift
        exec bash "\$@"
    fi
    shift
done
exit 127
EOF
cat >"$TMP_ROOT/bin34/apt-get" <<EOF
#!/usr/bin/env bash
if [[ "\$*" == *"update"* ]]; then
    exit 0
fi
touch "$TMP_ROOT/m34/pk_started"
w=0
while [[ ! -e "$TMP_ROOT/m34/fp_started" ]] && [[ "\$w" -lt 60 ]]; do
    sleep 0.05
    w=\$((w + 1))
done
if [[ -e "$TMP_ROOT/m34/fp_started" ]]; then
    touch "$TMP_ROOT/m34/pk_saw_fp"
fi
exit 0
EOF
cat >"$TMP_ROOT/bin34/snap" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
cat >"$TMP_ROOT/bin34/flatpak" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"$TMP_ROOT/m34/fp_calls"
echo "FP_STDOUT_NOISE"
if [[ -e /proc/\$\$/fd/3 ]]; then
    touch "$TMP_ROOT/m34/fp_fd3_leaked"
fi
touch "$TMP_ROOT/m34/fp_started"
w=0
while [[ ! -e "$TMP_ROOT/m34/pk_saw_fp" ]] && [[ "\$w" -lt 60 ]]; do
    sleep 0.05
    w=\$((w + 1))
done
[[ -e "$TMP_ROOT/m34/pk_saw_fp" ]] && exit 0
exit 9
EOF
chmod +x "$TMP_ROOT/bin34/pkexec" "$TMP_ROOT/bin34/apt-get" "$TMP_ROOT/bin34/snap" "$TMP_ROOT/bin34/flatpak"
rm -f "$TMP_ROOT/m34"/* "$XDG_RUNTIME_DIR/aptupdate/aptupdate_all_pk_fp.log"
set +e
OUT34_OVERLAP="$(PATH="$TMP_ROOT/bin34" /bin/sh -c "$SILENT_ALL3_CMD" 2>/dev/null)"
RC34_OVERLAP=$?
set -e
FP34_CALLS="$(wc -l <"$TMP_ROOT/m34/fp_calls" 2>/dev/null | tr -d ' ' || echo 0)"
FP34_ARGS="$(cat "$TMP_ROOT/m34/fp_calls" 2>/dev/null || true)"

# 34b: Polkit cancel (126) on BOTH 'both' and single-repo 'apt', plus single-repo pkexec=0 (empty log) and pkexec=127 ([PKEXEC_FAILED])
cat >"$TMP_ROOT/bin34/pkexec" <<'EOF'
#!/usr/bin/env bash
exit "${MOCK34_PK:-126}"
EOF
cat >"$TMP_ROOT/bin34/flatpak" <<EOF
#!/usr/bin/env bash
touch "$TMP_ROOT/m34/fp_ran_marker"
exit 0
EOF
chmod +x "$TMP_ROOT/bin34/pkexec" "$TMP_ROOT/bin34/flatpak"
rm -f "$TMP_ROOT/m34/fp_ran_marker" "$XDG_RUNTIME_DIR/aptupdate/aptupdate_all_pk_fp.log" "$XDG_RUNTIME_DIR/aptupdate/aptupdate_apt_fp.log" "$XDG_RUNTIME_DIR/aptupdate/aptupdate_last_error_all.log"
set +e
MOCK34_PK=126 PATH="$TMP_ROOT/bin34" /bin/sh -c "$SILENT_ALL3_CMD" >/dev/null 2>&1
RC34_CANCEL_ALL=$?
LOG34_CANCEL_ALL="$(cat "$XDG_RUNTIME_DIR/aptupdate/aptupdate_all_pk_fp.log" 2>/dev/null || true)"
RAN34_CANCEL_ALL=$(test -e "$TMP_ROOT/m34/fp_ran_marker" && echo 1 || echo 0)

rm -f "$TMP_ROOT/m34/fp_ran_marker" "$XDG_RUNTIME_DIR/aptupdate/aptupdate_apt_fp.log"
MOCK34_PK=126 PATH="$TMP_ROOT/bin34" /bin/sh -c "$SILENT_APT_FP_CMD" >/dev/null 2>&1
RC34_CANCEL_SINGLE=$?
LOG34_CANCEL_SINGLE="$(cat "$XDG_RUNTIME_DIR/aptupdate/aptupdate_apt_fp.log" 2>/dev/null || true)"
RAN34_CANCEL_SINGLE=$(test -e "$TMP_ROOT/m34/fp_ran_marker" && echo 1 || echo 0)

rm -f "$XDG_RUNTIME_DIR/aptupdate/aptupdate_last_error_all.log"
MOCK34_PK=0 PATH="$TMP_ROOT/bin34" /bin/sh -c "$SILENT_APT_CMD" >/dev/null 2>&1
RC34_SINGLE_OK=$?
LOG34_SINGLE_OK="$(cat "$XDG_RUNTIME_DIR/aptupdate/aptupdate_last_error_all.log" 2>/dev/null || true)"

rm -f "$XDG_RUNTIME_DIR/aptupdate/aptupdate_last_error_all.log"
MOCK34_PK=127 PATH="$TMP_ROOT/bin34" /bin/sh -c "$SILENT_APT_CMD" >/dev/null 2>&1
RC34_SINGLE_127=$?
LOG34_SINGLE_127="$(cat "$XDG_RUNTIME_DIR/aptupdate/aptupdate_last_error_all.log" 2>/dev/null || true)"
set -e

# 34c: Pass-through pkexec on SILENT_ALL3_CMD ('both') for apt-only fail (1), snap-only fail (2), and apt+snap fail (3)
cat >"$TMP_ROOT/bin34/pkexec" <<'EOF'
#!/usr/bin/env bash
while [[ "$#" -gt 0 ]]; do
    if [[ "$1" == "bash" ]] && [[ "${2:-}" == "-c" ]]; then shift; exec bash "$@"; fi
    shift
done
exit 127
EOF
cat >"$TMP_ROOT/bin34/apt-get" <<'EOF'
#!/usr/bin/env bash
exit "${MOCK34_APT:-0}"
EOF
cat >"$TMP_ROOT/bin34/snap" <<'EOF'
#!/usr/bin/env bash
exit "${MOCK34_SNAP:-0}"
EOF
cat >"$TMP_ROOT/bin34/flatpak" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
chmod +x "$TMP_ROOT/bin34/pkexec" "$TMP_ROOT/bin34/apt-get" "$TMP_ROOT/bin34/snap" "$TMP_ROOT/bin34/flatpak"
set +e
rm -f "$XDG_RUNTIME_DIR/aptupdate/aptupdate_all_pk_fp.log"
MOCK34_APT=100 MOCK34_SNAP=0 PATH="$TMP_ROOT/bin34" /bin/sh -c "$SILENT_ALL3_CMD" >/dev/null 2>&1
RC34_BOTH_APT=$?
LOG34_BOTH_APT="$(cat "$XDG_RUNTIME_DIR/aptupdate/aptupdate_all_pk_fp.log" 2>/dev/null || true)"

rm -f "$XDG_RUNTIME_DIR/aptupdate/aptupdate_all_pk_fp.log"
MOCK34_APT=0 MOCK34_SNAP=1 PATH="$TMP_ROOT/bin34" /bin/sh -c "$SILENT_ALL3_CMD" >/dev/null 2>&1
RC34_BOTH_SNAP=$?
LOG34_BOTH_SNAP="$(cat "$XDG_RUNTIME_DIR/aptupdate/aptupdate_all_pk_fp.log" 2>/dev/null || true)"

rm -f "$XDG_RUNTIME_DIR/aptupdate/aptupdate_all_pk_fp.log"
MOCK34_APT=100 MOCK34_SNAP=1 PATH="$TMP_ROOT/bin34" /bin/sh -c "$SILENT_ALL3_CMD" >/dev/null 2>&1
RC34_BOTH_ALL2=$?
LOG34_BOTH_ALL2="$(cat "$XDG_RUNTIME_DIR/aptupdate/aptupdate_all_pk_fp.log" 2>/dev/null || true)"
set -e

# 34d: (i) Slow pkexec=0 + fast failing flatpak=1; (ii) APT fail + 8-line succeeding flatpak stderr (APT error MUST survive); (iii) Dual failure non-interleaved multi-line stderr ordering
cat >"$TMP_ROOT/bin34/apt-get" <<'EOF'
#!/usr/bin/env bash
sleep 0.25
exit 0
EOF
cat >"$TMP_ROOT/bin34/flatpak" <<'EOF'
#!/usr/bin/env bash
echo "error: flatpak fast failure" >&2
exit 1
EOF
chmod +x "$TMP_ROOT/bin34/apt-get" "$TMP_ROOT/bin34/flatpak"
rm -f "$XDG_RUNTIME_DIR/aptupdate/aptupdate_apt_fp.log"
set +e
PATH="$TMP_ROOT/bin34" /bin/sh -c "$SILENT_APT_FP_CMD" >/dev/null 2>&1
RC34_PK0_FP1=$?
LOG34_PK0_FP1="$(cat "$XDG_RUNTIME_DIR/aptupdate/aptupdate_apt_fp.log" 2>/dev/null || true)"

cat >"$TMP_ROOT/bin34/apt-get" <<'EOF'
#!/usr/bin/env bash
echo "E: real apt fatal error" >&2
exit 100
EOF
cat >"$TMP_ROOT/bin34/flatpak" <<'EOF'
#!/usr/bin/env bash
for i in 1 2 3 4 5 6 7 8; do echo "Info: benign flatpak runtime EOL line $i" >&2; done
exit 0
EOF
chmod +x "$TMP_ROOT/bin34/apt-get" "$TMP_ROOT/bin34/flatpak"
rm -f "$XDG_RUNTIME_DIR/aptupdate/aptupdate_apt_fp.log"
PATH="$TMP_ROOT/bin34" /bin/sh -c "$SILENT_APT_FP_CMD" >/dev/null 2>&1
RC34_BENIGN_FP=$?
LOG34_BENIGN_FP="$(cat "$XDG_RUNTIME_DIR/aptupdate/aptupdate_apt_fp.log" 2>/dev/null || true)"

cat >"$TMP_ROOT/bin34/apt-get" <<'EOF'
#!/usr/bin/env bash
echo "E: apt line 1" >&2
sleep 0.1
echo "E: apt line 2" >&2
exit 100
EOF
cat >"$TMP_ROOT/bin34/flatpak" <<'EOF'
#!/usr/bin/env bash
sleep 0.05
echo "error: fp line 1" >&2
echo "error: fp line 2" >&2
exit 1
EOF
chmod +x "$TMP_ROOT/bin34/apt-get" "$TMP_ROOT/bin34/flatpak"
rm -f "$XDG_RUNTIME_DIR/aptupdate/aptupdate_apt_fp.log"
ERR34_DUAL="$(PATH="$TMP_ROOT/bin34" /bin/sh -c "$SILENT_APT_FP_CMD" 2>&1 >/dev/null)"
RC34_DUAL=$?
LOG34_DUAL="$(cat "$XDG_RUNTIME_DIR/aptupdate/aptupdate_apt_fp.log" 2>/dev/null || true)"
set -e
ORDER34_DUAL_OK=0
if printf '%s\n' "$ERR34_DUAL" | grep -qz $'E: apt line 1\nE: apt line 2\nerror: fp line 1\nerror: fp line 2' 2>/dev/null; then
	ORDER34_DUAL_OK=1
fi

# 34e: Rogue postinst (sleep 5 &) + multi-line stdout after brief delay -> empty stdout, rc=0, <1500ms; PLUS SIGPIPE-ignored fail-closed root check
cat >"$TMP_ROOT/bin34/apt-get" <<'EOF'
#!/usr/bin/env bash
sleep 0.05
echo "Reading package lists..."
echo "Building dependency tree..."
(sleep 5 &)
exit 0
EOF
cat >"$TMP_ROOT/bin34/flatpak" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
chmod +x "$TMP_ROOT/bin34/apt-get" "$TMP_ROOT/bin34/flatpak"
T34_START=$(date +%s%3N)
set +e
OUT34_ROGUE="$(PATH="$TMP_ROOT/bin34" timeout 4 /bin/sh -c "$SILENT_ALL3_CMD" 2>/dev/null)"
RC34_ROGUE=$?
set -e
T34_END=$(date +%s%3N)
T34_MS=$((T34_END - T34_START))

# SIGPIPE-ignored abort check on authInner: if pipe is already closed, root apt-get must NOT execute
rm -f "$TMP_ROOT/m34/sigpipe_ran"
cat >"$TMP_ROOT/bin34/apt-get" <<EOF
#!/usr/bin/env bash
touch "$TMP_ROOT/m34/sigpipe_ran"
exit 0
EOF
chmod +x "$TMP_ROOT/bin34/apt-get"
AUTH_INNER34="$(
	python3 - "$SILENT_APT_FP_CMD" <<'PY'
import re, sys
s = sys.argv[1]
m = re.search(r"echo __PK_OK__ \|\| exit 1; exec >/dev/null;[^'\"]+", s)
print(m.group(0) if m else "")
PY
)"
set +e
(
	trap '' PIPE
	PATH="$TMP_ROOT/bin34" bash -c "$AUTH_INNER34" 2>/dev/null | true
)
set -e
SIGPIPE34_RAN=$(test -e "$TMP_ROOT/m34/sigpipe_ran" && echo 1 || echo 0)

# 34f: (i) SIGTERM-trapping flatpak under setsid -w PGID teardown; (ii) Direct non-PGID SIGTERM to SILENT_ALL3_CMD kills exec'd flatpak via __cl()
cat >"$TMP_ROOT/bin34/apt-get" <<'EOF'
#!/usr/bin/env bash
exec sleep 10
EOF
cat >"$TMP_ROOT/bin34/flatpak" <<EOF
#!/usr/bin/env bash
sleep 10 &
_sp=\$!
trap 'kill -TERM "\$_sp" 2>/dev/null || true; wait "\$_sp" 2>/dev/null || true; sleep 0.25; touch "$TMP_ROOT/m34/fp_trapped_clean"; exit 143' TERM
touch "$TMP_ROOT/m34/fp_pgid_started"
wait "\$_sp"
exit 0
EOF
chmod +x "$TMP_ROOT/bin34/apt-get" "$TMP_ROOT/bin34/flatpak"
rm -f "$TMP_ROOT/m34/fp_pgid_started" "$TMP_ROOT/m34/fp_trapped_clean" "$XDG_RUNTIME_DIR/aptupdate/all3.pgid" "$XDG_RUNTIME_DIR/aptupdate/err_aptupdate_all3_pgid.log."* "$XDG_RUNTIME_DIR/aptupdate/fe."*
PATH="$TMP_ROOT/bin34" timeout 10 /bin/sh -c "$SILENT_ALL3_PGID_CMD" >/dev/null 2>&1 &
PG34_PID=$!
W34=0
while { [[ ! -s "$XDG_RUNTIME_DIR/aptupdate/all3.pgid" ]] || [[ ! -e "$TMP_ROOT/m34/fp_pgid_started" ]]; } && [[ "$W34" -lt 80 ]]; do
	sleep 0.05
	W34=$((W34 + 1))
done
TRACKED34_PGID="$(cat "$XDG_RUNTIME_DIR/aptupdate/all3.pgid" 2>/dev/null | tr -cd '0-9' || true)"
PRE34_FE="$(ls "$XDG_RUNTIME_DIR/aptupdate/fe."* 2>/dev/null || true)"
PRE34_LIVE=0
if [[ -n "$TRACKED34_PGID" ]] && [[ "$TRACKED34_PGID" -gt 1 ]]; then
	PRE34_LIVE="$(ps -eo pgid=,stat= 2>/dev/null | awk -v g="$TRACKED34_PGID" '$1 == g && substr($2, 1, 1) != "Z" { c++ } END { print c+0 }')"
fi
PG34_OK=0
PG34_DIAG="pre_fail(pgid=${TRACKED34_PGID:-none},fe=${PRE34_FE:+1},live=$PRE34_LIVE)"
if [[ -n "$TRACKED34_PGID" ]] && [[ "$TRACKED34_PGID" -gt 1 ]] && [[ -n "$PRE34_FE" ]] && [[ "$PRE34_LIVE" -ge 2 ]] && kill -0 -- "-$TRACKED34_PGID" 2>/dev/null; then
	bash -c "$KILL_ALL3_PGID_CMD" >/dev/null 2>&1
	wait "$PG34_PID" >/dev/null 2>&1 || true
	LEFT34_FE="$(ls "$XDG_RUNTIME_DIR/aptupdate/fe."* "$XDG_RUNTIME_DIR/aptupdate/err_aptupdate_all3_pgid.log."* 2>/dev/null || true)"
	# Check non-zombie live members of the PGID: in Docker containers with a non-reaping PID 1 (e.g. tail -f /dev/null),
	# SIGTERM-killed grandchildren reparented to PID 1 remain as dead Z (<defunct>) entries that kill -0 -PGID still matches.
	LIVE34_PGID="$(ps -eo pgid=,stat=,pid=,comm= 2>/dev/null | awk -v g="$TRACKED34_PGID" '$1 == g && substr($2, 1, 1) != "Z" { printf "%s:%s:%s ", $3, $2, $4 }')"
	PG34_DIAG="pgfile=$(test -e "$XDG_RUNTIME_DIR/aptupdate/all3.pgid" && echo 1 || echo 0)/clean=$(test -e "$TMP_ROOT/m34/fp_trapped_clean" && echo 1 || echo 0)/live='${LIVE34_PGID}'/left='${LEFT34_FE}'"
	if [[ ! -e "$XDG_RUNTIME_DIR/aptupdate/all3.pgid" ]] && [[ -e "$TMP_ROOT/m34/fp_trapped_clean" ]] && [[ -z "$LIVE34_PGID" ]] && [[ -z "$LEFT34_FE" ]]; then
		PG34_OK=1
	fi
else
	kill "$PG34_PID" >/dev/null 2>&1 || true
	wait "$PG34_PID" >/dev/null 2>&1 || true
fi

# Direct non-PGID SIGTERM to inner bash subshell (tests __cl() killing exec'd flatpak directly without PGID-wide signal)
cat >"$TMP_ROOT/bin34/flatpak" <<EOF
#!/usr/bin/env bash
sleep 10 &
_sp=\$!
trap 'kill -TERM "\$_sp" 2>/dev/null || true; wait "\$_sp" 2>/dev/null || true; touch "$TMP_ROOT/m34/direct_fp_killed"; exit 143' TERM
printf '%s\n' "\$\$" >"$TMP_ROOT/m34/direct_fp_pid"
wait "\$_sp"
EOF
chmod +x "$TMP_ROOT/bin34/flatpak"
rm -f "$TMP_ROOT/m34/direct_fp_pid" "$TMP_ROOT/m34/direct_fp_killed" "$XDG_RUNTIME_DIR/aptupdate/fe."*
PATH="$TMP_ROOT/bin34" timeout 10 /bin/sh -c "$SILENT_ALL3_CMD" >/dev/null 2>&1 &
DIR34_OUTER=$!
W34=0
while [[ ! -s "$TMP_ROOT/m34/direct_fp_pid" ]] && [[ "$W34" -lt 80 ]]; do
	sleep 0.05
	W34=$((W34 + 1))
done
DIR34_FP_PID="$(cat "$TMP_ROOT/m34/direct_fp_pid" 2>/dev/null | tr -cd '0-9' || true)"
DIR34_INNER_PID="$(ps -o ppid= -p "$DIR34_FP_PID" 2>/dev/null | tr -cd '0-9' || true)"
DIR34_OK=0
if [[ -n "$DIR34_FP_PID" ]] && [[ -n "$DIR34_INNER_PID" ]] && kill -0 "$DIR34_FP_PID" 2>/dev/null; then
	kill -TERM "$DIR34_INNER_PID" 2>/dev/null || true
	wait "$DIR34_OUTER" >/dev/null 2>&1 || true
	LEFT34_DIR_FE="$(ls "$XDG_RUNTIME_DIR/aptupdate/fe."* 2>/dev/null || true)"
	if [[ -e "$TMP_ROOT/m34/direct_fp_killed" ]] && ! kill -0 "$DIR34_FP_PID" 2>/dev/null && [[ -z "$LEFT34_DIR_FE" ]]; then
		DIR34_OK=1
	fi
else
	kill "$DIR34_OUTER" >/dev/null 2>&1 || true
	wait "$DIR34_OUTER" >/dev/null 2>&1 || true
fi

# 34g: Non-concurrent silent Flatpak-only Update All & silent single-package Flatpak runtime failure logging
cat >"$TMP_ROOT/bin34/flatpak" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >"$TMP_ROOT/m34/fp_solo_args"
echo "error: flatpak solo failure" >&2
exit 1
EOF
chmod +x "$TMP_ROOT/bin34/flatpak"
rm -f "$XDG_RUNTIME_DIR/aptupdate/aptupdate_fp_only.log" "$XDG_RUNTIME_DIR/aptupdate/aptupdate_fp_one.log"
set +e
PATH="$TMP_ROOT/bin34" /bin/sh -c "$SILENT_FP_ONLY_CMD" >/dev/null 2>&1
RC34_FP_ONLY=$?
LOG34_FP_ONLY="$(cat "$XDG_RUNTIME_DIR/aptupdate/aptupdate_fp_only.log" 2>/dev/null || true)"
ARGS34_FP_ONLY="$(cat "$TMP_ROOT/m34/fp_solo_args" 2>/dev/null || true)"

PATH="$TMP_ROOT/bin34" /bin/sh -c "$SILENT_FP_ONE_CMD" >/dev/null 2>&1
RC34_FP_ONE=$?
LOG34_FP_ONE="$(cat "$XDG_RUNTIME_DIR/aptupdate/aptupdate_fp_one.log" 2>/dev/null || true)"
ARGS34_FP_ONE="$(cat "$TMP_ROOT/m34/fp_solo_args" 2>/dev/null || true)"
set -e

if [[ "$RC34_OVERLAP" -ne 0 ]] || [[ -n "$OUT34_OVERLAP" ]] || [[ -e "$TMP_ROOT/m34/premature" ]] || [[ ! -e "$TMP_ROOT/m34/pk_saw_fp" ]] || [[ "$FP34_CALLS" -ne 1 ]] || [[ -e "$TMP_ROOT/m34/fp_fd3_leaked" ]] || [[ "$FP34_ARGS" != *"--noninteractive"* ]] ||
	[[ "$RC34_CANCEL_ALL" -ne 126 ]] || [[ "$RAN34_CANCEL_ALL" -ne 0 ]] || ! grep -q '\[CANCELLED\]' <<<"$LOG34_CANCEL_ALL" ||
	[[ "$RC34_CANCEL_SINGLE" -ne 126 ]] || [[ "$RAN34_CANCEL_SINGLE" -ne 0 ]] || ! grep -q '\[CANCELLED\]' <<<"$LOG34_CANCEL_SINGLE" ||
	[[ "$RC34_SINGLE_OK" -ne 0 ]] || [[ -n "$LOG34_SINGLE_OK" ]] ||
	[[ "$RC34_SINGLE_127" -ne 1 ]] || ! grep -q '\[PKEXEC_FAILED\] code=127' <<<"$LOG34_SINGLE_127" ||
	[[ "$RC34_BOTH_APT" -ne 1 ]] || ! grep -q '\[FAILED\] apt' <<<"$LOG34_BOTH_APT" || grep -q '\[FAILED\] snap' <<<"$LOG34_BOTH_APT" || grep -q '\[PKEXEC_FAILED\]' <<<"$LOG34_BOTH_APT" ||
	[[ "$RC34_BOTH_SNAP" -ne 1 ]] || ! grep -q '\[FAILED\] snap' <<<"$LOG34_BOTH_SNAP" || grep -q '\[FAILED\] apt' <<<"$LOG34_BOTH_SNAP" || grep -q '\[PKEXEC_FAILED\]' <<<"$LOG34_BOTH_SNAP" ||
	[[ "$RC34_BOTH_ALL2" -ne 1 ]] || ! grep -q '\[FAILED\] apt' <<<"$LOG34_BOTH_ALL2" || ! grep -q '\[FAILED\] snap' <<<"$LOG34_BOTH_ALL2" || grep -q '\[PKEXEC_FAILED\]' <<<"$LOG34_BOTH_ALL2" ||
	[[ "$RC34_PK0_FP1" -ne 1 ]] || ! grep -q '\[FAILED\] flatpak' <<<"$LOG34_PK0_FP1" || grep -qE '\[FAILED\] (apt|snap)|\[PKEXEC_FAILED\]' <<<"$LOG34_PK0_FP1" || ! grep -q 'error: flatpak fast failure' <<<"$LOG34_PK0_FP1" ||
	[[ "$RC34_BENIGN_FP" -ne 1 ]] || ! grep -q '\[FAILED\] apt' <<<"$LOG34_BENIGN_FP" || grep -q '\[FAILED\] flatpak' <<<"$LOG34_BENIGN_FP" || ! grep -q 'E: real apt fatal error' <<<"$LOG34_BENIGN_FP" || grep -q 'benign flatpak' <<<"$LOG34_BENIGN_FP" ||
	[[ "$RC34_DUAL" -ne 1 ]] || [[ "$ORDER34_DUAL_OK" -ne 1 ]] || ! grep -q '\[FAILED\] apt' <<<"$LOG34_DUAL" || ! grep -q '\[FAILED\] flatpak' <<<"$LOG34_DUAL" || ! grep -q 'E: apt line 2' <<<"$LOG34_DUAL" || ! grep -q 'error: fp line 2' <<<"$LOG34_DUAL" ||
	[[ "$RC34_ROGUE" -ne 0 ]] || [[ -n "$OUT34_ROGUE" ]] || [[ "$T34_MS" -ge 1500 ]] || [[ -z "$AUTH_INNER34" ]] || [[ "$SIGPIPE34_RAN" -ne 0 ]] ||
	[[ "$PG34_OK" -ne 1 ]] || [[ "$DIR34_OK" -ne 1 ]] ||
	[[ "$RC34_FP_ONLY" -ne 1 ]] || [[ "$ARGS34_FP_ONLY" != "update -y --noninteractive" ]] || ! grep -q '\[FAILED\] flatpak' <<<"$LOG34_FP_ONLY" || ! grep -q 'error: flatpak solo failure' <<<"$LOG34_FP_ONLY" ||
	[[ "$RC34_FP_ONE" -ne 1 ]] || [[ "$ARGS34_FP_ONE" != "update -y --noninteractive -- org.example.App//stable" ]] || ! grep -q '\[FAILED\] flatpak' <<<"$LOG34_FP_ONE" || ! grep -q 'error: flatpak solo failure' <<<"$LOG34_FP_ONE"; then
	fail "Milestone 60 AC-2 concurrent silent Flatpak check failed (ov=$RC34_OVERLAP/out='$OUT34_OVERLAP'/calls=$FP34_CALLS/fd3=$(test -e "$TMP_ROOT/m34/fp_fd3_leaked" && echo 1 || echo 0) can=$RC34_CANCEL_ALL/$RAN34_CANCEL_ALL:$RC34_CANCEL_SINGLE/$RAN34_CANCEL_SINGLE s0=$RC34_SINGLE_OK s127=$RC34_SINGLE_127 both=$RC34_BOTH_APT/$RC34_BOTH_SNAP/$RC34_BOTH_ALL2 pk0fp1=$RC34_PK0_FP1 benign=$RC34_BENIGN_FP dual=$RC34_DUAL/ord=$ORDER34_DUAL_OK rogue=$RC34_ROGUE/${T34_MS}ms/sp=$SIGPIPE34_RAN pg=$PG34_OK($PG34_DIAG) dir=$DIR34_OK solo=$RC34_FP_ONLY/$RC34_FP_ONE)"
else
	pass "Milestone 60 AC-2 auth-gated concurrent silent Flatpak passes pre-auth/overlap/fd3/stdout, single+both pkexec rules, failure-only non-interleaved stderr, rogue postinst (${T34_MS}ms) + SIGPIPE fail-closed, trapped PGID + direct SIGTERM reaping, and solo/single silent Flatpak"
fi

# Test 35: APT list refresh gate (age, offline, lock, polkit, client) never prompts and always exits 0 unless timed out
mkdir -p "$TMP_ROOT/bin35" "$TMP_ROOT/lists35/partial" "$TMP_ROOT/state35"
for b in bash sh date stat sort head tail tr grep awk touch mkdir chmod test cat env timeout sleep sed; do
	ln -sf "$(command -v "$b")" "$TMP_ROOT/bin35/$b"
done
# rm first: writing through a symlink would hit the real system binary.
mock35() {
	rm -f "$TMP_ROOT/bin35/$1"
	printf '#!/usr/bin/env bash\n%s\n' "$2" >"$TMP_ROOT/bin35/$1"
	chmod +x "$TMP_ROOT/bin35/$1"
}
reset35() {
	rm -rf "$TMP_ROOT/state35" "$TMP_ROOT/bin35/pkcon"
	: >"$TMP_ROOT/calls35"
	mock35 ip 'echo "1.1.1.1 via 10.0.0.1 dev eth0 src 10.0.0.2"'
	mock35 nmcli 'echo none'
	mock35 ps 'exit 0'
	mock35 fuser 'exit 1'
	mock35 pgrep 'exit 1'
	mock35 gdbus 'echo "([],)"'
	mock35 pkcheck "echo \"pkcheck \$*\" >>'$TMP_ROOT/calls35'"
	mock35 pkgcli "echo \"pkgcli \$*\" >>'$TMP_ROOT/calls35'"
	for p in sudo pkexec; do mock35 "$p" "echo \"PROMPT $p\" >>'$TMP_ROOT/calls35'"; done
}
age35() { touch -d "@$(($(date +%s) - $1))" "$TMP_ROOT/lists35/partial" "$TMP_ROOT/lists35"; }
REFRESH35_CMD="$(get_cmd apt_refresh)"
REFRESH35_CMD="${REFRESH35_CMD//\/__STATE_DIR__/$TMP_ROOT/state35}"
REFRESH35_CMD="${REFRESH35_CMD//__STAMP_PATH__/$TMP_ROOT/no-such-stamp}"
REFRESH35_CMD="${REFRESH35_CMD//__LISTS_DIR__/$TMP_ROOT/lists35}"
BAD35=""
unset http_proxy https_proxy ftp_proxy no_proxy all_proxy HTTP_PROXY HTTPS_PROXY FTP_PROXY NO_PROXY ALL_PROXY
# run35 <label> <expected status prefix> <expected client calls> [expected rc]
run35() {
	local out rc=0 calls
	out="$(PATH="$TMP_ROOT/bin35" /bin/sh -c "${CMD35:-$REFRESH35_CMD}" 2>&1)" || rc=$?
	calls="$(grep -cE '^(pkgcli|pkcon) ' "$TMP_ROOT/calls35" || true)"
	out="${out##*$'\n'}"
	if [[ "$out" != "$2"* ]] || [[ "$calls" -ne "$3" ]] || [[ "$rc" -ne "${4:-0}" ]] || grep -qE 'PROMPT|allow-user-interaction' "$TMP_ROOT/calls35"; then
		BAD35+=" [$1: rc=$rc calls=$calls out='$out' log='$(tr '\n' ';' <"$TMP_ROOT/calls35")']"
	fi
}

reset35
age35 600
run35 below-threshold "fresh: last refresh 60" 0
reset35
age35 3400
run35 just-below-slack "fresh:" 0
reset35
age35 3500
run35 timer-drift-slack "refreshed: pkgcli" 1
reset35
age35 90000
run35 above-threshold "refreshed: pkgcli" 1
grep -qx 'pkgcli --yes --background refresh force' "$TMP_ROOT/calls35" || BAD35+=" [pkgcli args]"
grep -qE '^pkcheck --action-id org.freedesktop.packagekit.system-sources-refresh --process [0-9]+$' "$TMP_ROOT/calls35" || BAD35+=" [pkcheck args]"
run35 second-run-uses-attempt-stamp "skipped: last attempt was" 1
touch -d "@$(($(date +%s) - 4000))" "$TMP_ROOT/state35/apt-refresh.stamp"
run35 expired-attempt-stamp "refreshed: pkgcli" 2
reset35
age35 -90000
run35 future-timestamp "refreshed: pkgcli" 1

reset35
rm "$TMP_ROOT/bin35/pkgcli"
mock35 pkcon "echo \"pkcon \$*\" >>'$TMP_ROOT/calls35'"
age35 90000
run35 pkcon-fallback "refreshed: pkcon" 1
grep -qx 'pkcon --noninteractive --background --plain refresh force' "$TMP_ROOT/calls35" || BAD35+=" [pkcon args]"

reset35
mock35 pkcheck 'exit 2'
run35 auth-required "skipped: polkit requires authentication" 0
[[ ! -e "$TMP_ROOT/state35/apt-refresh.stamp" ]] || BAD35+=" [skip must not consume the attempt window]"
reset35
mock35 pkcheck 'echo "Error checking authorization" >&2; exit 127'
run35 pkcheck-error "skipped: pkcheck exit 127: Error checking" 0
reset35
mock35 pkcheck 'case "$*" in *system-network-proxy-configure*) exit 2;; esac'
http_proxy=http://127.0.0.1:9 run35 proxy-needs-auth "skipped: polkit requires authentication for system-network-proxy-configure" 0
run35 no-proxy-no-extra-check "refreshed: pkgcli" 1
reset35
mkdir -p "$TMP_ROOT/state35"
touch -d "@$(($(date +%s) + 90000))" "$TMP_ROOT/state35/apt-refresh.stamp"
run35 future-attempt-stamp "refreshed: pkgcli" 1
reset35
mkdir -p "$TMP_ROOT/real35"
ln -s "$TMP_ROOT/real35" "$TMP_ROOT/state35"
run35 symlinked-state-dir "skipped: attempt stamp directory" 0
reset35
mock35 touch 'exit 1'
run35 unwritable-stamp "skipped: attempt stamp is not writable" 0
ln -sf "$(command -v touch)" "$TMP_ROOT/bin35/touch"
reset35
rm "$TMP_ROOT/bin35/pkcheck"
run35 no-pkcheck "skipped: pkcheck not found" 0
reset35
rm "$TMP_ROOT/bin35/pkgcli"
run35 no-packagekit "skipped: no PackageKit client" 0
reset35
mock35 ip 'exit 1'
run35 offline "skipped: offline" 0
reset35
mock35 fuser 'exit 0'
run35 dpkg-lock "skipped: package manager is busy" 0
reset35
mock35 ps 'echo "apt-get apt-get update"'
run35 apt-running "skipped: package manager is busy" 0
reset35
mock35 pgrep 'exit 0'
mock35 gdbus "echo \"([objectpath '/12_abc'],)\""
run35 packagekit-transaction "skipped: package manager is busy" 0
reset35
mkdir -p "$TMP_ROOT/state35"
ln -s "$TMP_ROOT/victim35" "$TMP_ROOT/state35/apt-refresh.stamp"
run35 symlink-stamp "skipped: attempt stamp is a symlink" 0
[[ ! -e "$TMP_ROOT/victim35" ]] || BAD35+=" [symlink followed]"

reset35
mock35 pkgcli "echo \"pkgcli \$*\" >>'$TMP_ROOT/calls35'; echo 'Fatal error: mirror down' >&2; exit 5"
run35 client-failure "failed: pkgcli exit 5: Fatal error: mirror down" 1
run35 failure-is-not-repeated "skipped: last attempt was" 1
reset35
mock35 pkgcli "echo \"pkgcli \$*\" >>'$TMP_ROOT/calls35'; sleep 20"
CMD35="${REFRESH35_CMD/ 35s / 1s }" run35 timeout "started: pkgcli" 1 124
run35 timeout-is-not-repeated "skipped: last attempt was" 1
reset35
mock35 pkgcli 'echo "Failed to fetch https://user:secret@example.org/x" >&2; exit 5'
run35 credentials-are-redacted "failed: pkgcli exit 5: Failed to fetch https://***@example.org/x" 0
[[ "$REFRESH35_CMD" == "timeout --kill-after=5s 35s "* ]] || BAD35+=" [timeout must stay below the 45s watchdog]"

if [[ -n "$BAD35" ]]; then
	fail "APT list refresh gate:$BAD35"
else
	pass "APT list refresh gate honours threshold, attempt stamp, offline, lock, polkit, missing client, failure and timeout without prompting"
fi

# Test 36: a terminal that always exits 0 still leaves the update's own result in the rc file, one bit per source
BAD36=""
LOG36="$XDG_RUNTIME_DIR/term36"
mkdir -p "$TMP_ROOT/bin36"
cat >"$TMP_ROOT/bin36/faketerm" <<'EOF'
#!/usr/bin/env bash
shift
"$@"
exit 0
EOF
cat >"$TMP_ROOT/bin36/sudo" <<'EOF'
#!/usr/bin/env bash
[[ "$FAIL36" == *" $1 "* ]] && exit 100
exit 0
EOF
sed 's/\$1/flatpak/' "$TMP_ROOT/bin36/sudo" >"$TMP_ROOT/bin36/flatpak"
chmod +x "$TMP_ROOT/bin36/"*
run36() {
	local cmd rc=0
	cmd="$(get_cmd "$2")"
	rm -f "$LOG36/rc36"
	out36="$(printf '\n' | FAIL36="$3" PATH="$TMP_ROOT/bin36:/usr/bin:/bin" bash -c "${cmd//\/__LOG_DIR__/$LOG36}" 2>&1)" || rc=$?
	if [[ "$rc" -ne 0 ]] || [[ "$(cat "$LOG36/rc36" 2>/dev/null)" != "$4" ]] || [[ "$out36" != *"$5"* ]]; then
		BAD36+=" [$1: rc=$rc file='$(cat "$LOG36/rc36" 2>/dev/null)' out='$out36']"
	fi
}
run36 all-ok term_default_multi "" 0 ""
[[ "$out36" != *"Press Enter"* ]] || BAD36+=" [a successful update must close without a prompt]"
run36 apt-fails term_default_multi " apt " 1 "Press Enter to close"
run36 snap-fails term_default_multi " snap " 2 "Press Enter to close"
run36 apt-and-flatpak-fail term_default_multi " apt flatpak " 5 "Press Enter to close"
run36 upgrade-ok term_release_upgrade "" 0 CLOSE36
run36 upgrade-fails term_release_upgrade " do-release-upgrade " 100 CLOSE36
if [[ -n "$BAD36" ]]; then
	fail "terminal update result:$BAD36"
else
	pass "Terminal update result reaches the rc file when the terminal itself exits 0"
fi

# Test 37: which processes count as a running package manager. fuser cannot see root's files here, so ps decides.
BAD37=""
CHECK_LOCK37="$(get_cmd check_lock)"
mkdir -p "$TMP_ROOT/bin37"
for b in bash sh awk grep; do ln -sf "$(command -v "$b")" "$TMP_ROOT/bin37/$b"; done
printf '#!/bin/sh\nexit 1\n' >"$TMP_ROOT/bin37/fuser"
cp "$TMP_ROOT/bin37/fuser" "$TMP_ROOT/bin37/pgrep"
printf '#!/bin/sh\necho "$PS37"\n' >"$TMP_ROOT/bin37/ps"
chmod +x "$TMP_ROOT/bin37/fuser" "$TMP_ROOT/bin37/pgrep" "$TMP_ROOT/bin37/ps"
while IFS='|' read -r want line; do
	got="$(PS37="$line" PATH="$TMP_ROOT/bin37" /bin/sh -c "$CHECK_LOCK37" 2>&1)"
	[[ "$got" == "$want" ]] || BAD37+=" [$line: got '$got', want $want]"
done <<'EOF'
1|dpkg            /usr/bin/dpkg --configure -a
1|aptitude        aptitude
1|synaptic        synaptic
1|aptd            /usr/bin/python3 /usr/sbin/aptd
1|unattended-upgr /usr/bin/python3 /usr/bin/unattended-upgrade
1|python3         /usr/bin/python3 /usr/bin/nala upgrade
1|apt-get         apt-get upgrade -yq
0|apt-get         apt-get -s --with-new-pkgs upgrade
0|unattended-upgr /usr/bin/python3 /usr/share/unattended-upgrades/unattended-upgrade-shutdown --wait-for-signal
0|packagekitd     /usr/libexec/packagekitd
0|systemd         /sbin/init
EOF
if [[ -n "$BAD37" ]]; then
	fail "package manager detection:$BAD37"
else
	pass "Package manager detection knows every front end and ignores idle helpers"
fi

# Test 38: cache fallback to the file shared by versions up to 1.3.5, and the log of a job from before a restart
BAD38=""
DIR38="$TMP_ROOT/state38"
mkdir -p "$DIR38"
READ38="$(get_cmd cache_read)"
READ38="${READ38//\/__STATE_DIR__/$DIR38}"
echo legacy >"$DIR38/cache.json"
[[ "$(bash -c "$READ38")" == legacy ]] || BAD38+=" [recent legacy cache not used]"
touch -d '8 days ago' "$DIR38/cache.json"
[[ -z "$(bash -c "$READ38")" ]] || BAD38+=" [old legacy cache used]"
echo own >"$DIR38/7.cache.json"
touch "$DIR38/cache.json"
[[ "$(bash -c "$READ38")" == own ]] || BAD38+=" [own cache must win]"
rm "$DIR38/7.cache.json"
ln -s "$DIR38/cache.json" "$DIR38/7.cache.json"
[[ -z "$(bash -c "$READ38")" ]] || BAD38+=" [symlink followed]"
LOG38="$(get_cmd job_log_read)"
LOG38="${LOG38//\/__STATE_DIR__/$DIR38}"
echo mine >"$DIR38/aptupdate_all_7_100_1.log"
echo other >"$DIR38/aptupdate_all_7_100_2.log"
[[ "$(bash -c "$LOG38")" == mine ]] || BAD38+=" [wrong job log]"
[[ ! -e "$DIR38/aptupdate_all_7_100_1.log" && -e "$DIR38/aptupdate_all_7_100_2.log" ]] || BAD38+=" [wrong log removed]"
CLEAN38="$(get_cmd results_clean)"
touch -d '2 days ago' "$DIR38/aptupdate_rc_7_1_1" "$DIR38/aptupdate_rc_77_1_1"
touch "$DIR38/aptupdate_rc_7_2_1"
bash -c "${CLEAN38//\/__STATE_DIR__/$DIR38}"
[[ ! -e "$DIR38/aptupdate_rc_7_1_1" && -e "$DIR38/aptupdate_rc_77_1_1" && -e "$DIR38/aptupdate_rc_7_2_1" ]] || BAD38+=" [wrong result files removed: $(ls "$DIR38")]"
if [[ -n "$BAD38" ]]; then
	fail "cache and job log reads:$BAD38"
else
	pass "Cache fallback and job log reads pick the right file"
fi

# Test 40: snapd translates its table header from LANG or LC_MESSAGES, which must not become a package
mkdir -p "$TMP_ROOT/bin40"
cat >"$TMP_ROOT/bin40/snap" <<'EOF'
#!/usr/bin/env bash
if [[ "$LC_MESSAGES" == C && "$LANG" == C ]]; then echo "Name Version Rev"; else echo "Ad Surum Rev"; fi
[[ "$1" == list ]] && echo "fox 1 1" || echo "fox 2 2"
EOF
chmod +x "$TMP_ROOT/bin40/snap"
OUT40="$(LANG=tr_TR.UTF-8 LC_MESSAGES=tr_TR.UTF-8 PATH="$TMP_ROOT/bin40:/usr/bin:/bin" bash -c "$(get_cmd list_snap)")"
if [[ "$OUT40" == $'fox\tfox\tsnap\t1\t2' ]]; then
	pass "Snap list ignores a translated header"
else
	fail "Snap list with a translated header: '$OUT40'"
fi

# Test 41: two widgets announce the same updates once, and one widget may repeat itself
BAD41=""
DIR41="$HOME/.cache/aptupdate-test41.$$"
trap 'rm -rf "$TMP_ROOT" "${RUN39:-}" "$DIR41" /tmp/aptupdate-export-logdir' EXIT
mkdir -p "$TMP_ROOT/bin41"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "${*: -1}" >>"%s"\n' "$TMP_ROOT/notes41" >"$TMP_ROOT/bin41/notify-send"
# The slow notifier makes both widgets look for the record before either writes it, unless they lock each other out
sed -i '2i sleep 0.3' "$TMP_ROOT/bin41/notify-send"
chmod +x "$TMP_ROOT/bin41/"*
note41() {
	local cmd
	cmd="$(get_cmd "notify_shared_$1")"
	PATH="$TMP_ROOT/bin41:/usr/bin:/bin" bash -c "${cmd//\/__STATE_DIR__/${2:-$DIR41}}" || BAD41+=" [exit $? for $1]"
}
count41() {
	local got
	got="$(cat "$TMP_ROOT/notes41" 2>/dev/null | wc -l)"
	[[ "$got" -eq "$2" ]] || BAD41+=" [$1: $got notifications, want $2]"
}
note41 7 &
note41 8 &
wait
count41 both-at-once 1
rm -rf "$DIR41" "$TMP_ROOT/notes41"
note41 7
note41 8
count41 second-widget 1
[[ "$(cat "$TMP_ROOT/notes41")" == "3 updates available: it&#39;s 3 APT" ]] || BAD41+=" [text: $(cat "$TMP_ROOT/notes41")]"
note41 other
count41 same-text-about-other-packages 2
note41 7
count41 same-widget-again 3
touch -d '6 days ago' "$DIR41"/notified-*
note41 8
count41 days-later 3
rm -rf "$DIR41" "$TMP_ROOT/notes41"
mv "$TMP_ROOT/bin41/notify-send" "$TMP_ROOT/notify-ok"
printf '#!/bin/sh\nexit 1\n' >"$TMP_ROOT/bin41/notify-send"
chmod +x "$TMP_ROOT/bin41/notify-send"
PATH="$TMP_ROOT/bin41:/usr/bin:/bin" bash -c "$(get_cmd notify_shared_7 | sed "s#/__STATE_DIR__#$DIR41#g")" && BAD41+=" [failure not returned]"
mv "$TMP_ROOT/notify-ok" "$TMP_ROOT/bin41/notify-send"
note41 8
count41 first-widget-could-not-show-it 1
rm -rf "$DIR41"
mkdir -p "$DIR41/notify.lock"
chmod 0700 "$DIR41"
note41 other
count41 unusable-lock 2
rm -rf "$DIR41"
mkdir -p "$TMP_ROOT/real41"
ln -s "$TMP_ROOT/real41" "$DIR41"
note41 8
count41 unusable-directory 3
[[ -z "$(ls -A "$TMP_ROOT/real41")" ]] || BAD41+=" [symlinked directory was used]"
if [[ -n "$BAD41" ]]; then
	fail "shared notifications:$BAD41"
else
	pass "Two widgets announce the same updates once"
fi

# Test 39: main.qml on the real command engine with fake package managers, from the first check to a failed update
# The widget refuses /tmp for its result files, so this one needs a directory elsewhere.
mkdir -p "$HOME/.cache"
RUN39="$(mktemp -d "$HOME/.cache/aptupdate-test.XXXXXX")"
trap 'rm -rf "$TMP_ROOT" "$RUN39" "$DIR41" /tmp/aptupdate-export-logdir' EXIT
mkdir -p "$RUN39/bin" "$RUN39/imports/org/kde/plasma" "$RUN39/cache" "$RUN39/runtime"
chmod 0700 "$RUN39/runtime"
"$ROOT_DIR/tests/mocks_exec/build.sh"
ln -s "$ROOT_DIR/tests/mocks_exec/org/kde/plasma/plasmoid" "$RUN39/imports/org/kde/plasma/plasmoid"
fake39() { printf '#!/usr/bin/env bash\n%s\n' "$2" >"$RUN39/bin/$1" && chmod +x "$RUN39/bin/$1"; }
fake39 apt-get '[[ " $* " == *" -s "* ]] || { echo "real apt-get call: $*" >&2; exit 99; }; echo "Inst vim [1] (2 Ubuntu:26.04/resolute [amd64])"'
fake39 snap 'case "$1" in list) printf "Name Version Rev\nfox 1 1\n";; refresh) printf "Name Version Rev\nfox 2 2\n";; esac'
fake39 sudo '[[ "$1" == apt ]] && exit 100; exit 0'
fake39 konsole 'shift; "$@" </dev/null; exit 0'
fake39 ip 'echo "1.1.1.1 dev x"'
fake39 systemd-run 'while [[ "$1" != -- ]]; do shift; done; shift; exec "$@"'
fake39 flatpak 'exit 0'
for b in pkexec fwupdmgr pkgcli pkcon pkcheck systemctl; do fake39 "$b" 'exit 1'; done
for b in ps pgrep fuser notify-send; do fake39 "$b" 'exit 1'; done
if OUT39="$(PATH="$RUN39/bin:/usr/bin:/bin" XDG_CACHE_HOME="$RUN39/cache" XDG_RUNTIME_DIR="$RUN39/runtime" QT_QPA_PLATFORM=offscreen \
	/usr/lib/qt6/bin/qmltestrunner -import "$RUN39/imports" -input "$ROOT_DIR/tests/helpers/RealEngineTest.qml" 2>&1)" &&
	grep -q '"tApt":"1"' "$RUN39/cache/tozhax.aptupdate.plasmoid/"*.cache.json; then
	pass "main.qml checks, updates and reports a failure on the real command engine"
else
	fail "main.qml on the real command engine: $OUT39"
fi

if [[ "$FAILURES" -ne 0 ]]; then
	echo "TOTAL SHELL SEAM FAILURES: $FAILURES"
	exit 1
fi
echo "ALL SHELL SEAM CHECKS PASSED"
