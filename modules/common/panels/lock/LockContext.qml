import qs
import qs.services
import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pam

Scope {
    id: root

    enum ActionEnum { Unlock, Poweroff, Reboot, SwitchUser }
    enum AuthMethodEnum { Password, Pin }

    signal shouldReFocus()
    signal unlocked(targetAction: var)
    signal failed()

    // These properties are in the context and not individual lock surfaces
    // so all surfaces can share the same state.
    property string currentText: ""
    property var authMethod: LockContext.AuthMethodEnum.Password
    property string pinText: ""
    property bool unlockInProgress: false
    property bool showFailure: false
    property bool fingerprintsConfigured: false
    property var targetAction: LockContext.ActionEnum.Unlock
    property bool alsoInhibitIdle: false

    required property bool secureLock
    readonly property bool phoneAllowed: sessionLocked && secureLock && Config.options.lock.security.phoneUnlock
        && targetAction === LockContext.ActionEnum.Unlock
    readonly property bool phoneAvailable: phoneAllowed && phoneService.loaded
    readonly property bool inputIdle: !unlockInProgress && currentText.length === 0 && pinText.length === 0
    readonly property bool phoneEligible: phoneAvailable && inputIdle
    readonly property bool phoneBusy: phonePam.active
    property bool phonePending: false
    property bool phoneFailed: false
    property bool phoneApproved: false
    property double phoneDeadline: 0

    onPhoneEligibleChanged: if (!phoneEligible) cancelPhone()
    onAuthMethodChanged: cancelPhone()

    // reset() also runs on the password clear timer. Only a real unlock
    // re-arms proximity; retries, provider errors and F8 all consume this lock.
    readonly property bool sessionLocked: GlobalStates.screenLocked
    readonly property bool handsFree: Config.options.lock.security.phoneHandsFree
    readonly property bool proximityConfigured: !handsFree && Config.options.lock.security.phoneProximity && phoneAddress.loaded
    readonly property bool canMonitor: phoneAllowed && inputIdle && phoneAddress.loaded && !phoneAddress.refreshing
        && (handsFree ? beaconService.loaded && !beaconService.refreshing : proximityConfigured && phoneService.loaded)
        && authMethod === LockContext.AuthMethodEnum.Password && !phoneBusy && !phonePending
    property bool proximityUsed: false
    property bool autoPending: false
    property int beaconRetryDelay: 1200
    property Process monitor: null

    onSessionLockedChanged: {
        if (!sessionLocked) {
            cancelPhone();
            proximityUsed = false;
        }
    }
    onProximityConfiguredChanged: if (!proximityConfigured && autoPending) cancelPhone()
    onHandsFreeChanged: {
        if (monitor && monitor.beaconMode !== handsFree) stopMonitor();
        if (!handsFree) cancelBeacon();
    }
    onCanMonitorChanged: {
        if (!canMonitor) {
            stopMonitor();
            cancelBeacon();
        } else if (!proximityUsed) {
            beaconRetry.stop();
            beaconRetryDelay = 1200;
            proximityUsed = true;
            monitor = monitorComponent.createObject(root, { beaconMode: handsFree });
            if (monitor) monitor.running = true;
        }
    }

    FileView {
        id: phoneAddress
        property bool refreshing: false
        path: Quickshell.env("HOME") + "/.config/end4-phone/address"
        printErrors: false
        watchChanges: true
        onLoaded: refreshing = false
        onLoadFailed: refreshing = false
        onFileChanged: {
            refreshing = true;
            root.stopMonitor();
            if (root.autoPending) root.cancelPhone();
            reload();
        }
    }

    // Separate from PAM. Each new process must see the phone nearby before
    // it can report a departure, including after unlock or a policy change.
    readonly property var awayCommand: {
        if (sessionLocked || Config.options.lock.useHyprlock || !Config.options.lock.security.phoneAwayLock
                || !phoneAddress.loaded || phoneAddress.refreshing) return null;
        const delay = Math.max(5, Math.min(120, Config.options.lock.security.phoneAwayDelay));
        const loss = Math.max(5, Math.min(120, Config.options.lock.security.phoneLossDelay));
        return ["/usr/bin/python", Quickshell.shellPath("scripts/lock/phone-near.py"), "--away", String(delay), String(loss)];
    }
    property Process awayWatcher: null
    property bool awayPresent: false
    onAwayPresentChanged: Idle.setProximityInhibit(awayPresent)
    Component.onDestruction: if (awayPresent) Idle.setProximityInhibit(false)
    onAwayCommandChanged: {
        awayRetry.stop();
        awayRetry.interval = 5000;
        awayPresent = false;
        const previous = awayWatcher;
        awayWatcher = null;
        if (previous) {
            previous.running = false;
            previous.destroy();
        }
        startAwayWatcher();
    }

    function startAwayWatcher() {
        if (!awayCommand || awayWatcher) return;
        awayWatcher = awayComponent.createObject(root, { command: awayCommand });
        if (awayWatcher) awayWatcher.running = true;
    }

    Timer {
        id: awayRetry
        interval: 5000
        onTriggered: {
            interval = Math.min(interval * 2, 60000);
            root.startAwayWatcher();
        }
    }

    Component {
        id: awayComponent
        Process {
            id: watcher
            property bool sawAway: false
            stdout: SplitParser {
                onRead: data => {
                    if (root.awayWatcher !== watcher) return;
                    const line = String(data).trim();
                    if (line === "present") {
                        root.awayPresent = true;
                    } else if (line === "absent") {
                        root.awayPresent = false;
                    } else if (line === "away") {
                        watcher.sawAway = true;
                    } else {
                        watcher.sawAway = false;
                    }
                }
            }
            onExited: (exitCode, exitStatus) => {
                if (root.awayWatcher !== watcher) return;
                const shouldLock = watcher.sawAway;
                root.awayWatcher = null;
                root.awayPresent = false;
                watcher.destroy();
                if (!root.awayCommand) return;
                if (exitCode !== 0 || exitStatus !== 0) {
                    awayRetry.restart();
                } else if (shouldLock) {
                    GlobalStates.lock();
                }
            }
        }
    }

    function stopMonitor() {
        const previous = monitor;
        if (!previous) return;
        monitor = null;
        previous.running = false;
        previous.destroy();
    }

    Component {
        id: monitorComponent
        Process {
            id: probe
            required property bool beaconMode
            property double hintAt: 0
            command: ["/usr/bin/python", Quickshell.shellPath("scripts/lock/phone-near.py")].concat(beaconMode ? ["--beacon"] : [])
            stdout: StdioCollector {
                id: output
                waitForEnd: !probe.beaconMode
                // Charge any delay between the hint and helper exit to the
                // same freshness window as PAM.
                onDataChanged: if (probe.beaconMode && !probe.hintAt && text.length) probe.hintAt = Date.now()
            }
            onExited: (exitCode, exitStatus) => {
                // A stopped helper may finish after another lock has started.
                if (root.monitor !== probe) return;
                root.monitor = null;
                probe.destroy();
                if (!root.canMonitor || beaconMode !== root.handsFree) return;
                const okExit = exitCode === 0 && exitStatus === 0;
                if (beaconMode) {
                    // A hint only starts authentication. Never treat it as proof.
                    if (!okExit || output.text !== "beacon\n" || root.beaconRequest) {
                        root.scheduleBeaconRetry();
                        return;
                    }
                    const age = Date.now() - hintAt;
                    if (!hintAt || age < 0 || age >= beaconTimeout.interval) {
                        root.scheduleBeaconRetry();
                        return;
                    }
                    root.beaconRequest = beaconComponent.createObject(root, { startedAt: hintAt });
                    if (!root.beaconRequest) {
                        root.scheduleBeaconRetry();
                        return;
                    }
                    beaconTimeout.restart();
                    if (!root.beaconRequest.start()) {
                        root.cancelBeacon();
                        root.scheduleBeaconRetry();
                    }
                } else if (okExit && output.text === "near\n") {
                    root.requestPhone();
                    root.autoPending = root.phonePending;
                }
            }
        }
    }

    Timer {
        id: beaconRetry
        interval: 1200
        onTriggered: root.startBeaconMonitor()
    }

    function startBeaconMonitor() {
        if (!root.canMonitor || !root.handsFree || !root.proximityUsed
                || root.monitor || root.beaconRequest) return;
        root.monitor = monitorComponent.createObject(root, { beaconMode: true });
        if (root.monitor) root.monitor.running = true;
    }

    function scheduleBeaconRetry() {
        if (!root.canMonitor || !root.handsFree || !root.proximityUsed) return;
        beaconRetry.stop();
        beaconRetry.interval = root.beaconRetryDelay;
        root.beaconRetryDelay = Math.min(root.beaconRetryDelay * 2, 10000);
        beaconRetry.start();
    }

    FileView {
        id: beaconService
        property bool refreshing: false
        path: "/etc/pam.d/end4-beacon"
        printErrors: false
        watchChanges: true
        onLoaded: refreshing = false
        onLoadFailed: refreshing = false
        onFileChanged: {
            refreshing = true;
            reload();
        }
    }

    // Give each hint its own PAM object. Invalidate its identity before
    // aborting so a delayed completion can never approve a later lock.
    property PamContext beaconRequest: null
    function cancelBeacon() {
        beaconRetry.stop();
        const previous = beaconRequest;
        if (!previous) return;
        beaconRequest = null;
        beaconTimeout.stop();
        if (previous.active) previous.abort();
        previous.destroy();
    }

    Timer {
        id: beaconTimeout
        interval: 5000
        onTriggered: {
            const timedOut = root.beaconRequest !== null;
            root.cancelBeacon();
            if (timedOut) root.scheduleBeaconRetry();
        }
    }

    Component {
        id: beaconComponent
        PamContext {
            id: attempt
            required property double startedAt
            config: "end4-beacon"
            onPamMessage: {
                if (responseRequired && root.beaconRequest === attempt) root.cancelBeacon();
            }
            onCompleted: result => {
                if (root.beaconRequest !== attempt) return;
                const age = Date.now() - startedAt;
                const approved = result === PamResult.Success && root.handsFree && root.canMonitor
                    && beaconTimeout.running && age >= 0 && age < beaconTimeout.interval;
                root.beaconRequest = null;
                beaconTimeout.stop();
                attempt.destroy();
                if (approved) root.finishPhoneUnlock();
                else root.scheduleBeaconRetry();
            }
            onError: error => {
                if (root.beaconRequest !== attempt) return;
                root.cancelBeacon();
                root.scheduleBeaconRetry();
            }
        }
    }

    FileView {
        id: phoneService
        path: "/etc/pam.d/end4-phone"
        printErrors: false
        watchChanges: true
        onFileChanged: {
            root.cancelPhone();
            reload();
        }
    }

    function requestPhone() {
        if (!phoneEligible || phoneBusy || phonePending) return;
        proximityUsed = true;
        stopMonitor();
        cancelBeacon();
        passwordClearTimer.stop();
        phoneFailed = false;
        phonePending = true;
        phoneDeadline = Date.now() + phoneTimeout.interval;
        phoneTimeout.restart();
        if (!phonePam.start()) cancelPhone(true);
    }

    function cancelPhone(failed = false) {
        // Let the module drain. Aborting locally could allow a new request
        // while the provider is still waiting for the previous approval.
        stopMonitor();
        cancelBeacon();
        autoPending = false;
        phonePending = false;
        phoneTimeout.stop();
        phoneFailed = failed;
    }

    Timer {
        id: phoneTimeout
        interval: 30000
        onTriggered: root.cancelPhone(true)
    }

    PamContext {
        id: phonePam
        // System PAM service, current session user only. No typed responses.
        config: "end4-phone"
        onPamMessage: {
            if (responseRequired) {
                root.cancelPhone(true);
                abort();
            }
        }
        onCompleted: result => {
            if (!root.phonePending) return;
            const approved = result === PamResult.Success && root.phoneEligible
                && Date.now() < root.phoneDeadline;
            root.cancelPhone(!approved);
            if (approved) root.finishPhoneUnlock();
        }
    }

    function finishPhoneUnlock() {
        root.phoneApproved = true;
        root.alsoInhibitIdle = false;
        root.unlocked(LockContext.ActionEnum.Unlock);
    }

    function resetTargetAction() {
        root.targetAction = LockContext.ActionEnum.Unlock;
    }

    function clearText() {
        root.currentText = "";
    }

    function resetClearTimer() {
        if (!phonePending) passwordClearTimer.restart();
    }

    function reset() {
        root.cancelPhone();
        root.phoneApproved = false;
        root.resetTargetAction();
        root.authMethod = LockContext.AuthMethodEnum.Password;
        root.clearText();
        root.pinText = "";
        root.unlockInProgress = false;
        stopFingerPam();
    }

    Timer {
        id: passwordClearTimer
        interval: 10000
        onTriggered: {
            root.reset();
        }
    }

    onCurrentTextChanged: {
        if (currentText.length > 0) {
            showFailure = false;
            GlobalStates.screenUnlockFailed = false;
        }
        GlobalStates.screenLockContainsCharacters = currentText.length > 0;
        passwordClearTimer.restart();
    }

    onPinTextChanged: {
        if (pinText.length > 0) {
            showFailure = false;
            GlobalStates.screenUnlockFailed = false;
        }
        GlobalStates.screenLockContainsCharacters = pinText.length > 0;
        passwordClearTimer.restart();
    }

    function tryUnlock(alsoInhibitIdle = false) {
        root.alsoInhibitIdle = alsoInhibitIdle;
        root.authMethod = LockContext.AuthMethodEnum.Password;
        root.unlockInProgress = true;

        stopFingerPam();

        pam.start();
    }

    // Separate, hardware-backed method: the typed value is the security
    // key's PIN, never the account password. It goes to pinPam and is cleared
    // the moment PAM consumes it.
    function tryPinUnlock(alsoInhibitIdle = false) {
        root.alsoInhibitIdle = alsoInhibitIdle;
        root.authMethod = LockContext.AuthMethodEnum.Pin;
        root.unlockInProgress = true;

        stopFingerPam();

        pinPam.start();
    }

    function tryFingerUnlock() {
        if (root.fingerprintsConfigured) {
            fingerPam.start();
        }
    }

    function stopFingerPam() {
        if (fingerPam.active) {
            fingerPam.abort();
        }
    }

    Process {
        id: fingerprintCheckProc
        running: true
        command: ["bash", "-c", "fprintd-list $(whoami)"]
        stdout: StdioCollector {
            id: fingerprintOutputCollector
            onStreamFinished: {
                root.fingerprintsConfigured = fingerprintOutputCollector.text.includes("Fingerprints for user");
                root.tryFingerUnlock();
            }
        }
        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0) {
                // console.warn("[LockContext] fprintd-list command exited with error:", exitCode, exitStatus);
                root.fingerprintsConfigured = false;
            }
        }
    }
    
    PamContext {
        id: pam

        // pam_unix will ask for a response for the password prompt
        onPamMessage: {
            if (this.responseRequired) {
                this.respond(root.currentText);
            }
        }

        // pam_unix won't send any important messages so all we need is the completion status.
        onCompleted: result => {
            if (result == PamResult.Success) {
                root.unlocked(root.targetAction);
            } else {
                root.clearText();
                root.unlockInProgress = false;
                GlobalStates.screenUnlockFailed = true;
                root.showFailure = true;

                root.tryFingerUnlock();
            }
        }
    }

    PamContext {
        id: fingerPam

        configDirectory: "pam"
        config: "fprintd.conf"

        onCompleted: result => {
            if (result == PamResult.Success) {
                root.unlocked(root.targetAction);
                stopFingerPam();
            } else if (result == PamResult.Error) { // if timeout or etc..
                tryFingerUnlock()
            }
        }
    }

    PamContext {
        id: pinPam

        configDirectory: "pam"
        config: "pin.conf"

        // pam_exec asks for the TPM PIN. Cue-only messages need no response;
        // the PIN prompt is answered from pinText, which is cleared at once so
        // the PIN is never retained by the shell.
        onPamMessage: {
            if (this.responseRequired) {
                this.respond(root.pinText);
                root.pinText = "";
            }
        }

        onCompleted: result => {
            if (result === PamResult.Success) {
                root.unlocked(root.targetAction);
            } else {
                root.authMethod = LockContext.AuthMethodEnum.Password;
                root.pinText = "";
                root.clearText();
                root.unlockInProgress = false;
                GlobalStates.screenUnlockFailed = true;
                root.showFailure = true;
            }
        }
    }
}
