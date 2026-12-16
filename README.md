# Relay 1.6 for Apple Silicon

Open Relay-1.6.app on the original Mac. Use Setup to choose DeepSeek or OpenAI, enter a fresh provider key, save in Keychain and test it. This sends a greeting and may incur a small charge. Keys are separate for each provider. Never put them in source files. To remove a stored key, use Keychain Access and search for local.interview.relay.

Choose Candidate to import text PDF, DOCX or UTF-8 TXT documents. Review extracted text. Scans need OCR first. Press Save to persist a profile. Saved profiles are unencrypted JSON in ~/Library/Application Support/InterviewRelay. The transcript is in memory only. Clear it between sessions. Stop cancels pending requests and discards unfinished audio.

In Live choose a running application (all its tabs), Mac audio (all system playback), or Microphone. Use a practice recording first, and switch off Persian translation, all three coaching options and Smart replies to test without a key. Relay remembers the permission checkbox across launches, Clear, sources, modes and providers. Uncheck it while idle to withdraw the saved choice. Review the sharing notice for each use, then press Start. Grant macOS Screen & System Audio Recording or Microphone access if prompted. Reopen Relay if macOS requires it. If the source is silent try Mac audio with unrelated apps muted. Allow pauses for recognition. Fast is enabled by default. It starts a draft around 1.5 seconds into continuous speech and revises the card after a pause or 3.6 seconds. Adjacent windows share 0.6 seconds of audio when cut mid-speech. This can still cause omissions or repetitions. Drafts may change. Only completed segments receive interview coaching. Fast mode may increase API usage. Uncheck Fast before starting for longer segments without drafts. Provider and network latency are additional. Wait for the last result before stopping.

## Saved questions and answers

In Candidate, click Add question, enter the question and exact answer, then click Save. Each profile has its own list in the local profiles.json file. Older profiles start with an empty list. The first complete matching pair wins. Relay compares a single completed turn, ignoring case, whitespace differences and ending question marks, periods and exclamation marks. A paraphrase or a question split across turns may miss.

Suggested answer and Smart replies display the saved text directly. Automatic Smart replies still respects Manual mode and microphone exclusions. Rewriting and Persian advice are suppressed on matches. If you enable Key points, the selected provider receives the matched answer to make memory cues. Persian translation can still translate the question. Live cloud features require a configured key even if a particular answer is local.

For other questions, Relay asks the provider to use simple spoken English, ground claims in the CV and additional facts, and treat the job description as context. Check generated answers before using them.

## Live controls

Choose any combination before starting. Stop before changing cloud features. Original is always visible when Persian translation is off. With translation enabled you can show or hide the original during capture.

- Persian translation translates the latest speech using one previous fragment when coaching is inactive.
- Key points requests 3–5 English bullets with a highlighted keyword and a short spoken sentence, fewer when evidence is limited.
- Suggested answer requests a short spoken English answer.
- Persian advice requests one coaching tip in Persian.
- Smart replies opens a separate response panel, with or without translation.

The three coaching options share one request with any enabled translation. Coaching applies to completed segments other than Me and asks for notes only on interview questions or requests. These requests use up to five preceding fragments and also send the first 20,000 characters of CV, 10,000 of role and 6,000 of notes on each request. Remove private information, get consent for processing and coaching, and check generated answers. Provider usage charges apply. Clear before changing candidates. The pin changes window level and does not hide content from screen sharing.

## Smart replies in 1.6

In Live choose Smart replies, review the sharing notice and check that your saved permission still applies. If enabled, Persian translation continues in the transcript. The separate panel stays in place as the conversation scrolls. Select a reply mode:

- Manual waits for Suggest Reply (Option-Space while Live is active) or Follow-up. Both use the latest completed turn other than Me. Follow-up asks one relevant question.
- Smart defaults to a one-second wait after a final segment. Local phrase rules look for questions, interview prompts and selected company statements. Detection can miss indirect requests or misread a pause. Use the buttons to override it.
- Auto also responds to most statements of four or more words. Automatic suggestions skip Me, drafts and microphone-only audio. Typed prompts are eligible. A new segment cancels the pending timer. Automatic suggestions skip a turn if a reply is still streaming at the end of the wait.

Regenerate, Shorter, Expand and فارسی use the pinned prompt even if new speech arrives. فارسی requests a Persian translation of the English suggestion. Stop or Clear dismisses the panel. Suggestions are for review and are never spoken or sent to meeting participants.

Each suggestion request sends the selected turn, up to eight previous segments from this session with speaker labels, the candidate fields within the limits above and, for revisions, the prior suggestion. Use only with permission. Clear before switching candidates.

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

Run Relay-1.6.app/Contents/MacOS/Relay --test after installing a speech model. Add --with-sortformer to exercise the installed Sortformer model. Relay 1.6 uses CPU-only Core ML for Sortformer to avoid a crash observed with automatic device selection. The offline smoke test uses Homebrew's jfk.wav, PCM conversion, voice segmentation, generated provider requests and a simulated Persian server event. It does not access live accounts or capture live sound.
