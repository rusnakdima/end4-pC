pragma ComponentBehavior: Bound
pragma Singleton
import qs.modules.common
import qs.modules.common.utils
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Controls
import Qt.labs.synchronizer
import Quickshell

Singleton {
    id: root

    enum Action {
        Copy,
        Edit,
        Search,
        CharRecognition,
        QrCode,
        Record,
        RecordWithSound
    }

    property string imageSearchEngineBaseUrl: Config.options.search.imageSearch.imageSearchEngineBaseUrl
    // Empty means xdg-open. Point it at another browser (or browser flags)
    // when the default one mishandles the results link.
    property string imageSearchOpenCommand: (Config.options.search.imageSearch.openCommand ?? "").trim() || "xdg-open"

    /**
     * Translate a selection local to one monitor into the compositor layout
     * coordinates that `wf-recorder --geometry` expects.
     *
     * The crop coordinates used for screenshots are monitor-local and scaled
     * to the output's physical buffer, but wf-recorder works in the same
     * global logical space that slurp reports. Passing the crop numbers
     * unchanged recorded the primary monitor (offset 0,0) instead of the
     * selected zone on any other monitor, and the wrong size on HiDPI.
     */
    function recordingRegionFor(x, y, width, height, offsetX, offsetY) {
        return `${Math.round(offsetX + x)},${Math.round(offsetY + y)} `
            + `${Math.round(width)}x${Math.round(height)}`;
    }

    /**
     * Which annotation backend the Edit action should use.
     *
     * `backend` is always present (defaults merge), so the legacy boolean is
     * resolved here rather than as a "backend is absent" check: an explicit
     * satty/swappy choice wins, and a user who had useSatty = true keeps
     * Satty. Everyone else moves to the native editor.
     */
    function effectiveBackend(backend, useSatty) {
        if (backend !== undefined && backend !== null && backend !== "" && backend !== "native")
            return backend;
        return useSatty ? "satty" : "native";
    }

    function currentAnnotationBackend() {
        return root.effectiveBackend(Config.options.regionSelector.annotation.backend,
                                     Config.options.regionSelector.annotation.useSatty);
    }

    /**
     * Whether a snip action opens the in-shell annotation editor instead of
     * an external app. A plain snip (Copy) is included: the point of the
     * native editor is to draw on the selection first and copy or save from
     * inside it. Search, OCR, QR and recording keep their direct paths.
     */
    function usesNativeEditor(action, backend) {
        return backend === "native"
            && (action === ScreenshotAction.Action.Copy || action === ScreenshotAction.Action.Edit);
    }

    function getCommand(x, y, width, height, screenshotPath, action, saveDir = "", systemAudio = false, microphone = false, recordingRegion = "") {
        // Set command for action
        const rx = Math.round(x);
        const ry = Math.round(y);
        const rw = Math.round(width);
        const rh = Math.round(height);
        const cropBase = `magick ${StringUtils.shellSingleQuoteEscape(screenshotPath)} `
            + `-crop ${rw}x${rh}+${rx}+${ry} +repage`
        const cropToStdout = `${cropBase} PNG:-`
        const cropInPlace = `${cropBase} '${StringUtils.shellSingleQuoteEscape(screenshotPath)}'`
        const cleanup = `rm '${StringUtils.shellSingleQuoteEscape(screenshotPath)}'`
        // Older callers that do not know their monitor offset keep the old
        // behaviour; callers that do pass recordingRegion in layout space.
        const recordRegion = recordingRegion !== "" ? recordingRegion : `${rx},${ry} ${rw}x${rh}`
        const audioFlags = (systemAudio ? " --sound" : "") + (microphone ? " --mic" : "")
        const annotationCommand = `${root.currentAnnotationBackend() === "satty" ? "satty" : "swappy"} -f -`;
        switch (action) {
            case ScreenshotAction.Action.Copy:
                if (saveDir === "") {
                    // not saving the screenshot, just copy to clipboard
                    return ["bash", "-c", `${cropToStdout} | wl-copy --type image/png && ${cleanup}`]
                    break;
                }
                return [
                    "bash", "-c",
                    `mkdir -p '${StringUtils.shellSingleQuoteEscape(saveDir)}' && \
                    saveFileName="screenshot-$(date '+%Y-%m-%d_%H.%M.%S').png" && \
                    savePath="${saveDir}/$saveFileName" && \
                    ${cropToStdout} | tee >(wl-copy --type image/png) > "$savePath" && \
                    ${cleanup}`
                ]

                break;
            case ScreenshotAction.Action.Edit:
                return ["bash", "-c", `${cropToStdout} | ${annotationCommand} && ${cleanup}`]
                break;
            case ScreenshotAction.Action.Search: {
                // The engine fetches the image from a public URL, so the crop
                // is uploaded first. A failed upload used to leave url= empty
                // and open a page that searched nothing; report the failure
                // (with the last host error) instead, and always remove the
                // temporary crop. Huge crops are shrunk first: the upload is
                // the slow, failure-prone part and Lens reads a 2560px image.
                const searchPath = StringUtils.shellSingleQuoteEscape(screenshotPath);
                return ["bash", "-c", `${cropInPlace} || { ${cleanup}; exit 1; }
magick '${searchPath}' -resize '2560x2560>' '${searchPath}' 2>/dev/null
errorLog=$(mktemp)
imageUrl=$('${StringUtils.shellSingleQuoteEscape(Directories.scriptPath)}/images/upload_for_search.py' '${searchPath}' 2>"$errorLog")
if [ -z "$imageUrl" ]; then
    reason=$(sed -n 's/^upload-for-search: //p' "$errorLog" | paste -sd'; ' - | cut -c1-200)
    if [ -z "$reason" ]; then reason="no host answered"; fi
    rm -f "$errorLog"
    notify-send -a "Screen Snip" "Image search failed" "Could not upload the snip to any image host: $reason"
    ${cleanup}
    exit 1
fi
rm -f "$errorLog"
encoded=$(jq -rn --arg u "$imageUrl" '$u|@uri' 2>/dev/null)
if [ -z "$encoded" ]; then encoded="$imageUrl"; fi
url="${root.imageSearchEngineBaseUrl}$encoded"
if ! ${root.imageSearchOpenCommand} "$url"; then
    printf '%s' "$url" | wl-copy
    notify-send -a "Screen Snip" "Image search" "Could not open the browser; the link was copied"
fi
${cleanup}`];
            }
            case ScreenshotAction.Action.CharRecognition: {
                // Optionally hand the recognised text to Advanced Paste so it
                // can be converted to Markdown, JSON, a code block, etc.
                const toAdvancedPaste = (Config.options?.advancedPaste?.ocrOpensPopup ?? true)
                    ? ` && sleep 0.1 && qs -c end4-pC ipc call advancedPaste open`
                    : "";
                // "auto" uses every installed recognition language. osd
                // (orientation/script detector) and equ (equations) are
                // listed by --list-langs but are not languages: passing them
                // to -l corrupts recognition. An explicit list such as
                // "rus+eng" is intersected with what is installed, so one
                // missing language pack cannot abort the whole run.
                const configuredLanguages = (Config.options?.advancedPaste?.ocrLanguages ?? "auto").trim() || "auto";
                const ocrScript = `${cropInPlace}
ocrLangs='${StringUtils.shellSingleQuoteEscape(configuredLanguages)}'
installed=$(tesseract --list-langs 2>/dev/null | awk 'NR>1' | grep -vxE 'osd|equ')
if [ -z "$ocrLangs" ] || [ "$ocrLangs" = auto ]; then
    ocrLangs=$(printf '%s\\n' "$installed" | paste -sd+ -)
else
    kept=
    for lang in $(printf '%s' "$ocrLangs" | tr '+' ' '); do
        if printf '%s\\n' "$installed" | grep -qx "$lang"; then
            if [ -n "$kept" ]; then kept="$kept+$lang"; else kept="$lang"; fi
        fi
    done
    ocrLangs=$kept
fi
if [ -z "$ocrLangs" ]; then
    notify-send -a "Screen Snip" "OCR unavailable" "Install tesseract language data (e.g. tesseract-data-eng)"
else
    ocrText=$(tesseract '${StringUtils.shellSingleQuoteEscape(screenshotPath)}' stdout -l "$ocrLangs")
    if [ -n "$ocrText" ]; then
        printf '%s' "$ocrText" | wl-copy${toAdvancedPaste}
    else
        notify-send -a "Screen Snip" "No text recognized" "Try a larger or sharper selection"
    fi
fi
rm -f '${StringUtils.shellSingleQuoteEscape(screenshotPath)}'`
                return ["bash", "-c", ocrScript];
                break;
            }
            case ScreenshotAction.Action.QrCode:
                // NOTE: zxing-cpp handles 1px/module and inverted codes that zbar misses
                return ["bash", "-c", `${cropInPlace} && { if ! command -v ZXingReader >/dev/null; then notify-send -a "Screen Snip" "QR scan unavailable" "Install the zxing-cpp package"; else qrText=$(ZXingReader -single -bytes '${StringUtils.shellSingleQuoteEscape(screenshotPath)}' 2>/dev/null); if [ -n "$qrText" ]; then printf '%s' "$qrText" | wl-copy && notify-send -a "Screen Snip" "QR code copied" "$qrText"; else notify-send -a "Screen Snip" "No QR code found" "Try a larger or sharper selection"; fi; fi; }; ${cleanup}`]
                break;
            case ScreenshotAction.Action.Record:
                return ["bash", "-c", `${Directories.recordScriptPath} --region '${recordRegion}'${audioFlags}`]
                break;
            case ScreenshotAction.Action.RecordWithSound:
                return ["bash", "-c", `${Directories.recordScriptPath} --region '${recordRegion}' --sound${microphone ? " --mic" : ""}`]
                break;
            default:
                console.warn("[Region Selector] Unknown snip action, skipping snip.");
                return;
        }
    }
}
