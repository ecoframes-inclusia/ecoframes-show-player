# SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
# SPDX-License-Identifier: MIT

"""Writes the Show Player's recogniser fixtures (P11l, P11p): for each of media's small films
(tools/media/fixtures.py tag_films and, rules 1.2, version_films: ADR-0019's three, nine and Greek
versions and the cinema tracks, made with ffmpeg in the build root) the ffprobe JSON, the embedded
subtitle tracks' text as ffmpeg gives it, and media's own answers: tracks.py probe --sound off
--no-sidecars, its plans (VARIANTS: the cards, the layouts, the hall's language, the operator's
positions) with their filter graphs (live mapping, mono8 master, loudness measurement), a few plans
measured by ffmpeg with the log of that run, and check_film.py's report in Greek, English and both.
Plus prepare_film masters with their tracks.json (8-channel pairs of the first film, mono8 of
v1_three; -Make master since rules 1.3). Rules 1.3/1.4 (P11s, when media's tools have them): the
commercial Portuguese-dub film (fixtures.commercial_film: Cinema EN, Cinema PT-BR), the synthetic films
t1, t3, t4 and t6 of the test set on D: when it is there (ffprobe JSON and subtitle text only, never
the film), each file's sizes (tracks.file_sizes, what check_film reports), plans with a venue and a
festival language (ADR-0022), and prepare_film's remux (tracks.json with `remux`, stream copy). The rules file the answers were made with is copied next to them (rules.json), so the Dart
tests give media's answers with the rules of that time, without ffmpeg, Python or the test set on D:.

    $env:PYTHONIOENCODING='utf-8'
    python app-player\\tools\\make_track_fixtures.py

Needs ffmpeg and ffprobe (tools/media/sound.py finds them). Run it again when tracks.py or
tracks_rules.json change; the films are made again only when missing, the masters when their
tracks.json was made by other rules.
"""
import contextlib
import io
import json
import os
import re
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.normpath(os.path.join(HERE, '..', '..'))
# AURACAST_MEDIA_TOOLS: another copy of tools/media (e.g. media's branch, from git archive).
MEDIA = os.environ.get('AURACAST_MEDIA_TOOLS') or os.path.join(REPO, 'tools', 'media')
OUT = os.path.join(HERE, '..', 'packages', 'player_core', 'test', 'fixtures', 'tracks')
sys.path.insert(0, MEDIA)
import fixtures  # noqa: E402
import sound  # noqa: E402
import check_film  # noqa: E402
import tracks  # noqa: E402

ROOT = os.path.join(os.environ.get('AURACAST_BUILD_ROOT') or os.path.join(HERE, '..', 'build'), 'track-fixtures')
STREAM_KEYS = ('index', 'codec_name', 'codec_type', 'channels', 'channel_layout', 'sample_rate', 'duration', 'bit_rate', 'tags',
               'disposition')
# Rules 1.4 (ADR-0022): the names' inputs, when tracks.make_plan takes them.
NAMES = 'venue' in tracks.make_plan.__code__.co_varnames
# The synthetic films of the test set on D: (2026-10-04) the player reads with the sound off.
D_SYN = r'D:\test-films\synthetic'
D_FILMS = ['t1_full_tags.mkv', 't3_mp4_aac.mp4', 't4_titles_only.mkv', 't6_conflicting.mkv']

# Plan variants, for every film: (name, make_plan keyword arguments). The Dart test calls makePlan
# with the same arguments (overrides: slot -> [input, stream(, channel)]).
VARIANTS = [
    ('4', {'channels': 4}),
    ('8', {'channels': 8}),
    ('mono8', {'channels': 8, 'layout': 'mono8'}),
    ('mono8_fill', {'channels': 8, 'layout': 'mono8', 'fill_missing': True, 'accept_proposals': True}),
    ('mono8_eng', {'channels': 8, 'layout': 'mono8', 'hall': 'eng'}),
    ('pairs_fill_master', {'channels': 8, 'fill_missing': True, 'master': 'm.mkv'}),
]
if NAMES:
    VARIANTS += [
        ('mono8_venue', {'channels': 8, 'layout': 'mono8', 'fill_missing': True, 'venue': 'Σινεμά Αιγαίου', 'festival': 'eng'}),
        ('mono8_long_venue', {'channels': 8, 'layout': 'mono8', 'venue': 'International Film Festival of the Aegean Islands',
                              'festival': 'spa'}),
    ]
if 'mono16' in getattr(tracks, 'LAYOUTS', {}):
    VARIANTS += [('mono16', {'channels': 16})]
# The operator's positions (test_tracks.py section 5), for the films that have those streams.
PINS = {
    'f1_full.mkv': [
        ('pin_kids4', {'channels': 8, 'layout': 'mono8', 'overrides': {'KIDS': [0, 4]}}),
        ('pin_v5', {'channels': 8, 'layout': 'mono8', 'overrides': {'V5': [0, 5]}}),
        ('pin_only', {'channels': 8, 'layout': 'mono8', 'only_set': True,
                      'overrides': {'INT': [0, 0], 'EL': [0, 1], 'AD': [0, 2], 'KIDS': [0, 3]}}),
        ('pin_v5_pairs', {'channels': 8, 'overrides': {'V5': [0, 5]}}),
        ('pin_missing', {'channels': 8, 'overrides': {'KIDS': [0, 9]}}),
        ('pin_channel', {'channels': 8, 'layout': 'mono8', 'overrides': {'V6': [0, 0, 2]}}),
        ('no_compress', {'channels': 8, 'compress': False}),
    ],
    'v4_cinema_pcm.mkv': [
        ('pin_vin_el', {'channels': 8, 'layout': 'mono8', 'fill_missing': True, 'overrides': {'EL': [0, 0, 8]}}),
    ],
}
# Plans measured by ffmpeg (tracks.measure_loudness): film -> variant names.
MEASURE = {
    'f1_full.mkv': ['8'],
    'v1_three.mkv': ['mono8_fill', 'pairs_fill_master'],
    'v2_nine.mkv': ['mono8'],
    'v4_cinema_pcm.mkv': ['mono8_fill', 'pairs_fill_master'],
}
# Reports with the versions' loudness measured (check_film.py's default).
REPORT_LOUDNESS = {'v1_three.mkv', 'v4_cinema_pcm.mkv'}


class Capture:
    """subprocess.run with the stderr of ffmpeg's ebur128 runs kept (the log measure_loudness reads)."""

    def __init__(self):
        self.logs = []
        self._run = subprocess.run

    def __enter__(self):
        def run(cmd, *a, **kw):
            r = self._run(cmd, *a, **kw)
            if any('ebur128@' in str(x) for x in cmd):
                err = r.stderr.decode('utf-8', 'replace') if isinstance(r.stderr, bytes) else (r.stderr or '')
                self.logs.append(err)
            return r
        tracks.subprocess.run = run
        return self

    def __exit__(self, *exc):
        tracks.subprocess.run = self._run


def slim_log(log):
    """Only ebur128's summaries (what measure_loudness reads), their addresses zeroed: the same text from
    every run."""
    out, keep = [], False
    for line in log.replace('\r\n', '\n').split('\n'):
        if line.startswith('[ebur128@') and 'Summary:' in line:
            keep = True
            line = re.sub(r' @ [0-9A-Fa-fx]+\]', ' @ 0]', line)
        elif line.startswith('[') or line.startswith('size='):
            keep = False
        if keep:
            out.append(line)
    return '\n'.join(out)


def plan_args(kw):
    k = dict(kw)
    if 'overrides' in k:
        k['overrides'] = {s: tuple(v) for s, v in k['overrides'].items()}
    return k


def anonymise(pl, name):
    for k in ('source', 'master'):
        pl[k] = (name if k == 'source' else os.path.basename(pl[k])) if pl[k] else pl[k]
    pl['inputs'] = [name] + [os.path.basename(p) for p in pl['inputs'][1:]]
    for v in pl.get('versions') or pl['slots']:
        if v['track']:
            v['track']['file'] = name
    for sl in pl['slots']:
        if sl['track']:
            sl['track']['file'] = name
    for a in pl['audio']:
        a['file'] = name
    for sb in pl['subtitles']:
        sb['file'] = name
    if pl.get('live'):
        pl['live']['audio_files'] = [os.path.basename(p) for p in pl['live']['audio_files']]


def main():
    ff, fp = sound.find_ffmpeg('ffmpeg'), sound.find_ffmpeg('ffprobe')
    films = {k: v[0] for k, v in fixtures.tag_films(ff, os.path.join(ROOT, 'films')).items()}
    snd = fixtures.sound_set(ff, os.path.join(ROOT, 'sound'))
    films.update(fixtures.version_films(ff, os.path.join(ROOT, 'versions'), snd))
    if hasattr(fixtures, 'commercial_film'):
        films['c1_commercial.mkv'] = fixtures.commercial_film(ff, os.path.join(ROOT, 'versions'))
    for name in D_FILMS:
        if NAMES and os.path.exists(os.path.join(D_SYN, name)):
            films[name] = os.path.join(D_SYN, name)
    os.makedirs(OUT, exist_ok=True)
    rules = tracks.Rules()
    shutil.copyfile(os.path.join(MEDIA, 'tracks_rules.json'), os.path.join(OUT, 'rules.json'))
    # Rules 1.9: the language profiles the rules name, beside the copy (TrackRules reads them from there).
    prof = rules.r.get('text_languages', {}).get('method_1_9', {}).get('profiles')
    if prof:
        shutil.copyfile(os.path.join(MEDIA, prof), os.path.join(OUT, prof))
    rec =tracks.Recogniser(rules, fp, ff, 'off', True)
    for name, path in sorted(films.items()):
        info = tracks.ffprobe(fp, path)
        slim = {'format': {k: info['format'][k] for k in ('format_name', 'duration') if k in info['format']},
                'streams': [{k: s[k] for k in STREAM_KEYS if k in s} for s in info['streams']]}
        texts = {}
        n = 0
        for s in info['streams']:
            if s.get('codec_type') == 'subtitle':
                text, _ = tracks.read_subtitle_text(ff, path, n)
                texts[str(n)] = text
                n += 1
        res = rec.recognise(path, (), (), False)
        plans = {}
        for vname, kw in VARIANTS + PINS.get(name, []):
            k = plan_args(kw)
            ch = k.pop('channels')
            pl = tracks.make_plan(res, rules, ch, **k)
            entry = {'args': kw, 'plan': pl, 'graphs': {
                'live': pl['live']['lavfi_complex'] if pl['live'] else None,
                'master': tracks.build_graph(pl, rules, 'master'),
                'measure': tracks.build_graph(pl, rules, 'measure')}}
            if vname in MEASURE.get(name, []) and pl['ok']:
                with Capture() as cap:
                    tracks.measure_loudness(pl, rules, ff)
                entry['loudness_log'] = slim_log(cap.logs[-1])
                entry['graphs']['live_measured'] = pl['live']['lavfi_complex'] if pl['live'] else None
                entry['graphs']['master_measured'] = tracks.build_graph(pl, rules, 'master')
            plans[vname] = entry
        reports = {}
        for lang in ('el', 'en', 'both'):
            buf = io.StringIO()
            with contextlib.redirect_stdout(buf):
                code = check_film.run(rec, path, (), (), False, lang, measure_loudness=False)
            reports[lang] = {'exit': code, 'lines': buf.getvalue().rstrip('\n').split('\n')}
            if name in REPORT_LOUDNESS:
                buf = io.StringIO()
                with Capture() as cap, contextlib.redirect_stdout(buf):
                    code = check_film.run(rec, path, (), (), False, lang)
                reports[lang + '_loudness'] = {'exit': code, 'lines': buf.getvalue().rstrip('\n').split('\n'),
                                               'loudness_log': slim_log(cap.logs[-1]) if cap.logs else None}
        fix = {'about': 'made by app-player/tools/make_track_fixtures.py from %s %s; tracks.py rules %s'
               % ('the test set on D:' if path.startswith(D_SYN) else 'tools/media/fixtures.py', name, rules.r['version']),
               'film': name, 'ffprobe': slim, 'subtitle_text': texts, 'expected': res, 'plans': plans, 'reports': reports}
        if hasattr(tracks, 'file_sizes'):
            fix['sizes'] = tracks.file_sizes(fp, path, info)
        for e in plans.values():
            anonymise(e['plan'], name)
        res['file'] = name
        res['inputs'] = [name]
        for t in res['audio'] + res['subtitles']:
            t['file'] = name
        with open(os.path.join(OUT, name + '.json'), 'w', encoding='utf-8', newline='\n') as f:
            json.dump(fix, f, ensure_ascii=False, indent=1)
            f.write('\n')
        print(name, len(res['audio']), 'audio', len(res['subtitles']), 'subtitles')
    make = ['-Make', 'master'] if has_make() else []
    master(films['f1_full.mkv'], fp, rules, 'f1_full_8ch', ['-Channels', '8'] + make, 'f1_full.mkv')
    master(films['v1_three.mkv'], fp, rules, 'v1_three_mono8', ['-Layout', 'mono8', '-FillMissing'] + make, 'v1_three.mkv')
    if make:
        # Rules 1.3 (our small files rule): prepare_film -Auto writes a remux by stream copy.
        master(films['v1_three.mkv'], fp, rules, 'v1_three_remux', ['-Layout', 'mono8', '-FillMissing'], 'v1_three.mkv', remux=True)
        master(films['c1_commercial.mkv'], fp, rules, 'c1_commercial_remux', ['-Layout', 'mono8', '-FillMissing'],
               'c1_commercial.mkv', remux=True)


def has_make():
    with open(os.path.join(MEDIA, 'prepare_film.ps1'), encoding='utf-8-sig') as f:
        return "[string]$Make" in f.read()


def master(film, fp, rules, out_name, opts, src_name, remux=False):
    """<film> through prepare_film -Auto: the master's (or remux's) ffprobe JSON and its tracks.json."""
    out = os.path.join(ROOT, 'masters', out_name + '.mkv')
    js = os.path.splitext(out)[0] + '.tracks.json'
    if os.path.exists(js):
        with open(js, encoding='utf-8') as f:
            old = json.load(f).get('rules')
        if old != rules.r['version']:
            os.remove(js)
    if not os.path.exists(js):
        os.makedirs(os.path.dirname(out), exist_ok=True)
        subprocess.run(['powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File',
                        os.path.join(MEDIA, 'prepare_film.ps1'), '-Film', film, '-Auto', '-Sound', 'off'] + opts +
                       ['-Output', out], check=True, stdout=subprocess.DEVNULL)
    info = tracks.ffprobe(fp, out)
    slim = {'format': {k: info['format'][k] for k in ('format_name', 'duration') if k in info['format']},
            'streams': [{k: s[k] for k in STREAM_KEYS if k in s} for s in info['streams']]}
    with open(js, encoding='utf-8') as f:
        tj = json.load(f)
    if remux:
        # the remux is its own source: its tracks name it
        anonymise(tj, out_name + '.mkv')
        tj['remux']['file'] = out_name + '.mkv'
        tj['remux']['from'] = [src_name] + [os.path.basename(x) for x in tj['remux']['from'][1:]]
    else:
        tj['master'] = out_name + '.mkv'
        anonymise(tj, src_name)
    with open(os.path.join(OUT, '%s_%s.json' % ('remux' if remux else 'master', out_name)), 'w', encoding='utf-8',
              newline='\n') as f:
        json.dump({'about': 'made by app-player/tools/make_track_fixtures.py: %s through prepare_film -Auto %s'
                   % (src_name, ' '.join(opts)), 'film': out_name + '.mkv', 'ffprobe': slim, 'tracks_json': tj,
                   'remux': remux},
                  f, ensure_ascii=False, indent=1)
        f.write('\n')
    print('master', out_name)


if __name__ == '__main__':
    main()
