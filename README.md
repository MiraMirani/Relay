<img src="Assets/Relay.png" width="112" alt="Relay app icon">

# Relay 3.9.1 for Apple Silicon

Open Relay-3.9.1.dmg and drag Relay into Applications on an Apple silicon Mac running macOS 15 or later. The standalone app includes English Whisper and the runtime libraries. This local build is ad hoc signed and has no Apple notarization. Use Setup to choose DeepSeek or OpenAI, enter a fresh provider key, save in Keychain and test it. This sends a greeting and may incur a small charge. Keys are separate for each provider. Never put them in source files. To remove a stored key, use Keychain Access and search for local.interview.relay.

Choose Candidate to import text PDF, DOCX or UTF-8 TXT documents. Review extracted text. Scans need OCR first. Press Save to persist a profile. Saved profiles are unencrypted JSON in ~/Library/Application Support/InterviewRelay. The transcript is in memory only. Clear it between sessions. Stop cancels pending requests and discards unfinished audio.

In Live choose a running application (all its tabs), Mac audio (all system playback), or Microphone. Use a practice recording first, and switch off Persian translation, and all three assistant outputs to test without a key. Relay remembers the permission checkbox across launches, Clear, sources, modes and providers. Uncheck it while idle to withdraw the saved choice. Review the sharing notice for each use, then press the play icon. Grant macOS Screen & System Audio Recording or Microphone access if prompted. Reopen Relay if macOS requires it. If the source is silent try Mac audio with unrelated apps muted. Allow pauses for recognition. Fast is enabled by default. It starts a draft around 1.5 seconds into continuous speech and revises the card after a pause or 3.6 seconds. Adjacent windows share 0.6 seconds of audio when cut mid-speech. This can still cause omissions or repetitions. Drafts may change. Only completed segments receive interview coaching. Fast mode may increase API usage. Uncheck Fast before starting for longer segments without drafts. Provider and network latency are additional. Wait for the last result before stopping.

## Prepared answers

Paste or import a document under Interview preparation or Additional facts, then click Save. Each profile stays in the local profiles.json file. Existing v1.6 notes and individual answers are supported. Use a numbered question on its own line ending in a question mark, or a prompt like “1. Tell me about yourself.” followed by the answer. Q: and A: lines also work. Use a ## heading before unrelated material. Check the detected count. Empty and single-word answers are flagged and skipped. Line breaks are normalized. Exact matching checks the completed turn and up to three preceding same-speaker fragments within 24 seconds, ignoring case, outer punctuation and whitespace differences. Previously saved individual answers take priority, followed by preparation and then notes.

Suggested answer displays exact matches verbatim. Key points, Persian advice and the shorter shortcut send the matched answer to the provider when requested. Translation may send the question separately.

For other questions, Relay asks the provider to use simple spoken English, ground claims in the CV and additional facts, and treat the job description as context. Check generated answers before using them.

## Display and shortcuts

Open the gear or press Command-Comma for Live, Assistant, Candidate, Appearance and Setup. Choose In-app or Floating in Assistant independently of Manual or Automatic. In-app starts with the full transcript until an answer arrives. Drag the divider to resize. Floating shows the same answer above other windows. Drag the top handle to move it. Drag the bottom-right arrow to resize. Drag horizontally to set the width. Height always follows the text up to the screen limit. Generate also suggests a conversational follow-up for statements. A full screen share may include the overlay.

With Relay active, use Shift-Command-F to change display, the × button or Escape to dismiss an answer, Shift-Command-H to hide or restore, Command-K to type a question and Command-L to start or stop. The Assistant menu includes Clear Transcript. Use Appearance to change text sizes and opacity. Preview conversation uses local sample data without starting capture.

## Live controls

Choose any combination before starting. Translation and original text can change while listening. Changing source, microphone, speaker detection, language or fast drafts restarts capture on Done and cancels pending requests. Original is always visible when Persian translation is off. With translation enabled you can show or hide the original during capture.

- Persian translation translates the latest speech using one previous fragment when coaching is inactive.
- Key points requests 3–5 English bullets with a highlighted keyword and a short spoken sentence, fewer when evidence is limited.
- Suggested answer requests a short spoken English answer.
- Persian advice requests one coaching tip in Persian.

## Interview Assistant

Manual is the default. Choose at least one output to show the panel. Select Generate or press Command-Return in Live after the latest completed turn finishes processing. Shift-Command-Return requests a shorter version for the latest turn. Use the transcript menu for an earlier question. Turn off all three outputs for translation alone.

Automatic uses the same outputs and skips drafts, Me, microphone-only audio and repeated questions within 12 seconds. Typed questions are eligible. For a Chrome video select Google Chrome and leave Add mic off.

Both modes send completed speech and recent context to the provider for question detection, combining translation when selected. Exact prepared matches skip detection. Manual waits for your action before producing assistance. The provider receives the candidate profile for generated answers and returns the selected outputs in a single generation request.

## Speaker recognition in 1.3

Open Setup and choose **Download and enable Sortformer**. Relay gets the model index directly from Hugging Face, downloads the Core ML files at one revision, checks their sizes and checksums, and runs a local two-second test before enabling the model. The model lives under ~/Library/Application Support/InterviewRelay/Sortformer_v2.1.mlmodelc. No paid key is required for local speaker recognition. Use **Test Sortformer** to check the installation again.

In Live, select Sortformer to label up to four voices from the meeting audio. Enable Add mic for an independent Me channel. Use headphones with dual capture. Start with medium sensitivity. Lower it if quiet sounds trigger false labels. Increase it if soft voices go undetected. Switch off Use Sortformer in Setup for the simpler acoustic tracker. Turning off the Live speaker checkbox groups by source only.

Sortformer processes a continuous 16 kHz stream independently of Whisper. Each speech fragment is assigned to the dominant speaker. Provisional labels can change as more audio arrives. Manual assignments override later corrections. Quiet speech, overlapping voices and a speaker change within a single fragment can still cause mistakes. Labels are local to a session and do not identify real people. The model never receives the candidate profile. Translation and coaching remain subject to the provider charges described above.

The source incorporates parts of FluidAudio under Apache 2.0. See Vendor/FluidAudio/LICENSE and NOTICE for the source revision and changes. The separately downloaded NVIDIA Streaming Sortformer v2.1 model converted to Core ML by Fluid Inference is licensed under CC BY 4.0. Model weights are excluded from this project.

## Conversation view

Click **Preview conversation** with English selected to explore sample dialogue offline. Exit preview to start listening. Use Original to display the English or Norwegian transcript alongside Persian. Use Follow to stay at the newest turn or switch it off to scroll back. The text menu controls size, timestamps and compact spacing.

When Sortformer is disabled, Speakers estimates voice changes from pitch and spectral characteristics locally. It assigns up to six anonymous labels per input session and discards the voice profiles on stop. One estimate is made per segment. A switch inside a segment, similar voices, very short replies, noise and overlapping speech can all lead to incorrect grouping. Disable Speakers to group by audio source instead. A gap of about 12 seconds can start a fresh block. Click a speaker label to rename it or use the turn menu to assign just one block, split off its last phrase, copy the displayed text, retry or shorten the latest phrase. Clear between meetings to reset labels.

Add mic is off by default. It adds your microphone as Me alongside the selected meeting app or system audio. Wear headphones. Both channels are transcribed and translation sends both channels as text when enabled. The mic channel skips coaching on its own turns. Recent microphone text can be part of the following request. Simultaneous channels may appear in recognition order. No voice samples are saved.

## Build

This source package targets the original M3 Pro Mac with macOS 27.2, Apple command line tools and Homebrew whisper-cpp 1.9.2 plus ggml 0.23 under /opt/homebrew. Run bash build.sh in this folder. This is an ad hoc signed local build and depends on those installed libraries. A rebuild may require granting permissions again. Models and keys are excluded from this source archive. Use Setup to download multilingual Whisper base or provide a local ggml-base.en.bin as English.bin before building. Model source https://huggingface.co/ggerganov/whisper.cpp

Run `bash package.sh` with English.bin available to create a standalone, ad hoc signed DMG. The script requires the Homebrew packages listed above and libomp.

Run Relay.app/Contents/MacOS/Relay --test after installing a speech model. Add --with-sortformer to exercise the installed Sortformer model. Relay 3.9.1 uses CPU-only Core ML for Sortformer to avoid a crash observed with automatic device selection. The offline smoke test uses Homebrew's jfk.wav, PCM conversion, voice segmentation, generated provider requests and a simulated Persian server event. It does not access live accounts or capture live sound.
