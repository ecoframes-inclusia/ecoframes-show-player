# SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
# SPDX-License-Identifier: MIT

"""Recognise a film's audio versions and subtitles (media part, EcoFrames Inclusia).

For every audio track: a role (original, dub, ad, hoh, kids, easy, commentary, unknown) and a language;
for every subtitle track or sidecar file: a language and a kind (full, sdh, forced). Each with a
confidence and the reasons. Conflicts are reported, never resolved silently. The rules (language codes,
title keywords in English, Greek and the festival's usual languages, flags) are in tracks_rules.json,
one file the Show Player can read too. Python 3.8+ standard library plus ffprobe (and ffmpeg for the
sound analysis and the subtitle text).

  python tracks.py probe FILM [--audio FILE]... [--sub FILE]... [--json]     what is in the file
  python tracks.py plan FILM [--channels 8] [--layout pairs|mono8|mono16] [--hall ell] [--venue Cinema]
                            [--festival-language ell] [--loudness] [--json]
                                                                              the master prepare_film -Auto makes
  python tracks.py check FILM                                                 the film makers' check (check_film.py)
  python tracks.py remux FILM [--output OUT.mkv] [plan options] [--loudness]   a clean MKV by stream copy and its
                                                                              tracks.json (the small files rule)
  python tracks.py ffargs PLAN.json --part streams|inputs|maps|refusals|graph a plan for a script
  python tracks.py finish PLAN.json --applied N=LUFS:PEAK:GAIN ... --out TRACKS.json   prepare_film's gains

Options: --sound auto|on|off (default auto: analyse the sound of tracks the tags leave open),
--no-sidecars (do not look for FILM's sidecar subtitles), --no-names (ignore titles and file names: for
tests of the other evidence), --ffprobe/--ffmpeg PATH, --rules FILE. Up to eight versions in the order of the
rules' priority list, the first four on Auracast (ADR-0019); --set SLOT=INPUT:STREAM[:CHANNEL] pins a position.
Each version's Broadcast Name and Program Info come from its language (rules 1.4, ADR-0022: 'Cinema PT-BR',
'Português (Brasil) · dublagem'); --venue and --festival-language are the festival's settings.
The method and its measured reliability: docs/research/media-film-tracks.md; the use: tools/media/README.md.
"""
import argparse
import bisect
import json
import math
import os
import re
import subprocess
import sys
import unicodedata

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import sound  # noqa: E402

SCHEMA_PLAN = 'inclusia.film-tracks/1'


# ---- rules -------------------------------------------------------------------------------------------

def fold(text):
    """Lower case without accents (Greek tonos and dialytika too); final sigma as sigma."""
    t = unicodedata.normalize('NFKD', text or '')
    t = ''.join(c for c in t if not unicodedata.combining(c))
    return t.casefold()


class Rules:
    def __init__(self, path=None):
        path = path or os.path.join(HERE, 'tracks_rules.json')
        with open(path, encoding='utf-8') as f:
            self.r = json.load(f)
        self.dir = os.path.dirname(os.path.abspath(path))
        self._profiles = None
        r = self.r
        self.w = r['evidence_weights']
        self.sure = r['confidence']['sure']
        self.likely = r['confidence']['likely']
        self.lang = {}            # any code (B, T, 639-1) -> entry
        self.lang_words = []      # (regex on folded text, T code)
        self.only_alone = set()   # languages a title names only when it names no other (the Latin language)
        self.lang_word_list = []  # (folded word, T code): a title made only of these says no more than its language
        for e in r['languages']:
            for k in ('t', 'b', '1'):
                if e.get(k):
                    self.lang[e[k].lower()] = e
            for c in e.get('individual', []):     # 1.4: ISO 639-3 individual languages of a macrolanguage (cmn)
                self.lang.setdefault(c.lower(), e)
            for wd in e.get('words', []):
                self.lang_words.append((re.compile(r'(?<!\w)' + re.escape(fold(wd)) + (r'(?!\w)' if e.get('whole_word') else '')),
                                        e['t']))
                self.lang_word_list.append((fold(wd), e['t']))
            if e.get('only_alone'):
                self.only_alone.add(e['t'])
        self.naming = r.get('naming', {})
        self.role_words = {k: v for k, v in r.get('role_words', {}).items() if k != 'about'}
        self.regions = {k.lower(): v for k, v in r.get('language_regions', {}).items() if k != 'about'}
        self.variants = []        # (regex on folded text, entry): regional variants (Latin American = es-419)
        for e in r.get('language_variants', []):
            for wd in e['words']:
                self.variants.append((re.compile(r'(?<![\w-])' + re.escape(fold(wd))), e))
        self.no_lang = set(r['no_language'])
        self.generic = set(r['generic_titles'])
        self.handler_words = [fold(w) for w in r.get('generic_handler_words', [])]
        self.weak_tags = {k: v for k, v in r.get('weak_language_tags', {}).items() if k != 'about'}
        self.caption_codecs = r['subtitle_kinds_rules'].get('codecs', {})
        self.compatible = {frozenset(p) for p in r['compatible_roles']}
        self.kw_audio = self._keywords(r['keywords'])
        self.kw_subs = self._keywords(r['subtitle_kinds_rules']['keywords'])

    @staticmethod
    def _keywords(table):
        out = []   # (role, regex, language, keyword)
        for role, langs in table.items():
            for lang, words in langs.items():
                for wd in words:
                    if lang == 'tokens':
                        rx = re.compile(r'(?<![\w-])' + re.escape(wd) + r'(?![\w-])')
                    else:
                        rx = re.compile(r'(?<!\w)' + re.escape(fold(wd)))
                    out.append((role, rx, lang, wd))
        return out

    def language(self, code):
        """(T code, how) for an ISO 639-2 B/T or 639-1 code or a BCP 47 tag, or (None, why)."""
        if code is None:
            return None, 'no language tag'
        c = code.strip().replace('_', '-')
        if c.lower() in self.no_lang:
            return None, "language tag '%s' names no language" % c
        primary = c.split('-')[0].lower()
        e = self.lang.get(primary)
        if not e:
            if re.fullmatch(r'[a-z]{3}', primary):
                return primary, "language tag '%s' (not in the rules' list)" % c
            return None, "language tag '%s' is not a language code" % c
        kinds = []
        if primary == e['t']:
            kinds.append('ISO 639-2/T')
        if primary == e.get('b'):
            kinds.append('ISO 639-2/B')
        if primary == e.get('1'):
            kinds.append('ISO 639-1' if '-' not in c else 'BCP 47')
        if '-' in c and 'BCP 47' not in kinds:
            kinds.append('BCP 47')
        if primary in e.get('individual', []):
            kinds.append('ISO 639-3, an individual language of %s' % e['t'])
        return e['t'], "language tag '%s' (%s) = %s" % (c, ', '.join(kinds), e['en'])

    def lang_entry(self, t):
        return self.lang.get(t or '', {})

    def title_languages(self, text):
        return [lg for lg, _ in self.title_language_hits(text)[0]]

    def title_language_hits(self, text):
        """The languages a title names ([(T code, English name)]) and the regional variants it names
        ([(variant entry, the word)]): the variants' words are taken out first ('Latin American' is Spanish
        es-419, never Latin); a language marked only_alone counts only when nothing else is named."""
        f = fold(text)
        variants = []
        for rx, e in self.variants:
            m = rx.search(f)
            if m:
                if all(v is not e for v, _ in variants):
                    variants.append((e, text[m.start():m.end()] if len(f) == len(text) else m.group(0)))
                f = f[:m.start()] + ' ' * (m.end() - m.start()) + f[m.end():]
        found = []
        for rx, t in self.lang_words:
            if rx.search(f) and t not in [x for x, _ in found]:
                found.append((t, self.lang_entry(t).get('en', t)))
        for e, _ in variants:
            if e.get('names') and e['names'] not in [x for x, _ in found]:
                found.append((e['names'], e.get('en', e['names'])))
        if len(found) > 1 or variants:
            found = [x for x in found if x[0] not in self.only_alone]
        return found, variants

    def is_generic(self, text):
        words = re.findall(r'[\w.+-]+', fold(text))
        return all(w in self.generic or re.fullmatch(r'[\d.+-]+(ch|k|khz|kbps|bit)?', w) for w in words)

    def usable_title(self, title):
        """A track title as a broadcast's program info (P11o's rule, rules 1.4), or None when it says nothing a
        listener needs: empty, generic ('Track 3', 'Stereo'), a handler name, or only language names, language
        codes and regional words with generic words ('English', 'Ελληνικά 5.1', 'PT-BR 5.1', 'Ingles 5.1': the
        rules' own program info says it better). Else the title with its spaces folded."""
        t = re.sub(r'\s+', ' ', (title or '').strip())
        if not t or any(ord(c) < 0x20 or ord(c) == 0x7f for c in t) or self.is_generic(t) or self.is_handler_name(t):
            return None
        if channel_list_title(t, self) is not None:    # rules 1.5: a DCP channel list is not a name
            return None
        f = fold(t)
        for rx, _ in self.variants:
            f = rx.sub(lambda m: ' ' * len(m.group(0)), f)
        for w in re.findall(r'[\w.+-]+', f):
            if w in self.generic or re.fullmatch(r'[\d.+-]+(ch|k|khz|kbps|bit)?', w) or w in self.no_lang \
                    or w in self.lang or ('-' in w and self.language(w)[0] and self.lang.get(w.split('-')[0])):
                continue
            if any(w.startswith(x) for x, _ in self.lang_word_list):
                continue
            return t
        return None

    def region(self, tag):
        """The language_regions entry of a BCP 47 variant (pt-BR, zh-Hant-TW), without regard to case; else the
        entry of the tag without its last subtag (zh-Hant-MO -> zh-Hant); else None."""
        parts = (tag or '').replace('_', '-').lower().split('-')
        while len(parts) > 1:
            e = self.regions.get('-'.join(parts))
            if e:
                return e
            parts.pop()
        return None

    def is_handler_name(self, text):
        """A QuickTime or muxer handler name in any language ('Module de gestion sonore'): says nothing."""
        f = fold(text)
        return any(w in f for w in self.handler_words)

    def weak_tag(self, container, lang):
        """Why a language tag alone is only a guess in this container (MOV's eng), else None."""
        return self.weak_tags.get(container, {}).get(lang)

    @property
    def profiles(self):
        """Rules 1.9: the language profiles (text_languages.method_1_9.profiles, next to the rules file), read once."""
        if self._profiles is None:
            name = self.r['text_languages']['method_1_9']['profiles']
            with open(os.path.join(self.dir, name), encoding='utf-8') as f:
                self._profiles = json.load(f)
        return self._profiles

    def roles_in(self, text, table):
        if not text:
            return []
        f = fold(text)
        hits = []
        for role, rx, lang, wd in table:
            target = text if lang == 'tokens' else f
            if rx.search(target) and role not in [h[0] for h in hits]:
                hits.append((role, wd))
        return hits

    def compatible_pair(self, a, b):
        return a == b or frozenset((a, b)) in self.compatible


# ---- probing -----------------------------------------------------------------------------------------

def ffprobe(exe, path):
    out = subprocess.run([exe, '-v', 'error', '-of', 'json', '-show_format', '-show_streams', path],
                         capture_output=True, check=True).stdout
    return json.loads(out.decode('utf-8', 'replace'))


def _tags(st):
    return {k.lower(): v for k, v in (st.get('tags') or {}).items()}


def _flags(st):
    return sorted(k for k, v in (st.get('disposition') or {}).items() if v == 1)


def _duration(st, fmt):
    for v in (st.get('duration'), _tags(st).get('duration'), (fmt or {}).get('duration')):
        if not v:
            continue
        try:
            if ':' in str(v):
                h, m, s = str(v).split(':')
                return int(h) * 3600 + int(m) * 60 + float(s)
            return float(v)
        except ValueError:
            pass
    return None


def container_of(path, fmt):
    name = (fmt or {}).get('format_name', '')
    ext = os.path.splitext(path)[1].lower()
    if 'matroska' in name or ext in ('.mkv', '.mka', '.webm'):
        return 'mkv'
    if ext == '.mov':
        return 'mov'
    if 'mp4' in name or 'mov' in name:
        return 'mp4' if ext in ('.mp4', '.m4v', '.m4a') else 'mov'
    if 'mxf' in name:
        return 'mxf'
    return ext.lstrip('.') or name


# ---- film names (rules 1.7: film_names) --------------------------------------------------------------------

def film_name(name, rules):
    """{'title', 'year', 'how' ('isdcf', 'release name', 'title_year' or 'plain'), 'dropped'} of a film's file name
    (rules 1.7, film_names; its 'about' gives the steps, which the Show Player ports one to one)."""
    fn = rules.r.get('film_names', {})
    base = os.path.basename(name)
    stem = re.sub(r'\.[A-Za-z0-9]{2,4}$', '', base)
    parts = stem.split('_')
    types = [x.upper() for x in fn.get('isdcf_content_types', [])]
    if len(parts) >= 4 and parts[0] and parts[1].upper().split('-')[0] in [x.split('-')[0] for x in types]:
        title = re.sub(r'(?<=[a-z0-9])(?=[A-Z])', ' ', parts[0]).strip()
        return {'title': title, 'year': None, 'how': 'isdcf', 'dropped': parts[1:]}
    t = stem
    for rx in fn.get('strip_patterns', []):
        t = re.sub(rx, ' ', t)
    t = t.replace('_', ' ')
    t = re.sub(r'(?<=\S)\.(?=\S)', ' ', t)
    words = t.split()
    drop, caps = set(), set(w.lower() for w in fn.get('capitals_only_tokens', []))
    for cat, lst in fn.get('drop_tokens', {}).items():
        drop.update(w.lower() for w in lst)
        if cat in fn.get('capitals_only_categories', []):
            caps.update(w.lower() for w in lst)
    yrx = re.compile(fn.get('year_pattern', r'^\(?(19[0-9]{2}|20[0-9]{2})\)?$'))
    title_words, year, cut = [], None, None
    for k, w in enumerate(words):
        bare = w.strip('()[]').lower()
        m = yrx.match(w)
        if m and k > 0:
            year, cut = int(m.group(1)), k
            break
        head = bare.split('-')[0] if '-' in bare and bare not in drop else bare
        tok = bare if bare in drop else head
        upper = w.strip('()[]').split('-')[0].isupper() if tok == head else w.strip('()[]').isupper()
        if k > 0 and tok in drop and (tok not in caps or upper):
            cut = k
            break
        title_words.append(w)
    title = ' '.join(title_words).strip(' -([')
    title = re.sub(r'\s+', ' ', title)
    if not title:
        title = ' '.join(words).strip(' -([') or stem
        cut = None
    how = 'plain' if cut is None else ('title_year' if year and cut == len(words) - 1 and '_' in stem else 'release name')
    return {'title': title, 'year': year, 'how': how, 'dropped': words[cut:] if cut is not None else []}


# ---- cinema tracks (HI on channel 7, VI-N on channel 8) ----------------------------------------------

def _mono_pick(channel):
    """The pan filter that takes one channel (1-based) of a track as mono."""
    return 'pan=mono|c0=c%d' % (channel - 1)


MAIN_PICK = 'pan=5.1|' + '|'.join('c%d=c%d' % (k, k) for k in range(6))


def channel_list_title(title, rules):
    """The channel labels a sound track's title lists (rules 1.5, cinema_layout.title_prefix: 'DCP channels
    L,R,C,LFE,Ls,Rs,HI,VI-N', the title tools/media/dcp.py gives a DCP's sound), else None."""
    prefix = rules.r.get('cinema_layout', {}).get('title_prefix')
    if not prefix or not title or not title.startswith(prefix):
        return None
    return [x.strip() for x in title[len(prefix):].split(',')]


def cinema_how(ch, layout, rules, title=None):
    """'labels' when the channel layout (or a DCP channel list in the title, rules 1.5) names HI or VI-N,
    'layout' for the 16-channel DCP layout or 8 channels without a named layout ('unknown', a custom list),
    else None: an 8-channel track with a named layout (a WAV says 7.1 for any 8 channels; 5.1.2 is a real one)
    is checked by its sound."""
    if ch < 8:
        return None
    cfg = rules.r.get('cinema_layout', {})
    listed = channel_list_title(title, rules)
    if listed is not None and len(listed) >= 8:
        hi, vin = cfg.get('hi_channel', 7), cfg.get('vin_channel', 8)
        if listed[hi - 1] == 'HI' or listed[vin - 1] in ('VI-N', 'VIN'):
            return 'labels'
    words = cfg.get('label_words', [])
    if words and re.search(r'(?<![A-Za-z])(%s)(?![A-Za-z])' % '|'.join(re.escape(w) for w in words), layout or ''):
        return 'labels'
    lay = (layout or '').strip().lower()
    if ch == 16 or (ch == 8 and (lay in ('', 'unknown') or '+' in lay or 'channels' in lay)):
        return 'layout'
    return None


def layout_title_map(title, channels, rules):
    """Rules 1.11 (layout_titles): [(slot, [1-based channels])] from a title that maps a stream's channels to versions
    ('USB 1+2 INT, 3+4 EL, 5+6 AD, 7+8 KIDS (7.1 ...)': stereo pairs; 'FL=INT FR=EL BL=AD BR=KIDS': named channels in
    the stream's order, quad FL FR BL BR), else None. Every channel named must exist and be named once."""
    lt = rules.r.get('layout_titles')
    if not lt or not title or not channels:
        return None
    out = []
    for a, b, slot in re.findall(lt['pairs'], title):
        out.append((slot, [int(a), int(b)]))
    if not out:
        order = lt['quad_order'] if channels == 4 else lt['order']
        for name, slot in re.findall(lt['channels'], title):
            if name in order[:channels]:
                out.append((slot, [order.index(name) + 1]))
    used = [c for _, chs in out for c in chs]
    if len(out) < 2 or len(used) != len(set(used)) or any(not 1 <= c <= channels for c in used):
        return None
    return out


def slot_meaning(slot, rules):
    """(role, language T code or None, why) of a layout title's slot name: INT the original, EL the hall's version (in
    Greek), AD, KIDS, a role code of the names (HI, EASY, COMM, SUB, ME), or a language's display code (EN, PT-BR:
    a version in that language)."""
    s = slot.upper()
    if s in SLOT_ROLE:
        role = SLOT_ROLE[s]
        return role, ('ell' if s == 'EL' else None), "slot '%s' = %s" % (slot, role)
    codes = {v.upper(): k for k, v in rules.naming.get('role_codes', {}).items() if v}
    if s in codes:
        role = 'ad' if codes[s] == 'narration' else codes[s]
        return role, None, "slot '%s' = %s" % (slot, role)
    lang, _ = rules.language(s.lower())
    if lang and rules.lang_entry(lang):
        return 'dub', lang, "slot '%s' = a version in %s" % (slot, rules.lang_entry(lang).get('en', lang))
    return None, None, "slot '%s' is not a known name" % slot


def layout_split(t, mapping, rules):
    """Rules 1.11: a stream whose title maps its channels to versions becomes those versions (returned); the stream
    itself is no version."""
    w = rules.r['layout_titles'].get('weight', 0.95)
    t.layout_split = True
    t.notes.append("title '%s' maps its channels to versions (a master's layout): read as %d versions, the stream "
                   "itself is none" % (t.tags.get('title'), len(mapping)))
    out = []
    for slot, chs in mapping:
        name = '+'.join(str(c) for c in chs)
        v = Track('audio', '%s, channel%s %s (%s)' % (t.label, 's' if len(chs) > 1 else '', name, slot), input=t.input,
                  file=t.file, n=t.n, index=t.index, codec=t.codec, channels=t.channels, layout=t.layout,
                  sample_rate=t.sample_rate, duration=t.duration, tags={}, flags=[], parent=t)
        v.channel = chs[0]
        if len(chs) == 2:
            v.pick, v.src_channels = 'pan=stereo|c0=c%d|c1=c%d' % (chs[0] - 1, chs[1] - 1), 2
        else:
            v.pick, v.src_channels = _mono_pick(chs[0]), 1
        v.layout_slot = slot
        role, lang, why = slot_meaning(slot, rules)
        if role:
            v.add(role, w, 'layout', "the stream's title: %s" % why)
        if lang:
            v.add_lang(lang, w, 'layout', "the stream's title: %s" % why)
        else:
            v.lev = [(lg, wt, src, "the stream's " + r) for lg, wt, src, r in t.lev]
        v.variant_hits = list(t.variant_hits)
        out.append(v)
    return out


def cinema_split(t, how, rules):
    """A cinema track becomes its 5.1 mix (the track itself, channels 1-6), its HI (channel 7) and its VI-N
    (channel 8): the two new tracks are returned. The language evidence is the track's."""
    cfg = rules.r.get('cinema_layout', {})
    w = cfg.get('label_weight', 0.9) if how == 'labels' else cfg.get('layout_weight', 0.7)
    why = {'labels': "its channel labels name HI / VI-N ('%s')" % (
        t.layout if channel_list_title(t.tags.get('title'), rules) is None else t.tags.get('title')),
           'layout': '%d channels, layout %s' % (t.channels, t.layout or 'not given'),
           'sound': 'its channel 8 sounds like the describer\'s voice alone'}[how]
    t.cinema = {'how': how, 'why': why, 'ch7': 'HI', 'ch8': 'VI-N'}
    t.pick, t.src_channels = MAIN_PICK, 6
    t.notes.append('a cinema track (%s): channels 1-6 are its 5.1 mix, channel 7 HI (hard of hearing), channel 8 '
                   'VI-N (the describer\'s voice alone), as the ISDCF channel map has them; read as three versions' % why)
    out = []
    for ch, role, name, what in ((cfg.get('hi_channel', 7), 'hoh', 'HI', 'the dialogue-heavy mix for the hard of hearing'),
                                 (cfg.get('vin_channel', 8), 'ad', 'VI-N', 'the describer\'s voice alone (audio description)')):
        v = Track('audio', '%s, channel %d (%s)' % (t.label, ch, name), input=t.input, file=t.file, n=t.n,
                  index=t.index, codec=t.codec, channels=t.channels, layout=t.layout, sample_rate=t.sample_rate,
                  duration=t.duration, tags={}, flags=[], parent=t)
        v.channel, v.pick, v.src_channels, v.vin = ch, _mono_pick(ch), 1, name == 'VI-N'
        v.add(role, w, 'layout', 'channel %d of a cinema track (%s): %s, %s' % (ch, why, name, what))
        v.lev = [(lg, wt, src, "the cinema track's " + r) for lg, wt, src, r in t.lev]
        v.variant_hits = list(t.variant_hits)
        out.append(v)
    return out


# ---- evidence ----------------------------------------------------------------------------------------

def _noisy_or(ws):
    p = 1.0
    for w in ws:
        p *= (1.0 - w)
    return 1.0 - p


class Track:
    def __init__(self, kind, label, **kw):
        self.kind = kind            # 'audio' or 'subtitle'
        self.label = label          # 'audio 1' / 'subtitle 2' / a file name
        self.channel = None         # 1-based channel of a cinema track (7 HI, 8 VI-N), else the whole stream
        self.pick = None            # the ffmpeg pan filter that takes those channels (a cinema track's 5.1, 7, 8)
        self.src_channels = None    # channels after the pick
        self.vin = False            # a cinema track's VI-N: the describer's voice alone
        self.cinema = None          # a cinema track: how it was recognised and what channels 7 and 8 hold
        self.variant_hits = []      # (language_variants entry, why): regional variants its names name
        self.__dict__.update(kw)
        self.ev = []                # (role or kind, weight, source, reason)
        self.lev = []               # (language, weight, source, reason)
        self.notes = []
        self.role_conflicts = []    # recomputed by decide_role
        self.lang_conflicts = []    # recomputed by decide_language
        self.file_conflicts = []    # set by the whole-file checks
        self.sound = None

    @property
    def conflicts(self):
        return self.role_conflicts + self.lang_conflicts + self.file_conflicts

    def add(self, what, weight, source, reason):
        self.ev.append((what, weight, source, reason))

    def add_lang(self, lang, weight, source, reason):
        self.lev.append((lang, weight, source, reason))

    def scores(self):
        by = {}
        for what, w, _, _ in self.ev:
            by.setdefault(what, []).append(w)
        return {k: _noisy_or(v) for k, v in by.items()}


def _status(conf, rules, conflict):
    if conflict:
        return 'conflict'
    if conf >= rules.sure:
        return 'sure'
    if conf >= rules.likely:
        return 'likely'
    if conf > 0:
        return 'guess'
    return 'unknown'


def decide_language(t, rules):
    t.lang_conflicts = []
    by = {}
    for lang, w, src, why in t.lev:
        by.setdefault(lang, []).append(w)
    if not by:
        t.language, t.language_conf = None, 0.0
        return
    scored = sorted(((_noisy_or(v), k) for k, v in by.items()), reverse=True)
    t.language_conf, t.language = round(scored[0][0], 2), scored[0][1]
    # Two sources naming different languages: a conflict (MOV and careless tagging, t6).
    strong = [k for c, k in scored if c >= rules.likely]
    if len(strong) > 1:
        names = ', '.join('%s (%s)' % (k, '; '.join(why for l2, _, _, why in t.lev if l2 == k)) for k in strong)
        t.lang_conflicts.append('languages disagree: ' + names)
        t.language_conf = round(scored[0][0] - scored[1][0], 2)


def add_tag_language(t, lang, how, container, rules):
    """A language tag's evidence; a tag the container also writes for 'no language' (MOV's eng) only as
    a guess, which never outvotes other evidence."""
    weak = rules.weak_tag(container, lang)
    if weak:
        t.add_lang(lang, rules.w['language_tag_weak'], 'tag_weak', '%s; %s' % (how, weak))
    else:
        t.add_lang(lang, rules.w['language_tag'], 'tag', how)


def firm_language(t):
    """The track's language, unless it rests only on a weak tag: such a language is never evidence
    about the other tracks (a dub, the default track in another language)."""
    if t.language and any(lg == t.language and src != 'tag_weak' for lg, _, src, _ in t.lev):
        return t.language
    return None


def title_language_evidence(t, src, text, rules):
    """The languages a title (or handler or file name) names, as evidence, and the regional variants it names
    (kept for language_variant). Returns the languages named."""
    named, variants = rules.title_language_hits(text)
    for lg, en in named:
        t.add_lang(lg, rules.w['language_title'], src, "%s '%s' names %s" % (src, text, en))
    for e, wd in variants:
        t.variant_hits.append((e, "%s '%s' names %s" % (src, text, e.get('en', wd))))
    return [lg for lg, _ in named]


def language_variant(t, rules):
    """(BCP 47 variant, why) of the track's language, or (None, None): a language tag with a region or script
    (es-419, zh-Hant), else a variant its title names for that language (Latin American = es-419)."""
    if not t.language:
        return None, None
    tag = t.tags.get('language_bcp47') or t.tags.get('language-ietf') or ''
    if '-' in tag.replace('_', '-') and rules.language(tag)[0] == t.language:
        return tag.replace('_', '-'), "language tag '%s'" % tag
    for e, why in t.variant_hits:
        v = e.get('variants', {}).get(t.language)
        if v:
            return v, why
    td = getattr(t, 'text_language', None) or {}
    if td.get('variant') and td.get('language') == t.language:      # rules 1.9: Chinese script from the text
        return td['variant'], 'the text: %s characters' % {'zh-Hans': 'Simplified', 'zh-Hant': 'Traditional'}.get(
            td['variant'], td['variant'])
    return None, None


def decide_role(t, rules, unknown='unknown'):
    t.role_conflicts = []
    sc = t.scores()
    t.candidates = {k: round(v, 2) for k, v in sorted(sc.items(), key=lambda kv: -kv[1])}
    if not sc:
        t.role, t.confidence = unknown, 0.0
        t.status = 'unknown'
        return
    prio = rules.r['role_priority'] if t.kind == 'audio' else ['easy_reader', 'reader', 'easy_ad', 'ad', 'sdh', 'forced', 'easy', 'full']
    strong = [k for k, v in sc.items() if v >= rules.likely]
    # Conflicts: two strong roles that cannot both be true of one track.
    for i, a in enumerate(strong):
        for b in strong[i + 1:]:
            if not rules.compatible_pair(a, b):
                why_a = '; '.join(r for k, _, _, r in t.ev if k == a)
                why_b = '; '.join(r for k, _, _, r in t.ev if k == b)
                t.role_conflicts.append('%s (%s) or %s (%s)?' % (a, why_a, b, why_b))
    if strong:
        role = min(strong, key=lambda k: prio.index(k) if k in prio else 99)
    else:
        role = max(sc, key=lambda k: sc[k])
    t.role = role
    conf = sc[role]
    if t.role_conflicts and len(strong) > 1:
        others = [sc[k] for k in strong if k != role and not rules.compatible_pair(k, role)]
        if others:
            conf = max(0.0, conf - max(others))
    both = role in ('ad', 'easy') and 'ad' in strong and 'easy' in strong
    if both:
        # Rules 1.15: a track that says both 'ad' and 'easy' is an easy version with audio description (audio) or the
        # easy version's AD text (subtitles): its own role, so the film's plain AD / full subtitles stay theirs.
        t.role = 'easy_ad'
        conf = min(conf, sc['ad'], sc['easy'])
    t.confidence = round(conf, 2)
    t.status = _status(conf, rules, bool(t.conflicts))
    t.reasons = [r for k, _, _, r in t.ev if k == role or rules.compatible_pair(k, role)]


# ---- subtitles ---------------------------------------------------------------------------------------

# Real files (the Blender open movies' subtitles, rules 1.9): '->' arrows and an end time without milliseconds
# ('00:00:06') are read too; a timing line followed by an empty line takes the next block (when it has no timing
# line and is not a bare cue number) as its text.
CUE_TIME = re.compile(r'(\d+):(\d\d):(\d\d)(?:[,.](\d{3}))?\s*-?->\s*(\d+):(\d\d):(\d\d)(?:[,.](\d{3}))?')
CUE_TIME_SHORT = re.compile(r'(?<![\d:])(\d\d):(\d\d)[.](\d{3})\s*-?->\s*(\d\d):(\d\d)[.](\d{3})')


def _cue_time(ln):
    """(start, end) of a timing line, else None."""
    m = CUE_TIME.search(ln)
    if m:
        g = [int(x or 0) for x in m.groups()]
        return g[0] * 3600 + g[1] * 60 + g[2] + g[3] / 1000, g[4] * 3600 + g[5] * 60 + g[6] + g[7] / 1000
    m = CUE_TIME_SHORT.search(ln)
    if m:
        g = [int(x) for x in m.groups()]
        return g[0] * 60 + g[1] + g[2] / 1000, g[3] * 60 + g[4] + g[5] / 1000
    return None


def parse_cues(text, keep_tags=False):
    """Cues of an SRT or WebVTT text (ASS is converted to SRT by ffmpeg first): (start, end, lines). With
    keep_tags=True the lines keep their <...> and {...} tags (WebVTT's <v Name> is SDH evidence, rules 1.9)."""
    cues = []
    blocks = [[x for x in b.split('\n') if x.strip()]
              for b in re.split(r'\n\s*\n', text.replace('\r\n', '\n').replace('\r', '\n'))]
    for k, lines in enumerate(blocks):
        for i, ln in enumerate(lines):
            se = _cue_time(ln)
            if not se:
                continue
            rest = lines[i + 1:]
            if not rest and k + 1 < len(blocks):
                nxt = blocks[k + 1]
                if nxt and not any(_cue_time(x) for x in nxt) and not (len(nxt) == 1 and nxt[0].strip().isdigit()):
                    rest = nxt
            body = [(x if keep_tags else re.sub(r'<[^>]+>|\{[^}]*\}', '', x)).strip() for x in rest]
            cues.append((se[0], se[1], [x for x in body if x]))
            break
    return cues


# Rules 1.9 (text_languages.method_1_9, lang_profiles.json): the language of a subtitle text from its words. Every
# count is an integer and every profile value an integer cost (round(-ln p x scale)), so the Show Player's Dart
# port reaches the same answer to the letter: no floating point decides anything. The method, step by step, in
# tools/media/README.md "Subtitle language (rules 1.9)"; its measured accuracy in tools/media/lang_accuracy.md.
APOSTROPHES = "'’ʼ‘`´"
NOTES = '♪♫♬♩'
DASHES = '-‐‑‒–—―'
SENTENCE_END = '.!?;…;؟۔।。！？'
CLOSERS = '"\'»”’)]」』'
BRACKETS = re.compile('\\[[^\\]\\n]*\\]|\\([^)\\n]*\\)|（[^）\\n]*）|［[^］\\n]*］|【[^】\\n]*】')


def _is_letter(ch):
    return unicodedata.category(ch)[0] == 'L'


def _is_upper(ch):
    """A cased capital (its lower case differs); uncased scripts have none."""
    return ch.lower() != ch


def _is_lower(ch):
    return ch.upper() != ch


_LC_FOLD = {'ς': 'σ', 'ş': 'ș', 'ţ': 'ț'}


def _lc(ch):
    """Lower case of one code point, one code point long (U+0130 -> i); final sigma as sigma; s and t with a
    cedilla as with a comma below (real Romanian subtitles use both; Turkish has no t-cedilla, and its s is one
    letter either way)."""
    lo = ch.lower()[:1] or ch
    return _LC_FOLD.get(lo, lo)


class _Scripts:
    """The writing systems of rules 1.9: code point ranges -> script; a script's system is its group (han and kana
    are one system, cjk) or its own name."""
    def __init__(self, rules):
        m = rules.r['text_languages']['method_1_9']
        self.m = m
        rng = sorted((lo, hi, s['name']) for s in m['scripts'] for lo, hi in s['ranges'])
        self.lo = [x[0] for x in rng]
        self.rng = rng
        self.by = {s['name']: s for s in m['scripts']}
        self.order = []
        for s in m['scripts']:
            sy = s.get('group', s['name'])
            if sy not in self.order:
                self.order.append(sy)

    def script(self, ch):
        o = ord(ch)
        i = bisect.bisect_right(self.lo, o) - 1
        return self.rng[i][2] if i >= 0 and o <= self.rng[i][1] else 'other'

    def system(self, script):
        s = self.by.get(script)
        return s.get('group', script) if s else 'other'

    def weight(self, system):
        return self.m['system_weights'].get(system, 1)


def speaker_label(line):
    """(name, end, caps) of a speaker label at the start of a line ('JOHN:', 'Mary Smith:', 'ΜΑΡΙΑ:'), else None:
    1 to 3 words of letters (and . ' -) before a colon within 30 code points, every word capitalised; caps when
    every cased letter is a capital (at least 2 cased letters)."""
    ends = [i for i in (line.find(':'), line.find('：')) if i >= 0]
    if not ends:
        return None
    i = min(ends)
    name = line[:i].strip()
    words = name.split()
    if i > 30 or not 1 <= len(words) <= 3 or any(not (_is_letter(ch) or ch in " .'-") for ch in name):
        return None
    cased = [ch for ch in name if _is_upper(ch) or _is_lower(ch)]
    if len(cased) < 2 or not all(_is_upper(w[0]) for w in words):
        return None
    return name, i + 1, not any(_is_lower(ch) for ch in cased)


def _chunk_words(chunk, sc):
    """The words of one space-free chunk: runs of letters of one system (an apostrophe between two letters stays,
    as '; combining marks are skipped). [(lower-case word, letters, first letter, system)]"""
    out, cur, first, sy = [], [], None, None
    cps = list(chunk)
    for i, ch in enumerate(cps):
        if _is_letter(ch):
            s = sc.system(sc.script(ch))
            if cur and s != sy:
                out.append((''.join(cur), len([x for x in cur if x != "'"]), first, sy))
                cur = []
            if not cur:
                first, sy = ch, s
            cur.append(_lc(ch))
        elif unicodedata.category(ch)[0] == 'M':
            continue
        elif ch in APOSTROPHES and cur and i + 1 < len(cps) and _is_letter(cps[i + 1]):
            cur.append("'")
        elif cur:
            out.append((''.join(cur), len([x for x in cur if x != "'"]), first, sy))
            cur = []
    if cur:
        out.append((''.join(cur), len([x for x in cur if x != "'"]), first, sy))
    return out


def subtitle_words(cues, rules, sc=None):
    """Rules 1.9 step 1, the text cleaned: per cue, its words [(word, letters, weight, system)]. Taken out first:
    bracketed text ([MUSIC], (sighs), full-width brackets), music notes, a speaker label at a line's start, chunks
    with a digit, URLs and e-mail addresses. A capitalised word inside a sentence (a name) weighs 'name' instead of
    'normal' (not in an all-capitals line)."""
    sc = sc or _Scripts(rules)
    wt = sc.m['weights']
    out = []
    start = True
    for c in cues:
        words = []
        for line in c[2]:
            s = BRACKETS.sub(' ', unicodedata.normalize('NFC', line))
            for n in NOTES:
                s = s.replace(n, ' ')
            s = s.strip()
            if s[:1] and s[0] in DASHES:
                start = True
                s = s.lstrip(DASHES + ' ')
            lab = speaker_label(s)
            if lab:
                s, start = s[lab[1]:], True
            cased = [ch for ch in s if _is_upper(ch) or _is_lower(ch)]
            caps = len(cased) >= 4 and not any(_is_lower(ch) for ch in cased)
            for chunk in s.split():
                if not (any(unicodedata.category(ch) == 'Nd' for ch in chunk) or '://' in chunk or '@' in chunk
                        or chunk.lower().startswith('www.')):
                    for w, n, first, sy in _chunk_words(chunk, sc):
                        name = not start and not caps and _is_upper(first)
                        words.append((w, n, wt['name'] if name else wt['normal'], sy))
                        start = False
                tail = chunk.rstrip(CLOSERS)
                if tail and tail[-1] in SENTENCE_END:
                    start = True
        out.append(words)
    return out


def _word_cost(word, prof, coef):
    """The integer cost of one word in one language profile: coef word x its word cost + coef tri x the costs of
    its letter trigrams ('_' marks the word's ends) + coef letter x its letters' costs; unknown items cost the
    profile's wu / tu / lu."""
    w = prof['w'].get(word, prof['wu'])
    p = '_' + word + '_'
    tri, tu = prof['t'], prof['tu']
    t = sum(tri.get(p[i:i + 3], tu) for i in range(len(p) - 2))
    let, lu = prof['l'], prof['lu']
    u = sum(let.get(ch, lu) for ch in word if ch != "'")
    return coef['word'] * w + coef['tri'] * t + coef['letter'] * u


def _ranked(costs, langs):
    """Languages by total cost, then by code: [(cost, code)]."""
    return sorted((costs[lg], lg) for lg in langs)


def _cue_system(words, sc):
    """A cue's writing system (rules 1.9 step 2): the non-Latin system with the most weighted letters when it has
    loan_pct % of them, else the system with the most; None for a cue without words."""
    wl = {}
    for w, n, _, sy in words:
        wl[sy] = wl.get(sy, 0) + n * sc.weight(sy)
    if not wl:
        return None
    tot = sum(wl.values())
    nonlat = [(v, -sc.order.index(s) if s in sc.order else -99, s) for s, v in wl.items() if s != 'latin']
    best = max(nonlat) if nonlat else None
    if best and best[0] * 100 >= sc.m['loan_pct'] * tot:
        return best[2]
    return max((v, -sc.order.index(s) if s in sc.order else -99, s) for s, v in wl.items())[2]


def foreign_cues(cues, language, rules):
    """Rules 1.12: the cues of a subtitle text clearly in another language than its own (language: the track's
    decided language), e.g. a Greek file with German lines left in it (the audience would read them). A cue with a
    line starting with a note sign (a song line, left in its language on purpose) never counts; another cue counts
    when its words of normal weight (names and short lines never count) hold at least cue_min_letters letters of its
    writing system and (1) the system is not one of the language's (Latin lines in a Greek file: its best profile
    language, or the system's own language), or (2) the language has a profile in that system and the cue costs it
    tau_x100 / 100 per unit more than the cue's best language (the per-cue test of text_language_detail). None when the
    rules cannot tell the language (no script and no profile). Returns {'language', 'cues' (all), 'other':
    [[cue number from 1, language or None]], 'percent' (other x 100 // cues), 'flag'}: flag when more than
    foreign_cues.max_pct % of the cues and at least foreign_cues.min_cues are in another language."""
    if not language or not cues:
        return None
    sc = _Scripts(rules)
    m = sc.m
    fc = rules.r['text_languages']['foreign_cues']
    prof = rules.profiles
    coef = prof['coef']
    own = set()                          # the systems the language is written in
    for s in m['scripts']:
        if s.get('language') == language:
            own.add(s.get('group', s['name']))
    if language in (m['cjk']['japanese'], m['cjk']['chinese']):
        own.add('cjk')
    for sy, profs in prof['systems'].items():
        if language in profs:
            own.add(sy)
    if not own:
        return None
    normal = m['weights']['normal']
    other = []
    cache = {}                           # (system, word) -> {lang: cost}
    for k, words in enumerate(subtitle_words(cues, rules, sc)):
        if any(ln.strip()[:1] in tuple(NOTES) for ln in cues[k][2] if ln.strip()):
            continue                     # a song line (or its description): left in its language on purpose
        sy = _cue_system(words, sc)
        if sy is None or sy == 'other':
            continue
        ws = [x for x in words if x[3] == sy]
        if sum(n for _, n, wt, _ in ws if wt == normal) < m['cue_min_letters']:
            continue
        profs = prof['systems'].get(sy)
        best = None
        if profs:
            langs = sorted(profs)
            cc = dict.fromkeys(langs, 0)
            for w, n, wt, _ in ws:
                wc = cache.get((sy, w))
                if wc is None:
                    wc = cache[(sy, w)] = {lg: _word_cost(w, profs[lg], coef) for lg in langs}
                for lg in langs:
                    cc[lg] += wt * wc[lg]
            units = sum(wt * n for _, n, wt, _ in ws)
            cbest = min((cc[x], x) for x in langs)
            best = cbest[1]
            if sy in own:
                if language not in profs or best == language or \
                        (cc[language] - cbest[0]) * 100 < m['tau_x100'] * units:
                    continue
        elif sy in own:
            continue
        elif sy == 'cjk':
            best = m['cjk']['japanese'] if any(sc.script(ch) == 'kana' for w, _, _, _ in ws for ch in w) \
                else m['cjk']['chinese']
        else:
            best = sc.by.get(sy, {}).get('language')
        other.append([k + 1, best])
    n = len(cues)
    pct = len(other) * 100 // n
    return {'language': language, 'cues': n, 'other': other, 'percent': pct,
            'flag': len(other) * 100 > fc['max_pct'] * n and len(other) >= fc['min_cues']}


def text_language_detail(cues, rules):
    """Rules 1.9: the language of a subtitle text, with its shares, candidates and confidence (a dict; see the README).
    Steps: (1) clean the text (subtitle_words); (2) each cue's writing system (the non-Latin system with the most
    weighted letters when it has loan_pct % of them: English words inside Greek, Japanese, ... lines do not count
    against it); a system of one language decides it (greek = ell, hangul = kor; cjk = jpn when kana is kana_min_pct %
    of its letters, else zho with Simplified / Traditional from the character lists); (3) a system with profiles
    (latin, cyrillic, arabic): a naive-Bayes cost per language and cue (words, letter trigrams, letters), the main
    language of its cues, the cues clearly in another language (a second language, e.g. English song lines),
    refined until stable; (4) shares of letters per language: the largest is the file's language, mixed under
    mixed_pct %; (5) confidence from the margin to the second language, the amount of text, the share and the fit."""
    sc = _Scripts(rules)
    m = sc.m
    prof = rules.profiles
    coef = prof['coef']
    per_cue = subtitle_words(cues, rules, sc)
    cache = {}                       # (system, word) -> {lang: cost}
    sys_cues = {}                    # system -> [(cue index, words of that system)]
    for k, words in enumerate(per_cue):
        sy = _cue_system(words, sc)
        if sy is None:
            continue
        sys_cues.setdefault(sy, []).append((k, [x for x in words if x[3] == sy]))
    letters = {}                     # language (None = other) -> weighted letters
    groups = {}                      # language -> {'langs': ranked [(cost, lang)], 'units': , 'letters': , 'system': }
    variant = None
    han = {}
    total = 0
    for sy in sorted(sys_cues, key=lambda s: sc.order.index(s) if s in sc.order else 99):
        cl = sys_cues[sy]
        lw = sc.weight(sy)
        n_sy = sum(n * lw for _, ws in cl for _, n, _, _ in ws)
        total += n_sy
        profs = prof['systems'].get(sy)
        if profs:
            langs = sorted(profs)
            cue_cost, cue_units, cue_letters = [], [], []
            for _, ws in cl:
                cc = dict.fromkeys(langs, 0)
                for w, n, wt, _ in ws:
                    wc = cache.get((sy, w))
                    if wc is None:
                        wc = cache[(sy, w)] = {lg: _word_cost(w, profs[lg], coef) for lg in langs}
                    for lg in langs:
                        cc[lg] += wt * wc[lg]
                cue_cost.append(cc)
                cue_units.append(sum(wt * n for _, n, wt, _ in ws))
                cue_letters.append(sum(n for _, n, _, _ in ws) * lw)

            def pooled(idx):
                return _ranked({lg: sum(cue_cost[i][lg] for i in idx) for lg in langs}, langs)

            def other(i, lg):
                """The cue is clearly in another language than lg (and long enough to tell)."""
                cbest = min((cue_cost[i][x], x) for x in langs)
                return cue_letters[i] >= m['cue_min_letters'] * lw and cbest[1] != lg and \
                    (cue_cost[i][lg] - cbest[0]) * 100 >= m['tau_x100'] * cue_units[i]
            allc = list(range(len(cl)))
            l1 = pooled(allc)[0][1]
            for _ in range(4):
                o = set(i for i in allc if other(i, l1))
                new = pooled([i for i in allc if i not in o] or allc)[0][1]
                if new == l1:
                    break
                l1 = new
            o = set(i for i in allc if other(i, l1))
            l2 = None
            if o and sum(cue_letters[i] for i in o) * 100 >= m['second_min_pct'] * n_sy:
                l2 = pooled(sorted(o))[0][1]
            assign = {}
            for i in allc:
                if i not in o:
                    # A cue too short to tell goes to the main or the second language, whichever fits it better
                    # (Tatoeba's Catalan with English lines: 'Bon vespre!' counted as English made it 71 %, sure).
                    short = l2 and cue_letters[i] < m['cue_min_letters'] * lw
                    assign[i] = l2 if short and cue_cost[i][l2] < cue_cost[i][l1] else l1
                elif l2 and not other(i, l2):
                    assign[i] = l2
                else:
                    assign[i] = min((cue_cost[i][x], x) for x in langs)[1]
            for lg in sorted(set(assign.values())):
                idx = [i for i in allc if assign[i] == lg]
                known = profs[lg]['l']
                dl = profs[lg].get('dl', '')
                letters[lg] = letters.get(lg, 0) + sum(cue_letters[i] for i in idx)
                groups[lg] = {'system': sy, 'langs': pooled(idx), 'units': sum(cue_units[i] for i in idx),
                              'letters': sum(cue_letters[i] for i in idx),
                              'unknown': sum(wt * sum(1 for ch in w if ch != "'" and ch not in known)
                                             for i in idx for w, _, wt, _ in cl[i][1]),
                              'plain': sum(n for i in idx for _, n, _, _ in cl[i][1]),
                              'expected': sum(1 for i in idx for w, _, _, _ in cl[i][1] for ch in w if ch in dl)}
        elif sy == 'cjk':
            for _, ws in cl:
                for w, _, _, _ in ws:
                    for ch in w:
                        s = sc.script(ch)
                        han[s] = han.get(s, 0) + 1
                        if s == 'han':
                            han['hans'] = han.get('hans', 0) + (ch in prof['han']['hans'])
                            han['hant'] = han.get('hant', 0) + (ch in prof['han']['hant'])
                            han['common'] = han.get('common', 0) + (ch in prof['han']['common'])
            cj = m['cjk']
            kana, hanc = han.get('kana', 0), han.get('han', 0)
            lg = cj['japanese'] if kana * 100 >= cj['kana_min_pct'] * (kana + hanc) else cj['chinese']
            if lg == cj['chinese']:
                hs, ht = han.get('hans', 0), han.get('hant', 0)
                if hs >= cj['variant_min'] and hs >= cj['variant_ratio'] * ht:
                    variant = 'zh-Hans'
                elif ht >= cj['variant_min'] and ht >= cj['variant_ratio'] * hs:
                    variant = 'zh-Hant'
            letters[lg] = letters.get(lg, 0) + n_sy
            groups[lg] = {'system': sy, 'langs': [(0, lg)], 'units': n_sy, 'letters': n_sy}
            if lg == cj['chinese']:
                groups[lg]['han_common'] = (han.get('common', 0), hanc)
        else:
            lg = sc.by.get(sy, {}).get('language')
            letters[lg] = letters.get(lg, 0) + n_sy
            if lg:
                groups[lg] = {'system': sy, 'langs': [(0, lg)], 'units': n_sy, 'letters': n_sy}
    det = {'language': None, 'level': None, 'confidence': 0.0, 'candidates': [], 'shares': [], 'mixed': False,
           'letters': total, 'system': None, 'variant': None, 'how': None, 'margin_x100': None, 'fit_percent': None,
           'unknown_letters_permille': None, 'reason': ''}
    if total < m['min_letters']:
        det['reason'] = 'too little text to tell its language'
        return det
    shares = sorted(((-v, lg or '~'), lg) for lg, v in letters.items())
    det['shares'] = [{'language': lg, 'percent': -k[0] * 100 // total} for k, lg in shares if -k[0] * 100 >= total]
    main = shares[0][1]
    if main is None:
        det['reason'] = 'the text is in a script the rules do not know'
        return det
    g = groups[main]
    share = letters[main] * 100 // total
    det['system'] = g['system']
    det['mixed'] = share < m['mixed_pct']
    det['variant'] = variant if main == m['cjk']['chinese'] else None
    c_amount = min(100, 50 + 30 * g['letters'] // m['amount_full'])
    c_share = 100 if share >= m['mixed_pct'] else share * 49 // m['mixed_pct']
    ranked = g['langs']
    margin = None
    missing = None
    if len(ranked) > 1:
        det['how'] = 'words'
        margin = ranked[1][0] - ranked[0][0]
        c_margin = min(100, margin * 100 // m['margin_full'])
        if margin * 100 < m['tie_x100'] * g['units']:
            c_margin = min(c_margin, 49)
        self_cost = prof['systems'][g['system']][main]['self']
        c_fit = 49 if ranked[0][0] * 10000 > m['fit_pct'] * self_cost * g['units'] else 100
        det['unknown_letters_permille'] = g['unknown'] * 1000 // max(1, g['units'])
        if det['unknown_letters_permille'] > m['unknown_letters_permille']:
            c_fit = 49
        dx = prof['systems'][g['system']][main].get('dx', 0)
        expected = g['plain'] * dx
        if expected >= m['expected_letters_min'] * 10000 and g['expected'] * 10000 * 100 < m['expected_letters_pct'] * expected:
            c_fit = 49
            missing = (prof['systems'][g['system']][main]['dl'], g['plain'], g['expected'], expected // 10000)
        det['margin_x100'] = margin * 100 * m['weights']['normal'] // max(1, g['units'] * prof['scale'])
        det['fit_percent'] = ranked[0][0] * 10000 // max(1, self_cost * g['units'])
    else:
        det['how'] = 'script'
        c_margin = c_fit = 100
        if 'unknown' in g:
            # A system of one language with a profile (greek): the script names it, the profile only checks the
            # fit (a text in another code page read as Greek letters fits badly: decode_subtitle_bytes).
            self_cost = prof['systems'][g['system']][main]['self']
            if ranked[0][0] * 10000 > m['fit_pct'] * self_cost * g['units']:
                c_fit = 49
            det['unknown_letters_permille'] = g['unknown'] * 1000 // max(1, g['units'])
            if det['unknown_letters_permille'] > m['unknown_letters_permille']:
                c_fit = 49
            det['fit_percent'] = ranked[0][0] * 10000 // max(1, self_cost * g['units'])
        elif 'han_common' in g:
            # Chinese: most of a real text is common characters; another code page read as GBK is not (rules 1.9).
            common, hanc = g['han_common']
            if hanc >= m['cjk']['common_min'] and common * 100 < m['cjk']['common_pct'] * hanc:
                c_fit = 49
    if det['how'] == 'words' and g['letters'] < m['likely_min_letters']:
        c_amount = min(c_amount, 49)                 # a few words: told only with the operator
    conf = min(c_amount, c_share, c_margin, c_fit)
    det['language'] = main
    det['confidence'] = conf / 100
    det['level'] = 'sure' if conf >= m['sure_pct'] else 'likely' if conf >= m['likely_pct'] else 'check'
    top = ranked[:m['candidates']]
    pts = [max(0, m['margin_full'] - (c - ranked[0][0])) for c, _ in top]
    det['candidates'] = [{'language': lg, 'score': p * 100 // max(1, sum(pts)) / 100} for (_, lg), p in zip(top, pts)]
    raw = None
    if det['how'] == 'script':
        # As in 1.8: the script's letters among all the letters of the cues (brackets and labels included).
        letters_all = [ch for c in cues for ln in c[2] for ch in ln if _is_letter(ch)]
        raw = (sum(1 for ch in letters_all if sc.system(sc.script(ch)) == g['system']), len(letters_all))
    det['reason'] = _text_language_reason(det, g, margin, share, raw, c_fit, rules, prof, missing)
    return det


def _lang_name(lg, rules, prof=None):
    if not lg:
        return 'other'
    e = rules.lang_entry(lg)
    if e.get('en'):
        return e['en']
    for ps in (prof or {}).get('systems', {}).values():
        if lg in ps and ps[lg].get('en'):
            return ps[lg]['en']
    return lg


def _text_language_reason(det, g, margin, share, raw, c_fit, rules, prof, missing=None):
    m = rules.r['text_languages']['method_1_9']
    name = _lang_name(det['language'], rules, prof)
    if det['how'] == 'script':
        why = 'the text is in %s letters (%d of %d)' % (det['system'].capitalize(), raw[0], raw[1])
        if det['system'] == 'cjk':
            why = 'the text is in %s characters (%d, %d %%%s)' % (name, g['letters'], share,
                                                                 ', ' + det['variant'] if det['variant'] else '')
    else:
        second = _lang_name(g['langs'][1][1], rules, prof)
        x100 = det['margin_x100']        # nats per letter x 100 (units are letters x weight 'normal')
        why = 'the text reads as %s (%d letters, %d %%; ahead of %s by %d.%02d per letter)' % (
            name, g['letters'], share, second, x100 // 100, x100 % 100)
        dl = m['distinctive'].get(det['language'])
        if dl:
            why += '; %s letters %s' % (name, ' '.join(dl))
    others = [s for s in det['shares'][1:] if s['percent'] >= 1]
    if others:
        why += '; also ' + ', '.join('%d %% %s' % (s['percent'], _lang_name(s['language'], rules, prof)) for s in others)
    notes = []
    if det['mixed']:
        notes.append('mixed text: check it')
    if det['how'] == 'words' and det['confidence'] * 100 < m['likely_pct'] and not det['mixed']:
        notes.append('close to %s: check it' % ' or '.join(_lang_name(c['language'], rules, prof) for c in det['candidates'][1:]))
    if c_fit < 100:
        if missing:
            notes.append('%d of the %d %s letters (%s) its %d letters would hold: another language? check it' % (
                missing[2], missing[3], _lang_name(det['language'], rules, prof), ' '.join(missing[0]), missing[1]))
        else:
            notes.append('it fits no profile well (another language?): check it')
    return why + (' (%s)' % '; '.join(notes) if notes else '')


def text_language(cues, rules, method=False):
    """(language, weight, why) of a subtitle text; with method=True also how: 'script' or 'words'. Rules 1.9
    (text_language_detail): a sure language weighs language_text, a likely one language_text_weak; a language to
    check gives None here (its candidates are in the detail)."""
    det = text_language_detail(cues, rules)
    w = {'sure': rules.w['language_text'], 'likely': rules.w['language_text_weak']}.get(det['level'])
    if not w:
        return (None, 0.0, det['reason'], None) if method else (None, 0.0, det['reason'])
    return (det['language'], w, det['reason'], det['how']) if method else (det['language'], w, det['reason'])


def words_against_tag(t, lang, rules):
    """Rules 1.3 (text_languages.words_against_tag): the language of a clear tag (not a weak one) that common
    words cannot contradict, because the rules have no word list (or script) for it; else None."""
    cfg = rules.r['text_languages'].get('words_against_tag', {})
    if not cfg.get('needs_list'):
        return None
    tl = rules.r['text_languages']
    profiled = set(lg for ps in rules.profiles['systems'].values() for lg in ps)       # rules 1.9
    for lg, w, src, _ in t.lev:
        clear = src == 'tag' or (src == 'file name' and w >= rules.w['language_tag'])     # a sidecar's .tur.
        if clear and lg != lang and lg not in tl['stopwords'] and lg not in tl.get('scripts', {}) and lg not in profiled:
            return lg
    return None


def _letter_runs(s):
    """The runs of letters of a text (combining marks inside a run are kept)."""
    out, cur = [], []
    for ch in s:
        if _is_letter(ch) or (cur and unicodedata.category(ch)[0] == 'M'):
            cur.append(ch)
        elif cur:
            out.append(''.join(cur))
            cur = []
    if cur:
        out.append(''.join(cur))
    return out


def _ms(x):
    return math.floor(x * 1000 + 0.5)


def bracket_is_caption(inner, sound, cfg, alone=True):
    """Rules 1.10 (text_sdh.caption_*): a bracketed text that is on-screen text, not a sound for deaf viewers: with a
    digit (dates, years), of caption_min_words words or more, or, alone on its line, a name or place card in Title
    Case (2 words or more, every word of 3 letters or more capitalised, some small letters, no sound word:
    '[Sven Nykvist]'). A Title Case name before speech or other tags is a speaker label ('[Maria Vassilaki] Yes.')."""
    if any(unicodedata.category(ch) == 'Nd' for ch in inner):
        return True
    words = inner.split()
    if len(words) >= cfg['caption_min_words']:
        return True
    if not alone or any(w in sound for w in _letter_runs(fold(inner))):
        return False
    long_words = [w for w in (re.sub(r'\W', '', x) for x in words) if len(w) >= 3]
    title_case = bool(long_words) and all(_is_upper(w[0]) for w in long_words)
    return len(words) >= 2 and title_case and any(_is_lower(ch) for ch in inner)    # ALL CAPS is how SDH writes sounds


def text_kind_detail(cues, rules, duration=None, raw_cues=None):
    """Rules 1.9 (subtitle_kinds_rules.text_sdh, .forced): the kind of a subtitle text, a dict. FORCED when few cues
    cover a small part of the running time (the film's duration when known, else the span of the cues); SDH from
    signals in any language: bracketed descriptions ([MUSIC], (rires), full-width brackets), speaker labels (MARIA:,
    WebVTT <v Name>, a capitalised 'Name:' that comes back mixed_label_min times), lines of sound words (the rules'
    list per language) and music notes (weak: full subtitles mark songs too). kind: 'sdh', 'forced', 'full', 'check'
    (weak evidence: full or the candidates) or None (too few cues to tell)."""
    cfg = rules.r['subtitle_kinds_rules']['text_sdh']
    fc = rules.r['subtitle_kinds_rules']['forced_text']
    raw = raw_cues if raw_cues is not None and len(raw_cues) == len(cues) else cues
    n = len(cues)
    sound = set(fold(w) for ws in cfg['sound_words'].values() if isinstance(ws, list) for w in ws)
    sig = {'sound_tags': 0, 'speaker_labels': 0, 'music_notes': 0, 'sound_lines': 0, 'captions': 0}
    det = {'kind': None, 'candidates': [], 'cues': n, 'strong_percent': 0, 'notes_percent': 0, 'signals': sig,
           'coverage_percent': None, 'per_minute_x10': None, 'reason': ''}
    # Forced: few cues over a small part of the running time.
    if n:
        st = [_ms(c[0]) for c in cues]
        en = [_ms(c[1]) for c in cues]
        base = int(duration * 1000) if duration else max(en) - min(st)
        if base > 0:
            cover = sum(max(0, e - s) for s, e in zip(st, en))
            det['coverage_percent'] = cover * 100 // base
            det['per_minute_x10'] = n * 600000 // base
            if base >= fc['min_base_s'] * 1000 and n <= fc['max_cues']:
                if det['coverage_percent'] <= fc['max_cover_pct'] and det['per_minute_x10'] <= fc['max_per_min_x10']:
                    det['kind'], det['candidates'] = 'forced', ['forced']
                    det['reason'] = '%d cues cover %d %% of %d min (%d.%d a minute): forced subtitles' % (
                        n, det['coverage_percent'], base // 60000, det['per_minute_x10'] // 10, det['per_minute_x10'] % 10)
                    return det
                if det['coverage_percent'] <= fc['check_cover_pct'] and det['per_minute_x10'] <= fc['check_per_min_x10']:
                    det['kind'], det['candidates'] = 'check', ['full', 'forced']
                    det['reason'] = 'check it: %d cues cover only %d %% of %d min (forced subtitles?)' % (
                        n, det['coverage_percent'], base // 60000)
                    return det
    small = n < cfg['min_cues']
    # Speaker labels written like names ('Maria:') count when the same name comes back.
    mixed = {}
    for c in raw:
        for ln in c[2]:
            lab = speaker_label(re.sub(r'<[^>]+>|\{[^}]*\}', '', ln).strip().lstrip(DASHES + ' '))
            if lab and not lab[2]:
                mixed[lab[0]] = mixed.get(lab[0], 0) + 1
    strong = 0
    for c in raw:
        f = {'sound_tags': False, 'speaker_labels': False, 'music_notes': False, 'sound_lines': False, 'captions': False}
        for ln in c[2]:
            if re.search(r'<v[ .][^>]*>', ln):
                f['speaker_labels'] = True
            s = re.sub(r'<[^>]+>|\{[^}]*\}', '', ln).strip()
            for b in BRACKETS.finditer(s):
                if any(_is_letter(ch) for ch in b.group(0)):
                    if bracket_is_caption(b.group(0)[1:-1], sound, cfg, s.strip() == b.group(0)):
                        f['captions'] = True              # rules 1.10: on-screen text, no SDH evidence
                    else:
                        f['sound_tags'] = True
            if any(x in s for x in NOTES) or s.startswith('#') or s.endswith('#'):
                f['music_notes'] = True
            s2 = BRACKETS.sub(' ', s)
            for x in NOTES:
                s2 = s2.replace(x, ' ')
            s2 = s2.strip().lstrip(DASHES + ' ')
            lab = speaker_label(s2)
            if lab and (lab[2] or mixed.get(lab[0], 0) >= cfg['mixed_label_min']):
                f['speaker_labels'] = True
            words = _letter_runs(fold(s2))
            cased = [ch for ch in s2 if _is_upper(ch) or _is_lower(ch)]
            caps = len(cased) >= 4 and not any(_is_lower(ch) for ch in cased)
            if words and len(words) <= cfg['sound_line_words'] and any(w in sound for w in words) and \
                    (caps or s2.startswith('*') or len(words) <= 2):
                f['sound_lines'] = True
        for k, v in f.items():
            sig[k] += v
        if f['sound_tags'] or f['speaker_labels'] or f['sound_lines']:
            strong += 1
    det['strong_percent'] = strong * 100 // n
    det['notes_percent'] = sig['music_notes'] * 100 // n
    what = ', '.join('%d %s' % (v, k.replace('_', ' ')) for k, v in sig.items() if v)
    if small:
        # Rules 1.10: a short file (a short film, a trailer) with sound tags in several of its cues
        if strong >= cfg['small_sdh_min'] and det['strong_percent'] >= cfg['small_sdh_pct']:
            det['kind'], det['candidates'] = 'sdh', ['sdh']
            det['reason'] = '%d of %d cues carry sound tags, speaker names or sound lines (%s): SDH' % (strong, n, what)
        elif strong >= cfg['small_check_min']:
            det['kind'], det['candidates'] = 'check', ['full', 'sdh']
            det['reason'] = 'check it: %s in %d cues (SDH?)' % (what, n)
        else:
            det['reason'] = '%d cues: too few to tell SDH from the text' % n
        return det
    if det['strong_percent'] >= cfg['strong_min_pct'] or (strong >= cfg['sdh_min_count'] and
                                                         det['strong_percent'] >= cfg['check_min_pct']):
        det['kind'], det['candidates'] = 'sdh', ['sdh']
        det['reason'] = '%d %% of %d cues carry sound tags, speaker names or sound lines (%s): SDH' % (
            det['strong_percent'], n, what)
    elif det['strong_percent'] >= cfg['check_min_pct'] or det['notes_percent'] >= cfg['notes_check_pct']:
        det['kind'], det['candidates'] = 'check', ['full', 'sdh']
        det['reason'] = 'check it: %s in %d cues (SDH?)' % (what, n)
    else:
        det['kind'], det['candidates'] = 'full', ['full']
        det['reason'] = 'no sound tags in %d cues' % n
    return det


def sibling_kind_detail(cues, siblings, rules):
    """Rules 1.10 (subtitle_kinds_rules.forced_siblings): forced subtitles from the film's other subtitle tracks. The
    reference is the sibling with the most cue time (the film's dialogue as full subtitles see it). This track is
    FORCED when it touches at most covered_max_pct % of the reference's cues (full subtitles, however they are cut,
    touch nearly all), its cue time is at most share_max_pct % of the reference's, at least inside_min_pct % of its
    cues sit inside the reference's cues (half their time or more: the same lines, a few of them), and its cues
    spread over at least spread_min_pct % of the reference's span (an unfinished translation stops early instead);
    'check' up to check_covered_pct %. The reference needs min_ref_cues cues. AD (ad_siblings): at least min_cues
    cues of which at most inside_max_pct % lie inside the cues of a reference of at least its min_ref_cues cues
    that spans span_min_pct % of its span: they fall between the dialogue (an audio-description script). A dict: kind ('forced', 'ad', 'check' or None),
    share_percent, inside_percent, covered_percent, spread_percent, reference (its index in siblings), reason.
    Integers (ms) only."""
    fs = rules.r['subtitle_kinds_rules']['forced_siblings']
    det = {'kind': None, 'share_percent': None, 'inside_percent': None, 'covered_percent': None, 'spread_percent': None,
           'reference': None, 'reason': ''}
    own = sorted((_ms(c[0]), _ms(c[1])) for c in cues if c[1] > c[0])
    ads = rules.r['subtitle_kinds_rules'].get('ad_siblings')
    min_ref = min(fs['min_ref_cues'], ads['min_ref_cues']) if ads else fs['min_ref_cues']
    best, best_t = None, 0
    for k, sib in enumerate(siblings):
        t = sum(max(0, _ms(c[1]) - _ms(c[0])) for c in sib)
        if len(sib) >= min_ref and t > best_t:
            best, best_t = k, t
    if best is None or not own:
        det['reason'] = 'no full subtitles of the same film to compare with'
        return det
    ref = sorted((_ms(c[0]), _ms(c[1])) for c in siblings[best] if c[1] > c[0])
    own_t = sum(e - s for s, e in own)
    if len(own) >= len(ref):
        det['reason'] = "the most cues of the film's subtitles: nothing fuller to compare with"
        return det
    det['reference'] = best
    det['share_percent'] = own_t * 100 // best_t
    starts = [s for s, _ in ref]
    inside = 0
    for s, e in own:
        i = bisect.bisect_right(starts, e)
        lap = 0
        j = i - 1
        while j >= 0 and ref[j][1] > s:
            lap += max(0, min(e, ref[j][1]) - max(s, ref[j][0]))
            j -= 1
        if lap * 2 >= e - s:
            inside += 1
    det['inside_percent'] = inside * 100 // len(own)
    ostarts = [a for a, _ in own]
    touched = 0
    for s, e in ref:
        j = bisect.bisect_left(ostarts, e) - 1
        while j >= 0 and own[j][1] > s:
            if min(e, own[j][1]) > max(s, own[j][0]):
                touched += 1
                break
            j -= 1
    det['covered_percent'] = touched * 100 // len(ref)
    span_ref = max(1, ref[-1][1] - ref[0][0])
    det['spread_percent'] = (own[-1][1] - own[0][0]) * 100 // span_ref
    own_span = max(1, own[-1][1] - own[0][0])
    ref_over = max(0, min(own[-1][1], ref[-1][1]) - max(own[0][0], ref[0][0])) * 100 // own_span
    if ads and len(own) >= ads['min_cues'] and det['inside_percent'] <= ads['inside_max_pct'] and             ref_over >= ads['span_min_pct']:
        det['kind'] = 'ad'
        det['reason'] = ('%d cues, only %d %% of them inside the lines of the fullest subtitles (%d cues): they fall '
                         'between the dialogue: an audio-description script' % (len(own), det['inside_percent'], len(ref)))
        return det
    if len(ref) < fs['min_ref_cues']:
        det['reason'] = 'the fullest other subtitles have %d cues: too few to tell forced subtitles' % len(ref)
        return det
    if det['inside_percent'] >= fs['inside_min_pct'] and det['spread_percent'] >= fs['spread_min_pct']:
        what = '%d cues touch %d %% of the lines of the fullest subtitles (%d cues; %d %% of its time), %d %% of '                'them inside its lines' % (len(own), det['covered_percent'], len(ref), det['share_percent'],
                                          det['inside_percent'])
        if det['covered_percent'] <= fs['covered_max_pct'] and det['share_percent'] <= fs['share_max_pct']:
            det['kind'], det['reason'] = 'forced', what + ': forced subtitles'
        elif det['covered_percent'] <= fs['check_covered_pct']:
            det['kind'], det['reason'] = 'check', 'check it: ' + what + ' (forced subtitles?)'
    return det


def text_kind(cues, rules, duration=None, raw_cues=None):
    """(kind, why): 'sdh', 'forced' or 'full' from the text (text_kind_detail), None when too few cues or to check."""
    det = text_kind_detail(cues, rules, duration, raw_cues)
    return (det['kind'] if det['kind'] != 'check' else None), det['reason']


READABILITY_DEFAULT = {'max_lines': 2, 'max_chars': 42, 'max_cps': 17, 'min_s': 1.0, 'max_s': None, 'one_sentence': False}
_SENTENCE_END = '[.!?\u2026;\u00b7\u0387\u037e]+'


def readability_profile(kind, for_version, rules):
    """Rules 1.16 (subtitle_kinds_rules.readability): (profile name, limits) of a subtitle kind. limits: max_lines,
    max_chars, max_cps, min_s, max_s, one_sentence (None = not checked); all None when the text is never shown (the easy
    dub's lines, the reader text). A rules file without the table gives the delivery specification's limits."""
    rb = rules.r['subtitle_kinds_rules'].get('readability')
    if not rb:
        return 'default', dict(READABILITY_DEFAULT)
    name = rb['profile_of'].get(kind, 'default') if kind else 'default'
    over = (rb.get('for_version') or {}).get(for_version or '', {})
    if kind in over:
        name = over[kind]
    if name is None:
        return 'none', dict.fromkeys(READABILITY_DEFAULT)
    prof = rb['profiles'][name]
    return name, {k: prof.get(k) for k in READABILITY_DEFAULT}


def count_sentences(lines, rules=None):
    """Rules 1.16: the sentences of a cue: its lines joined, cut after a sentence end that whitespace and more text follow."""
    text = ' '.join(x.strip() for x in lines).strip()
    if not text:
        return 0
    end = ((rules.r['subtitle_kinds_rules'].get('readability') or {}).get('sentence_end') if rules else None) or _SENTENCE_END
    return 1 + len(re.findall('(?:%s)\\s+(?=\\S)' % end, text))


def subtitle_quality(cues, limits=None, profile=None, rules=None):
    """Delivery spec section 6: at most 2 lines of about 42 characters, at most 17 characters per
    second, each subtitle at least 1 s. Rules 1.16: limits (readability_profile) per kind of subtitle; the counts keep their
    names (over_2_lines counts the cues over max_lines, ...). With other limits than the specification's the result also has
    'profile', 'limits', 'over_max_s' and 'multi_sentence'."""
    lim = READABILITY_DEFAULT if limits is None else limits
    custom = lim != READABILITY_DEFAULT
    q = {'cues': len(cues), 'over_2_lines': 0, 'over_42_chars': 0, 'over_17_cps': 0, 'under_1s': 0}
    if custom:
        q.update({'over_max_s': 0, 'multi_sentence': 0, 'profile': profile, 'limits': dict(lim)})
    for start, end, lines in cues:
        d = max(0.001, end - start)
        if lim['max_lines'] is not None and len(lines) > lim['max_lines']:
            q['over_2_lines'] += 1
        if lim['max_chars'] is not None and any(len(x) > lim['max_chars'] for x in lines):
            q['over_42_chars'] += 1
        if lim['max_cps'] is not None and sum(len(x) for x in lines) / d > lim['max_cps']:
            q['over_17_cps'] += 1
        if lim['min_s'] is not None and d < lim['min_s']:
            q['under_1s'] += 1
        if custom and lim['max_s'] is not None and d > lim['max_s']:
            q['over_max_s'] += 1
        if custom and lim['one_sentence'] and count_sentences(lines, rules) > 1:
            q['multi_sentence'] += 1
    return q


_LEVEL_RANK = {'sure': 3, 'likely': 2, 'check': 1}
_ODD_CATEGORIES = ('Sk', 'Sm', 'Sc', 'So', 'Co', 'Cn', 'Cc', 'Cf')
_ODD_SYSTEMS = ('latin', 'greek', 'cyrillic')     # Persian's zero-width non-joiner is a letter joiner there


def decode_subtitle_bytes(raw, rules=None):
    """Rules 1.9 (subtitle_encodings): (text, encoding) of a subtitle file's bytes. A BOM decides (UTF-8, UTF-16);
    UTF-16 without one is told by its zero bytes; valid UTF-8 is UTF-8. Else each legacy code page of the rules
    that decodes the bytes without an error is read by text_language_detail (its first sample_cues cues), and the
    best reading wins: fewer odd words (letters of two writing systems, half-width katakana, or a symbol or control
    character inside a Latin, Greek or Cyrillic word), its level (sure, likely, check; a profile's fit over fit_pct counts as check),
    confidence, fewer letters unknown to the profile, the better fit, then the rules' order (Windows Greek first).
    Real files (the Blender open movies' Arabic, Bulgarian, Hebrew, Chinese and Thai subtitles) were read as Greek
    before; an Italian one is Mac Roman."""
    if raw[:3] == b'\xef\xbb\xbf':
        return raw[3:].decode('utf-8', 'replace'), 'utf-8'
    if raw[:2] in (b'\xff\xfe', b'\xfe\xff'):
        enc = 'utf-16-le' if raw[:2] == b'\xff\xfe' else 'utf-16-be'
        return raw[2:].decode(enc, 'replace'), enc
    half = len(raw) // 2
    if half >= 8:
        odd, even = raw[1::2].count(0), raw[0::2].count(0)
        if odd * 10 >= half * 3 and even * 10 < half:
            return raw.decode('utf-16-le', 'replace'), 'utf-16-le'
        if even * 10 >= half * 3 and odd * 10 < half:
            return raw.decode('utf-16-be', 'replace'), 'utf-16-be'
    try:
        return raw.decode('utf-8'), 'utf-8'
    except UnicodeDecodeError:
        pass
    rules = rules or Rules()
    se = rules.r['subtitle_encodings']
    fit_pct = rules.r['text_languages']['method_1_9']['fit_pct']
    sc = _Scripts(rules)
    best = None
    for i, enc in enumerate(se['legacy']):
        try:
            text = raw.decode(enc)
        except UnicodeDecodeError:
            continue
        cues = parse_cues(text)[:se['sample_cues']]
        mixed = 0                    # odd words: of two writing systems ('sκ', 'perchи'), a letter beyond ASCII of
        for c in cues:               # another system than the cue's ('ι' for 'È'), a symbol ('pi¨'), half-width kana
            cw = [(_chunk_words(chunk, sc), chunk) for ln in c[2] for chunk in ln.split()]
            tot = {}
            for ws, _ in cw:
                for _, n, _, s in ws:
                    tot[s] = tot.get(s, 0) + n
            dom = max(sorted(tot), key=lambda s: tot[s]) if tot else None
            for ws, chunk in cw:
                sy = set(x[3] for x in ws)
                if len(sy) > 1 or any(0xFF61 <= ord(ch) <= 0xFF9F for ch in chunk) or any(
                        ord(ch) >= 128 and (_is_letter(ch) or unicodedata.category(ch)[0] == 'M') and
                        sc.system(sc.script(ch)) not in (dom, 'other') for ch in chunk) or \
                        sy and sy <= set(_ODD_SYSTEMS) and any(
                            ord(ch) >= 128 and unicodedata.category(ch) in _ODD_CATEGORIES for ch in chunk):
                    mixed += 1
        d = text_language_detail(cues, rules)
        fit = d['fit_percent']
        level = 'check' if fit is not None and fit > fit_pct else d['level']
        key = (-mixed, _LEVEL_RANK.get(level, 0), int(round(d['confidence'] * 100)),
               -(d['unknown_letters_permille'] or 0), -(fit or 0), -i)
        if best is None or key > best[0]:
            best = (key, text, enc)
    if best:
        return best[1], best[2]
    enc = se['legacy'][0]
    return raw.decode(enc, 'replace'), enc


def subtitle_charset(encoding, rules):
    """The ffmpeg -sub_charenc name of a legacy code page (None for UTF-8 and UTF-16, which ffmpeg reads itself)."""
    return rules.r['subtitle_encodings']['charset'].get(encoding) if encoding else None


def read_subtitle_text(ffmpeg, path, stream=None, rules=None, info=None):
    """SRT text of a subtitle file or of embedded text stream s:<stream> (ffmpeg converts ASS, WebVTT and
    mov_text). None for image subtitles or on failure. Also says whether a file was valid UTF-8 (UTF-16 is not);
    info (a dict) gets the file's 'encoding' (decode_subtitle_bytes)."""
    utf8 = None
    if stream is None and path.lower().endswith(('.srt', '.vtt')):
        raw = open(path, 'rb').read()
        text, enc = decode_subtitle_bytes(raw, rules)
        utf8 = enc == 'utf-8'
        if info is not None:
            info['encoding'] = enc
        return text, utf8
    if not ffmpeg:
        return None, utf8
    cmd = [ffmpeg, '-v', 'error', '-nostdin', '-i', path]
    cmd += ['-map', '0:s:%d' % stream] if stream is not None else []
    cmd += ['-f', 'srt', '-']
    r = subprocess.run(cmd, capture_output=True)
    if r.returncode:
        return None, utf8
    return r.stdout.decode('utf-8', 'replace'), utf8


SIDECAR_RX = re.compile(r'^(?P<base>.+?)\.(?P<lang>[A-Za-z]{2,3}(?:-[A-Za-z0-9]{2,8})*)(?:\.(?P<tags>[A-Za-z.]+?))?'
                        r'(?P<ext>\.[A-Za-z0-9]+)$')


def owner_bases(film, rules):
    """(root folder or None, [base names]) of a film: rules 1.11 (owner_folders): a film in FINAL\\<film>.master*.mkv
    has its root one folder up and the base name without the master suffix."""
    of = rules.r.get('owner_folders') or {}
    d = os.path.dirname(os.path.abspath(film))
    base = os.path.splitext(os.path.basename(film))[0]
    bases = [base] + [base[:-len(x)] for x in of.get('master_suffixes', []) if base.endswith(x) and len(base) > len(x)]
    root = os.path.dirname(d) if os.path.basename(d) in of.get('film_folders', []) else None
    if root is None and any(os.path.isdir(os.path.join(d, f)) for f in of.get('sidecar_folders', [])):
        root = d                                  # the film at its folder's top, subtitles\ beside it
    return root, bases


def sidecar_alternative(name, base, rules):
    """Rules 1.11: the alternatives word in a sidecar's name ('.el.claude_code.srt', '.el.ref.srt'), else None."""
    alts = [a.lower() for a in (rules.r.get('owner_folders') or {}).get('alternatives', [])]
    middle = name[len(base) + 1:].rsplit('.', 1)[0] if name.startswith(base + '.') else ''
    for part in middle.split('.'):
        if part.strip().lower() in alts:
            return part.strip()
    return None


def sidecar_base(name, bases, rules):
    """Rules 1.11 follow-up (2026-10-29): the base name a sidecar's file name starts with, or None: <base>. as before, or
    <base>_<year>. (our voicer writes FINAL\\Title_Year.ell.sdh.srt for Title.master.mkv). The result keeps the year,
    so name[len(base):] is the rest (.ell.sdh.srt)."""
    of = rules.r.get('owner_folders') or {}
    yr = of.get('title_year')
    for b in bases:
        if name.startswith(b + '.'):
            return b
        m = re.match(re.escape(b) + '(?:' + yr + r')(?=\.)', name) if yr else None
        if m:
            return m.group(0)
    return None


def in_film_folder(film, rules):
    """True when the film sits in one of our film folders (FINAL\\, Audio Description\\ ...)."""
    of = rules.r.get('owner_folders') or {}
    return os.path.basename(os.path.dirname(os.path.abspath(film))) in of.get('film_folders', [])


def prefer_sidecars(items):
    """Rules 1.11 follow-up (2026-10-29): which of a film's recognised subtitle files stay. items: [{'folder': 'film' (the
    film's own folder, FINAL\\) | 'subtitles' | 'script' | 'dub' ..., 'final': the film's own folder is an owner film folder,
    'coded': the file name carries a language code, 'language': T code read from the name or the text (None: unknown),
    'kind': 'full' | 'sdh' | 'forced' | 'ad'}]; returns [(keep, why)] in the same order. Per (language, kind): files in
    the film's owner folder (FINAL\\) beat files elsewhere; then a file with a language code in its name beats one without.
    dub\\ files and files of an unknown language are never dropped."""
    out = [(True, None)] * len(items)
    groups = {}
    for i, it in enumerate(items):
        if it['folder'] != 'dub' and it.get('language'):
            groups.setdefault((it['language'], it['kind']), []).append(i)
    for idx in groups.values():
        keep, why = idx, {}
        fin = [i for i in keep if items[i]['folder'] == 'film' and items[i].get('final')]
        if fin and len(fin) < len(keep):
            why = {i: 'FINAL has the final one' for i in keep if i not in fin}
            keep = fin
        cod = [i for i in keep if items[i].get('coded')]
        if cod and len(cod) < len(keep):
            why.update({i: 'a file with a language code in its name wins (this one is older)' for i in keep if i not in cod})
            keep = cod
        for i in idx:
            if i not in keep:
                out[i] = (False, why[i])
    return out


def owner_masters(names, rules):
    """Rules 1.11 follow-up: the film files of an owner film folder (FINAL\\) given as file names: {'used': [...],
    'ignored': [{'name', 'why'}]}. A routed layout file (<film>.master_8ch.mkv, .master_4ch: layout_masters) is ignored
    when the folder has a plain <film>.master.* (the player does the routing); of a plain master, master_ext_order
    (.mkv before .mp4) puts the preferred container first. Other files are none of its business."""
    of = rules.r.get('owner_folders') or {}
    lay = of.get('layout_masters', [])
    order = of.get('master_ext_order', [])
    vid = tuple(order) + ('.mov', '.m4v', '.avi')
    suf = [x for x in of.get('master_suffixes', []) if x not in lay]
    plain, layout = {}, {}
    for n in sorted(names):
        stem, ext = os.path.splitext(n)
        if ext.lower() not in vid:
            continue
        for x in lay:
            if stem.endswith(x):
                layout.setdefault(stem[:-len(x)], []).append(n)
        for x in suf:
            if stem.endswith(x):
                plain.setdefault(stem[:-len(x)], []).append(n)
    used, ignored = [], []
    for title in sorted(set(plain) | set(layout)):
        pl = sorted(plain.get(title, []), key=lambda n: (order.index(os.path.splitext(n)[1].lower())
                                                         if os.path.splitext(n)[1].lower() in order else 99, n))
        if pl:
            used += pl
            ignored += [{'name': n, 'why': 'a routed copy of %s: the player does the routing' % pl[0]}
                        for n in layout.get(title, [])]
        else:
            used += layout.get(title, [])
    return {'used': used, 'ignored': ignored}


def find_sidecars(film, rules, skipped=None):
    """The film's subtitle files: next to it (film.*.srt ...), and (rules 1.11, owner_folders) in the subtitles\\ and
    script\\ folders of the film's root when it sits in FINAL\\; alternatives left out, an .srt before a .vtt of the same
    name, the same text once. `skipped` (a list) gets (path, why) of what was left out."""
    of = rules.r.get('owner_folders') or {}
    d = os.path.dirname(os.path.abspath(film))
    root, bases = owner_bases(film, rules)
    exts = tuple(rules.r['subtitle_kinds_rules']['sidecar_extensions'])
    exts_l = tuple(e.lower() for e in exts)
    own = in_film_folder(film, rules) and any(sidecar_base(n, bases, rules) and n.lower().endswith(exts_l)
                                              for n in os.listdir(d))
    # Rules 1.11 follow-up: FINAL\\ has the final subtitles: subtitles\\ (voicer's working files) is not read
    folders = [f for f in of.get('sidecar_folders', []) if not (own and f in of.get('final_replaces_folders', []))]
    dirs = [d] + ([os.path.join(root, f) for f in folders if os.path.isdir(os.path.join(root, f))] if root else [])
    dub = of.get('dub_files') or {}
    pref = of.get('prefer_ext', [])
    found = []
    for rank, dd in enumerate(dirs + ([os.path.join(root, dub.get('folder', 'dub'))] if root and dub else [])):
        if not os.path.isdir(dd):
            continue
        in_dub = rank == len(dirs)
        for name in sorted(os.listdir(dd)):
            if not name.lower().endswith(exts):
                continue
            base = sidecar_base(name, bases, rules)
            if base is None:
                continue
            path = os.path.join(dd, name)
            if in_dub:                    # dub\: only the final dub lines and the original dialogue (rules 1.11)
                if name[len(base):] not in (dub.get('dub', '.dub.srt'), dub.get('original', '.dub.orig.srt')):
                    if skipped is not None:
                        skipped.append((path, 'a working file of the dub (only .dub.srt and .dub.orig.srt are read)'))
                    continue
                found.append((path, base, rank))
                continue
            junk = re.search(of.get('copy_names', r'(?i)(^|[^a-z])old([^a-z]|$)| \.|-1\.'), name[len(base):])
            alt = sidecar_alternative(name, base, rules)
            if alt or junk:
                if skipped is not None:
                    skipped.append((path, ("an alternative ('.%s.'): the plain file is the film's" % alt) if alt else
                                    'a copy (OLD, -1 or a stray space in its name)'))
                continue
            found.append((path, base, rank))
    out, stems, seen = [], {}, {}
    for path, base, rank in sorted(found, key=lambda x: (x[2], os.path.splitext(x[0])[1].lower() not in pref,
                                                          pref.index(os.path.splitext(x[0])[1].lower())
                                                          if os.path.splitext(x[0])[1].lower() in pref else 99, x[0])):
        stem = os.path.splitext(os.path.basename(path))[0]
        key = (os.path.dirname(path), stem)
        if key in stems:
            if skipped is not None:
                skipped.append((path, 'the same subtitles as %s' % os.path.basename(stems[key])))
            continue
        try:
            with open(path, 'rb') as f:
                h = (os.path.basename(path).split('.', 1)[-1], hash(f.read()))
        except OSError:
            continue
        if h in seen and os.path.dirname(seen[h]) != os.path.dirname(path):    # one text in two folders
            if skipped is not None:
                skipped.append((path, 'the same text as %s' % seen[h]))
            continue
        stems[key], seen[h] = path, path
        out.append(path)
    return out                                    # the film's folder, subtitles\\, script\\, then dub\\


READER_KINDS = ('reader', 'easy_reader')       # rules 1.16: the phone's multi-voice reader files


def reader_voices_path(srt_path, rules):
    """Rules 1.16: <film_id>.<lang3>[.easy].reader.srt belongs to <film_id>.<lang3>[.easy].voices.json (same folder)."""
    cfg = rules.r['subtitle_kinds_rules']['reader_files']
    stem = os.path.splitext(srt_path)[0]
    if stem.lower().endswith('.reader'):
        stem = stem[:-len('.reader')]
    return stem + cfg['voices_suffix']


def reader_label(line, name_max=40):
    """(name, text) of a reader line 'Name: text' (the first colon, ASCII or full-width, within name_max code points and
    followed by a space or the end), else None."""
    ends = [i for i in (line.find(':'), line.find('\uff1a')) if i >= 0]
    if not ends:
        return None
    i = min(ends)
    name = line[:i].strip()
    if not name or len(name) > name_max or line[i + 1:i + 2] not in ('', ' '):
        return None
    return name, line[i + 1:].strip()


def reader_pair_check(cues, voices, rules, voices_file=None, read_error=None, film_id=None):
    """Rules 1.16: the reader text (cues as parse_cues gives them, tags kept or not) against its voices map (the parsed
    <film_id>.<lang3>.voices.json, None when there is no file). {'cues', 'speakers': {name: cues}, 'voices_file',
    'problems': [{'code', 'level' ('X' fix, '!' remark), 'detail'}], 'ok' (no X), 'fallback': names read through the
    fallback entry}. Codes: voices_missing, voices_unreadable, voices_version, voices_film_id, cue_no_label,
    cue_many_speakers, name_unmapped, gender_bad, voice_bad, narrator_many, narrator_shared."""
    cfg = rules.r['subtitle_kinds_rules']['reader_files']
    out = {'cues': len(cues), 'speakers': {}, 'voices_file': voices_file, 'problems': [], 'fallback': [], 'ok': True}
    P = out['problems']
    no_label, many = [], []
    for k, c in enumerate(cues, 1):
        lines = [re.sub(r'<[^>]+>|\{[^}]*\}', '', x).strip() for x in c[2]]
        labels = [reader_label(x, cfg['name_max']) for x in lines]
        got = [x for x in labels if x]
        if not got:
            no_label.append(k)
            continue
        if len(got) > 1:
            many.append(k)
        out['speakers'][got[0][0]] = out['speakers'].get(got[0][0], 0) + 1
    if no_label:
        P.append({'code': 'cue_no_label', 'level': '!', 'detail': no_label})
    if many:
        P.append({'code': 'cue_many_speakers', 'level': '!', 'detail': many})
    if voices is None and read_error is None:
        P.append({'code': 'voices_missing', 'level': '!', 'detail': None})
    elif read_error is not None or not isinstance(voices, dict) or not isinstance(voices.get('voices'), dict):
        P.append({'code': 'voices_unreadable', 'level': 'X', 'detail': read_error or 'no "voices" object'})
    else:
        if voices.get('version') != cfg['version']:
            P.append({'code': 'voices_version', 'level': '!', 'detail': voices.get('version')})
        if film_id and voices.get('film_id') not in (None, film_id):
            P.append({'code': 'voices_film_id', 'level': '!', 'detail': voices.get('film_id')})
        vm = voices['voices']
        fb = vm.get(cfg['fallback_name'])
        out['fallback'] = sorted(n for n in out['speakers'] if n not in vm and isinstance(fb, dict))
        unmapped = sorted(n for n in out['speakers'] if n not in vm and not isinstance(fb, dict))
        if unmapped:
            P.append({'code': 'name_unmapped', 'level': 'X', 'detail': unmapped})
        bad_g, bad_v, narrators = [], [], []
        for name, e in sorted(vm.items()):                  # by name: the same order in every port
            e = e if isinstance(e, dict) else {}
            g, v = e.get('gender'), e.get('voice')
            if g not in cfg['genders']:
                bad_g.append([name, g])
            has_v = 'voice' in e
            if (has_v or g in ('F', 'M')) and not (isinstance(v, int) and not isinstance(v, bool) and
                                                   cfg['voice_min'] <= v <= cfg['voice_max']):
                bad_v.append([name, v])
            if e.get('narrator') is True:
                narrators.append(name)
        if bad_g:
            P.append({'code': 'gender_bad', 'level': 'X', 'detail': bad_g})
        if bad_v:
            P.append({'code': 'voice_bad', 'level': 'X', 'detail': bad_v})
        if len(narrators) > 1:
            P.append({'code': 'narrator_many', 'level': 'X', 'detail': narrators})
        elif narrators:
            ne = vm[narrators[0]]
            shared = sorted(n for n, e in vm.items() if n != narrators[0] and isinstance(e, dict) and
                            e.get('gender') == ne.get('gender') and 'voice' in e and e.get('voice') == ne.get('voice'))
            if shared:
                P.append({'code': 'narrator_shared', 'level': 'X', 'detail': [narrators[0]] + shared})
    out['ok'] = not any(x['level'] == 'X' for x in P)
    return out


def reader_orphans(film, subs, rules):
    """Rules 1.16: voices files in the film's own folder whose reader text (<same name>.reader.srt) is not among the
    film's subtitle files: [file]."""
    cfg = rules.r['subtitle_kinds_rules']['reader_files']
    d = os.path.dirname(os.path.abspath(film))
    bases = owner_bases(film, rules)[1]
    have = set(os.path.normcase(os.path.abspath(t.file)) for t in subs if t.file and t.role in READER_KINDS)
    out = []
    for name in sorted(os.listdir(d)):
        if name.lower().endswith(cfg['voices_suffix']) and sidecar_base(name, bases, rules):
            stem = name[:-len(cfg['voices_suffix'])]
            if not any(os.path.normcase(os.path.join(d, stem + '.reader' + e)) in have for e in ('.srt', '.vtt')):
                out.append(os.path.join(d, name))
    return out


def ignored_copies(film, subs, rules):
    """Rules 1.11: subtitle files of the film in the root's other folders (older copies the import ignores:
    'Audio Description3', 'New folder', 'dinner' ...) whose kind the film has no file of: [{file, kind}] for
    us to confirm (never used silently)."""
    of = rules.r.get('owner_folders') or {}
    root, bases = owner_bases(film, rules)
    if not root:
        return []
    have = set(t.role for t in subs if t.role in ('sdh', 'full', 'ad', 'easy', 'easy_ad') + READER_KINDS)
    used = set(os.path.normcase(os.path.abspath(t.file)) for t in subs if t.file)
    skip = set(of.get('sidecar_folders', [])) | {of.get('dub_files', {}).get('folder', 'dub')} |         {os.path.basename(os.path.dirname(os.path.abspath(film)))}
    out = []
    for dd in sorted(os.listdir(root)):
        full = os.path.join(root, dd)
        if dd in skip or not os.path.isdir(full):
            continue
        for name in sorted(os.listdir(full)):
            base = next((b for b in bases if name.startswith(b)), None)
            if not base or not name.lower().endswith(('.srt', '.vtt')):
                continue
            kind = sidecar_name_info(name.replace(' .', '.'), rules)[1] or 'full'
            if kind not in have and os.path.normcase(os.path.abspath(os.path.join(full, name))) not in used:
                out.append({'file': os.path.join(full, name), 'kind': kind})
    return out


def cue_speakers_from_words(cues, words, rules):
    """Rules 1.11 (transcripts): the speaker of each cue from a transcript's words [{start, end, speaker_name or
    speaker}]: the one with most of the cue's time, when that is at least min_share_pct % of the words' time in the
    cue; else None. Integer ms."""
    mn = (rules.r.get('transcripts') or {}).get('min_share_pct', 50)
    ws = sorted(((_ms(w['start']), _ms(w['end']), str(w.get('speaker_name') or w.get('speaker')))
                 for w in words if w.get('end', 0) > w.get('start', 0)), key=lambda x: x[0])
    starts = [w[0] for w in ws]
    out = []
    for c in cues:
        a, b = _ms(c[0]), _ms(c[1])
        share = {}
        i = max(0, bisect.bisect_right(starts, a) - 1)
        while i < len(ws) and ws[i][0] < b:
            lap = min(b, ws[i][1]) - max(a, ws[i][0])
            if lap > 0:
                share[ws[i][2]] = share.get(ws[i][2], 0) + lap
            i += 1
        if share:
            best = max(sorted(share), key=lambda k: share[k])
            out.append(best if share[best] * 100 >= mn * sum(share.values()) else None)
        else:
            out.append(None)
    return out


def dub_sheet_words(path):
    """Rules 1.11: our dubbing sheet (<film>.dub.csv: speaker, start_time, end_time, ...) as transcript words
    [{start, end, speaker_name}] for cue_speakers_from_words."""
    import csv
    out = []

    def secs(x):
        h, m, sec = (x or '0:0:0').replace(',', '.').split(':')
        return int(h) * 3600 + int(m) * 60 + float(sec)
    with open(path, encoding='utf-8-sig', newline='') as f:
        for r in csv.DictReader(f):
            try:
                out.append({'start': secs(r['start_time']), 'end': secs(r['end_time']), 'speaker_name': r.get('speaker')})
            except (KeyError, ValueError):
                continue
    return out


def events_for_sdh(raw_cues, events, rules):
    """Rules 1.11 (events): our sound-event labels [{start, end, label}] as SDH sound cues where his SDH
    (raw_cues, tags kept) has no sound cue within tolerance_ms: (added [(start_ms, end_ms, label)], labels after
    merging, labels the SDH already covers). Labels: the same label within 500 ms merged, under min_ms left out."""
    cfg = rules.r.get('events') or {}
    tol, mn = cfg.get('tolerance_ms', 500), cfg.get('min_ms', 300)
    evs = []
    for e in sorted(events, key=lambda e: e['start']):
        a, b, lab = _ms(e['start']), _ms(e['end']), (e.get('label') or '').strip()
        if evs and evs[-1][2] == lab and a - evs[-1][1] <= 500:
            evs[-1][1] = max(evs[-1][1], b)
        elif lab:
            evs.append([a, b, lab])
    evs = [e for e in evs if e[1] - e[0] >= mn]
    snd = []
    for c in raw_cues:
        if any(any(_is_letter(ch) for ch in m.group(0)) for ln in c[2] for m in BRACKETS.finditer(ln)) or \
                any(n in ln for ln in c[2] for n in NOTES):
            snd.append((_ms(c[0]), _ms(c[1])))
    added, covered = [], 0
    for a, b, lab in evs:
        if any(sa - tol <= b and a <= sb + tol for sa, sb in snd):
            covered += 1
        else:
            added.append((a, b, lab))
    return added, len(evs), covered


def sidecar_name_info(path, rules):
    """(language T code or None, kind or None, default flag, reasons) from a name like film.ell.sdh.srt."""
    name = os.path.basename(path)
    parts = name.split('.')
    ext = parts[-1] if len(parts) > 1 else ''
    words = [w.strip() for w in parts[1:-1]] if len(parts) > 2 else []         # 'film.ad .srt'
    lang, kind, default, why = None, None, False, []
    easy = reader = False
    ft = rules.r['subtitle_kinds_rules']['file_tags']
    split = []
    for wd in words:
        # Rules 1.9: 'eng-sdh', 'en_HI', 'ell-forced': a language joined to a kind tag.
        sub = re.split(r'[-_ ]+', wd)
        if len(sub) > 1 and any(x.lower() in ft['sdh'] + ft['forced'] + ft.get('ad', []) + ft.get('easy', []) for x in sub[1:]) and                 wd.lower() not in ft['sdh'] + ft.get('ad', []):
            split += sub
        else:
            split.append(wd)
    for wd in split:
        lw = wd.lower()
        t, how = rules.language(wd)
        if t and lang is None and (rules.lang_entry(t) or re.fullmatch(r'[a-z]{2,3}(-[a-z0-9]+)*', lw)):
            if rules.lang_entry(t):
                lang = t
                why.append("file name: '.%s.' %s" % (wd, how.replace("language tag '%s' " % wd.replace('_', '-'), '')))
                continue
        if lw in ft.get('reader', []) and lang is not None:     # rules 1.16: film.ell.reader.srt, after the language
            reader = True
            why.append("file name: '.%s.' = the reader text (one 'Name: text' per cue, for the phone's voices)" % wd)
        elif lw in ft.get('adtrack', []) and lang is not None:     # rules 1.16: film.ell.easy.adtrack.srt
            why.append("file name: '.adtrack.' = the subtitles for the AD sound track (timed to the Easy+AD version's voices)")
        elif lw in ft.get('ad', []):
            kind = 'ad'                              # rules 1.10: an audio-description script
            why.append("file name: '.%s.' = audio description" % wd)
        elif lw in ft['sdh']:
            kind = 'sdh'
            why.append("file name: '.%s.' = SDH" % wd)
        elif lw in ft['forced']:
            kind = 'forced'
            why.append("file name: '.%s.' = forced" % wd)
        elif lw in ft.get('easy', []) and lang is not None:     # rules 1.15: after the language (film.ell.easy.srt)
            easy = True
            why.append("file name: '.%s.' = easy-language subtitles" % wd)
        elif lw in ft['default']:
            default = True
        elif lw in ft.get('dub', []):
            kind = kind or 'full'
            why.append("file name: '.%s.' = the dub's lines (what the dubbed voice says)" % wd)
        elif lw in ft.get('orig', []):
            why.append("file name: '.%s.' = the original dialogue" % wd)
    if easy:
        # Rules 1.15: '.easy.' makes the easy-language subtitles (full text by default), with '.ad.' the easy version's AD
        # text; the older kinds win over it (film.ell.easy.sdh.srt is SDH). '.dub.' (the easy dub's lines)
        # keeps the kind easy and is read by _owner_extras (for_version) as before.
        if kind in (None, 'full'):
            kind = 'easy'
        elif kind == 'ad':
            kind = 'easy_ad'
        why = [r for r in why if "= easy-language" not in r] if kind in ('sdh', 'forced') else why
    if reader:
        # Rules 1.16: '.reader.' makes the reader text (the phone's multi-voice reader), '.easy.reader.' the easy one: kinds of
        # their own, so neither is a second full or easy subtitle of the language (a display list never shows them).
        kind = 'easy_reader' if easy else 'reader'
    return lang, kind, default, why, ext.lower()


def adtrack_title(text, rules):
    """Rules 1.16 (subtitle_kinds_rules.adtrack): (text to read the keywords from, hit) of an embedded subtitle's title. A
    phrase naming the AD sound track («ήχο με περιγραφή», 'for the AD track') is cut out, so the AD word in it does not make
    the track an AD text; without a phrase the title is returned as it is."""
    ph = (rules.r['subtitle_kinds_rules'].get('adtrack') or {}).get('title_phrases') or {}
    ft = fold(text)
    hit = False
    for lst in ph.values():
        for p in lst:
            pf = fold(p)
            if pf in ft:
                ft = ft.replace(pf, ' ')
                hit = True
    return (ft, True) if hit else (text, False)


def sidecar_name_variants(path, rules):
    """Rules 1.9: the regional variants a sidecar's name gives, as language_variants hits [(entry, why)]: a language
    code with a region or script (film.pt-BR.srt, film.es-419.srt, film.zh-Hant.srt) or a variant's word
    (film.spa.latino.srt); language_variant takes the one for the track's language."""
    parts = os.path.basename(path).split('.')
    ft = rules.r['subtitle_kinds_rules']['file_tags']
    hits = []
    for wd in (parts[1:-1] if len(parts) > 2 else []):
        c = wd.replace('_', '-')
        lg = rules.language(c)[0] if re.fullmatch(r'[A-Za-z]{2,3}(-[A-Za-z0-9]{2,8})+', c) else None
        if lg and rules.lang_entry(lg) and not any(x.lower() in ft['sdh'] + ft['forced'] for x in c.split('-')[1:]):
            hits.append(({'variants': {lg: c}, 'en': c}, "file name '.%s.'" % wd))
        for e, w in rules.title_language_hits(wd)[1]:
            hits.append((e, "file name '.%s.' names %s" % (wd, e.get('en', w))))
    return hits


# ---- the recogniser ----------------------------------------------------------------------------------

class Recogniser:
    def __init__(self, rules=None, ffprobe_exe=None, ffmpeg_exe=None, sound_mode='auto', names=True, log=None):
        self.rules = rules or Rules()
        self.ffprobe = sound.find_ffmpeg('ffprobe', ffprobe_exe)
        self.ffmpeg = sound.find_ffmpeg('ffmpeg', ffmpeg_exe)
        if not self.ffprobe:
            raise RuntimeError('ffprobe not found (install FFmpeg, or give --ffprobe PATH)')
        self.sound_mode = sound_mode
        self.names = names
        self.log = log or (lambda msg: None)

    # -- audio ------------------------------------------------------------------------------------
    def _audio_tracks(self, path, inp, info, extra):
        rules, W = self.rules, self.rules.w
        tracks = []
        fmt = info.get('format', {})
        container = container_of(path, fmt)
        n = 0
        for st in info.get('streams', []):
            if st.get('codec_type') != 'audio':
                continue
            tags, flags = _tags(st), _flags(st)
            label = ('audio %d' % (n + 1)) if not extra else '%s (audio %d)' % (os.path.basename(path), n + 1)
            t = Track('audio', label, input=inp, file=path, n=n, index=st.get('index'),
                      codec=st.get('codec_name'), channels=st.get('channels'), layout=st.get('channel_layout'),
                      sample_rate=int(st.get('sample_rate') or 0), duration=_duration(st, fmt),
                      tags={k: tags[k] for k in ('language', 'title', 'handler_name', 'language_bcp47', 'language-ietf')
                            if k in tags}, flags=flags)
            n += 1
            ch, lay = st.get('channels') or 0, st.get('channel_layout') or ''
            lay_map = layout_title_map(tags.get('title'), ch, rules)       # rules 1.11: a master's layout wins
            cin_how = None if lay_map else cinema_how(ch, lay, rules, tags.get('title'))
            # Flags.
            for fl, role in rules.r['audio_flags'].items():
                if fl != 'about' and fl in flags:
                    t.add(role, W['flag'], 'flag', 'flag %s' % fl)
            if 'default' in flags and 'original' not in flags and 'dub' not in flags:
                t.add('original', W['flag_weak'], 'default_flag', 'flag default (the track players start with)')
            # Language tag (a BCP 47 tag of mkvmerge's LanguageIETF / LanguageBCP47 wins if ffprobe shows it).
            code = tags.get('language_bcp47') or tags.get('language-ietf') or tags.get('language')
            lang, how = rules.language(code)
            if lang:
                add_tag_language(t, lang, how, container, rules)
            elif code:
                t.notes.append(how)
            # Title, MP4 handler name, an extra file's name.
            texts = []
            if self.names:
                if lay_map:
                    pass                                 # a master's layout (rules 1.11): read by layout_split
                elif channel_list_title(tags.get('title'), rules) is not None:
                    t.notes.append("title '%s' lists the DCP's channels (tools/media/dcp.py): read as channel labels, "
                                   "not as a name" % tags['title'])
                elif tags.get('title'):
                    texts.append(('title', tags['title']))
                hn = tags.get('handler_name')
                if hn and not rules.is_generic(hn) and not rules.is_handler_name(hn):
                    texts.append(('handler name', hn))
                if extra:
                    texts.append(('file name', os.path.splitext(os.path.basename(path))[0].replace('_', ' ')))
            for src, text in texts:
                if rules.is_generic(text):
                    t.notes.append("%s '%s' says nothing (a generic name)" % (src, text))
                    continue
                w = W['file_name'] if src == 'file name' else W['title']
                for role, wd in rules.roles_in(text, rules.kw_audio):
                    t.add(role, w, src, "%s '%s' contains '%s'" % (src, text, wd))
                named = title_language_evidence(t, src, text, rules)
                if not named and src == 'title' and re.search('[Ͱ-Ͽἀ-῿]', text):
                    t.add_lang('ell', W['language_script'], src, "title '%s' is (partly) in Greek letters" % text)
            tracks.append(t)
            if cin_how:
                tracks += cinema_split(t, cin_how, rules)
            elif lay_map:
                tracks += layout_split(t, lay_map, rules)
        return tracks

    def _cinema_by_sound(self, tracks, film_seconds):
        """An 8-channel track that says 7.1 (a WAV says so for any 8 channels) is a cinema track when its
        channel 8 sounds like the describer's voice alone."""
        if self.sound_mode == 'off' or not self.ffmpeg:
            return tracks
        out = []
        for t in tracks:
            out.append(t)
            if t.channel or t.cinema or (t.channels or 0) != 8 or getattr(t, 'layout_split', False):
                continue
            self.log('  listening to channel 8 of %s (a cinema track?) ...' % t.label)
            full, sp = sound.envelope(self.ffmpeg, t.file, t.n, pick=_mono_pick(8))
            single = sound.single_features(full, sp)
            stem, why = sound.is_ad_stem(single, film_seconds)
            if stem:
                parts = cinema_split(t, 'sound', self.rules)
                parts[1].sound = {'single': single, 'stem': True}
                parts[1].add('ad', self.rules.w['sound'], 'sound', why[0])
                out += parts
        return out

    def _cinema_listen(self, tracks, film_seconds):
        """A cinema track's channels 7 and 8: a silent one is left out (common in DCPs); a VI-N that sounds
        like the describer's voice alone confirms the layout."""
        if self.sound_mode == 'off' or not self.ffmpeg:
            for t in tracks:
                if t.channel and not t.sound:
                    t.notes.append('not listened to (sound off): it may be silent')
            return tracks
        W = self.rules.w
        keep = []
        for t in tracks:
            if not t.channel or t.sound:
                keep.append(t)
                continue
            self.log('  listening to %s ...' % t.label)
            full, sp = sound.envelope(self.ffmpeg, t.file, t.n, pick=t.pick)
            single = sound.single_features(full, sp)
            t.sound = {'single': single}
            if single['silent_share'] >= 0.98:
                t.parent.notes.append('channel %d (%s) is silent: no %s version in it' % (
                    t.channel, 'VI-N' if t.vin else 'HI', 'AD' if t.vin else 'hard-of-hearing'))
                t.parent.cinema['ch%d' % t.channel] = 'silent'
                continue
            if t.vin:
                stem, why = sound.is_ad_stem(single, film_seconds)
                if stem:
                    t.sound['stem'] = True
                    t.add('ad', W['sound'], 'sound', why[0])
                else:
                    t.notes.append('channel 8 does not sound like a voice alone (silent %d %% of the time)'
                                   % round(100 * single['silent_share']))
            keep.append(t)
        # Channel 8 heard as the narration alone confirms the layout for channel 7 too.
        for t in keep:
            if t.channel and not t.vin and any(o.vin and o.parent is t.parent and (o.sound or {}).get('stem') for o in keep):
                if not any(src == 'sound' for _, _, src, _ in t.ev):
                    t.add('hoh', 0.5, 'layout', 'channel 8 of the same track is the narration alone: the cinema layout is confirmed')
        return keep

    def _decide_audio(self, tracks):
        rules, W = self.rules, self.rules.w
        for t in tracks:
            decide_role(t, rules)
            decide_language(t, rules)

    def _default_flag(self, tracks):
        """Rules 1.3 (default_flag): when another track of the same file carries the original flag, the default
        flag says nothing about the original, and a default track in another (firm) language is a dub. True when
        something changed."""
        rules, W = self.rules, self.rules.w
        if not rules.r.get('default_flag', {}).get('dub_when_original_flag_elsewhere'):
            return False
        flagged = [t for t in tracks if 'original' in t.flags and not t.channel]
        changed = False
        for t in tracks:
            others = [f for f in flagged if f.input == t.input and f is not t]
            if t in flagged or t.channel or 'default' not in t.flags or not others:
                continue
            if any(e[2] == 'default_flag' for e in t.ev):
                t.ev = [e for e in t.ev if e[2] != 'default_flag']
                t.notes.append('the default flag is not read as the original: %s carries the original flag' % others[0].label)
                changed = True
            lg = firm_language(t)
            orig = [firm_language(f) for f in others]
            if lg and all(o and o != lg for o in orig):
                t.add('dub', W['default_dub'], 'file', 'the default track is in %s while %s carries the original flag (%s): '
                      'a dub, the version the file starts with' % (
                          rules.lang_entry(lg).get('en', lg), others[0].label, rules.lang_entry(orig[0]).get('en', orig[0])))
                changed = True
        return changed

    def _whole_file_audio(self, tracks):
        """Evidence that needs the other tracks: the only full mix, the default/first track, a language
        other than the original's, the recommended order."""
        rules, W = self.rules, self.rules.w
        if not tracks:
            return
        acc = ('ad', 'hoh', 'kids', 'easy', 'easy_ad', 'commentary', 'spoken', 'me', 'narration')
        for t in tracks:      # this runs again after the sound analysis: start its own evidence afresh
            t.ev = [e for e in t.ev if e[2] not in ('file', 'order')]
        self._decide_audio(tracks)
        if self._default_flag(tracks):
            self._decide_audio(tracks)
        has_original = any(t.role == 'original' and t.confidence >= rules.sure for t in tracks)
        # Only one track that is not a known accessibility version, commentary or stem: the original.
        mains = [t for t in tracks if not (t.role in acc and t.confidence >= rules.likely)
                 and not (t.sound or {}).get('stem') and not t.channel and not getattr(t, 'layout_split', False)]
        if not has_original and len(mains) == 1 and not any(k == 'dub' for k, *_ in mains[0].ev):
            mains[0].add('original', W['only_track'], 'file', 'the only full mix of the film (every other track is an accessibility version)'
                         if len(tracks) > 1 else 'the film\'s only audio track')
        elif not has_original:
            # The default track in another language than the dubs and accessibility versions (MP4 keeps the
            # languages and the default flag, but not the original flag or the names).
            # A language that rests only on a weak tag (MOV's eng) is not compared (firm_language).
            dflt = [t for t in tracks if 'default' in t.flags and t.input == 0]
            others = [t for t in tracks if t.role in acc + ('dub',) and t.confidence >= rules.likely and firm_language(t)]
            if len(dflt) == 1 and firm_language(dflt[0]) and others and \
                    all(o.language != dflt[0].language for o in others if o is not dflt[0]):
                names = sorted({rules.lang_entry(o.language).get('en', o.language) for o in others})
                dflt[0].add('original', 0.7, 'file', 'the default track is in %s, the dub and the other versions in %s'
                            % (rules.lang_entry(dflt[0].language).get('en', dflt[0].language), ' and '.join(names)))
            first = [t for t in tracks if t.input == 0 and t.n == 0 and not t.channel]
            if first and not first[0].ev:
                first[0].add('original', W['first_track'], 'file', 'the first audio track')
        self._decide_audio(tracks)
        orig = [t for t in tracks if t.role == 'original' and t.confidence >= rules.likely]
        if len(orig) == 1 and firm_language(orig[0]):
            l0 = orig[0].language
            dub_langs = {t.language for t in tracks if t.role == 'dub' and t.confidence >= rules.likely}
            for t in tracks:
                if t is orig[0] or t.ev and max(t.scores().values()) >= rules.likely:
                    continue
                if firm_language(t) and t.language != l0 and t.language not in dub_langs:
                    # A name that is just the language ("Ελληνικά") says more than a language tag alone.
                    named = any(src != 'tag' and lg == t.language for lg, _, src, _ in t.lev)
                    t.add('dub', W['language_named_differs'] if named else W['language_differs'], 'file',
                          '%s %s while the original is in %s' % ('its name says' if named else 'in',
                          rules.lang_entry(t.language).get('en', t.language), rules.lang_entry(l0).get('en', l0)))
        self._decide_audio(tracks)
        # The delivery spec's recommended order, only when the file visibly follows it.
        order = rules.r['recommended_order']
        film = [t for t in tracks if t.input == 0 and not t.channel]
        placed = [(t.n, t.role) for t in film if t.status == 'sure' and t.role in order]
        if len(placed) >= 2 and all(order.index(r) == n for n, r in placed):
            taken = {r for _, r in placed}
            for t in film:
                if t.status in ('unknown', 'guess') and t.n < len(order) and order[t.n] not in taken:
                    t.add(order[t.n], W['order'], 'order', 'track %d in the delivery spec\'s recommended order '
                          '(the other tracks follow it)' % (t.n + 1))
            self._decide_audio(tracks)

    def _sound(self, tracks, film_seconds):
        """Content analysis of the tracks the tags leave open (or all, with --sound on)."""
        if self.sound_mode == 'off' or not self.ffmpeg:
            return
        rules, W = self.rules, self.rules.w
        # Tracks the tags leave open, and every AD track: a voice-only stem must be mixed over the film.
        todo = [t for t in tracks if not t.channel and not getattr(t, 'layout_split', False) and
                (self.sound_mode == 'on' or t.status in ('unknown', 'guess', 'likely') or t.role == 'ad')]
        if not todo:
            return
        ref = [t for t in tracks if t.role == 'original' and t.confidence >= rules.likely]
        envs = {}

        def env(t):
            key = (t.file, t.n, t.pick)
            if key not in envs:
                self.log('  analysing the sound of %s ...' % t.label)
                envs[key] = sound.envelope(self.ffmpeg, t.file, t.n, pick=t.pick)
            return envs[key]

        for t in todo:
            full, sp = env(t)
            single = sound.single_features(full, sp)
            t.sound = {'single': single}
            stem, why = sound.is_ad_stem(single, film_seconds)
            if stem:
                t.sound['stem'] = True
                t.add('ad', W['sound'], 'sound', why[0])
                continue
            if t.role == 'ad' and t.status == 'sure' and self.sound_mode != 'on':
                continue      # a full AD mix by its tags: nothing more to learn
            if single['silent_share'] > 0.9:
                t.notes.append('the track is silent %d %% of the time' % round(100 * single['silent_share']))
            if not ref or ref[0] is t:
                continue
            rf, rs = env(ref[0])
            # Versions in one file share the picture's timeline: no offset is looked for there (a search
            # finds spurious ones between different voices); up to 10 s between separate files.
            one_file = os.path.abspath(t.file) == os.path.abspath(ref[0].file)
            cmp = sound.compare(rf, rs, full, sp, 0.0 if one_file else 10.0)
            if one_file and abs(cmp['lag_s']) <= 0.02:
                # The same timeline: subtract the waveforms, so other sound with the same timing is not taken
                # for the same mix (our synthetic test films: a voice every 8 s on every track).
                cmp['residual_db'] = sound.residual_db(self.ffmpeg, ref[0].file, ref[0].n, t.file, t.n,
                                                       ref_pick=ref[0].pick, x_pick=t.pick)
            t.sound['vs_original'] = cmp
            ok, why = sound.is_ad_mix(cmp)
            if ok:
                t.add('ad', W['sound'], 'sound', why[0])
                continue
            ok, why = sound.is_clear_dialogue(cmp)
            if ok:
                t.add('hoh', W['sound_weak'], 'sound', why[0])
                continue
            res_db = cmp.get('residual_db')
            if res_db is not None and res_db < -20:
                t.notes.append('the same sound as the original (the difference is %.0f dB down): a copy or '
                               'another layout of it' % -res_db)
            elif res_db is not None and res_db > sound.RESIDUAL_OTHER_DB:
                t.notes.append('other sound than the original with the same timing (the difference is as '
                               'loud as the tracks): a dub or another version')
            elif cmp['r'] >= 0.6:
                t.notes.append("shares the original's soundtrack (r %.2f) but differs: a dub or another mix?" % cmp['r'])
            else:
                t.notes.append('does not share the original\'s soundtrack (r %.2f)' % cmp['r'])
        self._decide_audio(tracks)

    def _spoken(self, tracks):
        """The spoken language of tracks without one, when AURACAST_LID_PYTHON names a Python with
        faster-whisper (spoken_language.py): a proposal only (weight 0.6, never 'sure' alone). Rules 1.11: also a
        track tagged as the original or a dub, and each channel of a master's layout: a tag the speech contradicts
        gives way to what is heard, with a question for us (t.tag_check); a layout channel without speech
        is pointed out."""
        py = os.environ.get('AURACAST_LID_PYTHON')
        if not py or not os.path.exists(py) or self.sound_mode == 'off':
            return
        rules = self.rules
        for t in tracks:
            tagged = t.language if t.role in ('original', 'dub') and not t.channel else None
            layout = getattr(t, 'layout_slot', None)
            if layout and t.language:
                tagged = t.language                      # the slot's language (EL = ell) is a tag too
            if (t.language or t.channel) and not tagged and not layout:
                continue
            self.log('  listening for the spoken language of %s ...' % t.label)
            r = subprocess.run([py, os.path.join(HERE, 'spoken_language.py'), t.file, str(t.n)] +
                               (['--pick', t.pick] if layout and t.pick else []), capture_output=True, text=True)
            try:
                ans = json.loads((r.stdout or '').strip().splitlines()[-1])
            except (ValueError, IndexError):
                t.notes.append('spoken language: the helper failed')
                continue
            t.spoken = ans
            code = ans.get('language')
            lang = rules.lang.get(code or '', {}).get('t') if code else None
            if layout and not lang and ans.get('speech_s', 1) < 30:
                t.tag_check = {'tagged': None, 'heard': None, 'question':
                               'the %s channel of the layout has no speech (%.0f s): music and effects, or silent?'
                               % (layout, ans.get('speech_s', 0))}
                continue
            if lang and tagged and lang != tagged:
                # what is heard names the version; the tag stays a question for us
                t.lev = [e for e in t.lev if e[0] != tagged]
                t.add_lang(lang, rules.w['language_tag'], 'speech',
                           'tagged %s but the speech is %s (faster-whisper %s, %d blocks of 30 s, mean p %.2f)'
                           % (tagged, lang, ans.get('model'), len(ans.get('blocks', [])), ans.get('mean_p', 0)))
                t.tag_check = {'tagged': tagged, 'heard': lang, 'question':
                               '%s is tagged %s but sounds %s: is it the original or the %s dub?'
                               % (t.label, tagged, lang, rules.lang_entry(tagged).get('en', tagged))}
                continue
            if lang and layout:
                t.tag_check = {'tagged': None, 'heard': lang, 'question': None}
            if lang and (tagged or t.language):
                continue                                 # the tag is what is heard
            if lang:
                t.add_lang(lang, rules.w['language_speech'], 'speech',
                           'the speech sounds %s (faster-whisper %s, %d blocks of 30 s, mean p %.2f; a proposal)'
                           % (rules.lang_entry(lang).get('en', lang), ans.get('model'), len(ans.get('blocks', [])),
                              ans.get('mean_p', 0)))
            else:
                t.notes.append('spoken language not told: %s' % ans.get('reason', 'no answer'))

    # -- subtitles --------------------------------------------------------------------------------
    def _subtitle(self, t, text_src):
        rules, W = self.rules, self.rules.w
        sk = rules.r['subtitle_kinds_rules']
        for fl, kind in sk['flags'].items():
            if fl in t.flags:
                t.add(kind, W['flag'], 'flag', 'flag %s' % fl)
        if t.codec in rules.caption_codecs:
            t.add(rules.caption_codecs[t.codec], W['flag'], 'codec',
                  'closed captions (%s): for deaf and hard-of-hearing viewers' % t.codec)
        texts = []
        if self.names and t.tags.get('title'):
            texts.append(('title', t.tags['title']))
        for src, text in texts:
            if rules.is_generic(text):
                continue
            read = text
            if src == 'title':
                read, hit = adtrack_title(text, rules)          # rules 1.16: «... για τον ήχο με περιγραφή»
                if hit:
                    t.adtrack = True
            for kind, wd in rules.roles_in(read, rules.kw_subs):
                t.add(kind, W['title'], src, "%s '%s' contains '%s'" % (src, text, wd))
            title_language_evidence(t, src, text, rules)
        t.quality = None
        t.text_language = t.text_kind = t.foreign_cues = None
        weak_kind = None
        cues = None
        if t.codec in rules.r['subtitle_codecs']['image']:
            t.notes.append('image subtitles (%s): kept as they are, cannot be restyled or read' % t.codec)
        elif text_src:
            info = {}
            text, utf8 = read_subtitle_text(self.ffmpeg, *text_src, rules=rules, info=info)
            t.encoding = info.get('encoding')
            if utf8 is False:
                t.notes.append('the file is not UTF-8 (read as %s, chosen by its text): save it as UTF-8' % (
                    rules.r['subtitle_encodings']['names'].get(t.encoding, t.encoding)))
            t.utf8 = utf8
            if text:
                cues = parse_cues(text)
                t.cues_ = [(c[0], c[1]) for c in cues]                # rules 1.10: compared with the siblings
                t.raw_cues_ = parse_cues(text, keep_tags=True)        # rules 1.11: speakers, sound events
                t.quality = subtitle_quality(cues)
                t.quality_cues = cues                                  # rules 1.16: counted again per kind (_readability)
                det = t.text_language = text_language_detail(cues, rules)
                lang, how, why = det['language'], det['how'], det['reason']
                w = {'sure': W['language_text'], 'likely': W['language_text_weak']}.get(det['level'])
                tagged = words_against_tag(t, lang, rules) if lang and w and how == 'words' else None
                if tagged:
                    t.notes.append('%s, but its tag says %s, for which the rules have no word list: the tag stands' % (
                        why, rules.lang_entry(tagged).get('en', tagged)))
                elif lang and w:
                    t.add_lang(lang, w, 'text', why)
                elif lang and not t.lev:
                    # Check it: no evidence (a guess is never used); the candidates for the operator's question,
                    # when nothing else names the track's language.
                    t.notes.append("the text's language: check it (%s): %s" % (', '.join(
                        '%s %d %%' % (_lang_name(c['language'], rules, rules.profiles), round(100 * c['score']))
                        for c in det['candidates']), why))
                kd = t.text_kind = text_kind_detail(cues, rules, getattr(self, 'duration', None),
                                                    parse_cues(text, keep_tags=True))
                sc0 = t.scores()
                told = [k for k in ('ad', 'easy', 'easy_ad', 'reader', 'easy_reader') if sc0.get(k, 0) >= rules.likely]
                if kd['kind'] == 'sdh' and (told or getattr(t, 'dub_lines', False)):
                    # Rules 1.15: what the flag, the title or the file name says (an AD text, easy-language subtitles,
                    # the dub's lines) wins over the SDH guess from the text: 'Name: line' is the dub's own format
                    # and an AD text reads on-screen text ('Title: ...'), neither is a speaker label.
                    t.notes.append('%s (not taken as SDH: %s)' % (kd['reason'], "the dub's lines" if not told else
                                   'the flag, title or file name says ' + ' / '.join(told)))
                elif kd['kind'] == 'forced' and any(k in told for k in READER_KINDS):
                    t.notes.append('%s (not taken as forced: the file name says reader)' % kd['reason'])     # rules 1.16
                elif kd['kind'] in ('sdh', 'forced'):
                    t.add(kd['kind'], W['sound_weak'] + 0.2, 'text', kd['reason'])
                elif kd['kind'] == 'check':
                    weak_kind = kd['reason']
                    t.notes.append(kd['reason'])
                elif kd['reason']:
                    t.notes.append(kd['reason'])
        decide_language(t, rules)
        if cues:
            # Rules 1.12: lines left in another language (a Greek file with German cues) are seen by the audience.
            fc = t.foreign_cues = foreign_cues(cues, t.language, rules)
            if fc and fc['flag']:
                t.notes.append('%d of %d cues are not in %s (cues %s)' % (
                    len(fc['other']), fc['cues'], rules.lang_entry(t.language).get('en', t.language),
                    ', '.join(str(c) for c, _ in fc['other'])))
        # Kind: no evidence = full subtitles (the normal case), but only as 'likely'; with weak text evidence of
        # SDH or forced (rules 1.9: 'check it') only as 'likely' too.
        sc = t.scores()
        if not any(v >= rules.likely for v in sc.values()):
            keeps = (t.source == 'sidecar' or self.container in ('mkv', 'mp4')) and not weak_kind
            t.add('full', rules.sure if keeps else rules.likely, 'default',
                  'no SDH or forced flag, name or sound tags: full subtitles' +
                  (' (check it: the text has some SDH or forced signs)' if weak_kind else
                   '' if keeps else ' (the container loses flags: it could be SDH or forced)'))
        decide_role(t, rules)
        t.kind_ = t.role

    def _embedded_subs(self, path, info):
        rules = self.rules
        out = []
        n = 0
        for st in info.get('streams', []):
            if st.get('codec_type') != 'subtitle':
                continue
            tags, flags = _tags(st), _flags(st)
            t = Track('subtitle', 'subtitle %d' % (n + 1), input=0, file=path, n=n, index=st.get('index'),
                      codec=st.get('codec_name'), tags={k: tags[k] for k in ('language', 'title', 'language_bcp47', 'language-ietf')
                                                        if k in tags},
                      flags=flags, source='embedded')
            lang, how = rules.language(tags.get('language_bcp47') or tags.get('language-ietf') or tags.get('language'))
            if lang:
                add_tag_language(t, lang, how, self.container, rules)
            elif tags.get('language'):
                t.notes.append(how)
            self._subtitle(t, (path, n))
            out.append(t)
            n += 1
        return out

    def _sidecar_sub(self, path):
        rules = self.rules
        lang, kind, default, why, ext = sidecar_name_info(path, rules)
        codec = {'srt': 'subrip', 'vtt': 'webvtt', 'ass': 'ass', 'ssa': 'ssa', 'sup': 'hdmv_pgs_subtitle',
                 'sub': 'dvd_subtitle'}.get(ext, ext)
        t = Track('subtitle', os.path.basename(path), input=None, file=path, n=0, index=None, codec=codec,
                  tags={}, flags=['default'] if default else [], source='sidecar')
        t.variant_hits += sidecar_name_variants(path, rules)
        easy_why = [r for r in why if 'easy-language' in r or (kind == 'easy_ad' and 'audio description' in r)] \
            if kind in ('easy', 'easy_ad') else []
        if easy_why:                                   # rules 1.15: one piece of evidence for the easy kinds
            t.add(kind, rules.w['file_name'] + 0.1, 'file name', '; '.join(easy_why))
        reader_why = [r for r in why if "'.reader.'" in r or 'easy-language' in r] if kind in READER_KINDS else []
        if reader_why:                                 # rules 1.16: the same for the reader kinds
            t.add(kind, rules.w['file_name'] + 0.1, 'file name', '; '.join(reader_why))
        for r in why:
            if r in easy_why or r in reader_why:
                continue
            if "'.adtrack.'" in r:
                t.adtrack = True                         # rules 1.16: _owner_extras reads it (for_version easy_ad)
                continue
            if 'SDH' in r or 'forced' in r or 'audio description' in r:
                t.add(kind, rules.w['file_name'] + 0.1, 'file name', r)
            elif "'.dub.'" in r or "'.orig.'" in r:
                t.notes.append(r)                        # rules 1.11: what the file is, not its language
                if "'.dub.'" in r:
                    t.dub_lines = True                   # rules 1.15: its 'Name: line' text is not SDH
            else:
                t.add_lang(lang, rules.w['language_tag'], 'file name', r)
        self._subtitle(t, (path, None) if ext in ('srt', 'vtt') else ((path, 0) if ext in ('ass', 'ssa') else None))
        return t

    # -- the whole film ---------------------------------------------------------------------------
    def recognise(self, film, extra_audio=(), sub_files=(), sidecars=True):
        rules = self.rules
        info = ffprobe(self.ffprobe, film)
        fmt = info.get('format', {})
        self.container = container_of(film, fmt)
        self.duration = _duration({}, fmt)
        res = {'file': os.path.abspath(film), 'container': container_of(film, fmt),
               'duration': _duration({}, fmt), 'rules': rules.r['version'], 'audio': [], 'subtitles': [],
               'video': [s.get('codec_name') for s in info.get('streams', []) if s.get('codec_type') == 'video'
                         and not (s.get('disposition') or {}).get('attached_pic')],
               'conflicts': [], 'notes': []}
        if in_film_folder(film, rules):
            hit = next((x for x in owner_masters(os.listdir(os.path.dirname(os.path.abspath(film))), rules)['ignored']
                        if x['name'] == os.path.basename(film)), None)
            if hit:
                res['notes'].append('%s is %s' % (os.path.basename(film), hit['why']))
        audio = self._audio_tracks(film, 0, info, False)
        for k, p in enumerate(extra_audio):
            audio += self._audio_tracks(p, k + 1, ffprobe(self.ffprobe, p), True)
        audio = self._cinema_by_sound(audio, res['duration'])
        audio = self._cinema_listen(audio, res['duration'])
        self._decide_audio(audio)
        self._whole_file_audio(audio)
        self._sound(audio, res['duration'])
        self._spoken(audio)
        self._decide_audio(audio)
        self._whole_file_audio(audio)
        # File-level conflicts: one role claimed by several tracks (in the same language).
        for role in rules.r['unique_roles']:
            same = [t for t in audio if t.role == role and t.confidence >= rules.likely]
            langs = {}
            for t in same:
                langs.setdefault(t.language, []).append(t)
            for lg, ts in langs.items():
                if len(ts) > 1:
                    msg = '%d tracks look like %s%s: %s' % (len(ts), role, (' in ' + lg) if lg else '',
                                                            '; '.join('%s (%s)' % (t.label, '; '.join(t.reasons))
                                                                      for t in ts))
                    res['conflicts'].append(msg)
                    for t in ts:
                        t.file_conflicts.append('another track looks like %s too' % role)
        subs = self._embedded_subs(film, info)
        files = list(sub_files)
        skipped = []
        if sidecars:
            files += [p for p in find_sidecars(film, rules, skipped) if p not in files]
        side = [self._sidecar_sub(p) for p in files]
        subs += self._prefer_sidecars(film, side, set(sub_files), skipped)
        res['skipped_sidecars'] = [{'file': p, 'why': w} for p, w in skipped]
        res['ignored_copies'] = ignored_copies(film, subs, rules) if sidecars else []
        self._owner_extras(film, subs)
        self._reader_extras(film, subs)
        self._readability(subs)
        orphans = reader_orphans(film, subs, rules) if sidecars else []
        if orphans:
            res['reader_orphans'] = orphans                 # rules 1.16: a voices file with no reader text
        self._sibling_kinds(subs)
        for t in audio + subs:
            if t.conflicts and t.status != 'conflict':
                t.status = 'conflict'
        res['audio'] = [self._as_dict(t) for t in audio]
        res['subtitles'] = [self._as_dict(t) for t in subs]
        res['inputs'] = [os.path.abspath(film)] + [os.path.abspath(p) for p in extra_audio]
        res['cinema'] = [dict(t.cinema, label=t.label, input=t.input, stream=t.n) for t in audio if t.cinema]
        return res

    def _prefer_sidecars(self, film, side, explicit, skipped):
        """Rules 1.11 follow-up: FINAL\\ beats the other folders, a coded name beats a code-less one (prefer_sidecars).
        Files the caller named (sub_files) always stay."""
        rules = self.rules
        fd = os.path.dirname(os.path.abspath(film))
        final = in_film_folder(film, rules)
        dubn = ((rules.r.get('owner_folders') or {}).get('dub_files') or {}).get('folder', 'dub')
        items = []
        for t in side:
            lang = sidecar_name_info(t.file, rules)[0]
            dd = os.path.dirname(os.path.abspath(t.file))
            where = 'film' if dd == fd else os.path.basename(dd)
            items.append({'folder': where, 'final': final, 'coded': lang is not None, 'language': t.language,
                          'kind': t.role + ('/adtrack' if getattr(t, 'adtrack', False) and t.role == 'easy' else '')})
        out = []
        for t, (keep, why) in zip(side, prefer_sidecars(items)):
            if keep or t.file in explicit:
                out.append(t)
            elif skipped is not None:
                skipped.append((t.file, why))
        return out

    def _readability(self, subs):
        """Rules 1.16: the readability counts against the limits of the track's kind (readability_profile)."""
        for t in subs:
            cues = getattr(t, 'quality_cues', None)
            if cues:
                name, lim = readability_profile(t.role, getattr(t, 'for_version', None), self.rules)
                t.quality = subtitle_quality(cues, lim, name, self.rules)

    def _owner_extras(self, film, subs):
        """Rules 1.11: speakers per cue from the transcript when a subtitle names none, and our sound events
        against his SDH (t.speakers, t.events)."""
        rules = self.rules
        root, bases = owner_bases(film, rules)
        tr = rules.r.get('transcripts') or {}
        ev = rules.r.get('events') or {}

        def first(paths):
            return next((p for p in paths if os.path.exists(p)), None)
        words = first([os.path.join(root or os.path.dirname(os.path.abspath(film)), tr.get('folder', 'transcripts'),
                                    b + tr.get('words', '.words.json')) for b in bases]) if tr else None
        events = first([os.path.join(root, 'subtitles', b + ev.get('suffix', '.events.json')) for b in bases]
                       if root else []) if ev else None
        wl = el = None
        ad_labels = set(fold(x) for x in rules.r['subtitle_kinds_rules'].get('ad_text_labels', []))
        dubn = (rules.r.get('owner_folders') or {}).get('dub_files') or {}
        for t in subs:
            if getattr(t, 'adtrack', False):
                if t.role == 'easy':
                    t.for_version = 'easy_ad'            # rules 1.16: the easy subtitles for the Easy+AD sound track
                else:
                    t.adtrack = False
                    t.notes.append("'adtrack' (the file name or the title) counts only on easy-language subtitles: ignored")
            raw = getattr(t, 'raw_cues_', None)
            if raw is None:
                continue
            if t.file and t.file.endswith(dubn.get('dub', '.dub.srt')):
                # the dub's lines: captions that match the dubbed version; speakers from the dubbing sheet
                t.for_version = 'dub'
                sheet = t.file[:-len(dubn.get('dub', '.dub.srt'))] + '.dub.csv'
                if os.path.exists(sheet):
                    sp = cue_speakers_from_words(raw, dub_sheet_words(sheet), rules)
                    t.speakers = {'source': 'dub sheet', 'cues': len([x for x in sp if x]), 'file': sheet,
                                  'names': sorted(set(x for x in sp if x))}
                    continue
            elif t.file and t.file.endswith(dubn.get('original', '.dub.orig.srt')):
                t.for_version = 'original'
            labelled = 0
            for c in raw:
                ln = (c[2] or [''])[0]
                plain = re.sub(r'<(?!v[ .])[^>]+>', '', ln).strip().lstrip(DASHES + ' ')
                lab = speaker_label(plain)
                if lab and t.role in ('ad', 'easy_ad') and fold(lab[0]) in ad_labels:
                    lab = None                       # rules 1.15: 'Title: ...' in an AD text is on-screen text
                if re.search(r'<v[ .][^>]*>', ln) or lab or re.match(r'[\[(][^\])]{2,40}[\])]\s*\w', plain):
                    labelled += 1
            enough = labelled * 100 >= tr.get('labels_min_pct', 10) * max(1, len(raw))
            t.speakers = {'source': 'labels' if enough else None, 'cues': labelled, 'file': None}
            if not enough and words and t.role != 'ad':          # an AD script has no speakers
                if wl is None:
                    with open(words, encoding='utf-8') as f:
                        wl = json.load(f)
                    wl = wl.get('words', []) if isinstance(wl, dict) else wl
                    side = words[:-len(tr.get('words', '.words.json'))] + tr.get('speakers', '.speakers.json')
                    if os.path.exists(side):              # names for the transcript's speaker numbers
                        with open(side, encoding='utf-8') as f:
                            names = (json.load(f) or {}).get('map') or {}
                        wl = [dict(w, speaker_name=w.get('speaker_name') or names.get(str(w.get('speaker'))))
                              for w in wl]
                sp = cue_speakers_from_words(raw, wl, rules)
                t.speakers = {'source': 'transcript', 'cues': len([x for x in sp if x]), 'file': words,
                              'names': sorted(set(x for x in sp if x))}
            if t.role == 'sdh' and events:
                if el is None:
                    with open(events, encoding='utf-8') as f:
                        el = json.load(f)
                added, n, covered = events_for_sdh(raw, el, rules)
                t.events = {'file': events, 'labels': n, 'covered': covered, 'added': len(added)}

    def _reader_extras(self, film, subs):
        """Rules 1.16: for each reader text (kind reader / easy_reader) its voices file, read and checked (reader_pair_check)."""
        rules = self.rules
        for t in subs:
            if t.role not in READER_KINDS or not t.file or getattr(t, 'raw_cues_', None) is None:
                continue
            vp = reader_voices_path(t.file, rules)
            voices, err = None, None
            if os.path.exists(vp):
                try:
                    with open(vp, encoding='utf-8-sig') as f:
                        voices = json.load(f)
                except (OSError, ValueError) as e:
                    err = str(e)
            else:
                vp = None
            t.reader = reader_pair_check(t.raw_cues_, voices, rules, voices_file=vp, read_error=err,
                                         film_id=(owner_bases(film, rules)[1] or [None])[-1])
            t.reader['file'] = t.file

    def _sibling_kinds(self, subs):
        """Rules 1.10: a text subtitle track not found SDH or forced is compared with the film's other text tracks
        (sibling_kind_detail): a few lines inside the fullest track's lines, spread over the film, are forced subtitles
        (the 'full' default goes; a 'check' answer is a note)."""
        texts = [t for t in subs if getattr(t, 'cues_', None)]
        if len(texts) < 2:
            return
        for t in texts:
            text_forced = t.role == 'forced' and all(e[2] in ('text', 'default') for e in t.ev if e[0] == 'forced')
            if t.role in ('sdh', 'ad', 'easy', 'easy_ad') + READER_KINDS or (t.role == 'forced' and not text_forced):
                continue                                  # rules 1.15: an easy text is simplified, never compared with the rest
            refs = [o.cues_ for o in texts if o is not t and o.role not in ('ad', 'easy', 'easy_ad') + READER_KINDS]   # AD is not the dialogue
            sd = t.sibling_kind = sibling_kind_detail(t.cues_, refs, self.rules)
            if sd['kind'] == 'ad':
                # between the dialogue: an audio-description script (its few, long cues may also look forced)
                t.ev = [e for e in t.ev if e[2] != 'default' and not (e[0] == 'forced' and e[2] == 'text')]
                t.add('ad', self.rules.w['sound_weak'] + 0.2, 'siblings', sd['reason'])
                decide_role(t, self.rules)
                t.kind_ = t.role
            elif text_forced:
                continue
            elif sd['kind'] == 'forced':
                t.ev = [e for e in t.ev if e[2] != 'default']
                t.add('forced', self.rules.w['sound_weak'] + 0.2, 'siblings', sd['reason'])
                decide_role(t, self.rules)
                t.kind_ = t.role
            elif sd['kind'] == 'check':
                t.notes.append(sd['reason'])

    def _as_dict(self, t):
        d = {'label': t.label, 'file': t.file, 'input': t.input, 'stream': t.n, 'index': t.index,
             'codec': t.codec, 'tags': t.tags, 'flags': t.flags}
        if t.kind == 'audio':
            d.update({'channels': t.channels, 'layout': t.layout, 'sample_rate': t.sample_rate,
                      'rate_ok': rate_ok(t.sample_rate),
                      'duration': round(t.duration, 3) if t.duration else None, 'role': t.role,
                      'channel': t.channel, 'pick': t.pick, 'source_channels': t.src_channels or t.channels,
                      'stem': bool(t.vin or (t.sound or {}).get('stem') or t.role == 'narration'),
                      'layout_slot': getattr(t, 'layout_slot', None), 'layout_split': getattr(t, 'layout_split', False)})
            if t.cinema:
                d['cinema'] = t.cinema
        else:
            d.update({'source': t.source, 'kind': t.role})
        d.update({'language': t.language, 'language_confidence': t.language_conf,
                  'language_reasons': [w for lg, _, _, w in t.lev if lg == t.language] if t.language else
                  [n for n in t.notes if 'language' in n] or ['no language tag, name or text'],
                  'confidence': t.confidence, 'status': t.status, 'reasons': getattr(t, 'reasons', []),
                  'candidates': getattr(t, 'candidates', {}), 'conflicts': t.conflicts, 'notes': t.notes})
        d['language_variant'], d['language_variant_reason'] = language_variant(t, self.rules)
        if t.kind == 'audio' and t.sound:
            d['sound'] = t.sound
        if getattr(t, 'spoken', None):
            d['spoken_language'] = t.spoken
        if getattr(t, 'tag_check', None):
            d['tag_check'] = t.tag_check                       # rules 1.11: the tag against the speech
        if t.kind == 'subtitle':
            d['quality'] = getattr(t, 'quality', None)
            d['utf8'] = getattr(t, 'utf8', None)
            d['encoding'] = getattr(t, 'encoding', None)                # rules 1.9: a sidecar's encoding
            d['text_language'] = getattr(t, 'text_language', None)     # rules 1.9: shares, candidates, level
            d['text_kind'] = getattr(t, 'text_kind', None)
            d['foreign_cues'] = getattr(t, 'foreign_cues', None)      # rules 1.12: cues in another language
            d['sibling_kind'] = getattr(t, 'sibling_kind', None)      # rules 1.10: against the other tracks
            d['speakers'] = getattr(t, 'speakers', None)              # rules 1.11: labels or the transcript
            d['events'] = getattr(t, 'events', None)                  # rules 1.11: our sound events
            d['for_version'] = getattr(t, 'for_version', None)        # rules 1.11: dub\\ files
            if getattr(t, 'reader', None):
                d['reader'] = t.reader                                # rules 1.16: the reader text and its voices file
        return d


# ---- the plan: which version goes to which broadcast and USB channel (prepare_film, the Show Player) --------

# The USB layouts (ADR-0019): channels on the cable, versions they carry, each version's place in the
# master's channel layout (7.1 or quad; amerge puts disjoint places in the standard order).
# mono16 (ADR-0020, rules 1.3): the 16-channel card's layout: 16 mono versions in the WAVE channel order of the
# card (mask 0x0000FFFF), 8 of them on Auracast; the live mapping and the remux, and a master only when one is
# needed (prepare_film -Make master: WavPack 24-bit in MKV, MASTER_CODEC).
LAYOUTS = {'pairs': (8, 4), 'mono8': (8, 8), 'mono4': (4, 4), 'mono16': (16, 16)}
PLACES = {'pairs': ['FL+FR', 'FC+LFE', 'BL+BR', 'SL+SR'], 'mono8': ['FL', 'FR', 'FC', 'LFE', 'BL', 'BR', 'SL', 'SR'],
          'mono4': ['FL', 'FR', 'BL', 'BR'],
          'mono16': ['FL', 'FR', 'FC', 'LFE', 'BL', 'BR', 'FLC', 'FRC', 'BC', 'SL', 'SR', 'TC', 'TFL', 'TFC', 'TFR', 'TBL']}
POSITIONS = ['INT', 'EL', 'AD', 'KIDS'] + ['V%d' % k for k in range(5, 17)]
SLOT_OPTION = {'INT': '-Int', 'EL': '-El', 'AD': '-Ad', 'KIDS': '-Kids'}
SLOT_ROLE = {'INT': 'original', 'EL': 'dub', 'AD': 'ad', 'KIDS': 'kids'}
LEGACY_POSITION = {'original': 0, 'hall': 1, 'ad': 2, 'access': 3}   # the entry an old -Int/-El/-Ad/-Kids replaces
COMP = 'acompressor=threshold=0.125:ratio=3:attack=20:release=250:makeup=1'
# The cinema downmix of a 5.1 or 7.1 version to its stereo pair (or, in the mono layouts, to stereo and then
# (L+R)/2), the same filters as the Show Player 0.29.0's live mapping (the design notes of the player "Version 0.29.0
# (P11u)" section 2, track_plan.dart downmixPan): 'standard' (ITU-R BS.775 / Dolby Lo/Ro: L = FL + 0.7071 C
# + 0.7071 Ls (+ 0.7071 Lb in 7.1), R the same) for every 5.1 / 7.1 version, 'dialogue' (the dialogue boost:
# the centre +3 dB, every other channel -3 dB: L = 0.7071 FL + C + 0.5 Ls (+ 0.5 Lb)) by default for a
# hard-of-hearing version. The LFE is dropped in both (the main channels carry the mix's bass; on headsets,
# phones and hearing aids it only masks speech and takes headroom). By channel index, so a PCM track without
# a layout downmixes the same; other channel counts keep ffmpeg's own downmix.
DOWNMIX_MODES = ('standard', 'dialogue')
# After the downmix: a sample-peak brick wall at -1 dBFS (0.8913) that acts only where the channels add up past
# full scale (5 ms look-ahead, its latency compensated): the version never clips.
DOWNMIX_LIMITER = 'alimiter=limit=0.8913:attack=5:release=50:level=disabled:latency=1'


def downmixable(channels):
    """5.1 (and 5.1(side)) and 7.1: FL FR FC LFE then the surround pair(s), known by place."""
    return channels in (6, 8)


def downmix_pan(channels, mode):
    """The pan filter of mode ('standard' or 'dialogue') for a source of 6 or 8 channels; None for others."""
    if not downmixable(channels):
        return None
    boost = mode == 'dialogue'
    front, centre, sur = ('0.7071*', '', '0.5*') if boost else ('', '0.7071*', '0.7071*')

    def side(f, s):
        # its front, the centre, its surround (c4/c5: the back pair in 7.1) and in 7.1 its side surround (c6/c7)
        return '%sc%d+%sc2+%sc%d%s' % (front, f, centre, sur, s, ('+%sc%d' % (sur, s + 2)) if channels == 8 else '')
    return 'pan=stereo|c0=%s|c1=%s' % (side(0, 4), side(1, 5))


def default_downmix(role):
    """The dialogue boost for a hard-of-hearing version (its listeners are why it is there), else standard."""
    return 'dialogue' if role == 'hoh' else 'standard'


def set_downmix(v, choice=None):
    """Version v's 'downmix': None for a stereo or mono source, 'standard' under a voice stem whose original is
    5.1 or 7.1, else choice (the operator's, 'standard' or 'dialogue') or default_downmix of its role."""
    v['downmix'] = None
    if not v.get('use') or not v.get('source'):
        return
    if v.get('bed'):
        if downmixable(v['bed'].get('channels')):
            v['downmix'] = 'standard'
    elif downmixable(v['source'].get('channels')):
        v['downmix'] = choice if choice in DOWNMIX_MODES else default_downmix((v.get('track') or {}).get('role'))


def usb_layout(channels, layout=None):
    """The USB layout for a card of <channels> channels: 'pairs' (8, the default), 'mono8', 'mono4' (4) or
    'mono16' (16, ADR-0020)."""
    if layout == 'mono16' or channels == 16:
        if layout not in (None, '', 'auto', 'mono16'):
            raise ValueError('-Layout %s: the 16-channel card has only the mono16 layout' % layout)
        return 'mono16'
    if layout in (None, '', 'auto'):
        return 'pairs' if channels == 8 else 'mono4'
    if layout == 'mono4' or channels == 4:
        if layout not in ('mono4', 'pairs'):
            raise ValueError('-Layout %s needs the 8-channel card' % layout)
        return 'mono4'
    if layout not in LAYOUTS:
        raise ValueError('unknown layout %s (pairs, mono8, mono16)' % layout)
    return layout


def out_layout(channels):
    """The channel layout of the hub's output: 7.1, quad, or the 16 places of mono16."""
    return {8: '7.1', 4: 'quad'}.get(channels) or '+'.join(PLACES['mono16'])


def usb_of(layout, n):
    return [2 * n - 1, 2 * n] if layout == 'pairs' else [n]


def position_option(n):
    """The prepare_film option that pins position n (1-based)."""
    slot = POSITIONS[n - 1]
    return SLOT_OPTION.get(slot) or '-Set %s=' % slot


def pin_hint(n, a):
    """The prepare_film option that puts track a on position n: -Kids 3, or -Set V5=0:4 / AD=0:0:8 (an extra
    file's track or one channel of a cinema track)."""
    opt = position_option(n)
    if opt.endswith('=') or a['input'] or a.get('channel'):
        return '-Set %s=%d:%d%s' % (POSITIONS[n - 1], a['input'], a['stream'],
                                    (':%d' % a['channel']) if a.get('channel') else '')
    return '%s %d' % (opt, a['stream'])


def broadcast_for(role, lang, rules):
    b = dict(rules.r['broadcast_names'].get(role, {}))
    e = rules.lang_entry(lang)
    two = (e.get('1') or (lang or '??')[:2]).upper()
    for k in ('name', 'program_info', 'el'):
        if k in b:
            b[k] = b[k].replace('{LANG}', two).replace('{Language}', e.get('en', lang or '?')).replace(
                '{language_el}', e.get('el', lang or '?'))
    return b


# ---- names from the film's languages (rules 1.4, ADR-0022) -------------------------------------------------

def utf8_cut(text, n):
    """text cut to at most n UTF-8 bytes, at a character (trailing spaces dropped)."""
    b = (text or '').encode('utf-8')
    if len(b) <= n:
        return text or ''
    return b[:n].decode('utf-8', 'ignore').rstrip()


def latin_text(text, rules):
    """text in the Latin letters a Broadcast Name may hold (rules naming.name_chars): accents dropped, Greek and
    Cyrillic transliterated (naming.transliterate), anything else left out, spaces folded."""
    nm = rules.naming
    tr = nm.get('transliterate', {})
    s = ''.join(c for c in unicodedata.normalize('NFKD', text or '') if not unicodedata.combining(c))
    out, i = [], 0
    while i < len(s):
        for n in (2, 1):
            part = s[i:i + n]
            if len(part) == n and part.lower() in tr:
                m = tr[part.lower()]
                out.append(m.capitalize() if part[0].isupper() and m else m)
                i += n
                break
        else:
            out.append(s[i])
            i += 1
    t = re.sub('[^%s]' % nm.get('name_chars', "A-Za-z0-9 &'.+-"), ' ', ''.join(out))
    return re.sub(r'\s+', ' ', t).strip()


def language_naming(lang, variant, rules):
    """What the names say about a version's language: {language, tag (BCP 47: pt-BR, else the ISO 639-1 code),
    code (the display code: PT-BR, ES-LA, ZH-HANT, EN), endonym, en, el, script, pack, words (the region's own
    role words)}, or None without a language. A variant comes only from the file (language_variant)."""
    if not lang:
        return None
    e = rules.lang_entry(lang)
    code = e.get('code') or (e.get('1') or lang).upper()
    d = {'language': lang, 'tag': e.get('1') or lang, 'code': code, 'endonym': e.get('endonym'),
         'en': e.get('en', lang), 'el': e.get('el') or e.get('en', lang), 'script': e.get('script'),
         'pack': e.get('pack') or rules.naming.get('fallback_pack', 'eng'), 'words': {}}
    if variant:
        reg = rules.region(variant)
        d['tag'] = variant
        if reg:
            d.update({k: reg[k] for k in ('code', 'endonym', 'en', 'el', 'script') if reg.get(k)})
            d['words'] = reg.get('role_words', {})
        else:
            sub = variant.replace('_', '-').split('-')[1:]
            extra = next((s for s in sub if len(s) == 4 and s.isalpha()), None) or \
                next((s for s in sub if (len(s) == 2 and s.isalpha()) or (len(s) == 3 and s.isdigit())), None)
            if extra:
                d['code'] = '%s-%s' % (code, extra.upper())
    return d


def _own_pack(info, rules):
    """True when the language's program info can be in its own words (it is a shipped pack)."""
    return bool(info and info['endonym'] and info['pack'] == info['language'] and info['pack'] in rules.role_words)


def _festival_pack(festival, rules):
    e = rules.lang_entry(festival)
    p = e.get('pack') if e.get('pack') in rules.role_words else None
    return p or rules.naming.get('fallback_pack', 'eng')


def _words(pack, info, rules):
    w = dict(rules.role_words.get(pack) or rules.role_words.get('eng', {}))
    if info and pack == info['language']:
        w.update(info['words'])
    return w


def _info_text(name, word, rules):
    """'<language name> · <role word>' within the program info's bytes: a name too long loses its region in
    brackets first (the Broadcast Name keeps the region: PT-BR), then the text is cut at a word."""
    sep = rules.naming.get('separator', ' · ')
    mx = rules.naming.get('max_program_info_bytes', 63)
    text = '%s%s%s' % (name, sep, word)
    if len(text.encode('utf-8')) > mx and re.search(r'\s*[(（].*[)）]\s*$', name):
        text = '%s%s%s' % (re.sub(r'\s*[(（].*[)）]\s*$', '', name), sep, word)
    return _cut_words(text, mx, sep)


def _cut_words(text, mx, sep=' · '):
    """text within mx UTF-8 bytes, cut at a word when it has to be cut (no separator left at the end)."""
    if len(text.encode('utf-8')) <= mx:
        return text
    cut = utf8_cut(text, mx)
    nxt = text[len(cut):len(cut) + 1]
    if nxt and not nxt.isspace() and ' ' in cut:
        cut = cut.rsplit(' ', 1)[0]
    cut = cut.rstrip()
    if sep.strip() and cut.endswith(sep.strip()):
        cut = cut[:-len(sep.strip())].rstrip()
    return cut or utf8_cut(text, mx)


def _with_phrase(info, phrase, mx):
    """'<info> (<phrase>)' within mx bytes: the info is cut at a word, never the phrase."""
    tail = ' (%s)' % phrase
    room = mx - len(tail.encode('utf-8'))
    return (_cut_words(info, room) if room > 0 else '') + tail if info else phrase


def _cap(text):
    return text[:1].upper() + text[1:] if text else text


def program_info(role, info, title, festival, rules, mixed=False):
    """(Program Info, how, the language of its words) of a version (rules 1.4, ADR-0022 point 2): the film's own
    track title when it says something ('title'), else '<endonym> · <role word>' in the version's own language
    ('words'), else the language's name and the role word in the festival's language ('festival'); a version
    without a language: the role word alone in the festival's language. mixed (rules 1.13): a voice stem mixed
    over the original (stem_over) plays the film with the describer, so its title (the stem alone: 'AD narration
    only (clean, no film)') is never its program info."""
    mx = rules.naming.get('max_program_info_bytes', 63)
    own = None if mixed else rules.usable_title(title)
    if own:
        return utf8_cut(own, mx), 'title', None
    if _own_pack(info, rules):
        w = _words(info['language'], info, rules)
        return _info_text(info['endonym'], w.get(role, role), rules), 'words', info['language']
    return festival_info(role, info, festival, rules), 'festival', _festival_pack(festival, rules)


def festival_info(role, info, festival, rules):
    """A version's program info in the festival's language (its pack, else English): the language's name in it
    (the table has English and Greek names; the endonym in the festival's own language or where none is known)
    and the role word."""
    pack = _festival_pack(festival, rules)
    w = _words(pack, info if info and pack == info['language'] else None, rules)
    if not info:
        return utf8_cut(_cap(w.get(role, role)), rules.naming.get('max_program_info_bytes', 63))
    p1 = rules.lang_entry(pack).get('1')
    if pack == info['language'] and info['endonym']:
        name = info['endonym']
    elif p1 in ('en', 'el'):
        name = info[p1]
    else:
        name = info['endonym'] or info['en']
    return _info_text(name, w.get(role, role), rules)


def _name(venue, rest, rules):
    """'{venue} {rest}' within the name's bytes: the venue is cut (at a word when it can), never the code or
    the role."""
    mx = rules.naming.get('max_name_bytes', 32)
    room = mx - len(rest.encode('utf-8')) - 1
    head = (_cut_words(venue, room, ' ') if len(venue) > room else venue) if room > 0 else ''
    return ('%s %s' % (head, rest)) if head else utf8_cut(rest, mx)


def _name_roled(code, word, k, rules, slot):
    """Rules 1.14 (venue_in_name false): '<CODE> - <ROLE>' ('EL - ORIG', 'PT-BR - DUB'); without a language the role alone
    ('ORIG'), with no_language_fill in front when that is shorter than min_name_bytes ('UND - AD'); ' 2', ' 3' for a
    name that is taken. At most max_name_bytes, the suffix kept."""
    nm = rules.naming
    sep = nm.get('role_join', ' - ')
    base = (code + (sep + word if word else '')) if code else (word or slot)
    fill = nm.get('no_language_fill')
    if not code and fill and len(base.encode('utf-8')) < nm.get('min_name_bytes', 4):
        base = fill + sep + base
    tail = (' %d' % k) if k else ''
    mx = nm.get('max_name_bytes', 32)
    return utf8_cut(base, mx - len(tail.encode('utf-8'))) + tail


def name_versions(versions, rules, venue=None, festival=None):
    """Broadcast Name and Program Info of every decided version (rules 1.4, ADR-0022): v['broadcast'] gets the new
    name and program_info, and code, role_code, language, language_tag, endonym, script, program_info_from (title,
    words, festival, filled), program_info_language, festival_program_info, and the 1.3 proposal as name_1_3 /
    program_info_1_3 ('el' stays the 1.3 Greek label). A -FillMissing broadcast is named after the original it
    plays (Cinema EN 2). Returns the plan's 'naming' record."""
    nm = rules.naming
    venue_in = venue if venue is not None else nm.get('venue', 'Cinema')
    v_lat = latin_text(venue_in, rules) or 'Cinema'
    festival = festival or nm.get('festival_language', 'ell')
    mx_info = nm.get('max_program_info_bytes', 63)
    roled = not nm.get('venue_in_name', True)             # rules 1.14: '<CODE> - <ROLE>', no venue word
    rw = nm.get('name_role_codes', {})
    warnings = []
    if not roled and v_lat != (venue_in or '').strip():
        warnings.append("the venue '%s' is written '%s' in the Broadcast Names (Latin letters only)" % (venue_in, v_lat))
    taken = set()
    # Rules 1.10 (naming.repeat_role_code): a version that the hall's version repeats is named with the OV word
    # ('Cinema EL OV'), the repeat with the plain language ('Cinema EL'): never 'Cinema EL 2'.
    repeated = set(v.get('same_as') for v in versions if v.get('use') and v.get('same_as') and v.get('priority') != 'filled')
    for v in versions:
        if not v['use'] or not v.get('broadcast'):
            continue
        t = v['track']
        b = v['broadcast']
        new = {'name_1_3': b.get('name'), 'program_info_1_3': b.get('program_info')}
        if v.get('priority') == 'filled':
            # the original's program info in its own words, or (a title of the film's) in the festival's
            first = versions[0]['broadcast'] or {}
            fpk = _festival_pack(festival, rules)
            own = first.get('program_info_from') == 'words'
            pk = first.get('program_info_language') if own else fpk
            phrase = _words(pk, None, rules).get('no_own_version', 'no own version')
            rest = first.get('code') or nm.get('no_language_codes', {}).get('original') or v['slot']
            rcode, rword = first.get('code'), (first.get('role_code') or rw.get('original', 'ORIG'))   # the whole rest of the original's name
            info = _with_phrase(first.get('program_info' if own else 'festival_program_info', ''), phrase, mx_info)
            new.update({k: first.get(k) for k in ('code', 'language', 'language_tag', 'endonym', 'script', 'profile_lang')})
            new.update({'role_code': rword if roled else '', 'program_info_from': 'filled', 'program_info_language': pk,
                        'festival_program_info': _with_phrase(first.get('festival_program_info', ''), _words(fpk, None, rules)
                                                              .get('no_own_version', 'no own version'), mx_info)})
        else:
            role = t['role'] if t['role'] != 'unknown' else SLOT_ROLE.get(POSITIONS[v['n'] - 1], 'original')
            role = 'ad' if role == 'narration' else role          # rules 1.11: an AD voice stem
            info_l = language_naming(t.get('language'), t.get('language_variant'), rules)
            rc = nm.get('role_codes', {}).get(role, role.upper())
            if roled:
                rc = rw.get(role, role.upper())
                if not info_l:
                    rc = nm.get('no_language_codes', {}).get(role) or rc
            elif v.get('n') in repeated and role == 'original' and nm.get('repeat_role_code'):
                rc = nm['repeat_role_code']
            rcode, rword = (info_l['code'] if info_l else None), rc
            if info_l:
                rest = info_l['code'] + (' ' + rc if rc else '')
            else:
                rest = rc or nm.get('no_language_codes', {}).get(role) or v['slot']
            info, how, words_lang = program_info(role, info_l, t.get('title'), festival, rules, bool(v.get('stem_over')))
            # rules 1.13: the show profile's lang; music and effects without a language: zxx (no linguistic content)
            plang = info_l['language'] if info_l else (nm.get('no_speech_language') if role == 'me' else None)
            new.update({'code': info_l['code'] if info_l else None, 'role_code': rc, 'profile_lang': plang,
                        'language': info_l['language'] if info_l else None,
                        'language_tag': info_l['tag'] if info_l else None,
                        'endonym': info_l['endonym'] if info_l else None,
                        'script': info_l['script'] if info_l else None,
                        'program_info_from': how, 'program_info_language': words_lang,
                        'festival_program_info': festival_info(role, info_l, festival, rules)})
        if roled:
            name, k = _name_roled(rcode, rword, 0, rules, v['slot']), 2
            while name in taken:
                name = _name_roled(rcode, rword, k, rules, v['slot'])
                k += 1
        else:
            name, k = _name(v_lat, rest, rules), 2
            while name in taken:
                name = _name(v_lat, '%s %d' % (rest, k), rules)
                k += 1
        taken.add(name)
        b.update(new)
        b['name'] = name
        b['program_info'] = info
    return {'rules': '1.4', 'venue': v_lat, 'venue_given': venue_in, 'festival_language': festival,
            'template': nm.get('template'), 'warnings': warnings}


def _lang2(lang, rules):
    e = rules.lang_entry(lang)
    return (e.get('1') or (lang or '')[:2]).upper()


def _key(a):
    return (a['input'], a['stream'], a.get('channel'))


def _track_ref(a):
    d = {k: a[k] for k in ('label', 'file', 'input', 'stream', 'role', 'language', 'confidence', 'status')}
    d['title'] = a['tags'].get('title')
    d['stem'] = bool(a.get('stem') or (a.get('sound') or {}).get('stem'))
    d['channel'] = a.get('channel')
    d['pick'] = a.get('pick')
    d['language_variant'] = a.get('language_variant')          # 1.4: the names' region (PT-BR)
    d['sample_rate'], d['channels'] = a.get('sample_rate'), a.get('channels')
    d['rate_ok'] = rate_ok(a.get('sample_rate'))                # the hub plays 48 kHz (2026-10-14)
    return d


def rate_ok(sample_rate):
    """True for 48000 Hz (the hub's rate), False for any other known rate, None when unknown (2026-10-14: the
    player warns before show day; prepare_film -To48k re-codes only such tracks)."""
    return None if not sample_rate else sample_rate == HUB_RATE


def _aids(res):
    """mpv's audio track id of (input, stream): the film's tracks first, then each extra file's (loaded with
    --audio-files in order)."""
    count = {}
    for a in res['audio']:
        if not a.get('channel'):
            count[a['input']] = max(count.get(a['input'], 0), a['stream'] + 1)
    first, k = {}, 1
    for inp in sorted(count):
        first[inp] = k
        k += count[inp]
    return lambda inp, st: first.get(inp, 1) + st


def _source(a, aid):
    return {'input': a['input'], 'stream': a['stream'], 'channel': a.get('channel'), 'pick': a.get('pick'),
            'channels': a.get('source_channels') or a.get('channels'), 'aid': aid(a['input'], a['stream'])}


def _status_of(a):
    return {'sure': 'ok', 'likely': 'proposal', 'guess': 'guess', 'conflict': 'conflict'}.get(a['status'], 'guess')


def _proposals(audio, usable, rules, hall, pins, used):
    """The versions the priority list proposes, in order: dicts with the entry, the track, a status, the
    reasons, whether it repeats the original (the hall's language when the film is in it) and its slot name."""
    vp = rules.r['version_priority']
    pinned_pos = {pos: a for pos, a in pins.items()}
    out = []
    for entry in vp['order']:
        lang = hall if entry.get('language') == 'hall' else entry.get('language')
        pref = hall if entry.get('prefer_language') == 'hall' else entry.get('prefer_language')
        mx = entry.get('max', 1)
        roles_taken = set()
        lp = LEGACY_POSITION.get(entry['id'])
        if lp is not None and lp in pinned_pos:
            mx -= 1                      # -Int/-El/-Ad/-Kids replace this entry's first version
            roles_taken.add(pinned_pos[lp]['role'])
        cands = []
        for ri, role in enumerate(entry['roles']):
            for a in usable:
                if a['role'] != role or (lang and a['language'] != lang):
                    continue
                repeat = False
                if _key(a) in used:
                    placed_original = any(p['track'] is a and not p['repeat'] for p in out) or                         any(x is a for x in pins.values())
                    if not (entry.get('repeat_original') and role == 'original' and placed_original):
                        continue
                    repeat = True
                cands.append((ri, 0 if pref is None or a['language'] == pref else 1, -a['confidence'], audio.index(a), a, repeat))
        cands.sort(key=lambda c: c[:4])
        taken = []
        for c in cands:
            if len(taken) >= mx:
                break
            ri, pl, _, _, a, repeat = c
            if any(t[4] is a for t in taken) or (entry.get('one_per_role') and a['role'] in roles_taken):
                continue
            ties = []
            if mx == 1 or entry.get('one_per_role'):
                ties = [d[4] for d in cands if d[0] == ri and d[1] == pl and d[4] is not a and not d[5]
                        and d[4]['role'] == a['role']]
            taken.append(c)
            roles_taken.add(a['role'])
            status = 'conflict' if ties else _status_of(a)
            reasons = list(a['reasons'])
            if repeat:
                reasons = ['the film is in %s: the original again, for the hall\'s language'
                           % rules.lang_entry(a['language']).get('en', a['language'])]
            if ties:
                reasons.append('also possible: ' + ', '.join(t['label'] for t in ties))
            # The name: from the role (CLEAR, EASY, FR ...); the access entry's first version keeps the old
            # name KIDS when it lands on the old KIDS position (make_plan).
            role_slots = entry.get('role_slots') or {}
            lg = _lang2(lang if entry.get('language') else a['language'], rules)
            name = (role_slots.get(a['role']) or entry.get('slot') or a['role'].upper()).replace('{LANG}', lg).strip('-') \
                or a['role'].upper()
            legacy = entry.get('slot') if entry['id'] == 'access' and len(taken) == 1 and lp not in pinned_pos else None
            out.append({'entry': entry['id'], 'track': a, 'status': status, 'reasons': reasons, 'repeat': repeat,
                        'slot': name, 'legacy_slot': legacy, 'ties': ties})
            if not repeat:
                used.add(_key(a))
            for t in ties:
                used.add(_key(t))         # a tie is for the operator: neither goes elsewhere on its own
    return out


CAPTION_KINDS = {'full': 'subtitles', 'sdh': 'sdh'}       # the p4-mcast cue list's kinds (ACU v1: 1, 2)
CAPTION_MAX_SESSIONS = 8                                  # NP_CAPTION_MAX_SESSIONS


def caption_sessions(subs):
    """Rules 1.11: the caption sessions the Show Player would send to the phones (docs/multicast.md 'Captions on
    phones'): one per language and kind (subtitles, sdh), the first text track of each in the plan's order, at most
    CAPTION_MAX_SESSIONS; an audio-description text (kind ad) waits for the contract's kind for it."""
    out, seen = [], set()
    for s in subs:
        if s['action'] == 'drop' or not s['language']:
            continue
        if s.get('for_version') == 'easy_ad':
            continue                                  # rules 1.16: the easy subtitles for the AD sound track: never a session
        kind = CAPTION_KINDS.get(s['kind'], s['kind'] if s['kind'] in ('ad', 'easy', 'easy_ad') else None)
        key = (s['language'], kind, s.get('for_version') == 'dub')   # the dub's lines: a session of their own
        if not kind or key in seen:
            continue
        seen.add(key)
        e = {'language': s['language'], 'kind': kind, 'from': s['label'], 'file': s['file'], 'stream': s['stream']}
        if s.get('for_version') == 'dub':
            e['matches'] = 'the dubbed version (what the dubbed voice says; the AD mix may carry it)'
            if kind in ('easy', 'easy_ad'):
                e['matches'] = 'the easy dubbed version (what its voice says)'
        if kind == 'ad':
            e['waits'] = 'the p4-mcast cue list has no kind for AD text yet (requested from integ-fw)'
        elif kind in ('easy', 'easy_ad'):             # rules 1.15: no contract kind yet (kinds: subtitles 1, sdh 2, ad 4)
            e['waits'] = 'the p4-mcast cue list has no kind for %s text yet (a contract addition, requested from integ-fw)' % (
                'easy-language' if kind == 'easy' else 'easy AD')
        elif len([x for x in out if 'waits' not in x]) >= CAPTION_MAX_SESSIONS:
            e['waits'] = 'more than %d caption sessions' % CAPTION_MAX_SESSIONS
        out.append(e)
    return out


def make_plan(res, rules, channels=8, overrides=None, fill_missing=False, accept_proposals=False, master=None,
              layout=None, hall=None, only_set=False, compress=True, venue=None, festival=None, downmix=None):
    """Which version goes to which broadcast and USB channel (ADR-0019): up to eight versions in the order of
    the rules' priority list (version_priority); the first four are the Auracast broadcasts ([broadcast.1..4]),
    the next ones phone-only streams ([phone.1..4]) when the layout has room (mono8).

    overrides: {slot: (input, stream) or (input, stream, channel)}, the operator's choice; slot INT/EL/AD/KIDS
    or V1..V8 pins that position (input 0 is the film, channel 1-based for a cinema track's channel).
    fill_missing: an Auracast broadcast without a version carries the original. accept_proposals: 'likely'
    tracks are used without an override. only_set: only the operator's positions (prepare_film without -Auto).
    Each version gets 'use' (the input, stream and how that was decided) or None and a 'refusal' (what the
    operator must say). 'slots' = the first four versions (the readers of film-tracks/1).
    venue, festival: the names' venue and the festival's language (rules 1.4, ADR-0022; defaults the rules'
    naming: Cinema, ell): every decided version's broadcast gets its name and program info from its language.
    downmix: {position (0-based): 'standard' or 'dialogue'}, the operator's downmix of a 5.1 / 7.1 version
    (default: the dialogue boost for a hard-of-hearing version, standard for the others; set_downmix)."""
    overrides = overrides or {}
    layout = usb_layout(channels, layout)
    channels, npos = LAYOUTS[layout]
    vp = rules.r['version_priority']
    aur = min(vp.get('auracast_by_layout', {}).get(layout, vp.get('auracast', 4)), npos)
    hall = hall or vp.get('hall_language', 'ell')
    audio = res['audio']
    aid = _aids(res)
    problems, unplaced_why = [], {}
    # The operator's positions.
    pins, pin_refusals = {}, {}
    for slot, ref in overrides.items():
        pos = POSITIONS.index(slot) if slot in POSITIONS else int(slot[1:]) - 1
        if pos >= npos:
            problems.append('%s: the %s layout has %d positions (-Layout mono8 has 8)' % (slot, layout, npos))
            continue
        inp, st = ref[0], ref[1]
        ch = ref[2] if len(ref) > 2 else None
        match = [a for a in audio if a['input'] == inp and a['stream'] == st and a.get('channel') == ch]
        if not match and ch:
            match = [dict(a, label='%s, channel %d' % (a['label'], ch), channel=ch, pick='pan=mono|c0=c%d' % (ch - 1),
                          source_channels=1, stem=False, cinema=None)
                     for a in audio if a['input'] == inp and a['stream'] == st and not a.get('channel')]
            if match and (match[0]['channels'] or 0) < ch:
                match = []
        if not match:
            pin_refusals[pos] = '%s %d: there is no audio stream %d%s' % (
                position_option(pos + 1).rstrip('='), st, st, (' with a channel %d' % ch) if ch else '')
        else:
            pins[pos] = match[0]
    used = {_key(a) for a in pins.values()}
    usable = [a for a in audio if a['status'] in ('sure', 'likely', 'guess', 'conflict') and a['role'] != 'unknown']
    props = [] if only_set else _proposals(audio, usable, rules, hall, pins, used)
    # Rules 1.10 (repeat_only_with_room; absent = on): the original again for the hall only while a position is free:
    # when the operator's positions and the other versions fill the layout, a version gets the channel instead.
    if vp.get('repeat_only_with_room', True) and len(pins) + len([p for p in props if not p['repeat']]) >= npos:
        props = [p for p in props if not p['repeat']]
    versions = [None] * npos
    for pos, a in pins.items():
        versions[pos] = {'entry': 'operator', 'track': a, 'status': 'ok', 'repeat': False, 'slot': POSITIONS[pos],
                         'reasons': ['the operator chose %s' % a['label']] + (
                             ['(the recogniser: %s, %s)' % (a['role'], a['status'])] if a['role'] != 'unknown' else []),
                         'ties': [], 'pinned': True}
    for p in props:
        free = next((i for i in range(npos) if versions[i] is None and i not in pin_refusals), None)
        a = p['track']
        if free is None:
            if not p['repeat']:
                unplaced_why[_key(a)] = 'no room: the %s layout carries %d versions%s' % (
                    layout, npos, ' (-Layout mono8 carries 8)' if layout == 'pairs' else '')
            continue
        if free >= aur and not (p['status'] == 'ok' or p['status'] == 'proposal' and accept_proposals):
            if not p['repeat']:
                unplaced_why[_key(a)] = '%s (%s, %.2f): not placed on a phone-only stream by itself; add it with %s' % (
                    {'proposal': 'only probably', 'guess': 'only a guess', 'conflict': 'a conflict'}.get(p['status'], p['status']),
                    a['role'], a['confidence'], pin_hint(free + 1, a))
            continue
        versions[free] = p
    # Names: positions the operator pinned or left empty keep the old position names; the others come from
    # the priority entry (INT, EL, AD, KIDS for the usual versions; CLEAR, COMM, FR ... for the rest).
    names = set()
    out = []
    for i in range(npos):
        p = versions[i]
        if p is None and i >= aur:
            if i in pin_refusals:
                problems.append(pin_refusals[i])
            continue
        if p is None:
            name = POSITIONS[i] if POSITIONS[i] not in names else 'V%d' % (i + 1)
        elif p.get('legacy_slot') and LEGACY_POSITION.get(p['entry']) == i:
            name = p['legacy_slot']
        else:
            name = p['slot']
        base, k = name, 2
        while name in names:
            name, k = '%s%d' % (base, k), k + 1
        names.add(name)
        v = {'n': i + 1, 'slot': name, 'usb': usb_of(layout, i + 1), 'status': 'missing', 'track': None,
             'stem_over': None, 'reasons': [], 'broadcast': None, 'use': None, 'refusal': None,
             'auracast': i < aur, 'phone': (i - aur + 1) if i >= aur else None, 'usb_channel': usb_of(layout, i + 1)[0],
             'priority': None, 'same_as': None, 'source': None, 'bed': None, 'compress': False, 'downmix': None,
             'loudness': None, 'gain_db': None, 'gain_applied': False}
        opt = position_option(i + 1)
        if i in pin_refusals:
            v['refusal'] = pin_refusals[i]
        elif p is None:
            have = len([x for x in versions if x])
            v['reasons'].append('no more versions in the film for this broadcast (%d placed)' % have)
            if not fill_missing:
                v['refusal'] = 'no track for %s (%s): give %s <stream>, or -FillMissing to put the original there' % (
                    name, '; '.join(v['reasons']), opt.rstrip('='))
        else:
            a = p['track']
            v['track'] = _track_ref(a)
            v['status'] = p['status']
            v['reasons'] = list(p['reasons'])
            v['priority'] = p['entry']
            if p.get('pinned'):
                v['use'] = {'input': a['input'], 'stream': a['stream'], 'how': 'operator'}
            elif p['status'] == 'ok':
                v['use'] = {'input': a['input'], 'stream': a['stream'], 'how': 'ok'}
            elif p['status'] == 'proposal' and accept_proposals:
                v['use'] = {'input': a['input'], 'stream': a['stream'], 'how': 'proposal accepted'}
            elif p['status'] == 'proposal':
                v['refusal'] = '%s is only probably %s (%.2f: %s): confirm with %s, or -AcceptProposals' % (
                    a['label'], a['role'], a['confidence'], '; '.join(v['reasons']), pin_hint(i + 1, a))
            elif p['status'] == 'guess':
                v['refusal'] = 'for %s there is only a guess, %s (%s: %s): give %s <stream>' % (
                    name, a['label'], a['role'], '; '.join(v['reasons']), opt.rstrip('='))
            else:
                confl = [c for x in audio if x['label'] == a['label'] for c in x['conflicts']]
                v['refusal'] = 'conflict for %s (%s): give %s <stream>' % (name, '; '.join(v['reasons'] + confl),
                                                                         opt.rstrip('='))
            if v['use'] and a.get('channel'):
                v['use']['channel'] = a['channel']
            v['source'] = _source(a, aid)
            v['compress'] = bool(compress and (a['role'] if a['role'] != 'unknown' else SLOT_ROLE.get(POSITIONS[i])) in vp.get('compress_roles', []))
            if p['repeat']:
                v['same_as'] = next((x['n'] for x in out if x['track'] and _key(x['track']) == _key(a)), None)
            if v['use']:
                if a['role'] == 'original' and p['repeat']:
                    b = broadcast_for('dub', a['language'], rules)
                    e = rules.lang_entry(a['language'])
                    v['broadcast'] = dict(b, program_info='%s version' % e.get('en', a['language']),
                                          el='Πρωτότυπη εκδοχή (%s)' % e.get('el', a['language']))
                else:
                    role = a['role'] if a['role'] != 'unknown' else SLOT_ROLE.get(POSITIONS[i], 'original')
                    role = 'ad' if role == 'narration' else role          # rules 1.11: an AD voice stem
                    v['broadcast'] = broadcast_for(role, a['language'], rules)
        out.append(v)
    # The original: the version at position 1 when it is decided.
    first = out[0]
    if fill_missing and first['use']:
        for v in out:
            if v['status'] == 'missing' and not v['use'] and v['auracast'] and not v['refusal']:
                v['use'] = dict(first['use'], how='filled from INT')
                v['track'] = first['track']
                v['source'] = first['source']
                v['priority'] = 'filled'
                v['same_as'] = 1
                v['broadcast'] = dict(first['broadcast'], name='Cinema ' + v['slot'],
                                      program_info=first['broadcast'].get('program_info', '') + ' (no own version)')
                v['reasons'].append('-FillMissing: this broadcast carries the original')
    # A voice stem (VI-N, an AD delivered as the describer's voice alone) is mixed over the original.
    for v in out:
        if v['use'] and v['track']['stem'] and v['priority'] != 'filled':
            if first['use'] and first is not v and first['track']['role'] == 'original':
                v['stem_over'] = first['slot']
                v['bed'] = dict(first['source'])
                v['source'] = dict(v['source'], channels=2)
                v['reasons'].append('a voice-only stem: mixed over the original, which dips gently under the voice')
            else:
                problems.append('%s is a voice-only stem, but the original is not decided: it cannot be mixed'
                                % v['track']['label'])
    # Named after the stems are placed (rules 1.13: a stem mixed over the original is named by its role's words).
    naming = name_versions(out, rules, venue, festival)
    # The cinema downmix of every 5.1 / 7.1 version (the Show Player's P11u): the operator's choice by position.
    for v in out:
        set_downmix(v, (downmix or {}).get(v['n'] - 1))
    placed = {(_key(v['track'])) for v in out if v['track']}
    unplaced = []
    for a in audio:
        if _key(a) in placed:
            continue
        why = unplaced_why.get(_key(a))
        if not why:
            full_ad = [t for t in audio if t['role'] == 'ad' and t['language'] == a['language'] and _key(t) in placed]
            if a.get('layout_split'):
                why = "a master's layout stream: read as the versions its title maps (rules 1.11)"
            elif a['role'] == 'me':
                why = 'music and effects (M&E, international sound): a stem for dubbing, not a listening version'
            elif a['role'] == 'narration' and full_ad:
                why = 'the AD narration alone (a stem): the film has its full AD (%s), which is the AD version' % full_ad[0]['label']
            elif a['role'] == 'unknown':
                why = 'its role is not known: place it with %s<stream> if it is a version' % ('-Set V5=0:' if npos > 4 else '-Kids ')
            elif any(_key(a) == _key(t) for v in versions if v for t in v['ties']):
                why = 'a conflict with another track for the same broadcast'
            elif any(v and v.get('pinned') for v in versions):
                why = 'the operator chose other tracks'
            elif a['status'] == 'unknown':
                why = 'not recognised'
            else:
                why = 'not decided (%s)' % a['status']
        unplaced.append({'label': a['label'], 'role': a['role'], 'language': a['language'], 'reason': why})
    subs, readers = [], []
    codecs = rules.r['subtitle_codecs']
    for s in res['subtitles']:
        if s['kind'] in READER_KINDS:
            # Rules 1.16: never a display list (no master track, no caption session): the Show Player's multi-voice reader
            # takes the pair of files; the plan lists it apart.
            rd = s.get('reader') or {}
            readers.append({'language': s['language'], 'easy': s['kind'] == 'easy_reader', 'file': s['file'],
                            'voices_file': rd.get('voices_file'), 'cues': rd.get('cues'),
                            'speakers': rd.get('speakers'), 'ok': rd.get('ok'),
                            'problems': [x['code'] for x in rd.get('problems', [])]})
            continue
        action = 'copy' if s['codec'] in codecs['copy_to_mkv'] else ('srt' if s['codec'] in codecs['convert_to_srt'] else 'drop')
        lang = s['language']
        e = rules.lang_entry(lang)
        title = s['tags'].get('title') or ''
        if not title:
            base = e.get('el') if lang == 'ell' else (e.get('en') or 'Subtitles')
            kk = 'easy_adtrack' if s['kind'] == 'easy' and s.get('for_version') == 'easy_ad' else s['kind']    # rules 1.16
            title = base + {'sdh': ' SDH', 'forced': ' (forced)', 'full': '', 'ad': ' AD', 'easy': ' (Easy)', 'easy_ad': ' (Easy, AD)',
                            'easy_adtrack': ' (Easy, for the AD track)'}.get(kk, '')
            if not lang:
                title = 'Subtitles (language unknown)' + {'sdh': ' SDH', 'forced': ' (forced)', 'ad': ' AD', 'easy': ' (Easy)', 'easy_ad': ' (Easy, AD)',
                                                          'easy_adtrack': ' (Easy, for the AD track)'}.get(kk, '')
        flags = [f for f in s['flags'] if f == 'default']
        if s['kind'] == 'sdh':
            flags.append('hearing_impaired')
        if s['kind'] == 'forced':
            flags.append('forced')
        if s['kind'] in ('ad', 'easy_ad'):
            flags.append('descriptions')             # rules 1.10: an audio-description script (1.15: the easy one too)
        subs.append({'label': s['label'], 'source': s['source'], 'file': s['file'], 'stream': s['stream'],
                     'codec': s['codec'], 'action': action, 'language': lang, 'title': title,
                     'kind': s['kind'], 'status': s['status'], 'flags': flags,
                     'charset': subtitle_charset(s.get('encoding') or 'cp1253', rules) if s.get('utf8') is False else None,
                     'for_version': s.get('for_version')})
    k = 0
    for s in subs:
        s['master_stream'] = k if s['action'] != 'drop' else None
        k += s['action'] != 'drop'
    sessions = caption_sessions(subs)
    ok = all(v['use'] for v in out if v['auracast']) and not problems and not pin_refusals
    lc = rules.r.get('loudness', {})
    plan = {'schema': SCHEMA_PLAN, 'rules': rules.r['version'], 'source': res['file'],
            'master': os.path.abspath(master) if master else None, 'channels': channels,
            'layout': out_layout(channels), 'ok': ok, 'slots': out[:aur], 'unplaced': unplaced,
            'subtitles': subs, 'caption_sessions': sessions, 'problems': problems, 'conflicts': res['conflicts'],
            'audio': [_track_ref(a) for a in audio],
            'usb_layout': layout, 'hall_language': hall, 'priority': [e['id'] for e in vp['order']],
            'versions': out, 'inputs': res.get('inputs', [res['file']]), 'cinema': res.get('cinema', []),
            'loudness': {'target_lufs': lc.get('target_lufs', -27.0), 'true_peak_dbtp': lc.get('true_peak_dbtp', -2.0),
                         'film_lufs': None, 'reference': lc.get('reference_role', 'original'), 'measured': False},
            'warnings': list(naming.pop('warnings')), 'naming': naming}
    if readers:
        plan['readers'] = readers                   # rules 1.16 (only when the film has reader files)
    plan['live'] = live_mapping(plan, rules)
    return plan


# ---- the filter graph of a version: the mono8 master, the live mapping and the loudness measurement ------

def _num(x):
    return ('%.4f' % x).rstrip('0').rstrip('.') if x is not None else '0'


def _gain_chain(v, plan, live):
    lo = v.get('loudness') or {}
    gain = lo.get('gain_to_film_db') if live else lo.get('gain_to_target_db')
    if gain is None:
        return ''
    tp = plan['loudness']['true_peak_dbtp']
    chain = ',volume=%sdB' % _num(gain)
    if lo.get('true_peak') is not None and lo['true_peak'] + gain > tp:
        # Sample-peak limiter 1 dB under the true-peak limit (prepare_film.ps1's).
        chain += ',alimiter=limit=%s:attack=5:release=50:level=disabled:latency=1' % _num(10 ** ((tp - 1) / 20))
    return chain


def _place(names):
    n = names.split('+')
    return 'channelmap=map=%s:channel_layout=%s' % ('|'.join('%d-%s' % (k, c) for k, c in enumerate(n)), names)


def version_chain(v, k, take, layout, rules, mono=True):
    """Version v's filters from its source to its mono (or, layout 'pairs', its stereo pair), before the gain:
    the channel pick, the stem mix over the original (automatic ducking), the downmix, the compressor.
    take(source) gives the source's input label. One definition for the mono8 master, the live mapping and
    the loudness measurement, so they play the same mix."""
    src = v['source']
    pick = (src.get('pick') + ',') if src.get('pick') else ''
    if v.get('bed'):
        bed = v['bed']
        sm = rules.r.get('stem_mix', {})
        f = 'aformat=sample_fmts=fltp:channel_layouts=stereo,aresample=48000'
        # A 5.1 or 7.1 original under the voice gets the standard downmix (with its limiter).
        bed_pan = downmix_pan(bed.get('channels'), 'standard') if v.get('downmix') else None
        fb = 'aformat=sample_fmts=fltp,%s,%s,aresample=48000' % (bed_pan, DOWNMIX_LIMITER) if bed_pan else f
        head = ('%s%s%s[sm%d];%s%s%s,asplit[sk%d][sn%d];[sm%d][sk%d]sidechaincompress=threshold=%s:ratio=%s:attack=%s:'
                'release=%s[sd%d];[sd%d][sn%d]amix=inputs=2:normalize=0:duration=first,' % (
                    take(bed), (bed['pick'] + ',') if bed.get('pick') else '', fb, k, take(src), pick, f, k, k, k, k,
                    _num(sm.get('threshold', 0.0126)), _num(sm.get('ratio', 2)), _num(sm.get('attack_ms', 50)),
                    _num(sm.get('release_ms', 800)), k, k, k))
        ch = 2
    else:
        head = take(src) + pick
        ch = src.get('channels') or 2
    # A 5.1 or 7.1 source's explicit downmix to stereo, its limiter after it (downmix_pan).
    pan = downmix_pan(ch, v['downmix']) if not v.get('bed') and v.get('downmix') else None
    stereo = 'aformat=sample_fmts=fltp,%s,%s' % (pan, DOWNMIX_LIMITER) if pan else None
    if mono or layout != 'pairs':
        chain = 'aformat=sample_fmts=fltp:channel_layouts=mono' if ch == 1 else \
            (stereo + ',pan=mono|c0=0.5*c0+0.5*c1' if stereo else
             'aformat=sample_fmts=fltp:channel_layouts=stereo,pan=mono|c0=0.5*c0+0.5*c1')
    else:
        chain = 'pan=stereo|c0=c0|c1=c0' if ch == 1 else (stereo or 'aformat=channel_layouts=stereo')
    if v.get('compress'):
        chain += ',' + COMP
    return head + chain


def _labels(plan, live, measure=False):
    """Input labels per source (an asplit when one source feeds several versions)."""
    vs = [v for v in plan['versions'] if v['use'] and v['source'] and (not measure or not v.get('same_as'))]
    uses = {}
    for v in vs:
        for s in [v['source']] + ([v['bed']] if v.get('bed') else []):
            uses.setdefault((s['input'], s['stream']), []).append(s)
    parts, pool = [], {}
    for (inp, st), lst in uses.items():
        lab = '[aid%d]' % lst[0]['aid'] if live else '[%d:a:%d]' % (inp, st)
        if len(lst) == 1:
            pool[(inp, st)] = [lab]
        else:
            outs = ['[i%d_%d_%d]' % (inp, st, j) for j in range(len(lst))]
            parts.append('%sasplit=%d%s' % (lab, len(lst), ''.join(outs)))
            pool[(inp, st)] = outs
    return vs, parts, (lambda s: pool[(s['input'], s['stream'])].pop(0))


# The full multichannel masters (mono8, mono16; the decision 2026-10-06, ADR-0020's 24 bits): WavPack,
# lossless, any channel count (FLAC stops at 8), in Matroska, which keeps its channel layout (mask 0x0000FFFF
# for mono16). The graph ends in 32-bit samples; the encoder keeps their top 24 bits (-bits_per_raw_sample 24:
# exact truncation, so the file is byte-reproducible; the error is under -138 dBFS, no dither needed at 24
# bits). The compression level: docs/research/media-film-tracks.md section 14 (size and time measured).
# The stereo-pairs and 4-channel masters stay 16-bit FLAC for the 16-bit cards (bit for bit through show.ps1).
MASTER_CODEC = ['-c:a', 'wavpack', '-sample_fmt', 's32p', '-bits_per_raw_sample', '24', '-compression_level', '2']
MASTER_END = ',asetnsamples=n=1024:p=0,aresample=48000:osf=s32[a]'


def build_graph(plan, rules, target='master'):
    """The filter graph for the mono8 and mono16 masters ('master': ffmpeg -filter_complex, inputs [i:a:s],
    output [a], 32-bit samples for MASTER_CODEC),
    the live mapping ('live': mpv --lavfi-complex, inputs [aidN], output [ao]) or the loudness measurement
    ('measure': ebur128@vN per version, output [o]). Every layout for 'live' and 'measure'; the stereo-pairs
    and 4-channel masters are made by prepare_film.ps1's own graph."""
    live = target == 'live'
    layout = plan['usb_layout']
    vs, parts, take = _labels(plan, live, target == 'measure')
    if target == 'measure':
        # Every branch ends in the one output (amix): ffmpeg 7.1 asserts ("best_input >= 0") when branches
        # of several input streams end in anullsink and only one reaches the output.
        outs = []
        for k, v in enumerate(vs):
            src = v['source']
            n = v['n']
            if not v.get('bed') and (src.get('channels') or 2) == 2:
                # Stereo: also the side (L-R)/2 (two languages on L and R, opposite phase); version_chain takes the
                # source's label once, so the split goes in after its stereo format.
                head = version_chain(dict(v, compress=False), k, take, layout, rules)
                parts.append(head.replace('aformat=sample_fmts=fltp:channel_layouts=stereo,pan=mono|c0=0.5*c0+0.5*c1',
                                          'aformat=sample_fmts=fltp:channel_layouts=stereo,asplit[m%d][d%d];[m%d]pan=mono|c0=0.5*c0+0.5*c1'
                                          % (k, k, k), 1) + (',' + COMP if v.get('compress') else '') +
                             ',ebur128@v%d=peak=true:framelog=verbose,aresample=48000[mv%d];[d%d]pan=mono|c0=0.5*c0-0.5*c1,'
                             'ebur128@s%d=framelog=verbose,aresample=48000[ms%d]' % (n, n, k, n, n))
                outs += ['[mv%d]' % n, '[ms%d]' % n]
            else:
                parts.append(version_chain(v, k, take, layout, rules) +
                             ',ebur128@v%d=peak=true:framelog=verbose,aresample=48000[mv%d]' % (n, n))
                outs.append('[mv%d]' % n)
        if not parts:
            return None
        if len(outs) == 1:
            return ';'.join(parts)[:-len(outs[0])] + '[o]'
        return ';'.join(parts) + ';' + ''.join(outs) + 'amix=inputs=%d:duration=longest:normalize=0[o]' % len(outs)
    places = PLACES[layout]
    by_n = {v['n']: v for v in vs}
    outs = []
    if not live and layout != 'pairs' and len(by_n) < len(places):
        # A master with unused channels: the used versions merged, then one pan that puts each on its USB channel
        # and leaves the others digital silence (0 x a channel: exact zeros). Not anullsrc: an endless lavfi source
        # next to the film's copied subtitle streams deadlocks ffmpeg 7.1 (nothing written, 0 % CPU: t1 on D:).
        used = [k for k in range(len(places)) if by_n.get(k + 1)]
        for j, k in enumerate(used):
            v = by_n[k + 1]
            parts.append('%s%s,aresample=48000,%s[a%d]' % (version_chain(v, k, take, layout, rules), _gain_chain(v, plan, live),
                                                          _place(places[k]), k))
        merged = ''.join('[a%d]' % k for k in used) + ('amerge=inputs=%d,' % len(used) if len(used) > 1 else 'anull,')
        pan = 'pan=%s|%s' % ('+'.join(places), '|'.join('c%d=%s' % (k, 'c%d' % used.index(k) if k in used else '0*c0')
                                                         for k in range(len(places))))
        return ';'.join(parts) + ';' + merged + pan + MASTER_END
    for k, place in enumerate(places):
        v = by_n.get(k + 1)
        if v:
            parts.append('%s%s,aresample=48000,%s[a%d]' % (version_chain(v, k, take, layout, rules, mono=layout != 'pairs'),
                                                          _gain_chain(v, plan, live), _place(place), k))
        else:
            parts.append('anullsrc=r=48000:cl=%s,%s[a%d]' % ('stereo' if '+' in place else 'mono', _place(place), k))
        outs.append('[a%d]' % k)
    end = '[ao]' if live else MASTER_END
    return ';'.join(parts) + ';' + ''.join(outs) + 'amerge=inputs=%d%s' % (len(outs), end)


def live_mapping(plan, rules):
    """ADR-0019 point 4: mpv's --lavfi-complex for playing the delivery file itself, the same filters as the
    mono8 master (gains to the film's level), so the Show Player and prepare_film give the same mix."""
    if not all(v['use'] for v in plan['versions'] if v['auracast']):
        return None
    graph = build_graph(plan, rules, 'live')
    files = []
    for k, p in enumerate(plan['inputs'][1:], 1):
        # Each audio file's rate and channels (player REQUEST 2026-10-15: name a live-mapped file that is not 48 kHz).
        a = next((x for x in plan['audio'] if x['input'] == k and not x.get('channel')), {})
        files.append({'file': p, 'sample_rate': a.get('sample_rate'), 'channels': a.get('channels'),
                      'rate_ok': rate_ok(a.get('sample_rate'))})
    return {'lavfi_complex': graph, 'audio_files': plan['inputs'][1:], 'audio_files_info': files,
            'audio_channels': out_layout(plan['channels']), 'usb_layout': plan['usb_layout'],
            'gains': plan['loudness']['measured'],
            'about': "mpv --lavfi-complex: [aidN] = mpv's audio track N (the film's tracks, then the audio_files "
                     "loaded with --audio-files in order), [ao] = the %s output for the hub (%s). The same "
                     "version_chain as prepare_film's mono8 master, gains to the film's level (none when not "
                     "measured), without the master's dither." % (
                         out_layout(plan['channels']), plan['usb_layout'])}


def film_gain(film_lufs, peaks, rules):
    """Rules 1.11 (the decision of 2026-10-29: the festival's level is -27 LUFS integrated, EBU R128, true
    peak at most -2 dBTP; the Show Player evens out every film to it): one gain for all the film's outputs, from the
    original version's integrated loudness to target_lufs, lowered so that no version's true peak (peaks, dBTP)
    goes over true_peak_dbtp: (gain dB, short by dB, why). No limiter: the mix is never altered. 0.1 dB steps."""
    lc = rules.r['loudness']
    if film_lufs is None:
        return None, None, 'no loudness of the original version'
    want = round(lc['target_lufs'] - film_lufs, 1)
    tops = [x for x in peaks if x is not None]
    if not tops:
        return want, 0.0, 'from the original %.1f LUFS to %s LUFS' % (film_lufs, _num(lc['target_lufs']))
    room = math.floor((lc['true_peak_dbtp'] - max(tops)) * 10 + 1e-9) / 10.0
    if want > room:
        return room, round(want - room, 1), ('from the original %.1f LUFS: %+.1f dB would put the loudest peak (%.1f dBTP) '
                                             'over %s dBTP, so %+.1f dB: short of %s LUFS by %.1f dB'
                                             % (film_lufs, want, max(tops), _num(lc['true_peak_dbtp']), room,
                                                _num(lc['target_lufs']), want - room))
    return want, 0.0, 'from the original %.1f LUFS to %s LUFS (the loudest peak %.1f dBTP leaves room)' % (
        film_lufs, _num(lc['target_lufs']), max(tops))


def measure_loudness(plan, rules, ffmpeg):
    """Every version's EBU R128 integrated loudness and true peak, on its mono after its own processing, in one
    ffmpeg pass over the film (and its extra audio files); the gains to the target and to the film's level."""
    graph = build_graph(plan, rules, 'measure')
    if not graph or not ffmpeg:
        return plan
    cmd = [ffmpeg, '-hide_banner', '-nostdin', '-nostats']
    for p in plan['inputs']:
        cmd += sound.input_args(p)          # AC-3 / E-AC-3 without Dolby DRC, as mpv plays them
    r = subprocess.run(cmd + ['-filter_complex', graph, '-map', '[o]', '-f', 'null', '-'], capture_output=True)
    log = r.stderr.decode('utf-8', 'replace')
    if r.returncode:
        plan['warnings'].append('the loudness could not be measured (ffmpeg exit %d)' % r.returncode)
        return plan

    def summary(name):
        m = re.search(r'\[ebur128@%s @ [^\]]+\] Summary:([^\[]*)' % name, log)
        if not m:
            return None, None
        i = re.search(r'I:\s+(-?[\d.]+|-inf) LUFS', m.group(1))
        p = re.search(r'Peak:\s+(-?[\d.]+|-inf) dBFS', m.group(1))
        val = (lambda g: None if not g or g.group(1) == '-inf' else float(g.group(1)))
        return val(i), val(p)
    lc = plan['loudness']
    for v in plan['versions']:
        if not v['use'] or v.get('same_as'):
            continue
        i, p = summary('v%d' % v['n'])
        side, _ = summary('s%d' % v['n'])
        if i is None or i <= -69.9:
            v['loudness'] = {'lufs': None, 'true_peak': p, 'gain_to_target_db': None, 'gain_to_film_db': None}
            plan['warnings'].append('%s (%s): silent; wrong stream, or L and R in opposite phase' % (v['slot'], v['track']['label']))
            continue
        v['loudness'] = {'lufs': round(i, 1), 'true_peak': p, 'gain_to_target_db': round(lc['target_lufs'] - i, 1),
                         'gain_to_film_db': None}
        if side is not None and side >= i - 3:
            v['loudness']['side_lufs'] = round(side, 1)
            plan['warnings'].append(
                '%s: L and R are largely unrelated or in opposite phase (side (L-R)/2 %.1f LUFS vs mix %.1f LUFS). Two '
                'languages on L and R, or a Dolby Surround (Lt/Rt) track? The mono mix puts L and R into one, and '
                'opposite-phase sound cancels. If the film has this version in 5.1 or mono, use that stream.' % (v['slot'], side, i))
    ref = next((v for v in plan['versions'] if v['use'] and v['track'] and v['track']['role'] == lc['reference']
                and (v['loudness'] or {}).get('lufs') is not None), None)
    lc['film_lufs'] = ref['loudness']['lufs'] if ref else None
    lc['measured'] = True
    # Rules 1.11: the film's gain to the festival's level, on every output alike (the Show Player applies it)
    lc['film_gain_db'], lc['film_gain_short_db'], lc['film_gain_why'] = film_gain(
        lc['film_lufs'], [(v['loudness'] or {}).get('true_peak') for v in plan['versions'] if v['use'] and v.get('loudness')],
        rules)
    for v in plan['versions']:
        if v.get('same_as') and v['use']:
            src = next((x for x in plan['versions'] if x['n'] == v['same_as']), None)
            v['loudness'] = dict(src['loudness']) if src and src['loudness'] else None
        lo = v['loudness']
        if not lo or lo.get('lufs') is None:
            continue
        lo['gain_to_film_db'] = round(lc['film_lufs'] - lo['lufs'], 1) if lc['film_lufs'] is not None else 0.0
        applied = bool(plan.get('master'))
        v['gain_db'] = lo['gain_to_target_db'] if applied else lo['gain_to_film_db']
        v['gain_applied'] = applied
        if applied and lo['true_peak'] is not None and lo['true_peak'] + lo['gain_to_target_db'] > lc['true_peak_dbtp']:
            plan['warnings'].append('%s: the gain would put its peaks %.1f dB over %s dBTP; a limiter holds them (the version '
                                    'may end up slightly under the target)' % (
                                        v['slot'], lo['true_peak'] + lo['gain_to_target_db'] - lc['true_peak_dbtp'],
                                        _num(lc['true_peak_dbtp'])))
    plan['live'] = live_mapping(plan, rules)
    return plan


def apply_gains(plan, rules, applied):
    """prepare_film's own measurements for the stereo-pairs and 4-channel masters ({n: (lufs, peak, gain)}),
    written into the plan as applied."""
    lc = plan['loudness']
    for v in plan['versions']:
        if v['n'] in applied:
            i, p, g = applied[v['n']]
            v['loudness'] = {'lufs': i, 'true_peak': p, 'gain_to_target_db': g, 'gain_to_film_db': None}
            v['gain_db'], v['gain_applied'] = g, True
    ref = next((v for v in plan['versions'] if v['use'] and v['track'] and v['track']['role'] == lc['reference']
                and v['loudness']), None)
    lc['film_lufs'] = ref['loudness']['lufs'] if ref else None
    lc['measured'] = True
    # Rules 1.11: the film's gain to the festival's level, on every output alike (the Show Player applies it)
    lc['film_gain_db'], lc['film_gain_short_db'], lc['film_gain_why'] = film_gain(
        lc['film_lufs'], [(v['loudness'] or {}).get('true_peak') for v in plan['versions'] if v['use'] and v.get('loudness')],
        rules)
    for v in plan['versions']:
        if v['loudness'] and lc['film_lufs'] is not None:
            v['loudness']['gain_to_film_db'] = round(lc['film_lufs'] - v['loudness']['lufs'], 1)
    plan['live'] = live_mapping(plan, rules)
    return plan


# ---- file sizes (our small files rule, 2026-10-05) ----------------------------------------------------

def stream_sizes(ffprobe_exe, path, info=None, scan=True):
    """{stream index: (bytes, how)} of a file's streams: mkvmerge's statistics tags (NUMBER_OF_BYTES, exact), else
    the stream's bit rate x its duration (MP4/MOV, close), else the sum of its packets (one read of the file;
    scan=False skips that)."""
    info = info or ffprobe(ffprobe_exe, path)
    fmt = info.get('format', {})
    out, todo = {}, []
    for st in info.get('streams', []):
        tags = _tags(st)
        nb = next((v for k, v in tags.items() if k.split('-')[0] == 'number_of_bytes'), None)
        if nb and str(nb).isdigit():
            out[st['index']] = (int(nb), 'tag')
            continue
        dur = _duration(st, fmt)
        if st.get('bit_rate') and str(st['bit_rate']).isdigit() and dur:
            out[st['index']] = (int(int(st['bit_rate']) * dur / 8), 'bit rate')
            continue
        todo.append(st['index'])
    if todo and scan:
        r = subprocess.run([ffprobe_exe, '-v', 'error', '-show_entries', 'packet=stream_index,size', '-of', 'csv=p=0', path],
                           capture_output=True)
        sums = {}
        for line in r.stdout.decode('ascii', 'replace').splitlines():
            parts = line.strip().split(',')
            if len(parts) >= 2 and parts[0].isdigit() and parts[1].isdigit():
                sums[int(parts[0])] = sums.get(int(parts[0]), 0) + int(parts[1])
        for i in todo:
            if i in sums:
                out[i] = (sums[i], 'packets')
    return out


def file_sizes(ffprobe_exe, path, info=None, scan=True):
    """The file's size and its streams' ({'bytes', 'duration', 'streams': [{index, type, codec, bytes, how}]})."""
    info = info or ffprobe(ffprobe_exe, path)
    sizes = stream_sizes(ffprobe_exe, path, info, scan)
    streams = []
    for st in info.get('streams', []):
        b, how = sizes.get(st['index'], (None, None))
        streams.append({'index': st['index'], 'type': st.get('codec_type'), 'codec': st.get('codec_name'),
                        'channels': st.get('channels'), 'bytes': b, 'how': how})
    return {'bytes': os.path.getsize(path), 'duration': _duration({}, info.get('format', {})), 'streams': streams}


def human_size(n):
    if n is None:
        return '?'
    for unit, k in (('GB', 1e9), ('MB', 1e6), ('kB', 1e3)):
        if n >= k:
            return '%.*f %s' % (2 if unit == 'GB' else (1 if n < 10 * k else 0), n / k, unit)
    return '%d B' % n


# ---- the remux: a clean MKV by stream copy (our small files rule, 2026-10-05) ---------------------------
# Each version stays its own track in its own codec (AAC, E-AC-3, Opus, FLAC ...): nothing is decoded and coded
# again, so nothing is lost and the file stays small. Only what must change is coded again, losslessly per track:
# a voice-only stem mixed over the original (an AD from a VI-N or a describer's WAV) becomes a stereo FLAC, 24-bit;
# 16- and 24-bit PCM becomes FLAC (the same samples, smaller; at most 8 channels). Tags, titles, flags,
# the order (the plan's) are written anew. The plan's live mapping then plays it (ADR-0019 point 4): the hub's
# channel layout (pairs, mono8, the 16-channel mono layout of ADR-0020) is a playback layout, not a file format.

PCM_TO_FLAC = ('pcm_s16le', 'pcm_s16be', 'pcm_s24le', 'pcm_s24be')
HUB_RATE = 48000
TO_48K = 'aresample=48000:resampler=soxr:precision=28'     # as dcp.py's 96 kHz DCPs (remux --to-48k)


def _mkv_language(lang, rules):
    """The ISO 639-2/B code Matroska uses (gre, fre, ger), else the T code."""
    e = rules.lang_entry(lang)
    return e.get('b') or lang


def role_flags(rules):
    """{role: ffmpeg disposition} from the rules' audio_flags (the first flag of each role)."""
    out = {}
    for fl, role in rules.r['audio_flags'].items():
        if fl != 'about' and role not in out:
            out[role] = fl
    return out


def version_title(v, rules):
    """The title a version's track gets in the remux: the broadcast's program info (rules 1.4: as it is, it names
    the language: 'Português (Brasil) · dublagem'; a plan of 1.3: with the language, 'Portuguese version',
    'Audio description (Greek)')."""
    b = v.get('broadcast') or {}
    t = v['track']
    if b.get('program_info_from') in ('title', 'words', 'festival') and b.get('program_info'):
        return b['program_info']        # 1.4: it names the language already ('Português (Brasil) · dublagem')
    info = b.get('program_info') or (t['role'] or 'version').capitalize()
    info = info.replace(' (no own version)', '')
    en = rules.lang_entry(t['language']).get('en') if t.get('language') else None
    return info if not en or en in info else '%s (%s)' % (info, en)


def _copy_or_flac(st, rules):
    """('flac', why) for 16/24-bit PCM that FLAC keeps sample for sample with its layout (mono, stereo or a
    named layout up to 8 channels; Matroska keeps no layout for PCM, and FLAC would call an unnamed 8-channel
    cinema track 7.1), else ('copy', why)."""
    lay = (st.get('channel_layout') or '').lower()
    ch = st.get('channels') or 0
    if st.get('codec_name') in PCM_TO_FLAC and ch <= 8 and (ch <= 2 or lay not in ('', 'unknown')) \
            and not cinema_how(ch, st.get('channel_layout'), rules, (st.get('tags') or {}).get('title')):
        return 'flac', '%s stored as FLAC (lossless: the same samples, smaller)' % st.get('codec_name')
    return 'copy', 'stream copy (%s, not coded again)' % (st.get('codec_name') or '?')


def _to_48k(how, why, st, to_48k):
    """remux --to-48k (2026-10-14): a track that is not 48 kHz becomes ('rate', why): coded again to FLAC 24-bit
    at 48 kHz with soxr; FLAC holds at most 8 channels, so a wider track stays as it was."""
    sr = int(st.get('sample_rate') or 0)
    if not to_48k or not sr or sr == HUB_RATE:
        return how, why
    if (st.get('channels') or 0) > 8:
        return how, why + '; %d Hz, but %d channels do not fit FLAC: not resampled' % (sr, st['channels'])
    return 'rate', '%d Hz coded again to 48 kHz (FLAC 24-bit, soxr)' % sr


def remux_plan(plan, rules, out_path, source_info, to_48k=False):
    """What the remux writes: [{'out': k, 'input', 'stream', 'how': 'copy'|'flac'|'rate'|'mix', 'versions': [n],
    'role', 'language', 'title', 'disposition', 'why'}], the audio tracks in the plan's order, then the film's
    other audio tracks. source_info: {input: ffprobe info} for the codecs. to_48k: tracks that are not 48 kHz are
    coded again to FLAC 24-bit 48 kHz ('rate'), every other one as before."""
    flags = role_flags(rules)
    vs = [v for v in plan['versions'] if v['use'] and v['track'] and v.get('priority') != 'filled' and not v.get('same_as')]
    first = next((v for v in plan['versions'] if v['n'] == 1 and v['use']), None)
    orig_lang = first['track']['language'] if first and first['track'] and first['track']['role'] == 'original' else None
    outs, by_key = [], {}

    def codec_of(inp, st):
        streams = [s for s in source_info[inp].get('streams', []) if s.get('codec_type') == 'audio']
        return streams[st] if st < len(streams) else {}

    for v in vs:
        t = v['track']
        if v.get('bed'):
            key = ('mix', v['n'])
            how, why = 'mix', 'a voice-only stem mixed over the original (%s): coded again as FLAC, 24-bit' % v['stem_over']
        else:
            key = (v['source']['input'], v['source']['stream'])
            if key in by_key:
                by_key[key]['versions'].append(v['n'])
                continue
            how, why = _to_48k(*_copy_or_flac(codec_of(*key), rules), codec_of(*key), to_48k)
        role = t['role'] if t['role'] != 'unknown' else SLOT_ROLE.get(POSITIONS[v['n'] - 1], 'original')
        role = 'ad' if role == 'narration' else role          # rules 1.11: an AD voice stem
        disp = [flags['ad' if role == 'easy_ad' else role]] if ('ad' if role == 'easy_ad' else role) in flags else []     # rules 1.15: easy_ad is flagged like an AD
        if role in ('ad', 'hoh', 'kids', 'easy', 'easy_ad') and orig_lang and t.get('language') and t['language'] != orig_lang:
            disp.append('dub')
        if v['n'] == 1:
            disp.insert(0, 'default')
        o = {'out': len(outs), 'input': v['source']['input'], 'stream': v['source']['stream'], 'how': how,
             'versions': [v['n']], 'role': role, 'language': t.get('language'), 'title': version_title(v, rules),
             'disposition': disp, 'why': why, 'codec': codec_of(v['source']['input'], v['source']['stream']).get('codec_name')}
        outs.append(o)
        by_key[key] = o
    # The versions that repeat another's track (the hall's original again, -FillMissing): listed with it.
    for v in plan['versions']:
        if v['use'] and v['track'] and (v.get('priority') == 'filled' or v.get('same_as')):
            o = by_key.get((v['source']['input'], v['source']['stream']))
            if o and v['n'] not in o['versions']:
                o['versions'].append(v['n'])
    # The film's other audio tracks (not one of the versions): copied as they are, never default. A voice stem
    # mixed into a version is left out (the mix holds it).
    stems = {(v['source']['input'], v['source']['stream']) for v in vs if v.get('bed')}
    for a in plan['audio']:
        key = (a['input'], a['stream'])
        if a.get('channel') or key in by_key or key in stems:
            continue
        st = codec_of(*key)
        how, why = _to_48k(*_copy_or_flac(st, rules), st, to_48k)
        o = {'out': len(outs), 'input': a['input'], 'stream': a['stream'], 'how': how, 'versions': [],
             'role': a['role'], 'language': a['language'], 'title': a.get('title') or '',
             'disposition': [flags[a['role']]] if a['role'] in flags and a['status'] == 'sure' else [],
             'why': 'not one of the versions: ' + why, 'codec': st.get('codec_name')}
        outs.append(o)
        by_key[key] = o
    return outs


def remux_command(plan, rules, outs, out_path, ffmpeg, has_video=True):
    """The ffmpeg command of the remux."""
    cmd = [ffmpeg, '-hide_banner', '-nostdin', '-v', 'error', '-y']
    for p in plan['inputs']:
        cmd += sound.input_args(p)          # a stem mix decodes the original: without Dolby DRC (mpv's playback)
    cmd += _subtitle_args(plan, 'inputs', len(plan['inputs']))
    mixes = [v for v in plan['versions'] if any(o['how'] == 'mix' and v['n'] in o['versions'] for o in outs)]
    graph = []
    if mixes:
        vs, parts, take = _labels({'versions': mixes}, live=False)
        graph = parts + ['%s,aresample=48000[mix%d]' % (version_chain(dict(v, compress=False), k, take, 'pairs', rules, mono=False),
                                                      v['n']) for k, v in enumerate(mixes)]
        cmd += ['-filter_complex', ';'.join(graph)]
    cmd += ['-map', '0:v?', '-map', '0:t?']
    for o in outs:
        cmd += ['-map', '[mix%d]' % o['versions'][0] if o['how'] == 'mix' else '%d:a:%d' % (o['input'], o['stream'])]
    cmd += _subtitle_args(plan, 'maps', len(plan['inputs']), mkv_codes=True)
    cmd += ['-c:v', 'copy', '-c:t', 'copy', '-map_metadata', '0', '-map_chapters', '0']
    if has_video:
        cmd += ['-map_metadata:s:v', '0:s:v']      # the video keeps its tags; audio and subtitles get new ones
    for o in outs:
        k = o['out']
        if o['how'] == 'copy':
            cmd += ['-c:a:%d' % k, 'copy']
        elif o['how'] == 'rate':
            cmd += ['-filter:a:%d' % k, TO_48K, '-c:a:%d' % k, 'flac', '-sample_fmt:a:%d' % k, 's32']
        else:
            cmd += ['-c:a:%d' % k, 'flac', '-sample_fmt:a:%d' % k, 's32' if o['how'] == 'mix' or '24' in (o['codec'] or '') else 's16']
        if o['language']:
            cmd += ['-metadata:s:a:%d' % k, 'language=' + _mkv_language(o['language'], rules)]
        if o['title']:
            cmd += ['-metadata:s:a:%d' % k, 'title=' + o['title']]
        cmd += ['-disposition:a:%d' % k, '+'.join(o['disposition']) or '0']
    return cmd + [out_path]


def _subtitle_args(plan, part, first_input, mkv_codes=False):
    """ffmpeg arguments for the plan's subtitles: 'inputs' (the sidecar files) or 'maps' (map, codec, language, title,
    flags). Shared by ffargs (the masters) and the remux (mkv_codes: Matroska's ISO 639-2/B language codes)."""
    out, nxt, k = [], first_input, 0
    rules = Rules() if mkv_codes else None
    for s in plan['subtitles']:
        if s['action'] == 'drop':
            continue
        if s['source'] == 'embedded':
            m = ['-map', '0:s:%d' % s['stream']]
        else:
            if s.get('charset'):
                out += ['-sub_charenc', s['charset']] if part == 'inputs' else []
            out += ['-i', s['file']] if part == 'inputs' else []
            m = ['-map', '%d:s:0' % nxt]
            nxt += 1
        if part == 'maps':
            out += m + ['-c:s:%d' % k, 'srt' if s['action'] == 'srt' else 'copy']
            if s['language']:
                out += ['-metadata:s:s:%d' % k, 'language=' + (_mkv_language(s['language'], rules) if mkv_codes else s['language'])]
            out += ['-metadata:s:s:%d' % k, 'title=' + s['title'],
                    '-disposition:s:%d' % k, '+'.join(s['flags']) or '0']
        k += 1
    return out


def remux(res, plan, rules, out_path, ffmpeg, ffprobe_exe, log=None, check=None, to_48k=False):
    """Write the remux and turn the plan into the remux's tracks.json: every version's source becomes the remux's
    own stream (stems already mixed), the live mapping is made again for it, plan['remux'] says what was copied
    and what was coded again, and the sizes. check: a Recogniser that reads the remux back (the self-check: the
    new tags must say what the plan says). to_48k: tracks that are not 48 kHz coded again (remux_plan)."""
    log = log or (lambda m: None)
    info = {k: ffprobe(ffprobe_exe, p) for k, p in enumerate(plan['inputs'])}
    outs = remux_plan(plan, rules, out_path, info, to_48k)
    cmd = remux_command(plan, rules, outs, out_path, ffmpeg,
                        any(st.get('codec_type') == 'video' for st in info[0].get('streams', [])))
    log('  writing %s (%d audio tracks: %s) ...' % (out_path, len(outs), ', '.join('%d %s' % (o['out'] + 1, o['how']) for o in outs)))
    r = subprocess.run(cmd, capture_output=True)
    if r.returncode:
        raise RuntimeError('ffmpeg failed (exit %d): %s' % (r.returncode, r.stderr.decode('utf-8', 'replace').strip()[-800:]))
    src_size = sum(os.path.getsize(p) for p in plan['inputs'])
    out_info = ffprobe(ffprobe_exe, out_path)
    sizes = file_sizes(ffprobe_exe, out_path, out_info)
    aud = [s for s in sizes['streams'] if s['type'] == 'audio']
    for o in outs:
        o['bytes'] = aud[o['out']]['bytes'] if o['out'] < len(aud) else None
    # The plan, now about the remux: one input, every version on its own stream of it.
    new = json.loads(json.dumps(plan))
    by_src = {(o['input'], o['stream']): o for o in outs if o['how'] != 'mix'}
    for v in new['versions']:
        if not v['use'] or not v['track']:
            continue
        o = next((x for x in outs if x['how'] == 'mix' and v['n'] in x['versions']), None) or \
            by_src.get((v['source']['input'], v['source']['stream']))
        if not o:
            o = next(x for x in outs if v['same_as'] in x['versions'])
        if o['how'] == 'mix':
            v['source'] = {'input': 0, 'stream': o['out'], 'channel': None, 'pick': None, 'channels': 2, 'aid': o['out'] + 1}
            v['reasons'].append('the stem mixed over the original once, in the remux (stream %d)' % o['out'])
            v['bed'], v['stem_over'], v['downmix'] = None, None, None    # the mix is stereo (its bed downmixed in it)
            v['track'] = dict(v['track'], stem=False, pick=None, channel=None)
        else:
            v['source'] = dict(v['source'], input=0, stream=o['out'], aid=o['out'] + 1)
        v['use'] = dict(v['use'], input=0, stream=o['out'])
        v['track'] = dict(v['track'], file=os.path.abspath(out_path), input=0, stream=o['out'], title=o['title'],
                          label='audio %d' % (o['out'] + 1) + (', channel %d' % v['track']['channel'] if v['track'].get('channel') else ''))
    out_aud = [st for st in out_info.get('streams', []) if st.get('codec_type') == 'audio']
    new['audio'] = []
    for o in outs:
        st = out_aud[o['out']] if o['out'] < len(out_aud) else {}
        sr = int(st.get('sample_rate') or 0) or None
        new['audio'].append({'label': 'audio %d' % (o['out'] + 1), 'file': os.path.abspath(out_path), 'input': 0, 'stream': o['out'],
                             'role': o['role'], 'language': o['language'], 'confidence': None, 'status': 'remux', 'title': o['title'],
                             'stem': False, 'channel': None, 'pick': None, 'sample_rate': sr, 'channels': st.get('channels'),
                             'rate_ok': rate_ok(sr)})
    k = 0
    for s in new['subtitles']:
        if s['action'] == 'drop':
            continue
        s.update({'source': 'embedded', 'file': os.path.abspath(out_path), 'stream': k, 'action': 'copy', 'charset': None,
                  'codec': 'subrip' if s['action'] == 'srt' else s['codec']})
        k += 1
    new['inputs'] = [os.path.abspath(out_path)]
    new['source'] = os.path.abspath(out_path)
    new['master'] = None
    new['slots'] = new['versions'][:len(new['slots'])]
    new['remux'] = {
        'file': os.path.abspath(out_path), 'from': plan['inputs'], 'bytes': sizes['bytes'], 'source_bytes': src_size,
        'audio': [{k2: o[k2] for k2 in ('out', 'input', 'stream', 'how', 'codec', 'versions', 'role', 'language', 'title',
                                         'disposition', 'why', 'bytes')} for o in outs],
        'coded_again': [o['out'] for o in outs if o['how'] != 'copy'],
        'about': "the small files rule (2026-10-05): a clean MKV by stream copy; only a stem mix (FLAC 24-bit) "
                 "and 16/24-bit PCM (FLAC, lossless) are coded again, with --to-48k (prepare_film -To48k) also every "
                 "track that is not 48 kHz ('rate': FLAC 24-bit 48 kHz, soxr). Play it with 'live' (mpv --lavfi-complex): the "
                 "USB layout is a playback layout, not a file format."}
    new['live'] = live_mapping(new, rules)
    if check:
        log('  reading the remux back (the self-check) ...')
        back = check.recognise(out_path, sidecars=False)
        problems = []
        for o in outs:
            if not o['versions']:
                continue
            a = next((x for x in back['audio'] if x['stream'] == o['out'] and not x.get('channel')), None)
            if not a or (a['role'], a['language']) != (o['role'], o['language']) or a['status'] not in ('sure', 'likely'):
                problems.append('stream %d: written as %s/%s, read back as %s/%s (%s)' % (
                    o['out'], o['role'], o['language'], a and a['role'], a and a['language'], a and a['status']))
        new['remux']['check'] = problems
        for p in problems:
            new['warnings'].append('the remux reads back differently: ' + p)
    return new


def describe_remux(plan):
    rx = plan['remux']
    lines = ['  %s: %s (the delivery: %s)' % (os.path.basename(rx['file']), human_size(rx['bytes']), human_size(rx['source_bytes']))]
    for o in rx['audio']:
        lines.append('    audio %d  %-5s %-8s %-10s %-4s %-9s %s%s' % (
            o['out'] + 1, o['how'], o['codec'] or '?', o['role'], o['language'] or '?', human_size(o['bytes']), o['title'],
            ('  [versions %s]' % ','.join(map(str, o['versions']))) if o['versions'] else '  [not a version]'))
    return '\n'.join(lines)


# ---- text output -------------------------------------------------------------------------------------

def describe(res, rules):
    lines = ['%s  (%s, %s s)' % (res['file'], res['container'], round(res['duration'] or 0))]
    for a in res['audio']:
        lang = a['language'] or '?'
        lines.append('  %-18s %-10s %-4s %-8s %4.2f  %s ch %s  title=%r flags=%s' % (
            a['label'], a['role'], lang, a['status'], a['confidence'], a['channels'], a['codec'],
            a['tags'].get('title', ''), ','.join(a['flags']) or '-'))
        for r in a['reasons']:
            lines.append('      + ' + r)
        if a.get('language_variant'):
            lines.append('      + variant %s (%s)' % (a['language_variant'], a['language_variant_reason']))
        for c in a['conflicts']:
            lines.append('      ! CONFLICT: ' + c)
        for n in a['notes']:
            lines.append('      . ' + n)
    for s in res['subtitles']:
        lines.append('  %-18s %-10s %-4s %-8s %4.2f  %s  title=%r flags=%s' % (
            s['label'][:18], s['kind'], s['language'] or '?', s['status'], s['confidence'], s['codec'],
            s['tags'].get('title', ''), ','.join(s['flags']) or '-'))
        for r in s['reasons'] + s['language_reasons']:
            lines.append('      + ' + r)
        if s.get('language_variant'):
            lines.append('      + variant %s (%s)' % (s['language_variant'], s['language_variant_reason']))
        for c in s['conflicts']:
            lines.append('      ! CONFLICT: ' + c)
        for n in s['notes']:
            lines.append('      . ' + n)
    for c in res['conflicts']:
        lines.append('  ! CONFLICT: ' + c)
    return '\n'.join(lines)


def describe_plan(plan):
    lines = []
    for s in plan.get('versions') or plan['slots']:
        t = s['track']
        what = ('%s (%s, %s, %s)' % (t['label'], t['role'], t['language'] or '?', t['confidence'])) if t else '-'
        if s['stem_over']:
            what += ' mixed over %s' % ('the original' if s['stem_over'] == 'INT' else s['stem_over'])
        if s.get('same_as') and s.get('priority') != 'filled':
            what += ' = version %d again' % s['same_as']
        how = s['use']['how'] if s['use'] else 'NOT DECIDED'
        how = 'filled from the original' if how == 'filled from INT' else how     # the key stays, the word INT is never shown
        where = 'Auracast %d' % s['n'] if s.get('auracast', True) else 'phones only (%s)' % ('phone.%d' % s['phone'])
        lines.append('  USB %-4s %-6s %-9s %s  [%s; %s]' % ('+'.join(map(str, s['usb'])), s['slot'], s['status'].upper(),
                                                         what, how, where))
        b = s.get('broadcast') or {}
        if b.get('name'):
            lines.append('        name "%s", program info "%s"' % (b['name'], b.get('program_info', '')))
        for r in s['reasons']:
            lines.append('        ' + r)
        if s.get('downmix'):
            lines.append('        downmix %s: %s (LFE dropped, a limiter at -1 dBFS)' % (s['downmix'], 'the original under the voice: standard'
                         if s.get('bed') else {'standard': 'L = FL + 0.7071 C + 0.7071 Ls', 'dialogue':
                                               'the dialogue boost, L = 0.7071 FL + C + 0.5 Ls'}[s['downmix']]))
        lo = s.get('loudness')
        if lo and lo.get('lufs') is not None:
            lines.append("        loudness %.1f LUFS, true peak %s dBTP; gain %+.1f dB to %s LUFS, %+.1f dB to the film's level" % (
                lo['lufs'], lo['true_peak'], lo['gain_to_target_db'], _num(plan['loudness']['target_lufs']),
                lo['gain_to_film_db'] or 0.0))
        if s['refusal']:
            lines.append('        ! ' + s['refusal'])
    for u in plan['unplaced']:
        lines.append('  not in the master: %s (%s, %s)%s' % (u['label'], u['role'], u['language'] or '?',
                                                          (': ' + u['reason']) if u.get('reason') else ''))
    for s in plan['subtitles']:
        lines.append('  subtitles: %s -> %s %s [%s] %s' % (s['label'], s['language'] or '?', s['kind'],
                                                          ','.join(s['flags']) or '-', s['action']))
    for p in plan['problems']:
        lines.append('  ! ' + p)
    for w in plan.get('warnings', []):
        lines.append('  WARNING: ' + w)
    return '\n'.join(lines)


def ffargs(plan_path, part, first_input=1):
    """A plan's decisions as lines for a shell script (prepare_film.sh) or prepare_film.ps1: 'streams' = one line
    per Auracast broadcast 'POSITION INPUT STREAM STEM COMPRESS DOWNMIX' (POSITION = INT/EL/AD/KIDS by place;
    STEM 1 for a voice-only stem or a cinema channel, which need prepare_film.ps1; COMPRESS 1 for the gentle
    compressor; DOWNMIX standard, dialogue or - for a stereo or mono source); 'inputs' / 'maps' = ffmpeg
    arguments for the subtitles, one per line (sidecar files become inputs from first_input on); 'refusals' =
    what the operator must decide; 'graph' = the mono8 / mono16 master's filter graph (one line); 'codec' = its
    ffmpeg audio codec arguments (MASTER_CODEC), one per line."""
    with open(plan_path, encoding='utf-8') as f:
        plan = json.load(f)
    out = []
    if part == 'streams':
        for k, s in enumerate(plan['slots']):
            if s['use']:
                odd = s['stem_over'] or (s.get('source') or {}).get('pick')
                out.append('%s %d %d %d %d %s' % (POSITIONS[k], s['use']['input'], s['use']['stream'], 1 if odd else 0,
                                                  1 if s.get('compress') else 0, s.get('downmix') or '-'))
    elif part == 'refusals':
        out = ['%s: %s' % (s['slot'], s['refusal']) for s in plan['slots'] if s['refusal']] + plan['problems']
    elif part == 'graph':
        out = [build_graph(plan, Rules(), 'master')]
    elif part == 'codec':
        out = list(MASTER_CODEC)
    elif part in ('inputs', 'maps'):
        out = _subtitle_args(plan, part, first_input)
    return out


def finish(plan_path, applied, out_path, rules):
    """prepare_film.ps1's measured gains (the stereo-pairs and 4-channel masters) into the plan, written as the
    master's tracks.json."""
    with open(plan_path, encoding='utf-8') as f:
        plan = json.load(f)
    plan['slots'] = plan['versions'][:len(plan['slots'])]        # one object again after the JSON round trip
    apply_gains(plan, rules, applied)
    with open(out_path, 'w', encoding='utf-8') as f:
        f.write(json.dumps(plan, ensure_ascii=False, indent=1))


SET_RX = re.compile(r'(INT|EL|AD|KIDS|V1[0-6]|V[1-9])=(\d+):(\d+)(?::(\d+))?')
DOWNMIX_RX = re.compile(r'(?i)(INT|EL|AD|KIDS|V1[0-6]|V[1-9])=(standard|dialogue)')


def remux_main(a, rec, rules, res, over, hall, log, festival=None):
    """tracks.py remux: the plan as for 'plan', then the clean MKV (exit 3 and nothing written when the plan
    refuses), its tracks.json, the sizes."""
    output = a.output or os.path.splitext(a.film)[0] + '_remux.mkv'
    if os.path.abspath(output) in [os.path.abspath(p) for p in [a.film] + a.audio]:
        print('remux: the output %s is one of the inputs' % output, file=sys.stderr)
        return 2
    plan = make_plan(res, rules, a.channels, over, a.fill_missing, a.accept_proposals, None, a.layout, hall,
                     a.only_set, not a.no_compression, a.venue, festival, getattr(a, 'downmix_by_pos', None))
    if a.no_subtitles:
        plan['subtitles'] = []
    if not a.json:
        print(describe(res, rules))
        print('\nThe versions (%d channels, %s):' % (plan['channels'], plan['usb_layout']))
        print(describe_plan(plan))
    if not plan['ok']:
        print('\nremux: not written, these broadcasts are not decided (see the ! lines above)', file=sys.stderr)
        return 3
    new = remux(res, plan, rules, output, rec.ffmpeg, rec.ffprobe, log, None if a.no_check else
                Recogniser(rules, rec.ffprobe, rec.ffmpeg, 'off', True), a.to_48k)
    if a.loudness:
        log('  measuring the loudness of every version (EBU R128) ...')
        measure_loudness(new, rules, rec.ffmpeg)
    path = a.out or os.path.splitext(output)[0] + '.tracks.json'
    with open(path, 'w', encoding='utf-8') as f:
        f.write(json.dumps(new, ensure_ascii=False, indent=1))
    if a.json:
        print(json.dumps(new, ensure_ascii=False, indent=1))
    else:
        print("\nThe remux (stream copy; the hub's layout is made while it plays, live):")
        print(describe_remux(new))
        for w in new['warnings']:
            print('  WARNING: ' + w)
        print('  tracks.json: %s' % path)
    return 0


def main(argv=None):
    argv = list(sys.argv[1:] if argv is None else argv)
    if hasattr(sys.stdout, 'reconfigure'):
        sys.stdout.reconfigure(encoding='utf-8')
    if argv[:1] == ['ffargs']:
        a = argparse.ArgumentParser(prog='tracks.py ffargs')
        a.add_argument('plan')
        a.add_argument('--part', choices=['streams', 'inputs', 'maps', 'refusals', 'graph', 'codec'], required=True)
        a.add_argument('--first-input', type=int, default=1)
        o = a.parse_args(argv[1:])
        print('\n'.join(ffargs(o.plan, o.part, o.first_input)))
        return 0
    if argv[:1] == ['finish']:
        a = argparse.ArgumentParser(prog='tracks.py finish')
        a.add_argument('plan')
        a.add_argument('--applied', action='append', default=[], metavar='N=LUFS:PEAK:GAIN',
                       help="prepare_film's measurement of version N (1-based)")
        a.add_argument('--out', required=True)
        a.add_argument('--rules')
        o = a.parse_args(argv[1:])
        applied = {}
        for item in o.applied:
            m = re.fullmatch(r'(\d)=(-?[\d.]+):(-?[\d.]+):(-?[\d.]+)', item.strip())
            if not m:
                a.error('--applied %s: write N=LUFS:PEAK:GAIN' % item)
            applied[int(m.group(1))] = tuple(round(float(m.group(k)), 1) for k in (2, 3, 4))
        finish(o.plan, applied, o.out, Rules(o.rules))
        return 0
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('command', choices=['probe', 'plan', 'check', 'remux'])
    ap.add_argument('film')
    ap.add_argument('--audio', action='append', default=[], help='an extra audio file (e.g. an AD stem)')
    ap.add_argument('--sub', action='append', default=[], help='an extra subtitle file')
    ap.add_argument('--no-sidecars', action='store_true')
    ap.add_argument('--sound', choices=['auto', 'on', 'off'], default='auto')
    ap.add_argument('--no-names', action='store_true')
    ap.add_argument('--channels', type=int, choices=[4, 8, 16], default=8)
    ap.add_argument('--layout', choices=['pairs', 'mono8', 'mono16'],
                    help='plan: the USB layout (8 channels: pairs, the default, or mono8; mono16 = the 16-channel card)')
    ap.add_argument('--hall', help="the hall's language for the priority list (ISO 639-2, default the rules' ell)")
    ap.add_argument('--venue', help="the Broadcast Names' first word (the festival's venue, default the rules' Cinema; "
                                    "Latin letters only, transliterated)")
    ap.add_argument('--festival-language', help="the festival's language for program info a version's own language has "
                                                "no words for (ISO 639, default the rules' ell)")
    ap.add_argument('--set', action='append', default=[], metavar='SLOT=INPUT:STREAM[:CHANNEL]',
                    help="plan: the operator's choice for a position: INT, EL, AD, KIDS or V1..V8 (V16 in mono16), e.g. KIDS=0:3 "
                         "(input 0 = the film; CHANNEL = one channel of a cinema track, 1-based)")
    ap.add_argument('--downmix', action='append', default=[], metavar='SLOT=standard|dialogue',
                    help="plan, remux: the downmix of a 5.1 / 7.1 version at that position (INT, EL, AD, KIDS or V1..V16): "
                         "standard (FL + 0.7071 C + 0.7071 Ls, the default) or dialogue (the dialogue boost, the default "
                         "of a hard-of-hearing version); the LFE is dropped in both")
    ap.add_argument('--only-set', action='store_true', help='plan: only the positions given with --set (no priority list)')
    ap.add_argument('--fill-missing', action='store_true', help='plan: a broadcast without a track carries the original')
    ap.add_argument('--accept-proposals', action='store_true', help='plan: use probable tracks without asking')
    ap.add_argument('--no-compression', action='store_true', help='plan: no compressor on the accessibility versions')
    ap.add_argument('--master', help='plan: the master file the plan is for (written into the JSON)')
    ap.add_argument('--output', help='remux: the MKV to write (default <film>_remux.mkv); its tracks.json goes next to it '
                                     '(<output without .mkv>.tracks.json) unless --out names another file')
    ap.add_argument('--no-subtitles', action='store_true', help='remux: no subtitle tracks at all')
    ap.add_argument('--no-check', action='store_true', help='remux: do not read the remux back (the self-check)')
    ap.add_argument('--to-48k', action='store_true', help='remux: code every track that is not 48 kHz again, to FLAC '
                    '24-bit 48 kHz (soxr); the others stay stream copies')
    ap.add_argument('--json', action='store_true')
    ap.add_argument('--out', help='write the JSON there (UTF-8) instead of printing it')
    ap.add_argument('--lang', choices=['both', 'el', 'en'], default='both', help='check: report language')
    ap.add_argument('--loudness', action='store_true', help="plan: measure every version's loudness (check: always)")
    ap.add_argument('--no-loudness', action='store_true', help='check: do not measure the loudness')
    ap.add_argument('--target-lufs', type=float, help='plan: the loudness a master brings every version to (-27, rules 1.11)')
    ap.add_argument('--true-peak', type=float, help='plan: the true-peak limit of a master (-2 dBTP)')
    ap.add_argument('--ffprobe')
    ap.add_argument('--ffmpeg')
    ap.add_argument('--rules')
    a = ap.parse_args(argv)
    rules = Rules(a.rules)
    if a.target_lufs is not None:
        rules.r['loudness']['target_lufs'] = a.target_lufs
    if a.true_peak is not None:
        rules.r['loudness']['true_peak_dbtp'] = a.true_peak
    hall = None
    if a.hall:
        hall, _ = rules.language(a.hall)
        if not hall:
            ap.error('--hall %s: not a language code' % a.hall)
    festival = None
    if a.festival_language:
        festival, _ = rules.language(a.festival_language)
        if not festival:
            ap.error('--festival-language %s: not a language code' % a.festival_language)
    log = (lambda m: print(m, file=sys.stderr)) if not a.json else (lambda m: None)
    rec = Recogniser(rules, a.ffprobe, a.ffmpeg, a.sound, not a.no_names, log)
    if a.command == 'check':
        import check_film
        return check_film.run(rec, a.film, a.audio, a.sub, not a.no_sidecars, a.lang, a.json,
                              not a.no_loudness, hall=hall, spec_loudness=a.loudness, venue=a.venue, festival=festival)
    over = {}
    for item in a.set:
        m = SET_RX.fullmatch(item.strip().upper())
        if not m:
            ap.error('--set %s: write SLOT=INPUT:STREAM[:CHANNEL], e.g. KIDS=0:3 or V5=0:0:8' % item)
        over[m.group(1)] = (int(m.group(2)), int(m.group(3))) + ((int(m.group(4)),) if m.group(4) else ())
    a.downmix_by_pos = {}
    for item in a.downmix:
        m = DOWNMIX_RX.fullmatch(item.strip())
        if not m:
            ap.error('--downmix %s: write SLOT=standard or SLOT=dialogue, e.g. KIDS=dialogue or V5=standard' % item)
        slot = m.group(1).upper()
        a.downmix_by_pos[POSITIONS.index(slot) if slot in POSITIONS[:4] else int(slot[1:]) - 1] = m.group(2).lower()
    try:
        usb_layout(a.channels, a.layout)
    except ValueError as e:
        ap.error(str(e))
    res = rec.recognise(a.film, a.audio, a.sub, not a.no_sidecars)
    out = res
    if a.command == 'remux':
        return remux_main(a, rec, rules, res, over, hall, log, festival)
    if a.command == 'plan':
        out = make_plan(res, rules, a.channels, over, a.fill_missing, a.accept_proposals, a.master, a.layout, hall,
                        a.only_set, not a.no_compression, a.venue, festival, a.downmix_by_pos)
        if a.loudness and out['ok']:
            log('  measuring the loudness of every version (EBU R128) ...')
            measure_loudness(out, rules, rec.ffmpeg)
    if a.json or a.out:
        text = json.dumps(out, ensure_ascii=False, indent=1)
        if a.out:
            with open(a.out, 'w', encoding='utf-8') as f:
                f.write(text)
        else:
            print(text)
    if not a.json:
        print(describe(res, rules))
        if a.command == 'plan':
            print('\nThe master (%d channels, %s):' % (out['channels'], out['usb_layout']))
            print(describe_plan(out))
    if a.command == 'plan':
        return 0 if out['ok'] else 3
    return 0


if __name__ == '__main__':
    sys.exit(main())
