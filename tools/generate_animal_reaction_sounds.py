"""Generate the bundled, synthetic gameplay animal-reaction cues.

Run: python3 tools/generate_animal_reaction_sounds.py
Python standard library only. Original procedural imitations, NOT field recordings
or validated biological calls. Butterfly uses invented wing-movement foley.
Approved game presentation assets; these are not wildlife field recordings.
"""
from pathlib import Path
import math
import random
import struct
import wave

OUT = Path(__file__).resolve().parents[1] / 'src/assets/animal_reactions'
RATE = 24000
TAU = 2 * math.pi

# Source/filter profiles, not transpositions of a shared musical melody.
# Formants emphasize upper harmonics so low grunts remain audible on phone speakers.
ANIMALS = {
    'bee': dict(kind='buzz', base=205, formant=950),
    'butterfly': dict(kind='flutter', base=0, formant=0),
    'hummingbird': dict(kind='chirp', base=2350, formant=0),
    'rabbit': dict(kind='sniff', base=310, formant=1100),
    'kangaroo': dict(kind='grunt', base=135, formant=580),
    'deer': dict(kind='snort', base=180, formant=950),
    'giraffe': dict(kind='hum', base=105, formant=480),
    'tiger': dict(kind='growl', base=95, formant=640),
}

# onset, length in seconds; pitch is a contour, never a sequence of musical notes.
REACTIONS = {
    'surprise': dict(duration=.50, pulses=[(.02, .28), (.34, .11)], pitch=1.18, tension=.25),
    'happy': dict(duration=.72, pulses=[(.02, .17), (.26, .18), (.49, .17)], pitch=1.04, tension=.05),
    'furious': dict(duration=.86, pulses=[(.02, .32), (.43, .34)], pitch=.92, tension=.8),
    'goodgame': dict(duration=.75, pulses=[(.02, .64)], pitch=.88, tension=0),
    'encourage': dict(duration=.67, pulses=[(.02, .22), (.33, .24)], pitch=1.02, tension=.04),
}


def voice(phase, fundamental, formant, tension):
    """Small harmonic source shaped by a broad vocal-tract-like resonance."""
    result = 0
    for harmonic in range(1, 11):
        resonance = math.exp(-((harmonic * fundamental - formant) / (formant * .55)) ** 2)
        weight = (.20 + resonance) / harmonic
        # Slight subharmonic modulation adds roughness without a loud roar.
        result += weight * math.sin(harmonic * phase + tension * .18 * math.sin(phase / 2))
    return result


def render(animal, reaction):
    profile, mood = ANIMALS[animal], REACTIONS[reaction]
    rng = random.Random(f'animal-audio-v2:{animal}:{reaction}')
    phase = 0
    slow_noise = fast_noise = 0
    samples = []
    for index in range(round(RATE * mood['duration'])):
        t = index / RATE
        white = rng.uniform(-1, 1)
        fast_noise += .65 * (white - fast_noise)
        slow_noise += .075 * (white - slow_noise)
        breath = fast_noise - slow_noise
        active = next(((t - start, length, pulse) for pulse, (start, length)
                       in enumerate(mood['pulses']) if start <= t < start + length), None)
        if active is None:
            samples.append(0.0)
            continue
        age, length, pulse = active
        x = age / length
        envelope = min(1, age / .014) * min(1, (length-age) / .045)
        envelope *= math.exp(-.8*x)
        tension = mood['tension']
        # Asymmetric rise and fall, with breath jitter, rather than a fixed note.
        contour = 1 + .12 * math.sin(math.pi*x) - .18*x
        if reaction == 'goodgame':
            contour = 1.04 - .30*x
        fundamental = profile['base'] * mood['pitch'] * contour
        kind = profile['kind']
        if kind == 'buzz':
            # Anger is a more agitated buzz, not a happy rising chime.
            fundamental *= 1 + tension*.32 + .025*math.sin(TAU*23*t)
        elif kind == 'chirp':
            fundamental *= .85 + .65 * math.sin(math.pi*x)**2
            fundamental += 90 * math.sin(TAU*31*t)
        else:
            fundamental *= 1 + .025 * math.sin(TAU*17*t) + .016*slow_noise
        phase += TAU * fundamental / RATE

        if kind == 'buzz':
            sound = sum(math.sin(h*phase) / h for h in range(1, 9)) * .55
            sound *= .78 + .15*math.sin(TAU*(32+tension*24)*t)
            sound += .08*breath
        elif kind == 'flutter':
            # Stylized wing rustle; deliberately no invented butterfly voice.
            flutter = .20 + .80 * abs(math.sin(TAU*(9+tension*8)*age))**3
            sound = (breath*.55 + slow_noise*.5) * flutter
        elif kind == 'chirp':
            sound = .65*math.sin(phase + .20*math.sin(phase*.5)) + .12*math.sin(2*phase)
            sound *= .82 + .18*math.sin(TAU*(18+tension*14)*age)
            sound += .035*breath
        else:
            voiced = voice(phase, fundamental, profile['formant'], tension)
            roughness = .72 + .28*math.sin(TAU*(19+tension*13)*age)
            if kind == 'sniff':
                # Sniff/squeak with a short nasal grumble for frustration.
                voiced *= .32 if reaction != 'furious' else .64
                sound = voiced + breath*(.75-.35*x)
            elif kind == 'snort':
                sound = voiced*.38 + breath*(1.0-.65*x)
            elif kind == 'hum':
                sound = voiced*.72 + slow_noise*.55
            elif kind == 'growl':
                sound = voiced*roughness*.75 + breath*(.20+tension*.14)
            else:  # soft kangaroo-inspired throat grunt / breath
                sound = voiced*.66 + breath*.34
            sound *= 1 - .10 * math.sin(TAU*7*t + pulse)
        samples.append(sound * envelope)

    # Remove DC, fade file edges, match approximate RMS with a conservative peak
    # cap. These digital budgets do NOT establish safe perceived/device loudness.
    mean = sum(samples) / len(samples)
    samples = [(v-mean) * min(1, i/(RATE*.008), (len(samples)-1-i)/(RATE*.015))
               for i, v in enumerate(samples)]
    rms = math.sqrt(sum(v*v for v in samples) / len(samples))
    peak = max(abs(v) for v in samples)
    target_rms = .045 if animal == 'butterfly' else .07
    gain = min(target_rms / max(rms, 1e-9), .40 / max(peak, 1e-9))
    return [round(v*gain*32767) for v in samples]


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for animal in ANIMALS:
        for reaction in REACTIONS:
            samples = render(animal, reaction)
            with wave.open(str(OUT / f'{animal}_{reaction}.wav'), 'wb') as wav:
                wav.setnchannels(1)
                wav.setsampwidth(2)
                wav.setframerate(RATE)
                wav.writeframes(struct.pack(f'<{len(samples)}h', *samples))
    print(f'Generated {len(ANIMALS)*len(REACTIONS)} animal-like reaction sounds in {OUT}')


if __name__ == '__main__':
    main()
