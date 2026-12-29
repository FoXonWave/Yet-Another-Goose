# Goose sound recordings

Yet Another Goose bundles two short, edited recordings of real goose calls.
Both original recordings are dedicated to the public domain under
[CC0 1.0 Universal](https://creativecommons.org/publicdomain/zero/1.0/).
The source pages explicitly allow copying, modification and distribution,
including commercial uses.

| Bundled effect | Original recording and author | License |
| --- | --- | --- |
| `honk.wav` | [Goose Trumpet (loud honk) - Best Capture](https://freesound.org/people/el_boss/sounds/740197/) — **el_boss** (field recording, Zoom H4N Pro) | CC0 1.0 |
| `quack.wav` | [Waterfowl - Brown Chinese Goose; Female Honk, Close Perspective](https://freesound.org/people/TheKingOfGeeks360/sounds/829858/) — **TheKingOfGeeks360** (female domestic brown Chinese goose) | CC0 1.0 |

The bundled WAVs derive from the openly playable high-quality MP3 previews
linked from the above Freesound pages. They were trimmed around the calls,
converted to mono 24 kHz PCM, gently equalized, dynamically normalized and
given short fades to avoid clicks. The original field recordings are not
synthesized game audio. The application requires no network connection to
play either sound.

Reproducible asset generation: `python3 generate_sounds.py` (optional; uses
ffmpeg and validates source SHA-256 digests). The app's build uses the
already bundled WAV files.
