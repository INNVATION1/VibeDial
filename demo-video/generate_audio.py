#!/usr/bin/env python3
"""Generate realistic English neural TTS narration (edge-tts) + tactile mechanical SFX for VibeDial v2 demo video."""
from __future__ import annotations

import asyncio
import json
import math
import os
import re
import struct
import subprocess
import wave

import edge_tts

VOICE = "en-US-AndrewNeural"
RATE = "+4%"
PITCH = "+0Hz"

OUT_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "public", "audio")
os.makedirs(OUT_DIR, exist_ok=True)

SCENES = [
    {
        "id": "scene1_hook",
        "tts": "Stop locking your desk dial to a handful of static shortcuts. Meet VibeDial — an open-source, fully programmable 120-hertz spatial controller for AI coding.",
        "en": "Stop locking your desk dial to a handful of static shortcuts. Meet VibeDial — an open-source, fully programmable 120Hz spatial controller for AI coding.",
        "zh": "别再把桌面旋钮锁死在几个固定快捷键里。欢迎来到 VibeDial——开源、完全可编排的 120Hz AI 编程空间控制器。",
        "pad_after": 0.55,
    },
    {
        "id": "scene2_spatial",
        "tts": "Unlike generic macro pads, VibeDial understands your IDE's live UI structure. Glide a 120-hertz spring ring across nested model menus, surf offscreen sessions, or scroll chat history with trackpad-grade inertia.",
        "en": "Unlike generic macro pads, VibeDial understands your IDE's live UI structure. Glide a 120Hz spring ring across nested model menus, surf offscreen sessions, or scroll chat history with trackpad-grade inertia.",
        "zh": "不同于普通改键器，VibeDial 直接读懂 AI 编程客户端的界面结构：120Hz 弹簧光环直达多级模型菜单、自动翻滚全部会话，还能以触控板级惯性浏览上下文。",
        "pad_after": 0.65,
    },
    {
        "id": "scene3_profiles",
        "tts": "Best of all, nothing is hardcoded. In native SwiftUI, map every button's short press, long press, hold threshold, dial feel, and ring color — then save unlimited profiles and switch workflows in one click.",
        "en": "Best of all, nothing is hardcoded. In native SwiftUI, map every button's short press, long press, hold threshold, dial feel, and ring color — then save unlimited profiles and switch workflows in one click.",
        "zh": "最重要的是，一切皆可自由编排。在原生 SwiftUI 面板里自定义每颗按键的短按、长按、阈值、滚轮手感与光环配色，保存多套场景方案一键切换。",
        "pad_after": 0.65,
    },
    {
        "id": "scene4_workflows",
        "tts": "Writing code? Hold to dictate, wipe bad transcripts in half a second, and fire CJK-safe slash commands. Switch to Review mode, and the exact same dial becomes a tactile approve, reject, and abort console.",
        "en": "Writing code? Hold to dictate, wipe bad transcripts in half a second, and fire CJK-safe slash commands. Switch to Review mode, and the exact same dial becomes a tactile approve, reject, and abort console.",
        "zh": "写代码时，它是按住说话、半秒清空重说与免疫中文输入法的斜杠命令台；切到评审方案，同一颗旋钮瞬间化身步骤批准、拒绝与中止控制台。",
        "pad_after": 0.60,
    },
    {
        "id": "scene5_ecosystem",
        "tts": "Power users can hack config-dot-JSON directly with instant zero-restart hot-reload. And with the open IDEAdapter protocol, adding Cursor, Claude Code, VS Code, or Zed takes just one Swift file.",
        "en": "Power users can hack config.json directly with instant zero-restart hot-reload. And with the open IDEAdapter protocol, adding Cursor, Claude Code, VS Code, or Zed takes just one Swift file.",
        "zh": "极客玩家还可以直接编辑本地 config.json，保存即刻零重启热重载；基于开放的 IDEAdapter 协议，扩展 Cursor、Claude Code、VS Code 或 Zed 只需一个 Swift 文件。",
        "pad_after": 0.60,
    },
    {
        "id": "scene6_outro",
        "tts": "Pure native Swift, zero dependencies, 100 percent local, and MIT open source. Build your own AI coding control surface — star VibeDial on GitHub.",
        "en": "Pure native Swift, zero dependencies, 100% local, and MIT open source. Build your own AI coding control surface — star VibeDial on GitHub.",
        "zh": "纯原生 Swift，零第三方依赖，完全本地离线且 MIT 开源。打造专属于你的 AI 编程物理控制台——欢迎在 GitHub 点亮 Star。",
        "pad_after": 1.40,
    },
]


def get_duration_afinfo(path: str) -> float:
    out = subprocess.check_output(["afinfo", path], text=True)
    m = re.search(r"estimated duration:\s*([0-9.]+)\s*sec", out)
    if not m:
        raise RuntimeError(f"Could not parse duration from afinfo for {path}")
    return float(m.group(1))


def write_wav(path: str, samples: list[float], sample_rate: int = 44100) -> None:
    with wave.open(path, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sample_rate)
        data = bytearray()
        for s in samples:
            v = max(-1.0, min(1.0, s))
            data += struct.pack("<h", int(v * 32767))
        wf.writeframes(data)


def generate_sfx() -> None:
    sr = 44100

    # 1. Crisp mechanical rotary detent click (~32ms)
    n = int(sr * 0.032)
    detent = []
    for i in range(n):
        t = i / sr
        env = math.exp(-t * 190.0)
        sig = (
            0.55 * math.sin(2 * math.pi * 2400 * t)
            + 0.35 * math.sin(2 * math.pi * 4300 * t)
            + 0.25 * math.sin(2 * math.pi * 880 * t) * math.exp(-t * 80)
        )
        detent.append(sig * env * 0.55)
    write_wav(os.path.join(OUT_DIR, "sfx_detent.wav"), detent, sr)

    # 2. Tactile mechanical key switch press ("thock", ~75ms)
    n = int(sr * 0.075)
    key = []
    for i in range(n):
        t = i / sr
        env = math.exp(-t * 85.0)
        sig = (
            0.65 * math.sin(2 * math.pi * 320 * t * math.exp(-t * 6))
            + 0.30 * math.sin(2 * math.pi * 1650 * t) * math.exp(-t * 120)
        )
        key.append(sig * env * 0.65)
    write_wav(os.path.join(OUT_DIR, "sfx_click.wav"), key, sr)

    # 3. Clean crystalline chime for drill-in / confirm / profile switch (~240ms)
    n = int(sr * 0.24)
    chime = []
    for i in range(n):
        t = i / sr
        attack = min(1.0, t / 0.008)
        env = attack * math.exp(-t * 14.0)
        sig = 0.6 * math.sin(2 * math.pi * 880 * t) + 0.4 * math.sin(2 * math.pi * 1318.5 * t)
        chime.append(sig * env * 0.35)
    write_wav(os.path.join(OUT_DIR, "sfx_chime.wav"), chime, sr)

    # 4. Soft downward sweep for wipe / clear input (~200ms)
    n = int(sr * 0.20)
    wipe = []
    phase = 0.0
    for i in range(n):
        t = i / sr
        freq = 680.0 * math.exp(-t * 7.0) + 160.0
        phase += 2 * math.pi * freq / sr
        env = min(1.0, t / 0.01) * math.exp(-t * 14.0)
        wipe.append(math.sin(phase) * env * 0.42)
    write_wav(os.path.join(OUT_DIR, "sfx_wipe.wav"), wipe, sr)

    # 5. Subtle warm ambient studio pad bed (48s loopable, very quiet so voiceover shines)
    dur = 48.0
    n = int(sr * dur)
    pad = []
    freqs = [(110.0, 0.35), (164.81, 0.25), (246.94, 0.16), (261.63, 0.14), (392.0, 0.08)]
    for i in range(n):
        t = i / sr
        fade_in = min(1.0, t / 1.8)
        fade_out = min(1.0, (dur - t) / 2.2)
        lfo = 0.85 + 0.15 * math.sin(2 * math.pi * 0.18 * t)
        val = 0.0
        for f, amp in freqs:
            val += amp * math.sin(2 * math.pi * f * t + 0.2 * math.sin(2 * math.pi * 0.07 * t))
        pad.append(val * fade_in * fade_out * lfo * 0.14)
    write_wav(os.path.join(OUT_DIR, "bgm_ambient.wav"), pad, sr)


async def generate_tts() -> tuple[list[dict], int]:
    manifest = []
    fps = 30
    cursor_frame = 8  # 0.27s crisp intro beat
    for sc in SCENES:
        out_mp3 = os.path.join(OUT_DIR, f"{sc['id']}.mp3")
        comm = edge_tts.Communicate(sc["tts"], voice=VOICE, rate=RATE, pitch=PITCH)
        await comm.save(out_mp3)
        dur = get_duration_afinfo(out_mp3)
        total_sec = dur + sc["pad_after"]
        dur_frames = int(math.ceil(total_sec * fps))
        manifest.append(
            {
                "id": sc["id"],
                "en": sc["en"],
                "zh": sc["zh"],
                "audioFile": f"audio/{sc['id']}.mp3",
                "audioDurationSec": round(dur, 3),
                "startFrame": cursor_frame,
                "durationFrames": dur_frames,
            }
        )
        print(f"Generated {sc['id']}: speech={dur:.2f}s, scene={dur_frames} frames ({total_sec:.2f}s)")
        cursor_frame += dur_frames
    return manifest, cursor_frame


async def main() -> None:
    print("Synthesizing tactile SFX & ambient pad...")
    generate_sfx()
    print(f"Synthesizing English neural TTS voiceover ({VOICE}) via edge-tts...")
    manifest, total_frames = await generate_tts()
    out_json = os.path.join(os.path.dirname(os.path.abspath(__file__)), "src", "audioManifest.json")
    os.makedirs(os.path.dirname(out_json), exist_ok=True)
    with open(out_json, "w", encoding="utf-8") as f:
        json.dump(
            {"fps": 30, "totalFrames": total_frames, "voice": VOICE, "scenes": manifest},
            f,
            indent=2,
            ensure_ascii=False,
        )
    print(f"Done! Total video length: {total_frames} frames ({total_frames / 30:.2f}s)")
    print(f"Manifest written to: {out_json}")


if __name__ == "__main__":
    asyncio.run(main())
