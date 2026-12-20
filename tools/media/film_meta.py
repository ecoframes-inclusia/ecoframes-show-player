# SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
# SPDX-License-Identifier: MIT

"""Film-level metadata for a prepared film: tags, chapters, a cover (media part; our research of 2026-10-07).

The remux, the master and a DCP's show copy carry the film's own facts (title in the festival's language and in
English, original title, year, director, country, synopsis in Greek and English, section, IMDb / ISAN, rating,
distributor), chapters (Film, Intermission point, End credits) and a cover, so the Show Player, mpv and any player
show them. One stream-copy pass adds them; every track keeps its name, language and flags exactly as tracks.json has
them (the self-check compares the file before and after), and <film>.tracks.json gets a 'film' key (an addition).

  python film_meta.py apply OUT.mkv --meta FILM.json|FILM.nfo|PROGRAMME.csv [--row N] [--source DELIVERY] [--json]
  python film_meta.py show FILE [--json]                      the film-level tags, chapters and covers of a file
  python film_meta.py template                                an empty FILM.json to fill in

FILM.json (UTF-8; every field optional): {"title": "Το Δάσος", "title_en": "The Forest", "original_title": "La Forêt",
"year": 2025, "director": "...", "country": "FR", "synopsis_el": "...", "synopsis_en": "...", "section": "...",
"content_type": "Feature" | "Short" | "Documentary" ..., "imdb": "tt1234567", "isan": "...", "rating": "K-12",
"distributor": "...", "end_credits": "1:31:20" (or seconds), "intermission": "0:52:00", "chapters": [{"start":
"0:00", "title": "..."}], "cover": "poster.jpg", "cover_land": "still.jpg"}. A Kodi NFO (<movie>: title, originaltitle,
year, director, country, plot / outline, uniqueid type=imdb, mpaa, studio, genre) and a programme row (CSV, ';' or ',',
UTF-8 with or without BOM, as Greek Excel writes it; columns title / film, title_en, original_title, year, director,
country, synopsis_el, synopsis_en, section, imdb ...; --row N, else the row whose film / file matches the source file)
work the same. Without any, the title comes from the file name (rules 1.7 film_names).
Optional: with MKVToolNix installed (mkvpropedit in PATH or C:\\Program Files\\MKVToolNix), a second pass writes what
ffmpeg cannot: LanguageBCP47 on the tracks (pt-BR, es-419), the text-descriptions flag on audio description, the
nested ORIGINAL / TITLE tag, chapter names in Greek and English, and track statistics; without it, a note says so.
"""
import argparse
import csv
import io
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
import xml.etree.ElementTree as ET

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import sound  # noqa: E402
import tracks  # noqa: E402

SCHEMA = 'inclusia.film-meta/1'
FIELDS = ['title', 'title_en', 'original_title', 'year', 'director', 'country', 'synopsis_el', 'synopsis_en', 'section',
          'content_type', 'imdb', 'isan', 'rating', 'distributor', 'end_credits', 'intermission', 'chapters', 'cover',
          'cover_land']
COVER_SHORT_SIDE = 600


class MetaError(Exception):
    pass


# ---- reading the film's facts -----------------------------------------------------------------------------------

def seconds(v):
    """'1:31:20', '52:00', '3120.5' or a number -> seconds (float), else None."""
    if v is None or v == '':
        return None
    if isinstance(v, (int, float)):
        return float(v)
    p = str(v).strip().replace(',', '.').split(':')
    try:
        s = 0.0
        for x in p:
            s = s * 60 + float(x)
        return s
    except ValueError:
        return None


def _clean(d):
    out = {}
    for k in FIELDS:
        v = d.get(k)
        if v is None or (isinstance(v, str) and not v.strip()):
            continue
        out[k] = v.strip() if isinstance(v, str) else v
    if 'year' in out:
        m = re.search(r'(19|20)\d{2}', str(out['year']))
        out['year'] = int(m.group(0)) if m else None
        if not out['year']:
            del out['year']
    return out


def load_json(path):
    with open(path, encoding='utf-8-sig') as f:
        d = json.load(f)
    if isinstance(d.get('synopsis'), dict):
        for k in ('el', 'en'):
            if not d.get('synopsis_' + k):
                d['synopsis_' + k] = d['synopsis'].get(k)
    return _clean(d)


def load_nfo(path):
    """A Kodi movie NFO (XML)."""
    try:
        root = ET.parse(path).getroot()
    except (ET.ParseError, OSError) as e:
        raise MetaError('%s: not readable as an NFO (XML): %s' % (path, e))

    def t(name):
        el = root.find(name)
        return el.text.strip() if el is not None and el.text else None
    d = {'title': t('title'), 'original_title': t('originaltitle'), 'year': t('year') or t('premiered'),
         'director': ', '.join(e.text.strip() for e in root.findall('director') if e.text) or None,
         'country': ', '.join(e.text.strip() for e in root.findall('country') if e.text) or None,
         'synopsis_en': t('plot') or t('outline'), 'rating': t('mpaa'), 'distributor': t('studio'),
         'content_type': t('genre')}
    for u in root.findall('uniqueid'):
        if (u.get('type') or '').lower() == 'imdb' and u.text:
            d['imdb'] = u.text.strip()
    if not d.get('imdb') and t('id') and t('id').startswith('tt'):
        d['imdb'] = t('id')
    return _clean(d)


CSV_ALIASES = {'title': ['title', 'film', 'τίτλος', 'titlos', 'title_el'], 'title_en': ['title_en', 'english title',
                                                                                          'english_title', 'title (en)'],
               'original_title': ['original_title', 'original title', 'πρωτότυπος τίτλος'], 'year': ['year', 'έτος'],
               'director': ['director', 'σκηνοθέτης', 'σκηνοθεσία'], 'country': ['country', 'χώρα'],
               'synopsis_el': ['synopsis_el', 'σύνοψη', 'synopsis'], 'synopsis_en': ['synopsis_en', 'synopsis (en)'],
               'section': ['section', 'ενότητα', 'programme section'], 'imdb': ['imdb'], 'isan': ['isan'],
               'content_type': ['content_type', 'type', 'kind'], 'rating': ['rating'], 'distributor': ['distributor'],
               'end_credits': ['end_credits', 'credits'], 'intermission': ['intermission'], 'cover': ['cover', 'poster'],
               'file': ['file', 'αρχείο']}


def load_csv(path, row=None, source=None):
    """One row of a programme CSV (ADR-0027 point 2's template: ';' or ',', UTF-8 with or without BOM)."""
    raw = open(path, 'rb').read()
    try:
        text = raw.decode('utf-8-sig')
    except UnicodeDecodeError:
        text = raw.decode('cp1253')
    dialect = ';' if text.split('\n', 1)[0].count(';') >= text.split('\n', 1)[0].count(',') else ','
    rows = list(csv.DictReader(io.StringIO(text), delimiter=dialect))
    if not rows:
        raise MetaError('%s: no rows' % path)

    def norm(r):
        low = {(k or '').strip().lower(): v for k, v in r.items()}
        return {f: next((low[a] for a in al if low.get(a)), None) for f, al in CSV_ALIASES.items()}
    nrows = [norm(r) for r in rows]
    if row is not None:
        if not 1 <= row <= len(nrows):
            raise MetaError('--row %d: the CSV has rows 1-%d' % (row, len(nrows)))
        return _clean(nrows[row - 1])
    if source:
        base = os.path.basename(source).lower()
        guess = tracks.film_name(source, tracks.Rules())['title'].lower()
        for r in nrows:
            if r.get('file') and os.path.basename(r['file']).lower() == base:
                return _clean(r)
        for r in nrows:
            if r.get('title') and r['title'].lower() == guess:
                return _clean(r)
    if len(nrows) == 1:
        return _clean(nrows[0])
    raise MetaError('%s has %d rows: give --row N (or a "file" column that names %s)' % (
        path, len(nrows), os.path.basename(source or '?')))


def load(path, row=None, source=None):
    ext = os.path.splitext(path)[1].lower()
    if ext == '.json':
        return load_json(path)
    if ext in ('.nfo', '.xml'):
        return load_nfo(path)
    if ext in ('.csv', '.txt'):
        return load_csv(path, row, source)
    raise MetaError('%s: give a FILM.json, an NFO or a programme CSV' % path)


def find_sidecar(film):
    """<film>.film.json, <film>.nfo or movie.nfo next to the film, else None."""
    d, stem = os.path.dirname(os.path.abspath(film)), os.path.splitext(os.path.basename(film))[0]
    for n in (stem + '.film.json', stem + '.nfo', 'movie.nfo'):
        p = os.path.join(d, n)
        if os.path.exists(p):
            return p
    return None


# ---- what is written ------------------------------------------------------------------------------------------

def hdr_state(ffprobe, path):
    """'SDR', 'HDR10' (PQ), 'HLG' or 'Dolby Vision' of the first video stream (None without video)."""
    r = subprocess.run([ffprobe, '-v', 'error', '-select_streams', 'v', '-show_entries',
                        'stream=codec_name,color_transfer,color_primaries:stream_disposition=attached_pic:'
                        'stream_side_data=side_data_type', '-of', 'json', path], capture_output=True)
    try:
        st = [s for s in json.loads(r.stdout.decode('utf-8')).get('streams', [])
              if not (s.get('disposition') or {}).get('attached_pic')]
    except ValueError:
        return None
    if not st:
        return None
    s = st[0]
    if any('DOVI' in (x.get('side_data_type') or '').upper() or 'dolby vision' in (x.get('side_data_type') or '').lower()
           for x in s.get('side_data_list') or []):
        return 'Dolby Vision'
    trc = s.get('color_transfer') or ''
    if trc == 'smpte2084':
        return 'HDR10'
    if trc == 'arib-std-b67':
        return 'HLG'
    return 'SDR'


def media_tools_version(rules):
    return 'rules %s' % rules.r['version'].split()[0]


def film_tags(meta, rules, hdr=None, source=None, extra=None, prepared_by='prepare_film'):
    """[(key, value)] of the film-level tags, in this order (Matroska tag names; '-eng' / '-gre' set the TagLanguage)."""
    t = []
    title = meta.get('title') or meta.get('original_title') or meta.get('title_en')
    if title:
        t.append(('title', title))
    if meta.get('title_en') and meta.get('title_en') != title:
        t.append(('title-eng', meta['title_en']))
    if meta.get('original_title') and meta.get('original_title') != title:
        t.append(('ORIGINAL_TITLE', meta['original_title']))
    for k, tag in (('year', 'DATE_RELEASED'), ('director', 'DIRECTOR'), ('country', 'COUNTRY')):
        if meta.get(k):
            t.append((tag, str(meta[k])))
    if meta.get('synopsis_el'):
        t.append(('SYNOPSIS-gre', meta['synopsis_el']))
    if meta.get('synopsis_en'):
        t.append(('SYNOPSIS-eng', meta['synopsis_en']))
    for k, tag in (('content_type', 'CONTENT_TYPE'), ('imdb', 'IMDB'), ('isan', 'ISAN'), ('rating', 'LAW_RATING'),
                   ('distributor', 'DISTRIBUTED_BY')):
        if meta.get(k):
            t.append((tag, str(meta[k])))
    t.append(('COMMENT', 'prepared by Inclusia %s (media tools, %s) on %s' % (
        prepared_by, media_tools_version(rules), time.strftime('%Y-%m-%d'))))
    if meta.get('section'):
        t.append(('_INCLUSIA_SECTION', meta['section']))
    if hdr:
        t.append(('_INCLUSIA_HDR', hdr))
    if source:
        t.append(('_INCLUSIA_SOURCE', os.path.basename(source)))
    t.append(('_INCLUSIA_RULES', rules.r['version'].split()[0]))
    if meta.get('_from'):
        t.append(('_INCLUSIA_META_FROM', meta['_from']))
    for k, v in (extra or []):
        t.append((k, v))
    return t


def chapter_points(meta, duration):
    """[(start s, end s, title)]: the given chapters, else Film / Intermission point / End credits when known; None
    when the metadata says nothing about chapters (the file's own chapters stay)."""
    if meta.get('chapters'):
        pts = [(seconds(c.get('start')), c.get('title') or 'Chapter %d' % (k + 1)) for k, c in enumerate(meta['chapters'])]
    else:
        im, ec = seconds(meta.get('intermission')), seconds(meta.get('end_credits'))
        if im is None and ec is None:
            return None
        pts = [(0.0, 'Film')]
        if im is not None:
            pts.append((im, 'Intermission point'))
        if ec is not None:
            pts.append((ec, 'End credits'))
    pts = sorted((s, n) for s, n in pts if s is not None and 0 <= s < (duration or 1e12))
    out = []
    for k, (s, n) in enumerate(pts):
        e = pts[k + 1][0] if k + 1 < len(pts) else duration
        if e and e > s:
            out.append((s, e, n))
    return out


def _meta_escape(v):
    return re.sub(r'([=;#\\\n])', r'\\\1', str(v))


def ffmetadata(chapters):
    lines = [';FFMETADATA1']
    for s, e, n in chapters:
        lines += ['[CHAPTER]', 'TIMEBASE=1/1000', 'START=%d' % round(s * 1000), 'END=%d' % round(e * 1000),
                  'title=%s' % _meta_escape(n)]
    return '\n'.join(lines) + '\n'


def make_cover(ffmpeg, src, out, landscape):
    """A JPEG with its short side COVER_SHORT_SIDE px (never enlarged), as Matroska's cover.jpg / cover_land.jpg."""
    vf = ("scale='if(gte(iw,ih),-2,min(iw,%d))':'if(gte(iw,ih),min(ih,%d),-2)'" % (COVER_SHORT_SIDE, COVER_SHORT_SIDE))
    r = subprocess.run([ffmpeg, '-v', 'error', '-y', '-i', src, '-frames:v', '1', '-vf', vf, '-q:v', '3', out],
                       capture_output=True)
    if r.returncode:
        raise MetaError('the cover %s could not be read: %s' % (src, r.stderr.decode('utf-8', 'replace')[-200:]))
    return out


def image_size(ffprobe, path):
    r = subprocess.run([ffprobe, '-v', 'error', '-select_streams', 'v:0', '-show_entries', 'stream=width,height', '-of',
                        'csv=p=0', path], capture_output=True)
    try:
        w, h = [int(x) for x in r.stdout.decode().strip().split(',')[:2]]
        return w, h
    except ValueError:
        return None


# ---- the file before and after: the self-check ---------------------------------------------------------------------

def snapshot(ffprobe, path):
    r = subprocess.run([ffprobe, '-v', 'error', '-show_streams', '-show_format', '-show_chapters', '-of', 'json', path],
                       capture_output=True)
    j = json.loads(r.stdout.decode('utf-8') or '{}')
    streams = []
    for s in j.get('streams', []):
        tg = {k.lower(): v for k, v in (s.get('tags') or {}).items()}
        streams.append({'type': s.get('codec_type'), 'codec': s.get('codec_name'), 'language': tg.get('language'),
                        'title': tg.get('title'), 'filename': tg.get('filename'), 'mimetype': tg.get('mimetype'),
                        'disposition': {k: v for k, v in (s.get('disposition') or {}).items() if v},
                        'attached_pic': bool((s.get('disposition') or {}).get('attached_pic'))})
    return {'streams': streams, 'tags': (j.get('format') or {}).get('tags') or {},
            'chapters': [(round(float(c['start_time']), 3), round(float(c['end_time']), 3), (c.get('tags') or {}).get('title'))
                         for c in j.get('chapters', [])],
            'duration': float((j.get('format') or {}).get('duration') or 0)}


def _norm_tag(k):
    return k.upper()


def self_check(before, after, tags, chapters, covers):
    """What the pass should have done and did not (step 5): every tag written and read back, the chapters, the covers
    as attached pictures, and every track as it was (codec, language, title, flags)."""
    problems = []
    got = {_norm_tag(k): v for k, v in after['tags'].items()}
    for k, v in tags:
        if k == 'COMMENT':
            continue
        if got.get(_norm_tag(k)) != v:
            problems.append('the tag %s reads back as %r, %r written' % (k, got.get(_norm_tag(k)), v))
    if chapters is not None:
        want = [(round(s, 3), round(e, 3), n) for s, e, n in chapters]
        if [(c[0], c[2]) for c in after['chapters']] != [(c[0], c[2]) for c in want]:
            problems.append('the chapters read back as %s, %s written' % (after['chapters'], want))
    elif after['chapters'] != before['chapters']:
        problems.append("the file's own chapters changed")
    pics = [s['filename'] for s in after['streams'] if s['attached_pic']]
    for c in covers:
        if c not in pics:
            problems.append('the cover %s is not an attached picture (got %s)' % (c, pics or 'none'))
    keep_b = [s for s in before['streams'] if not s['attached_pic'] and s['type'] != 'attachment']
    keep_a = [s for s in after['streams'] if not s['attached_pic'] and s['type'] != 'attachment']
    if len(keep_b) != len(keep_a):
        problems.append('%d tracks before, %d after' % (len(keep_b), len(keep_a)))
    for k, (b, a) in enumerate(zip(keep_b, keep_a)):
        for f in ('type', 'codec', 'language', 'title', 'disposition'):
            if b[f] != a[f]:
                problems.append('track %d: %s %r became %r' % (k, f, b[f], a[f]))
    if abs(before['duration'] - after['duration']) > 0.05:
        problems.append('the length changed: %.3f s -> %.3f s' % (before['duration'], after['duration']))
    return problems


# ---- MKVToolNix (optional) ------------------------------------------------------------------------------------------

def find_mkvpropedit():
    for c in (os.environ.get('AURACAST_MKVPROPEDIT'), shutil.which('mkvpropedit'),
              r'C:\Program Files\MKVToolNix\mkvpropedit.exe', r'C:\Program Files (x86)\MKVToolNix\mkvpropedit.exe'):
        if c and os.path.exists(c):
            return c
    return None


def mkvtoolnix_plan(path, tracks_json, meta, chapters, workdir):
    """(mkvpropedit arguments after the file name, [files written]) for what ffmpeg cannot write: LanguageBCP47
    (language-ietf) from tracks.json's variants, the text-descriptions flag on audio description, the nested ORIGINAL
    TITLE tag, chapter names in Greek and English, track statistics."""
    args, files = [], []
    if tracks_json:
        audio = [a for a in tracks_json.get('audio', []) if a.get('input', 0) == 0]
        out_audio = (tracks_json.get('remux') or {}).get('audio')
        rows = out_audio if out_audio else [dict(a, out=a.get('stream')) for a in audio]
        for r in rows:
            n = r.get('out')
            if n is None:
                continue
            variant = r.get('language_variant')
            if not variant:
                src = next((a for a in audio if a.get('stream') == r.get('stream')), None)
                variant = (src or {}).get('language_variant')
            sel = 'track:a%d' % (int(n) + 1)
            if variant:
                args += ['--edit', sel, '--set', 'language-ietf=%s' % variant]
            if r.get('role') == 'ad':
                args += ['--edit', sel, '--set', 'flag-text-descriptions=1', '--set', 'flag-visual-impaired=1']
    if meta.get('original_title'):
        tags = os.path.join(workdir, 'tags.xml')
        root = ET.Element('Tags')
        tag = ET.SubElement(root, 'Tag')
        ET.SubElement(ET.SubElement(tag, 'Targets'), 'TargetTypeValue').text = '50'
        orig = ET.SubElement(tag, 'Simple')
        ET.SubElement(orig, 'Name').text = 'ORIGINAL'
        sub = ET.SubElement(orig, 'Simple')
        ET.SubElement(sub, 'Name').text = 'TITLE'
        ET.SubElement(sub, 'String').text = meta['original_title']
        ET.ElementTree(root).write(tags, encoding='utf-8', xml_declaration=True)
        args += ['--tags', 'global:%s' % tags]
        files.append(tags)
    if chapters:
        names_el = {'Film': 'Ταινία', 'Intermission point': 'Σημείο διαλείμματος', 'End credits': 'Τίτλοι τέλους'}
        ch = os.path.join(workdir, 'chapters.xml')
        root = ET.Element('Chapters')
        ed = ET.SubElement(root, 'EditionEntry')
        for s, e, n in chapters:
            a = ET.SubElement(ed, 'ChapterAtom')
            ET.SubElement(a, 'ChapterTimeStart').text = '%02d:%02d:%06.3f' % (s // 3600, s % 3600 // 60, s % 60)
            ET.SubElement(a, 'ChapterTimeEnd').text = '%02d:%02d:%06.3f' % (e // 3600, e % 3600 // 60, e % 60)
            for lang, ietf, text in (('eng', 'en', n), ('gre', 'el', names_el.get(n))):
                if not text:
                    continue
                dd = ET.SubElement(a, 'ChapterDisplay')
                ET.SubElement(dd, 'ChapterString').text = text
                ET.SubElement(dd, 'ChapterLanguage').text = lang
                ET.SubElement(dd, 'ChapLanguageIETF').text = ietf
        ET.ElementTree(root).write(ch, encoding='utf-8', xml_declaration=True)
        args += ['--chapters', ch]
        files.append(ch)
    args += ['--add-track-statistics-tags']
    return args, files


# ---- the pass -------------------------------------------------------------------------------------------------

def apply(out, meta, ffmpeg, ffprobe, rules, source=None, tracks_json_path=None, extra_tags=None, prepared_by='prepare_film',
          log=print, workdir=None):
    """Write the film-level tags, chapters and covers into OUT (an MKV) by one stream-copy pass; then the self-check,
    the optional mkvpropedit pass and tracks.json's 'film' key. Returns the report."""
    if not os.path.exists(out):
        raise MetaError('%s is not there' % out)
    before = snapshot(ffprobe, out)
    hdr = hdr_state(ffprobe, out)
    tags = film_tags(meta, rules, hdr, source, extra_tags, prepared_by)
    chapters = chapter_points(meta, before['duration'])
    work = tempfile.mkdtemp(prefix='film-meta-', dir=workdir)
    try:
        cmd = [ffmpeg, '-v', 'error', '-nostdin', '-y', '-i', out]
        if chapters is not None:
            ff = os.path.join(work, 'chapters.txt')
            open(ff, 'w', encoding='utf-8', newline='\n').write(ffmetadata(chapters))
            cmd += ['-f', 'ffmetadata', '-i', ff]
        covers, cover_files = [], []
        for key, want_land in (('cover', False), ('cover_land', True)):
            if meta.get(key):
                src = meta[key]
                if not os.path.isabs(src) and meta.get('_dir'):
                    src = os.path.join(meta['_dir'], src)
                size = image_size(ffprobe, src)
                if not size:
                    raise MetaError('the cover %s is not a picture' % src)
                land = size[0] > size[1]
                name = 'cover_land.jpg' if (land or want_land) else 'cover.jpg'
                if name in covers:
                    continue
                cover_files.append(make_cover(ffmpeg, src, os.path.join(work, name), land))
                covers.append(name)
        # every stream of the file, except old covers when new ones come
        # (ffmpeg shows a Matroska cover attachment as a video stream with attached_pic; fonts stay attachments)
        cmd += ['-map', '0']
        if covers:
            k_v = -1
            for s in before['streams']:
                if s['type'] == 'video':
                    k_v += 1
                    if s['attached_pic']:
                        cmd += ['-map', '-0:v:%d' % k_v]      # the old covers go: new ones come
        cmd += ['-map_metadata', '0', '-map_chapters', '1' if chapters is not None else '0', '-c', 'copy']
        n_old_t = len([s for s in before['streams'] if s['type'] == 'attachment'])
        for k, (f, name) in enumerate(zip(cover_files, covers)):
            cmd += ['-attach', f, '-metadata:s:t:%d' % (n_old_t + k), 'mimetype=image/jpeg',
                    '-metadata:s:t:%d' % (n_old_t + k), 'filename=%s' % name]
        for k, v in tags:
            cmd += ['-metadata', '%s=%s' % (k, v)]
        tmp = out + '.meta.mkv'
        cmd += ['-f', 'matroska', tmp]
        r = subprocess.run(cmd, capture_output=True)
        if r.returncode:
            raise MetaError('ffmpeg could not write the film metadata: %s' % r.stderr.decode('utf-8', 'replace')[-500:])
        after = snapshot(ffprobe, tmp)
        problems = self_check(before, after, tags, chapters, covers)
        if problems:
            os.remove(tmp)
            raise MetaError('the film metadata pass changed or lost something, the file is left as it was: ' +
                            ' | '.join(problems))
        os.replace(tmp, out)
        # MKVToolNix, when there
        tj = None
        if tracks_json_path and os.path.exists(tracks_json_path):
            tj = json.load(open(tracks_json_path, encoding='utf-8'))
        mkv = find_mkvpropedit()
        mkv_note = None
        if mkv:
            args, files = mkvtoolnix_plan(out, tj, meta, chapters, work)
            r = subprocess.run([mkv, out] + args, capture_output=True)
            mkv_note = ('mkvpropedit: %s' % ' '.join(a for a in args if not a.startswith(work))) if r.returncode in (0, 1) \
                else 'mkvpropedit failed (exit %d): %s' % (r.returncode, r.stdout.decode('utf-8', 'replace')[-300:])
            after2 = snapshot(ffprobe, out)
            if [s['codec'] for s in after2['streams']] != [s['codec'] for s in after['streams']]:
                problems.append('mkvpropedit changed the tracks')
        else:
            mkv_note = ('MKVToolNix not installed: LanguageBCP47 (pt-BR, es-419), the text-descriptions flag, the nested '
                        'ORIGINAL TITLE, chapter names in Greek and English and track statistics not written (README '
                        '"Film metadata" says how to install it)')
    finally:
        shutil.rmtree(work, ignore_errors=True)
    report = {'schema': SCHEMA, 'title': meta.get('title') or meta.get('original_title') or meta.get('title_en'),
              'meta': {k: v for k, v in meta.items() if not k.startswith('_')}, 'from': meta.get('_from'),
              'tags': [[k, v] for k, v in tags], 'hdr': hdr,
              'chapters': [{'start': s, 'end': e, 'title': n} for s, e, n in chapters] if chapters is not None else None,
              'covers': covers, 'check': problems, 'mkvtoolnix': mkv_note}
    if tj is not None:
        tj['film'] = report
        with open(tracks_json_path, 'w', encoding='utf-8') as f:
            json.dump(tj, f, ensure_ascii=False, indent=1)
    log('film metadata: %s%s, %d tags, %s, %s; %s' % (
        report['title'] or '(no title)', (' (%s)' % meta['year']) if meta.get('year') else '', len(tags),
        '%d chapters' % len(chapters) if chapters is not None else "the file's own chapters",
        ', '.join(covers) or 'no cover', mkv_note))
    return report


def resolve(meta_arg, film, source=None, row=None, rules=None):
    """The metadata to write: --meta FILE (JSON, NFO, CSV), 'auto' (a sidecar next to the source, else nothing), or
    'name' (only the title and year from the file name). Returns {} when there is nothing to write."""
    rules = rules or tracks.Rules()
    src = source or film
    if meta_arg in (None, '', 'none'):
        return {}
    if meta_arg == 'auto':
        p = find_sidecar(src)
        if not p:
            return {}
        meta_arg = p
    if meta_arg == 'name':
        n = tracks.film_name(src, rules)
        d = {'title': n['title']}
        if n['year']:
            d['year'] = n['year']
        d['_from'] = 'the file name (%s)' % n['how']
        return d
    d = load(meta_arg, row, src)
    d['_from'] = os.path.basename(meta_arg)
    d['_dir'] = os.path.dirname(os.path.abspath(meta_arg))
    if not d.get('title') and not d.get('original_title') and not d.get('title_en'):
        n = tracks.film_name(src, rules)
        d['title'] = n['title']
        d.setdefault('year', n['year']) if n['year'] else None
    return d


def show(ffprobe, path):
    s = snapshot(ffprobe, path)
    return {'tags': s['tags'], 'chapters': s['chapters'],
            'covers': [x['filename'] for x in s['streams'] if x['attached_pic']]}


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split('\n\n')[0], formatter_class=argparse.RawDescriptionHelpFormatter,
                                 epilog=__doc__.split('\n\n', 1)[1])
    sub = ap.add_subparsers(dest='command')
    p = sub.add_parser('apply')
    p.add_argument('file', help='the prepared film (MKV)')
    p.add_argument('--meta', required=True, help='FILM.json, an NFO, a programme CSV, auto (a sidecar) or name')
    p.add_argument('--row', type=int, help='the programme CSV row (1 = the first after the header)')
    p.add_argument('--source', help='the delivery file (its name, its sidecar FILM.json / NFO)')
    p.add_argument('--tracks-json', help="the file's tracks.json (default <file>.tracks.json): gets a 'film' key")
    p.add_argument('--json', action='store_true')
    p = sub.add_parser('show')
    p.add_argument('file')
    p.add_argument('--json', action='store_true')
    sub.add_parser('template')
    a = ap.parse_args(argv)
    if not a.command:
        ap.print_help()
        return 2
    ffmpeg, ffprobe = sound.find_ffmpeg('ffmpeg'), sound.find_ffmpeg('ffprobe')
    rules = tracks.Rules()
    try:
        if a.command == 'template':
            print(json.dumps({k: (None if k not in ('chapters',) else []) for k in FIELDS}, ensure_ascii=False, indent=1))
            return 0
        if a.command == 'show':
            s = show(ffprobe, a.file)
            if a.json:
                print(json.dumps(s, ensure_ascii=False, indent=1))
            else:
                for k, v in s['tags'].items():
                    print('%-16s %s' % (k, v))
                for c in s['chapters']:
                    print('chapter %8.3f-%8.3f %s' % c)
                print('covers: %s' % (', '.join(s['covers']) or 'none'))
            return 0
        meta = resolve(a.meta, a.file, a.source, a.row, rules)
        if not meta:
            print('no film metadata to write (no sidecar FILM.json / NFO next to %s)' % (a.source or a.file), file=sys.stderr)
            return 0
        tj = a.tracks_json or os.path.splitext(a.file)[0] + '.tracks.json'
        rep = apply(a.file, meta, ffmpeg, ffprobe, rules, a.source, tj, log=lambda m: print(m, file=sys.stderr))
        if a.json:
            print(json.dumps(rep, ensure_ascii=False, indent=1))
        return 0
    except MetaError as e:
        print('ERROR: %s' % e, file=sys.stderr)
        return 1


if __name__ == '__main__':
    sys.exit(main())
