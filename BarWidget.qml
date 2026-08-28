import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui

// A bar button that reboots straight into the UEFI firmware setup, the
// bootloader menu, or a drive you pick from a list.
//
// Pure front-end: every action shells out to bin/omarchy-bootpick, which owns
// the logind / efibootmgr / reboot logic. Read that script (and the README)
// for how each path works and why it needs (or doesn't need) a password.
BarWidget {
    id: root
    moduleName: "nihalebr.bootpick"

    // ---- theme handles (same shape the other bar widgets use) --------------
    readonly property color fg: bar ? bar.foreground : Color.foreground
    readonly property color dim: Qt.rgba(fg.r, fg.g, fg.b, 0.58)
    readonly property color faint: Qt.rgba(fg.r, fg.g, fg.b, 0.10)
    readonly property color accent: Color.accent
    readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

    // ---- Nerd Font glyphs -------------------------------------------------
    // By code point, never a literal Private Use Area character (those get
    // mangled in transit). All BMP, all verified rendered in JetBrainsMono
    // Nerd Font.
    readonly property string gChip: String.fromCharCode(0xF2DB)  // fa-microchip
    readonly property string gGear: String.fromCharCode(0xF013)  // fa-cog
    readonly property string gList: String.fromCharCode(0xF03A)  // fa-list
    readonly property string gDrive: String.fromCharCode(0xF0A0)  // fa-hdd-o
    readonly property string gUndo: String.fromCharCode(0xF0E2)  // fa-undo
    readonly property string gBoot: String.fromCharCode(0xF01E)  // fa-rotate-right

    readonly property string ellipsis: String.fromCharCode(0x2026)

    // bin/omarchy-bootpick resolves relative to this QML file, i.e. inside the
    // installed plugin dir. Invoked as `bash <path> ...` so a missing exec bit
    // (zip download, cp -r) can't break it.
    readonly property string binPath: Qt.resolvedUrl("bin/omarchy-bootpick").toString().replace(/^file:\/\//, "")

    readonly property int bootMenuTimeout: {
        var v = parseInt(String(setting("bootMenuTimeout", 10)), 10);
        return (isFinite(v) && v >= 0) ? v : 10;
    }

    // ---- state ----------------------------------------------------------
    property bool popupOpen: false
    property bool hasEfi: true       // gates the "Another device" / "Cancel override" rows
    property bool hasPending: false  // an armed BootNext -> offer "Cancel override"
    property string confirmKey: ""   // "" = row list; "firmware"/"menu" = confirm view
    property bool restarting: false  // set right before a reboot verb runs
    property int selectedIndex: 0

    readonly property bool opened: popupOpen

    readonly property var rows: {
        var r = [
            {
                key: "firmware",
                glyph: gGear,
                label: "UEFI",
                sub: "Firmware setup screen",
                confirm: "Restart now and open the UEFI firmware setup?"
            },
            {
                key: "menu",
                glyph: gList,
                label: "Bootloader",
                sub: "The bootloader (Limine) menu",
                confirm: "Restart now and stop at the bootloader menu?"
            }
        ];
        if (hasEfi)
            r.push({
                key: "device",
                glyph: gDrive,
                label: "Another Device" + ellipsis,
                sub: "Pick a boot target, then restart",
                confirm: ""
            });
        if (hasEfi && hasPending)
            r.push({
                key: "cancel",
                glyph: gUndo,
                label: "Cancel Override",
                sub: "Clear the pending boot override",
                confirm: ""
            });
        return r;
    }

    readonly property string confirmText: {
        for (var i = 0; i < rows.length; i++)
            if (rows[i].key === confirmKey)
                return rows[i].confirm;
        return "";
    }

    // ---- actions ------------------------------------------------------
    function openPopup() {
        popupOpen = true;
    }
    function closePopup() {
        popupOpen = false;
    }
    function close() {
        popupOpen = false;
    }
    function toggle() {
        popupOpen = !popupOpen;
    }

    onPopupOpenChanged: {
        confirmKey = "";
        selectedIndex = 0;
        if (popupOpen) {
            efiCheck.running = true;
            pendingCheck.running = true;
        }
    }

    function activateRow(key) {
        if (key === "firmware" || key === "menu") {
            confirmKey = key;                 // immediate reboot -> confirm first
            return;
        }
        if (key === "device") {
            run(["device"]);
            close();
            return;
        }
        if (key === "cancel") {
            run(["cancel"]);
            close();
            return;
        }
    }

    function confirmYes() {
        if (confirmKey === "firmware") {
            restarting = true;
            run(["firmware"]);
            rebootFailsafe.restart();
        } else if (confirmKey === "menu") {
            restarting = true;
            run(["menu", String(bootMenuTimeout)]);
            rebootFailsafe.restart();
        }
    }

    function confirmBack() {
        confirmKey = "";
    }

    function run(args) {
        runner.command = ["bash", root.binPath].concat(args);
        runner.running = true;
    }

    // If the reboot verb somehow returns without rebooting, don't leave the
    // popup wedged on "Restarting".
    Timer {
        id: rebootFailsafe
        interval: 20000
        onTriggered: {
            root.restarting = false;
            root.close();
        }
    }

    // ---- processes ----------------------------------------------------
    Process {
        id: runner
        stdout: StdioCollector {
            waitForEnd: true
        }
        stderr: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                var msg = String(text).trim();
                if (msg.length)
                    console.warn("[bootpick]", msg);
            }
        }
    }

    Process {
        id: efiCheck
        command: ["test", "-d", "/sys/firmware/efi"]
        onExited: function (code) {
            root.hasEfi = (code === 0);
        }
    }

    Process {
        id: pendingCheck
        command: ["bash", root.binPath, "pending"]
        onExited: function (code) {
            root.hasPending = (code === 0);
        }
    }

    // ---- IPC: let a Hyprland keybind summon the popup -----------------
    //   omarchy-shell shell call nihalebr.bootpick.ui toggle
    IpcHandler {
        target: "nihalebr.bootpick.ui"
        function toggle(): void {
            root.broadcast("toggle");
        }
        function open(): void {
            root.broadcast("openPopup");
        }
        function close(): void {
            root.broadcast("closePopup");
        }
        function status(): string {
            return JSON.stringify({
                open: root.popupOpen,
                pending: root.hasPending,
                efi: root.hasEfi
            });
        }
    }

    // ---- bar pill ----------------------------------------------------
    implicitWidth: pill.implicitWidth
    implicitHeight: pill.implicitHeight

    WidgetButton {
        id: pill
        anchors.fill: parent
        bar: root.bar
        horizontalMargin: 9
        fontSize: Style.font.body
        text: root.gChip
        active: root.popupOpen
        hasVisualContent: true
        tooltipText: "Reboot Into" + root.ellipsis + "\nUEFI setup, the bootloader menu, or another device"
        onPressed: function (button) {
            root.toggle();
        }
    }

    // ---- popup -----------------------------------------------------
    // KeyboardPanel (layer-shell), not an xdg PopupCard: an xdg popup only maps
    // on pointer/keyboard input, so a keybind summon would open nothing.
    KeyboardPanel {
        id: popup
        anchorItem: pill
        bar: root.bar
        owner: root
        open: root.popupOpen
        focusTarget: keyCatcher
        contentWidth: popup.fittedContentWidth(Style.space(320))
        contentHeight: popup.fittedContentHeight(column.implicitHeight, Style.space(600))

        PanelKeyCatcher {
            id: keyCatcher
            anchors.fill: parent

            onCloseRequested: {
                if (root.confirmKey !== "")
                    root.confirmBack();
                else
                    root.close();
            }
            onMoveRequested: function (dx, dy) {
                if (root.confirmKey !== "" || root.restarting)
                    return;
                var n = root.rows.length;
                if (n > 0)
                    root.selectedIndex = (root.selectedIndex + dy + n) % n;
            }
            onActivateRequested: {
                if (root.restarting)
                    return;
                if (root.confirmKey !== "")
                    root.confirmYes();
                else if (root.selectedIndex >= 0 && root.selectedIndex < root.rows.length)
                    root.activateRow(root.rows[root.selectedIndex].key);
            }
            onTextKey: function (t) {
                if (root.confirmKey !== "" || root.restarting)
                    return;
                var map = {
                    "1": "firmware",
                    "2": "menu",
                    "3": "device",
                    "c": "cancel",
                    "C": "cancel"
                };
                var want = map[t];
                if (!want)
                    return;
                for (var i = 0; i < root.rows.length; i++)
                    if (root.rows[i].key === want) {
                        root.selectedIndex = i;
                        root.activateRow(want);
                        return;
                    }
            }

            Column {
                id: column
                width: parent.width
                spacing: Style.space(4)

                Text {
                    width: parent.width
                    text: root.restarting ? "RESTARTING" + root.ellipsis : root.confirmKey !== "" ? "CONFIRM" : "REBOOT INTO"
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    font.letterSpacing: 2
                    font.bold: true
                    bottomPadding: Style.space(6)
                }

                // ---- confirm view
                Column {
                    width: parent.width
                    spacing: Style.space(12)
                    visible: root.confirmKey !== "" && !root.restarting

                    Text {
                        width: parent.width
                        wrapMode: Text.WordWrap
                        text: root.confirmText
                        color: root.fg
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.body
                    }
                    Text {
                        width: parent.width
                        wrapMode: Text.WordWrap
                        text: "Closes your apps and restarts right away. One-shot — your normal boot order is untouched."
                        color: root.dim
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.bodySmall
                    }
                    Row {
                        spacing: Style.space(8)
                        Button {
                            text: "Restart"
                            iconText: root.gBoot
                            foreground: root.fg
                            accent: root.accent
                            active: true
                            onClicked: root.confirmYes()
                        }
                        Button {
                            text: "Back"
                            bordered: true
                            foreground: root.fg
                            accent: root.accent
                            onClicked: root.confirmBack()
                        }
                    }
                }

                // ---- restarting view
                Text {
                    width: parent.width
                    visible: root.restarting
                    wrapMode: Text.WordWrap
                    text: "Restarting now…"
                    color: root.fg
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                }

                // ---- row list
                Column {
                    width: parent.width
                    spacing: Style.space(2)
                    visible: root.confirmKey === "" && !root.restarting

                    Repeater {
                        model: root.rows

                        Rectangle {
                            id: rowItem
                            width: parent.width
                            implicitHeight: Style.space(46)
                            radius: Style.cornerRadius
                            readonly property bool hot: rowMouse.containsMouse || root.selectedIndex === index
                            color: hot ? root.faint : "transparent"

                            Row {
                                anchors.fill: parent
                                anchors.leftMargin: Style.space(12)
                                anchors.rightMargin: Style.space(12)
                                spacing: Style.space(12)

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Style.space(20)
                                    horizontalAlignment: Text.AlignHCenter
                                    text: modelData.glyph
                                    color: root.fg
                                    font.family: root.fontFamily
                                    font.pixelSize: Style.font.title
                                }
                                Column {
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: Style.space(1)
                                    Text {
                                        text: modelData.label
                                        color: root.fg
                                        font.family: root.fontFamily
                                        font.pixelSize: Style.font.body
                                        font.weight: Font.Medium
                                    }
                                    Text {
                                        text: modelData.sub
                                        color: root.dim
                                        font.family: root.fontFamily
                                        font.pixelSize: Style.font.caption
                                    }
                                }
                            }

                            MouseArea {
                                id: rowMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onEntered: root.selectedIndex = index
                                onClicked: root.activateRow(modelData.key)
                            }
                        }
                    }

                    Text {
                        width: parent.width
                        topPadding: Style.space(10)
                        wrapMode: Text.WordWrap
                        text: root.hasEfi ? "UEFI setup and the bootloader menu need no password. Picking a device asks for one in a terminal." : "Not booted in UEFI mode — only the bootloader menu is available here."
                        color: root.dim
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.caption
                    }
                }
            }
        }
    }
}
