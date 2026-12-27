import React from "react";
import { AbsoluteFill, Audio, Sequence, interpolate, spring, staticFile, useCurrentFrame, useVideoConfig } from "remotion";
import manifest from "./audioManifest.json";
import { HardwareDevice, HardwareKeyLabels, HardwareState } from "./HardwareDevice";
import {
  BOTTOM_BAR_RECTS,
  HISTORY_VIEWPORT_RECT,
  IDEMockup,
  IDEState,
  RingRect,
  l2ModelItemRect,
  l3EffortItemRect,
  sidebarItemRect,
} from "./IDEMockup";
import { EcosystemHotReloadScene, OutroScene, ProfileConfiguratorScene } from "./SettingsShowcase";

type SceneMeta = (typeof manifest.scenes)[number];

interface KeyframeRect {
  frame: number;
  x: number;
  y: number;
  w: number;
  h: number;
  color: string;
  fillOpacity?: number;
}

function springRect(keyframes: KeyframeRect[], localFrame: number, fps: number): RingRect {
  if (keyframes.length === 0 || localFrame < keyframes[0].frame) {
    return { x: 0, y: 0, w: 0, h: 0, color: "#3B82F6", opacity: 0 };
  }
  let x = keyframes[0].x;
  let y = keyframes[0].y;
  let w = keyframes[0].w;
  let h = keyframes[0].h;
  let color = keyframes[0].color;
  let fillOpacity = keyframes[0].fillOpacity ?? 0.13;

  for (let i = 1; i < keyframes.length; i++) {
    const prev = keyframes[i - 1];
    const curr = keyframes[i];
    if (localFrame >= curr.frame) {
      const p = spring({
        frame: localFrame - curr.frame,
        fps,
        config: { stiffness: 360, damping: 32, mass: 0.55 },
      });
      x = x + (curr.x - prev.x) * p;
      y = y + (curr.y - prev.y) * p;
      w = w + (curr.w - prev.w) * p;
      h = h + (curr.h - prev.h) * p;
      color = curr.color;
      fillOpacity = curr.fillOpacity ?? 0.13;
    }
  }
  const fadeIn = interpolate(localFrame, [keyframes[0].frame, keyframes[0].frame + 7], [0, 1], {
    extrapolateLeft: "clamp",
    extrapolateRight: "clamp",
  });
  return { x, y, w, h, color, opacity: fadeIn, fillOpacity };
}

function springScalar(stops: Array<{ frame: number; value: number }>, localFrame: number, fps: number): number {
  if (stops.length === 0) return 0;
  let val = stops[0].value;
  for (let i = 1; i < stops.length; i++) {
    if (localFrame >= stops[i].frame) {
      const p = spring({
        frame: localFrame - stops[i].frame,
        fps,
        config: { stiffness: 280, damping: 28, mass: 0.65 },
      });
      val = val + (stops[i].value - stops[i - 1].value) * p;
    }
  }
  return val;
}

const HERO_MORPH_PROFILES: Array<{
  tag: string;
  color: string;
  labels: HardwareKeyLabels;
}> = [
  {
    tag: "PROFILE · VIBE CODING",
    color: "#3B82F6",
    labels: {
      mic: ["Push-to-Talk", "HOLD"],
      confirm: ["Enter · History", "0.45s HOLD"],
      reject: ["/btw · /swarm", "1.0s HOLD"],
    },
  },
  {
    tag: "PROFILE · DEEP PLANNING",
    color: "#A855F7",
    labels: {
      mic: ["Push-to-Talk", "HOLD"],
      confirm: ["Enter · History", "0.45s HOLD"],
      reject: ["/plan · /grill-me", "1.0s HOLD"],
    },
  },
  {
    tag: "PROFILE · CODE REVIEW",
    color: "#22C55E",
    labels: {
      mic: ["Talk · Mute", "0.8s HOLD"],
      confirm: ["Approve (⌥↩)", "HOLD ENTER"],
      reject: ["Reject · Abort", "⌥⇧⌫ / ⌃C"],
    },
  },
];

export const VibeDialVideo: React.FC = () => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();

  const scenes: SceneMeta[] = manifest.scenes;
  const s1 = scenes[0]; // Hook
  const s2 = scenes[1]; // 120Hz UI-Aware Spatial Engine (L1->L2->L3 + Sidebar + History Inertia)
  const s3 = scenes[2]; // HERO: Visual Configurator & Multi-Profile Morphing
  const s4 = scenes[3]; // One Dial, Every Flow (Vibe Coding -> Switch -> Code Review)
  const s5 = scenes[4]; // Live JSON Hot-Reload + Open IDEAdapter
  const s6 = scenes[5]; // Cinematic Open-Source Outro

  const activeScene =
    scenes.find((sc) => frame >= sc.startFrame && frame < sc.startFrame + sc.durationFrames) ??
    scenes[scenes.length - 1];
  const sceneIdx = scenes.indexOf(activeScene);
  const localFrame = Math.max(0, frame - activeScene.startFrame);

  const chapterMeta = [
    { tag: "00 · INTRO", color: "#3B82F6" },
    { tag: "01 · 120HZ UI-AWARE ENGINE", color: "#EC4899" },
    { tag: "02 · COMPOSE YOUR OWN WORKFLOW", color: "#A855F7" },
    { tag: "03 · ONE DIAL, EVERY FLOW", color: "#22C55E" },
    { tag: "04 · LIVE JSON HOT-RELOAD & ADAPTERS", color: "#14B8A6" },
    { tag: "05 · OPEN SOURCE ON GITHUB", color: "#6366F1" },
  ][sceneIdx] ?? { tag: "VIBEDIAL", color: "#3B82F6" };

  // Frame-accurate tactile mechanical SFX events
  const sfxEvents: Array<{ frame: number; file: string; volume: number }> = [];
  const addSfx = (scene: SceneMeta, frac: number, file: string, volume = 0.45) => {
    sfxEvents.push({ frame: scene.startFrame + Math.floor(scene.durationFrames * frac), file, volume });
  };

  // Scene 2 SFX: L1->L2->L3 + Sidebar detents + 120Hz History Inertia scroll
  addSfx(s2, 0.04, "audio/sfx_click.wav", 0.48);
  addSfx(s2, 0.12, "audio/sfx_detent.wav", 0.52);
  addSfx(s2, 0.20, "audio/sfx_chime.wav", 0.34);
  addSfx(s2, 0.28, "audio/sfx_detent.wav", 0.52);
  addSfx(s2, 0.39, "audio/sfx_click.wav", 0.48);
  [0.45, 0.50, 0.56, 0.61].forEach((f) => addSfx(s2, f, "audio/sfx_detent.wav", 0.5));
  addSfx(s2, 0.69, "audio/sfx_chime.wav", 0.36);
  [0.75, 0.80, 0.85, 0.90].forEach((f) => addSfx(s2, f, "audio/sfx_detent.wav", 0.46));

  // Scene 3 SFX: Live profile clicks inside SwiftUI Configurator
  addSfx(s3, 0.34, "audio/sfx_click.wav", 0.5);
  addSfx(s3, 0.35, "audio/sfx_chime.wav", 0.38);
  addSfx(s3, 0.67, "audio/sfx_click.wav", 0.5);
  addSfx(s3, 0.68, "audio/sfx_chime.wav", 0.38);

  // Scene 4 SFX: PTT + Wipe + Slash -> Profile Switch -> Step Approve!
  addSfx(s4, 0.04, "audio/sfx_click.wav", 0.45);
  addSfx(s4, 0.25, "audio/sfx_wipe.wav", 0.56);
  addSfx(s4, 0.36, "audio/sfx_click.wav", 0.48);
  addSfx(s4, 0.38, "audio/sfx_chime.wav", 0.36);
  addSfx(s4, 0.53, "audio/sfx_chime.wav", 0.44);
  addSfx(s4, 0.76, "audio/sfx_click.wav", 0.52);
  addSfx(s4, 0.78, "audio/sfx_chime.wav", 0.46);

  // Scene 5 SFX: Cmd+S Hot-Reload chime
  addSfx(s5, 0.42, "audio/sfx_chime.wav", 0.44);

  // Compute interactive IDE + Hardware states for Scene 2 and Scene 4
  const computeStageState = (): { ide: IDEState; hw: HardwareState } => {
    const baseIDE: IDEState = {
      sidebarScrollY: 132,
      chatScrollOffsetY: 0,
      activeSessionIdx: 11,
      profileBadge: { name: "Vibe Coding", color: "#3B82F6" },
      composerText: "",
      composerFocused: true,
      isRecording: false,
      imeActive: false,
      l2ModelMenuOpen: false,
      l2HighlightedIdx: 0,
      l3EffortMenuOpen: false,
      l3HighlightedIdx: 0,
      selectedModelLabel: "Gemini 4 Neon · XHigh",
      agentRunningCard: false,
      ring: { x: 0, y: 0, w: 0, h: 0, color: "#3B82F6", opacity: 0 },
    };
    const baseHW: HardwareState = {
      dialAngleDeg: 0,
      dialPressed: false,
      dialHoldProgress: 0,
      micPressed: false,
      micLedBlinking: false,
      confirmPressed: false,
      confirmHoldProgress: 0,
      rejectPressed: false,
      rejectHoldProgress: 0,
      accentColor: chapterMeta.color,
      keyLabels: HERO_MORPH_PROFILES[0].labels,
    };

    // === SCENE 2: 3-Beat 120Hz UI-Aware Engine Montage ===
    // Beat A (0..38%): L1 -> L2 -> L3 Pink Spring Ring
    // Beat B (38..67%): Sidebar Offscreen Auto-Scroll to Automations
    // Beat C (67..100%): 120Hz Inertial History Reading (Transparent-Center Amber Viewport Glow!)
    if (sceneIdx === 1) {
      const D = s2.durationFrames;
      const f = localFrame;

      const tL1 = Math.floor(D * 0.04);
      const tL2 = Math.floor(D * 0.12);
      const tL3 = Math.floor(D * 0.21);
      const tL3High = Math.floor(D * 0.28);

      const tSide = Math.floor(D * 0.39);
      const tSide1 = Math.floor(D * 0.45);
      const tSide2 = Math.floor(D * 0.51);
      const tSide3 = Math.floor(D * 0.57);
      const tSideAuto = Math.floor(D * 0.62);

      const tHistEnter = Math.floor(D * 0.69);
      const tScroll1 = Math.floor(D * 0.75);
      const tScroll2 = Math.floor(D * 0.81);
      const tScroll3 = Math.floor(D * 0.87);

      // Beat A: L1 -> L2 -> L3
      if (f < tSide) {
        const l2Open = f >= tL2;
        const l3Open = f >= tL3;
        const l2Idx = f >= tL3 ? 2 : 1;
        const l3Idx = f >= tL3High ? 3 : 1;

        const ring = springRect(
          [
            { frame: tL1, ...BOTTOM_BAR_RECTS[1], color: "#3B82F6" },
            { frame: tL2, ...l2ModelItemRect(1), color: "#6366F1" },
            { frame: Math.floor(D * 0.16), ...l2ModelItemRect(2), color: "#6366F1" },
            { frame: tL3, ...l3EffortItemRect(2, 1), color: "#EC4899" },
            { frame: tL3High, ...l3EffortItemRect(2, 3), color: "#EC4899" },
          ],
          f,
          fps
        );

        const angle = springScalar(
          [
            { frame: 0, value: 0 },
            { frame: tL2, value: 28 },
            { frame: tL3, value: 64 },
            { frame: tL3High, value: 112 },
          ],
          f,
          fps
        );

        const color = f >= tL3 ? "#EC4899" : f >= tL2 ? "#6366F1" : "#3B82F6";
        return {
          ide: {
            ...baseIDE,
            l2ModelMenuOpen: l2Open,
            l2HighlightedIdx: l2Idx,
            l3EffortMenuOpen: l3Open,
            l3HighlightedIdx: l3Idx,
            ring,
            hudPill: {
              text:
                f >= tL3
                  ? "📑 L3 · Thinking Effort › XHigh (120Hz Spring)"
                  : f >= tL2
                  ? "📑 L2 · Model Picker › Gemini 4 Helium ›"
                  : "🎛 L1 · Composer Bar › Select Model",
              color,
              opacity: f >= tL1 ? 1 : 0,
            },
          },
          hw: {
            ...baseHW,
            dialAngleDeg: angle,
            dialPressed: (f >= tL1 && f < tL1 + 7) || (f >= tL3 && f < tL3 + 7),
            accentColor: color,
            gestureBadge: "120HZ SPRING · NESTED MENUS",
            gestureSub: "L1 Bar → L2 Models → L3 Thinking Effort",
          },
        };
      }

      // Beat B: Full Sidebar Surfing
      if (f < tHistEnter) {
        const scrollY = springScalar(
          [
            { frame: tSide, value: 132 },
            { frame: tSide2, value: 55 },
            { frame: tSide3, value: 0 },
          ],
          f,
          fps
        );
        const ring = springRect(
          [
            { frame: tSide, ...sidebarItemRect(11, 132), color: "#14B8A6" },
            { frame: tSide1, ...sidebarItemRect(8, 132), color: "#14B8A6" },
            { frame: tSide2, ...sidebarItemRect(4, 55), color: "#14B8A6" },
            { frame: tSide3, ...sidebarItemRect(2, 0), color: "#14B8A6" },
            { frame: tSideAuto, ...sidebarItemRect(1, 0), color: "#14B8A6" },
          ],
          f,
          fps
        );
        const angle = springScalar(
          [
            { frame: tSide, value: 112 },
            { frame: tSide1, value: 78 },
            { frame: tSide2, value: 40 },
            { frame: tSide3, value: 0 },
            { frame: tSideAuto, value: -34 },
          ],
          f,
          fps
        );
        return {
          ide: {
            ...baseIDE,
            sidebarScrollY: scrollY,
            ring,
            hudPill: {
              text: f >= tSideAuto ? "📂 Sidebar (2/13) · Automations" : "📂 Sidebar · Auto-Scrolling Offscreen Sessions",
              color: "#14B8A6",
              opacity: 1,
            },
          },
          hw: {
            ...baseHW,
            dialAngleDeg: angle,
            dialPressed: f >= tSide && f < tSide + 7,
            accentColor: "#14B8A6",
            gestureBadge: "OFFSCREEN SIDEBAR SURFING",
            gestureSub: "Auto-scrolls every chat & top nav button",
          },
        };
      }

      // Beat C: 120Hz Inertial History Reading (NEW FEATURE SHOWCASE!)
      const chatScroll = springScalar(
        [
          { frame: tHistEnter, value: 0 },
          { frame: tScroll1, value: 95 },
          { frame: tScroll2, value: 190 },
          { frame: tScroll3, value: 255 },
        ],
        f,
        fps
      );
      const angle = springScalar(
        [
          { frame: tHistEnter, value: -34 },
          { frame: tScroll1, value: -72 },
          { frame: tScroll2, value: -116 },
          { frame: tScroll3, value: -165 },
        ],
        f,
        fps
      );
      const holdProg =
        f >= tHistEnter - 12 && f < tHistEnter
          ? (f - (tHistEnter - 12)) / 12
          : f >= tHistEnter && f < tHistEnter + 8
          ? 1
          : 0;

      const vpRing = springRect(
        [{ frame: tHistEnter, ...HISTORY_VIEWPORT_RECT, color: "#F59E0B", fillOpacity: 0 }],
        f,
        fps
      );

      return {
        ide: {
          ...baseIDE,
          sidebarScrollY: 132,
          chatScrollOffsetY: chatScroll,
          composerFocused: false,
          ring: vpRing,
          hudPill: {
            text: "📜 History Reading · 120Hz Inertial Scroll (Zero Trackpad)",
            color: "#F59E0B",
            opacity: 1,
          },
        },
        hw: {
          ...baseHW,
          dialAngleDeg: angle,
          confirmPressed: f >= tHistEnter && f < tHistEnter + 10,
          confirmHoldProgress: holdProg,
          accentColor: "#F59E0B",
          gestureBadge: "120HZ INERTIAL HISTORY SCROLL",
          gestureSub: "Slow turn to read · fast spin to glide",
        },
      };
    }

    // === SCENE 4: One Dial, Every Flow (Vibe Coding -> Switch -> Code Review) ===
    if (sceneIdx === 3) {
      const D = s4.durationFrames;
      const f = localFrame;

      const tMicDown = Math.floor(D * 0.04);
      const tMicUp = Math.floor(D * 0.18);
      const tWipeStart = Math.floor(D * 0.20);
      const tWipeFire = Math.floor(D * 0.26);
      const tSlash = Math.floor(D * 0.36);

      const tSwitch = Math.floor(D * 0.53);
      const tApprovePress = Math.floor(D * 0.76);

      // Half 1: Voice Coding Profile (PTT + Wipe + CJK-safe Slash)
      if (f < tSwitch) {
        const badText = "帮我订一份红烧肉的缓存中间件";
        const slashText = "并行审计认证中间件与单元测试";

        let composerText = "";
        if (f >= tMicDown && f < tWipeFire) {
          const n = Math.floor(
            interpolate(f, [tMicDown + 4, tMicUp], [0, badText.length], {
              extrapolateLeft: "clamp",
              extrapolateRight: "clamp",
            })
          );
          composerText = badText.slice(0, n);
        } else if (f >= tSlash + 6) {
          const n = Math.floor(
            interpolate(f, [tSlash + 6, tSwitch - 10], [0, slashText.length], {
              extrapolateLeft: "clamp",
              extrapolateRight: "clamp",
            })
          );
          composerText = slashText.slice(0, n);
        }

        const isRec = f >= tMicDown && f < tMicUp;
        const dialHolding = f >= tWipeStart && f < tWipeFire + 5;
        const holdProg =
          f >= tWipeStart && f <= tWipeFire
            ? (f - tWipeStart) / Math.max(1, tWipeFire - tWipeStart)
            : 0;
        const slashFired = f >= tSlash;

        const accent = slashFired ? "#F97316" : dialHolding ? "#EF4444" : "#3B82F6";
        return {
          ide: {
            ...baseIDE,
            profileBadge: { name: "Vibe Coding", color: "#3B82F6" },
            composerText,
            composerSlashBadge: slashFired ? { text: "/swarm", color: "#F97316" } : undefined,
            composerFlashSelect: f >= tWipeFire - 4 && f < tWipeFire + 3,
            isRecording: isRec,
            imeActive: slashFired,
            hudPill: {
              text: slashFired
                ? "⚡ CJK-Safe Slash Injected · /swarm "
                : f >= tWipeFire
                ? "🗑 Safe Input Wipe (⌘A+⌫)"
                : isRec
                ? "🎙 Push-to-Talk Recording…"
                : "🎙 Vibe Coding Profile Active",
              color: accent,
              opacity: 1,
            },
          },
          hw: {
            ...baseHW,
            micPressed: isRec,
            micLedBlinking: isRec,
            dialPressed: dialHolding,
            dialHoldProgress: holdProg,
            rejectPressed: f >= tSlash && f < tSlash + 10,
            accentColor: accent,
            keyLabels: HERO_MORPH_PROFILES[0].labels,
            profileTag: { label: "PROFILE · VIBE CODING", color: "#3B82F6" },
            gestureBadge: slashFired
              ? "CJK-SAFE SLASH INJECT"
              : dialHolding
              ? "HOLD 0.55s · SAFE WIPE"
              : "PUSH-TO-TALK VOICE",
            gestureSub: "Voice + wipe + custom slash workflow",
          },
        };
      }

      // Half 2: Switched to Code Review Profile -> Tactile Step Approval!
      const approved = f >= tApprovePress + 4;
      const switchingBanner = f < tSwitch + 28;
      const accent = approved ? "#22C55E" : switchingBanner ? "#A855F7" : "#F59E0B";

      return {
        ide: {
          ...baseIDE,
          profileBadge: { name: "Code Review", color: "#22C55E" },
          approvalCard: {
            command: "swift test --filter VibeDialCoreTests",
            detail: approved
              ? "All 24 tests passed in 0.42s — ready to merge."
              : "Agent requests permission to run verification suite in workspace.",
            status: approved ? "approved" : "pending",
          },
          hudPill: {
            text: switchingBanner
              ? "🎛 Profile Switched → Code Review"
              : approved
              ? "✅ Step Approved (⌥↩)"
              : "🛡 Review Profile · Tap Confirm to Approve · Reject / Abort Ready",
            color: accent,
            opacity: 1,
          },
        },
        hw: {
          ...baseHW,
          confirmPressed: f >= tApprovePress && f < tApprovePress + 12,
          accentColor: accent,
          keyLabels: HERO_MORPH_PROFILES[2].labels,
          profileTag: { label: "PROFILE · CODE REVIEW", color: "#22C55E" },
          gestureBadge: switchingBanner
            ? "ONE-CLICK PROFILE SWITCH"
            : approved
            ? "STEP APPROVED (⌥↩)"
            : "TACTILE APPROVE / REJECT DECK",
          gestureSub: "Exact same hardware · totally new controls",
        },
      };
    }

    return { ide: baseIDE, hw: baseHW };
  };

  const stage = computeStageState();
  const overallProgress = frame / manifest.totalFrames;

  // Scene 1 Hero Intro: dynamically morph hardware profile labels every ~3.2s!
  const s1Enter = spring({ frame: Math.max(0, frame - s1.startFrame), fps, config: { damping: 20, stiffness: 140 } });
  const s1Spin = frame * 1.15;
  const s1MorphIdx = Math.floor(localFrame / Math.max(1, Math.floor(s1.durationFrames / 3))) % 3;
  const s1Morph = HERO_MORPH_PROFILES[s1MorphIdx];

  return (
    <AbsoluteFill
      style={{
        background: "radial-gradient(ellipse at 30% 18%, #151C30 0%, #090C14 55%, #05070C 100%)",
        fontFamily: '-apple-system, BlinkMacSystemFont, "SF Pro Display", "PingFang SC", sans-serif',
        overflow: "hidden",
      }}
    >
      {/* Dynamic Studio Glow */}
      <div
        style={{
          position: "absolute",
          top: -180,
          right: -120,
          width: 820,
          height: 820,
          borderRadius: "50%",
          background: `radial-gradient(circle, ${chapterMeta.color}24 0%, transparent 68%)`,
        }}
      />

      {/* Subtle Grid */}
      <div
        style={{
          position: "absolute",
          inset: 0,
          backgroundImage:
            "linear-gradient(rgba(255,255,255,0.024) 1px, transparent 1px), linear-gradient(90deg, rgba(255,255,255,0.024) 1px, transparent 1px)",
          backgroundSize: "64px 64px",
          maskImage: "radial-gradient(ellipse at center, black 35%, transparent 88%)",
        }}
      />

      {/* Ambient Pad */}
      <Audio src={staticFile("audio/bgm_ambient.wav")} loop volume={0.30} />

      {/* Frame-Synced English Neural Voiceover */}
      {scenes.map((sc) => (
        <Sequence key={sc.id} from={sc.startFrame} durationInFrames={sc.durationFrames}>
          <Audio src={staticFile(sc.audioFile)} volume={1.0} />
        </Sequence>
      ))}

      {/* Tactile Mechanical Dial & Switch SFX */}
      {sfxEvents.map((ev, idx) => (
        <Sequence key={idx} from={ev.frame} durationInFrames={30}>
          <Audio src={staticFile(ev.file)} volume={ev.volume} />
        </Sequence>
      ))}

      {/* Top Studio Header Bar */}
      <div
        style={{
          position: "absolute",
          top: 24,
          left: 56,
          right: 56,
          height: 44,
          display: "flex",
          alignItems: "center",
          justifyContent: "space-between",
          zIndex: 40,
        }}
      >
        <div style={{ display: "flex", alignItems: "center", gap: 12 }}>
          <div
            style={{
              width: 28,
              height: 28,
              borderRadius: 8,
              background: `linear-gradient(135deg, ${chapterMeta.color}, #3B82F6)`,
              display: "flex",
              alignItems: "center",
              justifyContent: "center",
              fontSize: 12,
              fontWeight: 800,
              color: "#FFF",
              boxShadow: `0 0 16px ${chapterMeta.color}66`,
            }}
          >
            VD
          </div>
          <span style={{ fontSize: 18, fontWeight: 750, color: "#F8FAFC", letterSpacing: -0.3 }}>
            VibeDial
          </span>
          <span style={{ fontSize: 13, color: "#64748B", fontWeight: 500 }}>
            Programmable 120Hz Spatial Controller for AI Coding
          </span>
        </div>

        <div style={{ display: "flex", alignItems: "center", gap: 16 }}>
          <div
            style={{
              padding: "5px 14px",
              borderRadius: 999,
              background: `${chapterMeta.color}1E`,
              border: `1px solid ${chapterMeta.color}66`,
              fontSize: 12.5,
              fontWeight: 700,
              color: "#E2E8F0",
              letterSpacing: 0.7,
            }}
          >
            {chapterMeta.tag}
          </div>
          <div
            style={{
              width: 140,
              height: 5,
              borderRadius: 3,
              background: "rgba(255,255,255,0.10)",
              overflow: "hidden",
            }}
          >
            <div
              style={{
                width: `${Math.min(100, overallProgress * 100)}%`,
                height: "100%",
                background: `linear-gradient(90deg, #14B8A6, ${chapterMeta.color})`,
              }}
            />
          </div>
        </div>
      </div>

      {/* Main Content Stage (y = 84 .. 890) */}
      <div
        style={{
          position: "absolute",
          top: 84,
          left: 56,
          right: 56,
          height: 806,
          display: "flex",
          alignItems: "center",
          justifyContent: "center",
        }}
      >
        {sceneIdx === 0 ? (
          /* === SCENE 1: PROGRAMMABLE-FIRST HERO INTRO === */
          <div
            style={{
              width: "100%",
              height: "100%",
              display: "flex",
              alignItems: "center",
              justifyContent: "center",
              gap: 92,
              opacity: s1Enter,
              transform: `translateY(${(1 - s1Enter) * 26}px)`,
            }}
          >
            <div style={{ maxWidth: 840 }}>
              <div
                style={{
                  display: "inline-flex",
                  alignItems: "center",
                  gap: 8,
                  padding: "6px 14px",
                  borderRadius: 999,
                  background: `${s1Morph.color}22`,
                  border: `1px solid ${s1Morph.color}66`,
                  color: "#E2E8F0",
                  fontSize: 14,
                  fontWeight: 650,
                  marginBottom: 22,
                }}
              >
                <span style={{ color: s1Morph.color }}>●</span> Open-Source · Pure Native Swift · Zero Hardcoding
              </div>
              <div
                style={{
                  fontSize: 92,
                  fontWeight: 850,
                  letterSpacing: -3.2,
                  lineHeight: 1.03,
                  background: "linear-gradient(135deg, #FFFFFF 0%, #E2E8F0 52%, #60A5FA 100%)",
                  WebkitBackgroundClip: "text",
                  WebkitTextFillColor: "transparent",
                }}
              >
                VibeDial
              </div>
              <div
                style={{
                  marginTop: 18,
                  fontSize: 31,
                  lineHeight: 1.38,
                  color: "#CBD5E1",
                  fontWeight: 550,
                }}
              >
                Your AI coding workflow is unique.
                <br />
                <span style={{ color: "#38BDF8", fontWeight: 720 }}>
                  Compose your own 120Hz spatial dial controller.
                </span>
              </div>
              <div style={{ marginTop: 30, display: "flex", gap: 12, flexWrap: "wrap" }}>
                {[
                  { t: "Unlimited Custom Profiles", c: "#A855F7" },
                  { t: "120Hz UI-Aware Engine", c: "#EC4899" },
                  { t: "Inertial History Scroll", c: "#F59E0B" },
                  { t: "Live JSON Hot-Reload", c: "#14B8A6" },
                ].map((chip) => (
                  <div
                    key={chip.t}
                    style={{
                      padding: "8px 16px",
                      borderRadius: 10,
                      background: `${chip.c}1C`,
                      border: `1px solid ${chip.c}66`,
                      color: "#F8FAFC",
                      fontSize: 15,
                      fontWeight: 600,
                    }}
                  >
                    {chip.t}
                  </div>
                ))}
              </div>
            </div>

            <HardwareDevice
              frame={frame}
              state={{
                dialAngleDeg: s1Spin,
                dialPressed: false,
                dialHoldProgress: 0,
                micPressed: false,
                micLedBlinking: true,
                confirmPressed: false,
                rejectPressed: false,
                rejectHoldProgress: 0,
                accentColor: s1Morph.color,
                keyLabels: s1Morph.labels,
                profileTag: { label: s1Morph.tag, color: s1Morph.color },
                gestureBadge: "EVERY KEY & GESTURE IS YOURS",
                gestureSub: "Switch workflows on the fly",
                scale: 1.0,
              }}
            />
          </div>
        ) : sceneIdx === 2 ? (
          /* === SCENE 3: HERO VISUAL PROFILE CONFIGURATOR === */
          <ProfileConfiguratorScene
            localFrame={localFrame}
            durationFrames={s3.durationFrames}
            fps={fps}
            globalFrame={frame}
          />
        ) : sceneIdx === 4 ? (
          /* === SCENE 5: LIVE JSON HOT-RELOAD + OPEN IDEADAPTER === */
          <EcosystemHotReloadScene
            localFrame={localFrame}
            durationFrames={s5.durationFrames}
            fps={fps}
          />
        ) : sceneIdx === 5 ? (
          /* === SCENE 6: CINEMATIC OPEN-SOURCE OUTRO === */
          <OutroScene localFrame={localFrame} fps={fps} />
        ) : (
          /* === SCENES 2 & 4: LIVE IDE + HARDWARE INTERACTION STAGE === */
          <div
            style={{
              width: "100%",
              height: "100%",
              display: "flex",
              alignItems: "center",
              justifyContent: "space-between",
              gap: 36,
            }}
          >
            <IDEMockup state={stage.ide} frame={frame} />
            <div style={{ flex: 1, display: "flex", justifyContent: "center" }}>
              <HardwareDevice state={stage.hw} frame={frame} />
            </div>
          </div>
        )}
      </div>

      {/* Bottom Bilingual Subtitle Bar (English primary + Chinese secondary) */}
      <div
        style={{
          position: "absolute",
          left: 80,
          right: 80,
          bottom: 24,
          display: "flex",
          justifyContent: "center",
          zIndex: 50,
        }}
      >
        <div
          style={{
            maxWidth: 1620,
            padding: "13px 28px",
            borderRadius: 16,
            background: "rgba(9, 12, 20, 0.86)",
            border: "1px solid rgba(255,255,255,0.12)",
            boxShadow: "0 18px 44px rgba(0,0,0,0.65)",
            textAlign: "center",
            backdropFilter: "blur(12px)",
          }}
        >
          <div
            style={{
              fontSize: 20.5,
              fontWeight: 650,
              color: "#F8FAFC",
              lineHeight: 1.35,
              letterSpacing: -0.1,
            }}
          >
            {activeScene.en}
          </div>
          <div
            style={{
              marginTop: 5,
              fontSize: 15,
              fontWeight: 500,
              color: "#94A3B8",
              lineHeight: 1.35,
            }}
          >
            {activeScene.zh}
          </div>
        </div>
      </div>
    </AbsoluteFill>
  );
};
