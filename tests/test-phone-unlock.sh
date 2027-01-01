#!/usr/bin/env bash
# Run the real LockContext state transitions with no system services or PAM.
set -euo pipefail
cd "$(dirname "$0")/.."
lock=modules/common/panels/lock
context=$lock/LockContext.qml
surface=modules/ii/lock/LockSurface.qml
settings=modules/ii/settings/pages/LockConfig.qml
grep -q 'Qt.Key_F8' "$surface"
grep -q 'property bool phoneHandsFree: false' modules/common/Config.qml || { echo 'FAIL: hands-free unlock must default off'; exit 1; }
grep -q 'Config.options.lock.security.phoneHandsFree = value' "$settings"
grep -q 'path: "/etc/pam.d/end4-beacon"' "$settings"
grep -q 'path: "/etc/pam.d/end4-beacon"' "$context"
grep -q 'property bool phoneAwayLock: false' modules/common/Config.qml || { echo 'FAIL: away locking must default off'; exit 1; }
grep -q 'property int phoneAwayDelay: 10' modules/common/Config.qml
grep -q 'property int phoneLossDelay: 20' modules/common/Config.qml
grep -q 'Config.options.lock.security.phoneAwayLock = value' "$settings"
grep -q 'Config.options.lock.security.phoneAwayDelay = value' "$settings"
grep -q 'Config.options.lock.security.phoneLossDelay = value' "$settings"
grep -q 'property bool phoneProximity: false' modules/common/Config.qml || { echo 'FAIL: proximity must default off'; exit 1; }
grep -q 'Config.options.lock.security.phoneProximity = value' "$settings"
grep -q 'property bool proximityInhibit: false' services/Idle.qml
grep -q 'root.inhibit || root.proximityInhibit' services/Idle.qml
grep -q 'enabled: (root.inhibit || root.proximityInhibit)' services/Idle.qml
grep -q 'scripts/lock/phone-near.py' "$context"
grep -q '/.config/end4-phone/address' "$settings"
grep -q 'config: "end4-phone"' "$context" || { echo 'FAIL: missing dedicated phone PAM context'; exit 1; }
grep -q 'path: "/etc/pam.d/end4-phone"' "$context"
grep -q 'root.context.requestPhone()' "$surface"
grep -A1 'secureLock: GlobalStates.screenLocked' "$lock/LockScreen.qml" | grep -q 'root.lockSurfaceHealthy()'
grep 'root.unlockKeyring();' "$lock/LockScreen.qml" | grep -q '!lockContext.phoneApproved'
# Substitute external dependencies only. Expose the simulated PAM and service
# to the test, not to production. No helper processes or live lock are started.
dir=$(mktemp -d ./tests/.phone-XXXXXX)
trap 'rm -rf "$dir"' EXIT
sed -e '/^import qs/d; /^import Quickshell/d' -e 's/^Scope {/Item {/' \
    -e '/^    Process {/,/^    }/d' -e 's/GlobalStates\./state./g' \
    -e 's/Config.options.lock.security.phoneUnlock/phoneEnabled/g' \
    -e 's/Config.options.lock.security.phoneProximity/proximityEnabled/g' \
    -e 's/Config.options.lock.security.phoneHandsFree/handsFreeEnabled/g' \
    -e '/^    id: root/a\    property bool handsFreeEnabled: false\n    property alias beaconFile: beaconService\n    property alias freshness: beaconTimeout\n    property alias beaconRetryTimer: beaconRetry' \
    -e 's/Config.options.lock.security.phoneAwayLock/awayEnabled/g; s/Config.options.lock.useHyprlock/hyprlock/g' \
    -e 's/Config.options.lock.security.phoneAwayDelay/awaySeconds/g; s/Config.options.lock.security.phoneLossDelay/lossSeconds/g' \
    -e '/^    id: root/a\    property bool awayEnabled: false\n    property bool hyprlock: false\n    property int awaySeconds: 10\n    property int lossSeconds: 20\n    property alias retry: awayRetry' \
    -e 's/Idle\.setProximityInhibit(/idle.setProximityInhibit(/g' \
    -e '/^    id: root/a\    property bool idleInhibit: false\n    property var idle: ({ setProximityInhibit: function(active) { root.idleInhibit = active } })' \
    -e 's/onLoaded:/onLoadSucceeded:/' \
    -e 's/state\.screenLocked/sessionActive/g' \
    -e 's/Quickshell.env("HOME")/"test"/g; s/Quickshell.shellPath("\([^"]*\)")/"\1"/g' \
    -e '/^    id: root/a\    property bool proximityEnabled: false\n    property bool sessionActive: true\n    property alias address: phoneAddress' \
    -e '/^    id: root/a\    property bool phoneEnabled: true' \
    -e 's/PamResult.Success/0/g; s/PamResult.Error/2/g' \
    -e '/^    id: root/a\    property alias phone: phonePam\n    property alias service: phoneService\n    property var state: ({})' \
    "$context" > "$dir/LockContext.qml"
cat > "$dir/Process.qml" <<'QML'
import QtQuick
QtObject {
    property bool running
    property var command
    property QtObject stdout
    signal exited(int exitCode, int exitStatus)
    function finish(text, code = 0, status = 0) {
        if (stdout && stdout.emitLines) stdout.emitLines(text)
        stdout.text = text
        running = false
        exited(code, status)
    }
}
QML
cat > "$dir/SplitParser.qml" <<'QML'
import QtQuick
QtObject {
    property string text
    signal read(string data)
    function emitLine(line) { read(line) }
    function emitLines(text) {
        for (const raw of String(text).split("\n")) {
            const line = raw.trim()
            if (line.length > 0) read(line)
        }
    }
}
QML
cat > "$dir/StdioCollector.qml" <<'QML'
import QtQuick
QtObject {
    property string text
    property bool waitForEnd: true
    signal dataChanged()
    onTextChanged: dataChanged()
}
QML
cat > "$dir/PamContext.qml" <<'QML'
import QtQuick
QtObject {
    property string config
    property string configDirectory
    property bool active
    property bool responseRequired
    property int starts
    signal pamMessage()
    signal completed(int result)
    signal error(var error)
    function start() { starts++; active = true; return true }
    function abort() { active = false }
    function finish(result) { active = false; completed(result) }
}
QML
cat > "$dir/FileView.qml" <<'QML'
import QtQuick
QtObject {
    property string path
    property bool loaded
    property bool watchChanges
    property bool printErrors
    signal fileChanged()
    signal loadSucceeded()
    signal loadFailed()
    function reload() {}
}
QML
cat > "$dir/tst_phone.qml" <<'QML'
import QtQuick
import QtTest
TestCase {
    name: "PhoneUnlock"
    LockContext {
        id: b
        secureLock: false
        property int approvals: 0
        onUnlocked: action => {
            compare(action, LockContext.ActionEnum.Unlock)
            verify(b.phoneApproved)
            approvals++
        }
    }
    function beaconLock() {
        b.secureLock = false
        b.sessionActive = false
        b.reset()
        b.phoneEnabled = b.handsFreeEnabled = true
        b.address.loaded = b.beaconFile.loaded = true
        b.beaconFile.loadSucceeded()
        b.address.loadSucceeded()
        b.sessionActive = true
        b.secureLock = true
        verify(b.monitor.running)
        compare(b.monitor.command.join(" "), "/usr/bin/python scripts/lock/phone-near.py --beacon")
    }
    function hint() {
        b.monitor.finish("beacon\n")
        verify(b.beaconRequest && b.beaconRequest.active)
        compare(b.beaconRequest.config, "end4-beacon")
        compare(b.approvals, 0)
        compare(b.phone.starts, 0)
        verify(b.freshness.running && b.freshness.interval <= 5000)
        return b.beaconRequest
    }
    function test_beacon() {
        b.service.loaded = b.handsFreeEnabled = b.proximityEnabled = true
        b.secureLock = true
        b.address.loaded = true
        compare(b.monitor, null)
        b.phoneEnabled = false
        b.beaconFile.loaded = true
        compare(b.monitor, null)
        beaconLock()
        const staleProbe = b.monitor
        beaconLock()
        staleProbe.finish("beacon\n")
        compare(b.beaconRequest, null)
        for (const output of ["near\n", "beacon", "beacon\nextra\n"]) {
            b.monitor.finish(output)
            compare(b.beaconRequest, null)
            compare(b.monitor, null)
            beaconLock()
        }
        b.monitor.finish("beacon\n", 1)
        compare(b.beaconRequest, null)
        beaconLock()
        b.monitor.stdout.text = "beacon\n"
        verify(b.monitor.hintAt > 0)
        b.monitor.hintAt = Date.now() - 6000
        b.monitor.finish("beacon\n")
        compare(b.beaconRequest, null)
        beaconLock()
        for (const cancel of [
            () => b.currentText = "x", () => b.pinText = "1",
            () => b.authMethod = LockContext.AuthMethodEnum.Pin,
            () => b.targetAction = LockContext.ActionEnum.SwitchUser,
            () => b.secureLock = false, () => b.sessionActive = false,
            () => b.phoneEnabled = false, () => b.handsFreeEnabled = false,
            () => b.address.loaded = false, () => b.beaconFile.loaded = false,
            () => b.beaconFile.fileChanged(), () => b.address.fileChanged(), () => b.unlockInProgress = true,
            () => b.reset(), () => b.cancelPhone(), () => b.freshness.triggered()
        ]) {
            const previous = hint()
            cancel()
            verify(!previous.active)
            compare(b.beaconRequest, null)
            previous.finish(0)
            compare(b.approvals, 0)
            beaconLock()
        }
        const stale = hint()
        beaconLock()
        const current = hint()
        stale.finish(0)
        compare(b.beaconRequest, current)
        current.responseRequired = true
        current.pamMessage()
        verify(!current.active)
        current.finish(0)
        compare(b.approvals, 0)
        beaconLock()
        const expired = hint()
        expired.startedAt = Date.now() - 6000
        expired.finish(0)
        compare(b.approvals, 0)
        beaconLock()
        const failed = hint()
        failed.finish(1)
        compare(b.monitor, null)
        compare(b.approvals, 0)
        verify(b.beaconRetryTimer.running)
        verify(b.beaconRetryTimer.interval >= 1000)
        b.currentText = "x"
        verify(!b.beaconRetryTimer.running)
        b.currentText = ""
        compare(b.monitor, null)
        beaconLock()
        failed.finish(0)
        hint().finish(1)
        verify(b.beaconRetryTimer.running)
        b.beaconRetryTimer.stop()
        b.beaconRetryTimer.triggered()
        verify(b.monitor && b.monitor.running)
        compare(b.monitor.command.join(" "), "/usr/bin/python scripts/lock/phone-near.py --beacon")
        hint().finish(0)
        compare(b.approvals, 1)
        b.approvals = 0
        beaconLock()
        b.monitor.finish("", 1)
        compare(b.monitor, null)
        verify(b.beaconRetryTimer.running)
        b.beaconRetryTimer.stop()
        b.beaconRetryTimer.triggered()
        verify(b.monitor && b.monitor.running)
        beaconLock()
        const manual = hint()
        b.requestPhone()
        verify(!manual.active && b.phonePending)
        verify(!b.beaconRetryTimer.running)
        manual.finish(0)
        compare(b.approvals, 0)
        b.phone.finish(1)
        compare(b.monitor, null)
        verify(!b.beaconRetryTimer.running)
        beaconLock()
        b.monitor.finish("beacon\n")
        b.beaconRequest.finish(0)
        compare(b.approvals, 1)
        compare(b.phone.starts, 1)
    }
    LockContext {
        id: a
        secureLock: false
        phoneEnabled: false
        property int locks: 0
        state: ({ lock: () => { a.locks++; a.sessionActive = true } })
        onUnlocked: fail("Away detection must never unlock")
    }
    function test_away() {
        a.sessionActive = false
        a.address.loaded = true
        compare(a.awayWatcher, null)
        a.address.loaded = false
        a.awayEnabled = true
        compare(a.awayWatcher, null)
        a.address.loaded = true
        verify(a.awayWatcher.running)
        compare(a.awayWatcher.command.join(" "), "/usr/bin/python scripts/lock/phone-near.py --away 10 20")
        const independent = a.awayWatcher
        independent.stdout.emitLine("present")
        verify(a.awayPresent)
        verify(a.idleInhibit)
        independent.stdout.emitLine("absent")
        verify(!a.awayPresent)
        verify(!a.idleInhibit)
        independent.stdout.emitLine("present")
        verify(a.idleInhibit)
        a.phoneEnabled = a.proximityEnabled = true
        a.service.loaded = true
        compare(a.awayWatcher, independent)
        a.phoneEnabled = a.proximityEnabled = false
        a.service.loaded = false
        compare(a.awayWatcher, independent)
        for (const stop of [
            () => a.sessionActive = true, () => a.hyprlock = true,
            () => a.awayEnabled = false, () => a.address.loaded = false,
            () => a.address.fileChanged()
        ]) {
            const stale = a.awayWatcher
            stale.stdout.emitLine("present")
            verify(a.idleInhibit)
            stop()
            verify(!stale.running)
            verify(!a.awayPresent)
            verify(!a.idleInhibit)
            compare(a.awayWatcher, null)
            a.sessionActive = a.hyprlock = false
            a.awayEnabled = a.address.loaded = true
            a.address.loadSucceeded()
            verify(a.awayWatcher.running)
            stale.stdout.emitLine("present")
            verify(!a.idleInhibit)
            stale.finish("away\n")
            compare(a.locks, 0)
            compare(a.awayPresent, false)
        }
        const old = a.awayWatcher
        a.awaySeconds = 1
        verify(!old.running)
        old.finish("away\n")
        a.lossSeconds = 999
        compare(a.awayWatcher.command.slice(-2).join(" "), "5 120")
        a.awayWatcher.finish("away\n", 1)
        compare(a.awayWatcher, null)
        verify(a.retry.running)
        const delay = a.retry.interval
        a.retry.stop()
        a.retry.triggered()
        verify(a.awayWatcher.running)
        a.awayWatcher.finish("away\n", 0, 1)
        verify(a.retry.running && a.retry.interval > delay)
        a.sessionActive = true
        verify(!a.retry.running)
        a.retry.triggered()
        compare(a.awayWatcher, null)
        a.sessionActive = false
        compare(a.retry.interval, 5000)
        a.awayWatcher.finish("away\nextra\n")
        compare(a.locks, 0)
        compare(a.awayWatcher, null)
        a.awaySeconds = 15
        const current = a.awayWatcher
        current.finish("away\n")
        compare(a.locks, 1)
        compare(a.awayWatcher, null)
        a.sessionActive = false
        verify(a.awayWatcher.running && a.awayWatcher !== current)
        current.finish("away\n")
        compare(a.locks, 1)
        compare(a.phone.starts, 0)
        a.awayEnabled = false
    }
    LockContext {
        id: p
        secureLock: false
        onUnlocked: fail("Proximity cannot authorize an unlock")
    }
    function relock() {
        p.secureLock = false
        p.sessionActive = false
        p.reset()
        p.sessionActive = true
        p.secureLock = true
    }
    function test_proximity() {
        p.service.loaded = true
        p.address.loaded = true
        p.secureLock = true
        compare(p.monitor, null)
        p.address.loaded = false
        p.proximityEnabled = true
        compare(p.monitor, null)
        p.authMethod = LockContext.AuthMethodEnum.Pin
        p.address.loaded = true
        compare(p.monitor, null)
        relock()
        verify(p.monitor.running)
        const stale = p.monitor
        relock()
        verify(!stale.running)
        stale.finish("near\n")
        compare(p.phone.starts, 0)
        verify(p.monitor.running)
        for (const cancel of [
            () => p.currentText = "x", () => p.cancelPhone(),
            () => p.secureLock = false, () => p.authMethod = LockContext.AuthMethodEnum.Pin,
            () => p.proximityEnabled = false, () => p.address.loaded = false,
            () => p.phoneEnabled = false, () => p.targetAction = LockContext.ActionEnum.Reboot
        ]) {
            const previous = p.monitor
            cancel()
            verify(!previous.running)
            p.reset()
            p.secureLock = p.phoneEnabled = p.proximityEnabled = p.address.loaded = true
            previous.finish("near\n")
            compare(p.phone.starts, 0)
            compare(p.monitor, null)
            relock()
        }
        p.monitor.finish("near\n", 1)
        compare(p.monitor, null)
        p.proximityEnabled = false
        p.proximityEnabled = true
        compare(p.monitor, null)
        relock()
        p.monitor.finish("not near\n")
        compare(p.phone.starts, 0)
        relock()
        p.monitor.finish("near\n")
        compare(p.phone.starts, 1)
        verify(p.phonePending)
        p.phone.finish(1)
        p.reset()
        compare(p.monitor, null)
        relock()
        p.monitor.finish("near\n")
        p.proximityEnabled = false
        verify(!p.phonePending)
        p.phone.finish(0)
        p.proximityEnabled = true
        compare(p.monitor, null)
        relock()
        const manual = p.monitor
        p.requestPhone()
        verify(!manual.running)
        manual.finish("near\n")
        p.proximityEnabled = false
        verify(p.phonePending)
        p.phone.finish(1)
        p.proximityEnabled = true
        compare(p.monitor, null)
        compare(p.phone.starts, 3)
        p.proximityEnabled = false
        relock()
        p.requestPhone()
        p.phone.finish(1)
        p.proximityEnabled = true
        compare(p.monitor, null)
        compare(p.phone.starts, 4)
    }
    LockContext {
        id: c
        secureLock: false
        property int approvals: 0
        onUnlocked: action => { compare(action, LockContext.ActionEnum.Unlock); approvals++ }
    }
    function test_approval() {
        c.requestPhone()
        c.service.loaded = true
        c.requestPhone()
        c.secureLock = true
        c.phoneEnabled = false
        verify(!c.phoneAvailable, "Disabled phone approval must not be offered")
        c.requestPhone()
        c.phoneEnabled = true
        verify(c.phoneAvailable)
        c.targetAction = LockContext.ActionEnum.Reboot
        c.requestPhone()
        c.reset()
        compare(c.phone.starts, 0)
        const invalidate = [
            () => c.currentText = "x", () => c.pinText = "1",
            () => c.authMethod = LockContext.AuthMethodEnum.Pin,
            () => c.targetAction = LockContext.ActionEnum.Poweroff,
            () => c.secureLock = false, () => c.reset(), () => c.cancelPhone(),
            () => c.service.loaded = false, () => c.phoneEnabled = false
        ]
        for (const change of invalidate) {
            const starts = c.phone.starts
            c.requestPhone()
            verify(c.phonePending)
            change()
            verify(!c.phonePending)
            c.reset()
            c.service.loaded = true
            c.phoneEnabled = true
            c.secureLock = true
            c.requestPhone()
            compare(c.phone.starts, starts + 1)
            c.phone.finish(0)
            compare(c.approvals, 0)
        }
        c.requestPhone()
        c.phone.responseRequired = true
        c.phone.pamMessage()
        verify(!c.phonePending)
        c.phone.finish(0)
        compare(c.approvals, 0)
        c.requestPhone()
        c.phoneDeadline = Date.now() - 1
        c.phone.finish(0)
        compare(c.approvals, 0)
        c.requestPhone()
        c.phone.finish(1)
        compare(c.approvals, 0)
        verify(c.phoneFailed)
        c.requestPhone()
        c.phone.finish(0)
        compare(c.approvals, 1)
        verify(c.phoneApproved)
    }
}
QML
QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -input "$dir/tst_phone.qml" -o -,txt
grep -q 'property bool phoneUnlock: true' modules/common/Config.qml
grep -q 'Config.options.lock.security.phoneUnlock = value' "$settings"
grep -q 'path: "/etc/pam.d/end4-phone"' "$settings"
