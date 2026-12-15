# Relay for Apple Silicon

Open Relay.app on the original Mac. Use Setup to choose DeepSeek or OpenAI, enter a fresh provider key, save in Keychain and test it. This sends a greeting and may incur a small charge. Keys are separate for each provider. Never put them in source files. To remove a stored key, use Keychain Access and search for local.interview.relay.

Choose Candidate to import text PDF, DOCX or UTF-8 TXT documents. Review extracted text. Scans need OCR first. Press Save to persist a profile. Saved profiles are unencrypted JSON in ~/Library/Application Support/InterviewRelay. The transcript is in memory only. Clear it between sessions. Stop cancels pending requests and discards unfinished audio.

In Live choose a running application (all its tabs), Mac audio (all system playback), or Microphone. Use a practice recording first, and choose Transcript only to test without a key. Confirm permission, then press Start. Grant macOS Screen & System Audio Recording or Microphone access if prompted. Reopen Relay if macOS requires it. If the source is silent try Mac audio with unrelated apps muted. Allow pauses for recognition. The app segments at pauses or around ten seconds. It does not identify speakers. Wait for the last result before stopping.

Persian sends the current transcript fragment and up to five preceding fragments to the selected provider. Key points and Full coaching also send the first 20,000 characters of CV, 10,000 of role and 6,000 of notes on each request. Remove private information, get consent for processing and coaching, and check generated answers. Provider usage charges apply. Clear before changing candidates. The pin changes window level and does not hide content from screen sharing.

## Build

This source package targets the original M3 Pro Mac with macOS 27.2, Apple command line tools and Homebrew whisper-cpp 1.9.2 plus ggml 0.23 under /opt/homebrew. Run bash build.sh in this folder. This is an ad hoc signed local build and depends on those installed libraries. A rebuild may require granting permissions again. Models and keys are excluded from this source archive. Use Setup to download multilingual Whisper base or provide a local ggml-base.en.bin as English.bin before building. Model source https://huggingface.co/ggerganov/whisper.cpp

Run Relay.app/Contents/MacOS/Relay --test after installing a model. The offline smoke test uses Homebrew's jfk.wav, PCM conversion, voice segmentation, generated provider requests and a simulated Persian server event. It does not access live accounts or capture live sound.
