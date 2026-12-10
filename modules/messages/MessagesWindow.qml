pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import Quickshell
import qs.components
import qs.config
import qs.services
import "../../services/messages.js" as MJ

// Messages: your texts and contacts, through your phone over Bluetooth
// (services/Messages.qml keeps them; PhoneData reads and sends). Like the
// phone's own app: conversations on the left, bubbles on the right, and a
// Contacts tab with a card for each person.
//
// Motion: a bubble you send rises out of the box you wrote it in, and one that
// arrives rises from the bottom on its side (spatial: where it came from);
// switching conversation is a quick fade (the content would otherwise jump);
// the tab's knob slides. Opening the window, picking rows and typing don't
// move anything. Reduced motion keeps the fades, drops the rising and growing.
FloatingWindow {
    id: win

    title: "Messages"
    implicitWidth: 1000
    implicitHeight: 680
    color: Theme.frame
    visible: true
    onVisibleChanged: if (!visible) Messages.open = false

    property string query: ""
    readonly property real now: clock.now
    Timer { id: clock; property real now: Date.now() / 1000; interval: 30000; running: true; repeat: true; onTriggered: now = Date.now() / 1000 }

    readonly property color accent: Theme.tone("action")
    function onColor(c: color): color { return (0.299 * c.r + 0.587 * c.g + 0.114 * c.b) > 0.62 ? "#111111" : "#ffffff"; }
    readonly property color onAccent: onColor(accent)
    // solid (the tail overlaps the bubble: a see-through colour would show the seam)
    readonly property color received: Qt.tint(Theme.frame, Qt.alpha(Theme.text, 0.12))
    readonly property color failedFill: Qt.tint(Theme.frame, Qt.alpha(accent, 0.55))

    readonly property var shownThreads: MJ.search(Messages.threads, Messages.history, query)
    readonly property var shownContacts: MJ.sections(PhoneData.contacts, query)
    function contactFor(number: string): var {
        const k = MJ.key(number);
        return PhoneData.contacts.find(c => c.numbers.some(n => MJ.key(n) === k)) ?? null;
    }
    function rich(s: string): string {
        const esc = String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
        return esc.replace(/(https?:\/\/[^\s<]+)/g, '<a href="$1">$1</a>').replace(/\n/g, "<br>");
    }
    function openChat(number: string, name: string): void {
        tab = "messages";
        query = "";
        Messages.pick(number, name);
        composer.focusIt();
    }
    function call(number: string): void { if (number) Calls.dial(number); }
    readonly property bool canCall: Calls.gateways.length > 0

    Component.onCompleted: {
        if (!Messages.current && !Messages.composing && Messages.threads.length) Messages.pick(Messages.threads[0].number, "");
        if (Messages.composing) toField.forceActiveFocus(); else composer.focusIt();
    }

    // ── pieces ──
    // a person: their initials on Apple's grey, or a silhouette for a number
    component Avatar: Rectangle {
        id: av
        property string name: ""
        property real size: 40
        readonly property string letters: MJ.initials(name)
        width: size; height: size; radius: size / 2
        gradient: Gradient {
            GradientStop { position: 0; color: "#a5abb9" }
            GradientStop { position: 1; color: "#858994" }
        }
        Text {
            visible: av.letters !== ""
            anchors.centerIn: parent
            text: av.letters
            font.family: Theme.font; font.pixelSize: Math.round(av.size * 0.4); font.weight: Font.Medium
            font.letterSpacing: Theme.track(Math.round(av.size * 0.4))
            color: "#ffffff"
        }
        Icon { visible: av.letters === ""; anchors.centerIn: parent; anchors.verticalCenterOffset: av.size * 0.06; name: "person"; fill: 1; size: av.size * 0.66; color: "#ffffff" }
    }
    // a round icon button; it gives on the press
    component Round: Rectangle {
        id: rb
        property string glyph: ""
        property color tint: Theme.text
        property bool on: true
        property real glyphSize: 18
        signal hit()
        width: 32; height: 32; radius: width / 2
        color: Qt.alpha(Theme.text, !on ? 0 : rma.pressed ? 0.14 : rma.containsMouse ? 0.08 : 0)
        opacity: on ? 1 : 0.35
        scale: rma.pressed ? 0.94 : 1
        Behavior on scale { PressAnimation {} }
        Icon { anchors.centerIn: parent; name: rb.glyph; size: rb.glyphSize; color: rb.tint }
        MouseArea { id: rma; anchors.fill: parent; enabled: rb.on; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: rb.hit() }
    }
    // a contact card's action: an icon over a word (message, call)
    component Tile: Rectangle {
        id: tl
        property string glyph: ""
        property string word: ""
        property bool on: true
        signal hit()
        width: 76; height: 56; radius: 12
        color: Qt.alpha(Theme.text, tma.pressed ? 0.13 : tma.containsMouse ? 0.1 : 0.07)
        opacity: on ? 1 : 0.4
        scale: tma.pressed ? 0.96 : 1
        Behavior on scale { PressAnimation {} }
        Column {
            anchors.centerIn: parent
            spacing: 3
            Icon { anchors.horizontalCenter: parent.horizontalCenter; name: tl.glyph; fill: 1; size: 20; color: win.accent }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: tl.word; font.family: Theme.font; font.pixelSize: Theme.caption; font.letterSpacing: Theme.track(Theme.caption); color: win.accent }
        }
        MouseArea { id: tma; anchors.fill: parent; enabled: tl.on; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: tl.hit() }
    }
    component Line: Text {
        font.family: Theme.font; font.pixelSize: Theme.body; font.letterSpacing: Theme.track(Theme.body)
        color: Theme.text
        elide: Text.ElideRight
    }

    // ── keys ──
    Shortcut { sequence: "Ctrl+N"; onActivated: { Messages.tab = "messages"; Messages.compose(); toField.text = ""; toField.forceActiveFocus(); } }
    Shortcut { sequence: "Ctrl+F"; onActivated: search.forceActiveFocus() }
    Shortcut { sequence: "Ctrl+1"; onActivated: Messages.tab = "messages" }
    Shortcut { sequence: "Ctrl+2"; onActivated: Messages.tab = "contacts" }
    Shortcut { sequence: "Ctrl+W"; onActivated: Messages.open = false }
    Shortcut { sequence: "Alt+Down"; onActivated: win.stepThread(1) }
    Shortcut { sequence: "Alt+Up"; onActivated: win.stepThread(-1) }
    function stepThread(d: int): void {
        const list = shownThreads;
        if (!list.length) return;
        const i = list.findIndex(t => t.key === Messages.current);
        const t = list[Math.max(0, Math.min(list.length - 1, i < 0 ? 0 : i + d))];
        openChat(t.number, "");
    }
    function goBack(): void {
        if (query) { query = ""; return; }
        if (Messages.composing) { Messages.composing = false; if (Messages.threads.length) Messages.pick(Messages.threads[0].number, ""); return; }
        Messages.open = false;
    }

    // ── the sidebar ──
    Rectangle {
        id: side
        width: 320
        height: parent.height
        color: Qt.alpha(Theme.text, 0.03)

        Text {
            x: 20; y: 18
            text: Messages.tab === "contacts" ? "Contacts" : "Messages"
            font.family: Theme.font; font.pixelSize: Theme.heading; font.weight: Font.Bold
            font.letterSpacing: Theme.track(Theme.heading)
            color: Theme.text
        }
        Round {
            x: parent.width - width - 14; y: 18
            glyph: "edit_square"; glyphSize: 20; tint: win.accent
            onHit: { Messages.tab = "messages"; Messages.compose(); toField.text = ""; toField.forceActiveFocus(); }
        }

        // Messages | Contacts: the knob slides to the one picked
        Rectangle {
            id: seg
            x: 16; y: 60
            width: parent.width - 32; height: 30; radius: 9
            color: Qt.alpha(Theme.text, 0.07)
            Rectangle {
                id: knob
                y: 2; height: parent.height - 4
                width: parent.width / 2 - 2
                x: Messages.tab === "messages" ? 2 : parent.width / 2
                radius: 7
                color: Qt.alpha(Theme.text, 0.16)
                Behavior on x { NumberAnimation { duration: Motion.quick; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.inOut } }
            }
            Repeater {
                model: [{ id: "messages", t: "Messages" }, { id: "contacts", t: "Contacts" }]
                Item {
                    id: sg
                    required property var modelData
                    required property int index
                    x: index * seg.width / 2; width: seg.width / 2; height: seg.height
                    Text {
                        anchors.centerIn: parent
                        text: sg.modelData.t + (sg.modelData.id === "messages" && Messages.unread ? "  " + Messages.unread : "")
                        font.family: Theme.font; font.pixelSize: Theme.small; font.weight: Messages.tab === sg.modelData.id ? Font.DemiBold : Font.Normal
                        font.letterSpacing: Theme.track(Theme.small)
                        color: Messages.tab === sg.modelData.id ? Theme.text : Theme.subtext
                    }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { Messages.tab = sg.modelData.id; win.query = ""; } }
                }
            }
        }

        // search
        Rectangle {
            id: searchBox
            x: 16; y: seg.y + seg.height + 10
            width: parent.width - 32; height: 34; radius: 10
            color: Qt.alpha(Theme.text, search.activeFocus ? 0.1 : 0.07)
            Icon { x: 9; anchors.verticalCenter: parent.verticalCenter; name: "search"; size: 17; color: Theme.subtext }
            TextInput {
                TextMenu {}
                id: search
                x: 32; width: parent.width - 32 - 30
                anchors.verticalCenter: parent.verticalCenter
                font.family: Theme.font; font.pixelSize: Theme.body
                color: Theme.text
                selectionColor: Qt.alpha(win.accent, 0.4)
                clip: true
                text: win.query
                onTextEdited: win.query = text
                Keys.onEscapePressed: win.goBack()
                onAccepted: {
                    if (Messages.tab === "contacts" && win.shownContacts.length) Messages.card = win.shownContacts[0].c;
                    else if (win.shownThreads.length) win.openChat(win.shownThreads[0].number, "");
                }
                Label { visible: !search.text; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: Theme.body; text: "Search" }
            }
            Round {
                visible: win.query !== ""
                anchors.right: parent.right; anchors.rightMargin: 4; anchors.verticalCenter: parent.verticalCenter
                width: 26; height: 26; glyph: "cancel"; glyphSize: 16; tint: Theme.subtext
                onHit: win.query = ""
            }
        }

        // two lists (one swapping its rows would keep the other's row heights)
        component SideList: ListView {
            id: sl
            y: searchBox.y + searchBox.height + 8
            width: side.width
            height: side.height - y - note.height - 12
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            keyNavigationEnabled: false
            EdgeFade { target: sl; color: Qt.tint(Theme.frame, Qt.alpha(Theme.text, 0.03)) }
        }
        SideList {
            visible: Messages.tab === "messages"
            model: win.shownThreads
            delegate: threadRow
        }
        SideList {
            visible: Messages.tab === "contacts"
            model: win.shownContacts
            delegate: contactRow
        }
        Text {
            visible: (Messages.tab === "contacts" ? win.shownContacts : win.shownThreads).length === 0
            anchors.horizontalCenter: parent.horizontalCenter
            y: searchBox.y + searchBox.height + 48
            width: parent.width - 60
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: win.query ? "No results for “" + win.query + "”"
                : Messages.tab === "contacts" ? (PhoneData.contactsError === "denied" ? "Your iPhone isn't sharing contacts. On the phone: Settings → Bluetooth → ⓘ → Sync Contacts" : "No contacts yet")
                : "No messages yet"
            font.family: Theme.font; font.pixelSize: Theme.small; color: Theme.subtext
        }

        // the phone: why there's nothing, or when it last synced
        Item {
            id: note
            visible: true
            x: 16; width: parent.width - 32; height: 28
            anchors.bottom: parent.bottom; anchors.bottomMargin: 10
            Text {
                anchors.left: parent.left; anchors.right: syncBtn.left; anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                elide: Text.ElideRight
                text: Messages.problem ? Messages.problem.split(". ")[0]
                    : PhoneData.busy ? "Syncing with " + (PhoneBt.phone?.name ?? "your phone") + "…"
                    : PhoneData.synced ? "Synced " + Messages.clock(PhoneData.synced / 1000) + " · " + (PhoneBt.phone?.name ?? "") : (PhoneBt.phone?.name ?? "")
                font.family: Theme.font; font.pixelSize: Theme.caption; font.letterSpacing: Theme.track(Theme.caption)
                color: Messages.problem ? Theme.tone("warning") : Theme.subtext
            }
            Round {
                id: syncBtn
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                width: 26; height: 26; glyph: "sync"; glyphSize: 16; tint: Theme.subtext
                on: PhoneData.address !== "" && !PhoneData.busy
                onHit: PhoneData.sync()
            }
        }
    }

    // a conversation in the list
    Component {
        id: threadRow
        Item {
            id: tr
            required property var modelData
            readonly property var t: modelData
            readonly property bool sel: !Messages.composing && Messages.current === t.key
            width: ListView.view.width
            height: 72
            Rectangle {
                anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8
                radius: 12
                color: tr.sel ? win.accent : Qt.alpha(Theme.text, tma2.containsMouse ? 0.05 : 0)
            }
            Rectangle {
                visible: tr.t.unread > 0 && !tr.sel
                x: 14; anchors.verticalCenter: parent.verticalCenter
                width: 9; height: 9; radius: 4.5
                color: win.accent
            }
            Avatar { x: 28; anchors.verticalCenter: parent.verticalCenter; size: 44; name: tr.t.name === tr.t.number ? "" : tr.t.name }
            Line {
                id: nm
                x: 84; y: 13
                width: parent.width - x - tm.width - 26
                text: tr.t.name
                font.pixelSize: Theme.title; font.weight: tr.t.unread ? Font.DemiBold : Font.Medium
                font.letterSpacing: Theme.track(Theme.title)
                color: tr.sel ? win.onAccent : Theme.text
            }
            Text {
                id: tm
                anchors.right: parent.right; anchors.rightMargin: 22
                anchors.baseline: nm.baseline
                text: MJ.listTime(tr.t.time, win.now, Messages.clock)
                font.family: Theme.font; font.pixelSize: Theme.caption; font.letterSpacing: Theme.track(Theme.caption)
                color: tr.sel ? Qt.alpha(win.onAccent, 0.8) : tr.t.unread ? win.accent : Theme.subtext
            }
            Text {
                x: 84; y: nm.y + nm.height + 2
                width: parent.width - x - 22
                text: tr.t.last?.state === "failed" ? "Not Delivered" : (tr.t.last?.text ?? "").replace(/\s+/g, " ")
                maximumLineCount: 2
                wrapMode: Text.Wrap
                elide: Text.ElideRight
                lineHeight: 0.95
                font.family: Theme.font; font.pixelSize: Theme.small; font.letterSpacing: Theme.track(Theme.small)
                color: tr.sel ? Qt.alpha(win.onAccent, 0.8) : tr.t.last?.state === "failed" ? Theme.tone("error") : Theme.subtext
            }
            MouseArea {
                id: tma2
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onPressed: e => {
                    if (e.button === Qt.RightButton) Menus.open(tr, e.x, e.y, [
                        { t: "Call", g: "call", enabled: win.canCall, act: () => win.call(tr.t.number) },
                        { t: "Copy number", g: "content_copy", act: () => { Quickshell.clipboardText = tr.t.number; } },
                        { sep: true },
                        { t: "Remove from this computer", g: "delete", act: () => { Messages.history = Messages.history.filter(m => MJ.key(m.number) !== tr.t.key); Messages.save(); } }
                    ]);
                    else win.openChat(tr.t.number, "");
                }
            }
        }
    }

    // a contact in the list, under its letter
    Component {
        id: contactRow
        Item {
            id: cr
            required property var modelData
            required property int index
            readonly property bool newLetter: index === 0 || win.shownContacts[index - 1]?.letter !== modelData.letter
            readonly property bool sel: !!Messages.card && Messages.card.name === modelData.c.name && Messages.card.numbers.join() === modelData.c.numbers.join()
            width: ListView.view.width
            height: 44 + (newLetter ? 28 : 0)
            Text {
                visible: cr.newLetter
                x: 22; y: 8
                text: cr.modelData.letter
                font.family: Theme.font; font.pixelSize: Theme.small; font.weight: Font.DemiBold
                color: Theme.subtext
            }
            Rectangle {
                y: cr.newLetter ? 28 : 0
                x: 8; width: parent.width - 16; height: 44
                radius: 10
                color: cr.sel ? win.accent : Qt.alpha(Theme.text, cma.containsMouse ? 0.05 : 0)
                Avatar { x: 12; anchors.verticalCenter: parent.verticalCenter; size: 30; name: cr.modelData.c.name }
                Line {
                    x: 54; anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - x - 12
                    text: cr.modelData.c.name
                    color: cr.sel ? win.onAccent : Theme.text
                }
                MouseArea {
                    id: cma
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Messages.card = cr.modelData.c
                    onDoubleClicked: win.openChat(cr.modelData.c.numbers[0] ?? "", cr.modelData.c.name)
                }
            }
        }
    }

    // ── the right side ──
    Item {
        id: main
        x: side.width
        width: parent.width - side.width
        height: parent.height

        // nothing picked
        Column {
            visible: (Messages.tab === "messages" && !Messages.current && !Messages.composing) || (Messages.tab === "contacts" && !Messages.card)
            anchors.centerIn: parent
            width: Math.min(360, parent.width - 80)
            spacing: 10
            Icon { anchors.horizontalCenter: parent.horizontalCenter; name: Messages.tab === "contacts" ? "contacts" : "forum"; size: 44; color: Qt.alpha(Theme.text, 0.25) }
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: Messages.tab === "contacts" ? PhoneData.contacts.length + " contacts" : Messages.problem || "Pick a conversation, or start one with Ctrl+N"
                font.family: Theme.font; font.pixelSize: Theme.body; color: Theme.subtext
            }
        }

        // ── a conversation ──
        Item {
            id: convo
            anchors.fill: parent
            visible: Messages.tab === "messages" && Messages.current !== "" && !Messages.composing

            ListView {
                id: chat
                anchors.fill: parent
                topMargin: head.height + 6
                bottomMargin: composerBox.height + 22 + (sendNote.visible ? sendNote.height : 0)
                verticalLayoutDirection: ListView.BottomToTop
                boundsBehavior: Flickable.StopAtBounds
                clip: true
                // newest first, drawn from the bottom up
                model: Messages.bubbles.slice().reverse()
                delegate: bubble
                // switching conversation: the content fades in rather than jumping
                NumberAnimation { id: fadeIn; target: chat; property: "opacity"; from: 0.0; to: 1; duration: Motion.fade(160); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.out }
                Connections { target: Messages; function onCurrentChanged() { fadeIn.restart(); } }
            }

            // who: over the bubbles, which fade under it
            Rectangle {
                id: head
                width: parent.width; height: 64
                color: Qt.alpha(Theme.frame, 0.92)
                Rectangle {
                    anchors.top: parent.bottom
                    width: parent.width; height: 14
                    gradient: Gradient {
                        GradientStop { position: 0; color: Qt.alpha(Theme.frame, 0.92) }
                        GradientStop { position: 1; color: Qt.alpha(Theme.frame, 0) }
                    }
                }
                Avatar { id: headAv; x: 20; anchors.verticalCenter: parent.verticalCenter; size: 36; name: Messages.title === Messages.number ? "" : Messages.title }
                Column {
                    anchors.left: headAv.right; anchors.leftMargin: 12
                    anchors.right: headBtns.left; anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    Line { width: parent.width; text: Messages.title; font.pixelSize: Theme.title; font.weight: Font.DemiBold; font.letterSpacing: Theme.track(Theme.title) }
                    Text {
                        visible: Messages.title !== Messages.number
                        width: parent.width
                        elide: Text.ElideRight
                        text: Messages.number
                        font.family: Theme.font; font.pixelSize: Theme.caption; font.letterSpacing: Theme.track(Theme.caption); color: Theme.subtext
                    }
                }
                Row {
                    id: headBtns
                    anchors.right: parent.right; anchors.rightMargin: 14
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 4
                    Round { glyph: "call"; tint: win.accent; on: win.canCall; onHit: win.call(Messages.number) }
                    Round {
                        glyph: "info"; tint: win.accent
                        on: win.contactFor(Messages.number) !== null
                        onHit: { Messages.card = win.contactFor(Messages.number); Messages.tab = "contacts"; }
                    }
                }
            }

            // what you write
            Text {
                id: sendNote
                visible: !Messages.canSend || Messages.problem !== ""
                anchors.bottom: composerBox.top; anchors.bottomMargin: 6
                x: 20; width: parent.width - 40
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: Messages.problem
                font.family: Theme.font; font.pixelSize: Theme.caption; color: Theme.subtext
            }
            Rectangle {
                id: composerBox
                anchors.bottom: parent.bottom; anchors.bottomMargin: 14
                x: 18; width: parent.width - 36
                height: Math.min(140, Math.max(36, composer.contentHeight + 16))
                radius: 18
                color: Qt.alpha(Theme.text, 0.04)
                border.width: 1
                border.color: Qt.alpha(Theme.text, composer.activeFocus ? 0.22 : 0.14)
                Flickable {
                    id: cf
                    x: 14; y: 8
                    width: parent.width - 14 - 40; height: parent.height - 16
                    contentHeight: composer.contentHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    TextEdit {
                        id: composer
                        TextMenu {}
                        width: cf.width
                        wrapMode: TextEdit.Wrap
                        font.family: Theme.font; font.pixelSize: Theme.body; font.letterSpacing: Theme.track(Theme.body)
                        color: Theme.text
                        selectionColor: Qt.alpha(win.accent, 0.4)
                        selectByMouse: true
                        function focusIt(): void { forceActiveFocus(); }
                        function sendIt(): void {
                            if (!text.trim() || !Messages.canSend) return;
                            Messages.send(text);
                            text = "";
                        }
                        onCursorRectangleChanged: if (cursorRectangle.y + cursorRectangle.height > cf.contentY + cf.height) cf.contentY = cursorRectangle.y + cursorRectangle.height - cf.height
                        Keys.onPressed: e => {
                            if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && !(e.modifiers & Qt.ShiftModifier)) { sendIt(); e.accepted = true; }
                            else if (e.key === Qt.Key_Escape) { win.goBack(); e.accepted = true; }
                        }
                        Label {
                            visible: !composer.text && !composer.preeditText
                            font.pixelSize: Theme.body
                            text: "Text Message"
                        }
                    }
                }
                // send: comes up once there's something to send
                Rectangle {
                    id: sendBtn
                    readonly property bool ready: composer.text.trim() !== ""
                    anchors.right: parent.right; anchors.rightMargin: 4
                    anchors.bottom: parent.bottom; anchors.bottomMargin: 4
                    width: 28; height: 28; radius: 14
                    color: win.accent
                    opacity: ready ? (Messages.canSend ? 1 : 0.4) : 0
                    scale: !ready ? 0.9 : sma.pressed ? 0.92 : 1
                    visible: opacity > 0
                    Behavior on opacity { NumberAnimation { duration: Motion.fade(160); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.out } }
                    Behavior on scale { NumberAnimation { duration: Motion.ms(160); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.out } }
                    Icon { anchors.centerIn: parent; name: "arrow_upward"; size: 18; color: win.onAccent }
                    MouseArea { id: sma; anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: composer.sendIt() }
                }
            }
        }

        // ── New Message: who to ──
        Item {
            id: newMsg
            anchors.fill: parent
            visible: Messages.tab === "messages" && Messages.composing
            readonly property string typed: toField.text.trim()
            readonly property var hits: typed ? MJ.sections(PhoneData.contacts, typed).slice(0, 40).map(x => x.c) : MJ.sections(PhoneData.contacts, "").slice(0, 40).map(x => x.c)
            readonly property bool isNumber: /^[\d\s+()\-.]{3,}$/.test(typed) && typed.replace(/\D/g, "").length >= 3
            Text {
                x: 24; y: 22
                text: "New Message"
                font.family: Theme.font; font.pixelSize: Theme.title; font.weight: Font.DemiBold; color: Theme.text
            }
            Rectangle {
                id: toRow
                x: 18; y: 56; width: parent.width - 36; height: 40; radius: 12
                color: Qt.alpha(Theme.text, 0.06)
                Text { id: toLbl; x: 14; anchors.verticalCenter: parent.verticalCenter; text: "To:"; font.family: Theme.font; font.pixelSize: Theme.body; color: Theme.subtext }
                TextInput {
                    TextMenu {}
                    id: toField
                    anchors.left: toLbl.right; anchors.leftMargin: 8; anchors.right: parent.right; anchors.rightMargin: 14
                    anchors.verticalCenter: parent.verticalCenter
                    font.family: Theme.font; font.pixelSize: Theme.body
                    color: Theme.text
                    selectionColor: Qt.alpha(win.accent, 0.4)
                    clip: true
                    Keys.onEscapePressed: win.goBack()
                    onAccepted: {
                        if (newMsg.isNumber) win.openChat(newMsg.typed, "");
                        else if (newMsg.hits.length && newMsg.hits[0].numbers.length) win.openChat(newMsg.hits[0].numbers[0], newMsg.hits[0].name);
                    }
                    Label { visible: !toField.text; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: Theme.body; text: "A name or a number" }
                }
            }
            ListView {
                id: picks
                y: toRow.y + toRow.height + 10
                width: parent.width; height: parent.height - y
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                header: Item {
                    width: picks.width; height: newMsg.isNumber ? 52 : 0
                    visible: newMsg.isNumber
                    Rectangle {
                        x: 18; width: parent.width - 36; height: 46; radius: 12
                        color: Qt.alpha(Theme.text, nma.containsMouse ? 0.06 : 0)
                        Avatar { x: 10; anchors.verticalCenter: parent.verticalCenter; size: 30; name: "" }
                        Line { x: 52; anchors.verticalCenter: parent.verticalCenter; text: "Text " + newMsg.typed; color: win.accent }
                        MouseArea { id: nma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: win.openChat(newMsg.typed, "") }
                    }
                }
                // each contact's numbers, one row each
                model: newMsg.hits.reduce((out, c) => out.concat(c.numbers.map(n => ({ c: c, n: n }))), [])
                delegate: Item {
                    id: pk
                    required property var modelData
                    width: picks.width; height: 52
                    Rectangle {
                        x: 18; width: parent.width - 36; height: 48; radius: 12
                        color: Qt.alpha(Theme.text, pma.containsMouse ? 0.06 : 0)
                        Avatar { x: 10; anchors.verticalCenter: parent.verticalCenter; size: 32; name: pk.modelData.c.name }
                        Column {
                            x: 54; anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - x - 12
                            Line { width: parent.width; text: pk.modelData.c.name }
                            Text { text: pk.modelData.n; font.family: Theme.font; font.pixelSize: Theme.caption; color: Theme.subtext }
                        }
                        MouseArea { id: pma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: win.openChat(pk.modelData.n, pk.modelData.c.name) }
                    }
                }
            }
        }

        // ── a contact's card ──
        Flickable {
            id: card
            anchors.fill: parent
            visible: Messages.tab === "contacts" && Messages.card !== null
            contentHeight: cardCol.height + 60
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            readonly property var c: Messages.card
            readonly property string first: c?.numbers?.[0] ?? ""
            // a new card fades in (the old one would otherwise swap at once)
            onCChanged: cardFade.restart()
            NumberAnimation { id: cardFade; target: cardCol; property: "opacity"; from: 0.0; to: 1; duration: Motion.fade(160); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.out }
            Column {
                id: cardCol
                y: 48
                width: Math.min(460, card.width - 60)
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 14
                Avatar { anchors.horizontalCenter: parent.horizontalCenter; size: 96; name: card.c?.name ?? "" }
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    text: card.c?.name ?? ""
                    font.family: Theme.font; font.pixelSize: Theme.display; font.weight: Font.DemiBold
                    font.letterSpacing: Theme.track(Theme.display)
                    lineHeight: 1.05
                    color: Theme.text
                }
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 10
                    Tile { glyph: "chat_bubble"; word: "message"; on: card.first !== ""; onHit: win.openChat(card.first, card.c.name) }
                    Tile { glyph: "call"; word: "call"; on: card.first !== "" && win.canCall; onHit: win.call(card.first) }
                    Tile { glyph: "content_copy"; word: "copy"; on: card.first !== ""; onHit: Quickshell.clipboardText = card.first }
                }
                Item { width: 1; height: 4 }
                // every number
                Rectangle {
                    width: parent.width
                    height: nums.height
                    radius: 14
                    color: Qt.alpha(Theme.text, 0.05)
                    Column {
                        id: nums
                        width: parent.width
                        Repeater {
                            model: card.c?.numbers ?? []
                            Item {
                                id: nr
                                required property string modelData
                                required property int index
                                width: nums.width; height: 58
                                Rectangle {
                                    visible: nr.index > 0
                                    x: 16; width: parent.width - 16; height: 1
                                    color: Qt.alpha(Theme.text, 0.07)
                                }
                                Column {
                                    x: 16; anchors.verticalCenter: parent.verticalCenter
                                    Text { text: (card.c?.numbers.length ?? 0) > 1 ? "phone " + (nr.index + 1) : "phone"; font.family: Theme.font; font.pixelSize: Theme.caption; color: Theme.subtext }
                                    Text { text: nr.modelData; font.family: Theme.font; font.pixelSize: Theme.title; color: win.accent }
                                }
                                Row {
                                    anchors.right: parent.right; anchors.rightMargin: 10
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 2
                                    Round { glyph: "chat_bubble"; tint: win.accent; onHit: win.openChat(nr.modelData, card.c.name) }
                                    Round { glyph: "call"; tint: win.accent; on: win.canCall; onHit: win.call(nr.modelData) }
                                    Round { glyph: "content_copy"; tint: Theme.subtext; onHit: Quickshell.clipboardText = nr.modelData }
                                }
                            }
                        }
                    }
                }
                // the last few texts with them
                Text {
                    readonly property var t: Messages.threads.find(x => card.c && card.c.numbers.some(n => MJ.key(n) === x.key)) ?? null
                    visible: !!t
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: t ? "Last message " + MJ.listTime(t.time, win.now, Messages.clock).toLowerCase().replace(/^(\d)/, "at $1") : ""
                    font.family: Theme.font; font.pixelSize: Theme.caption; color: Theme.subtext
                }
            }
        }
    }

    // ── a bubble ──
    Component {
        id: bubble
        Item {
            id: bb
            required property var modelData
            readonly property var m: modelData.m
            readonly property bool mine: modelData.mine
            readonly property bool emoji: MJ.bigEmoji(m.text)
            readonly property bool failed: m.state === "failed"
            readonly property real maxW: Math.min(520, chat.width * 0.66)
            width: chat.width
            height: (modelData.first ? 8 : 2) + stamp.height + body.height + (status.visible ? status.height + 2 : 0)

            // arriving: from your box (yours) or the bottom of their side (theirs)
            property real enter: 1
            Component.onCompleted: {
                if (Messages.fresh[m.uid]) {
                    delete Messages.fresh[m.uid];
                    enter = 0;
                    rise.start();
                }
            }
            NumberAnimation { id: rise; target: bb; property: "enter"; to: 1; duration: Motion.moves ? Motion.panel : Motion.fade(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.out }

            Text {
                id: stamp
                y: bb.modelData.first ? 8 : 2
                width: parent.width
                height: bb.modelData.stamp ? implicitHeight + 14 : 0
                visible: bb.modelData.stamp !== ""
                topPadding: 4
                horizontalAlignment: Text.AlignHCenter
                textFormat: Text.StyledText
                text: { const s = bb.modelData.stamp; const i = s.lastIndexOf(" "); return "<b>" + s.slice(0, i) + "</b> " + s.slice(i + 1); }
                font.family: Theme.font; font.pixelSize: Theme.caption; font.letterSpacing: Theme.track(Theme.caption)
                color: Theme.subtext
            }

            Item {
                id: body
                y: stamp.y + stamp.height
                x: bb.mine ? bb.width - width - 20 : 20
                width: bb.emoji ? big.implicitWidth : Math.min(bb.maxW, words.implicitWidth + 26)
                height: bb.emoji ? big.implicitHeight : words.height + 14
                opacity: bb.enter * (bb.m.state === "sending" ? 0.7 : 1)
                Behavior on opacity { enabled: bb.enter >= 1; NumberAnimation { duration: Motion.fade(200) } }
                transform: [
                    Scale {
                        origin.x: bb.mine ? body.width : 0; origin.y: body.height
                        xScale: Motion.moves ? 0.96 + 0.04 * bb.enter : 1
                        yScale: xScale
                    },
                    Translate { y: Motion.moves ? (1 - bb.enter) * 16 : 0 }
                ]

                // the tail, on the last of a run: Apple's curl at the bottom corner
                Shape {
                    visible: bb.modelData.last && !bb.emoji
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    transform: Scale { origin.x: body.width / 2; xScale: bb.mine ? 1 : -1 }
                    ShapePath {
                        id: tailPath
                        readonly property real w: body.width
                        readonly property real h: body.height
                        strokeWidth: -1
                        fillColor: bb.mine ? (bb.failed ? win.failedFill : win.accent) : win.received
                        PathSvg {
                            path: { const w = tailPath.w, h = tailPath.h;
                                return "M " + (w - 4) + " " + (h - 15) + " C " + (w - 3) + " " + (h - 5) + " " + (w + 1) + " " + (h - 1.5) + " " + (w + 5) + " " + h
                                    + " C " + (w - 1) + " " + (h + 0.6) + " " + (w - 6) + " " + (h - 0.8) + " " + (w - 11) + " " + (h - 3)
                                    + " L " + (w - 14) + " " + (h - 15) + " Z"; }
                        }
                    }
                }
                Rectangle {
                    visible: !bb.emoji
                    anchors.fill: parent
                    radius: 18
                    color: bb.mine ? (bb.failed ? win.failedFill : win.accent) : win.received
                }
                Text {
                    id: words
                    visible: !bb.emoji
                    x: 13; y: 7
                    width: Math.min(implicitWidth, bb.maxW - 26)
                    wrapMode: Text.Wrap
                    textFormat: Text.StyledText
                    text: win.rich(bb.m.text)
                    linkColor: color
                    onLinkActivated: url => Paths.openUrl(url)
                    font.family: Theme.font; font.pixelSize: Theme.body + 1; font.letterSpacing: Theme.track(Theme.body + 1)
                    lineHeight: 1.08
                    color: bb.mine ? win.onAccent : Theme.text
                    HoverHandler { cursorShape: words.hoveredLink ? Qt.PointingHandCursor : Qt.ArrowCursor }
                }
                Text {
                    id: big
                    visible: bb.emoji
                    text: bb.m.text
                    font.pixelSize: 44
                }
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.RightButton
                    onPressed: e => Menus.open(body, e.x, e.y, [
                        { t: "Copy", g: "content_copy", act: () => { Quickshell.clipboardText = bb.m.text; } },
                        { t: "Try again", g: "refresh", enabled: bb.failed, act: () => Messages.retry(bb.m.uid) },
                        { sep: true },
                        { t: "Remove from this computer", g: "delete", act: () => Messages.remove(bb.m.uid) }
                    ])
                }
                // not delivered: tap to send again
                Round {
                    visible: bb.failed
                    anchors.right: parent.left; anchors.rightMargin: 4
                    anchors.verticalCenter: parent.verticalCenter
                    width: 26; height: 26
                    glyph: "error"; glyphSize: 20; tint: Theme.tone("error")
                    onHit: Messages.retry(bb.m.uid)
                }
            }

            Text {
                id: status
                visible: bb.modelData.status !== ""
                anchors.top: body.bottom; anchors.topMargin: 3
                anchors.right: parent.right; anchors.rightMargin: 22
                text: bb.failed && bb.m.detail ? bb.modelData.status + " · " + bb.m.detail : bb.modelData.status
                font.family: Theme.font; font.pixelSize: Theme.caption; font.weight: Font.Medium; font.letterSpacing: Theme.track(Theme.caption)
                color: bb.failed ? Theme.tone("error") : Theme.subtext
                opacity: bb.enter
            }
        }
    }
}
