import React from "react";
import { interpolate, spring } from "remotion";
import { HardwareDevice, HardwareKeyLabels } from "./HardwareDevice";

interface ProfileShowcaseData {
  name: string;
  zhName: string;
  accent: string;
  tagline: string;
  keyLabels: HardwareKeyLabels;
  cards: Array<{
    icon: string;
    title: string;
    shortBadge: string;
    longBadge: string;
    threshold: string;
    color: string;
  }>;
  dialSummary: string;
  omega: number;
  scrollSpeed: string;
}

const PROFILES: ProfileShowcaseData[] = [
  {
    name: "Vibe Coding",
    zhName: "日常协作",
    accent: "#3B82F6",
    tagline: "Voice-first flow with 120Hz history scroll & CJK-safe slash commands",
    keyLabels: {
      mic: ["Push-to-Talk", "HOLD"],
      confirm: ["Enter · History", "0.45s HOLD"],
      reject: ["/btw · /swarm", "1.0s HOLD"],
    },
    cards: [
      {
        icon: "🎙",
        title: "Mic Key (Slot 0)",
        shortBadge: "Hold: Push-to-Talk",
        longBadge: "Zero-latency release stop",
        threshold: "Instant",
        color: "#EF4444",
      },
      {
        icon: "✅",
        title: "Confirm Key (Slot 1)",
        shortBadge: "Tap: Enter / Confirm",
        longBadge: "Hold: 120Hz History Scroll",
        threshold: "0.45s",
        color: "#F59E0B",
      },
      {
        icon: "💬",
        title: "Custom Key (Slot 2)",
        shortBadge: "Tap: Inject /btw",
        longBadge: "Hold: Inject /swarm",
        threshold: "1.00s",
        color: "#F97316",
      },
    ],
    dialSummary: "Click: Sidebar  ·  Double-Click: L1 Bar  ·  Hold 0.55s: Safe Wipe",
    omega: 48,
    scrollSpeed: "1.0x",
  },
  {
    name: "Deep Planning",
    zhName: "深度规划",
    accent: "#A855F7",
    tagline: "Architecture & spec interviews with instant /plan & /grill-me triggers",
    keyLabels: {
      mic: ["Push-to-Talk", "HOLD"],
      confirm: ["Enter · History", "0.45s HOLD"],
      reject: ["/plan · /grill-me", "1.0s HOLD"],
    },
    cards: [
      {
        icon: "🎙",
        title: "Mic Key (Slot 0)",
        shortBadge: "Hold: Push-to-Talk",
        longBadge: "Zero-latency release stop",
        threshold: "Instant",
        color: "#EF4444",
      },
      {
        icon: "✅",
        title: "Confirm Key (Slot 1)",
        shortBadge: "Tap: Enter / Confirm",
        longBadge: "Hold: 120Hz History Scroll",
        threshold: "0.45s",
        color: "#F59E0B",
      },
      {
        icon: "🗺",
        title: "Custom Key (Slot 2)",
        shortBadge: "Tap: Inject /plan",
        longBadge: "Hold: Inject /grill-me",
        threshold: "1.00s",
        color: "#A855F7",
      },
    ],
    dialSummary: "Click: Sidebar  ·  Double-Click: L1 Bar  ·  Hold 0.55s: New Chat (⌘N)",
    omega: 42,
    scrollSpeed: "1.2x",
  },
  {
    name: "Code Review",
    zhName: "步骤审批",
    accent: "#22C55E",
    tagline: "Human-in-the-loop safety deck: tactile approve, reject & abort controls",
    keyLabels: {
      mic: ["Talk · Mute", "0.8s HOLD"],
      confirm: ["Approve (⌥↩)", "HOLD ENTER"],
      reject: ["Reject · Abort", "⌥⇧⌫ / ⌃C"],
    },
    cards: [
      {
        icon: "🎙",
        title: "Mic Key (Slot 0)",
        shortBadge: "Tap: Voice Dictation",
        longBadge: "Hold: Toggle Mute (⌥M)",
        threshold: "0.80s",
        color: "#06B6D4",
      },
      {
        icon: "✅",
        title: "Confirm Key (Slot 1)",
        shortBadge: "Tap: Approve Step (⌥↩)",
        longBadge: "Hold: Send Enter",
        threshold: "0.70s",
        color: "#22C55E",
      },
      {
        icon: "🛡",
        title: "Custom Key (Slot 2)",
        shortBadge: "Tap: Reject Step (⌥⇧⌫)",
        longBadge: "Hold: Abort Agent (⌃C)",
        threshold: "0.80s",
        color: "#EF4444",
      },
    ],
    dialSummary: "Click: Sidebar  ·  Double-Click: L1 Bar  ·  Hold 0.55s: Next Profile",
    omega: 54,
    scrollSpeed: "1.4x",
  },
];

const ACTION_BLOCKS = [
  "Push-to-Talk",
  "120Hz History Scroll",
  "CJK-Safe Slash Inject",
  "Safe Input Wipe",
  "Approve / Reject",
  "Any Shortcut",
  "Cycle Profiles",
];

/**
 * SCENE 3 (HERO CENTERPIECE): Animated Native SwiftUI Configurator + Live Morphing Hardware
 */
export const ProfileConfiguratorScene: React.FC<{
  localFrame: number;
  durationFrames: number;
  fps: number;
  globalFrame: number;
}> = ({ localFrame, durationFrames, fps, globalFrame }) => {
  const tP2 = Math.floor(durationFrames * 0.34);
  const tP3 = Math.floor(durationFrames * 0.67);
  const activeIdx = localFrame < tP2 ? 0 : localFrame < tP3 ? 1 : 2;
  const profile = PROFILES[activeIdx];
  const switchFrame = activeIdx === 0 ? 0 : activeIdx === 1 ? tP2 : tP3;

  const enter = spring({ frame: localFrame, fps, config: { damping: 22, stiffness: 170 } });
  const cardPop = spring({
    frame: Math.max(0, localFrame - switchFrame),
    fps,
    config: { damping: 20, stiffness: 210 },
  });

  const dialAngle = interpolate(localFrame, [0, durationFrames], [0, 140]);

  return (
    <div
      style={{
        width: "100%",
        height: "100%",
        display: "flex",
        alignItems: "center",
        justifyContent: "center",
        gap: 44,
        opacity: enter,
        transform: `translateY(${(1 - enter) * 24}px)`,
        fontFamily: '-apple-system, BlinkMacSystemFont, "SF Pro Display", "PingFang SC", sans-serif',
      }}
    >
      {/* Left: Animated Native SwiftUI Settings Window */}
      <div
        style={{
          width: 1120,
          height: 700,
          borderRadius: 20,
          background: "rgba(20, 24, 36, 0.96)",
          border: `1.5px solid ${profile.accent}55`,
          boxShadow: `0 36px 90px rgba(0,0,0,0.75), 0 0 45px ${profile.accent}22`,
          overflow: "hidden",
          display: "flex",
          flexDirection: "column",
          color: "#F1F5F9",
        }}
      >
        {/* macOS Window Title Bar */}
        <div
          style={{
            height: 46,
            padding: "0 20px",
            display: "flex",
            alignItems: "center",
            justifyContent: "space-between",
            borderBottom: "1px solid rgba(255,255,255,0.08)",
            background: "rgba(255,255,255,0.02)",
          }}
        >
          <div style={{ display: "flex", gap: 8 }}>
            <span style={{ width: 12, height: 12, borderRadius: 6, background: "#FF5F56" }} />
            <span style={{ width: 12, height: 12, borderRadius: 6, background: "#FFBD2E" }} />
            <span style={{ width: 12, height: 12, borderRadius: 6, background: "#27C93F" }} />
          </div>
          <div style={{ fontSize: 14, fontWeight: 650, color: "#E2E8F0" }}>
            VibeDial Preferences — Native SwiftUI Configurator
          </div>
          <div
            style={{
              padding: "3px 11px",
              borderRadius: 999,
              background: "rgba(34,197,94,0.18)",
              color: "#86EFAC",
              fontSize: 11.5,
              fontWeight: 650,
            }}
          >
            ● AU05 Connected · Live Sync
          </div>
        </div>

        {/* Interactive Profile Switcher Header */}
        <div
          style={{
            padding: "16px 24px",
            display: "flex",
            alignItems: "center",
            justifyContent: "space-between",
            borderBottom: "1px solid rgba(255,255,255,0.07)",
            background: "rgba(255,255,255,0.015)",
          }}
        >
          <div style={{ display: "flex", alignItems: "center", gap: 10 }}>
            <span style={{ fontSize: 12, color: "#94A3B8", fontWeight: 650, letterSpacing: 0.7 }}>
              PROFILES
            </span>
            {PROFILES.map((p, idx) => {
              const selected = idx === activeIdx;
              return (
                <div
                  key={p.name}
                  style={{
                    padding: "8px 16px",
                    borderRadius: 10,
                    background: selected ? p.accent : "rgba(255,255,255,0.06)",
                    border: selected ? `1px solid ${p.accent}` : "1px solid rgba(255,255,255,0.08)",
                    color: selected ? "#FFFFFF" : "#94A3B8",
                    fontSize: 13.5,
                    fontWeight: 700,
                    boxShadow: selected ? `0 0 20px ${p.accent}66` : "none",
                    transform: selected ? `scale(${0.96 + 0.04 * cardPop})` : "scale(1)",
                    display: "flex",
                    alignItems: "center",
                    gap: 8,
                  }}
                >
                  <span>{p.name}</span>
                  <span style={{ fontSize: 11.5, opacity: selected ? 0.88 : 0.6 }}>{p.zhName}</span>
                </div>
              );
            })}
            <div
              style={{
                padding: "8px 13px",
                borderRadius: 10,
                border: "1px dashed rgba(255,255,255,0.22)",
                color: "#94A3B8",
                fontSize: 12.5,
                fontWeight: 600,
              }}
            >
              + Create Custom
            </div>
          </div>
        </div>

        {/* Active Profile Tagline */}
        <div
          style={{
            padding: "12px 24px 0",
            display: "flex",
            alignItems: "center",
            justifyContent: "space-between",
          }}
        >
          <div style={{ fontSize: 13.5, color: "#CBD5E1", fontWeight: 500 }}>
            <span style={{ color: profile.accent, fontWeight: 700 }}>Active Workflow:</span> {profile.tagline}
          </div>
          <div style={{ fontSize: 12, color: "#64748B" }}>Short + Long Press · Custom Thresholds</div>
        </div>

        {/* Animated Key Mapping Cards */}
        <div
          style={{
            padding: "16px 24px",
            display: "flex",
            flexDirection: "column",
            gap: 12,
            flex: 1,
            transform: `translateY(${(1 - cardPop) * 10}px)`,
            opacity: 0.4 + 0.6 * cardPop,
          }}
        >
          {profile.cards.map((c) => (
            <div
              key={c.title}
              style={{
                padding: "14px 18px",
                borderRadius: 13,
                background: "rgba(255,255,255,0.038)",
                border: `1px solid ${c.color}44`,
                display: "flex",
                alignItems: "center",
                justifyContent: "space-between",
                gap: 16,
              }}
            >
              <div style={{ display: "flex", alignItems: "center", gap: 12, width: 225 }}>
                <span style={{ fontSize: 20 }}>{c.icon}</span>
                <span style={{ fontSize: 15, fontWeight: 700, color: "#F8FAFC" }}>{c.title}</span>
              </div>

              <div style={{ display: "flex", alignItems: "center", gap: 10, flex: 1 }}>
                <span
                  style={{
                    padding: "5px 12px",
                    borderRadius: 8,
                    background: "rgba(255,255,255,0.08)",
                    border: "1px solid rgba(255,255,255,0.14)",
                    color: "#F8FAFC",
                    fontSize: 13,
                    fontWeight: 600,
                  }}
                >
                  {c.shortBadge}
                </span>
                <span style={{ color: "#475569", fontSize: 14 }}>+</span>
                <span
                  style={{
                    padding: "5px 12px",
                    borderRadius: 8,
                    background: `${c.color}22`,
                    border: `1px solid ${c.color}77`,
                    color: "#F8FAFC",
                    fontSize: 13,
                    fontWeight: 650,
                  }}
                >
                  {c.longBadge}
                </span>
              </div>

              <div
                style={{
                  padding: "4px 10px",
                  borderRadius: 7,
                  background: "rgba(255,255,255,0.05)",
                  fontFamily: "ui-monospace, SFMono-Regular, Menlo, monospace",
                  fontSize: 12,
                  color: "#94A3B8",
                }}
              >
                {c.threshold}
              </div>
            </div>
          ))}

          {/* Dial Gestures Strip */}
          <div
            style={{
              padding: "13px 18px",
              borderRadius: 13,
              background: "rgba(255,255,255,0.032)",
              border: "1px solid rgba(255,255,255,0.09)",
              display: "flex",
              alignItems: "center",
              justifyContent: "space-between",
            }}
          >
            <div style={{ display: "flex", alignItems: "center", gap: 10 }}>
              <span style={{ fontSize: 18 }}>🎛</span>
              <span style={{ fontSize: 13.5, fontWeight: 650, color: "#E2E8F0" }}>
                {profile.dialSummary}
              </span>
            </div>
            <span style={{ fontSize: 12, color: "#64748B", fontWeight: 600 }}>Click · Double-Click · Hold</span>
          </div>

          {/* Live Animated Feel & Threshold Sliders */}
          <div
            style={{
              padding: "14px 18px",
              borderRadius: 13,
              background: "rgba(255,255,255,0.028)",
              border: "1px solid rgba(255,255,255,0.08)",
              display: "flex",
              alignItems: "center",
              gap: 24,
            }}
          >
            <SliderPill
              label="120Hz Spring (ω)"
              valueLabel={`ω = ${profile.omega}`}
              ratio={(profile.omega - 22) / 46}
              color="#60A5FA"
            />
            <SliderPill
              label="History Inertia Speed"
              valueLabel={profile.scrollSpeed}
              ratio={(parseFloat(profile.scrollSpeed) - 0.5) / 2.0}
              color="#F59E0B"
            />
            <SliderPill
              label="Long-Press Threshold"
              valueLabel={activeIdx === 2 ? "0.70s" : "0.45s"}
              ratio={activeIdx === 2 ? 0.42 : 0.24}
              color={profile.accent}
            />
          </div>

          {/* Composable Action Blocks + Ring Colors */}
          <div
            style={{
              marginTop: "auto",
              padding: "13px 18px",
              borderRadius: 13,
              background: "rgba(12, 16, 26, 0.72)",
              border: "1px solid rgba(255,255,255,0.08)",
              display: "flex",
              flexDirection: "column",
              gap: 10,
            }}
          >
            <div style={{ display: "flex", alignItems: "center", justifyContent: "space-between" }}>
              <span style={{ fontSize: 11.5, fontWeight: 700, color: "#94A3B8", letterSpacing: 0.8 }}>
                COMPOSABLE ACTION BLOCKS — BIND ANY ACTION TO ANY KEY OR HOLD
              </span>
              <div style={{ display: "flex", alignItems: "center", gap: 10 }}>
                {[
                  { n: "Sidebar", c: "#14B8A6" },
                  { n: "L1", c: "#3B82F6" },
                  { n: "L2", c: "#6366F1" },
                  { n: "L3", c: "#EC4899" },
                  { n: "History", c: "#F59E0B" },
                ].map((d) => (
                  <span key={d.n} style={{ display: "flex", alignItems: "center", gap: 4, fontSize: 11, color: "#CBD5E1" }}>
                    <span style={{ width: 8, height: 8, borderRadius: 4, background: d.c, boxShadow: `0 0 6px ${d.c}` }} />
                    {d.n}
                  </span>
                ))}
              </div>
            </div>
            <div style={{ display: "flex", gap: 8, flexWrap: "nowrap" }}>
              {ACTION_BLOCKS.map((blk, i) => (
                <span
                  key={blk}
                  style={{
                    padding: "5px 11px",
                    borderRadius: 8,
                    background: i === activeIdx * 2 ? `${profile.accent}28` : "rgba(255,255,255,0.06)",
                    border: i === activeIdx * 2 ? `1px solid ${profile.accent}88` : "1px solid rgba(255,255,255,0.10)",
                    color: "#E2E8F0",
                    fontSize: 12,
                    fontWeight: 600,
                    whiteSpace: "nowrap",
                  }}
                >
                  {blk}
                </span>
              ))}
            </div>
          </div>
        </div>
      </div>

      {/* Right: Live-Synced AU05 Hardware Morphing with Active Profile */}
      <HardwareDevice
        frame={globalFrame}
        state={{
          dialAngleDeg: dialAngle,
          dialPressed: false,
          dialHoldProgress: 0,
          micPressed: false,
          micLedBlinking: activeIdx === 0,
          confirmPressed: localFrame - switchFrame >= 0 && localFrame - switchFrame < 9,
          rejectPressed: false,
          rejectHoldProgress: 0,
          accentColor: profile.accent,
          keyLabels: profile.keyLabels,
          profileTag: { label: `PROFILE · ${profile.name.toUpperCase()}`, color: profile.accent },
          gestureBadge: `SWITCHED → ${profile.name}`,
          gestureSub: "Same hardware · instant layout morph",
          scale: 0.96,
        }}
      />
    </div>
  );
};

/**
 * SCENE 5: Live JSON Hot-Reload + Open IDEAdapter Ecosystem
 */
export const EcosystemHotReloadScene: React.FC<{
  localFrame: number;
  durationFrames: number;
  fps: number;
}> = ({ localFrame, durationFrames, fps }) => {
  const enter = spring({ frame: localFrame, fps, config: { damping: 22, stiffness: 170 } });
  const tSave = Math.floor(durationFrames * 0.42);
  const reloaded = localFrame >= tSave;
  const reloadSpring = reloaded
    ? spring({ frame: localFrame - tSave, fps, config: { damping: 16, stiffness: 200 } })
    : 0;

  const adapters = [
    { name: "Google Antigravity", tag: "Built-in ✓", active: true, color: "#3B82F6" },
    { name: "Cursor", tag: "IDEAdapter", active: false, color: "#14B8A6" },
    { name: "Claude Code", tag: "IDEAdapter", active: false, color: "#F97316" },
    { name: "VS Code", tag: "IDEAdapter", active: false, color: "#6366F1" },
    { name: "Zed", tag: "IDEAdapter", active: false, color: "#EC4899" },
  ];

  return (
    <div
      style={{
        width: "100%",
        height: "100%",
        display: "flex",
        alignItems: "center",
        justifyContent: "center",
        gap: 44,
        opacity: enter,
        transform: `translateY(${(1 - enter) * 24}px)`,
        fontFamily: '-apple-system, BlinkMacSystemFont, "SF Pro Display", "PingFang SC", sans-serif',
      }}
    >
      {/* Left: Hackable JSON Hot-Reload Window */}
      <div
        style={{
          width: 760,
          height: 640,
          borderRadius: 20,
          background: "#0B0F19",
          border: `1.5px solid ${reloaded ? "rgba(34,197,94,0.65)" : "rgba(255,255,255,0.14)"}`,
          boxShadow: reloaded
            ? "0 30px 75px rgba(0,0,0,0.75), 0 0 42px rgba(34,197,94,0.20)"
            : "0 30px 75px rgba(0,0,0,0.75)",
          padding: "22px 26px",
          boxSizing: "border-box",
          display: "flex",
          flexDirection: "column",
        }}
      >
        <div
          style={{
            display: "flex",
            alignItems: "center",
            justifyContent: "space-between",
            marginBottom: 16,
            paddingBottom: 14,
            borderBottom: "1px solid rgba(255,255,255,0.08)",
          }}
        >
          <div style={{ display: "flex", alignItems: "center", gap: 10 }}>
            <span style={{ width: 10, height: 10, borderRadius: 5, background: reloaded ? "#22C55E" : "#F59E0B" }} />
            <span
              style={{
                fontFamily: "ui-monospace, SFMono-Regular, Menlo, monospace",
                fontSize: 14,
                color: "#CBD5E1",
                fontWeight: 600,
              }}
            >
              ~/.config/vibedial/config.json
            </span>
          </div>
          <div
            style={{
              padding: "5px 13px",
              borderRadius: 999,
              background: reloaded ? "rgba(34,197,94,0.20)" : "rgba(245,158,11,0.16)",
              border: reloaded ? "1px solid rgba(34,197,94,0.6)" : "1px solid rgba(245,158,11,0.45)",
              color: reloaded ? "#86EFAC" : "#FCD34D",
              fontSize: 12,
              fontWeight: 700,
              transform: `scale(${0.94 + 0.06 * reloadSpring})`,
            }}
          >
            {reloaded ? "🔄 Hot-Reloaded · 0ms Restart" : "✎ Editing live… (⌘S)"}
          </div>
        </div>

        <pre
          style={{
            margin: 0,
            flex: 1,
            fontFamily: "ui-monospace, SFMono-Regular, Menlo, monospace",
            fontSize: 13.5,
            lineHeight: 1.48,
            color: "#CBD5E1",
            overflow: "hidden",
          }}
        >
{`{
  "activeProfile": "Vibe Coding",
  "confirmButton": {
    "shortAction": { "type": "confirm" },
    "longAction":  { "type": "toggleHistoryScroll" },
    "longPressMs": 450
  },
  "rejectButton": {
    "shortAction": { "type": "injectText", "text": "${reloaded ? "/plan " : "/btw "}" },
    "longAction":  { "type": "injectText", "text": "${reloaded ? "/grill-me " : "/swarm "}" },
    "longPressMs": 1000
  },
  "dial": {
    "singleClickAction": "sidebar",
    "doubleClickAction": "composerBar",
    "historyScrollSensitivity": ${reloaded ? "1.4" : "1.0"}
  },
  "appearance": {
    "springOmega": ${reloaded ? "54" : "48"},
    "historyScrollColor": "${reloaded ? "cyan" : "orange"}"
  }
}`}
        </pre>

        {/* Bottom live toast bar */}
        <div
          style={{
            marginTop: 12,
            padding: "10px 16px",
            borderRadius: 12,
            background: reloaded ? "rgba(34,197,94,0.14)" : "rgba(255,255,255,0.04)",
            border: reloaded ? "1px solid rgba(34,197,94,0.45)" : "1px solid rgba(255,255,255,0.08)",
            display: "flex",
            alignItems: "center",
            justifyContent: "space-between",
            fontSize: 13,
            color: reloaded ? "#86EFAC" : "#94A3B8",
            fontWeight: 600,
          }}
        >
          <span>
            {reloaded
              ? "✓ Saved — VibeDial applied new keymap & 120Hz tuning instantly"
              : "Watchdog active on ~/.config/vibedial/ · edit in any editor"}
          </span>
          <span style={{ fontFamily: "ui-monospace, monospace", fontSize: 12 }}>⌘S</span>
        </div>
      </div>

      {/* Right: Open IDEAdapter Protocol Ecosystem */}
      <div
        style={{
          width: 700,
          height: 640,
          display: "flex",
          flexDirection: "column",
          gap: 18,
          justifyContent: "space-between",
        }}
      >
        {/* Architecture Stack Card */}
        <div
          style={{
            flex: 1,
            borderRadius: 20,
            background: "rgba(20, 24, 36, 0.94)",
            border: "1px solid rgba(255,255,255,0.12)",
            padding: "24px 26px",
            display: "flex",
            flexDirection: "column",
            justifyContent: "space-between",
          }}
        >
          <div>
            <div style={{ fontSize: 12.5, fontWeight: 700, color: "#93C5FD", letterSpacing: 1.2, marginBottom: 8 }}>
              MODULAR OPEN ARCHITECTURE
            </div>
            <div style={{ fontSize: 28, fontWeight: 800, color: "#F8FAFC", letterSpacing: -0.6 }}>
              One Protocol. Every AI Code Client.
            </div>
            <div style={{ marginTop: 6, fontSize: 14, color: "#94A3B8" }}>
              Drop in one Swift file implementing <code style={{ color: "#93C5FD" }}>IDEAdapter</code> to bring 120Hz spatial dial navigation to your favorite editor.
            </div>
          </div>

          {/* 3-Layer Stack Visual */}
          <div style={{ display: "flex", flexDirection: "column", gap: 12, marginTop: 18 }}>
            <ArchLayer
              badge="HARDWARE"
              title="Ulanzi AU05 Vibe Key (Out-of-the-box)"
              sub="Non-destructive HID vendor hook · Zero EEPROM flashing"
              color="#14B8A6"
            />
            <div style={{ textAlign: "center", color: "#475569", fontSize: 14, fontWeight: 700 }}>▼</div>
            <ArchLayer
              badge="CORE ENGINE"
              title="Programmable Profile Engine + 120Hz Spring & Inertia"
              sub="SwiftUI Configurator · JSON Hot-Reload · 0% idle CPU"
              color="#6366F1"
            />
            <div style={{ textAlign: "center", color: "#475569", fontSize: 14, fontWeight: 700 }}>▼</div>
            <div
              style={{
                padding: "16px 18px",
                borderRadius: 14,
                background: "rgba(59,130,246,0.09)",
                border: "1px solid rgba(59,130,246,0.36)",
              }}
            >
              <div style={{ fontSize: 11.5, fontWeight: 750, color: "#93C5FD", letterSpacing: 1, marginBottom: 12 }}>
                protocol IDEAdapter — PLUGGABLE TARGET CLIENTS
              </div>
              <div style={{ display: "flex", gap: 9, flexWrap: "wrap" }}>
                {adapters.map((ad, idx) => {
                  const highlight =
                    ad.active || (reloaded && idx === Math.floor((localFrame - tSave) / 28) % adapters.length);
                  return (
                    <div
                      key={ad.name}
                      style={{
                        padding: "8px 13px",
                        borderRadius: 10,
                        background: highlight ? `${ad.color}28` : "rgba(255,255,255,0.05)",
                        border: highlight ? `1.5px solid ${ad.color}AA` : "1px solid rgba(255,255,255,0.10)",
                        color: highlight ? "#FFFFFF" : "#94A3B8",
                        fontSize: 13.5,
                        fontWeight: 650,
                        display: "flex",
                        alignItems: "center",
                        gap: 7,
                      }}
                    >
                      <span>{ad.name}</span>
                      <span
                        style={{
                          fontSize: 10.5,
                          padding: "2px 6px",
                          borderRadius: 5,
                          background: ad.active ? "rgba(34,197,94,0.25)" : "rgba(255,255,255,0.08)",
                          color: ad.active ? "#86EFAC" : "#CBD5E1",
                        }}
                      >
                        {ad.tag}
                      </span>
                    </div>
                  );
                })}
              </div>
            </div>
          </div>
        </div>
      </div>
    </div>
  );
};

const SliderPill: React.FC<{
  label: string;
  valueLabel: string;
  ratio: number;
  color: string;
}> = ({ label, valueLabel, ratio, color }) => {
  const pct = Math.max(8, Math.min(95, ratio * 100));
  return (
    <div style={{ flex: 1, display: "flex", flexDirection: "column", gap: 7 }}>
      <div style={{ display: "flex", justifyContent: "space-between", fontSize: 12 }}>
        <span style={{ color: "#94A3B8", fontWeight: 600 }}>{label}</span>
        <span style={{ color: "#F8FAFC", fontWeight: 700, fontFamily: "ui-monospace, monospace" }}>{valueLabel}</span>
      </div>
      <div
        style={{
          position: "relative",
          height: 6,
          borderRadius: 3,
          background: "rgba(255,255,255,0.10)",
        }}
      >
        <div
          style={{
            width: `${pct}%`,
            height: "100%",
            borderRadius: 3,
            background: color,
            boxShadow: `0 0 10px ${color}88`,
          }}
        />
        <div
          style={{
            position: "absolute",
            left: `${pct}%`,
            top: -4,
            width: 14,
            height: 14,
            marginLeft: -7,
            borderRadius: 7,
            background: "#FFFFFF",
            border: `2px solid ${color}`,
            boxShadow: `0 2px 8px rgba(0,0,0,0.6)`,
          }}
        />
      </div>
    </div>
  );
};

const ArchLayer: React.FC<{ badge: string; title: string; sub: string; color: string }> = ({
  badge,
  title,
  sub,
  color,
}) => (
  <div
    style={{
      padding: "14px 18px",
      borderRadius: 14,
      background: "rgba(255,255,255,0.035)",
      border: `1px solid ${color}55`,
      display: "flex",
      alignItems: "center",
      justifyContent: "space-between",
      gap: 14,
    }}
  >
    <div>
      <div style={{ fontSize: 15, fontWeight: 700, color: "#F8FAFC" }}>{title}</div>
      <div style={{ fontSize: 12.5, color: "#94A3B8", marginTop: 3 }}>{sub}</div>
    </div>
    <span
      style={{
        padding: "4px 10px",
        borderRadius: 7,
        background: `${color}24`,
        border: `1px solid ${color}77`,
        color: "#F8FAFC",
        fontSize: 11,
        fontWeight: 750,
        letterSpacing: 0.8,
        flexShrink: 0,
      }}
    >
      {badge}
    </span>
  </div>
);

/**
 * SCENE 6: Cinematic Open-Source Finale Outro
 */
export const OutroScene: React.FC<{ localFrame: number; fps: number }> = ({ localFrame, fps }) => {
  const oSpring = spring({ frame: localFrame, fps, config: { damping: 20, stiffness: 150 } });
  const spinDeg = localFrame * 0.95;

  return (
    <div
      style={{
        width: "100%",
        height: "100%",
        display: "flex",
        flexDirection: "column",
        alignItems: "center",
        justifyContent: "center",
        opacity: oSpring,
        transform: `scale(${0.92 + 0.08 * oSpring})`,
        fontFamily: '-apple-system, BlinkMacSystemFont, "SF Pro Display", "PingFang SC", sans-serif',
      }}
    >
      {/* Prismatic Halo Emblem */}
      <div
        style={{
          position: "relative",
          width: 152,
          height: 152,
          display: "flex",
          alignItems: "center",
          justifyContent: "center",
          marginBottom: 28,
        }}
      >
        <div
          style={{
            position: "absolute",
            inset: 0,
            borderRadius: "50%",
            background: "conic-gradient(from 0deg, #14B8A6, #3B82F6, #6366F1, #EC4899, #F59E0B, #14B8A6)",
            transform: `rotate(${spinDeg}deg)`,
            filter: "blur(10px)",
            opacity: 0.8,
          }}
        />
        <div
          style={{
            position: "relative",
            width: 132,
            height: 132,
            borderRadius: "50%",
            background: "radial-gradient(circle at 32% 28%, #293044, #0E121C 72%)",
            border: "2px solid rgba(255,255,255,0.22)",
            display: "flex",
            alignItems: "center",
            justifyContent: "center",
            boxShadow: "0 20px 50px rgba(0,0,0,0.7)",
          }}
        >
          <div
            style={{
              position: "absolute",
              top: 14,
              width: 6,
              height: 20,
              borderRadius: 3,
              background: "#EC4899",
              boxShadow: "0 0 12px #EC4899",
              transformOrigin: "3px 52px",
              transform: `rotate(${spinDeg * 1.4}deg)`,
            }}
          />
          <span style={{ fontSize: 34, fontWeight: 800, letterSpacing: -1, color: "#F8FAFC" }}>VD</span>
        </div>
      </div>

      <div
        style={{
          fontSize: 88,
          fontWeight: 850,
          letterSpacing: -3,
          background: "linear-gradient(135deg, #FFFFFF 0%, #CBD5E1 55%, #93C5FD 100%)",
          WebkitBackgroundClip: "text",
          WebkitTextFillColor: "transparent",
        }}
      >
        VibeDial
      </div>

      <div style={{ marginTop: 12, fontSize: 27, color: "#CBD5E1", fontWeight: 550 }}>
        Programmable 120Hz Spatial Controller for AI Coding
      </div>

      <div style={{ marginTop: 32, display: "flex", gap: 14 }}>
        {[
          "Pure Native Swift",
          "Unlimited Custom Profiles",
          "100% Local & Offline",
          "MIT Open Source",
        ].map((tag) => (
          <div
            key={tag}
            style={{
              padding: "9px 18px",
              borderRadius: 999,
              background: "rgba(255,255,255,0.06)",
              border: "1px solid rgba(255,255,255,0.14)",
              color: "#E2E8F0",
              fontSize: 15,
              fontWeight: 600,
            }}
          >
            {tag}
          </div>
        ))}
      </div>

      <div
        style={{
          marginTop: 38,
          padding: "14px 34px",
          borderRadius: 999,
          background: "linear-gradient(90deg, #3B82F6, #6366F1, #EC4899)",
          color: "#FFFFFF",
          fontSize: 20,
          fontWeight: 750,
          boxShadow: "0 14px 40px rgba(99,102,241,0.45)",
          letterSpacing: 0.4,
        }}
      >
        ★ Star VibeDial on GitHub
      </div>
    </div>
  );
};
