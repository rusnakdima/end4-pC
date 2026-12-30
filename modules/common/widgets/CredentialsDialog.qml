pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pam
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * Change the current user's password or TPM PIN from Settings.
 *
 * Step 1 always verifies the account password through PAM (service "login"),
 * for both choices; only then are the new-secret fields shown. The PIN change
 * is authorized by that verification, not by the old PIN. Secrets live only
 * in these fields, are handed to PAM or a one-shot root helper, and are
 * cleared immediately. Nothing is logged.
 */
WindowDialog {
    id: root
    required property string mode // "password" or "pin"
    signal done()

    backgroundWidth: 430
    show: true

    property string errorText: ""
    property bool busy: false
    property bool verified: false
    property string helperPayload: ""

    // Escape and outside-click are handled by WindowDialog as dismiss.
    onDismiss: root.done()

    function clearSecrets() {
        currentField.text = "";
        newField.text = "";
        confirmField.text = "";
    }

    function fail(message) {
        root.busy = false;
        root.errorText = message;
    }

    function verify() {
        root.errorText = "";
        if (currentField.text === "") {
            root.fail(Translation.tr("Enter your current password"));
            return;
        }
        // Both choices authorize with the account password (PAM service
        // "login"). The PIN is never verified here: it is a new secret.
        root.busy = true;
        verifyPam.start();
    }

    function callHelper() {
        const isPin = root.mode === "pin";
        // Secrets go over stdin, never the environment or argv. The sudoers
        // rules are NOPASSWD only (no SETENV). PIN protocol: new PIN, current
        // PIN (empty: account password was verified in step 1), verified=1.
        root.helperPayload = isPin
            ? (newField.text + "\n\n1\n")
            : (newField.text + "\n");
        helperProc.command = [
            "sudo", "-n",
            isPin ? "/usr/local/bin/end4pc-set-pin" : "/usr/local/bin/end4pc-set-password",
            SystemInfo.username
        ];
        helperProc.stdinEnabled = true;
        helperProc.running = true;
    }

    function apply() {
        root.errorText = "";
        if (root.mode === "pin" && !/^[0-9]{4,}$/.test(newField.text)) {
            root.fail(Translation.tr("PIN must be at least four digits"));
            return;
        }
        if (newField.text !== confirmField.text) {
            root.fail(Translation.tr("New secrets do not match"));
            return;
        }
        root.busy = true;
        callHelper();
    }

    PamContext {
        id: verifyPam
        onPamMessage: {
            if (this.responseRequired) this.respond(currentField.text);
        }
        onCompleted: result => {
            if (result === PamResult.Success) {
                root.verified = true;
                root.busy = false;
            } else {
                root.fail(Translation.tr("Current password is incorrect"));
            }
        }
    }

    Process {
        id: helperProc
        // Same collector pattern as AvatarDropArea.qml: surface the helper's
        // last error line instead of only a generic failure.
        onRunningChanged: {
            if (helperProc.running) {
                helperProc.write(root.helperPayload);
                root.helperPayload = "";
                helperProc.stdinEnabled = false;
            }
        }
        stdout: StdioCollector { id: helperOut }
        stderr: StdioCollector { id: helperErr }
        onExited: code => {
            if (code === 0) {
                root.clearSecrets();
                root.done();
            } else {
                const errLines = helperErr.text.trim().split("\n")
                    .filter(line => line.trim() !== "");
                const outLines = helperOut.text.trim().split("\n")
                    .filter(line => line.trim() !== "");
                let detail = "";
                if (errLines.length > 0) detail = errLines[errLines.length - 1].trim();
                else if (outLines.length > 0) detail = outLines[outLines.length - 1].trim();
                if (detail !== "") {
                    if (detail.length > 200) detail = detail.slice(0, 200) + "…";
                    root.fail(Translation.tr("Change failed") + ": " + detail);
                } else {
                    root.fail(Translation.tr("Change failed — try again"));
                }
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        MaterialSymbol {
            Layout.alignment: Qt.AlignHCenter
            iconSize: 26
            text: root.mode === "pin" ? "passkey" : "password"
            color: Appearance.colors.colSecondary
        }
        Item { Layout.fillWidth: true }
        RippleButton {
            Layout.preferredWidth: 28
            Layout.preferredHeight: 28
            buttonRadius: Appearance.rounding.full
            colBackground: "transparent"
            onClicked: root.done()
            contentItem: MaterialSymbol {
                anchors.centerIn: parent
                text: "close"
                iconSize: 18
                color: Appearance.colors.colOnSurfaceVariant
            }
        }
    }

    WindowDialogTitle {
        Layout.fillWidth: true
        horizontalAlignment: Text.AlignHCenter
        text: root.mode === "pin" ? Translation.tr("Change TPM PIN")
                                  : Translation.tr("Change password")
    }

    WindowDialogParagraph {
        Layout.fillWidth: true
        text: root.verified
            ? Translation.tr("Step 2 of 2 — choose and confirm the new secret.")
            : Translation.tr("Step 1 of 2 — confirm your current secret to continue.")
    }

    StyledText {
        Layout.fillWidth: true
        visible: !root.verified
        text: Translation.tr("Current password")
        color: Appearance.colors.colOnSurfaceVariant
        font.pixelSize: Appearance.font.pixelSize.small
    }

    PasswordField {
        id: currentField
        visible: !root.verified
        placeholderText: Translation.tr("Enter your current password")
        inputMethodHints: Qt.ImhSensitiveData
        enabled: !root.busy
        onAccepted: root.verify()
    }

    StyledText {
        Layout.fillWidth: true
        visible: root.verified
        text: root.mode === "pin" ? Translation.tr("New PIN (4+ digits)")
                                  : Translation.tr("New password")
        color: Appearance.colors.colOnSurfaceVariant
        font.pixelSize: Appearance.font.pixelSize.small
    }

    PasswordField {
        id: newField
        visible: root.verified
        placeholderText: root.mode === "pin" ? Translation.tr("Enter new PIN")
                                             : Translation.tr("Enter new password")
        inputMethodHints: root.mode === "pin" ? Qt.ImhDigitsOnly : Qt.ImhSensitiveData
        enabled: !root.busy
        onAccepted: root.apply()
    }

    StyledText {
        Layout.fillWidth: true
        visible: root.verified
        text: Translation.tr("Repeat new secret")
        color: Appearance.colors.colOnSurfaceVariant
        font.pixelSize: Appearance.font.pixelSize.small
    }

    PasswordField {
        id: confirmField
        visible: root.verified
        placeholderText: Translation.tr("Repeat the new secret")
        inputMethodHints: Qt.ImhSensitiveData
        enabled: !root.busy
        onAccepted: root.apply()
    }

    Text {
        Layout.fillWidth: true
        visible: root.errorText !== ""
        text: root.errorText
        color: Appearance.colors.colError
        wrapMode: Text.Wrap
    }

    WindowDialogButtonRow {
        Layout.bottomMargin: 10
        Item { Layout.fillWidth: true }
        DialogButton {
            buttonText: Translation.tr("Cancel")
            onClicked: {
                root.clearSecrets();
                root.done();
            }
        }
        // One row for both steps: the action follows the step label, Cancel
        // stays beside it so the row never collapses to a single hidden button.
        DialogButton {
            buttonText: root.verified ? Translation.tr("Change") : Translation.tr("Verify")
            enabled: !root.busy && (root.verified ? newField.text !== ""
                                                  : currentField.text !== "")
            onClicked: {
                if (root.verified) root.apply();
                else root.verify();
            }
        }
    }
}
