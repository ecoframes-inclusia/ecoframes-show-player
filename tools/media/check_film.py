# SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
# SPDX-License-Identifier: MIT

"""Check a film file against the EcoFrames delivery specification v1.2 (for film makers and editors).

    python check_film.py Title_Year.mkv                      the report, in Greek and English
    python check_film.py Title_Year.mkv --lang en            English only (--lang el: Greek only)
    python check_film.py Title_Year.mkv --loudness           also each track's loudness against the specification
    python check_film.py Title_Year.mkv --no-loudness        skip the loudness of the versions (faster)
    python check_film.py Title_Year.mkv --json               the full result, for tools
    python check_film.py Title_Year.mkv --venue Aegean --festival-language eng   the names the hub will use

Every version's loudness as the listeners hear it (EBU R128, its mono) is measured by default (one pass over
the file): a version much louder or quieter than the original is pointed out. The file's size and each audio
track's are reported (mkvmerge's statistics tags, the stream's bit rate, else its packets).

Needs Python 3.8 or newer and FFmpeg (ffprobe and ffmpeg on the PATH, or --ffprobe/--ffmpeg PATH), and
the files tracks.py, sound.py and tracks_rules.json next to this one. It reads the file only.
Exit code: 0 = ready to send, 1 = please fix the points marked X, 2 = the file could not be read.
"""
import json
import os
import re
import subprocess
import sys
import unicodedata

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import sound  # noqa: E402  (decode options: AC-3 without Dolby DRC)

ROLE = {
    'original': ('Πρωτότυπη εκδοχή', 'Original version'),
    'dub': ('Μεταγλώττιση', 'Dub'),
    'ad': ('Ακουστική περιγραφή', 'Audio description'),
    'hoh': ('Για βαρήκοους (καθαρός διάλογος)', 'Hard of hearing (clear dialogue)'),
    'kids': ('Παιδική εκδοχή', 'Kids version'),
    'easy': ('Εύληπτη εκδοχή', 'Easy to understand'),
    'easy_ad': ('Εύληπτη εκδοχή με ακουστική περιγραφή', 'Easy to understand, with audio description'),
    'commentary': ('Σχολιασμός', 'Commentary'),
    'spoken': ('Εκφωνημένοι υπότιτλοι', 'Spoken subtitles'),
    'me': ('Μουσική και εφέ (M&E, χωρίς διάλογο)', 'Music and effects (M&E, no dialogue)'),
    'narration': ('Μόνο η αφήγηση της ακουστικής περιγραφής', 'AD narration only'),
    'unknown': ('Άγνωστο', 'Unknown'),
}
KIND = {'full': ('πλήρεις', 'full'), 'sdh': ('SDH (κωφοί, βαρήκοοι)', 'SDH (deaf, hard of hearing)'),
        'forced': ('forced (μόνο ξενόγλωσσα)', 'forced (foreign parts only)'),
        'ad': ('κείμενο ακουστικής περιγραφής', 'audio-description text'),
        'easy': ('εύκολη γλώσσα', 'easy language'),
        'easy_ad': ('εύκολη γλώσσα, κείμενο ακουστικής περιγραφής', 'easy language, audio-description text'),
        'reader': ('κείμενο για τις φωνές του αναγνώστη (ένας ομιλητής ανά υπότιτλο)', 'reader text (one speaker per cue, for the phone voices)'),
        'easy_reader': ('εύκολη γλώσσα, κείμενο για τις φωνές του αναγνώστη', 'easy language, reader text (for the phone voices)')}


# The header names the version of the delivery SPECIFICATION (EcoFrames, October 2026), not tracks_rules.json's version
# (the rules change more often; their version is in the plan and in --json as 'rules').
SPEC_VERSION = '1.2'


def _names(detail, n=8):
    shown = ', '.join(str(x) for x in detail[:n])
    return shown + (', ... (+%d)' % (len(detail) - n) if len(detail) > n else '')


def reader_report(R, s):
    """Rules 1.16: the reader text and its voices map (tracks.reader_pair_check), one line per finding."""
    rd = s.get('reader') or {}
    P = {x['code']: x for x in rd.get('problems', [])}
    vf = os.path.basename(rd['voices_file']) if rd.get('voices_file') else None
    if vf and rd.get('ok'):
        R.add('χάρτης φωνών %s: %d ομιλητές σε %d υπότιτλους, όλοι με φωνή%s' % (
                  vf, len(rd['speakers']), rd['cues'], (' (%d από το "*")' % len(rd['fallback'])) if rd['fallback'] else ''),
              'voices map %s: %d speakers in %d cues, every one with a voice%s' % (
                  vf, len(rd['speakers']), rd['cues'], (" (%d through '*')" % len(rd['fallback'])) if rd['fallback'] else ''), 'v', 6)
    if 'voices_missing' in P:
        R.add('δεν υπάρχει αρχείο φωνών (.voices.json) δίπλα στο κείμενο ανάγνωσης: θα χρησιμοποιηθούν οι προεπιλεγμένες φωνές',
              'no voices file (.voices.json) beside the reader text: the default voices will be used', '!', 6)
    if 'voices_unreadable' in P:
        R.add('το %s δεν διαβάζεται: %s' % (vf, P['voices_unreadable']['detail']),
              '%s cannot be read: %s' % (vf, P['voices_unreadable']['detail']), 'X', 6)
    if 'voices_version' in P:
        R.add('το %s: άγνωστη έκδοση (%s)' % (vf, P['voices_version']['detail']),
              '%s: unknown version (%s)' % (vf, P['voices_version']['detail']), '!', 6)
    if 'voices_film_id' in P:
        R.add('το %s είναι για άλλη ταινία (%s)' % (vf, P['voices_film_id']['detail']),
              '%s is for another film (%s)' % (vf, P['voices_film_id']['detail']), '!', 6)
    if 'cue_no_label' in P:
        d = P['cue_no_label']['detail']
        R.add('%d από %d υπότιτλους χωρίς "Όνομα: κείμενο" (υπότιτλοι %s)' % (len(d), rd['cues'], _names(d)),
              '%d of %d cues without "Name: text" (cues %s)' % (len(d), rd['cues'], _names(d)), '!', 6)
    if 'cue_many_speakers' in P:
        d = P['cue_many_speakers']['detail']
        R.add('%d υπότιτλοι με περισσότερους από έναν ομιλητές (υπότιτλοι %s): ένας ομιλητής ανά υπότιτλο' % (len(d), _names(d)),
              '%d cues with more than one speaker (cues %s): one speaker per cue' % (len(d), _names(d)), '!', 6)
    if 'name_unmapped' in P:
        d = P['name_unmapped']['detail']
        R.add('ονόματα χωρίς φωνή στο %s και χωρίς "*": %s' % (vf, _names(d)),
              "names with no voice in %s and no '*' entry: %s" % (vf, _names(d)), 'X', 6)
    if 'gender_bad' in P:
        d = P['gender_bad']['detail']
        R.add('φύλο εκτός F / M / N: %s' % _names(['%s=%s' % (n, g) for n, g in d]),
              'gender other than F / M / N: %s' % _names(['%s=%s' % (n, g) for n, g in d]), 'X', 6)
    if 'voice_bad' in P:
        d = P['voice_bad']['detail']
        R.add('φωνή εκτός 1-5 ή χωρίς αριθμό: %s' % _names(['%s=%s' % (n, v) for n, v in d]),
              'voice outside 1-5 or without a number: %s' % _names(['%s=%s' % (n, v) for n, v in d]), 'X', 6)
    if 'narrator_many' in P:
        R.add('περισσότεροι από ένας αφηγητές: %s' % _names(P['narrator_many']['detail']),
              'more than one narrator: %s' % _names(P['narrator_many']['detail']), 'X', 6)
    if 'narrator_shared' in P:
        d = P['narrator_shared']['detail']
        R.add('η φωνή του αφηγητή (%s) μοιράζεται με: %s' % (d[0], _names(d[1:])),
              "the narrator's voice (%s) is shared with: %s" % (d[0], _names(d[1:])), 'X', 6)


def version_name(v, venue='Cinema'):
    return (v.get('broadcast') or {}).get('name') or ('ORIG' if v['slot'] == 'INT' else v['slot'])    # rules 1.14: no venue word


def version_where(R, v):
    if v['auracast']:
        return R.t('Auracast και κινητά', 'Auracast and phones')
    return R.t('μόνο κινητά', 'phones only')
PI_FROM = {'title': (' (ο τίτλος του κομματιού)', " (the track's own title)"),
           'festival': (' (στη γλώσσα του φεστιβάλ)', " (in the festival's language)"),
           'filled': (' (η πρωτότυπη)', ' (the original)')}
FOREIGN_SHOWN = 30          # rules 1.12: the cue numbers listed, then '... (+N)'
FLAG_FOR = {'original': 'original', 'dub': 'dub', 'ad': 'visual_impaired', 'hoh': 'hearing_impaired', 'easy_ad': 'visual_impaired'}
KEYWORD_FOR = {'kids': ('Παιδικό', 'Kids'), 'easy': ('Εύληπτη', 'Easy'), 'easy_ad': ('Εύληπτη', 'Easy')}
KEYWORD_ALSO = {'easy': ('Εύκολη',), 'easy_ad': ('Εύκολη',)}     # rules 1.15: Describa's «Εύκολη Γλώσσα» is as good as 'Easy'


class Report:
    def __init__(self, lang):
        self.lang = lang
        self.lines = []
        self.errors = 0
        self.warnings = 0

    def t(self, el, en):
        if self.lang == 'el':
            return el
        if self.lang == 'en':
            return en
        return '%s / %s' % (el, en) if el != en else el

    def add(self, el, en='', mark=' ', indent=2):
        if mark == 'X':
            self.errors += 1
        if mark == '!':
            self.warnings += 1
        self.lines.append('%s%s %s' % (' ' * indent, mark, self.t(el, en or el)))

    def head(self, el, en):
        self.lines.append('')
        # Greek capitals carry no accents (ΑΡΧΕΙΟ, not ΑΡΧΕΊΟ).
        t = ''.join(c for c in unicodedata.normalize('NFD', self.t(el, en)) if not unicodedata.combining(c))
        self.lines.append(unicodedata.normalize('NFC', t.upper()))


def lang_name(rules, code, el=True):
    e = rules.lang_entry(code)
    if not code:
        return '?'
    return '%s (%s)' % (e.get('el' if el else 'en', code), code)


def shown_language(t):
    """'por', or 'por (pt-BR)' with the regional variant (rules 1.3)."""
    if not t['language']:
        return '?'
    return '%s (%s)' % (t['language'], t['language_variant']) if t.get('language_variant') else t['language']


def weak_language(R, rules, container, t):
    """A language that rests only on a tag the container also writes for 'no language' (MOV's eng)."""
    if t['language'] and t['language_confidence'] < rules.likely and rules.weak_tag(container, t['language']):
        R.add('γλώσσα %s: σε MOV σημαίνει και «χωρίς γλώσσα» (κωδικός 0 του QuickTime)· επιβεβαιώστε τη στο φύλλο κομματιών'
              % t['language'],
              'language %s: in MOV it also means "no language" (QuickTime\'s code 0); please confirm it in the track sheet'
              % t['language'], '?', 6)


def loudness(ffmpeg, path, stream):
    r = subprocess.run([ffmpeg, '-hide_banner', '-nostdin', '-nostats'] + sound.input_args(path) + ['-map', '0:a:%d' % stream,
                        '-af', 'ebur128=peak=true', '-f', 'null', '-'], capture_output=True)
    log = r.stderr.decode('utf-8', 'replace')
    i = re.findall(r'I:\s+(-?[\d.]+) LUFS', log)
    p = re.findall(r'Peak:\s+(-?[\d.]+|-inf) dBFS', log)
    if not i:
        return None, None
    return float(i[-1]), (float(p[-1]) if p and p[-1] != '-inf' else None)


# A WavPack 24-bit master's share of 24-bit PCM per channel of film sound (measured on the D: test set,
# docs/research/media-film-tracks.md section 14); silent channels cost almost nothing.
WAVPACK_SHARE = 0.57


def master_estimate(plan, duration):
    """(versions, channels, WavPack bytes, 24-bit PCM bytes) of the mono8 or mono16 master the film's versions
    would need (the decided ones and the recognised ones without room), or None without a duration."""
    if not duration:
        return None
    n = len([v for v in plan['versions'] if v['use'] and v.get('priority') != 'filled' and not v.get('same_as')])
    n += len([u for u in plan['unplaced'] if u.get('role') not in (None, 'unknown')])
    n = max(1, min(n, 16))
    ch = 8 if n <= 8 else 16
    pcm = int(duration * 48000 * 3 * ch)
    return n, ch, int(duration * 48000 * 3 * n * WAVPACK_SHARE), pcm


def run(rec, film, audio=(), subs=(), sidecars=True, lang='both', as_json=False, measure_loudness=True,
        hall=None, spec_loudness=False, venue=None, festival=None):
    """measure_loudness: every version's loudness as heard (default); spec_loudness: also each track's own
    loudness against the specification's -23 LUFS (--loudness)."""
    import tracks
    rules = rec.rules
    try:
        res = rec.recognise(film, audio, subs, sidecars)
    except Exception as e:  # noqa: BLE001 - a film maker's tool: say what failed, briefly
        print('ERROR: %s cannot be read: %s' % (film, e))
        return 2
    # What the hub can carry: up to eight versions (ADR-0019), four of them on Auracast.
    plan = tracks.make_plan(res, rules, 8, layout='mono8', hall=hall, venue=venue, festival=festival)
    if measure_loudness and rec.ffmpeg:
        tracks.measure_loudness(plan, rules, rec.ffmpeg)
    where = {}
    for s in plan['versions']:
        if s['track'] and s['priority'] != 'filled' and not s.get('same_as'):
            where[(s['track']['input'], s['track']['stream'], s['track'].get('channel'))] = s
    R = Report(lang)
    R.lines.append(R.t('EcoFrames Inclusia: έλεγχος αρχείου ταινίας', 'EcoFrames Inclusia: film file check'))
    R.lines.append(R.t('Προδιαγραφές παράδοσης ταινίας v' + SPEC_VERSION, 'Film delivery specification v' + SPEC_VERSION))
    R.lines.append(os.path.basename(film))

    # 1. Container.
    R.head('1. Αρχείο', '1. File')
    c = res['container']
    if c == 'mkv':
        R.add('Matroska (.mkv): η προτιμώμενη μορφή', 'Matroska (.mkv): the preferred container', 'v')
    elif c == 'mp4':
        R.add('MP4: αποδεκτό, αλλά χάνει τα ονόματα των κομματιών· στείλτε και το φύλλο κομματιών (ενότητα 7)',
              'MP4: acceptable, but it loses the track names; please send the track sheet too (section 7)', '!')
    elif c == 'mov':
        R.add('MOV: παρακαλούμε όχι· χάνονται ονόματα, σημάνσεις και οι γλώσσες μετά το πρώτο κομμάτι. Στείλτε MKV',
              'MOV: please avoid; names, flags and the languages after the first track are lost. Please send MKV', 'X')
    else:
        R.add('Μορφή %s: στείλτε Matroska (.mkv) ή MP4' % c, 'Container %s: please send Matroska (.mkv) or MP4' % c, '!')
    if not res['video']:
        R.add('Δεν βρέθηκε εικόνα στο αρχείο', 'No video in the file', 'X')
    sizes = None
    try:
        sizes = tracks.file_sizes(rec.ffprobe, film)
    except Exception:  # noqa: BLE001 - sizes are a remark, never a reason to fail
        pass
    if sizes:
        by_type = {}
        for st in sizes['streams']:
            by_type.setdefault(st['type'], []).append(st['bytes'] or 0)
        hs = tracks.human_size
        parts_el = ['εικόνα %s' % hs(sum(by_type.get('video', []))), 'ήχος %d κομμάτια %s' % (len(by_type.get('audio', [])), hs(sum(by_type.get('audio', []))))]
        parts_en = ['video %s' % hs(sum(by_type.get('video', []))), 'audio %d tracks %s' % (len(by_type.get('audio', [])), hs(sum(by_type.get('audio', []))))]
        if by_type.get('subtitle'):
            parts_el.append('υπότιτλοι %s' % hs(sum(by_type['subtitle'])))
            parts_en.append('subtitles %s' % hs(sum(by_type['subtitle'])))
        R.add('μέγεθος %s (%s)' % (hs(sizes['bytes']), ', '.join(parts_el)), 'size %s (%s)' % (hs(sizes['bytes']), ', '.join(parts_en)), ' ')
    base = os.path.splitext(os.path.basename(film))[0]
    bases = tracks.owner_bases(film, rules)[1]
    if len(bases) > 1:
        # Rules 1.15: our master (FINAL\<film_id>.master.mkv) is named by its film id, which should be Title_Year.
        if not re.fullmatch(r'[^_\s]+(?:[^_]*)_\d{4}', bases[-1]):
            R.add('Όνομα αρχείου: προτείνεται <κωδικός_ταινίας>.master.mkv, με κωδικό τη μορφή Τίτλος_Έτος',
                  'File name: <film_id>.master.mkv is recommended, the film id as Title_Year', '!')
    elif not re.fullmatch(r'[^_\s]+(?:[^_]*)_\d{4}', base):
        R.add('Όνομα αρχείου: προτείνεται Τίτλος_Έτος.mkv', 'File name: Title_Year.mkv is recommended', '!')

    # 3/4. Audio tracks.
    R.head('2. Κομμάτια ήχου (ενότητες 3-5)', '2. Audio tracks (sections 3-5)')
    if not res['audio']:
        R.add('Δεν υπάρχει ήχος', 'No audio track', 'X')
    for a in res['audio']:
        tg = a['tags']
        flags = ','.join(a['flags']) or '-'
        lossy = c in ('mp4', 'mov')     # names (and in MOV flags) cannot survive: the track sheet says it
        mark = {'sure': 'v', 'likely': '?', 'guess': '?', 'unknown': 'X', 'conflict': 'X'}[a['status']]
        R.lines.append('  %s %s: %s, %s %s, %s ch, %s Hz, "%s" [%s]' % (
            mark, a['label'], R.t(*ROLE[a['role']]), R.t('γλώσσα', 'language'),
            shown_language(a), a['channels'], a['sample_rate'], tg.get('title', ''), flags))
        if mark == 'X':
            R.errors += 1
        size = next((st for st in (sizes or {}).get('streams', []) if a['input'] == 0 and st['index'] == a['index']), None)
        if size and size['bytes'] and not a.get('channel'):
            kbps = size['bytes'] * 8 / 1000 / res['duration'] if res['duration'] else None
            R.add('μέγεθος %s (%s%s)' % (tracks.human_size(size['bytes']), a['codec'], ', %.0f kbit/s' % kbps if kbps else ''),
                  'size %s (%s%s)' % (tracks.human_size(size['bytes']), a['codec'], ', %.0f kbit/s' % kbps if kbps else ''), ' ', 6)
        slot = where.get((a['input'], a['stream'], a.get('channel')))
        if slot:
            R.add('θα παίζει στο %s (%s)' % (version_name(slot), version_where(Report('el'), slot)),
                  'will play on %s (%s)' % (version_name(slot), version_where(Report('en'), slot)), '>', 6)
            lo = slot.get('loudness') or {}
            if lo.get('lufs') is not None:
                g = lo.get('gain_to_film_db') or 0.0
                big = abs(g) > 3 and a['role'] != 'original'
                tl = tracks._num(rules.r['loudness']['target_lufs'])
                R.add('ένταση όπως ακούγεται %.1f LUFS%s' % (lo['lufs'], '' if a['role'] == 'original' else
                      ', %+.1f dB ως την πρωτότυπη%s' % (g, ': την εξισώνουμε· μιξάρετε κάθε εκδοχή στο ίδιο επίπεδο (%s LUFS)' % tl
                                                         if big else '')),
                      'loudness as heard %.1f LUFS%s' % (lo['lufs'], '' if a['role'] == 'original' else
                      ', %+.1f dB to the original%s' % (g, ': we even it out; please mix every version at the same level (%s LUFS)' % tl
                                                        if big else '')),
                      '!' if big else '>', 6)
        else:
            why = next((u.get('reason') for u in plan['unplaced'] if u['label'] == a['label']), None)
            R.add('δεν μπαίνει στις εκδοχές του Inclusia Hub%s' % ((' (%s)' % why) if why else ''),
                  'not one of the Inclusia Hub\'s versions%s' % ((' (%s)' % why) if why else ''), '>', 6)
        if a.get('cinema'):
            R.add('κινηματογραφική διάταξη (%s): κανάλια 1-6 η μίξη 5.1, κανάλι 7 HI (%s), κανάλι 8 VI-N (%s)· τα χωρίζουμε'
                  % (a['cinema']['why'], a['cinema']['ch7'], a['cinema']['ch8']),
                  'cinema layout (%s): channels 1-6 the 5.1 mix, channel 7 HI (%s), channel 8 VI-N (%s); we split them'
                  % (a['cinema']['why'], a['cinema']['ch7'], a['cinema']['ch8']), '>', 6)
        if a['status'] in ('likely', 'guess'):
            R.add('αναγνωρίστηκε μόνο από: %s' % '; '.join(a['reasons']), 'recognised only from: %s' % '; '.join(a['reasons']), '?', 6)
        if a['status'] == 'unknown' and not a.get('layout_split'):
            R.add('δεν ξέρουμε τι είναι: βάλτε γλώσσα, όνομα και σήμανση (ενότητα 4)',
                  'we cannot tell what it is: please set its language, name and flag (section 4)', ' ', 6)
        for cf in a['conflicts']:
            R.add('αντίφαση: ' + cf, 'conflict: ' + cf, 'X', 6)
        if not a['language'] and a['role'] not in ('unknown', 'me') and not a.get('layout_split'):
            R.add('λείπει η γλώσσα (ISO 639-2, π.χ. ell, eng· ποτέ und)', 'language missing (ISO 639-2, e.g. ell, eng; never und)', 'X', 6)
        weak_language(R, rules, c, a)
        if a.get('channel'):
            # One channel of a cinema track: no flags or names of its own.
            if a.get('stem'):
                R.add('φωνή μόνο: τη μιξάρουμε πάνω στην πρωτότυπη (ducking)', 'voice only: we mix it over the original (ducking)', '>', 6)
            continue
        need = FLAG_FOR.get(a['role'])
        if need == 'original' and lossy:
            need = None                  # MP4 and MOV do not keep it
        if need and a['status'] != 'unknown' and need not in a['flags']:
            R.add('λείπει η σήμανση %s' % need, 'flag %s missing' % need, 'X' if a['role'] in ('ad', 'hoh', 'easy_ad') and c != 'mov' else '!', 6)
        if a['role'] == 'original' and 'default' not in a['flags']:
            R.add('η πρωτότυπη χρειάζεται και τη σήμανση default', 'the original needs the default flag too', '!', 6)
        if a['role'] != 'original' and 'default' in a['flags']:
            R.add('η σήμανση default μόνο στην πρωτότυπη', 'the default flag belongs on the original only', '!', 6)
        kw = KEYWORD_FOR.get(a['role'])
        if kw and not any(k.lower() in (tg.get('title') or '').lower() for k in kw + KEYWORD_ALSO.get(a['role'], ())):
            if lossy:
                R.add('το %s χάνει τα ονόματα: γράψτε στο φύλλο κομματιών ότι είναι %s' % (c.upper(), ROLE[a['role']][0]),
                      '%s loses the names: say in the track sheet that this is the %s' % (c.upper(), ROLE[a['role']][1].lower()), '!', 6)
            else:
                R.add('το όνομα πρέπει να περιέχει %s ή %s' % kw, 'the name must contain %s or %s' % (kw[1], kw[0]), 'X', 6)
        if (a['channels'] or 0) > 2 and not a.get('layout_split'):
            R.add('%d κανάλια: στείλτε και στερεοφωνική μίξη αυτής της εκδοχής' % a['channels'],
                  '%d channels: please also deliver a stereo downmix of this version' % a['channels'], '!', 6)
        if a['sample_rate'] and a['sample_rate'] != 48000:
            R.add('%d Hz: ζητάμε 48 kHz' % a['sample_rate'], '%d Hz: 48 kHz please' % a['sample_rate'], '!', 6)
        if res['duration'] and a['duration'] and abs(a['duration'] - res['duration']) > 2:
            R.add('διάρκεια %.0f s, η ταινία %.0f s: κάθε κομμάτι όσο η εικόνα' % (a['duration'], res['duration']),
                  'length %.0f s, the film %.0f s: every track as long as the picture' % (a['duration'], res['duration']), '!', 6)
        if (a.get('sound') or {}).get('stem'):
            R.add('φωνή μόνο (χωρίς τον ήχο της ταινίας): τη μιξάρουμε εμείς· προτιμάμε την πλήρη μίξη (ενότητα 5)',
                  'voice only (without the film\'s sound): we mix it ourselves; the full mix is preferred (section 5)', '!', 6)
        if spec_loudness and rec.ffmpeg:
            i, p = loudness(rec.ffmpeg, a['file'], a['stream'])
            if i is not None:
                lc = rules.r['loudness']
                ok = abs(i - lc['target_lufs']) <= 1 and (p is None or p <= lc['true_peak_dbtp'])
                tl, tp = tracks._num(lc['target_lufs']), tracks._num(lc['true_peak_dbtp'])
                R.add('ένταση %.1f LUFS, κορυφή %s dBTP (ζητάμε %s LUFS ±1, ≤ %s dBTP)' % (i, p, tl, tp),
                      'loudness %.1f LUFS, peak %s dBTP (wanted %s LUFS +-1, <= %s dBTP)' % (i, p, tl, tp), 'v' if ok else '!', 6)
    for cf in res['conflicts']:
        R.add('αντίφαση στο αρχείο: ' + cf, 'conflict in the file: ' + cf, 'X')
    if c == 'mov' and any(a['language'] is None for a in res['audio']):
        R.add('σε MOV τα ελληνικά σημαίνονται gre (το ell χάνεται)', 'in MOV, Greek must be tagged gre (ell is lost)', '!')

    # What the hub will carry, and what is missing.
    R.head('3. Τι θα κάνουμε με τον ήχο', '3. What we will do with the sound')
    lc = plan.get('loudness') or {}
    if lc.get('film_gain_db') is not None:
        tl = tracks._num(lc['target_lufs'])
        # Each language is formatted on its own: R.t() with --lang both joins them, which a later % would break.
        sd = lc.get('film_gain_short_db')
        short_el = ', %.1f dB κάτω από τα %s LUFS: οι κορυφές δεν αφήνουν περιθώριο (χωρίς limiter)' % (sd, tl) if sd else ''
        short_en = ', %.1f dB short of %s LUFS: the peaks leave no more room (no limiter)' % (sd, tl) if sd else ''
        R.add('το επίπεδο της ταινίας: %+.1f dB σε όλες τις εκδοχές, ως τα %s LUFS (ενσωματωμένη, ≤ %s dBTP)%s' % (
                  lc['film_gain_db'], tl, tracks._num(lc['true_peak_dbtp']), short_el),
              "the film's level: %+.1f dB on every version, to %s LUFS (integrated, <= %s dBTP)%s" % (
                  lc['film_gain_db'], tl, tracks._num(lc['true_peak_dbtp']), short_en),
              '!' if lc.get('film_gain_short_db') else '>')
    for s in plan['versions']:
        name = version_name(s, plan['naming']['venue'])
        if s['track']:
            r = ROLE[s['track']['role']]
            st = {'ok': 'v', 'fallback': '!', 'proposal': '?', 'guess': '?', 'conflict': 'X'}[s['status']]
            # Per language, like the line above: an R.t() inside R.add() would print both languages twice.
            extra = (' (μιξαρισμένη πάνω στην πρωτότυπη)', ' (mixed over the original)') if s['stem_over'] else ('', '')
            again = (' (η πρωτότυπη ξανά)', ' (the original again)') if s.get('same_as') else ('', '')
            where_el, where_en = version_where(Report('el'), s), version_where(Report('en'), s)
            R.add('%d. %s, %s: %s (%s)%s%s' % (s['n'], name, where_el, r[0], s['track']['label'], extra[0], again[0]),
                  '%d. %s, %s: %s (%s)%s%s' % (s['n'], name, where_en, r[1], s['track']['label'], extra[1], again[1]), st)
            b = s.get('broadcast') or {}
            if b.get('program_info'):
                # Rules 1.4 (ADR-0022): the name and program info come from the version's language.
                R.add('όνομα «%s», πληροφορίες «%s»%s' % (name, b['program_info'], PI_FROM.get(b.get('program_info_from'), ('', ''))[0]),
                      'name "%s", program info "%s"%s' % (name, b['program_info'], PI_FROM.get(b.get('program_info_from'), ('', ''))[1]),
                      ' ', 6)
        else:
            R.add('%d. %s: λείπει (%s)' % (s['n'], name, '; '.join(s['reasons'])),
                  '%d. %s: missing (%s)' % (s['n'], name, '; '.join(s['reasons'])), 'X' if s['n'] == 1 else '!')
    R.add('το αρχείο παίζει όπως είναι: κάθε εκδοχή στο δικό της κομμάτι και κωδικοποίηση· αν χρειαστεί διόρθωση '
          '(σημάνσεις, σειρά, ονόματα), επανασυσκευασία χωρίς επανακωδικοποίηση (ίδιο μέγεθος)',
          'the file plays as it is: every version in its own track and codec; if it needs fixing (flags, order, names), '
          'a remux by stream copy, nothing coded again (the same size)', '>')
    # What a master of this delivery would weigh (WavPack 24-bit): in --json only (master_estimate), so the report
    # stays line for line what the Show Player's port prints.
    est = master_estimate(plan, res.get('duration'))
    have = {a['role'] for a in res['audio'] if a['status'] != 'unknown'}
    for role in ('ad', 'hoh', 'kids', 'easy'):
        if role not in have:
            R.add('δεν παραδόθηκε: %s (προαιρετικό, ενότητα 3)' % ROLE[role][0],
                  'not delivered: %s (optional, section 3)' % ROLE[role][1], ' ')

    # 6. Subtitles.
    R.head('4. Υπότιτλοι (ενότητα 6)', '4. Subtitles (section 6)')
    if not res['subtitles']:
        R.add('Δεν υπάρχουν υπότιτλοι (ούτε ενσωματωμένοι ούτε δίπλα στο αρχείο, π.χ. %s.ell.srt)' % os.path.splitext(os.path.basename(film))[0],
              'No subtitles (neither in the file nor next to it, e.g. %s.ell.srt)' % os.path.splitext(os.path.basename(film))[0], '!')
    greek_main = [s for s in res['subtitles'] if s['language'] == 'ell' and s['kind'] == 'full']
    if res['subtitles'] and not greek_main:
        R.add('Δεν βρέθηκαν πλήρεις ελληνικοί υπότιτλοι', 'No full Greek subtitles found', '!')
    for s in res['subtitles']:
        mark = {'sure': 'v', 'likely': '?', 'guess': '?', 'unknown': 'X', 'conflict': 'X'}[s['status']]
        src = R.t('ενσωματωμένοι', 'embedded') if s['source'] == 'embedded' else R.t('αρχείο', 'file')
        R.lines.append('  %s %s (%s, %s): %s, %s, "%s" [%s]' % (mark, s['label'], src, s['codec'], shown_language(s),
                                                             R.t(*KIND.get(s['kind'], (s['kind'], s['kind']))),
                                                             s['tags'].get('title', ''), ','.join(s['flags']) or '-'))
        if mark == 'X':
            R.errors += 1
        if not s['language']:
            R.add('λείπει η γλώσσα', 'language missing', 'X', 6)
        weak_language(R, rules, c, s)
        if s.get('for_version') == 'easy_ad':          # rules 1.16: the second easy subtitles, for the Easy+AD sound track
            R.add('υπότιτλοι εύκολης γλώσσας για τον ήχο με περιγραφή (adtrack): μπαίνουν στο αρχείο μετά τους απλούς, δεν στέλνονται ως υπότιτλοι στα κινητά',
                  'easy-language subtitles for the sound with audio description (adtrack): muxed after the plain ones, not sent to the phones as a caption session', ' ', 6)
        if s['source'] == 'embedded':
            if s['kind'] == 'sdh' and 'hearing_impaired' not in s['flags']:
                R.add('SDH χωρίς τη σήμανση hearing_impaired', 'SDH without the hearing_impaired flag', '!', 6)
            if s['kind'] == 'forced' and 'forced' not in s['flags']:
                R.add('forced χωρίς τη σήμανση forced', 'forced without the forced flag', '!', 6)
            if 'default' in s['flags'] and not (s['language'] == 'ell' and s['kind'] == 'full'):
                R.add('default μόνο στους κύριους ελληνικούς', 'default only on the main Greek track', '!', 6)
        if s['codec'] in rules.r['subtitle_codecs']['image']:
            R.add('υπότιτλοι εικόνας: γίνονται δεκτοί, αλλά δεν αλλάζουν μορφή· προτιμάμε SRT',
                  'image subtitles: accepted, but they cannot be restyled; SRT preferred', '!', 6)
        if s['codec'] in ('ass', 'ssa', 'webvtt'):
            R.add('κρατούν τη δική τους μορφή (SRT κατά προτίμηση)', 'they keep their own style (SRT preferred)', ' ', 6)
        if s.get('utf8') is False:
            R.add('το αρχείο δεν είναι UTF-8: αποθηκεύστε το ως UTF-8', 'the file is not UTF-8: please save it as UTF-8', 'X', 6)
        if s['kind'] in tracks.READER_KINDS:
            # Rules 1.16: the reader text is read by the phone's voices, not shown: no display checks, but its voices map.
            for cf in s['conflicts']:
                R.add('αντίφαση: ' + cf, 'conflict: ' + cf, 'X', 6)
            reader_report(R, s)
            continue
        q = s.get('quality')
        if q and q['cues']:
            lim = q.get('limits') or tracks.READABILITY_DEFAULT         # rules 1.16: the limits of the track's kind
            g = lambda x: '%g' % x
            bad = [(q['over_2_lines'], 'πάνω από %d γραμμές' % (lim['max_lines'] or 0), 'over %d lines' % (lim['max_lines'] or 0)),
                   (q['over_42_chars'], 'γραμμές πάνω από %d χαρακτήρες' % (lim['max_chars'] or 0),
                    'lines over %d characters' % (lim['max_chars'] or 0)),
                   (q['over_17_cps'], 'πάνω από %s χαρακτήρες/δευτ.' % g(lim['max_cps'] or 0),
                    'over %s characters per second' % g(lim['max_cps'] or 0)),
                   (q['under_1s'], 'κάτω από %s δευτ.' % g(lim['min_s'] or 0), 'under %s s' % g(lim['min_s'] or 0)),
                   (q.get('over_max_s', 0), 'πάνω από %s δευτ.' % g(lim['max_s'] or 0), 'over %s s' % g(lim['max_s'] or 0)),
                   (q.get('multi_sentence', 0), 'με περισσότερες από μία προτάσεις', 'with more than one sentence')]
            for n, el, en in bad:
                if n:
                    R.add('%d από %d υπότιτλους: %s' % (n, q['cues'], el), '%d of %d subtitles: %s' % (n, q['cues'], en), '!', 6)
        fc = s.get('foreign_cues')
        if fc and fc['flag']:
            # Rules 1.12: the audience would read them (a Greek file with German lines left in it).
            count = {}
            for _, lg in fc['other']:
                count[lg] = count.get(lg, 0) + 1
            order = sorted(count, key=lambda lg: (-count[lg], lg or '~'))
            nums = [str(n) for n, _ in fc['other']]
            shown = ', '.join(nums[:FOREIGN_SHOWN]) + (', ... (+%d)' % (len(nums) - FOREIGN_SHOWN) if len(nums) > FOREIGN_SHOWN else '')
            R.add('%d από %d υπότιτλους σε άλλη γλώσσα από του αρχείου, %s: %s· θα τους δει το κοινό· υπότιτλοι %s' % (
                      len(fc['other']), fc['cues'], lang_name(rules, fc['language']),
                      ', '.join('%s %d' % (lang_name(rules, lg), count[lg]) for lg in order), shown),
                  '%d of %d subtitles are not in %s but in %s: the audience would see them; subtitles %s' % (
                      len(fc['other']), fc['cues'], lang_name(rules, fc['language'], False),
                      ', '.join('%s %d' % (lang_name(rules, lg, False), count[lg]) for lg in order), shown), 'X', 6)
        for cf in s['conflicts']:
            R.add('αντίφαση: ' + cf, 'conflict: ' + cf, 'X', 6)
        sp = s.get('speakers') or {}
        if sp.get('source') == 'labels':
            R.add('ονόματα ομιλητών στο κείμενο (%d υπότιτλοι)' % sp['cues'],
                  "speakers named in the text (%d subtitles)" % sp['cues'], ' ', 6)
        elif sp.get('source') == 'transcript':
            R.add('ομιλητές από τη μεταγραφή %s: %d υπότιτλοι, %s' % (os.path.basename(sp['file']), sp['cues'],
                                                                      ', '.join(sp.get('names') or []) or '-'),
                  'speakers from the transcript %s: %d subtitles, %s' % (os.path.basename(sp['file']), sp['cues'],
                                                                       ', '.join(sp.get('names') or []) or '-'), '>', 6)
        ev = s.get('events')
        if ev:
            if ev['added']:
                R.add('%d ήχοι του %s λείπουν από τους SDH: προστίθενται ως ήχοι' % (ev['added'], os.path.basename(ev['file'])),
                      '%d sounds of %s are missing from the SDH: added as sound cues' % (ev['added'], os.path.basename(ev['file'])),
                      '>', 6)
            else:
                R.add('οι SDH έχουν ήδη και τους %d ήχους του %s' % (ev['labels'], os.path.basename(ev['file'])),
                      'the SDH already has all %d sounds of %s' % (ev['labels'], os.path.basename(ev['file'])), 'v', 6)
    for f in res.get('reader_orphans') or []:
        R.add('το %s δεν έχει αρχείο κειμένου ανάγνωσης (.reader.srt)' % os.path.basename(f),
              '%s has no reader text (.reader.srt) beside it' % os.path.basename(f), '!', 2)
    for k in res.get('skipped_sidecars') or []:
        R.add('παραλείπεται %s: %s' % (os.path.basename(k['file']), k['why']),
              'left out %s: %s' % (os.path.basename(k['file']), k['why']), ' ', 2)

    # Rules 1.11: what the phones get (docs/multicast.md 'Captions on phones').
    R.head('5. Υπότιτλοι στα κινητά', '5. Captions on the phones')
    sessions = plan.get('caption_sessions') or []
    if not sessions:
        R.add('καμία συνεδρία υποτίτλων', 'no caption session', ' ')
    for k, c in enumerate([x for x in sessions if 'waits' not in x], 1):
        R.add('συνεδρία %d: %s %s από %s' % (k, c['language'], c['kind'], os.path.basename(c['from'])),
              'session %d: %s %s from %s' % (k, c['language'], c['kind'], os.path.basename(c['from'])), '>')
    for r in plan.get('readers') or []:
        R.add('κείμενο ανάγνωσης %s (%s): για τις φωνές του κινητού, όχι συνεδρία υποτίτλων' % (r['language'], os.path.basename(r['file'])),
              'reader text %s (%s): for the phone voices, not a caption session' % (r['language'], os.path.basename(r['file'])), ' ')
    for c in [x for x in sessions if 'waits' in x]:
        R.add('%s %s (%s): περιμένει: %s' % (c['language'], c['kind'], os.path.basename(c['from']), c['waits']),
              '%s %s (%s): waits: %s' % (c['language'], c['kind'], os.path.basename(c['from']), c['waits']), ' ')

    # Rules 1.11: what only we can say (asked, never guessed).
    qs = owner_questions(res, plan)
    if qs:
        R.head('6. Ερωτήσεις', '6. Questions for you')
        for el, en in qs:
            R.add(el, en, '?')

    R.head('Αποτέλεσμα', 'Result')
    if R.errors:
        R.add('ΧΡΕΙΑΖΕΤΑΙ ΔΙΟΡΘΩΣΗ (X: %d, !: %d)' % (R.errors, R.warnings),
              'NEEDS FIXING (X: %d, !: %d)' % (R.errors, R.warnings), 'X')
    else:
        R.add('ΕΤΟΙΜΟ για αποστολή (!: %d)' % R.warnings, 'READY to send (!: %d)' % R.warnings, 'v')
    R.lines.append(R.t('v = εντάξει, ? = μάλλον (επιβεβαιώστε), ! = παρατήρηση, X = διορθώστε, > = τι θα κάνουμε',
                       'v = fine, ? = probably (please confirm), ! = remark, X = please fix, > = what we will do'))
    R.lines.append(R.t('Ερωτήσεις: info@ecoframes.gr', 'Questions: info@ecoframes.gr'))
    if as_json:
        print(json.dumps({'result': res, 'plan': plan, 'sizes': sizes, 'master_estimate': est, 'errors': R.errors, 'warnings': R.warnings,
                          'report': R.lines}, ensure_ascii=False, indent=1))
    else:
        print('\n'.join(R.lines))
    return 1 if R.errors else 0


def owner_questions(res, plan):
    """Rules 1.11: [(Greek, English)] questions for the film's owner: an 'original' whose tag disagrees with the
    original dialogue's subtitles, a layout's EL channel, subtitle kinds found only in ignored copies."""
    qs = []
    orig_langs = set()
    for s in res['subtitles']:
        name = os.path.basename(s.get('file') or '')
        untagged = s['source'] == 'sidecar' and s.get('language') and not any(
            p.lower() in ('el', 'ell', 'gre', 'en', 'eng', 'de', 'deu', 'ger', 'es', 'spa', 'fr', 'fra', 'fre', 'it', 'ita')
            for p in name.split('.')[1:-1])
        if s.get('language') and (s.get('for_version') == 'original' or (untagged and s['kind'] in ('full', 'sdh'))):
            orig_langs.add(s['language'])
    for a in res['audio']:
        if a['role'] == 'original' and a['language'] and orig_langs and a['language'] not in orig_langs:
            ol = ', '.join(sorted(orig_langs))
            qs.append(('Το %s λέει "%s" με γλώσσα %s, αλλά οι υπότιτλοι του πρωτότυπου διαλόγου είναι %s: είναι το πρωτότυπο '
                       'ή η ελληνική μεταγλώττιση;' % (a['label'], a['tags'].get('title', ''), a['language'], ol),
                       '%s is titled "%s" and tagged %s, but the original dialogue\'s subtitles are %s: is it the original '
                       'or the Greek dub?' % (a['label'], a['tags'].get('title', ''), a['language'], ol)))
        if a.get('layout_slot') == 'EL':
            qs.append(('Το κανάλι EL του %s: το πρωτότυπο ή η ελληνική μεταγλώττιση;' % a['label'],
                       'The EL channel of %s: the original or the Greek dub?' % a['label']))
    groups = {}
    for s in res['subtitles']:
        if s['source'] == 'sidecar' and s.get('language') and not s.get('for_version'):
            groups.setdefault((s['language'], s['kind']), []).append(os.path.basename(s['file'] or s['label']))
    sessions = {(c['language'], c['kind']): c for c in (plan.get('caption_sessions') or [])}
    for (lang, kind), names in sorted(groups.items()):
        if len(names) > 1:
            c = sessions.get((lang, {'full': 'subtitles'}.get(kind, kind)))
            used = os.path.basename(c['from']) if c else names[0]
            qs.append(('%d διαφορετικά αρχεία %s %s (%s): ποιο είναι το τελικό; (τώρα: %s)' % (len(names), lang, kind,
                                                                                         ', '.join(names), used),
                       '%d different %s %s files (%s): which is the final one? (now: %s)' % (len(names), lang, kind,
                                                                                         ', '.join(names), used)))
    for a in res['audio']:
        q = (a.get('tag_check') or {}).get('question')
        if q:
            qs.append(('Ακούγεται άλλη γλώσσα από την ετικέτα: ' + q, q))
    for c in res.get('ignored_copies') or []:
        rel = os.path.join(os.path.basename(os.path.dirname(c['file'])), os.path.basename(c['file']))
        qs.append(('%s βρέθηκαν μόνο σε αντίγραφο που αγνοούμε (%s): να χρησιμοποιηθούν;' % (c['kind'].upper(), rel),
                   '%s found only in a copy the import ignores (%s): use it?' % (c['kind'].upper(), rel)))
    return qs


def main(argv=None):
    argv = list(sys.argv[1:] if argv is None else argv)
    if not argv or argv[0] in ('-h', '--help'):
        print(__doc__)
        return 0 if argv else 2
    import tracks
    return tracks.main(['check'] + argv)


if __name__ == '__main__':
    sys.exit(main())
