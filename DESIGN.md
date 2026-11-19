---
version: alpha
name: Nova
description: A personal macOS voice assistant for developer workflows. It lives in the notch as a lil robot with headphones sitting on the notch's edge, listens, runs the task, and reports back in one or two lines.

colors:
  primary: "#F8AC3D"
  primary-ink: "#9E5711"
  hud: "#000000"
  hud-raised: "#1C1916"
  on-hud: "#EEE9E1"
  on-hud-muted: "#A9A49D"
  neutral: "#F3F0E9"
  surface: "#FCFAF6"
  on-surface: "#221D19"
  secondary: "#68625C"
  border: "#DDD8D1"
  neutral-dark: "#171412"
  surface-dark: "#221F1C"
  on-surface-dark: "#EAE6DE"
  secondary-dark: "#A6A09A"
  border-dark: "#383531"
  success: "#7CCD8E"
  success-ink: "#2C7043"
  error: "#ED7761"
  error-ink: "#B2392B"

typography:
  display:
    fontFamily: Recursive
    fontSize: 28px
    fontWeight: 700
    lineHeight: 1.1
    letterSpacing: -0.02em
    fontVariation: "'CASL' 1, 'MONO' 0"
  speech-lg:
    fontFamily: Recursive
    fontSize: 17px
    fontWeight: 400
    lineHeight: 1.3
    letterSpacing: -0.005em
    fontVariation: "'CASL' 1, 'MONO' 0"
  speech-md:
    fontFamily: Recursive
    fontSize: 15px
    fontWeight: 400
    lineHeight: 1.4
    fontVariation: "'CASL' 1, 'MONO' 0"
  body-md:
    fontFamily: Recursive
    fontSize: 13px
    fontWeight: 400
    lineHeight: 1.5
    fontVariation: "'CASL' 0, 'MONO' 0"
  body-sm:
    fontFamily: Recursive
    fontSize: 12px
    fontWeight: 400
    lineHeight: 1.45
    letterSpacing: 0.005em
    fontVariation: "'CASL' 0, 'MONO' 0"
  data-md:
    fontFamily: Recursive
    fontSize: 12px
    fontWeight: 400
    lineHeight: 1.45
    fontFeature: "'tnum' 1, 'liga' 0"
    fontVariation: "'CASL' 0, 'MONO' 1"
  data-sm:
    fontFamily: Recursive
    fontSize: 11px
    fontWeight: 400
    lineHeight: 1.4
    letterSpacing: 0.01em
    fontFeature: "'tnum' 1, 'liga' 0"
    fontVariation: "'CASL' 0, 'MONO' 1"
  label-caps:
    fontFamily: Recursive
    fontSize: 10px
    fontWeight: 700
    lineHeight: 1.3
    letterSpacing: 0.1em
    fontFeature: "'case' 1"
    fontVariation: "'CASL' 0, 'MONO' 1"
  keycap:
    fontFamily: Recursive
    fontSize: 11px
    fontWeight: 700
    lineHeight: 1
    fontVariation: "'CASL' 0, 'MONO' 1"

rounded:
  xs: 3px
  sm: 6px
  md: 12px
  lg: 20px
  full: 9999px

spacing:
  hair: 2px
  xs: 4px
  sm: 8px
  md: 12px
  lg: 16px
  xl: 24px
  eye-gap: 5px
  pill-height: 32px

components:
  # ---- The notch HUD (always dark: it is part of the bezel) ----
  hud-pill:
    backgroundColor: "{colors.hud}"
    textColor: "{colors.on-hud}"
    typography: "{typography.speech-lg}"
    rounded: "{rounded.full}"
    height: "{spacing.pill-height}"
    padding: "{spacing.md}"
  hud-expanded:
    backgroundColor: "{colors.hud}"
    textColor: "{colors.on-hud}"
    typography: "{typography.speech-lg}"
    rounded: "{rounded.lg}"
    padding: "{spacing.lg}"
  robot-head:
    backgroundColor: "{colors.on-hud}"
    textColor: "{colors.hud}"
    rounded: "{rounded.sm}"
    width: 20px
    height: 15px
  robot-visor:
    backgroundColor: "{colors.hud}"
    textColor: "{colors.on-hud}"
    rounded: "{rounded.xs}"
    width: 15px
    height: 8px
  robot-visor-listening:
    backgroundColor: "{colors.hud}"
    textColor: "{colors.primary}"
    rounded: "{rounded.xs}"
    width: 15px
    height: 8px
  robot-headphones:
    backgroundColor: "{colors.on-hud-muted}"
    textColor: "{colors.hud}"
    rounded: "{rounded.xs}"
  waveform:
    backgroundColor: "{colors.primary}"
    rounded: "{rounded.full}"
    width: 3px
    height: 14px
  hud-transcript:
    backgroundColor: "{colors.hud}"
    textColor: "{colors.on-hud-muted}"
    typography: "{typography.speech-md}"
  hud-reply:
    backgroundColor: "{colors.hud}"
    textColor: "{colors.on-hud}"
    typography: "{typography.speech-lg}"
  hud-output:
    backgroundColor: "{colors.hud-raised}"
    textColor: "{colors.on-hud}"
    typography: "{typography.data-md}"
    rounded: "{rounded.sm}"
    padding: "{spacing.sm}"
  hud-meta:
    backgroundColor: "{colors.hud-raised}"
    textColor: "{colors.on-hud-muted}"
    typography: "{typography.data-sm}"
  hud-label:
    backgroundColor: "{colors.hud}"
    textColor: "{colors.on-hud-muted}"
    typography: "{typography.label-caps}"
  hud-live-tag:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.hud}"
    typography: "{typography.label-caps}"
    rounded: "{rounded.xs}"
    padding: "{spacing.hair}"
  hud-result-ok:
    backgroundColor: "{colors.hud-raised}"
    textColor: "{colors.success}"
    typography: "{typography.data-sm}"
    rounded: "{rounded.xs}"
    padding: "{spacing.xs}"
  hud-result-fail:
    backgroundColor: "{colors.hud-raised}"
    textColor: "{colors.error}"
    typography: "{typography.data-sm}"
    rounded: "{rounded.xs}"
    padding: "{spacing.xs}"
  hud-keycap:
    backgroundColor: "{colors.hud-raised}"
    textColor: "{colors.on-hud}"
    typography: "{typography.keycap}"
    rounded: "{rounded.xs}"
    padding: "{spacing.xs}"

  # ---- Detached surfaces, light appearance ----
  page:
    backgroundColor: "{colors.neutral}"
    textColor: "{colors.on-surface}"
    typography: "{typography.body-md}"
  corner-hud:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.on-surface}"
    typography: "{typography.speech-lg}"
    rounded: "{rounded.md}"
    padding: "{spacing.lg}"
  greeting:
    backgroundColor: "{colors.neutral}"
    textColor: "{colors.on-surface}"
    typography: "{typography.display}"
  text-meta:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.secondary}"
    typography: "{typography.body-sm}"
  divider:
    backgroundColor: "{colors.border}"
    height: 1px
  live-text:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.primary-ink}"
    typography: "{typography.label-caps}"
  button-primary:
    backgroundColor: "{colors.on-surface}"
    textColor: "{colors.surface}"
    typography: "{typography.body-md}"
    rounded: "{rounded.sm}"
    padding: "{spacing.sm}"
  button-primary-hover:
    backgroundColor: "#3A342F"
    textColor: "{colors.surface}"
  button-secondary:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.on-surface}"
    typography: "{typography.body-md}"
    rounded: "{rounded.sm}"
    padding: "{spacing.sm}"
  input:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.on-surface}"
    typography: "{typography.data-md}"
    rounded: "{rounded.sm}"
    padding: "{spacing.sm}"
  input-error:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.error-ink}"
    typography: "{typography.body-sm}"
  result-ok:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.success-ink}"
    typography: "{typography.data-sm}"
  tooltip:
    backgroundColor: "{colors.on-surface}"
    textColor: "{colors.surface}"
    typography: "{typography.body-sm}"
    rounded: "{rounded.xs}"
    padding: "{spacing.xs}"

  # ---- Detached surfaces, dark appearance ----
  page-dark:
    backgroundColor: "{colors.neutral-dark}"
    textColor: "{colors.on-surface-dark}"
    typography: "{typography.body-md}"
  corner-hud-dark:
    backgroundColor: "{colors.surface-dark}"
    textColor: "{colors.on-surface-dark}"
    typography: "{typography.speech-lg}"
    rounded: "{rounded.md}"
    padding: "{spacing.lg}"
  text-meta-dark:
    backgroundColor: "{colors.surface-dark}"
    textColor: "{colors.secondary-dark}"
    typography: "{typography.body-sm}"
  divider-dark:
    backgroundColor: "{colors.border-dark}"
    height: 1px
  live-text-dark:
    backgroundColor: "{colors.surface-dark}"
    textColor: "{colors.primary}"
    typography: "{typography.label-caps}"
  button-primary-dark:
    backgroundColor: "{colors.on-surface-dark}"
    textColor: "{colors.neutral-dark}"
    typography: "{typography.body-md}"
    rounded: "{rounded.sm}"
    padding: "{spacing.sm}"
  input-error-dark:
    backgroundColor: "{colors.surface-dark}"
    textColor: "{colors.error}"
    typography: "{typography.body-sm}"
  result-ok-dark:
    backgroundColor: "{colors.surface-dark}"
    textColor: "{colors.success}"
    typography: "{typography.data-sm}"
---

# Nova

## Overview

Nova is a voice assistant for one developer, on one Mac, used dozens of times a day in bursts of five to thirty seconds. "Run the tests for the auth module." "What's on port 3000?" "Open a PR for this branch." It hears the request, does the work, and answers in one or two lines. Then it goes back to being a small black pill in the notch.

The direction is **Pocket Instrument**: the lineage of handheld synths, Braun pocket calculators and lab meters. These are objects with a single bright signal lamp, a warm plastic enclosure and labels printed in a small technical face. The cuteness comes from **character, not decoration**. Nova is a lil robot: a cream head with a black visor and two dot eyes, an antenna, a small torso and two dangling legs. He sits on the edge of the notch pill wearing headphones and bobbing his head to a beat, like a kid on a wall with music on. Most of the time he is the only thing on screen, and he does the job of every status indicator: when you call him he pulls his headphones down around his neck and hops up to listen, his eyes and antenna lamp turning amber; he wobbles while he thinks, hops when he answers, hops and gives you a green thumbs up when the build passes, and puts the headphones back on when he's done. He is drawn from a fixed set of simple shapes and nothing else, so he stays a character and never becomes an illustration. Everything around him stays minimal so he can be the personality.

What this gives up, on purpose:
- **Sleekness and luxury.** Nova looks like a friendly instrument, not a glass-and-gradient AI orb. It will never feel premium the way a luxury product does.
- **Room on screen.** Answers are capped at a few lines in the notch. Anything longer goes to the clipboard, a file or the terminal, never into a scrolling HUD.
- **A sci-fi Jarvis look.** The Jarvis inspiration shows up in competence and speed, not in holographic rings. There are no glows, scanlines or arc-reactor circles.

Nova follows macOS appearance, with one fixed exception. **The notch pill is always black**, in both light and dark mode, because it is an extension of the bezel. It must read as hardware with a lil guy sitting on it, not as a window sitting under the notch.

## Colors

The palette comes from one object: a small analog instrument with an **amber VU-meter lamp** behind a needle that moves when you speak. Every color is either the lamp, the enclosure, or the ink printed on it.

**The lamp (accent)**
- **Primary (#F8AC3D), VU amber.** The backlight of an analog level meter. It has exactly **one job: it means Nova is listening to you right now.** It lights the robot's eyes and antenna lamp while the mic is open, the waveform bars, and the small `LIVE` tag. When the mic closes, the amber goes out. Nothing else uses it: not buttons, links, focus rings or success states. Because it appears only while you are talking, any amber in your peripheral vision means "the mic is open". That is both a privacy signal and a usability signal.
- **Primary-ink (#9E5711), lamp printed on paper.** The same hue pushed down to a text-safe value (5.3:1 on Surface) for the rare case where the listening state must be shown as text on a light surface, such as "Listening…" in the history window. It has the same single job.

**The bezel (notch HUD, always dark)**
- **Hud (#000000), the bezel.** Pure black is used here and only here. The pill sits flush against the notch cutout, which is physically black, and any tint shows as a visible seam. This is the one place the system breaks its no-pure-black rule, and it does so because the hardware requires it.
- **Hud-raised (#1C1916).** A warm graphite step for command output blocks and keycaps inside the expanded pill. Depth inside the HUD comes from this step, never from borders or shadows.
- **On-hud (#EEE9E1) and On-hud-muted (#A9A49D).** Warm off-white for Nova's replies and output. The muted value is for your own transcript, so what you said reads quieter than what it answered (8.5:1 on Hud).

**The enclosure (detached surfaces: corner HUD, history and settings windows)**
- **Neutral (#F3F0E9) and Surface (#FCFAF6), light.** The warm off-white plastic of a 1970s pocket calculator. Neutral is the window background; Surface is a slightly brighter panel laid on it.
- **On-surface (#221D19).** Printed ink. A warm near-black carrying the enclosure's hue.
- **Secondary (#68625C).** Metadata: timestamps, durations, repo names.
- **Border (#DDD8D1).** Hairline rules.
- **Dark counterparts:** Neutral-dark (#171412), Surface-dark (#221F1C), On-surface-dark (#EAE6DE), Secondary-dark (#A6A09A), Border-dark (#383531). These are the same instrument in graphite plastic, not an inversion. Raised surfaces get lighter, and text drops slightly below full white to avoid halation.

**Results**
- **Success (#7CCD8E) / Success-ink (#2C7043).** A muted phosphor green for "tests passed, build ok, pushed". Low chroma on purpose so a pass reads as calm.
- **Error (#ED7761) / Error-ink (#B2392B).** Brick, pulled from the same warm family. It sits at hue ≈32° against the amber's ≈72°, far enough apart that a failure is never mistaken for "still listening".

All neutrals are warm-tinted (OKLCH hue 62–82, chroma 0.005–0.012). Apart from the deliberate Hud black, no value has R = G = B. The ramps were built in OKLCH and converted to hex; every text pair in the Components section was computed against WCAG AA before linting, and the lowest is 4.8:1.

## Typography

One variable family, **Recursive** (SIL OFL), used along two of its axes. That is how a single bundled font file gives Nova both a voice and an instrument panel.

- **The voice: Recursive Sans Casual (`CASL 1, MONO 0`).** Everything Nova *says*: replies, your transcript, the greeting. The casual axis rounds the terminals and loosens the forms, so it reads like handwriting on a label maker. That is where "cute to talk with" comes from in the type. Styles: `speech-lg`, `speech-md`, `display`.
- **The apparatus: Recursive Mono Linear (`CASL 0, MONO 1`).** Everything Nova *reports*: command output, file paths, branch names, port numbers, durations, test counts, keycaps, and the small uppercase labels. Tabular figures are on and ligatures are off, so `!=` stays `!=` and `142 ok · 0 fail` lines up. Styles: `data-md`, `data-sm`, `label-caps`, `keycap`.
- **Plain text: Recursive Sans Linear (`CASL 0, MONO 0`).** Settings and history body copy. This is window chrome, so it drops the casual voice. Styles: `body-md`, `body-sm`.

The rule that makes this work: **casual means Nova is speaking, mono means a machine produced it.** A reply never uses mono, and command output never uses the casual cut. An agent building a new screen can pick the right style by asking who produced the text.

The scale is a dense ≈1.2 ratio (10 → 11 → 12 → 13 → 15 → 17), because it lives in a 32px-tall pill. It breaks to 28px only for `display`, which appears once, in the first-run greeting. Tracking is optical: −0.02em on display, neutral at speech and body, +0.1em on uppercase mono labels. Line height falls from 1.5 on body to 1.1 on display.

**Two weights only: 400 and 700.** 700 is for `display`, `label-caps` and keycaps. Speech is never bold; emphasis in a reply comes from the mono cut (`Tests passed in **auth**` becomes "Tests passed in `auth`").

Fallback stack: `Recursive, "SF Pro Rounded", -apple-system, system-ui, sans-serif` for the voice, and `Recursive, "SF Mono", ui-monospace, Menlo, monospace` for the apparatus. Bundle Recursive inside the app; never fetch it at runtime. A subset Latin variable file covering only `CASL`, `MONO` and `wght` keeps it small.

## Layout

Nova has three surfaces, and the layout rules differ for each.

**1. The notch pill (primary surface).** It is anchored to the notch: horizontally centered on it, top edge flush with the screen top, and height equal to the notch (`pill-height`, 32px on current MacBooks; read the real value from `NSScreen.safeAreaInsets`). The pill is the only centered element in the system, because the notch is centered. At idle it is just wide enough to seat the robot on the notch's right shoulder. It grows sideways to show the waveform while listening, then grows downward into `hud-expanded` for a result. Expanded width is capped at **420px** and content at **4 lines of speech or 6 lines of output**. Anything longer is summarised in one line, and the full result goes to the clipboard or opens in the terminal. Inside the expanded pill, content is flush-left with 16px insets, in this order: robot and reply on the first line, output block, then a meta row (duration, repo, keycap hints).

**2. The corner HUD.** On a display with no notch (external monitors, older Macs), the same pill appears detached in the top-right corner, 12px from the menu bar and the screen edge. It follows macOS appearance (`corner-hud` / `corner-hud-dark`) and uses the same internal layout.

**3. History and settings windows.** Ordinary macOS windows with a sidebar and content area, standard title bar and traffic lights, and body text capped at 68 characters. History is a dense log: one row per request, 8px row padding, hairlines between rows.

Spacing runs on a **4px base** with a 2px half-step only inside tags. The robot's 2.5px eyes sit 5px apart (`eye-gap`) on a 15px visor in a 20px head. Close-set eyes in a big head are what make him read as small and young; spread them wider and he reads as a security camera.

Density is deliberately uneven: the notch is as tight as an instrument readout, and the windows breathe. The contrast tells you whether you are glancing (notch) or reading (window).

## Elevation & Depth

Nova is flat. **The notch pill has no shadow, border or blur**, because hardware doesn't cast a shadow onto the screen it's part of. Depth inside the pill is one tonal step, Hud → Hud-raised.

The corner HUD is the only element that actually floats above other apps, so it gets the system's single shadow: `0 6px 18px` at 18% of On-surface (#221D19) plus `0 1px 2px` at 12%, lit from directly above. In dark appearance, it swaps the shadow for a 1px Border-dark hairline, because shadows disappear on dark desktops.

Windows use standard macOS window chrome and shadow; do not restyle them. Inside windows, depth comes from the Neutral → Surface step and hairline dividers, never from card shadows. No vibrancy or glass material is used anywhere in Nova's own surfaces. The robot has to stay legible over any wallpaper, and a blur over a busy wallpaper is not legible.

## Shapes

Radius is hierarchical and follows from the notch.

- **`full`**: the idle and listening pill, the robot's eyes, antenna lamp and legs, and the waveform bars. The pill is a capsule because the notch's lower corners are round; it should look like the notch got slightly wider.
- **`lg` (20px)**: the expanded pill's bottom corners. The top corners stay square where the pill meets the screen edge.
- **`md` (12px)**: the corner HUD, matching the radius of macOS menus and popovers.
- **`sm` (6px)**: buttons, inputs, output blocks.
- **`xs` (3px)**: tags, result chips, keycaps. Small and near-square, like printed labels on an instrument.

The robot is built from soft rectangles: a `sm`-radius head (20×15px), an `xs`-radius visor (15×8px) and torso (12×6px), 2.5px round eyes, a 3.5px antenna lamp, 2.5×5px On-hud capsule legs (with a 0.4px Hud hairline so they read over a light wallpaper), two 2×7px On-hud capsule arms (with a 0.5px Hud hairline so they stay apart from his torso) hinged at the shoulders and drawn in front of the torso (so they can cross), and headphones (an arched band and two 4×8px cups). The whole body squashes and stretches from his seat and keeps its volume: when he gets 15% shorter he gets about 15% wider. Every expression is made from **those parts only**. No mouth, eyebrows, blush or extra props beyond the headphones, the occasional music note and a game corner while you play (the same side-on TV as the movie corner with a little runner on it, an On-hud muted sofa, his arms hidden behind the pad, and a small Hud gamepad with an On-hud rim, d-pad and buttons held level in both hands; the idle shoulder widens to 84px for it), a movie corner while you watch (the same sofa, a TV seen a little from the side so it has depth, with a film of drifting hills on it, and a cream popcorn bucket with Hud stripes on the seat; he sits upright facing you with his eyes on the TV and eats from it with his left arm, no sound; it shows when an app holds a display-sleep assertion, e.g. a video player), and a small On-hud laptop for slow jobs: from the front, a 12×7px lid with a Hud dot and hairline on a 15px base; side-on, a 12px base on his hand with an 8px lid open at the far end. His arms have four poses: resting at his sides, crossed while he reads a reply out, pointing down-left at a word, and a thumbs up (a 5px fist and a 2.2×4.5px thumb pointing straight up, in Success green at the end of the raised right arm, the robot's only use of a result color) when a job succeeds.

Borders, where they exist (inputs, history rows), are 1px in Border or Border-dark. Focus rings are 2px On-surface (or On-surface-dark) with a 2px offset. They are never amber, because amber means listening. The component schema has no border sub-token, so these values are given here as prose and are still required.

## Components

### The robot (the core component)

A lil robot sitting on the bottom edge of the band on the notch's right shoulder, legs dangling over the edge (they are drawn outside the pill's clip, so they hang over the desktop when the pill is compact). His head is `robot-head`, his face is `robot-visor` (On-hud eyes on black) and becomes `robot-visor-listening` (amber eyes) while the mic is open; the antenna lamp follows the eyes. Headphones are `robot-headphones` (On-hud-muted). Each state has a distinct **pose, headphone position, eye shape and motion**, so state is readable without color.

| State | Headphones | Eyes | Motion |
|---|---|---|---|
| Idle | on | two dots | grooving at 112 BPM on an 8-beat phrase (`Groove`): four side-to-side nods with a body pump on each beat, a two-beat shoulder shimmy (5° lean), a 2.5px jump, then a nod as a ♪ floats off. Legs kick along and the antenna trails the head the other way |
| Wake / listening | pulled off: he reaches up with both hands, lifts them 3px, and glides them down on one spring (`duration 0.5, bounce 0.2`) to rest around his neck, the band slipping out of sight and the cups splayed 22° at his collar; putting them back on is the same move in reverse | dots go wide (2.5 → 3px), amber, lamp amber | a hop (squash 20%, jump 8px with a stretch, land with a squash), then bobs up to 3px with the mic level and leans 4° toward the waveform |
| Thinking / running | around neck | dots, back to On-hud the moment the mic closes; glance left and right | on his seat, head tilts ±6° on a 700ms loop with a small bounce each cycle, the antenna swinging opposite, 120ms behind. For slow jobs only (`Intent.isSlow`: music, sending a screenshot or question to an AI, bringing an answer back, watch), never chat or quick lookups, he pulls out his laptop and types instead (hands tapping behind the lid), hops down and paces the right half of the walkway side-on: he turns toward where he's walking (`yaw`: visor and eyes slide 2–3px forward, shoulders and legs close up, the far arm goes behind him, the headphone cups slide round to the back of his neck), the near arm holds the laptop out in front and his eyes stay on it. On a compact pill he types on his seat, facing you |
| Speaking a reply | around neck | dots, looking where he walks | he strolls left to right along a 26px walkway under the notch (the notch is a physical cutout, so beside it he'd be hidden), arms crossed, at about reading pace (240 words a minute, never faster than 60pt/s; walks across the pill are a steady 80pt/s (never eased: the legs step at a fixed rate, so an eased body walks on the spot), steps scaling with speed so he never slides) as if he's saying the sentence. The walk is a gait cycle (`Gait`): legs swinging opposite, the body dipping as they spread and rising as they pass, a 2° roll, rounded to whole steps so he always stops with his legs together. At each `code` span or number (up to 3) he stops, uncrosses his left arm and points down at it with a small stomp, and that word is inverted (Hud on On-hud, like a printed label). At the end of the line he hops back up onto his seat. The reply text itself appears all at once |
| Success | around neck | upward arcs (`ᵕ ᵕ`) | if he's on the walkway he walks home and hops up first; then one happy-hop and straight into a thumbs up held 0.8s, during which he steps toward you (grows 1.7×) so it's noticed: up into the band when he's beside the notch, down into the pill when he's under it, since the camera cutout would hide his head, arcs for the same time, then back to dots; headphones go back on when he returns to idle |
| Failure | around neck | flat dashes (`– –`) | slumps on a slow spring (90% height, wider) and his antenna droops 40°; stays until dismissed |
| Needs confirmation | around neck | one dot, one dash (a wink) | head tilted 10°, held until you answer, with `hud-keycap` hints for Return and Esc |
| Muted / disabled | on | 1px dashes (asleep) | 40% opacity, slightly squashed, antenna drooped 25°, three little z's drifting off beside his head, away from the notch and within the band (still under Reduce Motion). When the Mac wakes from sleep he's caught napping like this for 1.5s, then wakes: eyes open through a blink and a hop |

Motion is **springy on purpose**: he is a little creature, not a gauge. Body moves use one spring, `response 0.35s, damping 0.55`, which overshoots a little and settles in about half a second. Hops are 8px at most, with a deep squash (20%) and stretch (15%), so they read as bouncy but he stays around the notch. After every landing the antenna overshoots about 16° and boings back on a loose spring (`damping 0.25`); it is the only part allowed to be wobblier than his body. Blinks close in **110ms**, hold 40ms and reopen in **190ms** (shorter flickers at his size), every 3–4s in every state, now and then twice, and on every turn while walking. His eyes never jump between shapes: they close, change while shut and reopen. He always breathes (head up 0.7px, chest 8%, 3.2s). Left and right never mirror (arms rest at 10° and 7°), and on a hop his arms fling out a beat after his body.  the pill growing or shrinking takes **240ms** ease-out (it's the wall he sits on, and the wall doesn't wobble), and the thinking loop is **700ms**. Respect Reduce Motion: the vibe, hops, bobs and wobbles stop, he snaps straight to each pose (headphones included), and the eye color and shape still change so state stays readable.

**Doesn't animate:** reply text, command output, the meta row, anything in history or settings windows, and color (eyes and lamp switch to amber at a single frame, never fade). The pill itself never bounces; only the robot does.

### Sound

Nova has no voice and very few sounds. A sound means something happened that you may have looked away from: an outcome, or a question waiting for ⏎. Listening is shown, never sounded (the amber eyes say the mic is open). The one exception is his panic at the laptop, which comes with a tiny sound. The sounds are generated in code (`Sfx`: sine waves, no recordings), low and round (A pentatonic rooted at A4, 440 Hz; an octave higher was too squeaky), quiet (peak 0.3), and share one motif, a plucky chirp that scoops up into pitch.

| When | Sound |
|---|---|
| Success | "ta-da-ding": a rising arpeggio, with a shimmer on the top note |
| Failure | "aw…": three bent beeps sagging down, the last one wobbling |
| He asks you to confirm (wink) | "sure?": a note, then a long glide up |
| He panics at his laptop | "on-it, on-it": two quick low-high pairs, half as loud as the rest, played with the "on it" text |

Sounds play only when the state changes, and the menu's **Sound effects** toggle turns them off.

**Panic at the laptop.** On a slow job he panics a little, three times and then quietly keeps typing (a long job shouldn't be a long panic): a small "on it" then "on it!" (Recursive casual 9px, On-hud muted, never amber) fades in beside his head on the side he's walking away from (never above: that's the camera cutout), while the "on-it, on-it" sound plays (the text switches to "on it!" on its second pair), he trembles under a point side to side on a 50ms loop, his eyes dart left and right, and his antenna wiggles ±14°. It's the one temporary text effect he's allowed, like the ♪. With Reduce Motion only the words show.

### Notch HUD parts
- **`hud-transcript`**: what you said, in `speech-md` and On-hud-muted, shown above the reply while Nova works. It stays above the reply, so you can see what he heard and spot a mishearing.
- **`hud-reply`**: Nova's answer in `speech-lg`. One sentence where possible, in plain speech: "Tests passed in auth." not "✅ Successfully executed test suite!"
- **`hud-output`**: a Hud-raised block in `data-md` for the few lines of real output that matter: the failing test name, the PID on port 3000, the PR URL. Paths are middle-truncated (`src/…/session.ts`), never end-truncated.
- **`hud-meta`**: a row in `data-sm` and On-hud-muted: duration, repo and branch, for example `3.2s · nova · feat/notch`.
- **`waveform`**: eight amber bars that behave like a little graphic EQ (`EQMeter`). Center bars run taller than the edges, each bar jitters on its own, bars rise fast and fall slower, and a 1.5px amber peak cap holds over each bar for 350ms before dropping. Under Reduce Motion it is a still EQ shape at the current level.
- **`hud-live-tag`**: a small amber `LIVE` label in `label-caps`, with black text on amber. Shown only while the mic is open, next to the waveform. It's the text version of the amber signal.
- **`hud-result-ok` / `hud-result-fail`**: inline chips (`142 ok`, `3 fail`), always with a glyph (✓ or ✕) and a number, never color alone.
- **`hud-keycap`**: keyboard hints (`⏎ open`, `⌘C copy`, `esc dismiss`) in `keycap` type on Hud-raised. Every action in the expanded pill has a key; there are no buttons in the notch.
- **`hud-label`**: tiny uppercase section labels inside the expanded pill (`OUTPUT`, `RAN`), used only when there are two blocks to tell apart.

### Detached surfaces
- **`corner-hud` / `corner-hud-dark`**: the same layout as `hud-expanded`, on Surface or Surface-dark.
- **`page` / `page-dark`**: the history and settings window background.
- **`greeting`**: the one-time first-run line in `display`, for example "Hi. Say *Hey Nova* or press ⌥Space."
- **`button-primary`**: an ink fill (On-surface) with Surface text. **Buttons are never amber.** The hover state darkens to #3A342F, with no lift or scale. **`button-primary-dark`** inverts this to an On-surface-dark fill.
- **`button-secondary`**: a Surface fill with a 1px Border rule and On-surface text.
- **`input`**: uses `data-md`, since nearly every setting here is a path, a command, a port or a shortcut. **`input-error`** / **`input-error-dark`** switches the message to Error-ink or Error and always includes a ✕ glyph and a sentence that says what to fix.
- **`live-text` / `live-text-dark`**: "LISTENING" rendered as text in history, using Primary-ink or Primary. This is the only text use of the amber.
- **`result-ok` / `result-ok-dark`**: pass results in history rows.
- **`text-meta` / `text-meta-dark`**: timestamps and repo names in history.
- **`divider` / `divider-dark`**: 1px hairlines between history rows and settings groups.
- **`tooltip`**: an ink fill with Surface text and `body-sm`, appearing after a 400ms delay and disappearing immediately.

## Do's and Don'ts

- **Do** use amber (`primary`, `primary-ink`) only while the microphone is open. If amber is visible, the mic is open, and if the mic is open, amber is visible. Never use it for buttons, links, focus, selection or success.
- **Don't** give him a voice or more sounds than the four above. Nothing for listening, thinking or every command. No speech, no clicks on every action.
- **Don't** add parts to the robot. No mouth, eyebrows, cheeks, hats or emoji. His parts are the ones listed in Shapes, arms included; his only props are the headphones, the idle ♪, the z's while he's asleep, the "on it" puff while he panics at his laptop, the work laptop and the game corner (TV, sofa, gamepad) and the movie corner (TV, sofa, popcorn bucket), which appear only while idle and a game is running or a movie is playing. A new state gets a new pose, headphone position or eye shape, not a new part.
- **Do** take the headphones off whenever he's paying attention to you (every state except idle and muted). Headphones on means "not listening"; that is part of the privacy signal.
- **Do** keep the robot's hops within 8px and on the one spring. Silly is a hop and a squash, not a spin, a flip or a particle burst.
- **Do** turn his eyes and antenna lamp amber while the mic is open and back the instant it closes. His body and headphones are never amber. The amber eyes are the main listening signal; `hud-live-tag` and the waveform back them up.
- **Do** keep the notch pill pure `#000000` in both appearances. Don't tint it, add a border, blur it or give it a shadow: it must merge with the bezel.
- **Don't** put more than 4 lines of speech or 6 lines of output in the notch. Summarize in one sentence and send the rest to the clipboard, a file or the terminal, with a keycap hint saying where it went.
- **Do** set every path, port, PID, branch, duration, count and command in the mono cut (`data-md`, `data-sm`). Set everything Nova says in the casual cut (`speech-*`). Never mix the two within one line, except for inline code in a reply.
- **Don't** use bold in speech. If a word in a reply needs emphasis, it is probably an identifier and belongs in mono.
- **Do** pair every result color with a glyph and a number (`✓ 142 ok`, `✕ 3 fail`). Success and error must also be readable from the robot (arc eyes and a hop, or dash eyes and a slump) without color.
- **Don't** add a third font weight or a second typeface. Recursive's `CASL` and `MONO` axes cover every role.
- **Do** give every action in the notch a keyboard shortcut and show it as a `hud-keycap`. The notch has no clickable buttons.
- **Don't** animate text. Replies and output appear at once. Motion belongs to the robot and the pill only, and all of it stops under Reduce Motion while his pose, color and eye shapes still change.
- **Do** write replies like a sharp colleague: short, specific, with no exclamation marks, "Successfully" or "I've gone ahead and". "Port 3000: node, PID 48211." is the house style.
- **Don't** use glass, vibrancy, gradients or glow on Nova's own surfaces. The robot must stay legible over any wallpaper.
