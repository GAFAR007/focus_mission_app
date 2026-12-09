# Free Christmas voice pack

The app ships 41 generic MP3 recordings (about 2 MB). It does not call a speech API, run inference in a student's browser, use browser speech synthesis, record a microphone, or transmit a student's name. The speech API budget is zero. Existing hosting, internet and authoring computer costs are separate.

## Provenance and licensing

- Model: [hexgrad/Kokoro-82M v1.0](https://huggingface.co/hexgrad/Kokoro-82M), Apache-2.0. Model files are authoring inputs and are not shipped to students.
- Local inference: [thewh1teagle/kokoro-onnx](https://github.com/thewh1teagle/kokoro-onnx), MIT, version 0.6.1. Full MIT and Apache notices are included beside the audio assets. No paid provider SDK or credential is present.
- ONNX model/voice bank: [official model-files-v1.1 release](https://github.com/thewh1teagle/kokoro-onnx/releases/tag/model-files-v1.1), kokoro-v1.0.onnx and voices-v1.0.bin.
- Santa: bm_george, British English. Snowdrop: af_heart, American English. Jingles (internal ID pip): am_puck, American English. Holly (internal ID fern): bf_emma, British English. These are fixed synthetic identities; no real person's voice is cloned by this implementation.

Each line has a stable character/emotion ID, caption, voice ID, duration, SHA-256 and 10 Hz amplitude envelope in the manifest. Mouth movement follows actual playback position and closes on end, stop, errors or hidden pages. Only one recording plays at a time. A character tap cancels the pending conversation. Late/off-screen turns are skipped, not replayed as a backlog.

## Authoring a revised pack

Use a local Python 3.12 environment with kokoro-onnx==0.6.1, soundfile==0.14.0 and ffmpeg available. Download the two model inputs from the official release into a directory outside either repository. From the paired backend checkout:

```sh
KOKORO_MODEL_DIR=/absolute/path/to/local/model-files \
KOKORO_PYTHON=/absolute/path/to/venv/bin/python \
node src/utils/buildChristmasVoices.js
```

The utility accepts only the reviewed generic source catalog, performs local inference, and writes the sibling app's assets/sounds/christmas/voices directory. It has no cloud fallback. Update the pack version when revising approved recordings; listen to the actual outputs before release and approval. Software and model downloads are not runtime requests.

## Staff and student controls

Management opens Student appearance, expands Voice Studio, chooses a character and reviewed line, and plays the actual recording beside its character. Approval is saved with Apply theme. The persisted management source role is checked on the backend; assigned teachers can adjust themes/motion without altering approval. Student pack approval remains a management decision. Once approved, character voices and sound effects default to enabled; animation follows the saved staff limit. The owner approved Christmas, Interactive motion and the free pack for the current school roster. Teachers use the same Interactive world with this owner-approved free pack. Students and teachers can reduce motion, pause, mute effects or turn voices off. A personal mute remains in effect during preference refreshes. A character greeting is still required to unlock playback; no sound starts on page load.

There is no arbitrary dialogue input, live personalised speech, provider comparison or cloud regenerate button: those would require an additional service and cannot be honestly delivered by this free static pack. Dialogue edits/regeneration are an offline authoring operation. Voice Studio previews the released pack and records the staff approval choice; it never implies a generation request occurred.

## Acceptance limits

Automated checks cover file integrity, decodability, four distinct voice IDs, mouth timing, queue cancellation, no browser-TTS fallback, school/role approval and preservation of older theme clients. Rendered production widgets are checked at phone, tablet and desktop widths in both background modes. These checks do not prove natural laughter, emotional acting, pronunciation of personal names, speaker quality or physical-device playback. Personal names are deliberately not spoken. A human should audition all four voices/emotions in Voice Studio; the pack stays off for students until management approves it. Browser automation availability and signed-in production acceptance are reported separately from the release checks.
