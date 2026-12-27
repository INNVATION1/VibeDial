import React from "react";

export interface HardwareKeyLabels {
  mic: [string, string];
  confirm: [string, string];
  reject: [string, string];
}

export const DEFAULT_KEY_LABELS: HardwareKeyLabels = {
  mic: ["Push-to-Talk", "HOLD"],
  confirm: ["Enter · History", "0.45s HOLD"],
  reject: ["/btw · /swarm", "1.0s HOLD"],
};

export interface HardwareState {
  dialAngleDeg: number;
  dialPressed: boolean;
  dialHoldProgress: number; // 0..1 for 0.55s hold-to-wipe
  micPressed: boolean;
  micLedBlinking: boolean;
  confirmPressed: boolean;
  confirmHoldProgress?: number; // 0..1 for 0.45s hold -> History Reading
  rejectPressed: boolean;
  rejectHoldProgress: number; // 0..1 for 1.0s hold -> /swarm or abort
  accentColor: string;
  keyLabels?: HardwareKeyLabels;
  profileTag?: { label: string; color: string };
  gestureBadge?: string;
  gestureSub?: string;
  scale?: number;
}

export const HardwareDevice: React.FC<{ state: HardwareState; frame: number }> = ({
  state,
  frame,
}) => {
  const {
    dialAngleDeg,
    dialPressed,
    dialHoldProgress,
    micPressed,
    micLedBlinking,
    confirmPressed,
    confirmHoldProgress = 0,
    rejectPressed,
    rejectHoldProgress,
    accentColor,
    keyLabels = DEFAULT_KEY_LABELS,
    profileTag,
    gestureBadge,
    gestureSub,
    scale = 1,
  } = state;

  const micBlink = micLedBlinking ? 0.55 + 0.45 * Math.sin(frame * 0.35) : 0;
  const holdCircumference = 2 * Math.PI * 92;

  return (
    <div
      style={{
        display: "flex",
        flexDirection: "column",
        alignItems: "center",
        justifyContent: "center",
        transform: `scale(${scale})`,
        transformOrigin: "center center",
        fontFamily: '-apple-system, BlinkMacSystemFont, "SF Pro Display", "PingFang SC", sans-serif',
      }}
    >
      {/* Optional Live Profile Tag above Hardware */}
      {profileTag && (
        <div
          style={{
            marginBottom: 14,
            padding: "5px 14px",
            borderRadius: 999,
            background: `${profileTag.color}22`,
            border: `1px solid ${profileTag.color}88`,
            color: "#F8FAFC",
            fontSize: 12.5,
            fontWeight: 700,
            letterSpacing: 0.6,
            display: "flex",
            alignItems: "center",
            gap: 7,
            boxShadow: `0 0 18px ${profileTag.color}33`,
          }}
        >
          <span
            style={{
              width: 7,
              height: 7,
              borderRadius: 4,
              background: profileTag.color,
              boxShadow: `0 0 8px ${profileTag.color}`,
            }}
          />
          {profileTag.label}
        </div>
      )}

      {/* Hardware Body */}
      <div
        style={{
          position: "relative",
          width: 256,
          height: 516,
          borderRadius: 48,
          background:
            "linear-gradient(155deg, #252B3B 0%, #161A24 45%, #0E1118 100%)",
          boxShadow: `
            0 36px 80px rgba(0,0,0,0.72),
            0 0 65px ${accentColor}26,
            inset 0 1.5px 1px rgba(255,255,255,0.16),
            inset 0 -2px 6px rgba(0,0,0,0.7)
          `,
          border: "1.5px solid rgba(255,255,255,0.10)",
          display: "flex",
          flexDirection: "column",
          alignItems: "center",
          paddingTop: 34,
          boxSizing: "border-box",
        }}
      >
        {/* Top subtle mic grille dots */}
        <div
          style={{
            position: "absolute",
            top: 14,
            display: "flex",
            gap: 5,
            opacity: 0.45,
          }}
        >
          {[0, 1, 2, 3, 4].map((i) => (
            <div
              key={i}
              style={{
                width: 4,
                height: 4,
                borderRadius: 2,
                background: micLedBlinking ? "#EF4444" : "#64748B",
                boxShadow: micLedBlinking ? "0 0 6px #EF4444" : "none",
              }}
            />
          ))}
        </div>

        {/* Rotary Dial Assembly */}
        <div
          style={{
            position: "relative",
            width: 196,
            height: 196,
            display: "flex",
            alignItems: "center",
            justifyContent: "center",
          }}
        >
          {/* Ambient Halo Ring beneath dial */}
          <div
            style={{
              position: "absolute",
              width: 184,
              height: 184,
              borderRadius: "50%",
              border: `2.5px solid ${accentColor}`,
              opacity: dialPressed ? 0.95 : 0.58,
              boxShadow: `0 0 28px ${accentColor}88, inset 0 0 18px ${accentColor}44`,
            }}
          />

          {/* Radial Hold-to-Wipe Progress Arc */}
          {dialHoldProgress > 0.01 && (
            <svg
              width={196}
              height={196}
              style={{
                position: "absolute",
                transform: "rotate(-90deg)",
                filter: "drop-shadow(0 0 10px #EF4444)",
              }}
            >
              <circle
                cx={98}
                cy={98}
                r={92}
                fill="none"
                stroke="#EF4444"
                strokeWidth={5}
                strokeLinecap="round"
                strokeDasharray={holdCircumference}
                strokeDashoffset={holdCircumference * (1 - Math.min(1, dialHoldProgress))}
              />
            </svg>
          )}

          {/* Machined Rotating Metal Knob */}
          <div
            style={{
              width: 162,
              height: 162,
              borderRadius: "50%",
              transform: `rotate(${dialAngleDeg}deg) scale(${dialPressed ? 0.94 : 1})`,
              background:
                "conic-gradient(from 0deg, #32394A, #1B202C, #3D4559, #181C26, #353D50, #1B202C, #32394A)",
              boxShadow: dialPressed
                ? "0 4px 12px rgba(0,0,0,0.85), inset 0 3px 10px rgba(0,0,0,0.7)"
                : "0 14px 28px rgba(0,0,0,0.78), inset 0 2px 3px rgba(255,255,255,0.22)",
              border: "2px solid rgba(255,255,255,0.14)",
              position: "relative",
              display: "flex",
              alignItems: "center",
              justifyContent: "center",
            }}
          >
            {/* Knurling tick marks */}
            {Array.from({ length: 24 }).map((_, idx) => (
              <div
                key={idx}
                style={{
                  position: "absolute",
                  width: 2,
                  height: 8,
                  background: "rgba(255,255,255,0.22)",
                  top: 3,
                  left: "50%",
                  marginLeft: -1,
                  transformOrigin: "1px 78px",
                  transform: `rotate(${idx * 15}deg)`,
                  borderRadius: 1,
                }}
              />
            ))}

            {/* Inner brushed cap */}
            <div
              style={{
                width: 124,
                height: 124,
                borderRadius: "50%",
                background:
                  "radial-gradient(circle at 35% 30%, #2D3446 0%, #151923 70%, #0D1017 100%)",
                border: "1px solid rgba(255,255,255,0.09)",
                position: "relative",
                display: "flex",
                alignItems: "center",
                justifyContent: "center",
              }}
            >
              {/* Luminous rotation notch */}
              <div
                style={{
                  position: "absolute",
                  top: 12,
                  width: 6,
                  height: 18,
                  borderRadius: 3,
                  background: accentColor,
                  boxShadow: `0 0 12px ${accentColor}`,
                }}
              />
              <div
                style={{
                  fontSize: 11,
                  letterSpacing: 2.2,
                  color: "rgba(255,255,255,0.42)",
                  fontWeight: 650,
                  transform: `rotate(${-dialAngleDeg}deg)`,
                }}
              >
                AU05
              </div>
            </div>
          </div>
        </div>

        {/* 3 Programmable Mechanical Keys Column */}
        <div
          style={{
            marginTop: 26,
            display: "flex",
            flexDirection: "column",
            gap: 16,
            width: 192,
          }}
        >
          {/* Key 0: Mic Button */}
          <KeyCap
            label={keyLabels.mic[0]}
            sub={keyLabels.mic[1]}
            pressed={micPressed}
            glowColor={micPressed || micLedBlinking ? "#EF4444" : accentColor}
            ledAlpha={micLedBlinking ? micBlink : micPressed ? 0.95 : 0.22}
            icon={
              <svg width="19" height="19" viewBox="0 0 24 24" fill="none">
                <rect x="9" y="3" width="6" height="11" rx="3" stroke="currentColor" strokeWidth="2.1" />
                <path d="M5 11a7 7 0 0 0 14 0" stroke="currentColor" strokeWidth="2.1" strokeLinecap="round" />
                <path d="M12 18v3" stroke="currentColor" strokeWidth="2.1" strokeLinecap="round" />
              </svg>
            }
          />

          {/* Key 1: Confirm Button */}
          <KeyCap
            label={keyLabels.confirm[0]}
            sub={keyLabels.confirm[1]}
            pressed={confirmPressed}
            glowColor={
              confirmHoldProgress > 0.1
                ? "#F59E0B"
                : confirmPressed
                ? "#22C55E"
                : accentColor
            }
            ledAlpha={confirmPressed || confirmHoldProgress > 0.1 ? 1 : 0.22}
            holdProgress={confirmHoldProgress}
            icon={
              <svg width="19" height="19" viewBox="0 0 24 24" fill="none">
                <path d="M5 12.5l4.5 4.5L19 7.5" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" strokeLinejoin="round" />
              </svg>
            }
          />

          {/* Key 2: Lower Custom Button */}
          <KeyCap
            label={keyLabels.reject[0]}
            sub={keyLabels.reject[1]}
            pressed={rejectPressed}
            glowColor={
              rejectHoldProgress > 0.15
                ? "#F97316"
                : rejectPressed
                ? "#06B6D4"
                : accentColor
            }
            ledAlpha={rejectPressed ? 1 : 0.22}
            holdProgress={rejectHoldProgress}
            icon={
              <svg width="18" height="18" viewBox="0 0 24 24" fill="none">
                <path d="M6 6l12 12M18 6L6 18" stroke="currentColor" strokeWidth="2.3" strokeLinecap="round" />
              </svg>
            }
          />
        </div>

        {/* Subtle bottom brand engraving */}
        <div
          style={{
            position: "absolute",
            bottom: 14,
            fontSize: 10,
            letterSpacing: 2.4,
            color: "rgba(148,163,184,0.38)",
            fontWeight: 600,
          }}
        >
          PROGRAMMABLE · AU05
        </div>
      </div>

      {/* Live Gesture Callout Badge under Hardware */}
      <div
        style={{
          marginTop: 18,
          minHeight: 52,
          display: "flex",
          flexDirection: "column",
          alignItems: "center",
          justifyContent: "center",
        }}
      >
        {gestureBadge && (
          <div
            style={{
              padding: "7px 17px",
              borderRadius: 999,
              background: `${accentColor}22`,
              border: `1.5px solid ${accentColor}AA`,
              boxShadow: `0 0 24px ${accentColor}44`,
              color: "#F8FAFC",
              fontSize: 15,
              fontWeight: 700,
              letterSpacing: 0.5,
              display: "flex",
              alignItems: "center",
              gap: 8,
              whiteSpace: "nowrap",
            }}
          >
            <span
              style={{
                width: 8,
                height: 8,
                borderRadius: 4,
                background: accentColor,
                boxShadow: `0 0 8px ${accentColor}`,
              }}
            />
            {gestureBadge}
          </div>
        )}
        {gestureSub && (
          <div
            style={{
              marginTop: 5,
              fontSize: 12.5,
              color: "#94A3B8",
              fontWeight: 500,
              textAlign: "center",
            }}
          >
            {gestureSub}
          </div>
        )}
      </div>
    </div>
  );
};

const KeyCap: React.FC<{
  icon: React.ReactNode;
  label: string;
  sub: string;
  pressed: boolean;
  glowColor: string;
  ledAlpha: number;
  holdProgress?: number;
}> = ({ icon, label, sub, pressed, glowColor, ledAlpha, holdProgress = 0 }) => {
  return (
    <div
      style={{
        position: "relative",
        height: 62,
        borderRadius: 16,
        overflow: "hidden",
        background: pressed
          ? "linear-gradient(180deg, #1B2130 0%, #141822 100%)"
          : "linear-gradient(180deg, #272E40 0%, #1B202E 100%)",
        transform: `translateY(${pressed ? 2 : 0}px) scale(${pressed ? 0.97 : 1})`,
        border: `1.5px solid ${pressed ? glowColor : "rgba(255,255,255,0.11)"}`,
        boxShadow: pressed
          ? `0 2px 8px rgba(0,0,0,0.8), 0 0 22px ${glowColor}66`
          : `0 8px 16px rgba(0,0,0,0.55), inset 0 1px 1px rgba(255,255,255,0.15)`,
        display: "flex",
        alignItems: "center",
        padding: "0 14px",
        gap: 11,
        boxSizing: "border-box",
      }}
    >
      {holdProgress > 0.01 && (
        <div
          style={{
            position: "absolute",
            left: 0,
            top: 0,
            bottom: 0,
            width: `${Math.min(100, holdProgress * 100)}%`,
            background: `linear-gradient(90deg, ${glowColor}28, ${glowColor}58)`,
          }}
        />
      )}

      <div
        style={{
          position: "relative",
          color: pressed || ledAlpha > 0.4 ? glowColor : "#CBD5E1",
          display: "flex",
          alignItems: "center",
          filter: ledAlpha > 0.4 ? `drop-shadow(0 0 6px ${glowColor})` : "none",
          flexShrink: 0,
        }}
      >
        {icon}
      </div>
      <div style={{ position: "relative", flex: 1, minWidth: 0 }}>
        <div
          style={{
            fontSize: 12.5,
            fontWeight: 680,
            color: "#F1F5F9",
            whiteSpace: "nowrap",
            overflow: "hidden",
            textOverflow: "ellipsis",
          }}
        >
          {label}
        </div>
        <div style={{ fontSize: 9.8, color: "#94A3B8", letterSpacing: 0.9 }}>{sub}</div>
      </div>
      <div
        style={{
          position: "relative",
          width: 7,
          height: 7,
          borderRadius: 4,
          background: glowColor,
          opacity: ledAlpha,
          boxShadow: `0 0 10px ${glowColor}`,
          flexShrink: 0,
        }}
      />
    </div>
  );
};
