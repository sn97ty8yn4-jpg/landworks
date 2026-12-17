"""Synthesises the XC90's sounds into this folder as 16-bit mono WAVs.

Standard library only (there is no audio encoder on the build machine and
no numpy), so everything is built from wavetables and one-pole filters.
Run from anywhere:  py -I make_car_sounds.py

Engine loops: a four-cylinder four-stroke fires twice a revolution, so a
band recorded "at" R rpm has its fundamental at R/30 Hz. One firing pulse is
a wavetable whose harmonics are shaped by two exhaust formants (fixed in Hz,
so each band sounds like the same pipe at a different speed); every cycle
gets its own small amplitude and brightness jitter, which is what makes it
an engine and not an organ, plus a half-order lilt and intake noise gated by
the firing. Each loop is a whole number of cycles long, and the noise is
crossfaded over the seam, so it loops without a click at any pitch.

machine_sound_pack.gd plays these as the "car" machine: car_engine_*_loop
crossfaded by rpm, car_engine_load_loop under throttle, car_tyre_roll_loop
by speed, car_tyre_squeal_loop by slide, car_impact_01/02 on knocks.
"""
import math
import os
import random
import struct
import wave

RATE = 32000
HERE = os.path.dirname(os.path.abspath(__file__))


def write(name, samples):
    peak = max(1e-9, max(abs(s) for s in samples))
    scale = 0.89 / peak
    with wave.open(os.path.join(HERE, name + ".wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", int(max(-1.0, min(1.0, s * scale)) * 32767)) for s in samples))


def lowpass(signal, cutoff):
    a = 1.0 - math.exp(-2.0 * math.pi * cutoff / RATE)
    out, y = [], 0.0
    for s in signal:
        y += a * (s - y)
        out.append(y)
    return out


def highpass(signal, cutoff):
    low = lowpass(signal, cutoff)
    return [s - l for s, l in zip(signal, low)]


def seamless(signal, fade):
    """Crossfade the tail into the head; returns len(signal) - fade samples."""
    n = len(signal) - fade
    out = signal[:n]
    for i in range(fade):
        t = i / fade
        out[i] = signal[n + i] * math.cos(t * math.pi / 2) + signal[i] * math.sin(t * math.pi / 2)
    return out


def formant(hz, centre, width):
    return math.exp(-((math.log(hz / centre)) ** 2) / (2 * width * width))


def engine(name, rpm, seconds, load=0.0, seed=1):
    rng = random.Random(seed)
    f = rpm / 30.0
    cycles = max(8, round(seconds * f))
    period = RATE / f
    total = int(round(cycles * period))
    table_n = 2048
    # Two pulse shapes, plain and bright, blended per cycle.
    tables = []
    for bright in (0.0, 1.0):
        table = [0.0] * table_n
        k = 1
        while k * f < 11000 and k < 160:
            hz = k * f
            amp = (1.0 / k ** (0.95 - 0.25 * bright - 0.25 * load)) * (
                0.35 + formant(hz, 95.0, 0.5) * 1.4 + formant(hz, 520.0, 0.45) * (0.8 + 0.6 * load)
                + formant(hz, 2600.0, 0.35) * (0.10 + 0.35 * load + 0.15 * bright))
            phase = (k * 1.7) % (2 * math.pi)
            for i in range(table_n):
                table[i] += amp * math.sin(2 * math.pi * k * i / table_n + phase)
            k += 1
        tables.append(table)
    amps = [1.0 + rng.uniform(-0.12, 0.12) for _ in range(cycles)]
    brights = [rng.uniform(0.0, 0.5 + 0.4 * load) for _ in range(cycles)]
    fade = 1600
    noise = [rng.uniform(-1.0, 1.0) for _ in range(total + fade)]
    intake = seamless(highpass(lowpass(noise, 1800.0 + 2500.0 * load), 250.0), fade)
    out = []
    for n in range(total):
        pos = n / period
        c = int(pos) % cycles
        frac = pos - int(pos)
        i = int(frac * table_n)
        b = brights[c]
        s = (tables[0][i] * (1 - b) + tables[1][i] * b) * amps[c]
        # Half order: the crank's two halves are never quite alike.
        s *= 1.0 + 0.10 * math.sin(math.pi * pos)
        gate = math.exp(-frac * 5.0)
        s += intake[n] * (0.10 + 0.35 * load) * (0.35 + gate) * 6.0
        if load > 0.0:
            # Turbo: a thin whistle that the band's pitch carries with rpm.
            s += 0.05 * load * math.sin(2 * math.pi * 6200.0 * n / RATE) * 6.0
        out.append(s)
    write(name, highpass(out, 25.0))


def tyre_roll():
    rng = random.Random(7)
    n = int(RATE * 3.0) + 3200
    noise = [rng.uniform(-1, 1) for _ in range(n)]
    rumble = lowpass(lowpass(noise, 140.0), 140.0)
    hiss = highpass(lowpass(noise, 2200.0), 600.0)
    mix = [r * 6.0 + h * 0.35 for r, h in zip(rumble, hiss)]
    write("car_tyre_roll_loop", seamless(mix, 3200))


def tyre_squeal():
    rng = random.Random(11)
    n = int(RATE * 2.5) + 3200
    out = []
    phase = 0.0
    wobble = 0.0
    noise = highpass(lowpass([rng.uniform(-1, 1) for _ in range(n)], 4000.0), 1200.0)
    for i in range(n):
        wobble += rng.uniform(-1, 1) * 0.6
        wobble *= 0.9995
        hz = 980.0 + wobble * 4.0 + 25.0 * math.sin(2 * math.pi * 5.3 * i / RATE)
        phase += 2 * math.pi * hz / RATE
        judder = 0.75 + 0.25 * math.sin(2 * math.pi * 19.0 * i / RATE + 0.5 * math.sin(i / 900.0))
        s = (math.sin(phase) + 0.45 * math.sin(2 * phase + 0.3) + 0.2 * math.sin(3 * phase)) * judder
        out.append(s + noise[i] * 0.8)
    write("car_tyre_squeal_loop", seamless(out, 3200))


def impact(name, seed, glass):
    rng = random.Random(seed)
    n = int(RATE * 1.2)
    noise = [rng.uniform(-1, 1) for _ in range(n)]
    thump = lowpass(noise, 300.0)
    crunch = highpass(lowpass(noise, 5000.0), 400.0)
    modes = [(rng.uniform(150, 210), 9.0), (rng.uniform(380, 470), 7.0),
             (rng.uniform(820, 990), 10.0), (rng.uniform(1600, 1900), 14.0)]
    out = []
    for i in range(n):
        t = i / RATE
        s = thump[i] * 10.0 * math.exp(-t * 14.0)
        s += crunch[i] * 1.6 * math.exp(-t * 9.0) * (1.0 + 0.6 * math.sin(2 * math.pi * 31.0 * t))
        for hz, decay in modes:
            s += 0.35 * math.sin(2 * math.pi * hz * t) * math.exp(-t * decay)
        out.append(s)
    if glass:
        for _ in range(28):
            at = int(RATE * rng.uniform(0.03, 0.55))
            hz = rng.uniform(3500, 7500)
            for i in range(int(RATE * 0.06)):
                if at + i < n:
                    out[at + i] += 0.25 * math.sin(2 * math.pi * hz * i / RATE) * math.exp(-i / (RATE * 0.012))
    write(name, out)


if __name__ == "__main__":
    engine("car_engine_idle_loop", 850.0, 2.6, 0.0, 1)
    engine("car_engine_low_loop", 1800.0, 2.4, 0.1, 2)
    engine("car_engine_mid_loop", 3000.0, 2.2, 0.15, 3)
    engine("car_engine_high_loop", 4600.0, 2.0, 0.2, 4)
    engine("car_engine_load_loop", 3000.0, 2.2, 1.0, 5)
    tyre_roll()
    tyre_squeal()
    impact("car_impact_01", 21, False)
    impact("car_impact_02", 22, True)
    print("ok")
