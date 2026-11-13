# Nova

A free, on-device macOS voice assistant that lives in the notch. It's a personal tool and a public portfolio project.

- **Plan, commands and phases:** `PLAN.md`. Read it first and work one phase at a time.
- **Visual system:** `DESIGN.md`. All UI follows its tokens and Do's/Don'ts, especially: amber appears only while the mic is open, the notch pill is pure black, and Nova is a lil robot with headphones and two little arms and a small laptop for longer jobs (see DESIGN.md → The robot), and nothing else is added to him.

## Layout
- `App/`: the SwiftUI/AppKit app target (UI only, kept thin)
- `Packages/NovaKit/`: all logic (face state, routing, tools, model backends), with unit tests
- `project.yml`: XcodeGen spec. Never hand-edit `Nova.xcodeproj`; it is generated and gitignored.
- `Portfolio/`: the showcase site (phase 7)

## Commands
- `make test`: run NovaKit tests (fast; run after every logic change)
- `make build`: regenerate the project and build the app
- `make run`: build and launch

## Rules
- $0 to run: on-device by default (Apple Speech, Foundation Models, Vision, AVSpeechSynthesizer, local Ollama). Cloud backends are optional and off by default.
- Logic goes in NovaKit with a test; the App target only wires up UI.
- Anything that writes files, edits code, pushes, kills processes or deletes must go through the confirmation ("wink") step. Shell commands run only from the allowlist.
- Swift 6 strict concurrency; UI code is `@MainActor`.
- Use Swift Testing (`import Testing`), not XCTest.
