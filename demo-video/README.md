# VibeDial Demo Video (Code-to-Video with Remotion + Neural TTS)

Reproducible 1080p H.264 showcase video built with **Remotion (React + TypeScript)**, **Azure Neural TTS (`edge-tts`)**, and synthesized tactile mechanical dial/switch SFX.

## Re-generate Audio & Render Video

```bash
# 1. Generate neural TTS narration + tactile SFX + src/audioManifest.json
pip install edge-tts
python3 generate_audio.py

# 2. Install Remotion dependencies & render 1080p MP4
npm install
npm run render
```

Output: `out/VibeDial-demo.mp4`
