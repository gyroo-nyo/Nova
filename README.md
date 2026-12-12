# Nova

**A voice assistant that lives in your MacBook's notch.** A lil robot sits on the edge of the notch with his headphones on. Say "Hey Nova", in English or Hinglish, and he pulls them off, listens, does the job and reports back in a line or two. Everything runs on your Mac: no API keys, no cloud, $0 to run.

<p align="center"><img src="docs/ident-v2/nova-moods.gif" width="640" alt="Nova's moods: grooving, listening, thinking, panicking on his laptop, thumbs up, oops, a wink, gaming, a movie night and asleep"></p>

[![CI](https://github.com/gyroo-nyo/nova/actions/workflows/ci.yml/badge.svg)](https://github.com/gyroo-nyo/nova/actions/workflows/ci.yml)
![Swift 6](https://img.shields.io/badge/Swift-6-orange) ![macOS 26+](https://img.shields.io/badge/macOS-26%2B-black) ![On-device](https://img.shields.io/badge/runs-on--device-green)

## What you can say

| Say | Nova |
|---|---|
| "Hey Nova, play some Kendrick" | Plays the artist's best album from track 1 in Apple Music. "Play more" moves to the next one. |
| "Late-night debugging ke liye kuch chala do" | Picks a song for the moment, leaning toward artists you already play |
| "Send this error to Claude" | Screenshots the window (after you confirm), sends it to the Claude, ChatGPT or Gemini app, and brings the answer back to the notch |
| "Kya dikkat hai?" / "what's wrong here?" | Reads your selection, the file open in VS Code or Xcode, and the error on screen, and says what's wrong in a line. A local model (Ollama) does it, so no code leaves your Mac |
| "Fix this" | Fixes the selection or the open file, shows you the change and waits for ⏎ before touching anything |
| "Paste it" | Pastes the AI's answer or code back where you were |
| "Search this" / "search X on GitHub" | Searches the selected text or what you said, in your browser |
| "Who is…" / "price of…" | Opens Google's AI Mode with the answer |
| "What's on port 3000?" | Tells you which process is listening |
| "I want to watch Severance" | Opens it in Stremio where you left off |
| "Open Titanfall 2" / "launch P3R" / "Zen kholo" | Opens a game from CrossOver, Steam or your Mac (connected drives too), or any app |
| "Proofread this" | Fixes the spelling and grammar of the selected text, in place |
| Anything else | A short reply from the on-device Apple model |

Hold **right ⌘** to talk instead of saying "Hey Nova": he listens until you let go. Turn on **Watch Claude Code** in Settings and he tells you when Claude Code is done or needs you.

Say **"What can you do?"** for the full list.

The robot is the whole interface. He bobs to a beat while idle, turns his eyes amber only while the mic is open, works on a little laptop during slow jobs, lies on his sofa playing a game on a tiny TV while you're gaming (or sits side-on eating popcorn in front of it while you watch a movie or series), walks along under the notch pointing at the important words while he answers, and gives a green thumbs up when a job is done. When you open your Mac from sleep he's caught napping, z's drifting off his head, then blinks awake with a hop. He has no voice and hardly any sounds: four tiny sounds (done, oops, "sure?", and a soft "on-it, on-it"), synthesized in code from one little motif, with a menu toggle to mute them. While he types on his laptop he panics cutely: "on it, on it!" in text and chirps, trembling, eyes darting.


## How it works

```mermaid
flowchart LR
    Mic --> Live["Apple SpeechAnalyzer<br/>live words + wake word"]
    Mic --> VAD["Mic level<br/>end of speech"]
    VAD --> Whisper["WhisperKit<br/>whole-clip transcript"]
    Live --> Pick["FinalTranscript<br/>+ VocabularyFixer"]
    Whisper --> Pick
    Pick --> Router["Router<br/>English + Hinglish phrases"]
    Router --> Tools["Tools: Music, search,<br/>ask an AI, port, Stremio, games"]
    Router --> Code["Ollama qwen3:8b<br/>(explain, fix)"]
    Code --> HUD
    Router --> Chat["Apple Foundation Models<br/>(chat)"]
    Tools --> HUD["Notch HUD + robot<br/>SwiftUI / AppKit"]
    Chat --> HUD
```

- **`Packages/NovaKit`**: all logic (speech decisions, routing, tools, the robot's poses and walk), with **174 unit tests** in Swift Testing.
- **`App/`**: a thin SwiftUI/AppKit layer: the click-through notch panel, the robot and the mic.
- **Swift 6 strict concurrency** throughout, and CI builds and tests every push.

### The interesting problems

- **Hinglish speech.** Apple's recognizer turned "kya dikkat hai" into "Yadikatesh". Nova uses Apple's live recognizer for the wake word and the words as you speak, then runs on-device **Whisper** (large-v3 turbo) with a romanized Hinglish prompt on the whole clip for the final text. If Whisper takes more than 8 seconds, Apple's text is used instead.
- **A wake word for a made-up name.** Recognizers hear "Nova" as "Nurva", "nava" or "Oinava". The matcher accepts any word with the sound skeleton *n…v…vowel* (with up to 3 merged-in letters in front) and rejects "never", "novel" and "supernova". The rules came from real misrecognitions and are covered by tests.
- **Knowing when you're done.** The mic level, not the recognizer, decides when you've stopped (about 0.8s of silence). Recognizer finals can arrive 7–11 seconds late.
- **Push-to-talk beats guessing.** Holding right ⌘ gives the exact clip, so nothing is cut off early and background chatter can't wake him; Whisper then transcribes that clip, in English mode too.
- **Playing the right music.** "Play X" can mean a song or an artist. Nova checks the search results to decide: "blinding lights" plays The Weeknd's song, and "black pink" plays BLACKPINK even though someone has a song called "Black Pink". For artists it reads their Apple Music page for the best albums and starts the right track by selecting its row in Music through Accessibility.
- **No API keys for AI.** "Ask Claude" drives your own Claude, ChatGPT or Gemini desktop app, signed in to your account, then reads the answer back.
- **Code help that stays on your Mac.** "Kya dikkat hai" gathers context in order (your selection, then the file open in the front window via Accessibility, then the error read off the screen with Vision OCR) and asks a local qwen3 through Ollama. "Fix this" asks for small SEARCH/REPLACE edits rather than a whole file (a 7B model rewrites files badly), applies them even when the model gets the indentation wrong, refuses to touch a file with unsaved changes, and keeps the old version.
- **Safe by default.** Anything that sends a screenshot off your Mac, writes, edits code or pushes needs your confirmation first: the robot winks and waits for ⏎. Shell commands come only from an allowlist.

The visual system (tokens, the robot's anatomy and every motion rule) is written down in [DESIGN.md](DESIGN.md).

## Install it on your Mac

You need an **Apple Silicon Mac on macOS 26+** with **Apple Intelligence turned on** (System Settings → Apple Intelligence & Siri).

**Download:** get **[Nova-0.1.0.dmg](https://github.com/gyroo-nyo/nova/releases/latest/download/Nova-0.1.0.dmg)**, open it and drag Nova into Applications. Nova isn't notarized yet (that needs a paid Apple developer account), so the first launch is blocked: open **System Settings → Privacy & Security**, scroll down, click **Open Anyway** next to Nova, then allow the microphone and speech prompts. Code help also wants [Ollama](https://ollama.com) with `ollama pull qwen3:8b`; everything else works without it.

**Or build it yourself** (needs **Xcode 26+**):

```sh
git clone https://github.com/gyroo-nyo/nova.git nova && cd nova
brew install xcodegen
sh scripts/make-signing-cert.sh   # once: a local signing cert, so macOS remembers Nova's permissions
make install                      # builds Nova into ~/Applications and opens it
```

Then say **"Hey Nova"**, or press **⌥Space** to talk without the wake word. Updating later: `git pull && make install`.

**Code help** ("kya dikkat hai", "fix this") needs Ollama and a coding model (about 5 GB):

```sh
brew install ollama && brew services start ollama
ollama pull qwen3:8b
```

Without it, "kya dikkat hai" asks your AI app instead. To use another model: `defaults write dev.nova.Nova ollamaModel <name>`.

**Hinglish:** turn on **Switch to Hinglish mode** in the menu bar. The first launch downloads the Whisper model (a few hundred MB).

**Permissions** (macOS asks the first time each is needed; you can change them in System Settings → Privacy & Security):

| Permission | For |
|---|---|
| Microphone, Speech Recognition | hearing you (all on device) |
| Accessibility | reading selected text, pasting into AI apps and VS Code, starting songs in Music |
| Screen Recording | screenshots you send to an AI (always confirmed first) |
| Automation (Music, System Events) | playing and controlling music |

**Apps each feature uses** (you only need the ones you use):

| Feature | App |
|---|---|
| Music | Apple Music, with a subscription for full songs |
| Search and questions | your default browser |
| Ask an AI | the ChatGPT, Claude or Gemini desktop app, signed in |
| Code help | Ollama; VS Code, Xcode or any editor that shows the open file |
| Watch | Stremio, or a streaming site you pick the first time (change it under **Movie site…** in the menu) |

<details>
<summary><b>Good to know</b></summary>

- **Menu bar icon:** what he last heard, pause listening, History (⌘Y), Settings (⌘,), Hinglish mode, quit.
- **History:** every request with what he did and how long it took (hearing + doing). Stored only in `~/Library/Application Support/Nova`; turn it off in Settings.
- **Mic:** Nova uses the system input (your earphones when they're plugged in). To always use the built-in mic: `defaults write dev.nova.Nova micUID BuiltInMicrophoneDevice`, then restart Nova.
- **Fixed files:** the version before each fix is kept in `~/Library/Caches/Nova/fixes`.
- **Privacy:** nothing leaves your Mac except searches you ask for, song lookups (Apple's public iTunes and Apple Music pages) and what you send to an AI app yourself.
- **Permissions reset after every update?** Run `sh scripts/make-signing-cert.sh` once, then `make install` again.

</details>

## Develop

```sh
make test     # NovaKit unit tests (fast; run after every logic change)
make run      # Debug build and launch
make install  # Release build into ~/Applications
```

The Xcode project is generated from `project.yml` by XcodeGen, so don't edit `Nova.xcodeproj`. Working notes for contributors are in [CONTRIBUTING.md](CONTRIBUTING.md).

## Roadmap

| Phase | | Status |
|---|---|---|
| 0–2 | Notch app, the robot, push-to-talk, Hinglish speech | ✅ |
| 3 | Intent routing, chat, tool registry, confirmation step | ✅ |
| 4 | Search, music, ask another AI, watch | ✅ |
| 5 | Screen and editor context, local Ollama model, "kya dikkat hai?" and "fix this" | ✅ |
| 6 | Wake word, sound effects, history, settings, latency metrics | ✅ |
| 7 | README, demo GIF, architecture diagram | ✅ |

Details in [PLAN.md](PLAN.md).

## License

[MIT](LICENSE)
