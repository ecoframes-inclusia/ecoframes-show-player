# SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
# SPDX-License-Identifier: MIT

"""Makes a show file's stored film names again under media's rules 1.14 (0.54.2, our naming rule of
2026-11-13: "<LANG> - <ROLE>", no venue word), without the screens: for every item's `film_tracks` record, each
broadcast whose name the rules made (its `naming.name_rest` ends the name; a typed name has none and stays) gets the
name tracks.py `name_versions` gives under venue_in_name false: its stored language code (`naming.code`) and the role
word of its track's role (`name_role_codes`; without a language `no_language_codes`, `no_language_fill` in front of a
word under min_name_bytes); a -FillMissing broadcast (`how: filled from INT`) the original's whole name; ' 2', ' 3'
for a name taken in the same film. Only `name`, `naming.name_rest` and `naming.role_code` change.

Dry run by default (prints old -> new per film); --write saves the file (atomically, the player's JSON layout).

    python app-player\\tools\\rename_film_tracks.py <show.json> [--write]
        [--rules tools\\media\\tracks_rules.json]

The UI way is the same per film: Sound and languages, Check film.
"""
import argparse
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.normpath(os.path.join(HERE, '..', '..'))
RULES = os.path.join(REPO, 'tools', 'media', 'tracks_rules.json')
SLOT_ROLE = {'INT': 'original', 'EL': 'dub', 'AD': 'ad', 'KIDS': 'kids'}


def utf8_cut(text, n):
    b = (text or '').encode('utf-8')[:max(n, 0)]
    return b.decode('utf-8', 'ignore')


def name_roled(code, word, k, nm, slot):
    """tracks.py _name_roled."""
    sep = nm.get('role_join', ' - ')
    base = (code + (sep + word if word else '')) if code else (word or slot)
    fill = nm.get('no_language_fill')
    if not code and fill and len(base.encode('utf-8')) < nm.get('min_name_bytes', 4):
        base = fill + sep + base
    tail = (' %d' % k) if k else ''
    return utf8_cut(base, nm.get('max_name_bytes', 32) - len(tail.encode('utf-8'))) + tail


def _rules_made(b):
    naming = b.get('naming')
    name = b.get('name')
    rest = naming.get('name_rest') if isinstance(naming, dict) else None
    return isinstance(name, str) and isinstance(rest, str) and rest != '' and name.endswith(rest) and b.get('silent') is not True


def _filled(b):
    return b.get('how') == 'filled from INT' or b.get('status') == 'missing'


def rename_record(rec, nm):
    """The record's broadcasts renamed in place; returns [(slot, old, new)] of the names that change."""
    bs = [b for b in (rec.get('broadcasts') or []) if isinstance(b, dict)]
    rw = nm.get('name_role_codes', {})
    nolang = nm.get('no_language_codes', {})
    first = next((b for b in bs if b.get('slot') == 'INT'), bs[0] if bs else None)
    words = {}       # id(b) -> (code, word)
    for b in bs:
        if not _rules_made(b) or _filled(b):
            continue
        naming = b['naming']
        role = b.get('role') if b.get('role') not in (None, '', 'unknown') else SLOT_ROLE.get(b.get('slot'), 'original')
        role = 'ad' if role == 'narration' else role
        code = naming.get('code') or None
        word = rw.get(role, role.upper())
        if not code:
            word = nolang.get(role) or word
        words[id(b)] = (code, word)
    taken, changes = set(), []
    for b in bs:
        if not _rules_made(b):
            continue
        if _filled(b):
            if first is None or id(first) not in words:
                continue
            code, word = words[id(first)]
        elif id(b) in words:
            code, word = words[id(b)]
        else:
            continue
        name, k = name_roled(code, word, 0, nm, b.get('slot', '')), 2
        while name in taken:
            name = name_roled(code, word, k, nm, b.get('slot', ''))
            k += 1
        taken.add(name)
        if name != b['name']:
            changes.append((b.get('slot', '?'), b['name'], name))
        b['name'] = name
        b['naming']['name_rest'] = name
        b['naming']['role_code'] = word
    return changes


def rename_show(root, nm):
    """Every item's record renamed in place; returns [(item title or id, [(slot, old, new)])]."""
    out = []
    for it in root.get('items') or []:
        rec = it.get('film_tracks') if isinstance(it, dict) else None
        if isinstance(rec, dict):
            ch = rename_record(rec, nm)
            out.append((it.get('title') or it.get('id') or it.get('path') or '?', ch))
    return out


def encode(root):
    """The player's layout (ShowFile.encodeRaw: two spaces, UTF-8 as it is, a newline at the end)."""
    return json.dumps(root, indent=2, ensure_ascii=False) + '\n'


def main(argv=None):
    ap = argparse.ArgumentParser(description='Make a show file\'s film names again under rules 1.14 ("<LANG> - <ROLE>").')
    ap.add_argument('show')
    ap.add_argument('--rules', default=RULES)
    ap.add_argument('--write', action='store_true', help='save the file (default: only show what would change)')
    a = ap.parse_args(argv)
    if hasattr(sys.stdout, 'reconfigure'):
        sys.stdout.reconfigure(encoding='utf-8')    # Greek titles also under python -I (PYTHONIOENCODING ignored)
    with open(a.rules, encoding='utf-8-sig') as f:  # a rules file saved with a BOM too
        nm = json.load(f).get('naming') or {}
    if nm.get('venue_in_name', True) is not False:
        print('%s: naming.venue_in_name is not false (rules before 1.14): nothing to do' % a.rules)
        return 2
    with open(a.show, encoding='utf-8-sig', newline='') as f:
        text = f.read()
    root = json.loads(text)
    with open(a.show, 'rb') as f:
        bom = f.read(3) == b'\xef\xbb\xbf'
    same_layout = not bom and encode(root) == text
    result = rename_show(root, nm)
    n = 0
    for title, ch in result:
        print('%s:' % title)
        for slot, old, new in ch:
            print('  %-5s %-28s -> %s' % (slot, old, new))
        if not ch:
            print('  (no change)')
        n += len(ch)
    print('%d name(s) change in %d film(s)' % (n, len(result)))
    if not a.write or n == 0:
        if n:
            print('dry run: --write saves them')
        return 0
    if not same_layout:
        print('the file is not in the player\'s JSON layout (written by hand or another tool): not written')
        return 1
    tmp = a.show + '.rename.tmp'
    with open(tmp, 'w', encoding='utf-8', newline='') as f:
        f.write(encode(root))
    os.replace(tmp, a.show)
    print('written: %s' % a.show)
    return 0


if __name__ == '__main__':
    sys.exit(main())
