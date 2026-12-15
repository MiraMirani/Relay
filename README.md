# Relay for Apple Silicon

Open Relay.app on the original Mac. Use Setup to choose DeepSeek or OpenAI, enter a fresh provider key, save in Keychain and test it. This sends a greeting and may incur a small charge. Keys are separate for each provider. Never put them in source files. To remove a stored key, use Keychain Access and search for local.interview.relay.

Choose Candidate to import text PDF, DOCX or UTF-8 TXT documents. Review extracted text. Scans need OCR first. Press Save to persist a profile. Saved profiles are unencrypted JSON in ~/Library/Application Support/InterviewRelay. The transcript is in memory only. Clear it between sessions. Stop cancels pending requests and discards unfinished audio.

In Live choose a running application (all its tabs), Mac audio (all system playback), or Microphone. Use a practice recording first, and choose Transcript only to test without a key. Confirm permission, then press Start. Grant macOS Screen & System Audio Recording or Microphone access if prompted. Reopen Relay if macOS requires it. If the source is silent try Mac audio with unrelated apps muted. Allow pauses for recognition. Fast is enabled by default. It starts a draft around 1.4 seconds into continuous speech and revises the card after a pause or 3.6 seconds. Adjacent windows share 0.6 seconds of audio when cut mid-speech. This can still cause omissions or repetitions. Drafts may change. Only completed segments receive interview coaching. Fast mode may increase API usage. Uncheck Fast before starting for longer segments without drafts. Provider and network latency are additional. Wait for the last result before stopping.

Persian sends the current transcript fragment and one preceding fragment to the selected provider. Key points and Full coaching use up to five preceding fragments and also send the first 20,000 characters of CV, 10,000 of role and 6,000 of notes on each request. Remove private information, get consent for processing and coaching, and check generated answers. Provider usage charges apply. Clear before changing candidates. The pin changes window level and does not hide content from screen sharing.

## Conversation view in 1.2

Click **Preview conversation** with English selected to explore sample dialogue offline. Exit preview to start listening. In translation modes the source text starts hidden. Toggle English or Norwegian at any time. Transcript only always shows the source. Use Follow to stay at the newest turn or switch it off to scroll back. The text menu controls size, timestamps and compact spacing.

Speakers estimates voice changes from pitch and spectral characteristics locally. It assigns up to six anonymous labels per input session and discards the voice profiles on stop. One estimate is made per segment. A switch inside a segment, similar voices, very short replies, noise and overlapping speech can all lead to incorrect grouping. Disable Speakers to group by audio source instead. A gap of about 12 seconds can start a fresh block. Click a speaker label to rename it or use the turn menu to assign just one block, split off its last phrase, copy the displayed text, retry or shorten the latest phrase. Clear between meetings to reset labels.

Add mic is off by default. It adds your microphone as Me alongside the selected meeting app or system audio. Wear headphones. Both channels are transcribed, and both send text in cloud modes. The mic channel skips coaching on its own turns. Recent microphone text can be part of the following request. Simultaneous channels may appear in recognition order. No voice samples are saved.

## Build

This source package targets the original M3 Pro Mac with macOS 27.2, Apple command line tools and Homebrew whisper-cpp 1.9.2 plus ggml 0.23 under /opt/homebrew. Run bash build.sh in this folder. This is an ad hoc signed local build and depends on those installed libraries. A rebuild may require granting permissions again. Models and keys are excluded from this source archive. Use Setup to download multilingual Whisper base or provide a local ggml-base.en.bin as English.bin before building. Model source https://huggingface.co/ggerganov/whisper.cpp

Run Relay.app/Contents/MacOS/Relay --test after installing a model. The offline smoke test uses Homebrew's jfk.wav, PCM conversion, voice segmentation, generated provider requests and a simulated Persian server event. It does not access live accounts or capture live sound.
