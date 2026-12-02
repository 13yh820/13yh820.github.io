"""異変団地の効果音を合成して sounds/ に書き出す。

外部音源は使わず、すべて数式から作るので著作権の心配がない。
使い方:  python3 tools/generate_sounds.py   （numpy と ffmpeg が必要）
"""

import os
import subprocess
import wave

import numpy as np

SR = 44100
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "sounds")
rng = np.random.default_rng(820)


def t_axis(sec):
    return np.arange(int(SR * sec)) / SR


def band_noise(sec, lo, hi):
    """FFT で帯域を切り出したノイズ。円環的なので、そのままループしても継ぎ目が出ない。"""
    n = int(SR * sec)
    spec = np.fft.rfft(rng.standard_normal(n))
    freqs = np.fft.rfftfreq(n, 1 / SR)
    spec[(freqs < lo) | (freqs > hi)] = 0
    x = np.fft.irfft(spec, n)
    return x / (np.abs(x).max() + 1e-9)


def env(n, attack, release):
    """attack/release は秒。"""
    e = np.ones(n)
    a, r = int(SR * attack), int(SR * release)
    if a:
        e[:a] = np.linspace(0, 1, a)
    if r:
        e[-r:] *= np.linspace(1, 0, r)
    return e


def decay(sec, tau):
    return np.exp(-t_axis(sec) / tau)


def place(buf, clip, at_sec, gain=1.0):
    i = int(at_sec * SR)
    j = min(len(buf), i + len(clip))
    buf[i:j] += clip[: j - i] * gain


def normalize(x, peak=0.85):
    return x / (np.abs(x).max() + 1e-9) * peak


def write(name, x):
    os.makedirs(OUT, exist_ok=True)
    wav = os.path.join(OUT, name + ".wav")
    data = (np.clip(x, -1, 1) * 32767).astype(np.int16)
    with wave.open(wav, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(data.tobytes())
    ogg = os.path.join(OUT, name + ".ogg")
    subprocess.run(
        ["ffmpeg", "-y", "-loglevel", "error", "-i", wav, "-c:a", "libvorbis", "-q:a", "5", ogg],
        check=True,
    )
    os.remove(wav)
    print(f"{name}.ogg  {len(x) / SR:.2f}s")


# ------------------------------------------------------------------ ループ素材
def hum():
    # 蛍光灯のジー音。2秒で整数周期になる周波数だけ使うのでループが途切れない
    t = t_axis(2.0)
    x = sum(np.sin(2 * np.pi * f * t) / k for k, f in enumerate([120, 240, 360, 480, 600], 1))
    x += 0.15 * band_noise(2.0, 2000, 6000)
    return normalize(x, 0.6)


def ambience():
    # 夜の外気：低い風 + かすかな遠くの道路
    t = t_axis(12.0)
    wind = band_noise(12.0, 40, 400)
    wind *= 0.6 + 0.4 * np.sin(2 * np.pi * t / 6.0)  # 6秒周期でうねる（12秒に2周期）
    road = 0.3 * band_noise(12.0, 80, 200)
    return normalize(wind + road, 0.5)


def scrape():
    # 重い扉が床を擦る音
    t = t_axis(2.0)
    x = band_noise(2.0, 60, 900)
    x *= 0.5 + 0.5 * np.abs(np.sin(2 * np.pi * 7 * t))
    x += 0.3 * np.sin(2 * np.pi * 70 * t)
    return normalize(x, 0.7)


def drone():
    # 不穏な低音（うなり）
    t = t_axis(4.0)
    x = np.sin(2 * np.pi * 55 * t) + np.sin(2 * np.pi * 57.5 * t) + 0.5 * np.sin(2 * np.pi * 82.5 * t)
    x += 0.2 * band_noise(4.0, 100, 500)
    return normalize(x, 0.7)


# ------------------------------------------------------------------ 単発
def footstep():
    n = int(SR * 0.25)
    thump = np.sin(2 * np.pi * 90 * t_axis(0.25)) * decay(0.25, 0.03)
    grit = band_noise(0.25, 300, 3000)[:n] * decay(0.25, 0.02)
    return thump + 0.5 * grit


def stairs():
    # コンクリートの階段を駆け下りる足音
    buf = np.zeros(int(SR * 1.8))
    for i in range(6):
        place(buf, footstep(), 0.05 + i * 0.27, 1.0 - i * 0.12)
    return normalize(buf, 0.8)


def bell(freq, sec, tau):
    t = t_axis(sec)
    x = np.sin(2 * np.pi * freq * t) + 0.3 * np.sin(2 * np.pi * freq * 2.76 * t)
    return x * decay(sec, tau) * env(len(t), 0.005, 0.05)


def correct():
    # 控えめな2音のチャイム（下がる音程＝下の階へ）
    buf = np.zeros(int(SR * 1.8))
    place(buf, bell(659.3, 1.2, 0.35), 0.0)
    place(buf, bell(523.3, 1.4, 0.45), 0.25)
    return normalize(buf, 0.45)


def wrong():
    # 失敗：低い衝撃音 + 不協和なうなり
    t = t_axis(3.0)
    boom = np.sin(2 * np.pi * 45 * t) * decay(3.0, 0.5)
    cluster = sum(np.sin(2 * np.pi * f * t) for f in (110, 116.5, 155.6)) * decay(3.0, 1.0) * env(len(t), 0.3, 0.3)
    hiss = band_noise(3.0, 2000, 8000) * decay(3.0, 0.15)
    return normalize(boom + 0.5 * cluster + 0.2 * hiss, 0.85)


def clear():
    # クリア：明るい和音がふくらむ
    t = t_axis(5.0)
    chord = sum(np.sin(2 * np.pi * f * t) for f in (261.6, 329.6, 392.0, 523.3, 659.3))
    chord *= env(len(t), 1.5, 2.0)
    shimmer = band_noise(5.0, 3000, 9000) * env(len(t), 2.0, 2.0) * 0.15
    return normalize(chord + shimmer, 0.6)


def tick():
    x = band_noise(0.04, 1500, 6000) * decay(0.04, 0.004)
    return normalize(x, 0.5)


def creak():
    # 蝶番のきしみ：ピッチが揺れるのこぎり波
    t = t_axis(1.6)
    f = 380 + 120 * np.sin(2 * np.pi * 0.7 * t) + 25 * band_noise(1.6, 1, 15)
    phase = 2 * np.pi * np.cumsum(f) / SR
    saw = 2 * ((phase / (2 * np.pi)) % 1) - 1
    grain = (rng.random(len(t)) < 0.02).astype(float)  # ガリガリ感
    x = saw * (0.6 + 0.4 * grain) * env(len(t), 0.05, 0.3)
    spec = np.fft.rfft(x)
    freqs = np.fft.rfftfreq(len(x), 1 / SR)
    spec[(freqs < 200) | (freqs > 4000)] = 0
    return normalize(np.fft.irfft(spec, len(x)), 0.6)


def flicker():
    # 蛍光灯がバチッと瞬く音
    t = t_axis(0.18)
    x = (np.sin(2 * np.pi * 120 * t) + 0.6 * band_noise(0.18, 1000, 7000)) * decay(0.18, 0.04)
    return normalize(x, 0.6)


def knock():
    # 内側から玄関ドアを叩く音（3回）
    def one():
        t = t_axis(0.3)
        return (np.sin(2 * np.pi * 160 * t) + 0.6 * np.sin(2 * np.pi * 310 * t)) * decay(0.3, 0.04) + 0.4 * band_noise(0.3, 400, 2500) * decay(0.3, 0.01)

    buf = np.zeros(int(SR * 1.4))
    for i, at in enumerate((0.0, 0.28, 0.56)):
        place(buf, one(), at, 1.0 - 0.1 * i)
    return normalize(buf, 0.8)


if __name__ == "__main__":
    for name, fn in [
        ("hum", hum),
        ("ambience", ambience),
        ("scrape", scrape),
        ("drone", drone),
        ("stairs", stairs),
        ("correct", correct),
        ("wrong", wrong),
        ("clear", clear),
        ("tick", tick),
        ("creak", creak),
        ("flicker", flicker),
        ("knock", knock),
    ]:
        write(name, fn())
