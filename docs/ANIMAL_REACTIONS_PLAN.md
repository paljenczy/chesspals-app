# Gameplay-only opponent animal enhancement

> **Implementation update (2026-12-01):** The approved native treatment is now integrated into gameplay. This document preserves the original POC/plan; statements below about production being unmodified describe that earlier stage. See [implementation and current verification](ANIMAL_REACTIONS_IMPLEMENTATION.md).

## Scope — confirmed with the user

Keep the current mobile app: same navigation, screens, board, piece set, player row, game controls and animal identities. Improve **only the opponent animal during gameplay**, in its current avatar space. No app redesign, new worlds, board effects or full-screen rewards.

The initial wider design exploration was superseded and removed from the POC. Production gameplay code is unmodified.

## Recommendation

1. **Now:** validate personality, reaction timing and sound with the existing animal portraits in native Flutter.
2. **Next:** commission one layered/rigged version of an existing animal, preserving its watercolor identity. Pilot Rive inside the exact same avatar slot for real blinking, eye direction, ears/wings and mouth expressions.
3. Roll out to the other seven animals only after the first is readable, pleasant and performant at **64 px** (live game) and **80 px** (local bot screen).

Keep Flutter + chessground. A game engine is unnecessary. Lottie is not needed for this scoped change; native avatar-local sparkles suffice. Supporting primary sources and evidence limitations: [ANIMATION_RESEARCH.md](ANIMATION_RESEARCH.md), especially F1–F4, R1–R2, A1–A2 and G1.

Public ChessKid sources support character-led learning and cartoon opponents. We did **not** inspect its live animation/audio playback or infer its proprietary implementation. The following timings and personalities are our proposals, not measured ChessKid behavior.

## Interactive POC

```bash
./src/run-animation-prototype.sh
```

Open **http://localhost:8091/#/bot/game/1**. Requires the existing Flutter toolchain and Chrome. Web must run with `--wasm`: dartchess 0.12.3 uses 64-bit bitboards. The launcher already supplies the flag. It does not source `.env`, authenticate, or create a Lichess game. `PORT=8092 ./src/run-animation-prototype.sh` selects a different port.

- The left-hand phone uses the current game theme, original `cburnett` pieces, brown board, original animal art, opponent/player rows and standard game header. Only the opponent avatar has the proposed treatment. It mirrors the existing layout in an isolated renderer, rather than modifying the authenticated production screen.
- **All eight animals** are selectable. Example: `/#/bot/game/1?animal=tiger`.
- **Enhanced animal reactions** switches between the new treatment and the existing `BotCharacterAvatar`. With reduced motion enabled, the baseline is deliberately static for safety.
- Preview thinking, a player capture, opponent capture, check, promotion, either game result, and encouragement. The player-capture/check/promotion/player-win buttons perform real legal moves from prepared positions; the other buttons audition only the animal. All previews suspend free play until **New local game**.
- Play legal moves as White against a small local practice heuristic. It is not Stockfish and does not evaluate move quality. Promotions auto-queen; repetition claims and persistence are out of scope.
- Sound starts muted. Enhanced mode now uses **animal-like synthetic sound sketches** (buzzes, chirps, sniffs, grunts and soft growls) rather than musical tones. They are not field recordings or verified species calls. Baseline mode retains the existing reaction WAVs. See [ANIMAL_SOUND_BRIEF.md](ANIMAL_SOUND_BRIEF.md) for the palette, limitations and later listening guide.
- Adjust volume/intensity, enable reduced motion, and inspect live state. Controls and enlarged avatar are **review tooling outside the phone**, not proposed additions to the mobile game.
- All state is in memory. No production settings are changed.

### What the POC proves — and does not

It lets you judge timing, emotional tone, sound personality, and whether reactions read at the existing avatar size without changing the app. Existing PNG expressions crossfade; native transforms add hovering, hops, nods and mild surprise. Tiny positive sparkles stay around the avatar, not on the board.

**It does not provide a finished character rig.** A flat portrait cannot independently blink, flap wings, move ears or form mouth shapes. The app's existing artwork is deliberately retained. Richer illustrated detail and true articulation require layered art and rigging; bouncing a PNG is not a substitute. Do not promote this throwaway screen/controller directly to production.

## Reaction design

**User-approved correction:** when the child promotes against the animal, the animal should be very sad/furious, not impressed or happy. The POC now uses the existing `furious.png` artwork, a frustrated wobble and an agitated animal-specific cue for all eight animals. The earlier happy/impressed promotion treatment was rejected. Reduced motion retains the furious face without movement.

| Situation | Animal performance | Sound policy |
|---|---|---|
| Waiting | Infrequent, very small breathing/hover; still while input needs attention | Silent |
| Thinking | Curious tilt/hover; small thought dots, eventually eye direction in a rig | Silent; no repeating buzz |
| Child captures | Brief surprised double-take, then neutral; not prolonged distress | One short surprised animal-like cue |
| Animal captures | Small pleased nod, never mocking | Restrained positive animal-like pulses |
| Animal in check | Alert expression; no red flash or rapid panic shake | Soft alert, lower priority than result |
| Child promotes | Furious expression with a brief frustrated wobble; no happy face, hop or sparkles | Rougher/insistent buzz, chirp, grunt or grumble matching the animal |
| Child wins | Graceful bow/good sport, then neutral | Warm good-game cue |
| Animal wins/draw | Brief friendly acknowledgment; preserve child's dignity | Same short, gentle finish vocabulary |

POC native motion lasts about **850 ms**, expression hold about **2.2 s**, crossfade **170 ms**. Tune downward if distracting. Production target: usually 250–600 ms movement, 0.8–1.5 s hold, exceptional result ≤1.5 s. These are starting hypotheses for review, not fixed requirements.

Animal identities: Bella hovering/buzzy; butterfly floaty/imagined wing rustle; hummingbird quick/chirpy; rabbit small hops/sniffs; kangaroo springier/breathy grunts; deer gentle nod/short snorts; giraffe slow tilt/stylized hum; tiger grounded nod/soft chuffs and grumbles. These sound sketches still need a listening review; the animations are unchanged. **Never change chess strength or imply move evaluation through cosmetic reactions.**

## Production plan

### 1. Confirm the performance brief (0.5–1 day, plus user review)

Use this POC to decide intensity, silence between reactions, whether the current-size avatar is sufficient, and which animal to rig first. Keep the first choice within the current slot. Review baseline versus enhanced with sound both on and off. Validate against the intended children's ages with caregiver consent.

### 2. Reliable gameplay-to-presentation seam (2–3 engineer-days)

Introduce one small `OpponentPresentation` module. Its interface accepts a game-scoped event identity, actor and chess facts; settings and thinking state are explicit. Its implementation owns priority, coalescing, cancellation, expression scheduling and audio concurrency. It never validates moves, delays input or changes chess state.

Suggested external seam:

```text
accept(GamePresentationEvent(gameId, ply, actor, facts))
setThinking(bool)
setPreferences(soundEnabled, volume, reducedMotion)
reset(gameId) / dispose()
```

Expose presentation state for the avatar renderer; inject the audio dependency and clock so timing is testable. Start with one native implementation, not a speculative general animation framework. Add a renderer seam when the actual Rive pilot and the native fallback both need it.

Integrate at **both existing gameplay callers**:

- `src/lib/src/view/game/online_game_screen.dart`: `_submitMove` currently reacts on optimistic user moves; `_commitState` reacts to delayed bot moves. Preserve both perspectives, deduplicate server echoes by game/ply, and define rollback/reconnect policy. Do not blindly add a second listener that celebrates the same move twice. React to authoritative outcomes; don't replay reactions for historical moves on reconnect.
- `src/lib/src/view/kid/bot_game_screen.dart`: its current listener gates reactions to the bot's move, so human-move branches of `detectReaction` are unreachable there. Detect the correct old/new positions for each actor. This finding is **specific to that caller**, not a claim that the online screen lacks all player reactions.
- `src/lib/src/view/game/bot_reaction.dart`: replace only avatar presentation after review; retain a static fallback. Do not change surrounding layout or board settings except honoring accessibility policy.
- `src/lib/src/service/reaction_audio.dart`: replace process-static ownership with scoped, cancellation-safe ownership, readiness handling, mute and a single reaction channel. Stop on mute, background, exit and reset. Failed audio must not fail gameplay.

Priority: terminal result > promotion > check > capture > idle. Checking captures are one reaction, not three stacked animations/sounds. No per-move victory cue or unrequested coaching. Keep labels/localization in Flutter and reuse existing EN/HU translation conventions when shipping settings/copy.

### 3. Ship restrained native treatment (2–4 engineer-days)

Keep all existing art and avatar sizes. Add expression crossfades, distinct animal motion profiles, thought indication, short avatar-local accents and optional level-matched cues. Persist mute/volume/reduced-motion in existing settings, not a new game-screen control strip. Respect OS reduced motion and audio interruptions.

Coalesce rapid events rather than queueing stale reactions. Stop idle motion when backgrounded/covered or during board dragging. Reuse image subtrees and decode only needed sizes; profile selected-avatar caching. No full-screen effects, board overlays, new piece art or character movement over squares.

### 4. One professionally authored rig (3–5 engineering days + artist estimate)

Brief an artist to keep the current animal's face, watercolor texture, palette and silhouette. Deliver editable source, eye/eyelid/mouth/ear/wing layers, neutral fallback and an export with `idle`, `think`, `surprised`, `pleased`, `furious`, `goodGame` states. Require interruptible transitions and a static reduced-motion pose.

Pilot a pinned stable Rive Flutter runtime **only inside the existing avatar widget**. Validate the target Flutter version, Android/iOS rendering, and the actual Chrome/Wasm path. Do not assume current prerelease docs match a stable runtime. Leave sound and game events under Flutter ownership, not hidden in artwork timelines.

The POC's native treatment is the low-risk interim/fallback, not the final graphics ceiling. Don't commission all eight rigs until the first reads at 64 px and improves the experience enough to justify authoring/runtime cost.

### 5. Validation and rollout (2–3 engineer-days)

- Event tests: both actors, checking captures, en passant, promotion, outcomes, optimistic echo, failed submit, reconnect, reset/dispose during pending reaction/audio work.
- Widget tests: avatar bounds, mute, app/OS reduced motion, static fallback, background/foreground, replacement during transition. All surrounding gameplay still looks and behaves the same.
- Devices: older Android, supported iPhone, Chrome/Wasm. Test headphones/speakers, silent mode, first play after opt-in and audio interruptions. Browser smoke checks do not establish mobile sound latency or subjective comfort.
- Proposed performance gate: no sustained 60 Hz frame misses and no delayed chess input. Profile UI/raster timing, memory and audio onset; no performance improvement has yet been measured.
- Feature-flag one animal on bot gameplay only; compare control versus treatment. Human games, puzzles, menus and player avatars remain unchanged. Roll back presentation without touching game state.

Estimates exclude art commissioning/revisions and are not delivery commitments. Native path: roughly **5–8 engineering days plus review/QA**; rig pilot adds its own authoring/integration time. License/provenance review applies to existing AI-generated art as well as new assets; see research report. Runtime licenses do not automatically clear example art, and the existing chessground GPL obligations are a separate pre-existing release concern.

## Files and separation

- `src/lib/main_animation_prototype.dart` — alternate entrypoint only; production `main.dart` never imports it.
- `src/lib/src/view/kid/animation_prototype_screen.dart` — throwaway local game + review controls.
- `src/lib/src/view/kid/animation_prototype_art.dart` — original-portrait animation experiment.
- `src/lib/src/view/kid/animation_prototype_motion*.dart` — native/web reduced-motion bridge; Chrome CSS preference is explicitly observed in the web POC.
- `src/assets/animation_prototype/` — 40 generated WAV cues (8 animals × 5 reactions).
- `tools/generate_animation_prototype_assets.py` — reproducible standard-library audio synthesis; no external media.
- `src/run-animation-prototype.sh` — one-command Chrome/Wasm launcher.
- `src/pubspec.yaml` — one asset-directory declaration; no new dependencies.

## POC verification (2026-12-01)

- Flutter analyzer: **no issues** in all five prototype Dart files.
- Existing Flutter test suite: **14 passed**. No permanent prototype test suite was introduced; production integration needs the tests described above.
- Promotion correction: browser repro first failed with `event=promotion mood=impressed`; after the fix it passed for all eight animals, checking `furious.png` and the animal-specific `furious.wav`. Both avatar slots report furious, reduced motion retains the expression, and unrelated happy reactions remain unchanged. This was a POC event/art mapping error, not a failure in chess promotion detection.
- Chrome/Wasm browser smoke checks passed: eight reaction buttons, legal `e2e4` plus bot reply, reset during a pending scene, all eight animals with enhancement enabled, baseline comparison, sound enable/mute, app reduced motion and emulated OS reduced motion. No browser exceptions or Flutter overflow diagnostics were observed.
- Inspected desktop screenshot and 390 px / 320 px mobile layouts. On narrow screens the review controls are below the phone; the enlarged avatar helps audition effects there.
- The installed Flutter/Wasm path did **not** reflect Chrome's `prefers-reduced-motion` in `MediaQuery` during the first check. Added a disposable web listener for that CSS preference; the repeated check passed. Native uses Flutter's system flag and still needs device validation.
- Audio's browser playback path loaded without errors. The subsequent animal-like sound pass replaces the earlier musical tones; its validation is recorded in [ANIMAL_SOUND_BRIEF.md](ANIMAL_SOUND_BRIEF.md). Subjective listening quality/realism, cold/warm latency, physical-device frame timings, native accessibility and native builds have **not** been validated.
- Run via the supplied `flutter run --wasm` launcher. A generic `flutter build web --wasm` also attempts a JavaScript fallback, which fails on the existing dartchess 64-bit literals in this toolchain. This POC does not claim a deployable JS-fallback build or change that pre-existing dependency constraint.

Production game, route, avatar, audio and localization source files were not changed by this work. Existing uncommitted localization edits were left in place. Prototype settings are not saved. Once approved, implement the selected behavior cleanly in the real module and archive/remove the throwaway entrypoint, controls and generator as appropriate; no approval or production rollout is implied by the POC.
