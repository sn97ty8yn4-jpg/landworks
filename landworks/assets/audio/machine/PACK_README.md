# Durham Park — Machine Audio v1

80 original sound effects (42 loops, 38 one-shots) for a Kubota KX080-3-style excavator and B7100 HST-style compact tractor. These are procedural approximations, not recordings of those machines. No OEM sound library or external samples were used. Suitable as a prototyping audio set; audition and tune against actual machine recordings if exact realism is required.

## Contents
- `wav/`: 48 kHz, mono, 16-bit PCM source files.
- `ogg/`: same clips in Ogg Vorbis for game runtime. Use **one format**, not both.
- `manifest.json` and `manifest.csv`: asset IDs, paths, loop flags, approximate engine RPM and trigger descriptions.
- `generator.py`: reproducible source (Python, NumPy, SciPy, soundfile, FFmpeg).

## Integration
- Load engine idle/low/mid/high as independent loop players. Crossfade adjacent RPM bands over 150–350 ms (equal-power or normalized weights). Use modest pitch variation, typically 0.90–1.12. Fade in the load band under digging, climbing or heavy traction; do not play every engine layer at full volume.
- Start/stop are complete transitions; briefly overlap the end of start with idle, or begin stop while fading out idle. Throttle one-shots are optional alternatives to RPM crossfades.
- Add hydraulic loops only while their respective controls are active. Scale volume by commanded velocity and estimated load. Relief audio should be brief and gated by pressure limit. Slew and travel should be separate layers.
- For excavator travel use track mechanical + exactly one blended ground-surface layer. For tractor travel use tyre roll + surface + HST drive; forward and reverse HST are mutually exclusive.
- Apply random variation to bucket contact/dump one-shots and trigger at actual contact or release events, not every frame. Scale by impulse or bucket payload. Auger loop requires rotation and soil contact; mower deck requires PTO, while mowing grass also requires vegetation contact.
- Mono files are intended for 3D positional audio. Start with engine source at chassis, hydraulics near pump, travel at undercarriage, impact/dump at attachment. Set distance attenuation and mix in game. Suggested initial relative gains: engine 0.8, hydraulics 0.35, travel 0.35, surface 0.25, impacts 0.65. Tune in context.
- The reverse alarm has a built-in quiet interval; repeat only when the reverse condition is active.
- Loops have been synthesized periodically and boundary-smoothed; play with looping enabled and no inserted silence. Check the engine's Ogg decoder loop behavior; use WAV if it introduces padding.

## Rights
Original synthetic assets supplied for use, modification and redistribution with your game; no third-party samples. Machine names are compatibility references, not OEM endorsement.
