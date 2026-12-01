# Opponent animal sound direction — audition draft

## Agreed direction

The animation treatment is liked. Replace generic musical cues with sounds that **suggest the actual opponent animal**. Keep the existing app, gameplay and approved animations unchanged, including the furious reaction when the child promotes. Sound remains **off by default**; no listening decision is needed now.

The POC now contains 40 **original synthetic animal-like sketches**, not wildlife recordings. These are source/filter sound-design experiments, not biologically validated calls. Their realism and pleasantness have not been approved by listening. No downloaded samples, voices or third-party media are used.

## Character palette

These are creative sound references, not claims that a species naturally expresses the game's emotions this way.

| Animal | Intended base sound | Positive response | Furious after promotion |
|---|---|---|---|
| Bella the Bee | Short wing-like buzz with a little air/noise | Light, separated buzz pulses | Rougher, agitated buzz bursts; not a musical sting |
| Flutter the Butterfly | Very quiet, **imagined wing rustle** | Delicate flutter | Faster, slightly heavier flutter; never a roar or invented voice |
| Zip the Hummingbird | Tiny curved chirps/trills | Two or three light chirps | Shorter, more insistent chirps |
| Rosie the Rabbit | Sniffs and a soft nasal grumble | Gentle sniff/squeak-like pulses | Low, short nasal grumble; no loud distress squeal |
| Kira the Kangaroo | Stylized breathy throat grunt | Light clucking/grunting pulses | Two firmer grunts; no comic boxing-impact sound |
| Dino the Deer | Airy snort with a little voiced texture | Small breathy pulses | Firmer short snorts; no huge bellow |
| Gabi the Giraffe | Stylized low, breathy hum | Soft humming pulses | A rougher, lower breath/hum; no horse-neigh substitute |
| Tara the Tiger | Soft chuff/low grumble | Small breathy chuffs | Low gravelly grumble; never a startling full-volume roar |

**Quiet characters need not be made loud.** Butterfly's sound is movement foley, not an alleged real vocalization. Silence is a valid production choice if the rustle distracts. Giraffe/kangaroo/rabbit sketches need particular scrutiny: don't claim that a generic grunt is a scientifically accurate species call.

## Emotion grammar

- **Surprise/check:** one quick sound, possibly a small echoing breath. No alarm.
- **Happy/capture:** short separated pulses using the animal's timbre. No victory jingle.
- **Furious/promotion:** rougher or more insistent texture; *not* a happy upward chime. Preserve the approved furious face and wobble.
- **Good game/loss:** one soft fading breath/buzz/grumble, not a sad human voice.
- **Encouragement:** two quiet, relaxed pulses. Does not imply engine move evaluation.
- **Idle/thinking:** silent. Don't loop a buzz or breathing track throughout a game.

Files are 0.50–0.86 seconds, mono 24 kHz/16-bit PCM. Generation is seeded and reproducible; no randomness changes the shipped files. A simple RMS target and a 0.40 full-scale digital peak ceiling bound the draft levels; these are **not** loudness-safety or listening-quality guarantees. Butterfly's target is quieter. The existing POC volume defaults to 35%, with mute always available.

## Try later

1. Run `./src/run-animation-prototype.sh` and open `http://localhost:8091/#/bot/game/1`.
2. Keep **Enhanced animal reactions** on. The current/baseline mode deliberately retains the app's old reaction WAVs.
3. Pick an animal, enable **Sound**, and start with low system volume. Enabling sound auditions encouragement.
4. Use **Animal captures**, **You capture**, **Promotion**, **You win**, and **Encouragement** to compare its five variations. **Thinking** should be silent.
5. Switch to another animal. Check that identity is audible without needing the avatar, and that furious does not sound happy.

Review on both phone speaker and headphones. Ask: recognizable or merely electronic? Cute or grating? Does repetition become tiring? Can the low-pitched animals be heard on a small speaker? Should some animals remain almost silent? These decisions are intentionally open until the user can listen.

## Production path

If the synthetic drafts still sound too electronic, replace them with **licensed short real-animal recordings and/or original foley**, keeping the same filenames and event mapping. First establish a reference and permission for each recording; don't download arbitrary zoo/YouTube audio or reuse ChessKid audio. Keep source URL, creator, exact license, permissions and edits in an asset manifest. Licensing a recording and accurately identifying its species are separate checks.

For a believable pack, a sound designer should edit/denoise selected material, retain recognizable timbre, trim/fade every clip, reduce harsh transients and match *perceived* levels. Avoid extreme pitch shifts that turn an animal into a different species. Prefer restrained authentic/foley texture over a musical instrument pretending to be an animal. Validate device playback, mute, interruption/background behavior and repeated listening before enabling a production rollout.

## Checks completed

- All 40 files regenerated byte-for-byte identically from the script; each file is unique, valid mono 24 kHz/16-bit PCM, 0.50–0.86 seconds, with zero-valued endpoints and no clipping. Measured RMS spans 0.045–0.070 full scale, maximum peak 0.400.
- Chrome/Wasm smoke checks requested every animal/reaction WAV successfully and observed the matching HTML media playback call for all 40 cues. Initial state, thinking, and a muted promotion remained silent; no browser exceptions occurred.
- Flutter analyzer is clean; the existing 14 Flutter tests passed. The approved animation module was not modified in this sound iteration.
- **Not verified:** subjective animal resemblance, pleasantness, repetition fatigue, real speaker/headphone output, perceived level matching, mobile-device latency or safe listening volume. These remain later listening/device-review tasks, not conclusions of waveform checks.

## Implementation scope

- `tools/generate_animation_prototype_assets.py`: deterministic, per-animal buzz/chirp/noise/voiced synthesis; no extra dependencies.
- `src/assets/animation_prototype/`: the same 40 reaction filenames, replacing the earlier tonal drafts.
- `src/lib/src/view/kid/animation_prototype_screen.dart`: updated review-only labels describing the audio palette.
- Existing animations, production gameplay, animal art and production audio service are untouched by this audio iteration.
