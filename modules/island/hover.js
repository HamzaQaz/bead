.pragma library
// Hovering the island a moment grows it (the media card while something
// plays, else the dashboard). Not always: tests/tst_hover.qml.
//
// s: { expanded, popup (a toast, question or level is showing: the pointer
//      is there to read or tap it), fullscreen, sinceClosed (ms),
//      live (the pointer is on a call's chip: it came to press its buttons) }
function opens(s) {
    return !s.expanded && !s.popup && !s.live && !s.fullscreen && s.sinceClosed > 600;
}
