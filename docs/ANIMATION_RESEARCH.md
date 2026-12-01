# ChessPals: graphics, animation, sound and reactions

**Report date: 2026-12-01 (system date, CET).**

## Confirmed scope (user clarification)

**Keep the existing mobile app unchanged. Enhance only the opponent animals during gameplay: animation, expression detail, reactions and optional sounds.** No new app layouts, board/piece redesign, navigation, progression worlds or full-screen celebrations. The broader ideas below are research context, not approved scope. In a subsequent review, the user explicitly rejected the suggested happy/impressed promotion reaction: the animal should be furious when the child promotes. That preference supersedes the initial emotional-tone suggestions below; use the existing furious art with bounded motion and no flashing. The narrowed implementation proposal and interactive POC are documented in [ANIMAL_REACTIONS_PLAN.md](ANIMAL_REACTIONS_PLAN.md).

## Decision in brief

**Recommendation:** retain Flutter + chessground for gameplay; first fix reaction delivery, sound lifecycle and accessibility. Improve the existing animal art with restrained native animation. Pilot **one original Rive character** only if articulated expressions materially improve the experience. Use **Lottie optionally for a bounded result celebration**, not as another character framework. Do not introduce Flame for the chess screen.

The strongest useful ChessKid inspiration is **friendly character-led learning, readable chess, safe interaction and positive progression**, not copied characters, sounds, layouts or an assumed animation implementation.

## Evidence and limits

- Read first-hand: `README.md`, `src/pubspec.yaml`, `design/DESIGN_SYSTEM.md`, `src/lib/src/view/game/bot_reaction.dart`, `src/lib/src/service/reaction_audio.dart`, and `src/lib/src/view/kid/bot_game_screen.dart` in full. Local references below use their current line numbers.
- Fetched primary public sources with Python HTTP requests through Bash: official ChessKid homepage/help index, Apple App Store listing, Flutter/Rive/Flame docs, maintainer Lottie/audioplayers sources, and published **chessground 9.0.0 / audioplayers 6.6.0 source archives**. Citations below identify inspected sources, not search snippets.
- **Not inspected:** live ChessKid gameplay, screenshot imagery, video/audio playback, proprietary code, this app running on a device, actual asset artwork/audio quality, dependency lockfile, other screens/controllers or tests. No measured timing, performance, learning-outcome or cross-platform compatibility claims are made. Public marketing statements are not independent safety verification.
- Help index loaded, but requests to its Mobile Apps and Common Questions collections returned **403**. An attempted Flame `/latest/flame/getting_started/about.html` URL returned **404**; the fetched official documentation root contains the relevant engine overview. Other cited fetches succeeded. Rive/Lottie/current-branch documentation can move; verify against selected stable versions before implementation.

## 1. What ChessKid actually documents

| Sourced product fact | Recommendation for ChessPals—not an observation of ChessKid behavior |
|---|---|
| Official homepage promotes play against children/bots, interactive lessons and puzzles; its safety section lists “No chat,” auto-generated usernames and child activity reports. [C1] | Make characters welcoming guides around a clearly dominant board; retain no free-form chat. Do not translate “fun” into constant movement. |
| Developer-provided App Store description advertises funny chess bots and cartoon characters as trainers. [C2] | Give the eight existing animals consistent silhouettes, expressive eyes and a small original reaction vocabulary. No need to copy ChessKid's roster or designs. |
| App Store description says children may chat in games with their parents, but no other free chat; friendships require explicit parental permission. [C2] | The homepage's “No chat” is simplified marketing, not proof that every product surface has zero communication. Keep ChessPals' own safety requirements explicit. |
| App Store release notes advertise “Puzzle Worlds,” unlocking landmarks and completing themed destinations. [C2] | If progression is added later, use optional, finite achievement scenes. Avoid loss-of-streak anxiety or pressure to continue playing. |

**No source inspected establishes ChessKid's reaction durations, sound mix, animation engine, state machine, easing curves, or implementation.** All timings and architecture proposed below are ChessPals design hypotheses.

## 2. Current-code findings and gaps

Paths abbreviated in this table: **reaction** = `src/lib/src/view/game/bot_reaction.dart`; **audio** = `src/lib/src/service/reaction_audio.dart`; **screen** = `src/lib/src/view/kid/bot_game_screen.dart`.

| First-hand finding | Consequence / recommended action |
|---|---|
| **screen:104–128** invokes detection only on a black-to-white turn transition. **reaction:27–41** reserves promotion/check/sad-capture reactions for moves made by the human (white here). | **Highest-priority logic gap:** for ordinary legal turn transitions, this caller reaches bot-capture `happy`, but not the three human-move reactions. Detect each committed move using its actual old/new positions. If a delayed presentation is desired, retain the detected event instead of later testing the bot's move. The comment about a three-second thinking delay is not a runtime measurement or verified controller behavior. |
| **reaction:74–95** specifies 2–3 seconds of animation followed by a four-second face hold; **128–180** scales happy up to 1.5× and shakes scared/furious with yellow/red tints. | These are code-defined timings, not observed playback. They can compete with play or imply anger at the child. Shorten motion, soften expressions and use localized, encouraging copy rather than punitive mood labels. |
| **reaction:119–122** reconstructs `_avatarCircle()` inside every animation-builder tick; **227–258** creates the image/clip subtree. | Pass a stable subtree through `AnimatedBuilder.child`, refreshing it when reaction/character/thinking changes. Profile before adding repaint boundaries or removing filters; no jank has been measured. Flutter recommends limiting rebuild scope and investigating costly rendering. [F1, F3] |
| **reaction:227–258** uses a circular still-image emotion asset; thinking changes a border. No idle articulation, reduced-motion branch or explicit avatar semantics appears in the inspected widget. | Native transforms and expression crossfades can improve the current art cheaply, but cannot create independently moving eyelids/wings from a flat portrait. Use layered artwork or a rig only where it adds value. Add a static accessible fallback. |
| **audio:8–24**, **screen:41–50** use a process-static player map and unawaited preload/dispose calls. Preload sequentially creates players with no idempotence, cancellation or error handling. | Navigation/preload/disposal overlap can leak or repopulate players after exit; playback before readiness silently returns. Introduce a scoped, single-flight audio service with explicit readiness and guarded teardown. These are code risks, not reproduced failures. |
| **audio:21, 28–32** fixes volume at 0.7 and stops only the selected reaction's player. No mute/preference check appears on this path. | Different reactions can overlap. Centralize mute, volume, priority and concurrency; preserve visual feedback on sound failure. A preload comment promises “no lag,” but preparation does not establish zero latency. |
| Audio leaves release mode implicit. Inspected audioplayers 6.6.0 defaults to `ReleaseMode.release`; its `AudioPool` explicitly uses `ReleaseMode.stop`. [A1] | Evaluate retained sources (`ReleaseMode.stop`) for short SFX and dispose them explicitly. `stop(); resume()` itself is supported by the source; do not label it inherently broken. Pool only genuinely repetitive sounds, and cap active voices separately: `AudioPool.maxPlayers` limits retained pool capacity, **not** simultaneous starts. |
| **screen:231–249** already supplies chessground with FEN, last move, legal moves and promotion callbacks; settings specify only theme/piece assets. | Keep chessground in charge of piece motion and interaction. Published 9.0.0 has `ChessboardSettings.animationDuration` (250 ms default); board update logic bypasses animation planning at zero duration. Configure it for reduced motion rather than drawing a competing board animation. [G1] |
| **screen:130–133** triggers the result dialog independently of a reaction; **210–215** reserves fixed 300 px surrounding space with a 200 px minimum board. | Coordinate terminal-event priority with the dialog; never let decorative effects obscure controls. Test short screens/landscape/large text before adding a larger mascot or speech bubble. The dialog implementation was not inspected. |
| **screen:343,395** uses 12 sp secondary text; design spec requires ≥13 sp (**design:57**). **design:64–128** names an older bear/penguin/etc. roster, unlike **README:34–43**'s bee-to-tiger lineup. | Reconcile the art brief with the current roster before commissioning eight rigs; fix text sizing. Design-spec idle animations, Lottie celebration and sounds (**240–286**) are intentions, not proof they exist in other screens. |
| **pubspec:6–8,17–18,45–46** declares Dart ≥3.3 / Flutter ≥3.22, chessground ^9.0.0, SVG and audioplayers, but no Rive/Lottie/Flame. Published chessground 9.0.0 requires Dart ≥3.7 / Flutter ≥3.29. [G1] | Confirm the actual toolchain and resolved dependency versions before adding another runtime. Declared app minima understate this dependency's requirements; no build failure was tested. |

## 3. Technology comparison

Capabilities are sourced; suitability/cost assessments are recommendations, not benchmark results.

| Option | Documented capability | Fit and trade-off here |
|---|---|---|
| **Native Flutter** | `AnimationController`, typed animations, tweens, curves and builder/listener integration. [F1] | **Default choice:** expression swaps, small bounces, selection cues, counters, simple particles. No new runtime dependency; simplest integration with semantics/settings. Complex character rigging becomes hand-authored code and layered-art work. |
| **Rive** | Flutter runtime loads interactive graphics; state machines blend timelines with states/transitions/layers. Current editor docs recommend data binding for new work. Runtime docs flag feature/renderer differences and show explicit resource disposal. [R1, R2] | **Best pilot for articulated animals:** shared blink/think/celebrate grammar with character-specific motion. Requires trained asset authoring, editor/export workflow, version pinning and renderer/platform testing. No guaranteed size/performance win. Docs mention a 0.15.x development release: do not blindly copy prerelease APIs into this app. |
| **Lottie Flutter** | Maintainer package renders Bodymovin/After Effects JSON in Dart, exposes controller/frame-rate control, and offers render caching that trades memory for reduced repeat-render cost. The repository calls itself an **unofficial conversion of Lottie Android**—not a Google or Airbnb-maintained Flutter runtime. [L1] | **Optional one-shot reward:** sparkles or a compact badge reveal. Good when a motion designer supplies validated timelines; less natural than Rive for a many-state reactive character. Disable default indefinite repetition; don't enable raster frame caches without memory measurements. |
| **Flame** | Modular Flutter game engine with a game loop, sprites/sheets, animation, input, collisions and components, embeddable via `GameWidget`. [E1] | **Defer:** useful for a future separate chess-learning minigame, unnecessary complexity for this turn-based board and a mascot. Avoid duplicating chessground's input, coordinates and rendering. |

## 4. Staged implementation recommendation

### Stage 0 — correctness, preferences and baseline (estimate: 2–3 engineer-days)

1. Separate **chess event detection** from visual/audio presentation. Emit a small event record: game/session ID, unique committed-move ID, actor, capture/check/promotion/result and presentation priority. Deduplicate using authoritative move identity, not FEN alone (positions can repeat).
2. Detect both sides' moves and define explicit policy: terminal result > promotion/check > capture > idle. Coalesce a move's multiple facts into one reaction. Cancel stale work on reset/navigation, and avoid treating reconnect/replayed history as new celebration events.
3. Replace static audio ownership with a scoped service; handle initialization errors and late futures, enforce one reaction voice, and stop on mute/background/exit. Keep audio playback independent of chess correctness and do not await it before accepting a move.
4. Persist separate **sound** and **reduced-motion** preferences. Sound off initially, with a clear opt-in. Effective reduced motion = system request **or** app preference; read `MediaQuery.disableAnimationsOf(context)` reactively. [F4] Record profile-mode baseline before visual changes.

### Stage 1 — native polish with existing art (estimate: 3–5 engineer-days + art review)

- Consistent animal crops, eye-lines, outlines and background colors; readable pieces stay unchanged. Precache only the selected character's needed expression images at suitable decode sizes, not every full-resolution roster asset.
- Proposed motion vocabulary: expression fade **120–180 ms**, small nod/bounce **250–450 ms**, optional face hold **0.8–1.5 s**. These are starting budgets, not ChessKid timings. Keep the board fully interactive throughout.
- Replace “furious” red shaking with surprised/impressed acknowledgment of promotion. Replace sad punishment with a supportive “Let's try another plan.” Don't celebrate taking the child's piece with taunting audio.
- Keep subtle idle motion infrequent, outside the board, and disabled while dragging or when obscured. Existing still art may only support whole-portrait movement; do not promise natural blinking without new eye layers.
- Add at most a small, bounded result sparkle and a gentle optional chime; celebration is dismissible and must not delay result controls. Use an `IgnorePointer` decorative overlay, never an input-blocking full-board layer.

### Stage 2 — single-character Rive trial (time-box: 3–5 engineer-days plus artist quote)

Commission one original layered animal, e.g. Bella, with `idle`, `thinking`, `impressed`, `encourage`, `celebrate`, and a static reduced-motion pose. Define a versioned contract for state/property names, transition priorities and interruptibility. Keep semantic labels and sound policy in Flutter; never let art events make game-state decisions.

Use the existing native avatar as fallback for loading/error/unsupported renderer cases. Pin a stable compatible runtime and test **the project's Chrome/Wasm launch path** as well as target mobile devices; broad platform claims do not prove this exact deployment works. Approve eight-character rollout only after comparing comprehension, distraction, frame timings, download size and maintenance effort against Stage 1.

### Stage 3 — optional authored celebration

Add one Lottie reward only if designer-authored motion improves on a small native effect. Reject unsupported effects during export validation; bundle assets locally. Do not add both Rive and Lottie merely to satisfy the old design spec. Keep Flame outside this roadmap unless a separately scoped minigame needs its game loop.

## 5. Original art/audio pipeline and licensing

**Recommended production contract:** storyboard → silhouette/expression sheet → layered source → native layers or Rive rig/Lottie timeline → runtime export → automated asset checks → device review → licensed release manifest.

- Use the current eight animals, not ChessKid characters, screenshot traces, downloaded sounds, names/logos or distinctive copied costumes. Establish consistent head proportions, line weight, lighting and readable poses at 44/80 logical pixels.
- Keep editable originals and export recipes. Name exports by character/state/version; record intended size, duration, looping policy, fallback image and accessible meaning. For Rive, keep eyes/mouth/limbs separate; for Lottie, validate supported exporter features in the selected Flutter renderer. [R1, L1]
- README describes AI-generated PNGs; that is **not evidence of rights clearance**. Record generation tool/terms/date and human edits where applicable; review similarity and provenance. Prefer commissioned original art with commercial modification/distribution rights, or documented CC0/compatible licensed work.
- Record/license original short SFX; retain high-quality masters and export trimmed, click-free, level-matched delivery files. Proposed move cues: 50–150 ms; reactions: 200–600 ms; optional result cue: ≤1.5 s. Keep speech out of the first release to reduce localization and voice-consent complexity. Test speaker/headphone comfort; a volume multiplier alone does not establish safe loudness.
- Retain WAV initially for tiny cues; test compressed alternatives only if size warrants it. audioplayers delegates decoding to platforms, and format support varies—extensions alone do not guarantee encoding compatibility. [A2]
- Maintain per-asset author/source/license/attribution/permission/edit history and checksum. Runtime license is **not** permission to reuse marketplace/example art or music. Check editor/export subscription terms separately; commercial pricing was not investigated.
- Inspected Rive Flutter, Lottie Flutter and audioplayers license files are MIT. [R3, L2, A1] **chessground 9.0.0 is GPL-3.0**, not MIT. [G1] Review app distribution/source obligations and individual bundled piece-set notices before release; do not infer that code and all artwork share one permissive license. This is a release-review flag, not legal advice.

## 6. Accessibility and child-friendly constraints

- Reduced motion: no shaking, pulsing tint, looping idle or confetti; show a static expression plus meaningful text/icon. Set board animation duration to zero using the verified chessground setting. Flutter's system flag is an input to policy, not assurance that every custom effect automatically behaves appropriately. [F4, G1]
- No flashing effects, aggressive loss cues or angry reactions directed at the child. Preserve joy after effort and learning, not just winning. Avoid infinite rewards, streak guilt and sound-based pressure to continue.
- Sound: persistent in-app mute/volume, system-volume respect, interruption/background handling, and visual equivalents for all information. Validate first playback after explicit interaction on web, audio interruptions and silent-mode behavior on devices; do not promise uniform platform behavior.
- Keep meaningful labels outside decorative art; avoid duplicate screen-reader announcements. Announce important chess/result status, not every blink or wiggle. Test TalkBack/VoiceOver, contrast, large text and focus order. Flutter recommends screen-reader testing, ≥4.5:1 text contrast and ≥48×48 tappable targets. [F2]
- Maintain icon/text distinctions rather than red/green alone. New overlays must not hide check, legal targets, promotion selection or the child's last move. No remotely loaded unreviewed animations, ads, tracking SDKs or open-URL actions embedded in character assets.

## 7. Validation and budget gates

**Proposed acceptance targets—not measured results or vendor guarantees:**

| Area | Initial budget / validation |
|---|---|
| Frames | On representative low-end hardware, profile a 60 Hz session: aim for p95 UI and raster work each <8 ms and no sustained frame-budget misses (60 Hz interval ≈16.7 ms). Inspect 120 Hz separately (≈8.3 ms interval). Flutter recommends frame-budget discipline and diagnosing expensive rendering. [F3] |
| Input | Decorative work must never gate legal-move input. Aim for visible acknowledgment within 100 ms of committed local events; distinguish network/engine delay from presentation delay. |
| Sound | Target warm event-to-audible onset ≤100 ms; measure cold start separately on device. Drop stale queued cues rather than playing them late. One reaction voice, at most one additional short move cue; no overlapping fanfares. |
| Motion | One foreground character reaction at a time. Result animation ≤1.5 s, immediately dismissible; reduced motion has no decorative running loops. Test rapid replacement and terminal-event interruption. |
| Footprint | Pilot incremental **compressed art/audio ≤2 MB**; aim for ≤250 KB per simple character export where practical. Measure native/Wasm runtime growth separately, rather than pretending it fits inside the asset cap. |
| Memory/lifecycle | Initial target: ≤20 MB incremental steady-state memory for the pilot scene; no monotonic growth after 20 enter/exit cycles. Count live players/controllers and verify idle/background work stops. Measure caches before enabling them. |

**Test matrix:** deterministic detector tests for both sides, ordinary/en-passant captures, checking captures, promotion (including capture), no-event moves and terminal transitions; event deduplication/reset/reconnect tests; widget tests for system/app reduced motion and mute; rapid navigation during audio preparation; repeated same/different SFX; missing/corrupt asset fallback. Add semantics/large-text goldens and screen-reader/manual tests. None were executed during this research.

**Devices:** one older Android, one supported iPhone, and actual Chrome/Wasm deployment; add Safari web if it is a release target. Profile real builds, not debug-only traces. Run cold/warm/offline, battery-saving, background/resume and audio-interruption cases.

**Pragmatic allocation:** reserve **2–3 engineer-days for cross-platform/accessibility/performance validation**, in addition to implementation estimates; reserve artist time separately. Before expanding the roster, conduct a short, consented moderated review with roughly five child/caregiver pairs across intended ages: can children identify whose turn it is, ignore decoration to move, understand reactions and mute sound? Treat this as formative feedback, not proof of learning efficacy. Stop expanding effects if clarity or input reliability regresses.

## Primary-source register

All successful sources below were fetched on **2026-12-01**. Archive references identify inspected internal files so findings can be reproduced without relying on a newer package version.

- **[C1] ChessKid official homepage:** https://www.chesskid.com/ — learning modes and public safety positioning.
- **[C2] Apple App Store, ChessKid developer listing:** https://apps.apple.com/us/app/chess-for-kids-learn-to-play/id629375826 — developer description and release notes; user reviews were not treated as product evidence.
- **[C3] Official help index:** https://support.chesskid.com/en/ — fetched successfully. Linked https://support.chesskid.com/en/collections/8047204-mobile-apps and https://support.chesskid.com/en/collections/8047202-common-questions returned 403; their article contents are not evidence in this report.
- **[F1] Flutter animation API overview:** https://docs.flutter.dev/ui/animations/overview
- **[F2] Flutter accessibility:** https://docs.flutter.dev/ui/accessibility (redirected from `/ui/accessibility-and-internationalization/accessibility`).
- **[F3] Flutter performance best practices:** https://docs.flutter.dev/perf/best-practices — rebuild scope, saveLayer/opacity/clipping and frame budget.
- **[F4] Flutter reduced-motion query:** https://api.flutter.dev/flutter/widgets/MediaQuery/disableAnimationsOf.html
- **[R1] Rive Flutter runtime:** https://rive.app/docs/runtimes/flutter/flutter — loading, rendering choices, resource disposal and version caveats.
- **[R2] Rive state machines:** https://rive.app/docs/editor/state-machine/state-machine — transitions, layers and data binding.
- **[R3] Rive Flutter license:** https://raw.githubusercontent.com/rive-app/rive-flutter/master/LICENSE
- **[L1] Lottie Flutter maintainer source README:** https://raw.githubusercontent.com/xvrh/lottie-flutter/master/README.md — controllers, formats, frame rates, cache trade-offs and project provenance.
- **[L2] Lottie Flutter license:** https://raw.githubusercontent.com/xvrh/lottie-flutter/master/LICENSE
- **[A1] audioplayers 6.6.0 published source:** https://pub.dev/api/archives/audioplayers-6.6.0.tar.gz — inspected `lib/src/audioplayer.dart` (release mode, stop/resume), `lib/src/audio_pool.dart` (preparation, capacity, teardown), and `LICENSE`. Current maintainer README also fetched: https://raw.githubusercontent.com/bluefireteam/audioplayers/main/packages/audioplayers/README.md . Versioned archive is authoritative for the claims about 6.6.0.
- **[A2] audioplayers maintainer troubleshooting:** https://raw.githubusercontent.com/bluefireteam/audioplayers/main/troubleshooting.md — platform-dependent formats and asset handling.
- **[G1] chessground 9.0.0:** https://pub.dev/packages/chessground/versions/9.0.0 and https://pub.dev/api/archives/chessground-9.0.0.tar.gz — inspected `README.md`, `pubspec.yaml`, `LICENSE`, `lib/src/board_settings.dart` and `lib/src/widgets/board.dart`. Published source identifies upstream as https://github.com/lichess-org/flutter-chessground . The app's caret constraint is not proof its installed version is exactly 9.0.0.
- **[E1] Flame official documentation:** https://docs.flame-engine.org/latest/ — “About Flame” and `GameWidget` overview.
