import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.models.quickToggles
import qs.modules.common.functions
import qs.modules.common.widgets

AndroidQuickToggleButton {
    id: root

    toggleModel: WaydroidToggle {}

    // Body left-click toggles start/stop at any tile size; right-click
    // (altAction) still opens the full UI.
    bodyToggles: true

    onOpenMenu: Waydroid.openFullUI()
}
