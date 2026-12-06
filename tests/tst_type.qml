import QtQuick
import QtTest
import "../config/type.js" as Type

// Tracking by size (config/type.js, Theme.track).
TestCase {
    name: "Type"

    function test_tiny_text_opens_up() { verify(Type.track(10) > 0); }
    function test_body_text_is_left_alone() { verify(Math.abs(Type.track(13)) < 0.1); }
    function test_big_text_tightens() {
        verify(Type.track(22) < -0.3);
        verify(Type.track(28) < Type.track(22));
        verify(Type.track(64) < -1.2 && Type.track(64) > -1.6);
    }
    function test_nonsense_is_no_tracking() {
        compare(Type.track(0), 0);
        compare(Type.track(undefined), 0);
    }
}
