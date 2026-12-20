# SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
# SPDX-License-Identifier: MIT

"""A stand-in for tools/media/spoken_subs.py (media, ADR-0026 point 3) for the player's tests: the same commands
and JSON (voices, sample, render), files of a few bytes instead of audio. FAKE_SPOKEN_FAIL=3 exits 3 (no voice)."""
import json
import os
import sys


def arg(name, default=None):
    a = sys.argv
    return a[a.index(name) + 1] if name in a else default


def summary(out, voice):
    return {'out': out, 'language': arg('--language') or 'ell', 'language_why': 'the file name', 'voice': voice,
            'engine': voice.split('/')[0], 'offline': not voice.startswith(('azure', 'google')), 'bed_stream': 0,
            'bed_why': 'the original', 'cues': 12, 'read': 10, 'not_read': 2, 'sped_up': 3, 'into_gap': 1,
            'shortened': 0, 'did_not_fit': 1, 'role': 'spoken', 'title': 'Εκφωνημένοι υπότιτλοι', 'report': []}


def main():
    cmd = sys.argv[1]
    if os.environ.get('FAKE_SPOKEN_FAIL'):
        print('ERROR: no voice for ell', file=sys.stderr)
        return int(os.environ['FAKE_SPOKEN_FAIL'])
    if cmd == 'voices':
        print('tone        a test voice (always there)')
        print('onecore     Microsoft David (en-US); Microsoft Stefanos (el-GR)')
        print('chatterbox  not installed (tools/media/tts_chatterbox.py)')
        print('azure       a key is set')
        print('google      no key')
        return 0
    voices = [sys.argv[i + 1] for i, a in enumerate(sys.argv) if a == '--voice']
    print('reading the subtitles ...', file=sys.stderr, flush=True)
    if cmd == 'sample':
        outs = []
        for v in voices:
            o = os.path.join(arg('--out'), 'film.sample.%s.mka' % v.replace('/', '_').replace(' ', '_'))
            open(o, 'wb').write(b'sample')
            s = summary(o, v)
            s['sample_start'] = 60.0
            outs.append(s)
        print(json.dumps(outs, ensure_ascii=False))
        return 0
    if cmd == 'render':
        o = arg('--out')
        open(o, 'wb').write(b'render')
        print('spoken: 10 of 12 lines', file=sys.stderr, flush=True)
        print(json.dumps(summary(o, voices[0]), ensure_ascii=False))
        return 0
    return 2


if __name__ == '__main__':
    sys.exit(main())
