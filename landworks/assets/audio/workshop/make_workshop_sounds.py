"""Synthesise the machinery shed's service loop: workshop_loop.wav.

Standard library only (wave, math, random). 32 kHz mono 16-bit, 14 s,
seamless. What a busy service bay sounds like while a machine is being put
right: impact-wrench (rattle gun) bursts, hammer strikes on steel, a ratchet,
air-line hiss and the crackle of a welder. Fixed seed, so it rebuilds the
same file. Run from anywhere: it writes beside itself.
"""
import math
import os
import random
import struct
import wave

RATE = 32000
SECONDS = 14.0
N = int(RATE * SECONDS)
rng = random.Random(7100)
out = [0.0] * N


def add(at, samples):
    start = int(at * RATE)
    for i, v in enumerate(samples):
        out[(start + i) % N] += v  # wraps, so the loop is seamless


def ring(freqs, decay, length, gain):
    """A struck steel part: a few inharmonic partials dying away."""
    n = int(length * RATE)
    phases = [rng.random() * math.tau for _ in freqs]
    res = []
    for i in range(n):
        t = i / RATE
        env = math.exp(-t / decay)
        click = math.exp(-t / 0.002) * (rng.random() * 2 - 1) * 0.6
        v = sum(math.sin(math.tau * f * t + p) / (k + 1) for k, (f, p) in enumerate(zip(freqs, phases)))
        res.append(gain * (env * v * 0.5 + click))
    return res


def rattle_gun(length, gain):
    """Impact wrench: hammer blows at ~22 Hz over a motor whine."""
    n = int(length * RATE)
    res = []
    rate = rng.uniform(19.0, 25.0)
    whine = rng.uniform(380.0, 520.0)
    for i in range(n):
        t = i / RATE
        fade = min(1.0, t / 0.03, (length - t) / 0.05)
        beat = (t * rate) % 1.0
        hit = math.exp(-beat / 0.006) * (rng.random() * 2 - 1)
        clang = math.exp(-beat / 0.02) * math.sin(math.tau * 2310.0 * t) * 0.4
        motor = 0.12 * math.sin(math.tau * whine * t) + 0.05 * math.sin(math.tau * whine * 2.02 * t)
        res.append(gain * fade * (hit * 0.8 + clang + motor))
    return res


def ratchet(clicks, gain):
    res = []
    for c in range(clicks):
        for i in range(int(0.09 * RATE)):
            t = i / RATE
            res.append(gain * math.exp(-t / 0.004) * (rng.random() * 2 - 1) if t < 0.03 else 0.0)
    return res


def hiss(length, gain):
    n = int(length * RATE)
    res, y = [], 0.0
    for i in range(n):
        t = i / RATE
        env = min(1.0, t / 0.02) * math.exp(-t / (length * 0.5))
        x = rng.random() * 2 - 1
        y = x - 0.6 * y  # tilted toward the highs: compressed air
        res.append(gain * env * y * 0.5)
    return res


# Welder crackle, quietly all the way through.
y = 0.0
for i in range(N):
    if rng.random() < 0.004:
        y = rng.uniform(-1, 1)
    y *= 0.96
    out[i] += 0.05 * y * (0.6 + 0.4 * math.sin(math.tau * 0.37 * i / RATE))

t = 0.3
while t < SECONDS:
    kind = rng.random()
    if kind < 0.32:
        add(t, rattle_gun(rng.uniform(0.5, 1.3), 0.55))
        t += rng.uniform(1.2, 2.2)
    elif kind < 0.6:
        for k in range(rng.randint(2, 5)):
            add(t + k * rng.uniform(0.28, 0.42),
                ring([rng.uniform(900, 1300), rng.uniform(2400, 3100), rng.uniform(4300, 5200)], 0.12, 0.5, 0.6))
        t += rng.uniform(1.6, 2.6)
    elif kind < 0.8:
        add(t, ratchet(rng.randint(5, 10), 0.35))
        t += rng.uniform(1.0, 1.8)
    else:
        add(t, hiss(rng.uniform(0.4, 0.9), 0.35))
        t += rng.uniform(0.8, 1.5)

peak = max(abs(v) for v in out) or 1.0
scale = 0.85 / peak
path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "workshop_loop.wav")
with wave.open(path, "wb") as w:
    w.setnchannels(1)
    w.setsampwidth(2)
    w.setframerate(RATE)
    w.writeframes(b"".join(struct.pack("<h", int(max(-1, min(1, v * scale)) * 32767)) for v in out))
print("wrote", path)
