# Gameplay animal-reaction audio

40 short mono 24 kHz / 16-bit PCM WAV cues: eight animals × five reactions.

- Original deterministic synthesis; no external recordings, voices, music or ChessKid assets.
- Reproduce with `python3 tools/generate_animal_reaction_sounds.py` (Python standard library only).
- Animal-like buzz, chirp, sniff, grunt, snort, hum and low-grumble source/filter profiles. These are not field recordings or biologically verified calls.
- Butterfly uses imagined wing rustle, not a claimed voice; giraffe/kangaroo cues are stylized.
- `surprise`, `happy`, `furious`, `goodgame`, `encourage` map to production `AnimalSound`. Idle/thinking are silent. Promotion against the animal uses `furious`, never a happy cue.
- Approved for integration from the POC. Sounds are off by default and respect the saved in-app volume/mute setting. Perceived realism, comfort and device-speaker quality still need a human listening pass.
- Files are 0.50–0.86 seconds; maximum digital peak 0.40 full-scale with silence at both endpoints. Bounded file levels do not establish safe listening volume.
- Production gameplay and the comparison POC share this directory; no duplicate audio bundle is maintained.

See `docs/ANIMAL_SOUND_BRIEF.md` for design intent and provenance, and `docs/ANIMAL_REACTIONS_IMPLEMENTATION.md` for integration/verification.
