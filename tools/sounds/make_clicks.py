#!/usr/bin/env python3
"""Allaat's key-click sounds, synthesised from scratch (no recordings).

Deeper and softer than the iOS click, in the spirit of the Windows Phone
keyboard: a low thump, a short wooden "body" tone and a tiny attack,
all gone within ~45 ms. Letter keys, space/return (a little lower) and
delete (a little higher) differ slightly, as on phone keyboards.

    python3 tools/sounds/make_clicks.py   # writes KalaallisutEngine/Sources/KeyboardUI/Sounds/*.wav
"""
import math, os, random, struct, wave

RATE = 44100
OUT = os.path.join(os.path.dirname(__file__), "../../KalaallisutEngine/Sources/KeyboardUI/Sounds")

def click(thump_hz, body_hz, body_amp, attack_amp, thump_tau, body_tau, length=0.045, peak=0.55, lowpass=0.0):
    random.seed(1)
    n = int(RATE * length)
    out, lp = [], 0.0
    for i in range(n):
        t = i / RATE
        # the thump drops in pitch a little as it fades, like a key bottoming out
        f = thump_hz * (1 - 0.25 * min(t / 0.03, 1))
        thump = math.sin(2 * math.pi * f * t) * math.exp(-t / thump_tau)
        body = body_amp * math.sin(2 * math.pi * body_hz * t) * math.exp(-t / body_tau)
        noise = attack_amp * (random.random() * 2 - 1) * math.exp(-t / 0.0012)
        x = thump + body + noise
        if lowpass:                                  # one-pole low-pass: duller, softer
            lp += lowpass * (x - lp); x = lp
        fade_in = min(t / 0.0006, 1)                 # no click from the waveform's own edge
        fade_out = min((length - t) / 0.006, 1)
        out.append(x * fade_in * fade_out)
    m = max(abs(v) for v in out) or 1
    return [v / m * peak for v in out]

def write(name, samples):
    path = os.path.join(OUT, name)
    with wave.open(path, "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", int(max(-1, min(1, s)) * 32767)) for s in samples))
    print(path)

os.makedirs(OUT, exist_ok=True)
# Soft: the user's chosen click (2026-10-13). Keep these parameters as they
# are — a copy of the files is kept in design/sounds/soft-keep/. (A brighter
# "Deep" variant was tried and dropped.)
write("soft-key.wav",    click(150, 480, 0.30, 0.0, 0.012, 0.006, peak=0.38, lowpass=0.35))
write("soft-space.wav",  click(125, 420, 0.28, 0.0, 0.014, 0.007, peak=0.36, lowpass=0.35))
write("soft-delete.wav", click(175, 560, 0.30, 0.0, 0.011, 0.005, peak=0.36, lowpass=0.35))
