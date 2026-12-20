# SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
# SPDX-License-Identifier: MIT

"""Tests of rename_film_tracks.py (0.54.2): a Greek film's stored names made again under rules 1.14.

    python -m unittest app-player\\tools\\test_rename_film_tracks.py
"""
import copy
import json
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import rename_film_tracks as rft  # noqa: E402

NM = {
    'venue_in_name': False, 'role_join': ' - ', 'min_name_bytes': 4, 'max_name_bytes': 32, 'no_language_fill': 'UND',
    'name_role_codes': {'original': 'ORIG', 'dub': 'DUB', 'ad': 'AD', 'narration': 'AD', 'me': 'ME', 'hoh': 'CLEAR',
                        'kids': 'KIDS', 'easy': 'EASY', 'commentary': 'COMM', 'spoken': 'SUB'},
    'no_language_codes': {'original': 'ORIG', 'dub': 'DUBBED', 'ad': 'AUDIO DESC', 'narration': 'AUDIO DESC',
                          'me': 'NO SPEECH', 'spoken': 'SUBTITLES'},
}


def _b(slot, name, rest, code, role, **kw):
    b = {'slot': slot, 'usb': [1], 'role': role, 'name': name, 'program_info': 'x', 'el': '',
         'naming': {'code': code, 'role_code': '', 'name_rest': rest, 'name_1_3': 'Cinema ' + slot}}
    b.update(kw)
    return b


def _show():
    return {'format': 'x', 'items': [
        {'id': 'a', 'title': 'Episode 02', 'film_tracks': {'confirmed': True, 'read_by': 'player', 'broadcasts': [
            _b('INT', 'EcoFrames EL', 'EL', 'EL', 'original'),
            _b('EL', 'EcoFrames EL 2', 'EL 2', 'EL', 'original'),
            _b('AD', 'EcoFrames EL AD', 'EL AD', 'EL', 'narration'),
            _b('KIDS', 'EcoFrames EL 3', 'EL 3', 'EL', 'original', how='filled from INT', status='missing'),
            _b('V5', 'EcoFrames EN', 'EN', 'EN', 'dub', auracast=False, phone=1),
            {'slot': 'V6', 'usb': [6], 'role': 'hoh', 'name': 'My own words', 'program_info': 'y', 'el': ''},
            _b('V7', 'Cinema HI', 'HI', None, 'hoh'),
            _b('V8', 'Cinema AD', 'AD', None, 'ad'),
        ]}},
        {'id': 'b', 'title': 'Slides'},
    ]}


class RenameTest(unittest.TestCase):
    def test_names_of_a_greek_film(self):
        root = _show()
        out = rft.rename_show(root, NM)
        bs = root['items'][0]['film_tracks']['broadcasts']
        self.assertEqual([b['name'] for b in bs],
                         ['EL - ORIG', 'EL - ORIG 2', 'EL - AD', 'EL - ORIG 3', 'EN - DUB', 'My own words', 'CLEAR', 'AUDIO DESC'])
        self.assertEqual(bs[2]['naming']['name_rest'], 'EL - AD')
        self.assertEqual(bs[2]['naming']['role_code'], 'AD')
        self.assertEqual(bs[3]['naming']['role_code'], 'ORIG', 'filled: the original\'s word')
        self.assertNotIn('naming', bs[5], 'a typed name stays')
        self.assertEqual(out[0][0], 'Episode 02')
        self.assertEqual(len(out[0][1]), 7)
        self.assertEqual(len(out), 1, 'an item without a record is not listed')

    def test_only_names_change(self):
        root = _show()
        before = copy.deepcopy(root)
        rft.rename_show(root, NM)
        for b0, b1 in zip(before['items'][0]['film_tracks']['broadcasts'], root['items'][0]['film_tracks']['broadcasts']):
            strip = lambda b: {k: ({kk: vv for kk, vv in v.items() if kk not in ('name_rest', 'role_code')} if k == 'naming' else v)
                               for k, v in b.items() if k != 'name'}
            self.assertEqual(strip(b0), strip(b1))
        self.assertEqual(before['items'][1], root['items'][1])

    def test_again_changes_nothing(self):
        root = _show()
        rft.rename_show(root, NM)
        self.assertEqual(rft.rename_show(root, NM), [('Episode 02', [])])

    def test_dry_run_then_write(self):
        d = tempfile.mkdtemp()
        show, rules = os.path.join(d, 's.show.json'), os.path.join(d, 'rules.json')
        text = rft.encode(_show())
        with open(show, 'w', encoding='utf-8', newline='') as f:
            f.write(text)
        with open(rules, 'w', encoding='utf-8') as f:
            json.dump({'naming': NM}, f)
        self.assertEqual(rft.main([show, '--rules', rules]), 0)
        with open(show, encoding='utf-8', newline='') as f:
            self.assertEqual(f.read(), text, 'a dry run writes nothing')
        self.assertEqual(rft.main([show, '--rules', rules, '--write']), 0)
        with open(show, encoding='utf-8', newline='') as f:
            self.assertIn('"name": "EL - ORIG"', f.read())
        with open(show, 'w', encoding='utf-8-sig', newline='') as f:
            f.write(text)
        with open(rules, 'w', encoding='utf-8-sig') as f:
            json.dump({'naming': NM}, f)
        self.assertEqual(rft.main([show, '--rules', rules, '--write']), 1, 'rules with a BOM read; a show file with one not written')
        with open(rules, 'w', encoding='utf-8') as f:
            json.dump({'naming': {**NM, 'venue_in_name': True}}, f)
        self.assertEqual(rft.main([show, '--rules', rules]), 2, 'rules before 1.14: nothing to do')


if __name__ == '__main__':
    unittest.main()
