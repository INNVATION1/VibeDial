import React from "react";
import { Composition } from "remotion";
import manifest from "./audioManifest.json";
import { VibeDialVideo } from "./VibeDialVideo";

export const RemotionRoot: React.FC = () => {
  return (
    <Composition
      id="VibeDialDemo"
      component={VibeDialVideo}
      durationInFrames={manifest.totalFrames}
      fps={manifest.fps}
      width={1920}
      height={1080}
    />
  );
};
