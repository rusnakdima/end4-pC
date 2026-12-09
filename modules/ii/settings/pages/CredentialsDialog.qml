pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pam
import qs.modules.common
import qs.modules.common.widgets

/**
 * Change the current user's password or TPM PIN from Settings.
 *
 * Secrets live only in these text fields, are passed to PAM or a one-shot root
 * helper, and are cleared immediately. Nothing is logged or persisted here.
 */
WindowDialog {
    id: root
    required property string mode // "password" or "pin"
    signal done()

    backgroundWidth: 430
    show: true

    onClosing: root.done()

    property string errorText: ""
    property bool busy: false

    function clearSecrets() {
        currentField.text = "";
        newField.text = "";
        confirmField.text = "";
    }

    function fail(message) {
        root.busy = false;
        root.errorText = message;
    }

    function callHelper() {
        const isPin = root.mode === "pin";
        const env = isPin
            ? ({ END4PC_CURRENT_PIN: currentField.text, END4PC_NEW_PIN: newField.text })
            : ({ END4PC_NEW_PASSWORD: newField.text });
        helperProc.exec({
            command: ["sudo", "-n", isPin ? "/usr/local/bin/end4pc-set-pin"
                                          : "/usr/local/bin/end4pc-set-password",
                      SystemInfo.username],
            environment: env
        });
    }

    function apply() {
        root.errorText = "";
        if (newField.text !== confirmField.text) {
            root.fail(Translation.tr("New secrets do not match"));
            return;
        }
        if (newField.text.length < (root.mode === "pin" ? 4 : 1)) {
            root.fail(Translation.tr("New secret is too short"));
            return;
        }
        root.busy = true;
        if (root.mode === "pin") {
            // set-pin-helper verifies the current PIN itself against the TPM.
            callHelper();
        } else {
            // Verify the current account password through PAM first.
            verifyPam.start();
        }
    }

    Process {
        id: helperProc
        onExited: (code) => {
            if (code === 0) {
                root.clearSecrets();
                root.done();
            } else {
                root.fail(Translation.tr("Change failed — check the current secret and try again"));
            }
        }
    }

    PamContext {
        id: verifyPam
        onPamMessage: {
            if (this.responseRequired) this.respond(currentField.text);
        }
        onCompleted: result => {
            if (result === PamResult.Success) root.callHelper();
            else root.fail(Translation.tr("Current password is incorrect"));
        }
    }

    MaterialSymbol {
        Layout.alignment: Qt.AlignHCenter
        iconSize: 26
        text: root.mode === "pin" ? "passkey" : "password"
        color: Appearance.colors.colSecondary
    }

    WindowDialogTitle {
        Layout.fillWidth: true
        horizontalAlignment: Text.AlignHCenter
        text: root.mode === "pin" ? Translation.tr("Change TPM PIN")
                                  : Translation.tr("Change password")
    }

    WindowDialogParagraph {
        Layout.fillWidth: true
        text: Translation.tr("Verified by PAM/TPM. Stored only by your account, never by the shell.")
    }

    MaterialTextField {
        id: currentField
        Layout.fillWidth: true
        placeholderText: root.mode === "pin" ? Translation.tr("Current PIN")
                                             : Translation.tr("Current password")
        echoMode: TextInput.Password
        inputMethodHints: Qt.ImhSensitiveData
        enabled: !root.busy
    }

    MaterialTextField {
        id: newField
        Layout.fillWidth: true
        placeholderText: root.mode === "pin" ? Translation.tr("New PIN (4+ digits)")
                                             : Translation.tr("New password")
        echoMode: TextInput.Password
        inputMethodHints: root.mode === "pin" ? Qt.ImhDigitsOnly : Qt.ImhSensitiveData
        validator: root.mode === "pin" ? pinValidator : null
        enabled: !root.busy

        RegularExpressionValidator {
            id: pinValidator
            regularExpression: /^[0-9]*$/
        }
    }

    MaterialTextField {
        id: confirmField
        Layout.fillWidth: true
        placeholderText: Translation.tr("Repeat new secret")
        echoMode: TextInput.Password
        inputMethodHints: Qt.ImhSensitiveData
        enabled: !root.busy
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
        DialogButton {
            buttonText: Translation.tr("Change")
            enabled: !root.busy && currentField.text !== "" && newField.text !== ""
            onClicked: root.apply()
        }
    }
}
