"""Makes the app's sound effects from scratch (no recordings), so they are all our own.
Run: python3 tools/make_sounds.py Resources/Sounds
Each sound has tiny random wobbles so it doesn't sound machine-perfect."""
import sys, wave, os
import numpy as np

RATE = 44100
rng = np.random.default_rng(7)


def t(seconds):
    return np.arange(int(RATE * seconds)) / RATE


def env(n, attack, release_power=2.0):
    a = max(1, int(RATE * attack))
    e = np.ones(n)
    e[:a] = np.linspace(0, 1, a)
    tail = np.linspace(1, 0, n - a) ** release_power
    e[a:] = tail
    return e


def lowpass(x, k):
    # simple smoothing filter, bigger k = darker
    kernel = np.ones(k) / k
    return np.convolve(x, kernel, mode="same")


def highpass(x, k):
    return x - lowpass(x, k)


def tone(freq, seconds, partials=((1, 1.0),), decay=3.0, detune=0.002):
    tt = t(seconds)
    out = np.zeros_like(tt)
    for mult, amp in partials:
        f = freq * mult * (1 + rng.normal(0, detune))
        out += amp * np.sin(2 * np.pi * f * tt + rng.uniform(0, 6.28))
    return out * np.exp(-decay * tt)


def save(path, x, volume=0.8):
    x = x / (np.max(np.abs(x)) + 1e-9) * volume
    fade = min(len(x), 200)
    x[-fade:] *= np.linspace(1, 0, fade)
    data = (x * 32767).astype(np.int16)
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(data.tobytes())


def tear():
    n = int(RATE * 0.5)
    noise = rng.normal(0, 1, n)
    crackle = np.zeros(n)
    for _ in range(140):
        i = rng.integers(0, n - 400)
        crackle[i:i + 60] += rng.normal(0, 1, 60) * rng.uniform(0.5, 2) * np.hanning(60)
    body = highpass(noise, 6) * 0.5 + highpass(crackle, 4)
    shape = np.interp(np.arange(n), [0, n * 0.08, n * 0.7, n], [0, 1, 0.8, 0])
    return body * shape


def flick():
    n = int(RATE * 0.09)
    x = highpass(rng.normal(0, 1, n), 3) * np.exp(-np.arange(n) / (RATE * 0.012))
    thump = tone(180, 0.09, decay=40)
    return x * 0.7 + thump * 0.5


def whoosh(seconds=1.1):
    n = int(RATE * seconds)
    noise = rng.normal(0, 1, n)
    out = np.zeros(n)
    # sweep the brightness up then down by blending smoothed copies
    dark, mid, bright = lowpass(noise, 40), lowpass(noise, 12), lowpass(noise, 4)
    sweep = np.sin(np.linspace(0, np.pi, n))
    out = dark * (1 - sweep) + mid * sweep * 0.8 + bright * sweep ** 3 * 0.5
    return out * np.sin(np.linspace(0, np.pi, n)) ** 1.5


def reveal():
    notes = [523.25, 659.25, 783.99, 1174.66, 1567.98]
    out = np.zeros(int(RATE * 1.6))
    for i, f in enumerate(notes):
        start = int(RATE * 0.045 * i)
        s = tone(f, 1.6 - 0.045 * i, partials=((1, 1), (2, 0.25), (3, 0.08)), decay=2.6)
        out[start:start + len(s)] += s * env(len(s), 0.01, 1.0)
    sparkle = np.zeros_like(out)
    for _ in range(18):
        i = rng.integers(int(RATE * 0.1), len(out) - 4000)
        s = tone(rng.uniform(2500, 4200), 0.09, decay=40)
        sparkle[i:i + len(s)] += s * 0.25
    return out + sparkle


def ding():
    partials = ((1, 1.0), (2.76, 0.45), (5.4, 0.22), (8.93, 0.1))
    a = tone(987.77, 2.4, partials=partials, decay=1.6)
    b = tone(1318.5, 2.4, partials=partials, decay=1.8) * 0.6
    shimmer = tone(2637, 2.4, decay=3) * 0.15
    return (a + b + shimmer) * env(len(a), 0.003, 1.2)


def coin():
    a = tone(1318.5, 0.12, partials=((1, 1), (2.4, 0.3)), decay=18)
    b = tone(1760, 0.45, partials=((1, 1), (2.4, 0.3), (4.1, 0.1)), decay=7)
    out = np.zeros(int(RATE * 0.55))
    out[:len(a)] += a
    k = int(RATE * 0.08)
    out[k:k + len(b)] += b
    return out


def unlock():
    notes = [659.25, 783.99, 987.77, 1318.5]
    out = np.zeros(int(RATE * 1.0))
    for i, f in enumerate(notes):
        k = int(RATE * 0.07 * i)
        s = tone(f, 1.0 - 0.07 * i, partials=((1, 1), (2, 0.3), (3, 0.15)), decay=4)
        out[k:k + len(s)] += s
    return out


def thud():
    tt = t(0.35)
    f = 110 * np.exp(-tt * 6) + 45
    body = np.sin(2 * np.pi * np.cumsum(f) / RATE) * np.exp(-tt * 9)
    click = highpass(rng.normal(0, 1, len(tt)), 3) * np.exp(-tt * 120) * 0.4
    return body + click


def rise():
    tt = t(0.9)
    f = 220 + 500 * tt ** 1.6
    hum = np.sin(2 * np.pi * np.cumsum(f) / RATE) * 0.3
    return (hum + whoosh(0.9) * 0.8) * np.sin(np.linspace(0, np.pi, len(tt))) ** 1.2


def main(folder):
    os.makedirs(folder, exist_ok=True)
    sounds = {"tear": tear(), "flick": flick(), "whoosh": whoosh(), "reveal": reveal(), "ding": ding(),
              "coin": coin(), "unlock": unlock(), "thud": thud(), "rise": rise()}
    for name, x in sounds.items():
        save(os.path.join(folder, name + ".wav"), x, volume=0.75 if name != "flick" else 0.5)
        print(name, round(len(x) / RATE, 2), "s")


if __name__ == "__main__":
    main(sys.argv[1])
