"""異変団地の BGM を合成して sounds/ に書き出す。

既存の曲や音源は一切使わず、音色・和音・旋律をすべてここで組み立てる。
ループ曲はリバーブも含めて「円環的」に作るので、つなぎ目で音が途切れない。

使い方:  python3 tools/generate_bgm.py   （numpy と ffmpeg が必要）
"""

import os
import subprocess
import wave

import numpy as np

SR = 44100
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "sounds")
rng = np.random.default_rng(1020)


def loopfreq(f, loop_sec):
    """ループ長の中でちょうど整数回まわる周波数に丸める（継ぎ目でプツッと鳴らないように）。"""
    return round(f * loop_sec) / loop_sec


def midi(n):
    return 440.0 * 2 ** ((n - 69) / 12)


def t_axis(sec):
    return np.arange(int(SR * sec)) / SR


# ------------------------------------------------------------------ 音色
def piano(freq, dur=6.0, vel=1.0):
    """ハンマーで叩いた弦っぽい音：倍音ごとに減衰を変え、わずかに音程をずらす。"""
    t = t_axis(dur)
    x = np.zeros_like(t)
    bright = (freq / 440) ** 0.3
    for k, amp in enumerate([1.0, 0.5, 0.28, 0.16, 0.09, 0.05, 0.03], 1):
        f = freq * k * np.sqrt(1 + 0.00035 * k * k)
        if f > 15000:
            break
        x += amp * np.sin(2 * np.pi * f * t + rng.uniform(0, 2 * np.pi)) * np.exp(-t * (0.55 + 0.45 * k) * bright)
    x *= 1 - np.exp(-t / 0.003)
    x += 0.02 * rng.standard_normal(len(t)) * np.exp(-t / 0.01)  # 打鍵のノイズ
    return x * vel


def musicbox(freq, dur=3.0, vel=1.0):
    """オルゴール：高い基音と、ずれた倍音。"""
    t = t_axis(dur)
    x = np.sin(2 * np.pi * freq * t) + 0.35 * np.sin(2 * np.pi * freq * 3.01 * t) * np.exp(-t * 3)
    return x * np.exp(-t * 1.4) * (1 - np.exp(-t / 0.002)) * vel


def bell(freq, dur=7.0, vel=1.0):
    """遠くの鐘：整数倍でない倍音で不穏にする。"""
    t = t_axis(dur)
    x = np.zeros_like(t)
    for ratio, amp, decay in [(1.0, 1.0, 0.45), (2.32, 0.5, 0.7), (4.25, 0.3, 1.1), (0.5, 0.4, 0.3)]:
        x += amp * np.sin(2 * np.pi * freq * ratio * t) * np.exp(-t * decay)
    return x * (1 - np.exp(-t / 0.01)) * vel


def pad_voice(freq, n, attack, release, detune=0.003):
    """ゆっくり立ち上がる持続音（デチューンした3本ののこぎり波風）。"""
    t = np.arange(n) / SR
    x = np.zeros(n)
    for d in (-detune, 0, detune):
        f = freq * (1 + d)
        for k, amp in enumerate([1.0, 0.45, 0.22, 0.12], 1):
            x += amp * np.sin(2 * np.pi * f * k * t + rng.uniform(0, 2 * np.pi))
    env = np.ones(n)
    a, r = int(SR * attack), int(SR * release)
    env[:a] = np.linspace(0, 1, a) ** 2
    env[-r:] *= np.linspace(1, 0, r) ** 2
    return x * env / 3


# ------------------------------------------------------------------ 加工
def lowpass(x, cutoff):
    """FFT で高域を落とす（円環的なのでループ曲でも継ぎ目が出ない）。"""
    spec = np.fft.rfft(x, axis=-1)
    freqs = np.fft.rfftfreq(x.shape[-1], 1 / SR)
    spec *= 1 / (1 + (freqs / cutoff) ** 4)
    return np.fft.irfft(spec, x.shape[-1], axis=-1)


def reverb(stereo, seconds=3.2, wet=0.35, circular=True):
    """減衰ノイズを畳み込む簡易ホールリバーブ。circular=True ならループの頭に残響が回り込む。"""
    n = stereo.shape[1]
    ir_len = int(SR * seconds)
    t = np.arange(ir_len) / SR
    out = np.empty_like(stereo)
    size = n if circular else n + ir_len
    for ch in range(2):
        ir = rng.standard_normal(ir_len) * np.exp(-t / (seconds / 4.5))
        ir = lowpass(ir, 5000)
        ir /= np.sqrt(np.sum(ir**2))
        irp = np.zeros(size)
        irp[: min(ir_len, size)] = ir[: min(ir_len, size)]
        sig = np.zeros(size)
        sig[:n] = stereo[ch]
        w = np.fft.irfft(np.fft.rfft(sig) * np.fft.rfft(irp), size)[:n]
        out[ch] = stereo[ch] * (1 - wet) + w * wet * 3
    return out


def place(buf, mono, at_sec, gain=1.0, pan=0.0, wrap=True):
    """buf(2,N) に mono を at_sec から足す。wrap=True ならはみ出しは頭に回す（ループ用）。"""
    n = buf.shape[1]
    i = int(at_sec * SR) % n if wrap else int(at_sec * SR)
    left = np.cos((pan + 1) * np.pi / 4) * gain
    right = np.sin((pan + 1) * np.pi / 4) * gain
    seg = mono
    while len(seg) > 0 and i < n:
        j = min(n, i + len(seg))
        buf[0, i:j] += seg[: j - i] * left
        buf[1, i:j] += seg[: j - i] * right
        seg = seg[j - i :]
        if not wrap:
            break
        i = 0


def normalize(x, peak=0.8):
    return x / (np.abs(x).max() + 1e-9) * peak


def write(name, stereo):
    os.makedirs(OUT, exist_ok=True)
    wav = os.path.join(OUT, name + ".wav")
    data = (np.clip(stereo.T, -1, 1) * 32767).astype(np.int16)
    with wave.open(wav, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(data.tobytes())
    ogg = os.path.join(OUT, name + ".ogg")
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", wav, "-c:a", "libvorbis", "-q:a", "5", ogg], check=True)
    os.remove(wav)
    print(f"{name}.ogg  {stereo.shape[1] / SR:.1f}s")


# ------------------------------------------------------------------ 曲
def bgm_title():
    """タイトル：イ短調の物悲しいピアノ。1和音8秒 × 8 = 64秒ループ。"""
    L = 64.0
    n = int(SR * L)
    buf = np.zeros((2, n))
    pad = np.zeros((2, n))
    # 和音（MIDI番号）：Am  F  Dm  E  Am  F  B♭  E
    chords = [
        [45, 52, 57, 60, 64],
        [41, 48, 57, 60, 65],
        [38, 50, 57, 62, 65],
        [40, 52, 56, 59, 64],
        [45, 52, 57, 60, 64],
        [41, 48, 57, 60, 65],
        [46, 53, 58, 62, 65],
        [40, 52, 56, 59, 62],
    ]
    melody_pool = [
        [69, 72, 76, 71],
        [69, 72, 77, 76],
        [69, 74, 77, 72],
        [68, 71, 76, 74],
        [72, 76, 79, 76],
        [72, 77, 81, 79],
        [70, 74, 77, 74],
        [68, 71, 74, 71],
    ]
    for ci, chord in enumerate(chords):
        start = ci * 8.0
        # パッド（前後の和音と重ねてなめらかに）
        for note in chord[1:4]:
            v = pad_voice(midi(note), int(SR * 10), attack=2.5, release=3.0)
            place(pad, v, start - 1.0, 0.10, pan=rng.uniform(-0.4, 0.4))
        # 低音
        place(buf, piano(midi(chord[0]), 8, 0.55), start, 0.9, pan=-0.1)
        # 旋律：ゆっくり、ときどき休む
        mel = melody_pool[ci]
        times = [0.0, 1.5, 3.0, 5.0] if ci % 2 == 0 else [0.5, 2.0, 4.0, 6.0]
        for k, (tm, note) in enumerate(zip(times, mel)):
            if ci in (3, 7) and k == 3:
                continue  # 属和音の小節は最後を休ませて間をつくる
            place(buf, piano(midi(note), 6, 0.45 - 0.05 * k), start + tm + rng.uniform(-0.04, 0.04), 1.0, pan=0.15)
        # オルゴールの高い音を、たまに少しだけずらして鳴らす（不気味さ）
        if ci in (2, 6):
            place(buf, musicbox(midi(mel[2] + 12) * 1.006, 3.0, 0.18), start + 6.6, 1.0, pan=0.5)
    # ずっと鳴っている低いA
    t = np.arange(n) / SR
    drone = 0.05 * (np.sin(2 * np.pi * loopfreq(55, L) * t) + 0.5 * np.sin(2 * np.pi * loopfreq(110.3, L) * t))
    buf += drone
    pad = lowpass(pad, 1400)
    mix = reverb(buf + pad, seconds=3.6, wet=0.42)
    return normalize(mix, 0.7)


def bgm_game():
    """ゲーム中：旋律のない不穏な持続音。60秒ループ。足音や効果音を邪魔しない控えめさ。"""
    L = 60.0
    n = int(SR * L)
    t = np.arange(n) / SR
    buf = np.zeros((2, n))
    # 低いDのうなり（周期が60秒で割り切れるように揺らす）
    for f, amp, lfo in [(36.71, 0.5, 1 / 20), (73.42, 0.3, 1 / 15), (77.78, 0.12, 1 / 12)]:
        wob = 0.6 + 0.4 * np.sin(2 * np.pi * lfo * t + rng.uniform(0, 6.28))
        tone = amp * np.sin(2 * np.pi * loopfreq(f, L) * t) * wob
        buf[0] += tone
        buf[1] += np.roll(tone, 300)
    # 息づかいのような風（帯域ノイズを20秒周期でふくらませる）
    noise = lowpass(rng.standard_normal((2, n)), 500) - lowpass(rng.standard_normal((2, n)), 120) * 0.0
    breath = 0.5 + 0.5 * np.sin(2 * np.pi * t / 20) ** 2
    buf += noise / np.abs(noise).max() * 0.12 * breath
    # 高い弦のような音が、ゆっくり半音以下ずれていく
    base = loopfreq(587.33, L)
    # 揺れの部分は30秒周期の正弦波なので、60秒の積分はちょうど0になる
    phase = 2 * np.pi * (base * t - base * 0.012 * 30 / (2 * np.pi) * (np.cos(2 * np.pi * t / 30) - 1))
    high = 0.035 * np.sin(phase) * (0.5 + 0.5 * np.sin(2 * np.pi * t / 60 - 1.2))
    buf[0] += high
    buf[1] += high * 0.6
    # 遠くの鐘（増4度＝不協和）を、まばらに
    for at, note, pan in [(7.0, 62, -0.6), (23.5, 68, 0.5), (41.0, 62, 0.3), (52.5, 56, -0.4)]:
        place(buf, bell(midi(note), 7.0, 0.22), at, 1.0, pan=pan)
    mix = reverb(buf, seconds=4.5, wet=0.5)
    return normalize(mix, 0.6)


def bgm_clear():
    """クリア：ハ長調で、夜明けのように温かく終わる。ループしない約24秒。"""
    L = 24.0
    n = int(SR * L)
    buf = np.zeros((2, n))
    pad = np.zeros((2, n))
    # C  Am  F  G  C（最後は長めに伸ばす）
    chords = [(0, [48, 55, 60, 64]), (4, [45, 52, 57, 60]), (8, [41, 53, 57, 60]), (12, [43, 55, 59, 62]), (16, [36, 48, 55, 60, 64])]
    melody = [(0.0, 72), (1.0, 74), (2.0, 76), (4.0, 76), (5.0, 72), (6.5, 69), (8.0, 69), (9.0, 72), (10.0, 77), (12.0, 74), (13.0, 71), (14.0, 74), (16.0, 76), (16.6, 79), (17.2, 84)]
    for start, chord in chords:
        length = 8.0 if start == 16 else 5.0
        for note in chord[1:]:
            v = pad_voice(midi(note), int(SR * length), attack=1.2, release=min(3.5, length - 1.2))
            place(pad, v, start, 0.09, pan=rng.uniform(-0.5, 0.5), wrap=False)
        place(buf, piano(midi(chord[0]), 7, 0.6), start, 0.9, pan=-0.1, wrap=False)
    for at, note in melody:
        place(buf, piano(midi(note), 6, 0.45), at, 1.0, pan=0.15, wrap=False)
    for at, note in [(17.8, 88), (18.6, 91)]:
        place(buf, musicbox(midi(note), 3.0, 0.15), at, 1.0, pan=0.4, wrap=False)
    pad = lowpass(pad, 2200)
    mix = reverb(buf + pad, seconds=3.0, wet=0.38, circular=False)
    fade = np.ones(n)
    f = int(SR * 4)
    fade[-f:] = np.linspace(1, 0, f) ** 1.5
    return normalize(mix * fade, 0.7)


if __name__ == "__main__":
    write("bgm_title", bgm_title())
    write("bgm_game", bgm_game())
    write("bgm_clear", bgm_clear())
