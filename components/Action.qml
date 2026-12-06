import QtQuick
import qs.config

// a small round-cornered button with words
Rectangle {
    id: act
    property string text: ""
    property string glyph: ""
    property bool accent: false
    signal hit()
    readonly property bool focusStop: true   // a stop for the dashboard's keyboard ring
    function focusPress(): void { act.hit(); }
    width: actRow.implicitWidth + 22
    height: 28
    radius: 14
    color: accent ? Theme.tone("action") : Qt.alpha(Theme.text, aMa.pressed ? 0.16 : aMa.containsMouse ? 0.11 : 0.06)
    scale: aMa.pressed ? 0.94 : 1
    Behavior on scale { PressAnimation {} }
    Row {
        id: actRow
        anchors.centerIn: parent
        spacing: 5
        Icon { visible: act.glyph !== ""; anchors.verticalCenter: parent.verticalCenter; name: act.glyph; size: 15; color: act.accent ? Theme.frame : Theme.text }
        Text {
            visible: act.text !== ""   // icon-only: just the glyph, square-ish
            anchors.verticalCenter: parent.verticalCenter
            font.family: Theme.font; font.pixelSize: Theme.caption; font.letterSpacing: Theme.track(Theme.caption); font.weight: Font.Medium
            color: act.accent ? Theme.frame : Theme.text
            text: act.text
        }
    }
    MouseArea { id: aMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: act.hit() }
}
