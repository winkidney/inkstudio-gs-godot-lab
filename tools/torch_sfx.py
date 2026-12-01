# 8bit 风格火把点燃音效：NES 式 LFSR 噪声 + 方波下扫 + 稀疏爆裂声，44.1 kHz s16 立体声（与 pixelfx-godot 音效库一致）
import sys, wave, numpy as np
SR = 44100
out = sys.argv[1]

def lfsr_noise(n, clock_hz, short=False, seed=1):
    # clock_hz 可为逐样本数组：噪声时钟越高越“亮”，模拟 NES 噪声通道的周期寄存器扫频
    clock = np.broadcast_to(np.asarray(clock_hz, float), (n,))
    reg, acc, y, outv = seed & 0x7FFF or 1, 0.0, 1.0, np.empty(n)
    tap = 6 if short else 1
    for i in range(n):
        acc += clock[i] / SR
        while acc >= 1.0:
            acc -= 1.0
            fb = (reg ^ (reg >> tap)) & 1
            reg = (reg >> 1) | (fb << 14)
            y = 1.0 if reg & 1 else -1.0
        outv[i] = y
    return outv

def pulse(n, f0, f1, duty=0.25):
    f = np.geomspace(f0, f1, n)
    ph = np.cumsum(f / SR) % 1.0
    return np.where(ph < duty, 1.0, -1.0)

def env(n, a, d_total):
    t = np.arange(n) / SR
    e = np.minimum(t / max(a, 1e-4), 1.0) * np.exp(-np.maximum(t - a, 0) / d_total)
    return e

def crush(x, levels=16, hold=6):
    x = np.repeat(x[::hold], hold)[: len(x)]          # 采样保持到 ~11 kHz
    return np.round(x * (levels / 2)) / (levels / 2)  # 4-bit 振幅台阶

def crackles(n, rate, rng, decay=0.5):
    x = np.zeros(n); t = 0
    while True:
        t += int(rng.exponential(SR / rate))
        if t >= n: break
        L = rng.integers(40, 160)
        seg = lfsr_noise(L, rng.uniform(700, 1800), short=False, seed=int(rng.integers(1, 32767)))
        seg *= np.linspace(1, 0, L) * rng.uniform(0.3, 1.0) * np.exp(-t / SR / decay)
        x[t:t + L] += seg[: max(0, min(L, n - t))]
    return x

def lowpass(x, fc):
    a = np.exp(-2 * np.pi * fc / SR); y = np.empty_like(x); acc = 0.0
    for i, v in enumerate(x):
        acc = (1 - a) * v + a * acc; y[i] = acc
    return y

def ignite(seed, pitch=1.0, dur=0.75):
    rng = np.random.default_rng(seed); n = int(SR * dur); t = np.arange(n) / SR
    strike_n = int(0.02 * SR)
    strike = np.zeros(n); strike[:strike_n] = lfsr_noise(strike_n, 5000, short=False, seed=seed) * np.linspace(1, 0, strike_n)   # 擦燃声改钝
    clock = 1700 * pitch * np.exp(-t / 0.25) + 260 * pitch               # “呼”：噪声时钟由亮到暗
    woosh = lfsr_noise(n, clock, seed=seed + 7) * env(n, 0.07, 0.26)
    thump_n = int(0.2 * SR)
    thump = np.zeros(n); thump[:thump_n] = pulse(thump_n, 80 * pitch, 32 * pitch, 0.5) * env(thump_n, 0.012, 0.09)
    crack = crackles(n, 12, rng, 0.15)   # 只留点燃瞬间的几声爆裂，不做持续燃烧
    x = 0.08 * strike + 0.55 * woosh + 0.8 * thump + 0.15 * crack
    x = lowpass(lowpass(x, 1600), 1600)
    x = crush(x / max(1e-6, np.abs(x).max()) * 0.9)
    fade = int(0.03 * SR); x[-fade:] *= np.linspace(1, 0, fade)
    return x

def crackle_loop(seed=99, dur=2.0):
    rng = np.random.default_rng(seed); n = int(SR * dur)
    x = 0.12 * lfsr_noise(n, 900, seed=seed) + crackles(n, 14, rng, 1e9) * 0.6
    x = crush(x / np.abs(x).max() * 0.5)
    c = int(0.05 * SR)                                    # 首尾交叉淡化，循环无缝
    x[:c] = x[:c] * np.linspace(0, 1, c) + x[-c:] * np.linspace(1, 0, c)
    return x[:-c]

def save(path, x, pan=0.0):
    l, r = x * (1 - max(pan, 0)), x * (1 + min(pan, 0))
    pcm = (np.clip(np.stack([l, r], 1), -1, 1) * 32767 * 0.8).astype("<i2")
    with wave.open(path, "wb") as w:
        w.setnchannels(2); w.setsampwidth(2); w.setframerate(SR); w.writeframes(pcm.tobytes())

vars_ = {"a": (11, 1.00, -0.5), "b": (23, 0.92, -0.2), "c": (37, 1.08, 0.2), "d": (51, 0.97, 0.5)}
clips = {}
for k, (seed, p, pan) in vars_.items():
    clips[k] = (ignite(seed, p), pan); save(f"{out}/torch-ignite-{k}.wav", clips[k][0])

# 预览：按 s16 时间轴 f148/170/192/214（60 fps）摆放四支火把，并按火把左右位置声像；只有点燃声，没有持续燃烧声
total = int(SR * 5.8); mix = np.zeros((total, 2))
for (k, (x, pan)), f in zip(clips.items(), (148, 170, 192, 214)):
    s = int(f / 60 * SR); e = min(total, s + len(x))
    mix[s:e, 0] += x[: e - s] * (1 - max(pan, 0)); mix[s:e, 1] += x[: e - s] * (1 + min(pan, 0))
mix /= max(1.0, np.abs(mix).max() / 0.9)
pcm = (mix * 32767 * 0.8).astype("<i2")
with wave.open(f"{out}/preview-s16-mix.wav", "wb") as w:
    w.setnchannels(2); w.setsampwidth(2); w.setframerate(SR); w.writeframes(pcm.tobytes())
print("ok")
