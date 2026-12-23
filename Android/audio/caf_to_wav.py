#!/usr/bin/env python3
"""Decision 1868: the game's music as Android plays it.

    python3 -I Android/audio/caf_to_wav.py MUSIC.caf OUT.wav
    python3 -I Android/audio/caf_to_wav.py --selftest

The iOS app's looping music (`RailwayGameApp/Resources/Audio/music-loop.caf`)
is Apple Lossless in a Core Audio file, which Android promises to play neither
of. The Gradle build runs this (`gameMusic` in app/build.gradle.kts) and gets
the same samples as a plain 16-bit WAV, so the repository holds no second copy.
Python's own library only: the machines that build the app need no ffmpeg.

It reads what tools/audio/make_game_audio.py writes (ALAC, 16-bit, stereo) and
stops with an error on anything else, on a packet that does not end where its
size says, and on a length other than the file's own.

Written from the format (Apple's ALACMagicCookieDescription and CAF
specification); checked sample for sample against ffmpeg's decoder.
"""
import base64
import hashlib
import multiprocessing
import os
import struct
import sys


class Refused(Exception):
    pass


def chunks(data):
    """A Core Audio file's chunks by their four letters."""
    if data[:8] != b'caff\x00\x01\x00\x00':
        raise Refused('not a Core Audio file')
    found, at = {}, 8
    while at < len(data):
        if at + 12 > len(data):
            raise Refused('a chunk is cut off')
        name, size = struct.unpack_from('>4sq', data, at)
        at += 12
        if size == -1 and name == b'data':
            size = len(data) - at
        if size < 0 or at + size > len(data):
            raise Refused(f'chunk {name!r} is cut off')
        found[name] = data[at:at + size]
        at += size
    return found


def packet_sizes(table, count):
    sizes, size, at = [], 0, 24
    while len(sizes) < count:
        if at >= len(table):
            raise Refused('the packet table is cut off')
        byte = table[at]
        at += 1
        size = size << 7 | byte & 0x7F
        if not byte & 0x80:
            sizes.append(size)
            size = 0
    return sizes


class Bits:
    """A packet's bits, the highest of each byte first."""

    def __init__(self, data):
        self.data = data + bytes(8)
        self.end = 8 * len(data)
        self.at = 0

    def take(self, count):
        at = self.at
        self.at = at + count
        word = int.from_bytes(self.data[at >> 3:(at >> 3) + 8], 'big')
        return word >> 64 - (at & 7) - count & (1 << count) - 1

    def signed(self, count):
        value = self.take(count)
        return value - (1 << count) if value >> count - 1 else value


def residuals(bits, count, width, pb, mb, kb):
    """The adaptive Golomb-Rice code: what the predictor missed by."""
    out, mean, after_run, at, data, end = [], mb, 0, bits.at, bits.data, bits.end
    from_bytes, append = int.from_bytes, out.append
    limit = (1 << kb) - 1

    def scalar(k, wide):
        nonlocal at
        word = from_bytes(data[at >> 3:(at >> 3) + 8], 'big') << (at & 7) & 0xFFFFFFFFFFFFFFFF
        ones = 64 - (word ^ 0xFFFFFFFFFFFFFFFF).bit_length()
        if ones >= 9:
            at += 9 + wide
            return word >> 55 - wide & (1 << wide) - 1
        at += ones + 1
        if k == 1:
            return ones
        rest = word >> 63 - ones - k & (1 << k) - 1
        value = ones * ((1 << k) - 1)
        if rest > 1:
            at += k
            return value + rest - 1
        at += k - 1
        return value

    while len(out) < count:
        k = ((mean >> 9) + 3).bit_length() - 1
        if k > kb:
            k = kb
        code = scalar(k, width) + after_run
        append(-(code + 1 >> 1) if code & 1 else code >> 1)
        mean = 0xFFFF if code > 0xFFFF else mean + code * pb - (mean * pb >> 9)
        after_run = 0
        if mean < 128 and len(out) < count:
            k = 7 - mean.bit_length() + 1 + (mean + 16 >> 6)
            run = scalar(min(k, kb), 16)
            if len(out) + run > count:
                raise Refused('a run of silence is longer than its packet')
            out.extend([0] * run)
            after_run = 1 if run < 65535 else 0
            mean = 0
        if at > end:
            raise Refused('a packet is cut off')
    bits.at = at
    return out


def wrapped(value, width):
    half = 1 << width - 1
    return (value + half & (1 << width) - 1) - half


def predicted(errors, coefficients, shift, width):
    """The samples, from what each missed its prediction by. The
    coefficients, the nearest sample's first, follow the errors' signs."""
    order = len(coefficients)
    if order == 0:
        return errors
    out = errors[:1]
    if order == 31:
        for error in errors[1:]:
            out.append(wrapped(out[-1] + error, width))
        return out
    for error in errors[1:order + 1]:
        out.append(wrapped(out[-1] + error, width))
    # Turned round: the furthest sample's first, as they stand in `out`.
    weights = coefficients[::-1]
    half = 1 << shift - 1 if shift else 0
    top, mask = 1 << width - 1, (1 << width) - 1
    places = range(order)
    for n in range(order + 1, len(errors)):
        base = out[n - order - 1]
        near = [value - base for value in out[n - order:n]]
        total = half
        for weight, value in zip(weights, near):
            total += weight * value
        error = errors[n]
        out.append((base + (total >> shift) + error + top & mask) - top)
        if error > 0:
            for i in places:
                value = near[i]
                if value:
                    if value > 0:
                        weights[i] += 1
                        error -= (value >> shift) * (i + 1)
                    else:
                        weights[i] -= 1
                        error -= (-value >> shift) * (i + 1)
                    if error <= 0:
                        break
        elif error < 0:
            for i in places:
                value = near[i]
                if value:
                    if value > 0:
                        weights[i] -= 1
                        error -= (-value >> shift) * (i + 1)
                    else:
                        weights[i] += 1
                        error -= (value >> shift) * (i + 1)
                    if error >= 0:
                        break
    return out


def decoded(packet, frames, pb, mb, kb):
    """One packet's samples, 16-bit little-endian, left and right in turn."""
    bits = Bits(packet)
    if bits.take(3) != 1:
        raise Refused('a packet is not one stereo pair')
    bits.take(4 + 12)
    partial, shifted, plain = bits.take(1), bits.take(2), bits.take(1)
    if shifted:
        raise Refused('a packet has more than 16 bits a sample')
    count = bits.take(32) if partial else frames
    if not 0 < count <= frames:
        raise Refused('a packet is longer than the file allows')
    if plain:
        pairs = [bits.signed(16) for _ in range(2 * count)]
        left, right = pairs[::2], pairs[1::2]
    else:
        mix_shift, mix = bits.take(8), bits.signed(8)
        channels = []
        for _ in range(2):
            mode, shift, factor, order = bits.take(4), bits.take(4), bits.take(3), bits.take(5)
            if mode:
                raise Refused('a packet predicts twice')
            channels.append((shift, factor, [bits.signed(16) for _ in range(order)]))
        # A stereo pair's difference needs one bit more than a sample.
        first, second = (
            predicted(residuals(bits, count, 17, pb * factor // 4, mb, kb), weights, shift, 17)
            for shift, factor, weights in channels
        )
        if mix:
            right = [u - (v * mix >> mix_shift) for u, v in zip(first, second)]
            left = [r + v for r, v in zip(right, second)]
        else:
            left, right = first, second
    if bits.take(3) != 7 or bits.end - bits.at >= 8 or bits.at > bits.end:
        raise Refused('a packet does not end where its size says')
    pairs = [0] * (2 * count)
    pairs[::2], pairs[1::2] = left, right
    return struct.pack(f'<{2 * count}h', *pairs)


def work(job):
    return b''.join(decoded(*packet) for packet in job)


def samples(caf, workers):
    """The file's samples and how many it has a second."""
    found = chunks(caf)
    missing = [name for name in (b'desc', b'kuki', b'pakt', b'data') if name not in found]
    if missing:
        raise Refused(f'no {missing} chunk')
    rate, kind, _, _, frames, channels, _ = struct.unpack('>d4s5I', found[b'desc'])
    if (kind, channels) != (b'alac', 2) or rate != int(rate):
        raise Refused(f'{kind!r}, {channels} channels at {rate}: not Apple Lossless in stereo')
    cookie = found[b'kuki']
    if cookie[4:8] == b'frma':
        cookie = cookie[24:]
    size, version, depth, pb, mb, kb, sides = struct.unpack_from('>I6B', cookie)
    if (size, version, depth, sides) != (frames, 0, 16, 2):
        raise Refused(f'{depth} bits, {sides} channels: not 16-bit stereo')
    count, valid, priming, _ = struct.unpack_from('>qqii', found[b'pakt'])
    if priming:
        raise Refused('the music starts with silence of the encoder')
    at, packets = 4, []
    for length in packet_sizes(found[b'pakt'], count):
        packets.append((found[b'data'][at:at + length], frames, pb, mb, kb))
        at += length
    if at != len(found[b'data']):
        raise Refused('the packets do not fill the data')
    # Every packet starts afresh, so the machine's cores share them.
    jobs = [packets[first:first + 16] for first in range(0, len(packets), 16)]
    if workers > 1 and len(jobs) > 1:
        with multiprocessing.Pool(min(workers, len(jobs))) as pool:
            pcm = b''.join(pool.map(work, jobs, chunksize=1))
    else:
        pcm = b''.join(map(work, jobs))
    # ffmpeg counts the last packet as a full one, though the packet says
    # itself how many samples it has.
    got = len(pcm) // 4
    if got < valid and not (valid == count * frames and got > valid - frames):
        raise Refused(f'{got} samples, not {valid}')
    return pcm[:4 * valid], int(rate)


def wav(pcm, rate):
    return struct.pack('<4sI4s4sIHHIIHH4sI', b'RIFF', 36 + len(pcm), b'WAVE', b'fmt ', 16,
                       1, 2, rate, 4 * rate, 4, 16, b'data', len(pcm)) + pcm


# A Core Audio file ffmpeg made of 4,216 samples: silence, a quiet tone, a
# square one, and 120 samples of noise it could not make smaller.
SAMPLE = """
Y2FmZgABAABkZXNjAAAAAAAAACBA53AAAAAAAGFsYWMAAAAAAAAAAAAAEAAAAAACAAAAAGNoYW4AAAAAAAAADABlAAIAAAAA
AAAAAGt1a2kAAAAAAAAAMAAAAAxmcm1hYWxhYwAAACRhbGFjAAAAAAAAEAAAECgKDgIAAAAAQAQAF3AAAAC7gGRhdGEAAAAA
AAADWwAAAAAgAAACAg8KARQAOf/uAA3/sg8MAQwAKf/0AAf/7f/c/4Zx/3vAi4uKqEoIaZmbxnQwGkFSqckVcFikYYbNs23Q
wYhEiuQokFTSskIxmY8ZumhDQhJFTiVU0rWSDBm2ZsbQFYqqTilItxkiamGPMzw0NBS4SRcIojLWiYma82xtoQIouSRwkURl
qWyTAxtg80Fi/4AF1mZYAAAAduqcAAAAAAD/8ABdyVAAAAFv+AArebsAAAACn/AAW5LAAAABb/gAKebsAAAAK/8ABan4AAAC
//AAU2fAAAAX/4AC0fgAAAx/wAFM3wAAAF/+AAtH4AB/wzj/4ADnlVSpsYgASQjgvCiBEBqNbZtOgY0JJAqC5bSRRizGtqGM
bBtCiApVrTBiEjIBkG20w2JSxyk4EJW2XMYN4aTpsTASAlFRoSQGMa284woAzSiGkJCSMBGaZJ6M8jQdJoTSSBCuaSDEWNAP
aM8mk3tXEMAAAAAP+AtfIAASAAAA8YmXQJ4FMXi++1LMRuOUhLnW/2Ac85EdBo8quycCKMgSELnqQWiuRQ0fUxbbGg8JbIZb
3cywPx294wLAZPu37qxh/+xp4AjWoii9FgCqK2Znvl4vgXvKVK6wPcJmNqYi+v9YkssjWuvB+JCd/KhBsSh37n+zWIrBf26F
p6CSsHtq9XMeSOCVLIY77pMLrnGso+hjDJnMT+2+nihgEmnA1iYTvQXYiOWEWdJqtFE5eOykdX3MoqdS8JBtWqheYmMBnlMU
1SUcpesdtXe5H13MBWshPUglVTsRFs/fDugf8/+MExdwHb0KYLApQUcvq32jdAVXrC4Xdi2O0ZxJuvxo5SV07xgyP36L1F+U
rwXAjAifb14Di9YaugMVUebJEkqW2ZX7JC2kEshctOfh5M2r5I0fbpRgSPS0hzwyMcWAs9k5MJQ5vUhtTkY9zjEHogCqKAJr
hYUIrybT3tDX6a+jJlKDC802Y0FlZ9Kyu1fGxvgrau6PbC8s/8sRnE0mm/ogGxKHoLvNrE+bimJbOreL2iQQ72K4hFRgGvAh
8EVC4ylfVreINa3Fqo3aFBJwVDQFanjwWvpcc3SkKjXw1PSHiplqxkhtKBKgW0ryhVuW3YAEXRV1cIMdTn3lFVO0ESB1p8Bw
YWt0AAAAAAAAABwAAAAAAAAAAgAAAAAAACAAAAAAAAAAAACCb4No
"""
SAMPLE_PCM_SHA256 = '63bd82c163a76465712d0c9ebadcc25a26eb40fc99cec7aff14185ba89739bba'


def selftest():
    caf = base64.b64decode(''.join(SAMPLE.split()), validate=True)
    for workers in (1, 2):
        pcm, rate = samples(caf, workers)
        assert rate == 48_000 and len(pcm) == 4 * 4216
        assert hashlib.sha256(pcm).hexdigest() == SAMPLE_PCM_SHA256, 'the samples are not the ones packed'
    out = wav(pcm, rate)
    assert out[44:] == pcm and struct.unpack_from('<I', out, 4)[0] == len(out) - 8

    data = caf.index(b'data') + 12 + 4
    broken = {
        'not a Core Audio file': b'RIFF' + caf[4:],
        'cut off': caf[:-9],
        'another codec': caf.replace(b'alac', b'aac ', 1),
        'another kind of packet': caf[:data] + b'\x00' + caf[data + 1:],
    }
    for name, file in broken.items():
        try:
            samples(file, 1)
        except Refused:
            continue
        raise AssertionError(f'took a file it should refuse: {name}')
    print('caf_to_wav: all checks passed')


if __name__ == '__main__':
    try:
        if sys.argv[1:] == ['--selftest']:
            selftest()
        elif len(sys.argv) == 3:
            with open(sys.argv[1], 'rb') as file:
                pcm, rate = samples(file.read(), os.cpu_count() or 1)
            with open(sys.argv[2], 'wb') as file:
                file.write(wav(pcm, rate))
        else:
            raise SystemExit(__doc__)
    except Refused as reason:
        raise SystemExit(f'{sys.argv[1]}: {reason}')
