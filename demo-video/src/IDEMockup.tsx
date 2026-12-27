import React from "react";

export interface RingRect {
  x: number;
  y: number;
  w: number;
  h: number;
  color: string;
  opacity: number;
  fillOpacity?: number; // 0 for transparent reading viewport border, 0.13 default for controls
}

export interface IDEState {
  sidebarScrollY: number;
  chatScrollOffsetY?: number; // positive scrolls UP to reveal earlier messages
  activeSessionIdx: number;
  profileBadge?: { name: string; color: string };
  composerText: string;
  composerSlashBadge?: { text: string; color: string };
  composerFlashSelect?: boolean;
  composerFocused?: boolean;
  isRecording: boolean;
  imeActive: boolean;
  l2ModelMenuOpen: boolean;
  l2HighlightedIdx: number;
  l3EffortMenuOpen: boolean;
  l3HighlightedIdx: number;
  selectedModelLabel: string;
  agentRunningCard: boolean;
  approvalCard?: {
    command: string;
    detail: string;
    status: "pending" | "approved" | "rejected";
  };
  ring: RingRect;
  hudPill?: { text: string; color: string; opacity: number };
}

export const SIDEBAR_ITEMS = [
  { label: "New Chat", kind: "nav", icon: "+" },
  { label: "Automations", kind: "nav", icon: "⏱" },
  { label: "Plugins", kind: "nav", icon: "◈" },
  { label: "Deep Review", kind: "nav", icon: "◎" },
  { label: "Refactor Auth Middleware", kind: "chat" },
  { label: "Fix WebSocket Reconnect", kind: "chat" },
  { label: "Design SQLite Migration", kind: "chat" },
  { label: "CUDA Kernel Profiling", kind: "chat" },
  { label: "SwiftUI 120Hz Spring HUD", kind: "chat" },
  { label: "HID Protocol Decoder", kind: "chat" },
  { label: "API Rate-Limit Tests", kind: "chat" },
  { label: "VibeDial Open-Source Launch", kind: "chat" },
  { label: "CI Release Pipeline", kind: "chat" },
];

export const MODEL_ITEMS = [
  { name: "Gemini 4 Neon", effort: "XHigh", tag: "New" },
  { name: "Gemini 4 Carbon", effort: "Med", tag: "" },
  { name: "Gemini 4 Helium", effort: "Med", tag: "New" },
  { name: "Gemini 4 Hydrogen", effort: "Med", tag: "" },
  { name: "Orchestrator", effort: "High", tag: "Pro" },
  { name: "Check Usage", effort: "", tag: "" },
];

export const EFFORT_ITEMS = ["Low", "Medium", "High", "XHigh"];

// Exact coordinates inside the 1320 x 780 IDE mockup window for pixel-perfect spring ring alignment
export const BOTTOM_BAR_RECTS = [
  { x: 306, y: 716, w: 34, h: 32, label: "Add Context" },
  { x: 348, y: 716, w: 198, h: 32, label: "Select Model" },
  { x: 966, y: 716, w: 86, h: 32, label: "Permissions" },
  { x: 1060, y: 716, w: 46, h: 32, label: "Context 42%" },
  { x: 1114, y: 716, w: 34, h: 32, label: "Dictation" },
  { x: 1156, y: 716, w: 34, h: 32, label: "Voice Mode" },
];

// Chat transcript viewport rect for the transparent-center 120Hz History Reading glow border
export const HISTORY_VIEWPORT_RECT = {
  x: 264,
  y: 58,
  w: 1044,
  h: 572,
};

export function sidebarItemRect(idx: number, scrollY: number) {
  const topOffset = 64 + idx * 44 - scrollY;
  return { x: 12, y: topOffset, w: 228, h: 38 };
}

export function l2ModelItemRect(idx: number) {
  return { x: 354, y: 396 + idx * 42, w: 318, h: 38 };
}

export function l3EffortItemRect(modelIdx: number, effortIdx: number) {
  const menuTop = 388 + Math.min(modelIdx, 2) * 32;
  return { x: 696, y: menuTop + 42 + effortIdx * 38, w: 144, h: 34 };
}

export const IDEMockup: React.FC<{ state: IDEState; frame: number }> = ({ state, frame }) => {
  const {
    sidebarScrollY,
    chatScrollOffsetY = 0,
    activeSessionIdx,
    profileBadge = { name: "Vibe Coding", color: "#3B82F6" },
    composerText,
    composerSlashBadge,
    composerFlashSelect,
    composerFocused = true,
    isRecording,
    imeActive,
    l2ModelMenuOpen,
    l2HighlightedIdx,
    l3EffortMenuOpen,
    l3HighlightedIdx,
    selectedModelLabel,
    agentRunningCard,
    approvalCard,
    ring,
    hudPill,
  } = state;

  const l3Top = 388 + Math.min(l2HighlightedIdx, 2) * 32;
  const ringFillHex =
    ring.fillOpacity === 0
      ? "transparent"
      : `${ring.color}${Math.round((ring.fillOpacity ?? 0.13) * 255)
          .toString(16)
          .padStart(2, "0")}`;

  return (
    <div
      style={{
        position: "relative",
        width: 1320,
        height: 780,
        borderRadius: 18,
        background: "#111520",
        border: "1px solid rgba(255,255,255,0.12)",
        boxShadow: "0 36px 90px rgba(0,0,0,0.72), 0 0 0 1px rgba(255,255,255,0.04)",
        overflow: "hidden",
        display: "flex",
        fontFamily: '-apple-system, BlinkMacSystemFont, "SF Pro Text", "PingFang SC", sans-serif',
        color: "#E2E8F0",
      }}
    >
      {/* Left Sidebar (252px) */}
      <div
        style={{
          width: 252,
          height: "100%",
          background: "#0C0F18",
          borderRight: "1px solid rgba(255,255,255,0.08)",
          position: "relative",
          overflow: "hidden",
          flexShrink: 0,
        }}
      >
        <div
          style={{
            height: 48,
            padding: "0 16px",
            display: "flex",
            alignItems: "center",
            justifyContent: "space-between",
            background: "#0C0F18",
            position: "relative",
            zIndex: 4,
            borderBottom: "1px solid rgba(255,255,255,0.05)",
          }}
        >
          <div style={{ display: "flex", gap: 8 }}>
            <span style={{ width: 12, height: 12, borderRadius: 6, background: "#FF5F56" }} />
            <span style={{ width: 12, height: 12, borderRadius: 6, background: "#FFBD2E" }} />
            <span style={{ width: 12, height: 12, borderRadius: 6, background: "#27C93F" }} />
          </div>
          <span style={{ fontSize: 11, color: "#64748B", fontWeight: 600 }}>Antigravity</span>
        </div>

        <div
          style={{
            position: "absolute",
            top: 64,
            left: 12,
            right: 12,
            transform: `translateY(${-sidebarScrollY}px)`,
          }}
        >
          {SIDEBAR_ITEMS.map((item, idx) => {
            const isActive = idx === activeSessionIdx;
            return (
              <div
                key={item.label}
                style={{
                  height: 38,
                  marginBottom: 6,
                  padding: "0 12px",
                  borderRadius: 9,
                  display: "flex",
                  alignItems: "center",
                  gap: 9,
                  background: isActive ? "rgba(255,255,255,0.09)" : "transparent",
                  color: isActive ? "#F8FAFC" : item.kind === "nav" ? "#CBD5E1" : "#94A3B8",
                  fontSize: 13.5,
                  fontWeight: isActive || item.kind === "nav" ? 600 : 450,
                  whiteSpace: "nowrap",
                  overflow: "hidden",
                  textOverflow: "ellipsis",
                }}
              >
                <span style={{ opacity: 0.72, fontSize: 13, width: 16, textAlign: "center" }}>
                  {item.kind === "nav" ? item.icon : "○"}
                </span>
                <span style={{ overflow: "hidden", textOverflow: "ellipsis" }}>{item.label}</span>
              </div>
            );
          })}
        </div>

        <div
          style={{
            position: "absolute",
            left: 0,
            right: 0,
            bottom: 0,
            height: 44,
            background: "linear-gradient(180deg, transparent, #0C0F18 85%)",
            pointerEvents: "none",
          }}
        />
      </div>

      {/* Main Chat Pane */}
      <div
        style={{
          flex: 1,
          position: "relative",
          display: "flex",
          flexDirection: "column",
          background: "linear-gradient(180deg, #111520 0%, #0E121C 100%)",
        }}
      >
        {/* Top Breadcrumb Bar */}
        <div
          style={{
            height: 48,
            padding: "0 24px",
            display: "flex",
            alignItems: "center",
            justifyContent: "space-between",
            borderBottom: "1px solid rgba(255,255,255,0.06)",
            zIndex: 5,
            background: "#111520",
          }}
        >
          <div style={{ fontSize: 14, fontWeight: 600, color: "#E2E8F0" }}>
            {SIDEBAR_ITEMS[activeSessionIdx]?.label ?? "VibeDial Open-Source Launch"}
          </div>
          <div style={{ display: "flex", alignItems: "center", gap: 10 }}>
            {imeActive && (
              <div
                style={{
                  padding: "3px 9px",
                  borderRadius: 6,
                  background: "rgba(6,182,212,0.16)",
                  border: "1px solid rgba(6,182,212,0.45)",
                  fontSize: 11,
                  color: "#67E8F9",
                  fontWeight: 600,
                }}
              >
                拼 CJK IME ON
              </div>
            )}
            <div
              style={{
                padding: "4px 11px",
                borderRadius: 999,
                background: `${profileBadge.color}20`,
                border: `1px solid ${profileBadge.color}66`,
                fontSize: 11.5,
                color: "#F8FAFC",
                fontWeight: 650,
                display: "flex",
                alignItems: "center",
                gap: 6,
              }}
            >
              <span
                style={{
                  width: 6,
                  height: 6,
                  borderRadius: 3,
                  background: profileBadge.color,
                  boxShadow: `0 0 6px ${profileBadge.color}`,
                }}
              />
              Profile: {profileBadge.name}
            </div>
          </div>
        </div>

        {/* Scrollable Chat History Viewport (clipped cleanly above Composer!) */}
        <div
          style={{
            position: "relative",
            height: 590,
            overflow: "hidden",
            padding: "22px 52px",
            boxSizing: "border-box",
          }}
        >
          <div
            style={{
              display: "flex",
              flexDirection: "column",
              gap: 16,
              // Anchored so active messages & approval cards sit cleanly framed at chatScrollOffsetY = 0,
              // and increasing chatScrollOffsetY glides smoothly UP through earlier history!
              transform: `translateY(${-255 + chatScrollOffsetY}px)`,
            }}
          >
            {/* Earlier History Turn 1 (revealed when scrolling UP with 120Hz inertia!) */}
            <div style={{ alignSelf: "flex-end", maxWidth: 640 }}>
              <div
                style={{
                  background: "rgba(59,130,246,0.12)",
                  border: "1px solid rgba(59,130,246,0.22)",
                  borderRadius: 14,
                  padding: "11px 16px",
                  fontSize: 13.5,
                  color: "#CBD5E1",
                }}
              >
                Can we make every key gesture & dial action JSON-configurable with zero-restart hot reload?
              </div>
            </div>

            {/* Earlier History Turn 2 */}
            <div style={{ maxWidth: 780 }}>
              <div
                style={{
                  background: "rgba(255,255,255,0.03)",
                  border: "1px solid rgba(255,255,255,0.07)",
                  borderRadius: 14,
                  padding: "13px 17px",
                  fontSize: 13,
                  lineHeight: 1.6,
                  color: "#94A3B8",
                }}
              >
                <div style={{ color: "#E2E8F0", fontWeight: 650, marginBottom: 6 }}>
                  ● Architecture Plan · ConfigStore & Profile Engine
                </div>
                Watching <code style={{ color: "#93C5FD" }}>~/.config/vibedial/config.json</code> via{" "}
                <code style={{ color: "#93C5FD" }}>DispatchSourceFileSystemObject</code>. Every short press,
                long press, threshold, dial click, scroll inertia sensitivity, and ring accent hot-reloads live.
              </div>
            </div>

            {/* Earlier History Turn 3 */}
            <div style={{ alignSelf: "flex-end", maxWidth: 640 }}>
              <div
                style={{
                  background: "rgba(59,130,246,0.15)",
                  border: "1px solid rgba(59,130,246,0.28)",
                  borderRadius: 14,
                  padding: "12px 16px",
                  fontSize: 14,
                  lineHeight: 1.55,
                  color: "#E2E8F0",
                }}
              >
                Decouple the HID driver from Antigravity via <code style={{ color: "#93C5FD" }}>IDEAdapter</code> so Cursor & Claude Code plug right in.
              </div>
            </div>

            {/* Current Active Agent Turn */}
            <div style={{ maxWidth: 780 }}>
              <div
                style={{
                  background: "rgba(255,255,255,0.038)",
                  border: "1px solid rgba(255,255,255,0.09)",
                  borderRadius: 14,
                  padding: "14px 18px",
                  fontSize: 13.5,
                  lineHeight: 1.65,
                  color: "#CBD5E1",
                }}
              >
                <div style={{ display: "flex", alignItems: "center", gap: 8, marginBottom: 8 }}>
                  <span
                    style={{
                      width: 8,
                      height: 8,
                      borderRadius: 4,
                      background: "#38BDF8",
                      boxShadow: "0 0 8px #38BDF8",
                    }}
                  />
                  <span style={{ fontWeight: 650, color: "#F8FAFC" }}>Antigravity</span>
                  <span style={{ fontSize: 11.5, color: "#64748B" }}>· {selectedModelLabel}</span>
                </div>
                Done! Extracted <code style={{ color: "#93C5FD" }}>IDEAdapter</code> protocol with locale-agnostic UI
                discovery, 120Hz critically-damped spring overlays, and 120Hz inertial transcript scrolling.
              </div>
            </div>

            {/* Optional Waiting-for-Approval Card (Scene 4 Code Review Profile Demo!) */}
            {approvalCard && (
              <div
                style={{
                  maxWidth: 780,
                  background:
                    approvalCard.status === "approved"
                      ? "linear-gradient(135deg, rgba(34,197,94,0.14), rgba(16,185,129,0.08))"
                      : "linear-gradient(135deg, rgba(245,158,11,0.13), rgba(59,130,246,0.08))",
                  border:
                    approvalCard.status === "approved"
                      ? "1.5px solid rgba(34,197,94,0.55)"
                      : "1.5px solid rgba(245,158,11,0.52)",
                  borderRadius: 14,
                  padding: "14px 18px",
                  boxShadow:
                    approvalCard.status === "approved"
                      ? "0 12px 30px rgba(34,197,94,0.16)"
                      : "0 12px 30px rgba(245,158,11,0.14)",
                }}
              >
                <div style={{ display: "flex", alignItems: "center", justifyContent: "space-between", marginBottom: 8 }}>
                  <span
                    style={{
                      fontSize: 13.5,
                      fontWeight: 700,
                      color: approvalCard.status === "approved" ? "#86EFAC" : "#FCD34D",
                    }}
                  >
                    {approvalCard.status === "approved"
                      ? "✅ Step Approved (⌥↩) · Executed Cleanly"
                      : "⏳ Agent Step Waiting for Approval"}
                  </span>
                  <div style={{ display: "flex", gap: 8 }}>
                    <span
                      style={{
                        padding: "3px 10px",
                        borderRadius: 7,
                        background:
                          approvalCard.status === "approved"
                            ? "rgba(34,197,94,0.28)"
                            : "rgba(34,197,94,0.18)",
                        border: "1px solid rgba(34,197,94,0.55)",
                        color: "#86EFAC",
                        fontSize: 11.5,
                        fontWeight: 700,
                      }}
                    >
                      ✓ Approve ⌥↩
                    </span>
                    {approvalCard.status === "pending" && (
                      <span
                        style={{
                          padding: "3px 10px",
                          borderRadius: 7,
                          background: "rgba(239,68,68,0.14)",
                          border: "1px solid rgba(239,68,68,0.4)",
                          color: "#FCA5A5",
                          fontSize: 11.5,
                          fontWeight: 600,
                        }}
                      >
                        ✕ Reject ⌥⇧⌫
                      </span>
                    )}
                  </div>
                </div>
                <div
                  style={{
                    fontFamily: "ui-monospace, SFMono-Regular, Menlo, monospace",
                    fontSize: 12.5,
                    color: "#E2E8F0",
                    background: "rgba(0,0,0,0.32)",
                    padding: "8px 12px",
                    borderRadius: 8,
                  }}
                >
                  $ {approvalCard.command}
                </div>
                <div style={{ marginTop: 7, fontSize: 12.5, color: "#94A3B8" }}>
                  {approvalCard.detail}
                </div>
              </div>
            )}

            {/* Live Dispatched Card */}
            {agentRunningCard && (
              <div
                style={{
                  maxWidth: 780,
                  background: "linear-gradient(135deg, rgba(249,115,22,0.14), rgba(168,85,247,0.10))",
                  border: "1px solid rgba(249,115,22,0.45)",
                  borderRadius: 14,
                  padding: "14px 18px",
                  boxShadow: "0 12px 30px rgba(249,115,22,0.16)",
                }}
              >
                <div style={{ display: "flex", alignItems: "center", justifyContent: "space-between", marginBottom: 6 }}>
                  <div style={{ fontWeight: 700, fontSize: 14, color: "#FDBA74" }}>
                    ⚡ Custom Slash Command Dispatched
                  </div>
                  <span style={{ fontSize: 11.5, color: "#86EFAC", fontWeight: 600 }}>● 3 agents active</span>
                </div>
                <div style={{ fontSize: 13, color: "#E2E8F0" }}>
                  Auditing protocol layer, IDE adapters, and 120Hz spring benchmarks in parallel…
                </div>
              </div>
            )}
          </div>
        </div>

        {/* Composer Box */}
        <div
          style={{
            position: "absolute",
            left: 46,
            right: 76,
            bottom: 24,
            height: 114,
            borderRadius: 16,
            background: "#171C2A",
            border: isRecording
              ? "1.5px solid rgba(239,68,68,0.75)"
              : composerFocused
              ? "1px solid rgba(255,255,255,0.14)"
              : "1px solid rgba(255,255,255,0.07)",
            opacity: composerFocused ? 1 : 0.72,
            boxShadow: isRecording
              ? "0 0 28px rgba(239,68,68,0.22)"
              : "0 10px 30px rgba(0,0,0,0.4)",
            padding: "12px 14px 10px",
            boxSizing: "border-box",
            display: "flex",
            flexDirection: "column",
            justifyContent: "space-between",
          }}
        >
          <div style={{ display: "flex", alignItems: "center", gap: 8, minHeight: 36 }}>
            {composerSlashBadge && (
              <span
                style={{
                  padding: "3px 10px",
                  borderRadius: 7,
                  background: `${composerSlashBadge.color}28`,
                  border: `1px solid ${composerSlashBadge.color}99`,
                  color: "#F8FAFC",
                  fontSize: 14,
                  fontWeight: 700,
                  fontFamily: "ui-monospace, SFMono-Regular, Menlo, monospace",
                }}
              >
                {composerSlashBadge.text}
              </span>
            )}
            <div
              style={{
                flex: 1,
                fontSize: 15,
                color: composerText ? "#F8FAFC" : "#64748B",
                background: composerFlashSelect ? "rgba(239,68,68,0.38)" : "transparent",
                borderRadius: 4,
                padding: composerFlashSelect ? "2px 6px" : "2px 0",
                whiteSpace: "nowrap",
                overflow: "hidden",
                textOverflow: "ellipsis",
              }}
            >
              {composerText ||
                (composerSlashBadge
                  ? "Speak or type task…"
                  : "Ask anything, or hold Mic on VibeDial to dictate…")}
            </div>

            {isRecording && (
              <div style={{ display: "flex", alignItems: "center", gap: 3, height: 24, paddingRight: 4 }}>
                {[0, 1, 2, 3, 4, 5, 6].map((i) => {
                  const h = 6 + 16 * Math.abs(Math.sin(frame * 0.28 + i * 0.9));
                  return (
                    <div
                      key={i}
                      style={{
                        width: 3.5,
                        height: h,
                        borderRadius: 2,
                        background: "#EF4444",
                        boxShadow: "0 0 8px #EF4444",
                      }}
                    />
                  );
                })}
              </div>
            )}
          </div>

          <div style={{ display: "flex", alignItems: "center", justifyContent: "space-between" }}>
            <div style={{ display: "flex", alignItems: "center", gap: 8 }}>
              <ToolbarChip width={34}>+</ToolbarChip>
              <ToolbarChip width={198} highlight={l2ModelMenuOpen}>
                ✦ {selectedModelLabel} ▾
              </ToolbarChip>
            </div>
            <div style={{ display: "flex", alignItems: "center", gap: 8 }}>
              <ToolbarChip width={86}>⚡ Fast ▾</ToolbarChip>
              <ToolbarChip width={46}>42%</ToolbarChip>
              <ToolbarChip width={34} highlight={isRecording} danger={isRecording}>
                🎙
              </ToolbarChip>
              <ToolbarChip width={34}>🔊</ToolbarChip>
            </div>
          </div>
        </div>
      </div>

      {/* L2 Model Selector Popup */}
      {l2ModelMenuOpen && (
        <div
          style={{
            position: "absolute",
            left: 348,
            top: 362,
            width: 330,
            borderRadius: 14,
            background: "rgba(22, 27, 40, 0.96)",
            border: "1px solid rgba(255,255,255,0.14)",
            boxShadow: "0 24px 60px rgba(0,0,0,0.72)",
            padding: "8px 6px",
            boxSizing: "border-box",
            zIndex: 10,
          }}
        >
          <div style={{ fontSize: 11, color: "#64748B", height: 22, lineHeight: "22px", padding: "0 10px", marginBottom: 4, fontWeight: 600 }}>
            MODELS
          </div>
          {MODEL_ITEMS.map((m, idx) => {
            const focused = idx === l2HighlightedIdx;
            return (
              <div
                key={m.name}
                style={{
                  height: 38,
                  marginBottom: 4,
                  padding: "0 12px",
                  borderRadius: 9,
                  background: focused ? "rgba(99,102,241,0.18)" : "transparent",
                  display: "flex",
                  alignItems: "center",
                  justifyContent: "space-between",
                  fontSize: 13.5,
                  color: focused ? "#FFFFFF" : "#CBD5E1",
                  fontWeight: focused ? 650 : 450,
                }}
              >
                <div style={{ display: "flex", alignItems: "center", gap: 8 }}>
                  <span>{m.name}</span>
                  {m.effort && <span style={{ fontSize: 11.5, color: "#94A3B8" }}>{m.effort}</span>}
                  {m.tag && (
                    <span
                      style={{
                        fontSize: 10,
                        padding: "1px 5px",
                        borderRadius: 4,
                        background: "rgba(99,102,241,0.28)",
                        color: "#C7D2FE",
                      }}
                    >
                      {m.tag}
                    </span>
                  )}
                </div>
                <span style={{ color: "#64748B", fontSize: 14 }}>›</span>
              </div>
            );
          })}
        </div>
      )}

      {/* L3 Thinking Effort Flyout */}
      {l3EffortMenuOpen && (
        <div
          style={{
            position: "absolute",
            left: 688,
            top: l3Top,
            width: 160,
            borderRadius: 13,
            background: "rgba(24, 29, 44, 0.97)",
            border: "1px solid rgba(236,72,153,0.40)",
            boxShadow: "0 20px 50px rgba(0,0,0,0.72), 0 0 28px rgba(236,72,153,0.16)",
            padding: "8px 8px",
            boxSizing: "border-box",
            zIndex: 12,
          }}
        >
          <div style={{ fontSize: 11.5, color: "#F472B6", height: 26, lineHeight: "26px", padding: "0 8px", marginBottom: 8, fontWeight: 650 }}>
            Thinking Effort
          </div>
          {EFFORT_ITEMS.map((lvl, idx) => {
            const focused = idx === l3HighlightedIdx;
            return (
              <div
                key={lvl}
                style={{
                  height: 34,
                  marginBottom: 4,
                  padding: "0 10px",
                  borderRadius: 8,
                  background: focused ? "rgba(236,72,153,0.20)" : "transparent",
                  display: "flex",
                  alignItems: "center",
                  justifyContent: "space-between",
                  fontSize: 13.5,
                  color: focused ? "#FFFFFF" : "#CBD5E1",
                  fontWeight: focused ? 700 : 450,
                }}
              >
                <span>{lvl}</span>
                {focused && <span style={{ color: "#F472B6", fontWeight: 700 }}>✓</span>}
              </div>
            );
          })}
        </div>
      )}

      {/* 120Hz Spring Highlight Ring Overlay */}
      {ring.opacity > 0.01 && (
        <div
          style={{
            position: "absolute",
            left: ring.x - 4,
            top: ring.y - 4,
            width: ring.w + 8,
            height: ring.h + 8,
            borderRadius: ring.fillOpacity === 0 ? 14 : 11,
            border: `2.5px solid ${ring.color}`,
            background: ringFillHex,
            boxShadow:
              ring.fillOpacity === 0
                ? `0 0 24px ${ring.color}88, inset 0 0 18px ${ring.color}26`
                : `0 0 22px ${ring.color}99, inset 0 0 12px ${ring.color}33`,
            opacity: ring.opacity,
            pointerEvents: "none",
            zIndex: 25,
          }}
        />
      )}

      {/* Floating Frosted-Glass HUD Pill */}
      {hudPill && hudPill.opacity > 0.01 && (
        <div
          style={{
            position: "absolute",
            ...(l2ModelMenuOpen || l3EffortMenuOpen
              ? { right: 56, bottom: 152, transform: `translateY(${(1 - hudPill.opacity) * 8}px)` }
              : { left: 786, bottom: 152, transform: `translateX(-50%) translateY(${(1 - hudPill.opacity) * 8}px)` }),
            padding: "8px 18px",
            borderRadius: 999,
            background: "rgba(15, 20, 32, 0.92)",
            border: `1.2px solid ${hudPill.color}88`,
            boxShadow: `0 12px 32px rgba(0,0,0,0.6), 0 0 18px ${hudPill.color}38`,
            display: "flex",
            alignItems: "center",
            gap: 10,
            opacity: hudPill.opacity,
            zIndex: 30,
            whiteSpace: "nowrap",
          }}
        >
          <span
            style={{
              width: 9,
              height: 9,
              borderRadius: 5,
              background: hudPill.color,
              boxShadow: `0 0 10px ${hudPill.color}`,
            }}
          />
          <span style={{ fontSize: 13.5, fontWeight: 600, color: "#F8FAFC" }}>{hudPill.text}</span>
        </div>
      )}
    </div>
  );
};

const ToolbarChip: React.FC<{
  children: React.ReactNode;
  width: number;
  highlight?: boolean;
  danger?: boolean;
}> = ({ children, width, highlight, danger }) => (
  <div
    style={{
      width,
      height: 32,
      borderRadius: 8,
      background: danger
        ? "rgba(239,68,68,0.25)"
        : highlight
        ? "rgba(59,130,246,0.22)"
        : "rgba(255,255,255,0.06)",
      border: danger
        ? "1px solid rgba(239,68,68,0.6)"
        : highlight
        ? "1px solid rgba(59,130,246,0.5)"
        : "1px solid rgba(255,255,255,0.08)",
      display: "flex",
      alignItems: "center",
      justifyContent: "center",
      fontSize: 12.5,
      color: "#E2E8F0",
      fontWeight: 550,
      whiteSpace: "nowrap",
    }}
  >
    {children}
  </div>
);
