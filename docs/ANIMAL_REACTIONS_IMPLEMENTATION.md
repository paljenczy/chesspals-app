# Gameplay animal reactions — implementation and verification

## Delivered

The approved native portrait animations and animal-like sound sketches are integrated into **local bot games and online animal games**. Existing avatar sizes, board, pieces, navigation and player presentation are retained. Human opponents are unchanged. No Rive runtime or new package dependency was added.

- Player promotion produces the animal's **furious** expression and matching agitated cue.
- Captures, checks and results use opponent-perspective expressions, with result > promotion > check > capture priority. Thinking remains silent.
- Original watercolor portraits crossfade with animal-specific motion and avatar-local accents. Reduced motion preserves the expression without decorative movement.
- Settings → Animal reactions persists sound enablement, volume and reduced motion, with English and Hungarian labels. Sound defaults to **off**, volume to 35%.
- Flutter system reduced motion and the browser's `prefers-reduced-motion` are honored. Motion pauses during pointer interaction, when covered and when backgrounded; page navigation/backgrounding stops reactions and audio.
- Sound assets are synthetic animal-like sketches, **not wildlife recordings**. Butterfly wing rustle and giraffe hum are stylized interpretations. Subjective listening approval remains outstanding.

## Implementation seams

| Area | Files / responsibility |
| --- | --- |
| Chess-to-presentation | `src/lib/src/model/game/opponent_presentation.dart`: one instance per game, confirmed move history, priority/coalescing, reaction expiry, reset/dispose. Reconnect/replay and divergent histories synchronize silently; duplicate histories do not replay effects. |
| Reaction facts | `src/lib/src/model/bot/bot_reaction.dart`, `animal_sound.dart`: actor-aware chess facts and sound vocabulary. |
| Gameplay callers | `src/lib/src/view/kid/bot_game_screen.dart`, `src/lib/src/view/game/online_game_screen.dart`: observe both actors without changing legal move input. Online effects use confirmed history, not optimistic board updates. |
| Avatar | `src/lib/src/view/game/bot_reaction.dart`: original portraits, native motion profiles, crossfades, thinking and bounded accents. |
| Lifecycle/accessibility | `src/lib/src/view/game/opponent_effects_scope.dart`, `src/lib/src/service/animal_motion_preference*.dart`: settings, route/app visibility, pointer interaction and platform reduced motion. |
| Audio | `src/lib/src/service/reaction_audio.dart`: game-scoped player, lazy readiness, latest-request handling, cancellation and failure isolation. |
| Preferences | `src/lib/src/model/settings/animal_reaction_preferences.dart`, `src/lib/src/view/settings/settings_screen.dart`, EN/HU localization files. |
| Assets | `src/assets/animal_reactions/`: 40 WAVs, reproducible using `tools/generate_animal_reaction_sounds.py`. |

Integration also fixes stale local-bot replies after a game reset, restores the confirmed board after failed online submissions, and handles confirmed takebacks without mistaking them for stale packets.

## Automated verification — 2026-12-01

From `src/`:

```bash
flutter analyze
flutter test --reporter compact
```

**Analyzer: no issues. Test suite: 85 passed.** Coverage includes both actors, promotion/check/capture priority, en passant, terminal outcomes, duplicate/replayed histories, resets, audio cancellation/readiness/failure, settings persistence/localization, avatar bounds, reduced motion and lifecycle behavior.

### Chrome/Wasm production-widget smoke check

Start the isolated review target (no credentials or Lichess requests):

```bash
cd src
flutter run -d chrome --wasm -t test/support/animal_gameplay_review.dart --web-port 8092
```

From the repository root, in another terminal:

```bash
uv run --with playwright python tools/verify_animal_gameplay_browser.py
```

The script uses installed Google Chrome on macOS by default; `CHROME_PATH` overrides its executable and `REVIEW_URL` overrides `http://localhost:8092`. It uses fixed desktop coordinates for the canvas chessboard. Screenshots and a validation JSON are saved under `/tmp/chesspals-production-*`.

Verified in Chrome:

- Real chessground pawn move and production promotion picker → furious Bee avatar; silent by default.
- Production audio player requests `animal_reactions/bee_furious.wav` after sound opt-in.
- Production settings restore sound and reduced motion after browser reload.
- Reduced-motion avatar remains visually still during a reaction.
- 390 px mobile viewport screenshot; no browser exceptions or overflow diagnostics.

The smoke check initially exposed an offline-harness startup error: Flutter web's initial focus traversal reached review toolbar controls before their render boxes had been laid out (`RenderBox.size` assertion). The harness now adds those controls after the first frame. The exact browser regression passes at startup and reload; temporary diagnostic handlers were removed. This change is confined to the review fixture, not production gameplay.

## Remaining validation / limits

- Physical Android/iPhone testing: audio interruptions/silent mode, first-play latency, OS accessibility behavior and frame/memory profiling.
- Real Lichess end-to-end smoke testing; online behavior has automated fixture tests, not a live authenticated session in this verification.
- Subjective listening and child/caregiver review. Browser playback assertions do not establish sound realism, comfort or mobile latency.
- Existing portraits are flat images, not articulated rigs. Independent blinking, ears/wings and mouth shapes still require layered artwork and the separately planned rig pilot.
- The original comparison POC remains isolated in `main_animation_prototype.dart`; production does not import it. Run only one Flutter web target at a time because their build outputs share `src/build/web`.
- This is source integration, not a production deployment or a feature-flagged rollout. No commit or push was performed.

The original research, plan and sound brief remain as POC-era records. This document supersedes their statements that production gameplay was unmodified.
