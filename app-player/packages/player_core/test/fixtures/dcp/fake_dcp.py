# SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
# SPDX-License-Identifier: MIT

"""A stand-in for tools/media/dcp.py (media, ADR-0027 point 4) for the player's tests: info and convert with the
same JSON (the answers of the real tool on its tiny Interop DCP, next to this file), files of a few bytes instead
of a film. A folder named like *encrypted* is encrypted (exit 4), *vf* a version file without its OV (exit 5 on
convert), *fail* fails while converting (exit 1); FAKE_DCP_STEP (seconds, default 0.02; 0.3 for a folder named like *slow*)
paces the progress."""
import json
import os
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))


def arg(name, default=None):
    a = sys.argv
    return a[a.index(name) + 1] if name in a else default


def out(o):
    print(json.dumps(o, ensure_ascii=False), flush=True)


def main():
    cmd, folder = sys.argv[1], sys.argv[2]
    name = os.path.basename(folder.rstrip('\\/')).lower()
    if 'encrypted' in name:
        print('ENCRYPTED: This DCP is encrypted: its CPL gives a KeyId for 4 asset(s) (picture, sound). Only a cinema '
              'server with a key made for it (a KDM) can play it; the Show Player cannot, and it cannot be converted. Ask '
              'the distributor for an unencrypted DCP of the film (or a ProRes or H.264 file) for the festival.', file=sys.stderr)
        return 4
    if cmd == 'info':
        src = 'info_smpte_vf_alone.json' if 'vf' in name else 'info_interop_estimate.json'
        j = json.load(open(os.path.join(HERE, src), encoding='utf-8'))
        j['folder'] = folder
        if '--estimate' not in sys.argv:
            j.pop('estimate', None)
        out(j)
        return 0
    if cmd == 'convert':
        if 'vf' in name:
            out({'event': 'error', 'code': 5, 'message': 'This DCP is a version file (VF): its OV is not here.'})
            return 5
        dest = arg('--out')
        step = float(os.environ.get('FAKE_DCP_STEP', '0.3' if 'slow' in name else '0.02'))
        out({'event': 'message', 'text': 'DCP: Tiny (Interop, 2 reels, 54 frames at 24 fps, 400x216)'})
        out({'event': 'stage', 'stage': 'hash', 'total': 1000, 'unit': 'bytes'})
        out({'event': 'progress', 'stage': 'hash', 'done': 1000, 'total': 1000, 'percent': 100.0, 'rate': None, 'eta_s': None})
        out({'event': 'stage', 'stage': 'convert', 'total': 54, 'unit': 'frames'})
        for i in range(1, 11):
            time.sleep(step)
            if 'fail' in name and i == 5:
                out({'event': 'error', 'code': 1, 'message': 'the JPEG 2000 decoder stopped at frame 27'})
                return 1
            out({'event': 'progress', 'stage': 'convert', 'done': i * 5, 'total': 54, 'percent': i * 10.0, 'rate': 13.7,
                 'eta_s': (10 - i) * 4.0, 'codec': arg('--codec', 'hevc')})
        base = os.path.splitext(dest)[0]
        open(dest, 'wb').write(b'copy')
        open(base + '.tracks.json', 'w', encoding='utf-8').write('{}')
        subs = os.path.join(os.path.dirname(dest), os.path.basename(base) + '.dcp-subtitles')
        os.makedirs(subs, exist_ok=True)
        srt = os.path.join(subs, os.path.basename(base) + '.gre.srt')
        open(srt, 'w', encoding='utf-8').write('1\n00:00:00,500 --> 00:00:01,500\nΓεια σας\n')
        out({'event': 'done', 'out': dest, 'tracks_json': base + '.tracks.json',
             'subtitles': [{'srt': srt, 'ass': srt[:-4] + '.ass', 'language': 'ell', 'kind': 'subtitle', 'cues': 1}],
             'encoder': 'libx265', 'problems': []})
        return 0
    return 2


if __name__ == '__main__':
    sys.exit(main())
