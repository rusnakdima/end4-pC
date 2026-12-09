pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Services.Polkit
import qs.modules.common

Singleton {
    id: root

    // Low-risk action IDs default the dialog to PIN mode. Authorization
    // strength is decided by the system PAM stack, never by this UI.
    readonly property var defaultLowRiskActions: [
        "org.freedesktop.udisks2.filesystem-mount",
        "org.freedesktop.udisks2.filesystem-mount-system",
        "org.freedesktop.udisks2.e2fsprogs-check"
    ]

    function isLowRiskAction(actionId, list) {
        if (!actionId || !list) return false;
        for (const entry of list) {
            if (actionId === entry || actionId.startsWith(entry + ".")) return true;
        }
        return false;
    }

    function preferredMethod(actionId, list) {
        return root.isLowRiskAction(actionId, list) ? "pin" : "password";
    }

    property alias agent: polkitAgent
    property alias active: polkitAgent.isActive
    property alias flow: polkitAgent.flow
    property bool interactionAvailable: false
    property string method: "password"
    property string cleanMessage: {
        if (!root.flow) return "";
        return root.flow.message.endsWith(".")
            ? root.flow.message.slice(0, -1)
            : root.flow.message
    }
    property string cleanPrompt: {
        const inputPrompt = PolkitService.flow?.inputPrompt.trim() ?? "";
        const cleanedInputPrompt = inputPrompt.endsWith(":") ? inputPrompt.slice(0, -1) : inputPrompt;
        const usePasswordChars = !PolkitService.flow?.responseVisible ?? true
        return cleanedInputPrompt || (usePasswordChars ? Translation.tr("Password") : Translation.tr("Input"))
    }

    function cancel() {
        root.flow.cancelAuthenticationRequest()
    }

    function submit(string) {
        root.flow.submit(string)
        root.interactionAvailable = false
    }

    Connections {
        target: root.flow
        // pam_u2f makes the conversation multi-turn: a rejected PIN is followed
        // by a password prompt from pam_unix. Each new prompt must re-enable
        // the field, not just the start of the request.
        function onIsResponseRequiredChanged() {
            root.interactionAvailable = root.flow?.isResponseRequired ?? false;
        }
        function onInputPromptChanged() {
            if (root.flow?.isResponseRequired) root.interactionAvailable = true;
        }
        function onAuthenticationFailed() {
            root.interactionAvailable = true;
        }
    }

    PolkitAgent {
        id: polkitAgent
        onAuthenticationRequestStarted: {
            root.interactionAvailable = true;
            root.method = (Config.options.polkit?.pinForLowRisk ?? false)
                ? root.preferredMethod(this.flow?.actionId ?? "", root.defaultLowRiskActions)
                : "password";
        }
    }
}
