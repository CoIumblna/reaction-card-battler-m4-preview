# -*- coding: utf-8 -*-
"""程序化合成卡牌对战音效（占位素材）。

用法： cd <项目根> && python tools/gen_sfx.py
输出： assets/audio/<id>.wav（44.1kHz / 单声道 / 16-bit PCM）

【为什么是合成而不是下载】
没有版权干净、可离线获取的音效库；而这类占位音效只需要「听感方向对」，
真正上线时整批换成 AI 生成或采购的素材，文件名不变即可无缝替换。

所有音色都从四个原语搭出来：正弦/方波、噪声、包络、频率滑音，
再用「多抽头延迟」做一点混响。每个音效函数 ≤ 60 行。
"""
import math
import os
import struct
import wave

import numpy as np

SR = 44100
OUT_DIR = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "audio")

# ---------------------------------------------------------------- 原语


def _n(dur):
    """秒 -> 采样点数（至少 1）。"""
    return max(1, int(round(SR * dur)))


def tline(dur):
    return np.arange(_n(dur), dtype=np.float64) / SR


def silence(dur):
    return np.zeros(_n(dur), dtype=np.float64)


def tone(freq, dur, shape="sine", phase=0.0):
    """固定频率单音。shape: sine / square / tri / saw。"""
    ph = 2.0 * math.pi * float(freq) * tline(dur) + phase
    if shape == "square":
        return np.sign(np.sin(ph))
    if shape == "tri":
        return 2.0 / math.pi * np.arcsin(np.sin(ph))
    if shape == "saw":
        return 2.0 * (ph / (2.0 * math.pi) % 1.0) - 1.0
    return np.sin(ph)


def sweep(f0, f1, dur, shape="sine", curve="exp"):
    """频率滑音。curve=exp 时听感是「等比下沉/上扬」，比线性自然。"""
    n = _n(dur)
    u = np.arange(n, dtype=np.float64) / max(1, n - 1)
    if curve == "exp" and f0 > 0 and f1 > 0:
        f = f0 * (f1 / f0) ** u
    else:
        f = f0 + (f1 - f0) * u
    ph = 2.0 * math.pi * np.cumsum(f) / SR
    if shape == "square":
        return np.sign(np.sin(ph))
    if shape == "saw":
        return 2.0 * (ph / (2.0 * math.pi) % 1.0) - 1.0
    return np.sin(ph)


def noise(dur, seed=0):
    rng = np.random.default_rng(seed)
    return rng.uniform(-1.0, 1.0, _n(dur))


# ---------------------------------------------------------------- 滤波（一阶）


def lp(x, fc):
    """一阶低通。用于把白噪声削成「闷响/风声」。"""
    a = math.exp(-2.0 * math.pi * fc / SR)
    y = np.empty_like(x)
    acc = 0.0
    for i in range(x.size):
        acc = (1.0 - a) * x[i] + a * acc
        y[i] = acc
    return y


def hp(x, fc):
    """一阶高通 = 原信号减低通。用于「清脆/嘶嘶」的高频成分。"""
    return x - lp(x, fc)


def _fast_lp(x, fc):
    """频域低通（比逐样本循环快，用于长信号）。"""
    spec = np.fft.rfft(x)
    freqs = np.fft.rfftfreq(x.size, 1.0 / SR)
    spec *= 1.0 / (1.0 + (freqs / max(1.0, fc)) ** 2)
    return np.fft.irfft(spec, x.size)


# ---------------------------------------------------------------- 包络


def env_ad(dur, attack=0.005, decay=0.15, power=2.0):
    """attack-decay：起音 + 指数衰减。冲击类音效的骨架。"""
    n = _n(dur)
    a = max(1, int(SR * attack))
    u = np.arange(n, dtype=np.float64)
    e = np.ones(n, dtype=np.float64)
    e[:a] = np.linspace(0.0, 1.0, a) ** 0.7
    d = np.maximum(0.0, u - a) / SR
    e *= np.exp(-d / max(1e-4, decay)) ** power
    return e


def env_adsr(dur, a=0.01, d=0.08, s=0.6, r=0.2):
    """attack-decay-sustain-release：柔和音（回血/提示音）用。"""
    n = _n(dur)
    na, nd, nr = int(SR * a), int(SR * d), int(SR * r)
    ns = max(0, n - na - nd - nr)
    e = np.concatenate([
        np.linspace(0.0, 1.0, max(1, na)),
        np.linspace(1.0, s, max(1, nd)),
        np.full(ns, s),
        np.linspace(s, 0.0, max(1, nr)),
    ])
    if e.size < n:
        e = np.pad(e, (0, n - e.size))
    return e[:n]


# ---------------------------------------------------------------- 组合


def at(x, offset):
    """把信号整体后移 offset 秒（前面补静音）。"""
    k = int(SR * offset)
    if k <= 0:
        return x
    return np.concatenate([np.zeros(k), x])


def mix(*parts):
    """等长对齐后相加。"""
    n = max(p.size for p in parts)
    out = np.zeros(n, dtype=np.float64)
    for p in parts:
        out[:p.size] += p
    return out


def reverb(x, wet=0.25, taps=((0.021, 0.40), (0.043, 0.28), (0.071, 0.18), (0.113, 0.10))):
    """多抽头延迟混响：没有卷积那么贵，但对 1 秒内的短音效足够。

    【注意尾部长度】每个抽头都会把信号往后拖，输出必须比输入长；
    这里先按最长抽头算好总长，再把干了音补零对齐 —— 直接 `out += at(x)` 会因为
    两段长度不同而广播失败（踩过）。
    """
    tail = int(SR * max(d for d, _ in taps)) if taps else 0
    out = np.zeros(x.size + tail, dtype=np.float64)
    out[:x.size] = x
    for dly, gain in taps:
        part = at(x, dly)
        # 用切片累加：`out += part` 是就地广播，长度不等会直接报错（踩过）。
        out[:part.size] += gain * wet * part
    return out


def norm(x, peak=0.9):
    """归一化 + 软削波，避免叠加后爆表（爆表在 wav 里是刺耳的方波失真）。"""
    m = float(np.max(np.abs(x))) if x.size else 0.0
    if m > 1e-9:
        x = x / m * peak
    return np.tanh(x * 1.15) / math.tanh(1.15)


# ---------------------------------------------------------------- 写盘


def save(name, x, peak=0.9, gain=1.0):
    """写盘。gain 是**归一化之后**的整体响度系数 —— 在 norm() 之前乘系数没用，
    因为 norm() 会按峰值重新归一到同一水平，系数会被抵消（踩过）。"""
    y = norm(x, peak) * gain
    pcm = np.clip(y * 32767.0, -32768, 32767).astype("<i2")
    path = os.path.join(OUT_DIR, name + ".wav")
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())
    print("  %-14s %5d samples  %5.2fs  %6.1f KB" % (
        name + ".wav", pcm.size, pcm.size / SR, os.path.getsize(path) / 1024.0))


# ================================================================ 音效
# 每个函数只负责「这个事件听起来应该是什么」，素材本身由上面的原语拼出来。


def card_play():
    """出牌：纸张划过 + 轻『啪』。纸张=带通噪声，啪=高频瞬态。"""
    dur = 0.34
    swipe = hp(lp(noise(dur, 1), 5200.0), 1100.0) * env_ad(dur, 0.025, 0.09)
    swipe *= 0.55
    tap = hp(noise(0.035, 2), 2000.0) * env_ad(0.035, 0.001, 0.007)
    ping = tone(2500, 0.02) * env_ad(0.02, 0.0005, 0.004)
    body = mix(swipe, at(tap * 0.8, 0.15), at(ping * 0.22, 0.152))
    return reverb(body, 0.16)


def deploy():
    """单位上场：低频落地（60->38Hz 滑音）+ 木质撞击（180Hz + 中频噪声）。"""
    land = sweep(62.0, 38.0, 0.30) * env_ad(0.30, 0.004, 0.075)
    knock = tone(182, 0.16) * env_ad(0.16, 0.001, 0.030)
    wood = hp(lp(noise(0.09, 3), 1500.0), 320.0) * env_ad(0.09, 0.001, 0.018)
    return reverb(mix(land * 0.85, knock * 0.45, wood * 0.5), 0.14)


def attack_hit():
    """攻击命中：高频冲击 + 低频『砰』。"""
    click = hp(noise(0.012, 4), 3000.0) * env_ad(0.012, 0.0005, 0.003)
    hitn = lp(noise(0.10, 5), 900.0) * env_ad(0.10, 0.001, 0.022)
    boom = sweep(120.0, 58.0, 0.24) * env_ad(0.24, 0.002, 0.055)
    return reverb(mix(click * 0.55, hitn * 0.7, boom * 0.8), 0.12)


def attack_slash():
    """斩击：高频『唰』——带通噪声的中心频率从 7kHz 扫到 1.6kHz。"""
    dur = 0.26
    u = np.linspace(0.0, 1.0, _n(dur))
    body = noise(dur, 6) * env_ad(dur, 0.008, 0.055)
    shape = np.sin(math.pi * np.clip(u * 1.15, 0.0, 1.0)) ** 1.2
    airy = hp(lp(body, 9000.0), 1800.0) * shape
    shrill = tone(5200, dur) * env_ad(dur, 0.004, 0.02) * 0.12
    return reverb(mix(airy * 0.9, shrill), 0.10)


def damage():
    """掉血：闷响。低频 + 低通噪声，没有高频，听感是『被打了一下但没穿透』。"""
    thud = sweep(150.0, 72.0, 0.24) * env_ad(0.24, 0.002, 0.05)
    mud = _fast_lp(noise(0.20, 7), 420.0) * env_ad(0.20, 0.002, 0.04)
    return reverb(mix(thud * 0.8, mud * 0.55), 0.10)


def heal():
    """回血：上行柔音。C5-E5-G5 三连，慢起音，带一点泛音闪。"""
    notes = [523.25, 659.25, 783.99]
    parts = []
    for i, f in enumerate(notes):
        d = 0.46
        v = (tone(f, d) + 0.28 * tone(f * 2.0, d)) * env_adsr(d, 0.05, 0.10, 0.45, 0.30)
        parts.append(at(v * (0.6 + 0.12 * i), 0.09 * i))
    shimmer = _fast_lp(noise(0.55, 8), 7000.0) * env_adsr(0.55, 0.15, 0.1, 0.25, 0.3) * 0.06
    return reverb(mix(*parts, shimmer), 0.22)


def shield():
    """加盾：清脆『叮』+ 余韵。两个非整数倍泛音让金属感更明显。"""
    d1 = (tone(1760, 0.55) + 0.5 * tone(2650, 0.55) + 0.22 * tone(3960, 0.55))
    d1 = d1 * env_ad(0.55, 0.002, 0.13)
    d2 = tone(3520, 0.30) * env_ad(0.30, 0.001, 0.05) * 0.25
    return reverb(mix(d1 * 0.55, at(d2, 0.004)), 0.30)


def shield_break():
    """破盾：玻璃碎裂。三簇高频噪声爆点 + 下落碎屑 + 一声闷底。"""
    shard = hp(noise(0.06, 9), 4200.0) * env_ad(0.06, 0.0005, 0.010)
    a = mix(shard * 0.8,
            at(hp(noise(0.05, 10), 5200.0) * env_ad(0.05, 0.0005, 0.008) * 0.7, 0.035),
            at(hp(noise(0.05, 11), 3600.0) * env_ad(0.05, 0.0005, 0.012) * 0.6, 0.072))
    dust = hp(noise(0.42, 12), 2600.0) * env_ad(0.42, 0.002, 0.09) * 0.35
    low = sweep(220.0, 90.0, 0.18) * env_ad(0.18, 0.002, 0.04) * 0.4
    return reverb(mix(a, dust, low), 0.20)


def death():
    """阵亡：下行低沉 + 消散。两个八度下滑，尾巴用高通噪声慢慢散掉。"""
    fall = mix(sweep(210.0, 46.0, 0.55, "tri"), sweep(105.0, 23.0, 0.62, "sine") * 0.5)
    fall = fall * env_adsr(0.62, 0.01, 0.20, 0.45, 0.35)
    dust = hp(noise(0.60, 13), 2200.0) * env_adsr(0.60, 0.10, 0.15, 0.30, 0.35) * 0.16
    return reverb(mix(fall * 0.85, dust), 0.26)


def reaction():
    """元素反应：爆裂 + 上行泛音。爆点之后叠一条 400->1600Hz 的谐波列。"""
    burst = _fast_lp(noise(0.20, 14), 3800.0) * env_ad(0.20, 0.001, 0.045)
    clap = hp(noise(0.05, 15), 2000.0) * env_ad(0.05, 0.0005, 0.010)
    rise = np.zeros(_n(0.62))
    for k, g in ((1, 1.0), (2, 0.45), (3, 0.25), (4, 0.12)):
        s = sweep(400.0 * k, 1600.0 * k, 0.62) * env_adsr(0.62, 0.12, 0.15, 0.4, 0.25) * g * 0.16
        rise += s
    return reverb(mix(burst * 0.7, clap * 0.5, rise), 0.24)


def turn_start():
    """回合开始：短促提示音。两个纯五度音，干净、不抢戏。"""
    a = tone(880, 0.28) * env_ad(0.28, 0.004, 0.06)
    b = tone(1320, 0.24) * env_ad(0.24, 0.004, 0.05)
    return reverb(mix(a * 0.5, at(b * 0.42, 0.075)), 0.22)


def turn_end():
    """结束回合：低沉收束。300->120Hz 下滑 + 一声软闷响，暗示『这一轮封箱』。"""
    fall = sweep(300.0, 120.0, 0.36, "tri") * env_adsr(0.36, 0.01, 0.12, 0.4, 0.2)
    thud = sweep(90.0, 55.0, 0.30) * env_ad(0.30, 0.003, 0.06)
    return reverb(mix(fall * 0.55, thud * 0.6), 0.16)


def hq_hit():
    """总部受击：重低音。45Hz 次低频 + 削波泛音，让它在小喇叭上也听得见。"""
    sub = sweep(70.0, 45.0, 0.75) * env_ad(0.75, 0.004, 0.22)
    sub = np.tanh(sub * 2.6) * 0.8
    rumble = _fast_lp(noise(0.70, 16), 180.0) * env_ad(0.70, 0.005, 0.16)
    crack = hp(noise(0.04, 17), 2500.0) * env_ad(0.04, 0.0005, 0.009)
    return reverb(mix(sub, rumble * 0.6, crack * 0.35), 0.22)


def win():
    """胜利：上行三音。C5-E5-G5-C6，钟琴音色 + 混响，最后一个音留得最长。

    【时长按 1.2s 硬上限倒推】最后一个音在 0.36s 起、0.68s 长，
    加 0.113s 混响尾巴正好 1.153s；再长就超出素材规格。
    """
    notes = [(523.25, 0.0, 0.52), (659.25, 0.12, 0.52), (783.99, 0.24, 0.54), (1046.5, 0.36, 0.68)]
    parts = []
    for f, off, d in notes:
        v = (tone(f, d) + 0.3 * tone(f * 2.0, d) + 0.1 * tone(f * 3.0, d))
        v = v * env_ad(d, 0.004, 0.15 if f > 1000 else 0.11)
        parts.append(at(v * 0.42, off))
    return reverb(mix(*parts), 0.30)


def lose():
    """失败：下行三音。G4-E4-C4（小三和弦下行），加低通让它发闷。"""
    notes = [(392.0, 0.0, 0.55), (329.63, 0.15, 0.55), (261.63, 0.30, 0.76)]
    parts = []
    for f, off, d in notes:
        v = (tone(f, d) + 0.28 * tone(f * 0.5, d))
        v = _fast_lp(v * env_ad(d, 0.01, 0.18), 1800.0)
        parts.append(at(v * 0.42, off))
    return reverb(mix(*parts), 0.28)


def button():
    """按钮点击：短促『嗒』。一个 1.2kHz 瞬态 + 一点噪声边。

    时长卡在 0.12s：再短（<0.1s）听起来像爆音而不是按钮，
    再长就会盖住下一次点击（用户连点时听感变成拖泥带水）。
    """
    tick = tone(1200, 0.12) * env_ad(0.12, 0.001, 0.020)
    edge = hp(noise(0.05, 18), 3000.0) * env_ad(0.05, 0.0003, 0.008)
    return reverb(mix(tick * 0.5, edge * 0.35), 0.08, taps=((0.012, 0.25),))


def error():
    """非法操作：低沉双短音。180Hz 方波两下，中间有 60ms 空隙，听感是『不行』。

    【为什么这个音效的响度系数压到 0.42】方波的 RMS 远高于正弦（同样峰值下约 3dB 以上），
    按峰值归一化的话这个音会比其它音效明显大声一截，连点时尤其吵。
    """
    def blip(off):
        v = tone(180, 0.11, "square") * env_adsr(0.11, 0.004, 0.03, 0.6, 0.045)
        return at(_fast_lp(v, 1400.0) * 0.34, off)
    return reverb(mix(blip(0.0), blip(0.155)), 0.12, taps=((0.03, 0.2),))


SOUNDS = [
    # (id, 合成函数, 整体响度系数)
    # 【为什么要这个系数】norm() 是按**峰值**归一的，于是「峰值高但很短的爆音」
    # 会比「持续 0.7s 的闷响」响得多。表里 <1 的值把过响的压下来，
    # 让 17 个音效在游戏里混在一起时没有哪个明显抢戏。
    ("card_play", card_play, 1.00), ("deploy", deploy, 0.90),
    ("attack_hit", attack_hit, 0.95), ("attack_slash", attack_slash, 0.72),
    ("damage", damage, 0.95), ("heal", heal, 0.82),
    ("shield", shield, 0.95), ("shield_break", shield_break, 1.00),
    ("death", death, 0.72), ("reaction", reaction, 0.95),
    ("turn_start", turn_start, 0.88), ("turn_end", turn_end, 0.82),
    ("hq_hit", hq_hit, 0.78), ("win", win, 0.85), ("lose", lose, 0.85),
    ("button", button, 1.00), ("error", error, 0.42),
]


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    print("[gen_sfx] %d 个音效 -> %s" % (len(SOUNDS), OUT_DIR))
    for name, fn, gain in SOUNDS:
        save(name, fn(), gain=gain)
    print("[gen_sfx] 完成：%d 个 wav" % len(SOUNDS))


if __name__ == "__main__":
    main()
