import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.modules.common.functions
import Qt5Compat.GraphicalEffects
import QtQuick
import Quickshell.Io
import Quickshell.Widgets

IconImage {
    id: root
    property string url
    property string displayText

    property real size: 32
    property string downloadUserAgent: Config.options?.networking.userAgent ?? ""
    property string faviconDownloadPath: Directories.favicons
    property string domainName: url.includes("vertexaisearch") ? displayText : StringUtils.getDomain(url)
    property string faviconUrl: `https://www.google.com/s2/favicons?domain=${domainName}&sz=32`
    property string fileName: `${domainName}.ico`
    property string faviconFilePath: `${faviconDownloadPath}/${fileName}`
    property string urlToLoad
    property bool downloadStarted: false

    // Checking the cache with a process spawned a bash for every delegate,
    // even when the file was already there. Hundreds of overview search
    // delegates doing this at once exhausted the shell's file descriptors.
    FileView {
        id: faviconCacheView
        path: Qt.resolvedUrl(root.faviconFilePath)
        watchChanges: false
        onLoadedChanged: {
            if (!faviconCacheView.loaded) return
            root.urlToLoad = root.faviconFilePath
        }
        onLoadFailed: {
            root.downloadStarted = true
            faviconDownloadProcess.running = true
        }
    }

    Process {
        id: faviconDownloadProcess
        running: false
        command: ["bash", "-c", `curl -s '${root.faviconUrl}' -o '${root.faviconFilePath}' -L -H 'User-Agent: ${root.downloadUserAgent}'`]
        onExited: (exitCode, exitStatus) => {
            root.downloadStarted = false
            root.urlToLoad = root.faviconFilePath
        }
    }

    source: Qt.resolvedUrl(root.urlToLoad)
    implicitSize: root.size

    layer.enabled: true
    layer.effect: OpacityMask {
        maskSource: Rectangle {
            width: root.implicitSize
            height: root.implicitSize
            radius: Appearance.rounding.full
        }
    }
}