#!/usr/bin/env python3
"""Makes bead's sounds: python3 data/sounds/make.py (writes the .wav files
beside it): the USB tones, the focus session's end-of-block chimes and the
chime at login. Calm on purpose: two low, round notes a fifth apart (G4 and D5),
rising when a device connects and falling when it leaves. Each note is a sine
with a faint octave below for body and almost no brightness above, a soft
25 ms attack and a long, slow ring-out, peaking around -14 dBFS so it sits
well under music. Standard library only."""
import math
import os
import struct
import wave

RATE = 48000
G4, D5 = 392.00, 587.33


def note(freq, start, amp, buf, attack=0.025, tau=0.32):
    for i in range(int(start * RATE), len(buf)):
        t = i / RATE - start
        # a sine-shaped swell in, then an exponential ring-out
        env = math.sin(0.5 * math.pi * t / attack) ** 2 if t < attack else math.exp(-(t - attack) / tau)
        w = 2 * math.pi * freq * t
        # the octave below fades faster than the note itself: body at the start, pure after
        buf[i] += amp * env * (math.sin(w) + 0.18 * math.exp(-t / 0.12) * math.sin(0.5 * w) + 0.04 * math.sin(2 * w))


def write(name, notes):
    # long enough for every note to ring all the way down to silence (about -60 dB
    # below its peak, 7 decay times), so nothing is cut off while still audible
    end = max(start + (shape[0] if shape else 0.025) + 7 * (shape[1] if len(shape) > 1 else 0.32)
              for freq, start, amp, *shape in notes)
    buf = [0.0] * int(end * RATE)
    for freq, start, amp, *shape in notes:
        note(freq, start, amp, buf, *shape)
    n = int(0.6 * RATE)      # and a long, gentle fade over what little is left
    for k in range(n):
        buf[-n + k] *= 0.5 + 0.5 * math.cos(math.pi * k / n)
    scale = 0.2 / max(abs(x) for x in buf)   # ~ -14 dBFS
    with wave.open(os.path.join(os.path.dirname(os.path.abspath(__file__)), name), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", int(x * scale * 32767)) for x in buf))


# a focus block done: three notes up a G major chord, slower, a little longer to ring
write("focus-done.wav", [(G4, 0.0, 0.7), (493.88, 0.18, 0.75), (D5, 0.36, 0.9)])
# a break over: the same two notes as connecting, gently, to call you back
write("break-done.wav", [(D5, 0.0, 0.8), (G4, 0.2, 0.85)])
write("usb-in.wav", [(G4, 0.0, 0.75), (D5, 0.11, 0.9)])
write("usb-out.wav", [(D5, 0.0, 0.8), (G4, 0.11, 0.85)])
# logging in: a low G and D swell up slowly, then B, D and G rise over them and
# everything rings out together. Longer and softer than the rest: it's heard once a day
write("boot.wav", [(196.00, 0.0, 0.55, 0.35, 1.1), (293.66, 0.08, 0.45, 0.35, 1.0),
                   (493.88, 0.45, 0.5, 0.03, 0.7), (D5, 0.62, 0.55, 0.03, 0.75), (783.99, 0.80, 0.4, 0.03, 0.9)])
