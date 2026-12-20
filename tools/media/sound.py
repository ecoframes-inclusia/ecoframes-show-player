# SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
# SPDX-License-Identifier: MIT

"""What the sound of a film's audio track tells when its tags do not (media part, EcoFrames Inclusia).

Python standard library plus ffmpeg: ffmpeg decodes a track once and hands back its power envelope at
100 Hz in two bands (full band, and the speech band 300-3400 Hz); everything else is arithmetic on those
few thousand numbers per minute. Measured on the test set in docs/research/media-film-tracks.md; only the
methods that were reliable there give evidence (tracks.py), the others are reported as notes.

  * an audio-description stem: the describer's voice alone, silent most of the film, speech when on;
  * an audio-description mix: the original mix (same envelope, same timing) plus extra speech in places;
  * a clear-dialogue (hard-of-hearing) version: the original mix with the speech band raised against
    the rest, so its difference to the original follows the original's own speech;
  * unrelated: no shared soundtrack (another film, a different mix): nothing is concluded.

Run alone for a quick look: python sound.py FILE [STREAM] [--ref FILE [STREAM]]
"""
import array
import math
import os
import re
import shutil
import subprocess
import sys

RATE = 100          # envelope samples per second
FRAME = 10          # envelope samples per analysis frame (100 ms)
SILENT_DB = -60.0   # a frame below this (dBFS, mean power) is silence
FLOOR_DB = -120.0
RESIDUAL_OTHER_DB = 1.5   # x - ref this loud (two unrelated sounds: +3 dB) = other sound, not a version
MOD_CAP_DB = 40.0   # swings deeper than this count as 40 dB (the 10 ms envelope can dip to the floor)


def find_ffmpeg(name='ffmpeg', given=None):
    """ffmpeg / ffprobe: the given path, PATH, or the usual Windows install."""
    for cand in (given, os.environ.get('AURACAST_' + name.upper()), shutil.which(name)):
        if cand and os.path.exists(cand):
            return cand
    for cand in (r'C:\Program Files\ffmpeg\bin\%s.exe' % name,):
        if os.path.exists(cand):
            return cand
    return None


# ffmpeg's AC-3 / E-AC-3 decoder applies the Dolby dynamic range compression of the stream by default (drc_scale 1,
# "line mode"), while mpv plays with it off (--ad-lavc-ac3drc 0, its default): a Dolby track that carries DRC words
# then measured quieter and more compressed than the Show Player plays it. Every input with AC-3 / E-AC-3 audio is
# decoded with -drc_scale 0 (our finding, 2026-10-07).
DRC_CODECS = ('ac3', 'eac3')
_audio_codecs = {}


def audio_codecs(path, ffprobe=None):
    """The codec names of a file's audio streams (cached per path)."""
    key = os.path.abspath(path)
    if key not in _audio_codecs:
        exe = find_ffmpeg('ffprobe', ffprobe)
        names = []
        if exe and os.path.exists(path):
            r = subprocess.run([exe, '-v', 'error', '-select_streams', 'a', '-show_entries', 'stream=codec_name',
                                '-of', 'csv=p=0', path], capture_output=True)
            names = [x.strip() for x in r.stdout.decode('utf-8', 'replace').split() if x.strip()]
        _audio_codecs[key] = names
    return _audio_codecs[key]


def decode_args(path, ffprobe=None):
    """['-drc_scale', '0'] to put before '-i path' when the file has AC-3 / E-AC-3 audio (as mpv plays it), else []."""
    return ['-drc_scale', '0'] if any(c in DRC_CODECS for c in audio_codecs(path, ffprobe)) else []


def input_args(path, ffprobe=None):
    """'-i path' with the decoder options mpv's playback needs (decode_args)."""
    return decode_args(path, ffprobe) + ['-i', path]


def _pick(pick):
    """A channel pick (an ffmpeg pan filter, e.g. 'pan=mono|c0=c7' for a cinema track's VI-N) as the
    start of a chain, or nothing."""
    return pick + ',' if pick else ''


def envelope(ffmpeg, path, stream=0, max_seconds=None, pick=None):
    """Power envelope of audio stream a:<stream> of <path> at RATE Hz: (full, speech) lists in dBFS.

    The track is mixed to mono first (5.1 by ffmpeg's standard downmix to stereo), so tracks with
    different layouts compare. pick: only some of its channels (a pan filter), e.g. one channel of a
    cinema track."""
    graph = ('[0:a:%d]%saformat=sample_fmts=fltp:channel_layouts=stereo,pan=mono|c0=0.5*c0+0.5*c1,asplit[f][s];'
             '[s]highpass=f=300,lowpass=f=3400[sb];[f][sb]amerge=inputs=2,'
             "aeval='val(0)*val(0)|val(1)*val(1)':c=same,aresample=%d:resampler=soxr[o]" % (stream, _pick(pick), RATE))
    cmd = [ffmpeg, '-v', 'error', '-nostdin']
    if max_seconds:
        cmd += ['-t', str(max_seconds)]
    cmd += input_args(path) + ['-filter_complex', graph, '-map', '[o]', '-f', 'f32le', '-']
    raw = subprocess.run(cmd, capture_output=True, check=True).stdout
    a = array.array('f')
    a.frombytes(raw[: len(raw) - len(raw) % 8])
    full = [_db(v) for v in a[0::2]]
    speech = [_db(v) for v in a[1::2]]
    return full, speech


def _db(power):
    return 10.0 * math.log10(power) if power > 1e-12 else FLOOR_DB


def frames(env, hop=FRAME):
    """Mean power of every <hop> envelope samples, in dB (100 ms frames by default)."""
    out = []
    for i in range(0, len(env) - hop + 1, hop):
        p = sum(10 ** (v / 10.0) for v in env[i:i + hop]) / hop
        out.append(_db(p))
    return out


def _median(xs):
    s = sorted(xs)
    return s[len(s) // 2] if s else 0.0


def _corr(x, y, lag):
    """Pearson correlation of x[i] with y[i + lag] over their overlap."""
    i0 = max(0, -lag)
    n = min(len(x) - i0, len(y) - i0 - lag)
    if n < 20:
        return 0.0, n
    xs = x[i0:i0 + n]
    ys = y[i0 + lag:i0 + lag + n]
    mx = sum(xs) / n
    my = sum(ys) / n
    sxy = sxx = syy = 0.0
    for a, b in zip(xs, ys):
        a -= mx
        b -= my
        sxy += a * b
        sxx += a * a
        syy += b * b
    if sxx <= 0 or syy <= 0:
        return 0.0, n
    return sxy / math.sqrt(sxx * syy), n


def align(ref, x, max_lag_s=10.0):
    """Best lag (in envelope samples, x late by +lag) and correlation of two 100 Hz envelopes: coarse on
    100 ms frames, then refined at 10 ms."""
    fr = frames(ref)
    fx = frames(x)
    if max_lag_s <= 0:          # the same timeline (versions in one file): no search
        return 0, _corr(fr, fx, 0)[0], _corr(ref, x, 0)[0]
    max_lag = int(max_lag_s * RATE / FRAME)
    best_r, best_l = -2.0, 0
    for lag in range(-max_lag, max_lag + 1):
        r, _ = _corr(fr, fx, lag)
        if r > best_r:
            best_r, best_l = r, lag
    coarse = best_r
    fine_r, fine_l = -2.0, best_l * FRAME
    for lag in range(best_l * FRAME - FRAME, best_l * FRAME + FRAME + 1):
        r, _ = _corr(ref, x, lag)
        if r > fine_r:
            fine_r, fine_l = r, lag
    return fine_l, coarse, fine_r


def modulation(full, win=50):
    """Per 100 ms frame: how much the 10 ms envelope swings (p90 - p10, dB) over the 500 ms around it.
    Speech rises and falls with its syllables, 3-8 times a second, by 10-30 dB; music, ambience and a
    film's full mix are much smoother (median 7 dB on Elephants Dream, 28 dB on its describer's voice).
    None where the frame is silent."""
    out = []
    for i in range(0, len(full) - FRAME + 1, FRAME):
        a = max(0, i - win // 2 + FRAME // 2)
        seg = sorted(full[a:a + win])
        if not seg or _median(seg) < SILENT_DB:
            out.append(None)
        else:
            hi = seg[int(0.9 * len(seg))]
            out.append(hi - max(seg[int(0.1 * len(seg))], hi - MOD_CAP_DB))
    return out


def single_features(full, speech):
    """Features of one track: how much of it is silent, and how speech-like its sound is when on."""
    ff = frames(full)
    fs = frames(speech)
    n = len(ff) or 1
    silent = sum(1 for v in ff if v < SILENT_DB) / n
    digital = sum(1 for v in ff if v <= -90.0) / n
    active = [i for i, v in enumerate(ff) if v >= SILENT_DB]
    share = _median([fs[i] - ff[i] for i in active]) if active else FLOOR_DB
    mod = [v for v in modulation(full) if v is not None]
    # Runs of sound between silences (an AD stem: one description after the other).
    runs, cur = [], 0
    for v in ff:
        if v >= SILENT_DB:
            cur += 1
        elif cur:
            runs.append(cur)
            cur = 0
    if cur:
        runs.append(cur)
    run_s = _median(runs) * FRAME / RATE if runs else 0.0
    return {
        'seconds': round(len(full) / RATE, 1),
        'silent_share': round(silent, 3),
        'digital_silence_share': round(digital, 3),
        'speech_band_share_db': round(share, 1),
        'modulation_db': round(_median(mod), 1) if mod else 0.0,
        'sound_runs': len(runs),
        'median_run_s': round(run_s, 1),
    }


def compare(ref_full, ref_speech, x_full, x_speech, max_lag_s=10.0):
    """How track x relates to the reference track (the original mix)."""
    lag, r_coarse, r_fine = align(ref_full, x_full, max_lag_s)
    out = {'lag_s': round(lag / RATE, 2), 'r': round(r_coarse, 3), 'r_fine': round(r_fine, 3)}
    if r_coarse < 0.5:
        return out
    # Aligned 100 ms frames, both bands.
    rf, rs = frames(ref_full), frames(ref_speech)
    xf, xs = frames(x_full), frames(x_speech)
    rm, xm = modulation(ref_full), modulation(x_full)
    lagf = int(round(lag / FRAME))
    pairs = []
    for i in range(max(0, -lagf), min(len(rf), len(xf) - lagf)):
        j = i + lagf
        if rf[i] > SILENT_DB or xf[j] > SILENT_DB:
            pairs.append((rf[i], xf[j], rs[i], xs[j], rm[i] if i < len(rm) else None, xm[j] if j < len(xm) else None))
    if len(pairs) < 50:
        return out
    g = _median([b - a for a, b, *_ in pairs if a > SILENT_DB and b > SILENT_DB] or [0.0])
    e = [b - a - g for a, b, *_ in pairs]
    n = len(e)
    same = sum(1 for v in e if abs(v) < 2.0) / n
    plus_idx = [k for k, v in enumerate(e) if v > 6.0]
    plus = len(plus_idx) / n
    # Is the extra sound speech? x's modulation where it is louder, against the reference's there.
    extra_mod = _median([pairs[k][5] for k in plus_idx if pairs[k][5] is not None]) if plus_idx else 0.0
    ref_mod_there = _median([pairs[k][4] for k in plus_idx if pairs[k][4] is not None]) if plus_idx else 0.0
    # Louder passages: runs of louder frames (a description: one passage after the other).
    runs = []
    for k in plus_idx:
        if runs and k == runs[-1][1] + 1:
            runs[-1][1] = k
        else:
            runs.append([k, k])
    runs = [b - a + 1 for a, b in runs if b - a + 1 >= 3]     # 0.3 s or longer
    # Where is x louder? An AD mix adds speech where the original has little (between its dialogue);
    # a clear-dialogue mix is louder where the original itself has speech. Speech = modulation.
    ref_mods = [p[4] for p in pairs if p[4] is not None]
    ref_mod_all = _median(ref_mods) if ref_mods else 0.0
    # Clear dialogue: the difference follows the reference's speech (its modulation).
    keep = [k for k in range(n) if pairs[k][4] is not None]
    speech_r = [pairs[k][4] for k in keep]
    rho, _ = _corr(speech_r, [e[k] for k in keep], 0)
    # The difference where the reference is most speech-like (top quarter) against least (bottom quarter).
    order = sorted(keep, key=lambda k: pairs[k][4])
    q = max(1, len(order) // 4)
    lift = (_median([e[k] for k in order[-q:]]) - _median([e[k] for k in order[:q]])) if order else 0.0
    out.update({
        'gain_db': round(g, 1),
        'same_share': round(same, 3),
        'louder_share': round(plus, 3),
        'louder_passages': len(runs),
        'louder_passage_s': round(_median(runs) * FRAME / RATE, 1) if runs else 0.0,
        'louder_modulation_db': round(extra_mod, 1),
        'ref_modulation_there_db': round(ref_mod_there, 1),
        'ref_modulation_db': round(ref_mod_all, 1),
        'speech_follow_r': round(rho, 3),
        'speech_lift_db': round(lift, 1),
    })
    return out


def residual_db(ffmpeg, ref_path, ref_stream, x_path, x_stream, gain_db=0.0, seconds=900, ref_pick=None, x_pick=None):
    """Level of x - ref (ref raised by gain_db; the recogniser uses 0) against ref, in dB, over the first
    <seconds>, both mixed to mono on the same timeline (no offset). Measured on fixtures.sound_set: the
    same track -inf, the original plus a voice -1.6, a clear-dialogue mix -2.2, a dub (other speech over
    the same music and effects) +3.2; the synthetic test films' different tracks with the same timing +2.6
    to +3.1. None on failure."""
    same = os.path.abspath(ref_path) == os.path.abspath(x_path)
    src = ['-t', str(seconds)] + input_args(ref_path) + ([] if same else ['-t', str(seconds)] + input_args(x_path))
    mono = 'aformat=sample_fmts=fltp:sample_rates=48000:channel_layouts=stereo,pan=mono|c0=0.5*c0+0.5*c1'
    graph = ('[0:a:%d]%s%s,volume=%.2fdB,asplit[r1][r2];[%d:a:%d]%s%s,channelmap=map=0-FR:channel_layout=FR[x];'
             '[r1]channelmap=map=0-FL:channel_layout=FL[rl];[rl][x]amerge=inputs=2,pan=mono|c0=c1-c0,'
             'astats@res=measure_overall=RMS_level:measure_perchannel=none,anullsink;'
             '[r2]astats@ref=measure_overall=RMS_level:measure_perchannel=none[o]'
             % (ref_stream, _pick(ref_pick), mono, gain_db, 0 if same else 1, x_stream, _pick(x_pick), mono))
    r = subprocess.run([ffmpeg, '-hide_banner', '-nostdin', '-nostats'] + src +
                       ['-filter_complex', graph, '-map', '[o]', '-f', 'null', '-'], capture_output=True)
    log = r.stderr.decode('utf-8', 'replace')
    lv = dict(re.findall(r'\[astats@(res|ref) @ [^\]]+\] RMS level dB:\s*(-?[\d.]+|-inf)', log))
    if r.returncode or 'res' not in lv or 'ref' not in lv:
        return None
    res = -200.0 if lv['res'] == '-inf' else float(lv['res'])
    ref = -200.0 if lv['ref'] == '-inf' else float(lv['ref'])
    return round(max(-99.0, res - ref), 1)


# ---- the decisions (thresholds measured on the test set: docs/research/media-film-tracks.md) -------------

def is_ad_stem(single, film_seconds=None):
    """The describer's voice alone: silent most of the time (>= 30 %, most of it digital silence), sound
    in many separate runs of a few seconds, speech-like (its envelope swings with syllables), as long as
    the film."""
    why = []
    if single['silent_share'] < 0.30:
        return False, why
    if single['sound_runs'] < 10 or not (0.5 <= single['median_run_s'] <= 20):
        return False, why
    if single['modulation_db'] < 12.0:
        return False, why
    if film_seconds and abs(single['seconds'] - film_seconds) > max(10.0, 0.03 * film_seconds):
        return False, why
    why.append('sounds like an audio-description stem: silent %d %% of the time, %d separate passages of '
               'speech (median %.1f s)%s' % (round(100 * single['silent_share']), single['sound_runs'],
                                             single['median_run_s'],
                                             ', as long as the film' if film_seconds else ''))
    return True, why


def is_ad_mix(cmp):
    """The original mix (follows it closely most of the time) plus extra speech in places."""
    if cmp.get('r', 0) < 0.6 or 'same_share' not in cmp or (cmp.get('residual_db') or -99) > RESIDUAL_OTHER_DB:
        return False, []
    if cmp['same_share'] < 0.35 or not (0.03 <= cmp['louder_share'] <= 0.6):
        return False, []
    if cmp['louder_passages'] < 5 or not (0.5 <= cmp['louder_passage_s'] <= 15):
        return False, []
    if cmp['louder_modulation_db'] < cmp['ref_modulation_there_db'] + 6.0:
        return False, []
    if cmp['ref_modulation_there_db'] > cmp['ref_modulation_db'] + 3.0:
        return False, []     # louder where the original has speech: clear dialogue, not description
    return True, ['sounds like the original plus extra speech: the same mix %d %% of the time (r %.2f, '
                  'offset %.2f s), louder in %d passages (median %.1f s) that swing like speech' % (
                      round(100 * cmp['same_share']), cmp['r'], cmp['lag_s'], cmp['louder_passages'],
                      cmp['louder_passage_s'])]


def is_clear_dialogue(cmp):
    """The original mix with its speech raised against the rest."""
    if cmp.get('r', 0) < 0.6 or 'speech_follow_r' not in cmp or (cmp.get('residual_db') or -99) > RESIDUAL_OTHER_DB:
        return False, []
    if cmp['same_share'] < 0.3 or cmp['speech_follow_r'] < 0.4 or cmp['speech_lift_db'] < 3.0:
        return False, []
    return True, ['sounds like a clear-dialogue mix of the original: where the original has speech it is '
                  '%.1f dB louder against the rest (follows the speech, r %.2f)' % (cmp['speech_lift_db'],
                                                                                    cmp['speech_follow_r'])]


def main(argv):
    ff = find_ffmpeg()
    if len(argv) < 1:
        print(__doc__)
        return 2
    path = argv[0]
    stream = int(argv[1]) if len(argv) > 1 and not argv[1].startswith('--') else 0
    full, speech = envelope(ff, path, stream)
    print('single:', single_features(full, speech))
    print('AD stem:', is_ad_stem(single_features(full, speech)))
    if '--ref' in argv:
        k = argv.index('--ref')
        rp = argv[k + 1]
        rs = int(argv[k + 2]) if len(argv) > k + 2 else 0
        rf, rsp = envelope(ff, rp, rs)
        c = compare(rf, rsp, full, speech)
        print('compare:', c)
        print('AD mix:', is_ad_mix(c))
        print('clear dialogue:', is_clear_dialogue(c))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
