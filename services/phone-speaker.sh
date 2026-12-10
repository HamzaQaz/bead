#!/bin/sh
# A phone as this computer's speaker (services/Calls.qml).
#   phone-speaker.sh ADDRESS on|off|ensure
# on: connect, then make sure its audio plays. PipeWire either plays a phone's
#   audio by itself (a stream, bluez_input.*) or only offers it as an input;
#   then a loopback carries it to the speakers.
# ensure: the same without connecting (the phone connected by itself).
# off: the loopback gone and the phone disconnected, so it plays on itself again.
# Prints: playing | looped | connected (no audio from it yet) | failed | off
a=$1
n=bluez_input.$(printf %s "$a" | tr : _)

unloop() {
    pactl list short modules | awk -v n="$n" '$2 == "module-loopback" && index($0, "source=" n) { print $1 }' |
        while read -r m; do pactl unload-module "$m"; done
}

case $2 in
off) unloop; bluetoothctl disconnect "$a" >/dev/null 2>&1; echo off; exit 0 ;;
on) bluetoothctl connect "$a" >/dev/null 2>&1 || { echo failed; exit 1; } ;;
ensure) ;;
*) echo "usage: phone-speaker.sh ADDRESS on|off|ensure" >&2; exit 2 ;;
esac

i=0
while [ $i -lt 24 ]; do
    if pactl -f json list sink-inputs 2>/dev/null | grep -q "\"node.name\":\"$n"; then echo playing; exit 0; fi
    src=$(pactl list short sources | awk -v n="$n" 'index($2, n) == 1 { print $2; exit }')
    if [ -n "$src" ]; then
        pactl list short modules | grep -q "source=$src" || pactl load-module module-loopback source="$src" latency_msec=60 >/dev/null
        echo looped; exit 0
    fi
    i=$((i + 1)); sleep 0.5
done
echo connected
