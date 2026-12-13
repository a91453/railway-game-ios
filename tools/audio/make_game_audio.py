#!/usr/bin/env python3
"""Synthesize the game's music and sound effects (RailwayGameApp/Resources/Audio/).

The sound effects use the same synth as the first promo video's soundtrack:
a station chime, a whoosh, a rail joint, and the sounds of something put
up and of money coming in (decision 117), and of something refused and a
warning (decision 184), a ticket issued (decision 373), the followed
train's horn (decision 403) and the evening garbage truck's tune (decision
437, Für Elise, public domain). They are made here from sine waves and
seeded noise. The two music loops (the theme, a minuet in C, and the
winter tune) are played from their MML stems on sampled instruments
(`sampled_music.py`, decision 815's later note): a pinned SoundFont bank,
a bank built from recorded piano and string samples in front of it
(`chamber_bank.py`) and an npm renderer, all tools only. The output is the same on every run.

Decision 219: the station chimes are played from scores of railway game ios
(`scores/*.score.json`, checked by `score.py`): the local chime (the
station chime above), the metro interchange chime and the tourist chime,
each also as its motif, the first notes alone, for high speed. Decision
256: the goal-met tune is played from its score too (`scores/goal-met`,
kept to the chime rules), as a whole only, and so is decision 315's
line-acquired tune (`scores/line-acquired`) and decision 1044's
line-opened fanfare (`scores/line-opened`). Decision 815:
the theme (`music-loop.caf`) and the winter tune (`music-winter.caf`,
Jingle Bells, public domain) are each three stems written in MML
(`mml/theme-*.mml`, `mml/winter-*.mml`), the instruments in
`sampled/arrangements.json`, peak-limited and levelled to the same ITU-R
BS.1770 loudness. Every file
is listed in `manifest.json` with its source, SHA-256, peak, RMS and its
loop seam or end, and the music its loudness.

    python3 tools/audio/make_game_audio.py RailwayGameApp/Resources/Audio
    python3 tools/audio/make_game_audio.py --check RailwayGameApp/Resources/Audio
    python3 tools/audio/make_game_audio.py --check --layers S,H RailwayGameApp/Resources/Audio

Decision 1422: the files come in three layers, and `--check` takes them
one by one (`--layers`, a comma list, all three by default):

- S, synthesized: made again in a temporary folder, every file and its
  manifest entry byte for byte the committed ones, on any machine.
- P, sampled (the music on sampled instruments and the melody piano):
  rendered again (Node and the sound banks), each file's 16-bit PCM the
  committed one's (a WAV's or lossless CAF's read back, an AAC's from
  `pcmSha256` in its entry) and its source keys the same; `--strict` also
  wants its bytes and whole entry, since AAC encoders differ between
  machines. What cannot be rendered or compared here is printed as
  skipped, never passed.
- H, placed (`placed.json`): decision 1243's author-owned files and the
  mood tunes still in Apple's AAC; each file's SHA-256 and manifest entry
  as placed.json registers them. Writing the manifest copies a placed
  file's entry from there once its SHA-256 matches.

Every check also fails unless the committed files are exactly the three
layers' and manifest.json lists exactly them (a file added, removed or
changed by a byte fails). `--release` also fails on a placed file whose
provenance is not filled in, and on a P file encoded by Apple's encoder
(`iTunSMPB`); a plain `--check` only warns of missing provenance.

Needs numpy, ffmpeg on the PATH (the music's ALAC CAF) and Node with npm
(the sampled renderer, installed into `sampled/node_modules` on first use);
the bank is downloaded once into `~/.cache/railway-game-ios/` (or read from
`AUDIO_SOUNDBANK`) and checked by SHA-256, and the chamber bank's samples
(about 400 MB) are downloaded and the bank built there once, every file
and the bank checked by SHA-256.
"""

import argparse
import copy
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
import wave

import numpy as np

import chamber_bank
import melody_samples
import sampled_music
import score as scores

HERE = os.path.dirname(os.path.realpath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
MANIFEST = os.path.join(HERE, "manifest.json")
MML_CORE = os.path.join(HERE, "mml-core", "core.js")
# The mml-tools commit `mml-core/core.js` was copied from (mml-core/README.md).
MML_CORE_COMMIT = "0a974f68c05112f2d871c5de837ae15d29fc9af2"

SR = 48_000


def note_hz(m):
    return 440.0 * 2 ** ((m - 69) / 12)


def pluck(m, length=0.9):
    return pluck_frames(m, int(SR * length))


def pluck_frames(m, frames):
    k = np.arange(frames) / SR
    f = note_hz(m)
    env = np.exp(-k * 5.5) * np.minimum(1, k * 400)
    return env * (np.sin(2 * np.pi * f * k) + 0.35 * np.sin(4 * np.pi * f * k) + 0.12 * np.sin(6 * np.pi * f * k))


def pad(ms, length):
    k = np.arange(int(SR * length)) / SR
    env = np.minimum(1, k / 0.6) * np.minimum(1, (length - k) / 0.8).clip(0)
    out = np.zeros_like(k)
    for m in ms:
        f = note_hz(m)
        for det in (-0.12, 0.0, 0.12):
            out += np.sin(2 * np.pi * f * (1 + det / 100) * k + det)
    return env * out / (3 * len(ms))


def clack():
    k = np.arange(int(SR * 0.08)) / SR
    noise = np.random.default_rng(7).standard_normal(len(k))
    noise = np.convolve(noise, np.ones(6) / 6, mode="same")
    return noise * np.exp(-k * 70) + 0.6 * np.sin(2 * np.pi * 180 * k) * np.exp(-k * 50)


def bell(m, length=2.2):
    return bell_frames(m, int(SR * length))


def bell_frames(m, frames):
    k = np.arange(frames) / SR
    f = note_hz(m)
    return np.exp(-k * 2.2) * (np.sin(2 * np.pi * f * k) + 0.4 * np.sin(2 * np.pi * f * 2.76 * k) * np.exp(-k * 3))


def glock_frames(m, frames):
    """Decision 815: a glockenspiel, the bell's brighter, shorter cousin:
    the bar's first three modes (1, 2.756 and 5.404 times the note), the
    upper ones dying fast, struck in a millisecond."""
    k = np.arange(frames) / SR
    f = note_hz(m)
    return np.minimum(1, k * 1000) * (
        np.exp(-k * 2.6) * np.sin(2 * np.pi * f * k)
        + 0.25 * np.exp(-k * 9) * np.sin(2 * np.pi * f * 2.756 * k)
        + 0.08 * np.exp(-k * 20) * np.sin(2 * np.pi * f * 5.404 * k)
    )


def sleigh_frames(m, frames):
    """Decision 815: a shake of sleigh bells: four little jingles within
    35 ms, each a handful of inharmonic partials between 2.5 and 7 kHz
    (where a phone's speaker still plays them) that die in a few
    hundredths of a second, over a breath of high-passed noise. The note's pitch only picks the shake (its seed),
    so a pattern of pitches does not repeat one shake mechanically."""
    rng = np.random.default_rng(1_000 + m)
    k = np.arange(frames) / SR
    out = np.zeros(frames)
    offsets = np.concatenate([[0.0], np.sort(rng.uniform(0.004, 0.035, 3))])
    for j, at in enumerate(offsets):
        i = int(at * SR)
        t = k[: frames - i]
        jingle = np.zeros(len(t))
        for _ in range(5):
            f = rng.uniform(2_500, 7_000)
            jingle += rng.uniform(0.3, 1.0) * np.exp(-t * rng.uniform(25, 45)) * np.sin(2 * np.pi * f * t + rng.uniform(0, 2 * np.pi))
        out[i:] += (1.0 if j == 0 else rng.uniform(0.5, 0.9)) * np.minimum(1, t * 2000) * jingle
    noise = np.diff(rng.standard_normal(frames + 1))
    out += 0.3 * noise * np.exp(-k * 60)
    return out / 5


def whoosh(length):
    k = np.arange(int(SR * length)) / SR
    noise = np.random.default_rng(int(length * 1000)).standard_normal(len(k))
    u = k / length
    # A one-pole low-pass swept up and back down: the noise rises and falls.
    cut = 0.02 + 0.25 * np.sin(np.pi * u) ** 2
    out = np.zeros_like(noise)
    y = 0.0
    for j in range(len(noise)):
        y += cut[j] * (noise[j] - y)
        out[j] = y
    return out * np.sin(np.pi * u) ** 1.5


def ticket():
    """Decision 373: a ticket issued, as a ticket machine prints one: the
    printer's feed, a buzz of filtered noise pulsing at its stepper's 180
    steps a second over the stepper's own faint 360 Hz, for a third of a
    second; the cutter's snap; the ticket dropping into the tray."""
    out = np.zeros(int(0.7 * SR))
    feed = int(0.32 * SR)
    k = np.arange(feed) / SR
    noise = np.random.default_rng(373).standard_normal(feed)
    # The difference of two one-pole low-passes: a band around 1.5-4 kHz.
    lows = []
    for cut in (0.45, 0.12):
        y = 0.0
        low = np.zeros(feed)
        for j in range(feed):
            y += cut * (noise[j] - y)
            low[j] = y
        lows.append(low)
    band = lows[0] - lows[1]
    steps = 0.55 + 0.45 * np.sin(2 * np.pi * 180 * k) ** 2
    hum = 0.25 * np.sin(2 * np.pi * 360 * k)
    # In and out over 20 ms, so the feed starts and stops without a click.
    edge = np.minimum(1, np.minimum(k, k[-1] - k) / 0.02)
    out[:feed] += 0.8 * edge * (band / np.abs(band).max() * steps + hum)
    snap = clack()
    snap = np.diff(snap, prepend=0.0)  # brighter: a blade, not a joint
    start = int(0.35 * SR)
    out[start : start + len(snap)] += 0.6 * snap / np.abs(snap).max()
    drop = clack()
    start = int(0.47 * SR)
    out[start : start + len(drop)] += 0.5 * drop
    return out


# Decision 403 (續二): the followed train's horn, by the kind of train. The
# owner's OpenWorld reference sounds a car's horn as two square waves a
# major third apart (365 and 455 Hz) in one short envelope: in over 25 ms,
# held to 0.18 s, out by 0.32 s (`engine/audio.js` `horn()`). The trains'
# horns keep its shape, two or three tones sounded together, with each
# kind's own tones, timbre and length; the tones are notes of the music's
# C major (the music plays under them), near the pitch of each kind's real
# horn (no recording is measured: estimated, as README.md says).
HORNS = {
    # A Taiwan Railway EMU's or electric locomotive's air horn: two
    # tones a major third apart, G4 and B4, brassy, a second long.
    "electric": {"notes": [67, 71], "shape": "saw", "attack": 0.04, "hold": 0.8, "release": 0.18, "bright": 2600},
    # A diesel locomotive's three-chime air horn, lower, longer and fuller:
    # A3, C4 and E4, an A minor chord, as the chimes of a locomotive horn
    # are tuned to a chord.
    "diesel": {"notes": [57, 60, 64], "shape": "saw", "attack": 0.07, "hold": 1.2, "release": 0.25, "bright": 1800},
    # A steam whistle: breath first, a D5 over its octave, slow to speak.
    "steam": {"notes": [74, 86], "shape": "whistle", "attack": 0.16, "hold": 1.3, "release": 0.35, "bright": 4000},
    # The high-speed train's electronic horn: E5 and G5, smooth and short.
    "highSpeed": {"notes": [76, 79], "shape": "square", "attack": 0.015, "hold": 0.55, "release": 0.12, "bright": 3000},
    # A metro train's electronic horn: OpenWorld's envelope as it is, on
    # A5 and C#6 (its own third, an octave and a fifth above its car's).
    "metro": {"notes": [81, 85], "shape": "square", "attack": 0.025, "hold": 0.155, "release": 0.14, "bright": 5000},
}


# Each horn's RMS: -12 dBFS, about the station chimes' loudness.
HORN_RMS = 10 ** (-12 / 20)


def horn(kind):
    """Decision 403 (續二): one blow of `kind`'s horn (``HORNS``): its tones
    sounded together, each a band-limited saw (an air horn's), square (an
    electronic horn's, OpenWorld's) or a whistle's sine with breath,
    softened above the kind's `bright` cut, in OpenWorld's envelope (in
    over `attack`, held, out over `release`, both curved as its
    exponential ramps). An air horn's pitch rises the last 3% as the air
    comes in, as real ones do."""
    h = HORNS[kind]
    length = h["attack"] + h["hold"] + h["release"]
    n = int(round((length + 0.05) * SR))
    t = np.arange(n) / SR
    out = np.zeros(n)
    for i, m in enumerate(h["notes"]):
        f = note_hz(m)
        bend = np.ones(n)
        if h["shape"] == "saw":
            bend = 1 - 0.03 * np.exp(-t / max(h["attack"], 0.01))
        phase = 2 * np.pi * np.cumsum(f * bend) / SR
        tone = np.zeros(n)
        harmonic = 1
        while harmonic * f < min(h["bright"] * 3, SR / 2 - 1000):
            # A gentle low-pass: each harmonic above the cut down by its
            # share past it.
            soft = 1 / (1 + (harmonic * f / h["bright"]) ** 2)
            if h["shape"] == "saw":
                tone += soft * np.sin(harmonic * phase) / harmonic
            elif h["shape"] == "square" and harmonic % 2:
                tone += soft * np.sin(harmonic * phase) / harmonic
            elif h["shape"] == "whistle" and harmonic == 1:
                tone += np.sin(phase)
            harmonic += 1
        out += tone * (1.0 - 0.15 * i)
    if h["shape"] == "whistle":
        # The steam's breath: noise in a band round the whistle's tone
        # (the difference of two one-pole low-passes, about 300 Hz to
        # 2 kHz, as the ticket's feed), louder as it speaks than once it
        # sings.
        noise = np.random.default_rng(403).standard_normal(n)
        lows = []
        for cut in (0.25, 0.04):
            y = 0.0
            low = np.zeros(n)
            for j in range(n):
                y += cut * (noise[j] - y)
                low[j] = y
            lows.append(low)
        breath = lows[0] - lows[1]
        breath = breath / np.abs(breath).max()
        out = out / np.abs(out).max() + breath * (0.15 + 0.45 * np.exp(-t / 0.2))
    a, hold, r = h["attack"], h["hold"], h["release"]
    rise = np.clip(t / a, 0, 1)
    fall = np.clip((t - a - hold) / r, 0, 1)
    env = (1 - (1 - rise) ** 3) * (1 - fall) ** 3
    return out * env


# Decision 1180: steel truss bridge low-frequency rolling boom (31.5 Hz – 12.5 kHz,
# measured from local reference rolling-bridge-v1; no raw audio imported).
BRIDGE_SPECTRUM = [
    -10, -7, 0, -2, -4, -3, 0, -3, -2, -2, -2, -4, -4, -6,
    -7, -9, -11, -12, -15, -17, -19, -21, -22, -23, -24, -24, -30,
]
BRIDGE_FRAMES = 4 * SR


def bridge_rumble():
    """Decision 1180: a 4-second loop of the hollow low-frequency boom as a
    train rolls across a steel truss bridge, seeded noise shaped to the bridge
    spectrum over subtle girder resonances (integer cycles in 4 s) and a slow swell."""
    n = BRIDGE_FRAMES
    t = np.arange(n) / SR
    k = np.arange(n) / n
    noise = shaped(BRIDGE_SPECTRUM, n, 11800)
    girder = (
        0.16 * np.sin(2 * np.pi * 47 * t + 0.3)
        + 0.14 * np.sin(2 * np.pi * 52 * t + 1.7)
        + 0.12 * np.sin(2 * np.pi * 59 * t + 2.9)
        + 0.08 * np.sin(2 * np.pi * 124 * t + 0.8)
    )
    swell = 1.0 + 0.10 * np.sin(2 * np.pi * k) + 0.06 * np.sin(2 * np.pi * 3 * k + 1.2) + 0.05 * np.sin(2 * np.pi * 5 * k + 2.1)
    return from_zero((noise + girder) * swell)


# Decision 1180: cab/control-stand mechanical & pneumatic cues, shaped to
# measured third-octave bands (no raw recordings imported).
NOTCH_CLICK_SPECTRUM = [
    -45, -25, -27, -32, -25, -21, -32, -15, -18, -20, -17, -15, -16, -14,
    0, -12, -10, -10, -7, -7, -6, -5, -4, -2, -2, -2, -6,
]
AIR_BRAKE_SPECTRUM = [
    -19, -20, -16, -16, -15, -14, -13, -11, -11, -10, -9, -8, -7, -6,
    -5, -5, -4, -2, -3, -2, -2, -1, -1, -1, -1, 0, -5,
]
BRAKE_RELEASE_SPECTRUM = [
    -26, -28, -25, -20, -22, -23, -21, -19, -18, -15, -14, -15, -13, -12,
    -11, -11, -9, -9, -6, -6, -5, -4, -3, -2, -1, 0, -6,
]
PASSING_AIR_SPECTRUM = [
    -27, -25, -23, -21, -20, -16, -16, -13, -11, -10, -8, -7, -6, -5,
    -4, -3, -2, -1, -1, 0, 0, 0, 0, 0, 0, 0, -6,
]
PASSING_RAIL_SPECTRUM = [
    -16, -14, -12, -10, -8, -7, -5, -4, -4, -2, -1, -1, -1, 0,
    -1, -3, -5, -8, -11, -14, -17, -20, -23, -26, -29, -31, -35,
]


def _cosine_tail(n, seconds):
    t = np.arange(n) / SR
    fade = np.clip((n / SR - t) / seconds, 0, 1)
    return 0.5 - 0.5 * np.cos(np.pi * fade)


def notch_click():
    """Decision 1180: master-controller detent click (two tight metallic pawl
    contacts 14 ms apart with damped lever modes near 835 Hz and 6 kHz)."""
    n = int(0.09 * SR)
    t = np.arange(n) / SR
    burst = shaped(NOTCH_CLICK_SPECTRUM, n, 11801)
    env = np.minimum(1.0, t / 0.0005) * np.exp(-t * 95)
    t2 = np.maximum(0.0, t - 0.014)
    latch = np.where(t >= 0.014, np.minimum(1.0, t2 / 0.0004) * np.exp(-t2 * 115), 0.0)
    modes = (
        0.9 * np.sin(2 * np.pi * 835 * t) * np.exp(-t * 70)
        + 0.45 * np.sin(2 * np.pi * 2450 * t) * np.exp(-t * 110)
        + 0.35 * np.sin(2 * np.pi * 6070 * t) * np.exp(-t * 150)
    ) * np.minimum(1.0, t / 0.0005)
    second_mode = np.where(t >= 0.014, 0.5 * np.sin(2 * np.pi * 920 * t2) * np.exp(-t2 * 90), 0.0)
    return (burst * (env + 0.55 * latch) + 0.45 * (modes + second_mode)) * _cosine_tail(n, 0.006)


def air_brake():
    """Decision 1180: pneumatic service-brake valve application hiss (broadband
    air rush with subtle 1470 Hz valve whistle decaying over 1.2 s)."""
    n = int(1.2 * SR)
    t = np.arange(n) / SR
    hiss = shaped(AIR_BRAKE_SPECTRUM, n, 11802)
    rise = 1.0 - np.exp(-t / 0.012)
    body = rise * (np.exp(-t * 2.4) + 0.65 * np.exp(-t * 28))
    whistle = 0.16 * np.sin(2 * np.pi * 1470 * t) * rise * np.exp(-t * 4.5)
    return (hiss * body + whistle) * _cosine_tail(n, 0.15)


def brake_release():
    """Decision 1180: crisp pneumatic release exhaust puff (0.65 s, airier
    above 4 kHz with steep valve decay)."""
    n = int(0.65 * SR)
    t = np.arange(n) / SR
    hiss = shaped(BRAKE_RELEASE_SPECTRUM, n, 11803)
    rise = 1.0 - np.exp(-t / 0.004)
    env = rise * np.exp(-t * 7.8) * (1.0 + 0.5 * np.exp(-t * 40))
    return hiss * env * _cosine_tail(n, 0.06)


def passing_wind():
    """Decision 1180: opposite-track train meeting aerodynamic pressure wave and
    body rush (0.9 s asymmetric bow pulse + Doppler brightness sweep)."""
    n = int(0.90 * SR)
    t = np.arange(n) / SR
    u = t / (n / SR)
    air = shaped(PASSING_AIR_SPECTRUM, n, 11804)
    rail = shaped(PASSING_RAIL_SPECTRUM, n, 11805)
    crest = np.exp(-0.5 * ((u - 0.42) / 0.13) ** 2)
    wake = 0.42 * np.exp(-0.5 * ((u - 0.68) / 0.17) ** 2)
    bow = 0.55 * np.sin(2 * np.pi * 52 * (t - 0.38)) * np.exp(-0.5 * ((u - 0.42) / 0.08) ** 2)
    lpf = np.zeros(n)
    y = 0.0
    cut = np.where(u < 0.45, 0.85, 0.85 - 0.60 * np.clip((u - 0.45) / 0.45, 0, 1))
    mixed = (air * 0.72 + rail * 0.48) * (crest + wake)
    for j in range(n):
        y += cut[j] * (mixed[j] - y)
        lpf[j] = y
    edge = np.sin(np.pi * u) ** 0.7
    return (lpf + bow) * edge


def door_lock():
    """Decision 1180: station cab door pneumatic-mechanical latch (double deadbolt
    engagement at 0 and 24 ms, damped below 1.5 kHz)."""
    n = int(0.20 * SR)
    t = np.arange(n) / SR
    t2 = np.maximum(0.0, t - 0.024)
    modes_a = (
        1.0 * np.sin(2 * np.pi * 178 * t) * np.exp(-t * 36)
        + 0.60 * np.sin(2 * np.pi * 306 * t) * np.exp(-t * 48)
        + 0.24 * np.sin(2 * np.pi * 528 * t) * np.exp(-t * 70)
    )
    modes_b = np.where(
        t >= 0.024,
        (
            0.82 * np.sin(2 * np.pi * 178 * t2) * np.exp(-t2 * 38)
            + 0.52 * np.sin(2 * np.pi * 306 * t2) * np.exp(-t2 * 52)
            + 0.20 * np.sin(2 * np.pi * 528 * t2) * np.exp(-t2 * 75)
        ) * np.minimum(1.0, t2 / 0.0015),
        0.0,
    )
    thump = 0.50 * np.sin(2 * np.pi * 65 * t) * np.exp(-t * 28)
    noise = np.random.default_rng(11806).standard_normal(n)
    y = 0.0
    low = np.zeros(n)
    for j in range(n):
        y += 0.14 * (noise[j] - y)
        low[j] = y
    contact = low * (np.exp(-t * 95) + np.where(t >= 0.024, 0.75 * np.exp(-t2 * 95), 0.0))
    rise = np.minimum(1.0, t / 0.0015)
    return rise * (modes_a + modes_b + thump + 0.5 * contact) * _cosine_tail(n, 0.025)


# Decision 343: the running loops, made to the spectra of recordings of
# trains running (`measure_running_spectrum.py`; the recordings, their
# licences and the stretches measured are in README.md). Median
# third-octave band levels from 31.5 Hz to 12.5 kHz, in dB below the
# loudest band.
RUNNING_BANDS = [1000 * 2 ** (n / 3) for n in range(-15, 12)]
RUNNING_SPECTRA = {
    # A KTX between two cars at speed (Wu's two are commuter trains).
    "highSpeed": [-0, 0, -3, -2, -1, -4, -13, -11, -10, -8, -10, -14, -16, -19,
                  -22, -21, -20, -26, -29, -32, -36, -39, -36, -42, -46, -49, -53],
    # Two trains in Taiwan, near Guishan and near Banqiao, the mean of each.
    "electric": [-3, -4, -4, -0, -4, -5, -1, 0, -5, -7, -10, -9, -15, -14,
                 -16, -19, -22, -19, -19, -19, -21, -23, -27, -29, -31, -27, -33],
}
# 8 s at 48 kHz: whole IMA4 packets (64 frames), so the CAF loops without
# a gap.
RUNNING_FRAMES = 8 * SR


def shaped(levels, n, seed):
    """`n` frames of seeded noise shaped to third-octave band `levels` (dB,
    from 31.5 Hz to 12.5 kHz) in one circular FFT, so its end runs into its
    start; RMS 1."""
    spectrum = np.fft.rfft(np.random.default_rng(seed).standard_normal(n))
    freqs = np.fft.rfftfreq(n, 1 / SR)
    # The levels are per band, a third of an octave wide: per bin, less by
    # the band's width.
    bands = np.array(RUNNING_BANDS)
    density = np.array(levels) - 10 * np.log10(bands)
    level = np.interp(np.log(np.maximum(freqs, 1)), np.log(bands), density)
    gain = 10 ** (level / 20)
    gain[(freqs < bands[0] * 2 ** (-1 / 6)) | (freqs > bands[-1] * 2 ** (1 / 6))] = 0
    x = np.fft.irfft(spectrum * gain, n)
    return x / np.sqrt(np.mean(x**2))


def from_zero(x):
    """`x` turned to start where it crosses zero, as an IMA4 packet decodes
    from silence: a loop that started away from it would click at every
    turn."""
    turn = int(np.argmin(np.abs(x[: SR // 4]) + np.abs(np.diff(x[: SR // 4 + 1]))))
    return np.roll(x, -turn)


def running(kind):
    """An 8-second loop of a train running: seeded noise shaped to the
    measured spectrum (`shaped`) under a slow swell of about a decibel;
    the electric one with a rail joint every 1.6 s (25 m rails at 60 km/h,
    the speed it plays at its own rate), struck by both axles of the near
    bogie and then, softer, of the far one."""
    n = RUNNING_FRAMES
    x = shaped(RUNNING_SPECTRA[kind], n, 343 + len(kind))
    k = np.arange(n) / n
    swell = 1 + 0.06 * np.sin(2 * np.pi * k) + 0.04 * np.sin(2 * np.pi * 3 * k + 1) + 0.03 * np.sin(2 * np.pi * 5 * k + 2)
    x = x * swell
    if kind == "electric":
        joint = clack()
        joint = joint / np.abs(joint).max() * 2.5
        for start in np.arange(0.4, 8, 1.6):
            for at, strength in [(0, 1.0), (0.126, 0.8), (0.84, 0.5), (0.966, 0.4)]:
                first = int(round((start + at) * SR))
                where = (first + np.arange(len(joint))) % n
                x[where] += strength * joint
    return from_zero(x)


# Decision 567: the diesel running loops, made to the Gepponkoku's
# (Simulation Country GAPAN 月本國, https://gepponkoku.nation.jp) recording
# of a KiHa 41 2000 on the Bantan Line (`measure_diesel_engine.py`; the
# files, the stretches measured and the site's terms are in README.md and
# decision 567). Each: the engine's fundamental in Hz, the level of its
# first 12 harmonics and the third-octave bands of the noise under them
# (31.5 Hz to 12.5 kHz), in dB below the noise's loudest band.
DIESEL_ENGINES = {
    # Standing, the engine idling (`dc40r_stn`, 0–2 s).
    "dieselIdle": {
        "f0": 33.75,
        "harmonics": [-5, 2, -10, -9, -7, 1, -17, -2, -2, -15, -6, -11],
        "floor": [-17, -18, -19, -13, -12, -14, -11, -8, -3, 0, -3, -7, -8, -9,
                  -12, -10, -10, -13, -12, -14, -17, -20, -22, -19, -20, -19, -20],
    },
    # Pulling away, the engine notched up (`dc40r_go-a`, 26–38 s).
    "diesel": {
        "f0": 38.25,
        "harmonics": [-23, 7, 4, -2, -7, -7, 7, -7, -8, -14, -22, -13],
        "floor": [-19, -18, -17, -11, -7, -8, -6, -7, -2, 0, -1, -4, -2, -5,
                  -9, -12, -11, -12, -12, -15, -17, -20, -20, -14, -11, -13, -19],
    },
    # Coasting to a stop, the engine back at idle under the wheels
    # (`dc40r_i-stop`, 0–32 s).
    "dieselCoast": {
        "f0": 33.75,
        "harmonics": [-9, -2, -10, -18, -19, 1, -19, -8, -10, -13, -12, -20],
        "floor": [-19, -18, -16, -10, -9, -5, -4, -4, -1, 0, -2, -4, -4, -5,
                  -10, -12, -13, -15, -15, -17, -20, -22, -24, -22, -22, -23, -26],
    },
}
# The idle loop is 4 s (no wheels, nothing slow to repeat); the others 8 s,
# as the running loops. Every harmonic of each fundamental runs a whole
# number of cycles in its loop (33.75 Hz × 4 s = 135, 38.25 Hz × 8 s = 306).
DIESEL_FRAMES = {"dieselIdle": 4 * SR, "diesel": 8 * SR, "dieselCoast": 8 * SR}


def diesel(kind):
    """A loop of a diesel railcar: seeded noise shaped to the measured floor
    (`shaped`) and, over it, the engine's 12 harmonics at their measured
    levels, the fundamental wavering by about half a percent twice in each
    4 seconds as a real engine's does; moving (not idling), the electric
    loop's swell and rail joints (`running`)."""
    engine = DIESEL_ENGINES[kind]
    n = DIESEL_FRAMES[kind]
    x = shaped(engine["floor"], n, 567 + len(kind))
    # The noise is RMS 1: the bands' power together is 1, so a level of 0 dB
    # is that over the bands' sum.
    reference = 1 / np.sum(10 ** (np.array(engine["floor"]) / 10))
    t = np.arange(n) / SR
    waver = 0.4 * np.sin(2 * np.pi * 0.5 * t)
    phases = np.random.default_rng(567).uniform(0, 2 * np.pi, len(engine["harmonics"]))
    for k, (level, phase) in enumerate(zip(engine["harmonics"], phases), start=1):
        amplitude = np.sqrt(2 * reference * 10 ** (level / 10))
        x += amplitude * np.sin(2 * np.pi * k * engine["f0"] * t + k * waver + phase)
    if kind != "dieselIdle":
        k = np.arange(n) / n
        x *= 1 + 0.06 * np.sin(2 * np.pi * k) + 0.04 * np.sin(2 * np.pi * 3 * k + 1) + 0.03 * np.sin(2 * np.pi * 5 * k + 2)
        joint = clack()
        joint = joint / np.abs(joint).max() * 2.5 * np.sqrt(np.mean(x**2))
        for start in np.arange(0.4, 8, 1.6):
            for at, strength in [(0, 1.0), (0.126, 0.8), (0.84, 0.5), (0.966, 0.4)]:
                first = int(round((start + at) * SR))
                where = (first + np.arange(len(joint))) % n
                x[where] += strength * joint
    return from_zero(x)


# Decision 664: the motor loops of an electric train, made to the
# Gepponkoku's (Simulation Country GAPAN 月本國, https://gepponkoku.nation.jp)
# recordings of a JR Central 313 series (3000 番台, IGBT VVVF) on the Gotemba
# Line (`measure_motor_sound.py`; the files, the stretches measured, how
# their speed was read and the site's terms are in README.md and decision
# 664). For each speed (km/h) a loop is made at, pulling away (`power`, from
# `313-3k_go-top`) and braking (`brake`, from `313-3k_top-stop`): the
# motors' tones, each [Hz, dB], and their level together, both in dB under
# the recording's whole sound there; `steady` where the tones hold still
# as the speed changes (the inverter's carrier at low speed), so the app
# plays that loop at its own rate rather than faster or slower with the
# speed.
#
# Decision 1412: pulling away at 30 and 45 km/h, the tones are those of the
# lines they draw through time (`measure_motor_sound.py --track`): there the
# inverter's tones rise faster than the speed and jump as it changes its
# pattern, so lining the windows up by speed smeared them (at 45 km/h no
# tone was heard, and at 30 only the fundamental's twelfth, 11 dB under the
# 740 Hz line, the loudest in the recording). A band is taken from the
# tracking only where it hears a tone at least 3 dB louder than the
# speed's lining-up did; elsewhere decision 664's stand. The tracking reads
# the level 1.7 dB higher than the lining-up (the mean over the five
# braking bands both measure, 9 to 68 km/h, whose tones they agree on), so
# its level is written 1.7 dB down; the tones as it read them, which only
# set their mix in the loop. At 30 km/h that is -2.0, which would make the
# loop 2.6 LU louder (-12.8 LUFS) than the loudest loop decision 664 made
# (pulling away at 6 km/h, -15.4 LUFS) with nearly all of it at 740 Hz,
# where a phone's speaker is loud and the ear tires; it is held to that
# loop's loudness, -4.6.
MOTOR_TONES = {
    "power": {
        4: {"level": -5.2, "steady": True, "tones": [[60.0, -23], [64.0, -22], [134.0, -22], [160.0, -18], [166.0, -21], [220.0, -11], [224.0, -11], [256.0, -11], [360.0, -24], [408.0, -23], [796.0, -26], [938.0, -24]]},
        6: {"level": -4.0, "steady": True, "tones": [[142.0, -14], [148.0, -5], [186.0, -13], [218.0, -20]]},
        9: {"level": -9.0, "steady": True, "tones": [[64.0, -22], [114.0, -20], [154.0, -17], [222.0, -20], [252.0, -22], [406.0, -19], [430.0, -25], [506.0, -17], [612.0, -15], [972.0, -25], [1194.0, -24], [1752.0, -26]]},
        14: {"level": -7.1, "steady": True, "tones": [[362.0, -21], [638.0, -23], [690.0, -24], [754.0, -19], [758.0, -20], [818.0, -12], [848.0, -18], [860.0, -15], [866.0, -15], [880.0, -23], [912.0, -18], [1012.0, -23]]},
        20: {"level": -8.2, "tones": [[94.0, -25], [158.0, -11], [218.0, -20], [754.0, -25], [800.0, -15], [882.0, -20], [932.0, -18]]},
        30: {"level": -4.6, "tones": [[240.0, -8], [480.0, -12], [600.0, -12], [740.0, -2]]},
        45: {"level": -6.6, "tones": [[632.0, -6], [972.0, -10]]},
        68: {"level": -12.2, "tones": [[92.0, -13], [690.0, -19]]},
    },
    "brake": {
        4: {"level": -7.7, "steady": True, "tones": [[60.0, -18], [118.0, -16], [126.0, -15], [194.0, -19], [214.0, -20], [276.0, -20], [318.0, -18], [426.0, -24], [1470.0, -23], [1476.0, -23], [1540.0, -17], [1562.0, -18]]},
        6: {"level": -6.6, "steady": True, "tones": [[92.0, -20], [120.0, -18], [148.0, -12], [188.0, -14], [316.0, -20], [692.0, -17], [728.0, -13], [1486.0, -27], [1550.0, -23]]},
        9: {"level": -6.0, "tones": [[76.0, -19], [102.0, -22], [260.0, -8], [310.0, -13], [966.0, -15]]},
        14: {"level": -5.6, "tones": [[160.0, -8], [178.0, -15], [250.0, -13], [794.0, -18]]},
        20: {"level": -6.2, "tones": [[100.0, -18], [190.0, -8], [260.0, -20], [380.0, -13]]},
        30: {"level": -5.4, "tones": [[428.0, -22], [642.0, -20], [692.0, -11], [830.0, -7]]},
        45: {"level": -15.5, "tones": [[62.0, -15]]},
        68: {"level": -9.7, "tones": [[94.0, -11], [372.0, -15], [556.0, -23]]},
    },
}
# 2 s at 48 kHz: whole IMA4 packets; every tone (to 0.5 Hz) runs a whole
# number of cycles in it, so the loop has no seam.
MOTOR_FRAMES = 2 * SR
# Decision 1412: the loops whose tones the tracking measured.
MOTOR_DECISIONS = {("power", 30): "664 and 1412", ("power", 45): "1412"}
# How much louder the motors are made than measured, in dB: the recordings
# are from inside a two-car train with one motor car, and a phone's speaker
# would lose them under the wheels.
MOTOR_LIFT = 6


def motor_files():
    """Each motor loop's file name, mode and speed."""
    return [(f"run-motor-{mode}-{kmh:02d}.caf", mode, kmh) for mode in MOTOR_TONES for kmh in MOTOR_TONES[mode]]


def motor(mode, kmh):
    """A 2-second loop of an electric train's motors at `kmh`: the measured
    tones, each a sine at its level, under a slow swell of about half a
    decibel; its RMS the electric running loop's (decision 343, as the app
    plays it) times the tones' level and `MOTOR_LIFT`, so the app plays both
    at the same volume and the motors sit under the wheels, a little above
    where they are in the recording."""
    entry = MOTOR_TONES[mode][kmh]
    n = MOTOR_FRAMES
    t = np.arange(n) / SR
    phases = np.random.default_rng(664 + kmh).uniform(0, 2 * np.pi, len(entry["tones"]))
    x = np.zeros(n)
    for (hz, level), phase in zip(entry["tones"], phases):
        assert (hz * n / SR).is_integer(), "every tone runs whole cycles in the loop"
        x += np.sqrt(2 * 10 ** (level / 10)) * np.sin(2 * np.pi * hz * t + phase)
    x *= 1 + 0.03 * np.sin(2 * np.pi * t / (n / SR))
    wheels = normalized(running("electric"), 0.5)
    rms = np.sqrt(np.mean(wheels**2)) * 10 ** ((entry["level"] + MOTOR_LIFT) / 20)
    x = x / np.sqrt(np.mean(x**2)) * rms
    assert np.abs(x).max() < 0.95, "the motor loop clips"
    return from_zero(x)


# Decision 346: the weather's rain and the thunder of its storms, made to
# recordings of rain and thunder in Taipei and Tamsui
# (`measure_running_spectrum.py` and `measure_thunder.py`; the recordings,
# their licences and what was measured are in README.md). Band levels as
# RUNNING_SPECTRA's.
WEATHER_SPECTRA = {
    # Rain in Taipei (a park, the railway workshop) and Tamsui, the mean of
    # each.
    "rain": [-14, -11, -11, -4, -3, -6, -3, -3, -3, -2, -3, -2, -2, -1,
             -0, 0, -1, -1, -2, -3, -4, -6, -8, -10, -11, -10, -12],
    # A typhoon's wind and rain in Tamsui.
    "typhoon": [-20, -20, -18, -13, -12, -7, -7, -13, -5, -5, -5, -2, -4, -3,
                -5, -4, -3, -2, 0, -1, -3, -7, -12, -16, -17, -17, -20],
    # Decision 1180: muffled cab roof & windshield rain (strong attenuation >1.5 kHz,
    # energy centered in 250 Hz – 1.5 kHz).
    "cabRain": [-36, -37, -35, -34, -33, -21, -11, -7, -8, -3, -1, -1, 0, -2,
                -3, -2, -5, -9, -16, -24, -30, -39, -48, -61, -75, -81, -87],
}
# How the loudness of each half second wanders (its standard deviation in
# dB, measured from the same recordings), and how slowly: the typhoon's
# gusts last about a second (their loudness half forgotten after one),
# the rain drifts.
WEATHER_SWING = {"rain": (1.8, 0.25), "typhoon": (3.0, 0.4), "cabRain": (1.9, 0.25)}
# Whole IMA4 packets: the rain 8 s, the typhoon 12 s, so its gusts repeat
# less often.
WEATHER_FRAMES = {"rain": 8 * SR, "typhoon": 12 * SR, "cabRain": 8 * SR}
THUNDER = {
    # The clap's first second, above the rain, and its rumble 2-10 s after.
    "first": [-17, -13, -11, -4, -3, -2, 0, -3, -2, -3, -6, -9, -14, -18,
              -22, -24, -33, -28, -34, -28, -29, -34, -40, -52, -57, -57, -59],
    "rumble": [-17, -12, -15, -9, -6, -5, 0, -4, -5, -5, -8, -12, -17, -19,
               -21, -24, -24, -25, -28, -29, -31, -33, -34, -38, -45, -43, -46],
    # How fast the rumble dies away, in dB a second.
    "diesAway": -1.2,
}
THUNDER_FRAMES = 10 * SR


def weather(kind):
    """A loop of rain (or of a typhoon's wind and rain): seeded noise shaped
    to the measured spectrum, its loudness wandering as the recordings'
    does, in a circular envelope so the loop still runs into its start."""
    n = WEATHER_FRAMES[kind]
    x = shaped(WEATHER_SPECTRA[kind], n, 346 + len(kind))
    swing, below = WEATHER_SWING[kind]
    wander = np.fft.rfft(np.random.default_rng(3460 + len(kind)).standard_normal(n))
    freqs = np.fft.rfftfreq(n, 1 / SR)
    wander[(freqs == 0) | (freqs > below)] = 0
    db = np.fft.irfft(wander, n)
    db = db / db.std() * swing
    return from_zero(x * 10 ** (db / 20))


def thunder():
    """A clap of thunder, 10 s: a crack with the spectrum of the measured
    claps' first second, gone in about a second, and under it the rumble's
    spectrum rolling every 1.5 to 2 s (as the Tamsui clap's quarter
    seconds do) and dying away at the measured rate, faded out over its
    last 1.5 s."""
    n = THUNDER_FRAMES
    t = np.arange(n) / SR
    crack = shaped(THUNDER["first"], n, 3461) * np.minimum(t / 0.01, 1) * np.exp(-t / 0.35)
    rng = np.random.default_rng(3462)
    rolls = np.zeros(n)
    at = 0.6
    while at < 10:
        rolls += np.exp(-0.5 * ((t - at) / 0.35) ** 2)
        at += 1.5 + 0.5 * rng.random()
    swell = np.minimum(t / 0.2, 1) * (0.35 + rolls) * 10 ** (THUNDER["diesAway"] * t / 20)
    rumble = shaped(THUNDER["rumble"], n, 3463) * swell
    x = crack + 0.8 * rumble
    fade = np.clip((10 - t) / 1.5, 0, 1)
    return x * (0.5 - 0.5 * np.cos(np.pi * fade))


# Decision 437: the evening garbage truck's tune, the opening of
# Beethoven's 〈給愛麗絲〉 (Für Elise, WoO 59, public domain) as Taiwan's
# trucks play it, note for note as the owner's Taiwan 3D city
# (`tw3d-reference-clean/source/js/garbage-truck.js`) has it: MIDI notes
# and lengths in eighths, `None` a rest. Its eighth is the reference's
# 0.19 s, 9,120 frames, so the 50 eighths are 456,000 frames: whole IMA4
# packets, and the loop plays on without a gap.
GARBAGE_EIGHTH = int(0.19 * SR)
GARBAGE_PHRASE = [
    (76, 1), (75, 1), (76, 1), (75, 1), (76, 1), (71, 1), (74, 1), (72, 1), (69, 2), (None, 1),
    (60, 1), (64, 1), (69, 1), (71, 2), (None, 1),
    (64, 1), (68, 1), (71, 1), (72, 2), (None, 1),
    (64, 1), (76, 1), (75, 1), (76, 1), (75, 1), (76, 1), (71, 1), (74, 1), (72, 1), (69, 2), (None, 1),
    (60, 1), (64, 1), (69, 1), (71, 2), (None, 1),
    (64, 1), (72, 1), (71, 1), (69, 3), (None, 3),
]
# The loudspeaker on the truck's roof: nothing below 400 Hz or much above
# 3.2 kHz (the reference's low-pass), a little louder round 1.6 kHz.
GARBAGE_BAND = (400, 3_200)


def garbage_truck():
    """Decision 437: one turn of the garbage truck's tune as its roof
    loudspeaker plays it. Each note a band-limited square wave (a chip's
    voice) struck at 12 ms, falling to half by its end and let go over
    25 ms; the whole driven a little into soft clipping (an amplifier
    pushed hard) and filtered round the circle to the loudspeaker's band,
    so its end runs into its start."""
    n = GARBAGE_EIGHTH * sum(length for _, length in GARBAGE_PHRASE)
    assert n % 64 == 0
    out = np.zeros(n)
    at = 0
    for m, length in GARBAGE_PHRASE:
        frames = GARBAGE_EIGHTH * length
        if m is not None:
            t = np.arange(frames) / SR
            f = note_hz(m)
            phase = 2 * np.pi * f * t
            tone = np.zeros(frames)
            harmonic = 1
            while harmonic * f < 6_000:
                tone += np.sin(harmonic * phase) / harmonic
                harmonic += 2
            attack = np.clip(t / 0.012, 0, 1)
            decay = 0.5 + 0.5 * np.exp(-t / (frames / SR * 0.6))
            release = np.clip((frames / SR - t) / 0.025, 0, 1)
            out[at : at + frames] += tone * attack * decay * release
        at += frames
    out = np.tanh(2.2 * out / np.abs(out).max()) / np.tanh(2.2)
    spectrum = np.fft.rfft(out)
    freqs = np.fft.rfftfreq(n, 1 / SR)
    low, high = GARBAGE_BAND
    gain = (freqs / low) ** 4 / (1 + (freqs / low) ** 4) / (1 + (freqs / high) ** 4)
    gain *= 1 + 0.6 * np.exp(-((np.log2(np.maximum(freqs, 1) / 1_600)) ** 2) / 0.5)
    return np.fft.irfft(spectrum * gain, n)


# Decision 831: Santa's sleigh's bells as it flies over the 3D map, the
# winter tune's `sleigh` voice (decision 815) shaken to a reindeer's
# gallop: three shakes a stride (the hind feet, the fore feet a little
# louder, a light one after), a stride every half second, eight strides
# to the loop. Each shake is its own (`sleigh_frames` takes its seed from
# the note), and the strides swell and fall a little, so the loop does not
# tick like a clock.
SLEIGH_STRIDE = int(0.5 * SR)
SLEIGH_STRIDES = 8
SLEIGH_SHAKES = [(0.0, 0.8), (0.12, 1.0), (0.27, 0.55)]


def sleigh_bells():
    """Decision 831: the loop of the sleigh's bells, its shakes' rings
    carried round from its end into its start, so it loops without a
    seam."""
    n = SLEIGH_STRIDE * SLEIGH_STRIDES
    assert n % 64 == 0
    out = np.zeros(n)
    for stride in range(SLEIGH_STRIDES):
        swell = 0.85 + 0.15 * np.cos(2 * np.pi * stride / SLEIGH_STRIDES)
        for shake, (at, gain) in enumerate(SLEIGH_SHAKES):
            ring = sleigh_frames(60 + stride * len(SLEIGH_SHAKES) + shake, RING_FRAMES["sleigh"])
            start = stride * SLEIGH_STRIDE + int(at * SR)
            index = (start + np.arange(len(ring))) % n
            np.add.at(out, index, swell * gain * ring)
    return out


def normalized(x, peak):
    return x / np.abs(x).max() * peak


def pcm16(x, channels=2):
    """Decision 1422: the 16-bit interleaved PCM a file is encoded from
    (mono `x` doubled to stereo when `channels` is 2), the bytes
    `pcmSha256` hashes before any encoder touches them."""
    if channels == 2 and x.ndim == 1:
        x = np.repeat(x.reshape(-1, 1), 2, axis=1)
    return (x * 32767).round().clip(-32768, 32767).astype("<i2")


def pcm_sha256(pcm):
    return hashlib.sha256(np.ascontiguousarray(pcm).tobytes()).hexdigest()


def write_wav(path, x):
    pcm = pcm16(x)
    with wave.open(path, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())


def write_caf(path, loop):
    """A loop as an IMA4 CAF, which loops without a gap when it is whole
    packets."""
    assert len(loop) % 64 == 0, "the loop must be whole IMA4 packets"
    with tempfile.TemporaryDirectory() as tmp:
        source = os.path.join(tmp, "loop.wav")
        write_wav(source, loop)
        subprocess.run(
            ["ffmpeg", "-y", "-loglevel", "error", "-i", source, "-c:a", "adpcm_ima_qt",
             "-map_metadata", "-1", "-fflags", "+bitexact", "-flags:a", "+bitexact", path],
            check=True,
        )


def write_alac_caf(path, loop, copyright):
    """Decision 815's later note: music as a lossless (Apple Lossless) CAF,
    16-bit stereo. IMA4's four bits a sample hiss under quiet sampled
    instruments (about 43 dB signal to noise); ALAC has no encoder delay,
    so it loops without a gap as IMA4 does. The file carries `copyright`
    (the tune's, from the arrangement)."""
    with tempfile.TemporaryDirectory() as tmp:
        source = os.path.join(tmp, "loop.wav")
        write_wav(source, loop)
        subprocess.run(
            ["ffmpeg", "-y", "-loglevel", "error", "-i", source, "-c:a", "alac", "-sample_fmt", "s16p",
             "-map_metadata", "-1", "-metadata", f"copyright={copyright}",
             "-fflags", "+bitexact", "-flags:a", "+bitexact", path],
            check=True,
        )


def write_aac(path, x, copyright):
    """Decision 815's later note: a tune played once (it rings out at its
    end, so it never loops and the encoder's delay does not matter) as
    AAC at 192 kb/s, about a tenth of ALAC's size; it carries `copyright`."""
    with tempfile.TemporaryDirectory() as tmp:
        source = os.path.join(tmp, "once.wav")
        write_wav(source, x)
        subprocess.run(
            ["ffmpeg", "-y", "-loglevel", "error", "-i", source, "-c:a", "aac", "-b:a", "192k",
             "-map_metadata", "-1", "-metadata", f"copyright={copyright}",
             "-fflags", "+bitexact", "-flags:a", "+bitexact", path],
            check=True,
        )


# Decision 815's later note: the sampled music's peaks are limited to this
# at MUSIC_LUFS (level_to refuses above 0.9; this leaves room, about -1.4 dBFS).
MUSIC_CEILING = 0.85


def music_files(tune):
    """Decision 815's later note: the files of `tune` played on sampled
    instruments (`sampled_music.py`) from its stem scores, by name: its
    loop, levelled to `MUSIC_LUFS`, and its time played once, at the gain
    its one time through needs for `MUSIC_LUFS` (the ring at its end
    left as it falls)."""
    music = sampled_music.tunes()[tune]
    sheets = [scores.load(os.path.join(HERE, "scores", f"{name}.score.json")) for name in sampled_music.stems(tune)]
    files = {}
    if "loop" in music:
        loop = sampled_music.sampled_loop(tune, sheets, lambda name: clack())
        loop = sampled_music.limit(loop, 10 ** ((MUSIC_LUFS - loudness_lufs(loop)) / 20), MUSIC_CEILING)
        files[music["loop"]] = level_to(loop, MUSIC_LUFS)
    if "once" in music:
        once, n = sampled_music.sampled_once(tune, sheets, lambda name: clack())
        # Decision 853: a departure melody is a station's sound, levelled
        # with the chimes rather than the music.
        lufs, ceiling, most = (DEPARTURE_LUFS, CHIME_PEAK, CHIME_PEAK) if music.get("role") == "departure" else (MUSIC_LUFS, MUSIC_CEILING, 0.9)
        gain = 10 ** ((lufs - loudness_lufs(once[:n])) / 20)
        once = sampled_music.limit(once, gain, ceiling) * gain
        if np.abs(once).max() > most + 1e-9:
            raise SystemExit(f"{music['once']}: peaks at {np.abs(once).max():.2f}")
        files[music["once"]] = once
    return files


# Decision 853: the departure melodies' loudness, 2 LU under the station
# chimes' (-12.5 to -13.5 LUFS): a melody of five seconds sounds louder
# than a chime of two at the same level, and it plays before the arrival
# chime of the next station, not over it.
DEPARTURE_LUFS = -15.0


# Decision 219: how long a struck voice rings when its note is shorter (a
# bell or a pluck sounds on past its written length, as the chimes and the
# music above always played them), cut at the score's end.
RING_FRAMES = {"bell": int(SR * 2.2), "pluck": int(SR * 0.9), "glock": int(SR * 1.6), "sleigh": int(SR * 0.4)}
# The official chimes' peak (§3 of the research note: the station chime's).
CHIME_PEAK = 0.6


def frames_per_tick(score):
    """Whole frames a tick: the synth needs 48,000 × 60 a multiple of
    tempo × 960 (100 bpm: 30 frames)."""
    numerator = SR * 60
    denominator = score["tempo"] * scores.TICKS_PER_BEAT
    if numerator % denominator:
        raise scores.ScoreError(f"{score['title']}: tempo {score['tempo']} is not a whole number of frames a tick")
    return numerator // denominator


def voice(name, pitch, frames):
    if name == "bell":
        return bell_frames(pitch, max(frames, RING_FRAMES["bell"]))
    if name == "pluck":
        return pluck_frames(pitch, max(frames, RING_FRAMES["pluck"]))
    if name == "pad":
        return pad([pitch], frames / SR)
    if name == "glock":
        return glock_frames(pitch, max(frames, RING_FRAMES["glock"]))
    if name == "sleigh":
        return sleigh_frames(pitch, max(frames, RING_FRAMES["sleigh"]))
    return clack()


def fade_tail(x, frames):
    """A linear fade over the last `frames`, as the reference's chime ends
    (`chimeBuffer`'s `tail`)."""
    if frames <= 0:
        return x
    n = len(x)
    tail = np.minimum(1, (n - 1 - np.arange(n)) / frames)
    return x * (tail if x.ndim == 1 else tail[:, None])


def render(score, only=None, frames=None):
    """The score's sound, unnormalized: mono unless a track is panned.

    Velocities are relative to the loudest note (the file is normalized to
    its peak), times the track's gain. `only` keeps those notes (the
    motif); `frames` cuts the sound there instead of at the score's end.
    """
    step = frames_per_tick(score)
    n = frames if frames is not None else score["length"] * step
    loudest = max(note["velocity"] for t in score["tracks"] for note in t["notes"])
    stereo = any(t["pan"] for t in score["tracks"])
    out = np.zeros((n, 2) if stereo else n)
    for track in score["tracks"]:
        for note in track["notes"]:
            if only is not None and not any(note is m for m in only):
                continue
            start = note["start"] * step
            if start >= n:
                continue
            amp = (note["velocity"] / loudest) * (track["gain"] / 100)
            sig = amp * voice(track["voice"], note["pitch"], note["length"] * step)[: n - start]
            if stereo:
                pan = track["pan"] / 100
                out[start : start + len(sig), 0] += sig * (1 - pan) / 2**0.5
                out[start : start + len(sig), 1] += sig * (1 + pan) / 2**0.5
            else:
                out[start : start + len(sig)] += sig
    return out


def chime(score):
    return normalized(fade_tail(render(score), score["fadeOut"] * frames_per_tick(score)), CHIME_PEAK)


def motif(score):
    """The motif file: the first notes alone, 0.8 s, the last 0.12 s faded
    (§6: 600× and faster play it for the watched train)."""
    sound = render(score, only=scores.motif_notes(score), frames=int(SR * scores.MOTIF_SECONDS))
    return normalized(fade_tail(sound, int(SR * scores.MOTIF_FADE_SECONDS)), CHIME_PEAK)


# Decision 815 and its later note: the game's two tunes, the theme (a
# minuet) and the winter tune, played from 1 December to 6 January
# (`MusicTune`), each from its stem scores on the sampled instruments of
# `sampled/arrangements.json`.
# Decision 815's later note: each file a tune makes, and the tune.
MUSIC_FILES = {
    file: tune
    for tune, music in sampled_music.tunes().items()
    for file in (music.get("loop"), music.get("once"))
    if file
}


def k_weighted_power(x):
    """ITU-R BS.1770's K-weighting (its two 48 kHz biquads) applied to a
    loop round the circle, through the filters' exact frequency response:
    a loop has no start, so this is the filters' steady state. Returns the
    weighted signal, frames × channels."""
    z = np.exp(-1j * 2 * np.pi * np.fft.rfftfreq(len(x)))
    shelf = (1.53512485958697 - 2.69169618940638 * z + 1.19839281085285 * z**2) / (1 - 1.69065929318241 * z + 0.73248077421585 * z**2)
    high = (1 - 2 * z + z**2) / (1 - 1.99004745483398 * z + 0.99007225036621 * z**2)
    return np.fft.irfft(np.fft.rfft(x, axis=0) * (shelf * high)[:, None], len(x), axis=0)


def loudness_lufs(x):
    """Integrated loudness (LUFS, ITU-R BS.1770-4) of a stereo loop: 400 ms
    blocks every 100 ms, gated at -70 LUFS and then 10 LU under the
    blocks' loudness. The manifest records it for the music; the winter
    tune is levelled to the theme's."""
    y = k_weighted_power(x)
    block, hop = int(0.4 * SR), int(0.1 * SR)
    power = np.array([np.sum(np.mean(y[i : i + block] ** 2, axis=0)) for i in range(0, len(y) - block + 1, hop)])
    loud = -0.691 + 10 * np.log10(np.maximum(power, 1e-20))
    power = power[loud > -70]
    relative = -0.691 + 10 * np.log10(power.mean()) - 10
    power = power[-0.691 + 10 * np.log10(power) > relative]
    return -0.691 + 10 * np.log10(power.mean())


# The music's loudness: the theme's as decision 79 made it (normalized to a
# peak of 0.7, it measured -15.95 LUFS), kept when the theme was rewritten
# (decision 815's supplement) so the player's music volume means what it
# did; both tunes are levelled to it.
MUSIC_LUFS = -15.95


def level_to(x, lufs):
    """`x` scaled to `lufs`; it must not peak above 0.9."""
    y = x * 10 ** ((lufs - loudness_lufs(x)) / 20)
    if np.abs(y).max() > 0.9:
        raise SystemExit(f"levelled to {lufs:.2f} LUFS the loop peaks at {np.abs(y).max():.2f}")
    return y


# Decision 219: the station chimes, by score: (score, chime file, motif file).
CHIMES = [
    ("chime-local", "station-chime.wav", "chime-local-motif.wav"),
    ("chime-metro", "chime-metro.wav", "chime-metro-motif.wav"),
    ("chime-tourist", "chime-tourist.wav", "chime-tourist-motif.wav"),
]

# Decision 256: the tunes, by score: (score, file). Played whole, at the
# chimes' peak; no motif.
TUNES = [
    ("goal-met", "goal-met.wav"),
    # Decision 315: a real line bought.
    ("line-acquired", "line-acquired.wav"),
    # Decision 566: a model new to the fleet came ashore.
    ("new-train", "new-train.wav"),
    # Decision 1044: a bought line's first train out, its opening.
    ("line-opened", "line-opened.wav"),
]


def sha256(path):
    with open(path, "rb") as file:
        return hashlib.sha256(file.read()).hexdigest()


def relative(path):
    return os.path.relpath(path, ROOT).replace(os.sep, "/")


def read_pcm(path):
    """A file's samples as floats (-1...1), frames × channels: WAV read
    directly, anything else decoded by ffmpeg to 16-bit stereo."""
    if path.endswith(".wav"):
        with wave.open(path, "rb") as w:
            channels = w.getnchannels()
            raw = w.readframes(w.getnframes())
    else:
        channels = 2
        raw = subprocess.run(
            ["ffmpeg", "-loglevel", "error", "-i", path, "-f", "s16le", "-ac", "2", "-"],
            check=True, capture_output=True,
        ).stdout
    return np.frombuffer(raw, dtype="<i2").reshape(-1, channels) / 32768


def dbfs(x):
    return round(20 * np.log10(max(x, 1e-9)), 2)


def measured(path, loops):
    """What the manifest says of a file: peak and RMS (dBFS), its largest
    step between two frames, and its loop seam (the jump from the last
    frame to the first, which a click would show as larger than the
    largest step) or, for a one-shot, its end level."""
    x = read_pcm(path)
    entry = {
        "sha256": sha256(path),
        "frames": len(x),
        "seconds": round(len(x) / SR, 4),
        "peakDbfs": dbfs(np.abs(x).max()),
        "rmsDbfs": dbfs(float(np.sqrt(np.mean(x**2)))),
        "largestStep": round(float(np.abs(np.diff(x, axis=0)).max()), 5),
    }
    if loops:
        entry["loopSeam"] = round(float(np.abs(x[0] - x[-1]).max()), 5)
    else:
        entry["endLevel"] = round(float(np.abs(x[-1]).max()), 5)
    return entry


# The files `main` makes that no score describes, and what makes them.
SYNTH_SOURCES = {
    "rail-joint.wav": "clack()",
    "whoosh.wav": "whoosh()",
    "build-done.wav": "clack() and pluck(), decision 117",
    "coins.wav": "bell(), decision 117",
    "refused.wav": "pluck(), decision 184",
    "warning.wav": "bell(), decision 184",
    "run-electric.caf": "running(\"electric\"), decision 343",
    "run-highspeed.caf": "running(\"highSpeed\"), decision 343",
    "run-diesel.caf": "diesel(\"diesel\"), decision 567",
    "run-diesel-idle.caf": "diesel(\"dieselIdle\"), decision 567",
    "run-diesel-coast.caf": "diesel(\"dieselCoast\"), decision 567",
    **{
        file: f"motor(\"{mode}\", {kmh}){', steady' if MOTOR_TONES[mode][kmh].get('steady') else ''}, decision {MOTOR_DECISIONS.get((mode, kmh), '664')}"
        for file, mode, kmh in motor_files()
    },
    "rain-steady.caf": "weather(\"rain\"), decision 346",
    "rain-typhoon.caf": "weather(\"typhoon\"), decision 346",
    "rain-cab.caf": "weather(\"cabRain\"), decision 1180",
    "run-bridge.caf": "bridge_rumble(), decision 1180",
    "thunder.caf": "thunder(), decision 346",
    "ticket-issued.wav": "ticket(), decision 373",
    "notch-click.wav": "notch_click(), decision 1180",
    "air-brake.wav": "air_brake(), decision 1180",
    "brake-release.wav": "brake_release(), decision 1180",
    "passing-wind.wav": "passing_wind(), decision 1180",
    "door-lock.wav": "door_lock(), decision 1180",
    **{f"horn-{kind}.wav": f"horn(\"{kind}\"), decision 403" for kind in HORNS},
    "garbage-truck.caf": "garbage_truck(), decision 437",
    "sleigh-bells.caf": "sleigh_bells(), decision 831",
}

CROWD_MURMUR_SRC = os.path.expanduser("~/SwiftRailMac/library/train/audio/rail_a/crowd-murmur.wav")
CROWD_MURMUR_FRAMES = int(15.5 * SR)  # 744,000 frames: whole 64-frame IMA4 packets


def convert_crowd_murmur(src, dst):
    """Decision 1180: convert the author's self-authored crowd murmur WAV to a
    48 kHz seamless IMA4 loop (15.5 s = 744,000 frames) with equal-power loop
    crossfade, rounded zero-crossing start, and normalized peak 0.40."""
    with wave.open(src, "rb") as w:
        assert w.getnchannels() == 1 and w.getsampwidth() == 2
        src_sr = w.getframerate()
        raw = w.readframes(w.getnframes())
    pcm = np.frombuffer(raw, dtype="<i2").astype(np.float64) / 32768.0
    target_n = int(round(len(pcm) * SR / src_sr))
    spec = np.fft.rfft(pcm)
    up_spec = np.zeros(target_n // 2 + 1, dtype=np.complex128)
    copy_bins = min(len(spec), len(up_spec))
    up_spec[:copy_bins] = spec[:copy_bins] * (target_n / len(pcm))
    up = np.fft.irfft(up_spec, n=target_n)
    assert len(up) > CROWD_MURMUR_FRAMES
    overlap = len(up) - CROWD_MURMUR_FRAMES
    loop = up[:CROWD_MURMUR_FRAMES].copy()
    fade = 0.5 - 0.5 * np.cos(np.pi * np.arange(overlap) / overlap)
    loop[:overlap] = loop[:overlap] * np.sqrt(fade) + up[CROWD_MURMUR_FRAMES:] * np.sqrt(1.0 - fade)
    write_caf(dst, normalized(from_zero(loop), 0.40))


AUTHORED_FILES = {
    "crowd-murmur.caf": {
        "kind": "ambience",
        "authored": "convert_crowd_murmur(crowd-murmur.wav), decision 1180",
        "sourceSha256": "71005387c2496bfd66d251e074628fa0be5d0569d89d2e7ba108237f02cae107",
    },
}


def write_train_sim_pack(out_dir):
    """Decision 1180: synthesize the 6 cab/track cues and convert the author's
    station crowd murmur loop into `out_dir`."""
    os.makedirs(out_dir, exist_ok=True)
    write_caf(os.path.join(out_dir, "rain-cab.caf"), normalized(weather("cabRain"), 0.5))
    write_caf(os.path.join(out_dir, "run-bridge.caf"), normalized(bridge_rumble(), 0.5))
    committed_crowd = os.path.join(ROOT, "RailwayGameApp", "Resources", "Audio", "crowd-murmur.caf")
    dst_crowd = os.path.join(out_dir, "crowd-murmur.caf")
    expected_sha = AUTHORED_FILES["crowd-murmur.caf"]["sourceSha256"]
    if os.path.exists(CROWD_MURMUR_SRC):
        convert_crowd_murmur(CROWD_MURMUR_SRC, dst_crowd)
    elif os.path.exists(committed_crowd) and os.path.abspath(dst_crowd) != os.path.abspath(committed_crowd):
        shutil.copyfile(committed_crowd, dst_crowd)
    elif not os.path.exists(dst_crowd):
        raise SystemExit(f"missing {CROWD_MURMUR_SRC} and committed {committed_crowd}")
    if sha256(dst_crowd) != expected_sha:
        raise SystemExit(f"crowd-murmur.caf sha256 {sha256(dst_crowd)} != expected {expected_sha}")
    write_wav(os.path.join(out_dir, "notch-click.wav"), normalized(notch_click(), 0.55))
    write_wav(os.path.join(out_dir, "air-brake.wav"), normalized(air_brake(), 0.45))
    write_wav(os.path.join(out_dir, "brake-release.wav"), normalized(brake_release(), 0.48))
    write_wav(os.path.join(out_dir, "passing-wind.wav"), normalized(passing_wind(), 0.60))
    write_wav(os.path.join(out_dir, "door-lock.wav"), normalized(door_lock(), 0.55))


# Decision 1422: the files the script does not make (layer H): decision
# 1243's author-owned files and decision 1088's three mood tunes still in
# Apple's AAC, each with its SHA-256, provenance and manifest entry.
PLACED_JSON = os.path.join(HERE, "placed.json")
AUDIO_DIR = os.path.join(ROOT, "RailwayGameApp", "Resources", "Audio")
PROVENANCE_FIELDS = ("made", "by", "date", "sourceSha256", "license")
LAYERS = ("S", "P", "H")


def load_placed(path=PLACED_JSON):
    """Decision 1422: layer H, the files the script does not make, by name."""
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
    placed = {}
    for record in data["files"]:
        if record["file"] in placed:
            raise SystemExit(f"{path}: {record['file']} is listed twice")
        placed[record["file"]] = record
    return placed


def synth_names():
    """Layer S: the files `make_synth` makes, the same bytes on every
    machine."""
    names = set(SYNTH_SOURCES) | set(AUTHORED_FILES)
    for _, full, short in CHIMES:
        names |= {full, short}
    return names | {file for _, file in TUNES}


def sampled_names(placed):
    """Layer P: the files `make_sampled` makes (the sampled music and the
    melody piano) that are not in `placed`."""
    names = set(MUSIC_FILES) | {melody_samples.file_name(root) for root in melody_samples.ROOTS}
    return names - set(placed)


def make_sampled(out_dir, placed, pcm=None):
    """Layer P into `out_dir`: the music on sampled instruments and the
    melody piano's notes, but none of `placed`. When `pcm` is a dict, each
    file's `pcmSha256` (its 16-bit PCM before the encoder) goes into it."""
    os.makedirs(out_dir, exist_ok=True)
    # Decision 815: the tunes from their stems, equally loud; its later
    # note: the loops lossless, the tunes played once as AAC.
    for tune, music in sampled_music.tunes().items():
        if all(file in placed for file in (music.get("loop"), music.get("once")) if file):
            continue
        for file, x in music_files(tune).items():
            if file in placed:
                continue
            if pcm is not None:
                pcm[file] = pcm_sha256(pcm16(x))
            (write_alac_caf if file.endswith(".caf") else write_aac)(os.path.join(out_dir, file), x, music["copyright"])
    # Decision 883: the piano's notes for the player's melodies.
    for root, x in melody_samples.notes().items():
        file = melody_samples.file_name(root)
        if file in placed:
            continue
        if pcm is not None:
            pcm[file] = pcm_sha256(pcm16(x, channels=1))
        melody_samples.write(os.path.join(out_dir, file), x)


def make_synth(out_dir):
    """Layer S into `out_dir`: everything made from sine waves, seeded
    noise and the chime scores."""
    os.makedirs(out_dir, exist_ok=True)
    # Decision 343: the running loops.
    write_caf(os.path.join(out_dir, "run-electric.caf"), normalized(running("electric"), 0.5))
    write_caf(os.path.join(out_dir, "run-highspeed.caf"), normalized(running("highSpeed"), 0.5))
    # Decision 567: the diesel railcar's three.
    write_caf(os.path.join(out_dir, "run-diesel.caf"), normalized(diesel("diesel"), 0.5))
    write_caf(os.path.join(out_dir, "run-diesel-idle.caf"), normalized(diesel("dieselIdle"), 0.5))
    write_caf(os.path.join(out_dir, "run-diesel-coast.caf"), normalized(diesel("dieselCoast"), 0.5))
    # Decision 664: an electric train's motors, pulling away and braking.
    for file, mode, kmh in motor_files():
        write_caf(os.path.join(out_dir, file), motor(mode, kmh))
    # Decision 346: the weather's loops and its thunder.
    write_caf(os.path.join(out_dir, "rain-steady.caf"), normalized(weather("rain"), 0.5))
    write_caf(os.path.join(out_dir, "rain-typhoon.caf"), normalized(weather("typhoon"), 0.5))
    write_caf(os.path.join(out_dir, "thunder.caf"), normalized(thunder(), 0.7))
    # Decision 1180: bridge, cab rain, cab cues, and converted station murmur.
    write_train_sim_pack(out_dir)
    # Decision 437: the evening garbage truck's tune.
    write_caf(os.path.join(out_dir, "garbage-truck.caf"), normalized(garbage_truck(), 0.5))
    # Decision 831: Santa's sleigh's bells.
    write_caf(os.path.join(out_dir, "sleigh-bells.caf"), normalized(sleigh_bells(), 0.8))

    # Decision 219: the station chimes from their scores. The local one is
    # decision 79's station chime, a bell on C6 and, 0.25 s later, a softer
    # one on G6, byte for byte as before.
    for name, full, short in CHIMES:
        sheet = scores.load(os.path.join(HERE, "scores", f"{name}.score.json"))
        write_wav(os.path.join(out_dir, full), chime(sheet))
        write_wav(os.path.join(out_dir, short), motif(sheet))
    for name, file in TUNES:
        write_wav(os.path.join(out_dir, file), chime(scores.load(os.path.join(HERE, "scores", f"{name}.score.json"))))
    write_wav(os.path.join(out_dir, "whoosh.wav"), normalized(whoosh(1.0), 0.6))
    joint = np.zeros(int(0.35 * SR))
    a = clack()
    joint[: len(a)] += a
    joint[int(0.13 * SR) : int(0.13 * SR) + len(a)] += 0.8 * a
    write_wav(os.path.join(out_dir, "rail-joint.wav"), normalized(joint, 0.6))

    # Decision 117: something put up, a soft thud under a rising pluck
    # (G, then C an octave up), and money in, two bright bells a fifth apart.
    done = np.zeros(int(0.8 * SR))
    thud = clack()
    done[: len(thud)] += 0.7 * thud
    rise = pluck(79, 0.5)
    done[int(0.04 * SR) : int(0.04 * SR) + len(rise)] += 0.8 * rise
    top = pluck(84, 0.6)
    done[int(0.12 * SR) : int(0.12 * SR) + len(top)] += top
    write_wav(os.path.join(out_dir, "build-done.wav"), normalized(done, 0.6))
    coins = np.zeros(int(0.9 * SR))
    for i, (m, at) in enumerate([(96, 0.0), (103, 0.09)]):
        ding = bell(m, 0.8)
        start = int(at * SR)
        coins[start : start + len(ding)] += (1.0 - 0.25 * i) * ding[: len(coins) - start]
    write_wav(os.path.join(out_dir, "coins.wav"), normalized(coins, 0.5))

    # Decision 184: something refused, two soft low plucks falling a minor
    # third (E, then C#); and a warning, two short bells a tone apart
    # (A, then B), quieter than the station chime.
    refused = np.zeros(int(0.55 * SR))
    for m, at, gain in [(52, 0.0, 1.0), (49, 0.14, 0.9)]:
        tone = pluck(m, 0.4)
        start = int(at * SR)
        refused[start : start + len(tone)] += gain * tone
    write_wav(os.path.join(out_dir, "refused.wav"), normalized(refused, 0.5))
    warning = np.zeros(int(0.9 * SR))
    for m, at in [(81, 0.0), (83, 0.16)]:
        ding = bell(m, 0.7)
        start = int(at * SR)
        warning[start : start + len(ding)] += ding[: len(warning) - start]
    write_wav(os.path.join(out_dir, "warning.wav"), normalized(warning, 0.45))

    # Decision 373: a day pass on sale, a ticket printed, cut and dropped.
    write_wav(os.path.join(out_dir, "ticket-issued.wav"), normalized(ticket(), 0.5))

    # Decision 403 (續二): the followed train's horn, one for each kind.
    # Levelled by RMS, not peak: an air horn's in-phase harmonics peak
    # some 7 dB higher than an electronic horn's square at the same
    # loudness.
    for kind in HORNS:
        x = horn(kind)
        x = x * HORN_RMS / np.sqrt(np.mean(x**2))
        if np.abs(x).max() > 0.95:
            raise SystemExit(f"horn {kind} would clip")
        write_wav(os.path.join(out_dir, f"horn-{kind}.wav"), x)


def place_registered(out_dir, placed, source_dir=AUDIO_DIR):
    """Layer H into `out_dir`: each placed file copied from `source_dir`
    (or left where it is), only when its SHA-256 is placed.json's."""
    os.makedirs(out_dir, exist_ok=True)
    for file, record in sorted(placed.items()):
        dst = os.path.join(out_dir, file)
        src = os.path.join(source_dir, file)
        if not os.path.exists(dst) and os.path.exists(src):
            shutil.copyfile(src, dst)
        if not os.path.exists(dst):
            raise SystemExit(f"{file}: in placed.json but in neither {out_dir} nor {source_dir}")
        if sha256(dst) != record["sha256"]:
            raise SystemExit(f"{file}: SHA-256 {sha256(dst)}, placed.json registers {record['sha256']}")


def main(out_dir, placed=None):
    """Everything into `out_dir`: layers P and S made, layer H placed."""
    placed = load_placed() if placed is None else placed
    make_sampled(out_dir, placed)
    make_synth(out_dir)
    place_registered(out_dir, placed)


def sources():
    """The manifest's source keys of every file the script makes, by name."""
    by_file = {}
    for name, full, short in CHIMES:
        path = os.path.join(HERE, "scores", f"{name}.score.json")
        source = {"score": relative(path), "scoreSha256": sha256(path)}
        mml = scores.load(path).get("source", "")
        if mml.startswith("tools/audio/mml/"):
            source["mml"] = mml
            source["mmlSha256"] = sha256(os.path.join(ROOT, mml))
        by_file[full] = dict(source, kind="chime")
        by_file[short] = dict(source, kind="motif")
    for name, file in TUNES:
        path = os.path.join(HERE, "scores", f"{name}.score.json")
        by_file[file] = {"score": relative(path), "scoreSha256": sha256(path), "kind": "tune"}
    # Decision 815: the tunes, from their stems; its later note: played on
    # the sampled instruments of the arrangement, from the pinned bank.
    bank = sampled_music.arrangements()["bank"]
    # THEME-PLAIN item 1: the piano, the strings and the harp come from the
    # chamber bank, built from recordings in front of it.
    chamber = chamber_bank.spec()
    for file, tune in MUSIC_FILES.items():
        stems = []
        for name in sampled_music.stems(tune):
            path = os.path.join(HERE, "scores", f"{name}.score.json")
            stem = {"score": relative(path), "scoreSha256": sha256(path)}
            mml = scores.load(path).get("source", "")
            if mml.startswith("tools/audio/mml/"):
                stem["mml"] = mml
                stem["mmlSha256"] = sha256(os.path.join(ROOT, mml))
            stems.append(stem)
        by_file[file] = {
            "stems": stems,
            "arrangement": relative(sampled_music.ARRANGEMENTS),
            "arrangementSha256": sha256(sampled_music.ARRANGEMENTS),
            "bank": {"name": bank["name"], "commit": bank["commit"], "sha256": bank["sha256"]},
            "chamberBank": {"name": chamber["name"], "spec": relative(chamber_bank.SPEC), "specSha256": sha256(chamber_bank.SPEC), "sha256": chamber["sha256"]},
            "kind": "departure" if sampled_music.tunes()[tune].get("role") == "departure" else "music",
            "tune": tune,
            "copyright": sampled_music.tunes()[tune]["copyright"],
        }
    # Decision 883: the piano's notes the player's melodies are made of.
    for root in melody_samples.ROOTS:
        by_file[melody_samples.file_name(root)] = {
            "kind": "sample",
            "made": "melody_samples.py, decision 883",
            "pitch": root,
            "rate": melody_samples.RATE,
            "chamberBank": {"name": chamber["name"], "spec": relative(chamber_bank.SPEC), "specSha256": sha256(chamber_bank.SPEC), "sha256": chamber["sha256"]},
        }
    for file, meta in AUTHORED_FILES.items():
        by_file[file] = dict(meta)
    for file in SYNTH_SOURCES:
        if file not in by_file:
            by_file[file] = {
                "kind": (
                    "running" if file.startswith("run-")
                    else "weather" if file.startswith(("rain-", "thunder"))
                    else "street" if file.startswith(("garbage-truck", "sleigh-bells"))
                    else "music" if file.endswith(".caf")
                    else "sound"
                ),
                "synth": f"make_game_audio.py {SYNTH_SOURCES[file]}",
            }
    return by_file


def manifest_entry(out_dir, file, by_file, placed):
    """`file`'s manifest entry: a placed file's from placed.json, copied
    key for key once its SHA-256 matches; any other measured in `out_dir`."""
    path = os.path.join(out_dir, file)
    if file in placed:
        record = placed[file]
        if sha256(path) != record["sha256"]:
            raise SystemExit(f"{file}: SHA-256 {sha256(path)}, placed.json registers {record['sha256']}")
        return copy.deepcopy(record["entry"])
    if file not in by_file:
        raise SystemExit(f"{file}: neither made by the script nor in placed.json")
    entry = {"file": file}
    entry.update(by_file[file])
    # The thunder is a CAF too (IMA4 keeps it small), but plays once.
    loops = file.endswith(".caf") and not file.startswith("thunder")
    entry.update(measured(path, loops=loops))
    if entry["kind"] == "sample":
        entry["seconds"] = round(entry["frames"] / melody_samples.RATE, 4)
    if entry["kind"] in ("music", "departure"):
        # Decision 815: the music's loudness, so its tunes stay level.
        entry["loudnessLufs"] = round(float(loudness_lufs(read_pcm(path))), 2)
    return entry


def manifest_header():
    return {
        "about": "Made by tools/audio/make_game_audio.py (decision 219); never edit by hand.",
        "mmlCore": {
            "path": relative(MML_CORE),
            "repository": "a91453/mml-tools",
            "commit": MML_CORE_COMMIT,
            "sha256": sha256(MML_CORE),
            "license": "MIT, Copyright (c) 2026 a91453 (mml-core/LICENSE)",
        },
    }


def check_chime_spread(entries):
    rms = [f["rmsDbfs"] for f in entries if f["kind"] == "chime"]
    if rms and max(rms) - min(rms) > 3:
        raise SystemExit(f"the chimes' RMS spread {max(rms) - min(rms):.2f} dB, more than §3's 3 dB")


def manifest(out_dir, placed=None):
    """The manifest of everything in `out_dir`, as text."""
    placed = load_placed() if placed is None else placed
    by_file = sources()
    files = [manifest_entry(out_dir, file, by_file, placed) for file in sorted(os.listdir(out_dir))]
    check_chime_spread(files)
    data = dict(manifest_header(), files=files)
    return json.dumps(data, indent=2, ensure_ascii=False) + "\n"


def entry_text(entry):
    """An entry as the manifest writes it, key order included."""
    return json.dumps(entry, indent=2, ensure_ascii=False)


def source_part(entry):
    """An entry's keys before its first measured one (what made it)."""
    keys = list(entry)
    cut = keys.index("sha256") if "sha256" in keys else len(keys)
    return [(k, entry[k]) for k in keys[:cut]]


def sampler_unavailable():
    """Why layer P cannot be rendered here, or None when it can."""
    if not shutil.which("node"):
        return "node is not on the PATH"
    if not os.path.isdir(os.path.join(sampled_music.SAMPLED, "node_modules")) and not shutil.which("npm"):
        return "npm is not on the PATH and sampled/node_modules is not installed"
    if not shutil.which("ffmpeg"):
        return "ffmpeg is not on the PATH"
    try:
        sampled_music.bank_paths()
    except (SystemExit, OSError) as error:
        return f"the sound banks could not be had ({error})"
    return None


def committed_pcm_sha256(path, entry):
    """The SHA-256 of a committed file's 16-bit PCM: read back from a WAV
    or a lossless CAF; an AAC's only from `pcmSha256` in its entry (None
    when the manifest has none: lossy, its PCM cannot be read back)."""
    if path.endswith(".wav"):
        with wave.open(path, "rb") as w:
            return hashlib.sha256(w.readframes(w.getnframes())).hexdigest()
    if path.endswith(".caf"):
        raw = subprocess.run(
            ["ffmpeg", "-loglevel", "error", "-i", path, "-f", "s16le", "-"],
            check=True, capture_output=True,
        ).stdout
        return hashlib.sha256(raw).hexdigest()
    return (entry or {}).get("pcmSha256")


def apple_encoded(path):
    """Whether `path` carries Apple's AAC encoder tag (iTunSMPB)."""
    if not os.path.exists(path):
        return False
    with open(path, "rb") as file:
        return b"iTunSMPB" in file.read()


def check(out_dir, layers=LAYERS, strict=False, release=False, placed_path=PLACED_JSON):
    """Decision 1422: checks `out_dir` and manifest.json layer by layer and
    returns the exit status (0: passed).

    S, synthesized: made again, every byte and manifest entry the same.
    P, sampled: rendered again (needs Node and the sound banks), its PCM
      the same (`--strict`: its bytes and entries too); skipped, and said
      so, when it cannot be rendered here or a file has no PCM to compare.
    H, placed: each file's SHA-256 and manifest entry placed.json's.
    And always: the committed files are exactly S, P and H, which overlap
    nowhere, and manifest.json lists exactly them. `--release` also fails
    on a placed file with provenance missing and on a P file that carries
    Apple's encoder tag (iTunSMPB)."""
    placed = load_placed(placed_path)
    problems = []
    with open(MANIFEST, encoding="utf-8") as f:
        committed_text = f.read()
    committed = json.loads(committed_text)
    entries = {entry["file"]: entry for entry in committed["files"]}
    names = {"S": synth_names(), "P": sampled_names(placed), "H": set(placed)}

    # Every file in exactly one layer, and nothing else.
    for a, b in (("S", "P"), ("S", "H"), ("P", "H")):
        both = names[a] & names[b]
        if both:
            problems.append(f"layers {a} and {b} both claim {sorted(both)}")
    expected = names["S"] | names["P"] | names["H"]
    on_disk = set(os.listdir(out_dir))
    if expected - on_disk:
        problems.append(f"missing from {out_dir}: {sorted(expected - on_disk)}")
    if on_disk - expected:
        problems.append(f"in {out_dir} but in no layer (not made by the script, not in placed.json): {sorted(on_disk - expected)}")
    listed = [entry["file"] for entry in committed["files"]]
    if listed != sorted(expected):
        problems.append(
            "manifest.json does not list exactly the layers' files in order: "
            f"unlisted {sorted(expected - set(listed))}, not in a layer {sorted(set(listed) - expected)}"
        )
    header = manifest_header()
    if list(committed) != [*header, "files"] or any(committed[key] != value for key, value in header.items()):
        problems.append("manifest.json's header is not what the script writes")
    print(
        f"files: {len(on_disk)} committed, {len(expected)} in the layers "
        f"(S {len(names['S'])} + P {len(names['P'])} + H {len(names['H'])})"
    )

    with tempfile.TemporaryDirectory() as tmp:
        by_file = sources()
        if "S" in layers:
            make_synth(tmp)
            made = set(os.listdir(tmp))
            if made != names["S"]:
                problems.append(f"S: made {sorted(made ^ names['S'])} differently from the layer's list")
            same_bytes = same_entries = 0
            made_entries = []
            for file in sorted(names["S"] & made):
                path = os.path.join(out_dir, file)
                if not os.path.exists(path):
                    continue
                if sha256(path) == sha256(os.path.join(tmp, file)):
                    same_bytes += 1
                else:
                    problems.append(f"S: {file} is not what the script makes")
                entry = manifest_entry(tmp, file, by_file, placed)
                made_entries.append(entry)
                if file in entries and entry_text(entry) == entry_text(entries[file]):
                    same_entries += 1
                else:
                    problems.append(f"S: manifest.json's entry for {file} is not what the script makes")
            try:
                check_chime_spread(made_entries)
            except SystemExit as error:
                problems.append(f"S: {error}")
            print(f"S (synthesized): {same_bytes}/{len(names['S'])} made again byte for byte, {same_entries}/{len(names['S'])} manifest entries the same")
        else:
            print("S (synthesized): not checked (not in --layers)")

        if "P" in layers:
            reason = sampler_unavailable()
            if reason:
                print(f"P (sampled): SKIPPED all {len(names['P'])}: {reason}")
                if strict:
                    problems.append(f"P: --strict needs the sampled layer, but {reason}")
            else:
                pcm = {}
                make_sampled(tmp, placed, pcm)
                same_pcm, unread, same_sources, same_bytes = 0, [], 0, 0
                for file in sorted(names["P"]):
                    path = os.path.join(out_dir, file)
                    if not os.path.exists(path):
                        continue
                    have = committed_pcm_sha256(path, entries.get(file))
                    if have is None:
                        unread.append(file)
                    elif have == pcm[file]:
                        same_pcm += 1
                    else:
                        problems.append(f"P: {file}'s PCM is not what the script renders")
                    if entries.get(file) and source_part(dict({"file": file}, **by_file[file])) == source_part(entries[file]):
                        same_sources += 1
                    else:
                        problems.append(f"P: manifest.json's source keys for {file} are not what the script writes")
                    if strict:
                        if sha256(path) == sha256(os.path.join(tmp, file)):
                            same_bytes += 1
                        else:
                            problems.append(f"P: {file} is not byte for byte what the script makes (--strict)")
                        if entry_text(manifest_entry(tmp, file, by_file, placed)) != entry_text(entries.get(file)):
                            problems.append(f"P: manifest.json's entry for {file} is not what the script makes (--strict)")
                print(f"P (sampled): {same_pcm}/{len(names['P'])} PCM the same, {same_sources}/{len(names['P'])} source keys the same")
                if unread:
                    print(f"P (sampled): SKIPPED the PCM of {len(unread)}: manifest.json has no pcmSha256 for them and AAC's PCM cannot be read back: {', '.join(unread)}")
                if strict:
                    print(f"P (sampled, --strict): {same_bytes}/{len(names['P'])} byte for byte")
        else:
            print("P (sampled): not checked (not in --layers)")

        if strict and set(layers) == set(LAYERS) and not problems:
            place_registered(tmp, placed, out_dir)
            if manifest(tmp, placed) != committed_text:
                problems.append("manifest.json is not what the script makes (--strict)")
            else:
                print("manifest.json: the whole text is what the script makes (--strict)")

    incomplete = {
        file: [key for key in PROVENANCE_FIELDS if not str(record.get("provenance", {}).get(key, "")).strip()]
        for file, record in sorted(placed.items())
    }
    incomplete = {file: blank for file, blank in incomplete.items() if blank}
    if "H" in layers:
        same_sha = same_entries = 0
        for file in sorted(names["H"]):
            record = placed[file]
            absent = [key for key in ("decision", "sha256", "provenance", "entry") if key not in record]
            if absent:
                problems.append(f"H: placed.json's {file} has no {', '.join(absent)}")
                continue
            path = os.path.join(out_dir, file)
            if os.path.exists(path):
                actual = sha256(path)
                if actual == record["sha256"]:
                    same_sha += 1
                else:
                    problems.append(f"H: {file} has SHA-256 {actual}, placed.json registers {record['sha256']}")
            entry = record["entry"]
            if entry.get("file") != file or entry.get("sha256") != record["sha256"]:
                problems.append(f"H: placed.json's entry for {file} names another file or SHA-256")
            elif file in entries and entry_text(entry) == entry_text(entries[file]):
                same_entries += 1
            else:
                problems.append(f"H: manifest.json's entry for {file} is not placed.json's")
        print(f"H (placed): {same_sha}/{len(names['H'])} SHA-256 as placed.json registers, {same_entries}/{len(names['H'])} manifest entries the same")
    else:
        print("H (placed): not checked (not in --layers)")

    if incomplete:
        lines = [f"  {file}: {', '.join(blank)}" for file, blank in incomplete.items()]
        if release:
            problems.append(f"--release: provenance missing for {len(incomplete)} placed files:\n" + "\n".join(lines))
        elif "H" in layers:
            print(f"warning: provenance missing for {len(incomplete)} placed files (--release fails on them):", file=sys.stderr)
            print("\n".join(lines), file=sys.stderr)
    if release:
        tagged = [file for file in sorted(names["P"]) if apple_encoded(os.path.join(out_dir, file))]
        if tagged:
            problems.append(f"--release: P files encoded by Apple's encoder (iTunSMPB): {tagged}")

    if "S" in layers or "P" in layers:
        if shutil.which("node"):
            if subprocess.run(["node", os.path.join(HERE, "mml_to_score.mjs"), "--check"]).returncode:
                problems.append("a score differs from its MML")
        else:
            print("node is not on the PATH: the scores were not compared with their MML")
    for problem in problems:
        print(problem, file=sys.stderr)
    if problems:
        print(f"FAILED: {len(problems)} problems", file=sys.stderr)
        return 1
    print(f"passed: layers {','.join(layer for layer in LAYERS if layer in layers)}" + (" (--strict)" if strict else "") + (" (--release)" if release else ""))
    return 0


def write_pack_1180(out_dir):
    write_train_sim_pack(out_dir)
    pack_files = {
        "air-brake.wav",
        "brake-release.wav",
        "crowd-murmur.caf",
        "door-lock.wav",
        "notch-click.wav",
        "passing-wind.wav",
        "rain-cab.caf",
        "run-bridge.caf",
    }
    with open(MANIFEST, encoding="utf-8") as f:
        existing = json.load(f)
    by_name = {entry["file"]: entry for entry in existing["files"] if entry["file"] not in pack_files}
    for file in sorted(pack_files):
        entry = {"file": file}
        if file in AUTHORED_FILES:
            entry.update(AUTHORED_FILES[file])
        else:
            entry["kind"] = (
                "running" if file.startswith("run-")
                else "weather" if file.startswith(("rain-", "thunder"))
                else "sound"
            )
            entry["synth"] = f"make_game_audio.py {SYNTH_SOURCES[file]}"
        loops = file.endswith(".caf")
        entry.update(measured(os.path.join(out_dir, file), loops=loops))
        by_name[file] = entry
    existing["files"] = [by_name[name] for name in sorted(by_name)]
    with open(MANIFEST, "w", encoding="utf-8") as f:
        f.write(json.dumps(existing, indent=2, ensure_ascii=False) + "\n")


def cli(argv):
    # Each layer's line printed as it is reached, before node's own output.
    sys.stdout.reconfigure(line_buffering=True)
    parser = argparse.ArgumentParser(
        description="Make the game's audio into OUT_DIR, or check it (decision 1422's layers).",
        epilog=__doc__,
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    parser.add_argument("out_dir", metavar="OUT_DIR")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--check", action="store_true", help="check OUT_DIR and manifest.json instead of writing")
    mode.add_argument("--pack-1180", action="store_true", help="decision 1180's pack only")
    parser.add_argument("--layers", default=",".join(LAYERS), help="with --check: a comma list of S, P, H (default all)")
    parser.add_argument("--strict", action="store_true", help="with --check: P compared byte for byte, and the whole manifest")
    parser.add_argument("--release", action="store_true", help="with --check: every provenance field filled, no iTunSMPB in P")
    parser.add_argument("--placed", default=PLACED_JSON, help="the layer-H registry (default tools/audio/placed.json)")
    args = parser.parse_args(argv)
    layers = [layer.strip().upper() for layer in args.layers.split(",") if layer.strip()]
    if not layers or any(layer not in LAYERS for layer in layers):
        parser.error(f"--layers takes a comma list of {', '.join(LAYERS)}, not {args.layers!r}")
    if not args.check and (args.strict or args.release or args.layers != ",".join(LAYERS)):
        parser.error("--layers, --strict and --release go with --check")
    if args.check:
        return check(args.out_dir, layers, args.strict, args.release, args.placed)
    if args.pack_1180:
        write_pack_1180(args.out_dir)
        return 0
    placed = load_placed(args.placed)
    main(args.out_dir, placed)
    text = manifest(args.out_dir, placed)
    with open(MANIFEST, "w", encoding="utf-8") as f:
        f.write(text)
    return 0


if __name__ == "__main__":
    sys.exit(cli(sys.argv[1:]))
