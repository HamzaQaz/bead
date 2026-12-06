import QtQuick
import qs.config

Text {
    font.family: Theme.font
    font.pixelSize: Theme.small
    font.letterSpacing: Theme.track(Theme.small)   // callers that change the size set their own
    color: Theme.subtext
}
