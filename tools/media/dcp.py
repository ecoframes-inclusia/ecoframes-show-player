# SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
# SPDX-License-Identifier: MIT

"""Unencrypted DCPs (Digital Cinema Packages) for the Show Player: read, check, subtitles, convert once
(media part, EcoFrames Inclusia; ADR-0027 point 4: "convert once, play the copy").

mpv cannot play a DCP folder, and JPEG 2000 decodes far below real time on a laptop (4.9 fps at 2K on the
we PC), so a DCP is converted once, before show day, into a show copy that plays like any film: HEVC
Main10 (H.264 High as the fallback) at the DCP's own frame rate, X'Y'Z' turned into Rec.709, every sound
channel as PCM 24-bit, the subtitles as SRT tracks (and SRT + ASS files), in one MKV, plus its tracks.json
so the recogniser and the hub routing work as for any film.

  python dcp.py info DCP [--cpl ID] [--ov DIR]... [--estimate] [--json]     what is in it (and how long a
                                                                            conversion takes on this computer)
  python dcp.py check DCP [--cpl ID] [--ov DIR]... [--no-hash] [--json]     every file there, the PKL hashes
  python dcp.py subtitles DCP [--out DIR] [--width 1920]                    SRT and ASS files only
  python dcp.py convert DCP [--out FILM.mkv] [options]                      the show copy (resumes when run again)
  python dcp.py make-lut --out FILE.cube [--white d65|dci] [--size 65]      the colour transform as a 3D LUT
  python dcp.py colour-check DCP --reference IMAGE [--white ...] [--lut FILE.cube] [--json]
                                                                            a colour-bar DCP against its source

DCP = the folder with the ASSETMAP (Interop: ASSETMAP, SMPTE: ASSETMAP.xml). A version file (VF) uses assets
of its original version (OV): the OV folder is looked for next to the VF, or given with --ov.
Exit codes: 0 fine, 1 problems found (check) or the conversion failed, 2 not a DCP / not readable / usage,
4 encrypted (it needs a KDM and a cinema server), 5 a VF whose OV is not there, 6 not supported (3D),
7 not enough free disk space, 130 interrupted (run the same command again: it resumes).
Progress: --progress text (stderr, the default) or json (one JSON object per line on stdout, for the Show
Player: {"event": "progress", "stage": "convert", "done": .., "total": .., "percent": .., "rate": ..,
"eta_s": ..}, then {"event": "done", ...} or {"event": "error", "code": .., "message": ..}).
Python 3.8+ standard library plus ffmpeg/ffprobe (with the jpeg2000 decoder; libx265 or a hardware HEVC
encoder). The use: tools/media/README.md "DCPs"; the method and the measurements: docs/research/media-dcp.md.
"""
import argparse
import base64
import hashlib
import json
import math
import os
import re
import shutil
import struct
import subprocess
import sys
import time
import xml.etree.ElementTree as ET
from fractions import Fraction

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import sound  # noqa: E402

SCHEMA_INFO = 'inclusia.dcp-info/1'
SCHEMA_WORK = 'inclusia.dcp-convert/1'
EXIT_OK, EXIT_PROBLEMS, EXIT_USAGE, EXIT_ENCRYPTED, EXIT_NO_OV, EXIT_UNSUPPORTED, EXIT_NO_SPACE = 0, 1, 2, 4, 5, 6, 7
EXIT_INTERRUPTED = 130

ENCRYPTED_MESSAGE = (
    'This DCP is encrypted: %s. Only a cinema server with a key made for it (a KDM) can play it; the Show '
    'Player cannot, and it cannot be converted. Ask the distributor for an unencrypted DCP of the film (or a '
    'ProRes or H.264 file) for the festival.')


class DcpError(Exception):
    def __init__(self, code, message):
        Exception.__init__(self, message)
        self.code = code
        self.message = message


# ---- XML ---------------------------------------------------------------------------------------------

def _local(tag):
    return tag.rsplit('}', 1)[-1] if isinstance(tag, str) else ''


def _ns(el):
    return el.tag[1:].split('}', 1)[0] if el.tag.startswith('{') else ''


def _kids(el, name):
    return [c for c in list(el) if _local(c.tag) == name] if el is not None else []


def _kid(el, name):
    k = _kids(el, name)
    return k[0] if k else None


def _text(el, name, default=None):
    k = _kid(el, name)
    if k is None or k.text is None:
        return default
    return k.text.strip()


def _int(el, name, default=None):
    t = _text(el, name)
    try:
        return int(t) if t not in (None, '') else default
    except ValueError:
        return default


def _uuid(text):
    t = (text or '').strip().lower()
    return t[9:] if t.startswith('urn:uuid:') else t


def _rate(text):
    """'24 1' (an edit rate) -> Fraction(24)."""
    if not text:
        return None
    p = text.split()
    try:
        return Fraction(int(p[0]), int(p[1]) if len(p) > 1 else 1)
    except (ValueError, ZeroDivisionError):
        return None


def _parse_xml(path):
    try:
        return ET.parse(path).getroot()
    except (ET.ParseError, OSError) as e:
        raise DcpError(EXIT_USAGE, '%s: not readable XML (%s)' % (path, e))


def _standard(el):
    ns = _ns(el)
    if 'digicine.com' in ns:
        return 'Interop'
    if 'smpte-ra.org' in ns:
        return 'SMPTE'
    return 'unknown'


# ---- MXF (KLV) ---------------------------------------------------------------------------------------

UL_PREFIX = b'\x06\x0e\x2b\x34'
PARTITION_PREFIX = bytes.fromhex('060e2b34020501010d010201')     # + 01 kind status 00
PRIMER_KEY = bytes.fromhex('060e2b34020501010d01020101050100')
LOCAL_SET_PREFIX = bytes.fromhex('060e2b34025301010d0101010101')  # + set type, 00
INDEX_KEY = bytes.fromhex('060e2b34025301010d01020101100100')
RIP_KEY = bytes.fromhex('060e2b34020501010d01020101110100')
FILL_KEY = bytes.fromhex('060e2b34010101020301021001000000')
ESSENCE_PREFIX = bytes.fromhex('060e2b34010201010d010301')        # + item type, count, element, number
ENCRYPTED_CONTAINER = bytes.fromhex('060e2b34040101070d01030102' + '0b0100')
SET_AUDIO_CHANNEL_LABEL, SET_SOUNDFIELD_GROUP_LABEL, SET_GROUP_OF_SOUNDFIELD_GROUPS = 0x6b, 0x6c, 0x6d
# MCA properties (SMPTE ST 377-4), dynamic local tags resolved through the Primer.
MCA_PROPS = {k: bytes.fromhex(v) for k, v in {
    'label_dictionary_id': '060e2b340101010e0103070101000000',
    'tag_symbol': '060e2b340101010e0103070102000000',
    'tag_name': '060e2b340101010e0103070103000000',
    'group_of_groups_link_id': '060e2b340101010e0103070104000000',
    'link_id': '060e2b340101010e0103070105000000',
    'soundfield_group_link_id': '060e2b340101010e0103070106000000',
    'channel_id': '060e2b340101010e0103040a00000000',
    'spoken_language': '060e2b340101010d0301010203150000',
}.items()}


def _ul_key(ul):
    """A UL without its version byte (byte 8), the way two ULs are compared."""
    return ul[:7] + ul[8:]


MCA_BY_UL = {_ul_key(v): k for k, v in MCA_PROPS.items()}


def read_ber(f):
    b = f.read(1)
    if not b:
        raise EOFError
    n = b[0]
    if n < 0x80:
        return n
    m = n & 0x7f
    d = f.read(m)
    if len(d) < m:
        raise EOFError
    return int.from_bytes(d, 'big')


def klvs(f, start=0, end=None):
    """(offset, key, length, value offset) of every KLV from start to end (EOF)."""
    pos = start
    while end is None or pos < end:
        f.seek(pos)
        key = f.read(16)
        if len(key) < 16:
            return
        try:
            n = read_ber(f)
        except EOFError:
            return
        v = f.tell()
        yield pos, key, n, v
        pos = v + n


def _find_header(f):
    """Offset of the header partition pack (a run-in of up to 64 KB is allowed)."""
    f.seek(0)
    head = f.read(65536 + 16)
    i = head.find(PARTITION_PREFIX)
    if i < 0:
        return None
    return i


def read_local_set(value, primer):
    """{tag or property name: bytes} of a local set's value."""
    props = {}
    i = 0
    while i + 4 <= len(value):
        tag, n = struct.unpack('>HH', value[i:i + 4])
        v = value[i + 4:i + 4 + n]
        i += 4 + n
        name = tag
        if tag >= 0x8000 and tag in primer:
            name = MCA_BY_UL.get(_ul_key(primer[tag]), tag)
        props[name] = v
    return props


def mxf_header(path):
    """The header metadata of an MXF file: {'sets': [(set type byte, key, props)], 'partition': {...},
    'essence_containers': [UL]}; None when it is not an MXF file."""
    with open(path, 'rb') as f:
        h = _find_header(f)
        if h is None:
            return None
        it = klvs(f, h)
        try:
            pos, key, n, v = next(it)
        except StopIteration:
            return None
        f.seek(v)
        pack = f.read(n)
        if len(pack) < 88:
            return None
        hbc = struct.unpack('>Q', pack[32:40])[0]
        count, size = struct.unpack('>II', pack[80:88])
        ecs = [pack[88 + k * size:88 + (k + 1) * size] for k in range(count)] if size == 16 else []
        part = {'kind': key[13], 'status': key[14], 'header_byte_count': hbc,
                'body_sid': struct.unpack('>I', pack[60:64])[0], 'op': pack[64:80]}
        primer, sets = {}, []
        end = v + n + hbc
        for pos, key, n, vv in klvs(f, v + n, end):
            if key == PRIMER_KEY:
                f.seek(vv)
                d = f.read(n)
                cnt, sz = struct.unpack('>II', d[:8])
                for k in range(cnt):
                    e = d[8 + k * sz:8 + (k + 1) * sz]
                    primer[struct.unpack('>H', e[:2])[0]] = e[2:18]
            elif key[:14] == LOCAL_SET_PREFIX:
                f.seek(vv)
                sets.append((key[14], key, read_local_set(f.read(n), primer)))
        return {'sets': sets, 'partition': part, 'essence_containers': ecs, 'primer': primer}


def _utf16(b):
    try:
        return b.decode('utf-16-be').rstrip('\x00')
    except UnicodeDecodeError:
        return None


def mca_labels(path):
    """The MCA labels of a sound MXF (ST 377-4): ([{'symbol', 'name', 'channel' (1-based or None),
    'group' (the soundfield group's symbol)}], [soundfield groups {'symbol', 'name', 'language'}])."""
    hd = mxf_header(path)
    if not hd:
        return [], []
    groups = {}
    for typ, key, p in hd['sets']:
        if typ == SET_SOUNDFIELD_GROUP_LABEL:
            g = {'symbol': _utf16(p.get('tag_symbol', b'')), 'name': _utf16(p.get('tag_name', b'')),
                 'language': (p.get('spoken_language') or b'').decode('ascii', 'replace').strip('\x00') or None}
            groups[p.get('link_id')] = g
    chans = []
    for typ, key, p in hd['sets']:
        if typ != SET_AUDIO_CHANNEL_LABEL:
            continue
        cid = p.get('channel_id')
        g = groups.get(p.get('soundfield_group_link_id'))
        chans.append({'symbol': _utf16(p.get('tag_symbol', b'')), 'name': _utf16(p.get('tag_name', b'')),
                      'channel': struct.unpack('>I', cid)[0] if cid and len(cid) == 4 else None,
                      'group': g['symbol'] if g else None,
                      'language': (p.get('spoken_language') or b'').decode('ascii', 'replace').strip('\x00') or None})
    return chans, list(groups.values())


def mxf_is_encrypted(path):
    hd = mxf_header(path)
    return bool(hd) and any(ec[:13] == ENCRYPTED_CONTAINER[:13] and ec[13:15] == ENCRYPTED_CONTAINER[13:15]
                            for ec in hd['essence_containers'])


def is_mxf(path):
    try:
        with open(path, 'rb') as f:
            return _find_header(f) is not None
    except OSError:
        return False


def mxf_timed_text(path):
    """The XML document of a timed text MXF (SMPTE ST 429-5: the ST 428-7 subtitle XML as an essence
    element), as bytes; None when there is none."""
    with open(path, 'rb') as f:
        for pos, key, n, v in klvs(f, _find_header(f) or 0):
            if key[:12] != ESSENCE_PREFIX or n < 16:
                continue
            f.seek(v)
            if not f.read(min(n, 512)).lstrip(b'\xef\xbb\xbf \t\r\n').startswith(b'<'):
                continue
            f.seek(v)
            data = f.read(n)
            if b'SubtitleReel' in data:
                return data
    return None


# ---- the package: ASSETMAP, VOLINDEX, PKL, CPL ---------------------------------------------------------

def _find_file(folder, names):
    try:
        listing = {n.lower(): n for n in os.listdir(folder)}
    except OSError:
        return None
    for n in names:
        if n.lower() in listing:
            return os.path.join(folder, listing[n.lower()])
    return None


class Package:
    """One DCP folder: its ASSETMAP (asset id -> file), PKLs (hashes, sizes, types) and CPLs."""

    def __init__(self, folder):
        self.folder = os.path.abspath(folder)
        self.problems = []
        self.notes = []
        am = _find_file(self.folder, ['ASSETMAP.xml', 'ASSETMAP'])
        if not am:
            raise DcpError(EXIT_USAGE, '%s: not a DCP folder (no ASSETMAP or ASSETMAP.xml)' % self.folder)
        self.assetmap = am
        root = _parse_xml(am)
        if _local(root.tag) != 'AssetMap':
            raise DcpError(EXIT_USAGE, '%s: not an asset map' % am)
        self.standard = _standard(root)
        self.volindex = _find_file(self.folder, ['VOLINDEX.xml', 'VOLINDEX'])
        self.issuer = _text(root, 'Issuer')
        self.creator = _text(root, 'Creator')
        self.assets = {}   # id -> {'path', 'pkl': bool, 'hash', 'size', 'type', 'name'}
        for a in _kids(_kid(root, 'AssetList'), 'Asset'):
            aid = _uuid(_text(a, 'Id'))
            chunk = _kid(_kid(a, 'ChunkList'), 'Chunk')
            p = _text(chunk, 'Path') if chunk is not None else None
            if not aid or not p:
                continue
            p = re.sub(r'^file://+', '', p).replace('\\', '/')
            self.assets[aid] = {'path': os.path.normpath(os.path.join(self.folder, p)), 'packing_list':
                                (_text(a, 'PackingList') or '').lower() == 'true', 'hash': None, 'size': None,
                                'type': None, 'name': p}
        self.pkls = []
        for aid, a in self.assets.items():
            if a['packing_list'] or a['path'].lower().endswith('.xml'):
                if not os.path.isfile(a['path']) or os.path.getsize(a['path']) > 64 << 20:
                    continue
                try:
                    r = ET.parse(a['path']).getroot()
                except (ET.ParseError, OSError):
                    continue
                if _local(r.tag) == 'PackingList':
                    self._read_pkl(aid, a['path'], r)
        if not self.pkls:
            self.problems.append('no packing list (PKL) found: the files cannot be checked')
        self.cpls = []
        for aid, a in self.assets.items():
            if not a['path'].lower().endswith('.xml') or not os.path.isfile(a['path']):
                continue
            if os.path.getsize(a['path']) > 64 << 20:
                continue
            try:
                r = ET.parse(a['path']).getroot()
            except (ET.ParseError, OSError):
                continue
            if _local(r.tag) == 'CompositionPlaylist':
                self.cpls.append(Cpl(a['path'], r, self))

    def _read_pkl(self, aid, path, root):
        pkl = {'id': _uuid(_text(root, 'Id')), 'path': path, 'annotation': _text(root, 'AnnotationText'),
               'issuer': _text(root, 'Issuer'), 'creator': _text(root, 'Creator'), 'assets': []}
        for a in _kids(_kid(root, 'AssetList'), 'Asset'):
            i = _uuid(_text(a, 'Id'))
            e = {'id': i, 'hash': _text(a, 'Hash'), 'size': _int(a, 'Size'), 'type': _text(a, 'Type'),
                 'name': _text(a, 'OriginalFileName') or _text(a, 'AnnotationText')}
            pkl['assets'].append(e)
            if i in self.assets:
                self.assets[i].update({'hash': e['hash'], 'size': e['size'], 'type': e['type']})
        self.pkls.append(pkl)

    def path_of(self, aid):
        a = self.assets.get(aid)
        return a['path'] if a else None


ASSET_KINDS = {'MainPicture': 'picture', 'MainStereoscopicPicture': 'stereo', 'MainSound': 'sound',
               'MainSubtitle': 'subtitle', 'MainClosedCaption': 'caption', 'ClosedCaption': 'caption',
               'MainMarkers': 'markers', 'CompositionMetadataAsset': 'metadata', 'AuxData': 'aux'}


class Asset:
    def __init__(self, el, kind):
        self.kind = kind
        self.tag = _local(el.tag)
        self.id = _uuid(_text(el, 'Id'))
        self.annotation = _text(el, 'AnnotationText')
        self.edit_rate = _rate(_text(el, 'EditRate'))
        self.intrinsic = _int(el, 'IntrinsicDuration')
        self.entry = _int(el, 'EntryPoint', 0) or 0
        d = _int(el, 'Duration')
        self.duration = d if d is not None else ((self.intrinsic - self.entry) if self.intrinsic is not None else None)
        self.key_id = _uuid(_text(el, 'KeyId')) or None
        self.hash = _text(el, 'Hash')
        self.frame_rate = _rate(_text(el, 'FrameRate'))
        self.aspect = _text(el, 'ScreenAspectRatio')
        self.language = _text(el, 'Language')
        self.path = None        # resolved file
        self.package = None     # the Package it was found in

    def seconds(self):
        if self.duration is None or not self.edit_rate:
            return None
        return float(self.duration / self.edit_rate)


class Reel:
    def __init__(self, el, n):
        self.n = n
        self.id = _uuid(_text(el, 'Id'))
        self.assets = {}
        self.extra = []
        for a in list(_kid(el, 'AssetList') if _kid(el, 'AssetList') is not None else []):
            kind = ASSET_KINDS.get(_local(a.tag))
            if kind is None:
                self.extra.append(_local(a.tag))
                continue
            if kind == 'metadata':
                continue
            if kind == 'caption':
                self.assets.setdefault('captions', []).append(Asset(a, kind))
            else:
                self.assets[kind] = Asset(a, kind)

    def all_assets(self):
        out = []
        for k, v in self.assets.items():
            out += v if isinstance(v, list) else [v]
        return out

    def get(self, kind):
        return self.assets.get(kind)

    def frames(self):
        p = self.assets.get('picture') or self.assets.get('stereo')
        return p.duration if p else None


class Cpl:
    def __init__(self, path, root, package):
        self.path = path
        self.package = package
        self.standard = _standard(root)
        self.id = _uuid(_text(root, 'Id'))
        self.title = _text(root, 'ContentTitleText') or ''
        self.annotation = _text(root, 'AnnotationText')
        self.kind = _text(root, 'ContentKind') or ''
        self.issuer = _text(root, 'Issuer')
        self.creator = _text(root, 'Creator')
        self.issue_date = _text(root, 'IssueDate')
        self.reels = [Reel(r, k + 1) for k, r in enumerate(_kids(_kid(root, 'ReelList'), 'Reel'))]
        self.meta = {}
        self.mca_xml = []
        for el in root.iter():
            if _local(el.tag) == 'CompositionMetadataAsset':
                self._read_meta(el)
                break
        self.isdcf = parse_isdcf_name(self.title)
        rl = _kid(root, 'RatingList')
        self.meta['ratings'] = [{'agency': _text(r, 'Agency'), 'label': _text(r, 'Label')} for r in _kids(rl, 'Rating')
                                if _text(r, 'Label')] if rl is not None else []

    def _read_meta(self, el):
        m = self.meta
        m['full_title'] = _text(el, 'FullContentTitleText')
        m['main_sound_configuration'] = _text(el, 'MainSoundConfiguration')
        m['main_sound_sample_rate'] = _text(el, 'MainSoundSampleRate')
        for k, n in (('stored_area', 'MainPictureStoredArea'), ('active_area', 'MainPictureActiveArea')):
            a = _kid(el, n)
            if a is not None and _int(a, 'Width') and _int(a, 'Height'):
                m[k] = (_int(a, 'Width'), _int(a, 'Height'))
        m['subtitle_languages'] = (_text(el, 'MainSubtitleLanguageList') or '').split() or None
        m['release_territory'] = _text(el, 'ReleaseTerritory')
        m['distributor'] = _text(el, 'Distributor')
        m['facility'] = _text(el, 'Facility')
        m['version_number'] = _text(el, 'VersionNumber')
        mca = _kid(el, 'MCASubDescriptors')
        if mca is not None:
            for d in list(mca):
                kind = _local(d.tag)
                self.mca_xml.append({'kind': kind, 'symbol': _text(d, 'MCATagSymbol'), 'name': _text(d, 'MCATagName'),
                                     'channel': _int(d, 'MCAChannelID'), 'language': _text(d, 'RFC5646SpokenLanguage')})

    def all_assets(self):
        return [a for r in self.reels for a in r.all_assets()]

    def encrypted(self):
        return [a for a in self.all_assets() if a.key_id]

    def edit_rate(self):
        for r in self.reels:
            p = r.get('picture') or r.get('stereo')
            if p and p.edit_rate:
                return p.edit_rate
        return None

    def frames(self):
        return sum(r.frames() or 0 for r in self.reels)


# ---- ISDCF names ---------------------------------------------------------------------------------------

ISDCF_LANG_SPECIAL = {'XX': None, 'QBP': ('por', 'pt-BR'), 'LAS': ('spa', 'es-419'), 'VN': ('nld', 'nl-BE'),
                      'VL': ('nld', 'nl-BE'), 'GR': ('ell', None), 'CMN': ('zho', None), 'YUE': ('zho', 'zh-yue'),
                      'QFC': ('fra', 'fr-CA'), 'ZHS': ('zho', 'zh-Hans'), 'ZHT': ('zho', 'zh-Hant')}


ISDCF_CONTENT_RX = re.compile(r'(FTR|TLR|TSR|PRO|TST|RTG-F|RTG-T|SHR|ADV|XSN|PSA|POL|CLP|PRM|STR|EPS|HLT|EVT)(-\S+)?')
ISDCF_AUDIO_RX = re.compile(r'(10|20|51|61|71|MOS|ATMOS|IAB|DTS-X|AURO|DBOX)(-\S+)?')
ISDCF_LANG_RX = re.compile(r'[A-Za-z]{2,3}(-[A-Za-z]{2,3})*(-(CCAP|OCAP|ccap|ocap))*')
ISDCF_TERRITORY_RX = re.compile(r'(INT|[A-Z]{2})(?:-([A-Za-z0-9+.]+))?(?:-([A-Za-z0-9+.]+))?')
ISDCF_FIXED = ('2K', '4K', 'OV', 'VF', 'IOP', 'SMPTE', 'SMPTE-3D', 'IOP-3D', 'MOS')


def parse_isdcf_name(title):
    """The fields of an ISDCF Digital Cinema Naming Convention title
    ('Title_FTR-1_F_EN-el_GR-15_51-HI-VI_2K_DI_20261007_FAC_IOP_OV'), as far as they are there, read in their order:
    content type, aspect, **language** (audio, then subtitles, then CCAP/OCAP; a **lower-case** subtitle code means the
    subtitles are **burned into the picture** (open subtitles), so no subtitle track is to be proposed; a field of the
    audio language alone, 'EN', right after the aspect), **territory-rating** (GR-15, UK-12A, US-PG13, INT), audio
    type (51-HI-VI), resolution, studio, date, facility, standard, OV/VF. The case of the name is kept in
    'language_field'; the codes are given in upper case."""
    out = {}
    parts = (title or '').split('_')
    if len(parts) < 4:
        return out
    out['name'] = parts[0]
    aspect_at = lang_at = terr_at = res_at = date_at = None
    for i, p in enumerate(parts[1:], 1):
        u = p.upper()
        if 'content_type' not in out and ISDCF_CONTENT_RX.fullmatch(u):
            out['content_type'] = u
        elif 'aspect' not in out and re.fullmatch(r'(F|S|C)(-\d+)?', u):
            out['aspect'] = {'F': 'flat', 'S': 'scope', 'C': 'full'}[u[0]]
            aspect_at = i
        elif lang_at is None and u not in ISDCF_FIXED and not ISDCF_AUDIO_RX.fullmatch(u) and ISDCF_LANG_RX.fullmatch(p) \
                and ('-' in p or (aspect_at is not None and i == aspect_at + 1)):
            codes = p.split('-')
            caps = [c.upper() for c in codes[1:] if c.upper() in ('CCAP', 'OCAP')]
            subs = [c for c in codes[1:] if c.upper() not in ('CCAP', 'OCAP')]
            out['language_field'] = p
            out['audio_language'] = codes[0].upper()
            sub = subs[0] if subs else None
            out['subtitle_language'] = sub.upper() if sub and sub.upper() != 'XX' else None
            out['subtitles_burned_in'] = bool(sub and sub.islower() and sub.upper() != 'XX')
            out['ccap'] = 'CCAP' in caps
            out['ocap'] = 'OCAP' in caps
            lang_at = i
        elif lang_at is not None and terr_at is None and i == lang_at + 1 and ISDCF_TERRITORY_RX.fullmatch(p) \
                and not ISDCF_AUDIO_RX.fullmatch(u) and u not in ISDCF_FIXED:
            m = ISDCF_TERRITORY_RX.fullmatch(p)
            out['territory'] = m.group(1)
            out['rating'] = m.group(2)
            if m.group(3):
                out['rating_extra'] = m.group(3)
            terr_at = i
        elif 'audio_type' not in out and ISDCF_AUDIO_RX.fullmatch(u):
            out['audio_type'] = u
            out['hi'] = '-HI' in '-' + u
            out['vi'] = bool(re.search(r'-VI(N)?(?![A-Z])', u))
        elif 'resolution' not in out and u in ('2K', '4K'):
            out['resolution'] = u
            res_at = i
        elif 'date' not in out and re.fullmatch(r'\d{8}', u):
            out['date'] = u
            date_at = i
        elif 'standard' not in out and u in ('IOP', 'SMPTE', 'SMPTE-3D', 'IOP-3D'):
            out['standard'] = u
        elif u in ('OV', 'VF'):
            out['package'] = u
        elif res_at is not None and i == res_at + 1 and 'studio' not in out:
            out['studio'] = p
        elif date_at is not None and i == date_at + 1 and 'facility' not in out:
            out['facility'] = p
    return out


def film_facts(cpl):
    """The film-level facts of a CPL, the CPL's own metadata winning over its ISDCF name: content kind, rating
    (RatingList, else the name's territory-rating), release territory, distributor, burned-in subtitles."""
    n = cpl.isdcf
    m = cpl.meta
    ratings = m.get('ratings') or []
    if ratings:
        rating = {'label': ratings[0]['label'], 'agency': ratings[0]['agency'], 'how': "the CPL's RatingList"}
    elif n.get('rating') or n.get('territory'):
        rating = {'label': n.get('rating'), 'agency': None, 'territory': n.get('territory'),
                  'how': "the ISDCF name's territory-rating (%s)" % '-'.join(x for x in (n.get('territory'), n.get('rating')) if x)}
    else:
        rating = None
    territory = m.get('release_territory') or n.get('territory')
    burned = None
    if n.get('subtitles_burned_in'):
        burned = {'language': n['subtitle_language'], 'how': "the ISDCF name's lower-case subtitle code (%s): burned into "
                                                          'the picture' % n['language_field']}
    return {'content_kind': cpl.kind or n.get('content_type'), 'rating': rating,
            'release_territory': territory,
            'territory_how': 'the CPL' if m.get('release_territory') else ('the ISDCF name' if territory else None),
            'distributor': m.get('distributor') or n.get('studio'),
            'distributor_how': 'the CPL' if m.get('distributor') else ('the ISDCF name (studio)' if n.get('studio') else None),
            'facility': m.get('facility') or n.get('facility'), 'burned_in_subtitles': burned,
            'full_title': m.get('full_title'), 'version_number': m.get('version_number')}


def language_of(text, rules, isdcf=False):
    """(ISO 639-2/T, BCP 47 variant or None) of a language code, ISDCF code or language name."""
    if not text:
        return None, None
    t = text.strip()
    if isdcf and t.upper() in ISDCF_LANG_SPECIAL:
        v = ISDCF_LANG_SPECIAL[t.upper()]
        return (v[0], v[1]) if v else (None, None)
    lang, _ = rules.language(t)
    if lang and (len(t.split('-')[0]) in (2, 3)):
        return lang, (t if '-' in t else None)
    named, _ = rules.title_language_hits(t)
    if named:
        return named[0][0], None
    return None, None


# ---- channels -----------------------------------------------------------------------------------------

# The ISDCF channel map (ISDCF Doc 4, SMPTE ST 428-12): position -> label.
ISDCF16 = ['L', 'R', 'C', 'LFE', 'Ls', 'Rs', 'HI', 'VI-N', 'Lc', 'Rc', 'Lrs', 'Rrs', 'MD', 'Sync', 'SLVS', '-']
POSITION = {'L': 1, 'R': 2, 'C': 3, 'LFE': 4, 'Ls': 5, 'Rs': 6, 'Lss': 5, 'Rss': 6, 'HI': 7, 'VI-N': 8, 'Lc': 9,
            'Rc': 10, 'Lrs': 11, 'Rrs': 12, 'MD': 13, 'Sync': 14, 'SLVS': 15}
LABEL_ALIASES = {'L': 'L', 'R': 'R', 'C': 'C', 'LFE': 'LFE', 'LS': 'Ls', 'RS': 'Rs', 'LSS': 'Lss', 'RSS': 'Rss',
                 'LRS': 'Lrs', 'RRS': 'Rrs', 'BSL': 'Lrs', 'BSR': 'Rrs', 'LC': 'Lc', 'RC': 'Rc', 'CS': 'Cs',
                 'HI': 'HI', 'VIN': 'VI-N', 'VI-N': 'VI-N', 'VI': 'VI-N', 'MD': 'MD', 'DBOX': 'MD', 'DBOX2': 'MD',
                 'FSKSYNC': 'Sync', 'SYNC': 'Sync', 'SLVS': 'SLVS', 'SLV': 'SLVS', '-': '-', 'M1': 'M1', 'M2': 'M2',
                 'LT': 'Lt', 'RT': 'Rt'}
LABEL_WHAT = {'HI': 'hard of hearing (a dialogue-heavy mix)', 'VI-N': "the describer's narration alone (VI-N)",
              'MD': 'motion data (D-BOX), not sound', 'Sync': 'a sync signal, not sound',
              'SLVS': 'sign language video, not sound'}


def norm_label(text):
    t = (text or '').strip()
    if t.lower().startswith('ch') and len(t) > 2 and t[2:3].isupper():
        t = t[2:]
    return LABEL_ALIASES.get(t.upper(), t or '-')


def channel_labels(cpl, sound_asset, channels, rules=None):
    """The label of every channel of a reel's sound: (labels, how, groups) where how is 'mca' (the MXF's
    MCA labels), 'cpl' (the CPL's MCASubDescriptors or MainSoundConfiguration) or 'isdcf' (the ISDCF positions
    for the channel count, Interop)."""
    groups = []
    if sound_asset is not None and sound_asset.path and is_mxf(sound_asset.path):
        chans, groups = mca_labels(sound_asset.path)
        if chans:
            if all(c['channel'] for c in chans):
                chans = sorted(chans, key=lambda c: c['channel'])
                labels = ['-'] * max(channels, max(c['channel'] for c in chans))
                for c in chans:
                    labels[c['channel'] - 1] = norm_label(c['symbol'] or c['name'])
            else:
                labels = [norm_label(c['symbol'] or c['name']) for c in chans]
            return (labels + ['-'] * channels)[:channels], 'mca', groups
    xml = [d for d in cpl.mca_xml if d['kind'] == 'AudioChannelLabelSubDescriptor' and d['channel']]
    if xml:
        labels = ['-'] * channels
        for d in xml:
            if 1 <= d['channel'] <= channels:
                labels[d['channel'] - 1] = norm_label(d['symbol'] or d['name'])
        return labels, 'cpl', [{'symbol': d['symbol'], 'name': d['name'], 'language': d['language']}
                               for d in cpl.mca_xml if d['kind'] == 'SoundfieldGroupLabelSubDescriptor']
    msc = cpl.meta.get('main_sound_configuration')
    if msc and '/' in msc:
        labels = [norm_label(x) for x in msc.split('/', 1)[1].split(',')]
        return (labels + ['-'] * channels)[:channels], 'cpl', [{'symbol': msc.split('/')[0], 'name': None,
                                                                 'language': None}]
    return (ISDCF16 + ['-'] * channels)[:channels], 'isdcf', []


def channel_map(labels):
    """Where each source channel goes in the copy (ISDCF positions): (out_count, [(out 1-based, src 1-based)],
    out_labels, notes). Unused source channels ('-') keep their place when it is free."""
    n = len(labels)
    notes = []
    places = {}
    used = set()
    for i, lab in enumerate(labels):
        pos = POSITION.get(lab)
        if pos and pos not in used:
            places[i + 1] = pos
            used.add(pos)
    if len(places) and all(places.get(i + 1) == i + 1 for i in range(n) if labels[i] in POSITION):
        # Already in ISDCF positions (or a plain prefix of them): nothing moves.
        return n, [(i + 1, i + 1) for i in range(n)], list(labels), notes
    rest = [i + 1 for i in range(n) if i + 1 not in places]
    for src in rest:
        lab = labels[src - 1]
        if lab == '-':
            continue
        free = next(p for p in range(9, 65) if p not in used)
        places[src] = free
        used.add(free)
        notes.append('channel %d (%s) has no ISDCF position: placed on %d' % (src, lab, free))
    out_n = max(places.values()) if places else n
    out_labels = ['-'] * out_n
    for src, pos in places.items():
        out_labels[pos - 1] = labels[src - 1]
    pairs = sorted((pos, src) for src, pos in places.items())
    notes.append('channels moved to the ISDCF positions: ' + ', '.join(
        '%s %d->%d' % (labels[s - 1], s, p) for p, s in pairs if p != s))
    return out_n, pairs, out_labels, notes


def labels_title(labels):
    """The copy's sound track title: the recogniser reads the cinema channels from it (rules 1.5,
    cinema_layout.title_prefix)."""
    return 'DCP channels ' + ','.join(labels)


def layout_name(labels):
    if labels == ['L', 'R', 'C', 'LFE', 'Ls', 'Rs']:
        return '5.1'
    if labels == ['L', 'R']:
        return 'stereo'
    if labels == ['C']:
        return 'mono'
    return '%dc' % len(labels)


# ---- colour: X'Y'Z' (gamma 2.6, 48 cd/m2 white with 52.37 headroom) to Rec.709 ----------------------------

WHITES = {'d65': (0.3127, 0.3290), 'dci': (0.314, 0.351)}
REC709 = ((0.640, 0.330), (0.300, 0.600), (0.150, 0.060))
DCI_COEFFICIENT = 48.0 / 52.37
BRADFORD = ((0.8951, 0.2664, -0.1614), (-0.7502, 1.7135, 0.0367), (0.0389, -0.0685, 1.0296))
# Creators that turn a Rec.709 master into X'Y'Z' keeping its D65 white (no adaptation): --white auto.
D65_CREATORS = ('dcp-o-matic', 'dcpomatic', 'opendcp', 'davinci resolve', 'wraptor', 'adobe media encoder',
                'premiere', 'final cut', 'compressor')


def _mul(a, b):
    return tuple(tuple(sum(a[i][k] * b[k][j] for k in range(3)) for j in range(3)) for i in range(3))


def _mulv(a, v):
    return tuple(sum(a[i][k] * v[k] for k in range(3)) for i in range(3))


def _inv(m):
    (a, b, c), (d, e, f), (g, h, i) = m
    det = a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g)
    return ((e * i - f * h) / det, (c * h - b * i) / det, (b * f - c * e) / det), \
           ((f * g - d * i) / det, (a * i - c * g) / det, (c * d - a * f) / det), \
           ((d * h - e * g) / det, (b * g - a * h) / det, (a * e - b * d) / det)


def _xyz(xy):
    x, y = xy
    return (x / y, 1.0, (1 - x - y) / y)


def rgb_to_xyz_matrix(primaries=REC709, white=WHITES['d65']):
    cols = [_xyz(p) for p in primaries]
    m = tuple(tuple(cols[j][i] for j in range(3)) for i in range(3))
    s = _mulv(_inv(m), _xyz(white))
    return tuple(tuple(m[i][j] * s[j] for j in range(3)) for i in range(3))


def bradford(src, dst):
    """The Bradford chromatic adaptation from white src to white dst (xy)."""
    ms, md = _mulv(BRADFORD, _xyz(src)), _mulv(BRADFORD, _xyz(dst))
    d = ((md[0] / ms[0], 0, 0), (0, md[1] / ms[1], 0), (0, 0, md[2] / ms[2]))
    return _mul(_mul(_inv(BRADFORD), d), BRADFORD)


def xyz_to_rec709_matrix(white='d65'):
    """X Y Z (linear, white Y = 1) of a DCP whose white is `white` -> linear Rec.709 R G B (D65): the
    Rec.709 matrix, after a Bradford adaptation to D65 when the DCP's white is DCI's."""
    m = _inv(rgb_to_xyz_matrix())
    if white != 'd65':
        m = _mul(m, bradford(WHITES[white], WHITES['d65']))
    return m


def bt709_oetf(l):
    """Linear light 0..1 -> Rec.709 code value 0..1 (the inverse of DCP-o-matic's Rec.709 input curve)."""
    l = min(max(l, 0.0), 1.0)
    return 4.5 * l if l < 0.018 else 1.099 * l ** 0.45 - 0.099


def bt709_inverse_oetf(v):
    v = min(max(v, 0.0), 1.0)
    return v / 4.5 if v < 0.081 else ((v + 0.099) / 1.099) ** (1 / 0.45)


def xyz_code_to_rec709(cv, white='d65'):
    """One X'Y'Z' 12-bit code triple -> Rec.709 R'G'B' 0..1 (the analytic transform of the conversion)."""
    lin = [(c / 4095.0) ** 2.6 / DCI_COEFFICIENT for c in cv]
    rgb = _mulv(xyz_to_rec709_matrix(white), lin)
    return tuple(bt709_oetf(c) for c in rgb)


def rec709_to_xyz_code(rgb, white='d65'):
    """Rec.709 R'G'B' 0..1 -> X'Y'Z' 12-bit codes, as DCP-o-matic makes a DCP of a Rec.709 master (its
    'Rec. 709' conversion: the Rec.709 curve undone, the Rec.709 matrix, no adaptation, x 48/52.37, gamma
    1/2.6); white='dci' makes a master whose white is DCI's (adapted from D65 by Bradford)."""
    lin = [bt709_inverse_oetf(c) for c in rgb]
    xyz = _mulv(rgb_to_xyz_matrix(), lin)
    if white != 'd65':
        xyz = _mulv(bradford(WHITES['d65'], WHITES[white]), xyz)
    return tuple(int(round(4095 * max(0.0, min(1.0, c * DCI_COEFFICIENT)) ** (1 / 2.6))) for c in xyz)


def colour_chain(white='d65', lut=None):
    """The ffmpeg filters that turn decoded X'Y'Z' (as rgb48le, 12 bits in the top of 16) into Rec.709
    R'G'B' (rgb48le): exact per-channel tables (lutrgb) and the matrix (colorchannelmixer), or a 3D LUT."""
    if lut:
        return "lut3d=file='%s':interp=tetrahedral" % ff_path(lut)
    m = xyz_to_rec709_matrix(white)
    a = 0.5                                  # linear light at half scale: Z of a D65 white is 1.089 x Y
    b = min(1.0, 1.95 / max(abs(x) for r in m for x in r))  # colorchannelmixer takes -2..2
    k = 65535 * a * b
    lin = "%.9g*pow(val/65520,2.6)" % (65535 * a / DCI_COEFFICIENT)
    names = ('rr', 'rg', 'rb', 'gr', 'gg', 'gb', 'br', 'bg', 'bb')
    mix = ':'.join('%s=%.9f' % (names[3 * i + j], m[i][j] * b) for i in range(3) for j in range(3))
    oetf = "65535*if(lt(val/%.9g,0.018),4.5*val/%.9g,1.099*pow(min(val/%.9g,1),0.45)-0.099)" % (k, k, k)
    return "lutrgb=r='{0}':g='{0}':b='{0}',colorchannelmixer={1},lutrgb=r='{2}':g='{2}':b='{2}'".format(lin, mix, oetf)


def write_cube(path, white='d65', size=65):
    """The analytic transform as a .cube 3D LUT (input X'Y'Z' 0..1 as R G B, output Rec.709 R'G'B')."""
    with open(path, 'w', encoding='ascii', newline='\n') as f:
        f.write('TITLE "Inclusia DCP X\'Y\'Z\' to Rec.709 (white %s)"\nLUT_3D_SIZE %d\n' % (white, size))
        for bz in range(size):
            for gy in range(size):
                for rx in range(size):
                    cv = [4095.0 * v / (size - 1) for v in (rx, gy, bz)]
                    f.write('%.6f %.6f %.6f\n' % xyz_code_to_rec709(cv, white))


def choose_white(cpl, given='auto'):
    """('d65' | 'dci', why)."""
    if given in ('d65', 'dci'):
        return given, 'given (--white %s)' % given
    who = ', '.join(dict.fromkeys(x.strip() for x in (cpl.creator, cpl.package.creator, cpl.issuer, cpl.package.issuer)
                                  if x and x.strip()))
    low = who.lower()
    for c in D65_CREATORS:
        if c in low:
            return 'd65', ("made with %s, which keeps a Rec.709 master's D65 white: no adaptation "
                           "(--white dci adapts from the DCI white)" % who.strip())
    return 'dci', ('a mastered DCP (creator %s): its white is taken as the DCI white and adapted to D65 '
                   '(--white d65 for a DCP made from a Rec.709 master)' % (who.strip() or 'not given'))


# ---- ffmpeg helpers -----------------------------------------------------------------------------------

def ff_path(p):
    """A path inside an ffmpeg filter option (forward slashes, ':' and quotes escaped)."""
    return os.path.abspath(p).replace('\\', '/').replace(':', r'\:').replace("'", r"\'")


def ffprobe_json(ffprobe, path, extra=()):
    try:
        out = subprocess.run([ffprobe, '-v', 'error', '-show_streams', '-show_format', '-of', 'json'] + list(extra)
                             + [path], capture_output=True, timeout=300)
    except (OSError, subprocess.TimeoutExpired) as e:
        return {'error': str(e)}
    if out.returncode:
        return {'error': out.stderr.decode('utf-8', 'replace').strip()[-400:]}
    try:
        return json.loads(out.stdout.decode('utf-8', 'replace'))
    except ValueError:
        return {'error': 'ffprobe gave no JSON'}


def first_stream(info, kind):
    for st in info.get('streams', []):
        if st.get('codec_type') == kind:
            return st
    return None


# Video encoders, best first: (name, codec, pixel format, profile arguments).
HEVC_ENCODERS = [
    ('hevc_qsv', 'hevc', 'p010le', ['-profile:v', 'main10', '-preset', 'slower']),
    ('hevc_nvenc', 'hevc', 'p010le', ['-profile:v', 'main10', '-preset', 'p6', '-tune', 'hq', '-rc', 'vbr']),
    ('hevc_amf', 'hevc', 'p010le', ['-profile:v', 'main10', '-quality', 'quality', '-rc', 'vbr_peak']),
    ('libx265', 'hevc', 'yuv420p10le', ['-profile:v', 'main10']),
]
H264_ENCODERS = [
    ('h264_qsv', 'h264', 'nv12', ['-profile:v', 'high', '-preset', 'slower']),
    ('h264_nvenc', 'h264', 'yuv420p', ['-profile:v', 'high', '-preset', 'p6', '-tune', 'hq', '-rc', 'vbr']),
    ('h264_amf', 'h264', 'yuv420p', ['-profile:v', 'high', '-quality', 'quality', '-rc', 'vbr_peak']),
    ('libx264', 'h264', 'yuv420p', ['-profile:v', 'high']),
]
_probed = {}


def encoder_works(ffmpeg, enc):
    name, codec, pix, prof = enc
    if name in _probed:
        return _probed[name]
    cmd = [ffmpeg, '-hide_banner', '-nostdin', '-v', 'error', '-f', 'lavfi', '-i', 'color=gray:s=640x360:r=24:d=0.5',
           '-pix_fmt', pix, '-c:v', name] + prof + ['-b:v', '8M', '-f', 'null', '-']
    try:
        r = subprocess.run(cmd, capture_output=True, timeout=60)
        ok = r.returncode == 0 and not re.search(rb'(?i)error|not supported|no capable', r.stderr)
    except (OSError, subprocess.TimeoutExpired):
        ok = False
    _probed[name] = ok
    return ok


def choose_encoder(ffmpeg, codec='auto', name=None):
    """(encoder tuple, why) or raise."""
    pool = {'auto': HEVC_ENCODERS + H264_ENCODERS, 'hevc': HEVC_ENCODERS, 'h264': H264_ENCODERS}[codec]
    if name:
        for e in HEVC_ENCODERS + H264_ENCODERS:
            if e[0] == name:
                if not encoder_works(ffmpeg, e):
                    raise DcpError(EXIT_USAGE, 'the encoder %s does not work on this computer (%s)' % (
                        name, 'Main10 / High profile, %s' % e[2]))
                return e, 'given (--encoder %s)' % name
        raise DcpError(EXIT_USAGE, '--encoder %s: not one of %s' % (name, ', '.join(e[0] for e in HEVC_ENCODERS + H264_ENCODERS)))
    tried = []
    for e in pool:
        if encoder_works(ffmpeg, e):
            why = ('the first that works here of %s' % ', '.join(x[0] for x in pool[:pool.index(e) + 1]))
            if tried:
                why += ' (%s: not available or not 10-bit here)' % ', '.join(tried)
            return e, why
        tried.append(e[0])
    raise DcpError(EXIT_USAGE, 'no video encoder works (tried %s): an ffmpeg with libx265 or libx264 is needed'
                   % ', '.join(tried))


def encoder_args(enc, bitrate, maxrate, preset):
    name, codec, pix, prof = enc
    args = ['-c:v', name] + prof + ['-pix_fmt', pix, '-b:v', '%gM' % bitrate, '-maxrate', '%gM' % maxrate,
                                    '-bufsize', '%gM' % (2 * maxrate)]
    if name == 'libx265':
        args += ['-preset', preset, '-x265-params', 'log-level=error:hrd=1']
    elif name == 'libx264':
        args += ['-preset', preset]
    args += ['-color_primaries', 'bt709', '-color_trc', 'bt709', '-colorspace', 'bt709', '-color_range', 'tv']
    return args


# ---- progress ----------------------------------------------------------------------------------------

def fmt_duration(s):
    if s is None:
        return '?'
    s = int(round(s))
    if s >= 3600:
        return '%d h %02d min' % (s // 3600, (s % 3600) // 60)
    if s >= 60:
        return '%d min %02d s' % (s // 60, s % 60)
    return '%d s' % s


def fmt_tc(seconds):
    s = max(0.0, seconds)
    return '%d:%02d:%06.3f' % (int(s // 3600), int(s % 3600 // 60), s % 60)


class Progress:
    """Progress and time estimates: text on stderr, or JSON lines on stdout (the Show Player's)."""

    def __init__(self, mode='text', every=2.0):
        self.mode = mode
        self.every = every
        self.last = 0.0
        self.stage = None

    def event(self, kind, **kw):
        if self.mode == 'json':
            d = {'event': kind}
            d.update(kw)
            print(json.dumps(d, ensure_ascii=False), flush=True)

    def say(self, text):
        if self.mode == 'json':
            self.event('message', text=text)
        else:
            print(text, file=sys.stderr, flush=True)

    def start(self, stage, total, unit, what=''):
        self.stage, self.total, self.unit, self.what = stage, total, unit, what
        self.t0, self.last, self.base = time.time(), 0.0, None
        self.event('stage', stage=stage, total=total, unit=unit, what=what)

    def update(self, done, extra='', force=False):
        now = time.time()
        if not force and now - self.last < self.every:
            return
        self.last = now
        if self.base is None:
            self.base = (done, now)
        el = now - self.base[1]
        rate = (done - self.base[0]) / el if el > 0.5 and done > self.base[0] else None
        eta = (self.total - done) / rate if rate else None
        pct = 100.0 * done / self.total if self.total else 100.0
        if self.mode == 'json':
            self.event('progress', stage=self.stage, done=done, total=self.total, unit=self.unit,
                       percent=round(pct, 2), rate=round(rate, 3) if rate else None,
                       eta_s=round(eta) if eta is not None else None, what=extra)
        else:
            r = ''
            if rate:
                r = (', %.1f fps' % rate) if self.unit == 'frames' else (', %.0f MB/s' % (rate / 1e6))
            if self.unit == 'frames':
                r = (', %.1f fps' % rate) if rate else ''
                done_s = '%d/%d frames' % (done, self.total)
            elif self.unit == 'seconds':
                r = (', %.0fx real time' % rate) if rate else ''
                done_s = '%s of %s' % (fmt_duration(done), fmt_duration(self.total))
            else:
                done_s = '%.0f/%.0f MB' % (done / 1e6, self.total / 1e6)
            print('  %s: %5.1f %% (%s%s%s), about %s left' % (self.stage, pct, done_s, r, (', ' + extra) if extra else '',
                                                            fmt_duration(eta)), file=sys.stderr, flush=True)


# ---- opening a DCP: the CPL, its assets, OV folders, encryption ------------------------------------------

def find_ov_folders(dcp_folder, given):
    """Folders that may hold a VF's original version: the given ones, then the DCP's siblings."""
    out = [os.path.abspath(g) for g in given]
    parent = os.path.dirname(os.path.abspath(dcp_folder))
    try:
        for n in sorted(os.listdir(parent)):
            p = os.path.join(parent, n)
            if os.path.isdir(p) and os.path.abspath(p) != os.path.abspath(dcp_folder) and p not in out \
                    and _find_file(p, ['ASSETMAP.xml', 'ASSETMAP']):
                out.append(p)
    except OSError:
        pass
    return out


def choose_cpl(pkg, want=None):
    if not pkg.cpls:
        raise DcpError(EXIT_USAGE, '%s: no composition playlist (CPL) in this DCP' % pkg.folder)
    if want:
        w = want.lower()
        hits = [c for c in pkg.cpls if _uuid(w) == c.id or w in c.title.lower()]
        if len(hits) != 1:
            raise DcpError(EXIT_USAGE, '--cpl %s: %s; the CPLs: %s' % (
                want, 'no such CPL' if not hits else 'more than one CPL matches',
                '; '.join('%s (%s)' % (c.title, c.id) for c in pkg.cpls)))
        return hits[0]
    if len(pkg.cpls) == 1:
        return pkg.cpls[0]
    raise DcpError(EXIT_USAGE, 'this DCP has %d CPLs; choose one with --cpl ID or a part of its title: %s' % (
        len(pkg.cpls), '; '.join('%s (%s, %s)' % (c.title, c.kind, c.id) for c in pkg.cpls)))


def resolve(cpl, ov_folders):
    """Give every asset of the CPL its file (this package, else an OV folder); returns the missing assets."""
    missing = []
    ovs = None
    for a in cpl.all_assets():
        p = cpl.package.path_of(a.id)
        if p and os.path.exists(p):
            a.path, a.package = p, cpl.package
            continue
        if ovs is None:
            ovs = []
            for f in ov_folders:
                try:
                    ovs.append(Package(f))
                except DcpError:
                    pass
        for ov in ovs:
            p = ov.path_of(a.id)
            if p and os.path.exists(p):
                a.path, a.package = p, ov
                break
        else:
            missing.append(a)
    return missing


def missing_message(cpl, missing, ov_folders):
    here = [a for a in missing if cpl.package.path_of(a.id)]
    elsewhere = [a for a in missing if not cpl.package.path_of(a.id)]
    lines = []
    if elsewhere:
        guess = re.sub(r'_VF(?=$|_)', '_OV', cpl.title) if '_VF' in cpl.title else None
        lines.append(
            'This DCP is a version file (VF): %d of its assets (%s) are in its original version (OV), which is not '
            'here. Copy the OV folder%s next to this folder (the tool looks there), or give it with --ov <folder>.%s'
            % (len(elsewhere), ', '.join(sorted(set(a.kind for a in elsewhere))),
               (' (probably named like %s)' % guess) if guess else '',
               (' Looked in: %s.' % '; '.join(ov_folders)) if ov_folders else ''))
    if here:
        lines.append('%d file(s) named in the ASSETMAP are not there: %s' % (
            len(here), ', '.join(os.path.basename(cpl.package.path_of(a.id)) for a in here)))
    return ' '.join(lines)


def open_dcp(folder, cpl_id=None, ov=(), need_files=True):
    pkg = Package(folder)
    cpl = choose_cpl(pkg, cpl_id)
    enc = cpl.encrypted()
    if enc:
        raise DcpError(EXIT_ENCRYPTED, ENCRYPTED_MESSAGE % ('its CPL gives a KeyId for %d asset(s) (%s)' % (
            len(enc), ', '.join(sorted(set(a.kind for a in enc))))))
    ovs = find_ov_folders(folder, ov)
    missing = resolve(cpl, ovs)
    if missing and need_files:
        code = EXIT_NO_OV if any(not pkg.path_of(a.id) for a in missing) else EXIT_PROBLEMS
        raise DcpError(code, missing_message(cpl, missing, ovs))
    for a in cpl.all_assets():
        if a.path and a.kind in ('picture', 'sound', 'stereo') and mxf_is_encrypted(a.path):
            raise DcpError(EXIT_ENCRYPTED, ENCRYPTED_MESSAGE % ('%s is an encrypted MXF' % os.path.basename(a.path)))
    return pkg, cpl, missing


# ---- describing: picture, sound, subtitles --------------------------------------------------------------

def container_name(w, h):
    r = w / float(h)
    if abs(r - 1.85) < 0.02:
        return 'flat'
    if abs(r - 2.39) < 0.03:
        return 'scope'
    if abs(r - 1.896) < 0.01:
        return 'full container'
    return 'other'


def describe_reels(cpl, ffprobe, rules):
    """Picture and sound facts per reel (ffprobe on the first reel's files, the labels of every reel)."""
    pic = snd = None
    reels = []
    for r in cpl.reels:
        p = r.get('picture') or r.get('stereo')
        s = r.get('sound')
        d = {'n': r.n, 'id': r.id, 'frames': r.frames(), 'picture': None, 'sound': None,
             'subtitle': None, 'captions': []}
        if p:
            d['picture'] = {'file': p.path, 'entry': p.entry, 'duration': p.duration, 'intrinsic': p.intrinsic,
                            'edit_rate': str(p.edit_rate) if p.edit_rate else None}
            if pic is None and p.path:
                st = first_stream(ffprobe_json(ffprobe, p.path), 'video') or {}
                pic = {'width': st.get('width'), 'height': st.get('height'), 'pix_fmt': st.get('pix_fmt'),
                       'profile': st.get('profile'), 'codec': st.get('codec_name')}
        if s:
            info = ffprobe_json(ffprobe, s.path) if s.path else {}
            st = first_stream(info, 'audio') or {}
            ch = st.get('channels') or 0
            labels, how, groups = channel_labels(cpl, s, ch, rules)
            d['sound'] = {'file': s.path, 'entry': s.entry, 'duration': s.duration,
                          'edit_rate': str(s.edit_rate) if s.edit_rate else None, 'channels': ch,
                          'sample_rate': int(st.get('sample_rate') or 0), 'codec': st.get('codec_name'),
                          'bits': st.get('bits_per_raw_sample') or st.get('bits_per_sample'), 'labels': labels,
                          'labels_how': how, 'groups': groups}
            if snd is None:
                snd = d['sound']
        sub = r.get('subtitle')
        if sub:
            d['subtitle'] = {'file': sub.path, 'entry': sub.entry, 'duration': sub.duration,
                             'language': sub.language}
        for c in r.get('captions') or []:
            d['captions'].append({'file': c.path, 'entry': c.entry, 'duration': c.duration, 'language': c.language})
        reels.append(d)
    return pic, snd, reels


def info(folder, cpl_id=None, ov=(), ffprobe=None, rules=None, need_files=False):
    pkg, cpl, missing = open_dcp(folder, cpl_id, ov, need_files=need_files)
    pic, snd, reels = describe_reels(cpl, ffprobe, rules)
    rate = cpl.edit_rate()
    frames = cpl.frames()
    stored = cpl.meta.get('stored_area') or ((pic['width'], pic['height']) if pic and pic.get('width') else None)
    active = cpl.meta.get('active_area')
    aspect = None
    for r in cpl.reels:
        p = r.get('picture') or r.get('stereo')
        if p and p.aspect:
            aspect = p.aspect
            break
    langs = audio_language(cpl, snd, rules)
    subs = subtitle_tracks(cpl, rules, None, None, read_text=False)
    white, white_why = choose_white(cpl)
    d = {
        'schema': SCHEMA_INFO, 'folder': pkg.folder, 'standard': cpl.standard, 'package_standard': pkg.standard,
        'volindex': bool(pkg.volindex), 'pkls': len(pkg.pkls), 'cpls': [{'id': c.id, 'title': c.title, 'kind': c.kind}
                                                                         for c in pkg.cpls],
        'cpl': {'id': cpl.id, 'title': cpl.title, 'kind': cpl.kind, 'annotation': cpl.annotation,
                'issuer': cpl.issuer, 'creator': cpl.creator, 'issue_date': cpl.issue_date, 'isdcf': cpl.isdcf,
                'full_title': cpl.meta.get('full_title')},
        'edit_rate': str(rate) if rate else None, 'fps': float(rate) if rate else None, 'frames': frames,
        'seconds': float(frames / rate) if rate and frames else None,
        'picture': dict(pic or {}, stored=stored, active=active, aspect=aspect,
                        container=container_name(*stored) if stored else None,
                        stereoscopic=any(r.get('stereo') for r in cpl.reels)),
        'sound': snd, 'audio_language': langs, 'subtitles': subs,
        'reels': reels, 'encrypted': False,
        'version_file': any(a.package is not None and a.package is not pkg for a in cpl.all_assets()) or bool(
            [a for a in missing if not pkg.path_of(a.id)]),
        'ov_folders': sorted(set(a.package.folder for a in cpl.all_assets() if a.package and a.package is not pkg)),
        'missing': [{'kind': a.kind, 'id': a.id} for a in missing],
        'missing_message': missing_message(cpl, missing, find_ov_folders(folder, ov)) if missing else None,
        'white': white, 'white_why': white_why, 'problems': pkg.problems, 'film': film_facts(cpl),
    }
    return d, pkg, cpl


def audio_language(cpl, snd, rules):
    """The DCP's audio language: the MCA soundfield group's RFC 5646 tag, else the ISDCF name's."""
    for g in (snd or {}).get('groups') or []:
        if g.get('language'):
            lang, var = language_of(g['language'], rules)
            if lang:
                return {'language': lang, 'variant': var, 'how': "the sound's MCA label (%s)" % g['language']}
    code = cpl.isdcf.get('audio_language')
    if code:
        lang, var = language_of(code, rules, isdcf=True)
        if lang:
            return {'language': lang, 'variant': var, 'how': "the ISDCF name's audio language (%s)" % code}
    return {'language': None, 'variant': None, 'how': 'not given (no MCA language, no ISDCF name)'}


def describe(d):
    p = d['picture']
    lines = ['DCP: %s (%s%s, %d CPL%s, %d PKL)' % (d['folder'], d['standard'], ', VOLINDEX' if d['volindex'] else '',
                                                  len(d['cpls']), '' if len(d['cpls']) == 1 else 's', d['pkls'])]
    c = d['cpl']
    lines.append('CPL: %s (%s, %s)' % (c['title'], c['kind'] or 'kind not given', c['id']))
    if c.get('full_title'):
        lines.append('  title: %s' % c['full_title'])
    lines.append('  issuer %s, creator %s, issued %s' % (c['issuer'] or '-', c['creator'] or '-', c['issue_date'] or '-'))
    if d['fps']:
        lines.append('  length %s (%d frames at %s fps), %d reel%s' % (
            fmt_tc(d['seconds'] or 0), d['frames'], ('%g' % d['fps']), len(d['reels']), '' if len(d['reels']) == 1 else 's'))
    if p.get('width'):
        lines.append('  picture: %dx%d %s%s, JPEG 2000 %s (%s)%s' % (
            p['width'], p['height'], p.get('container') or '', (' (%s)' % p['aspect']) if p.get('aspect') else '',
            p.get('pix_fmt') or '?', p.get('profile') or '?', '; 3D (stereoscopic)' if p.get('stereoscopic') else ''))
        if p.get('active') and tuple(p['active']) != tuple(p.get('stored') or ()):
            lines.append('    active area %dx%d inside the stored %dx%d' % (tuple(p['active']) + tuple(p['stored'])))
    s = d['sound']
    if s:
        lines.append('  sound: %d channels, %d Hz, %s bit: %s (%s)' % (
            s['channels'], s['sample_rate'], s.get('bits') or '?', ' '.join(s['labels']),
            {'mca': "the MXF's MCA labels", 'cpl': "the CPL's sound configuration",
             'isdcf': 'the ISDCF positions (Interop has no labels)'}[s['labels_how']]))
        for lab in ('HI', 'VI-N'):
            if lab in s['labels']:
                lines.append('    %s on channel %d: %s' % (lab, s['labels'].index(lab) + 1, LABEL_WHAT[lab]))
    else:
        lines.append('  sound: none')
    al = d['audio_language']
    lines.append('  audio language: %s (%s)' % (al['language'] or 'unknown', al['how']))
    f = d.get('film') or {}
    if f.get('rating'):
        lines.append('  rating: %s%s (%s)' % (f['rating']['label'] or '-', (' (%s)' % f['rating']['agency']) if f['rating'].get('agency')
                                              else '', f['rating']['how']))
    if f.get('release_territory') or f.get('distributor'):
        lines.append('  territory %s, distributor %s' % (f.get('release_territory') or '-', f.get('distributor') or '-'))
    if f.get('burned_in_subtitles'):
        lines.append('  subtitles burned into the picture: %s (%s)' % (f['burned_in_subtitles']['language'],
                                                                      f['burned_in_subtitles']['how']))
    if d['subtitles']:
        for t in d['subtitles']:
            lines.append('  %s: %s, %s, %d reel%s%s' % (
                'closed captions' if t['kind'] == 'caption' else 'subtitles', t['language'] or 'language unknown',
                t['format'], t['reels'], '' if t['reels'] == 1 else 's',
                (', %d image subtitles (not converted)' % t['images']) if t.get('images') else ''))
    else:
        lines.append('  subtitles: none')
    for r in d['reels']:
        pp, ss = r['picture'] or {}, r['sound'] or {}
        lines.append('  reel %d: %s frames; picture from %s (entry %s of %s)%s' % (
            r['n'], r['frames'], os.path.basename(pp.get('file') or '?'), pp.get('entry'), pp.get('intrinsic'),
            ('; sound %s (entry %s)' % (os.path.basename(ss.get('file') or '?'), ss.get('entry'))) if ss else ''))
    lines.append('  encrypted: no')
    if d['version_file']:
        lines.append('  version file (VF): %s' % ('OV found in %s' % ', '.join(d['ov_folders']) if not d['missing'] else
                                                   d['missing_message']))
    elif d['missing']:
        lines.append('  MISSING: %s' % d['missing_message'])
    lines.append('  colour: %s white, %s' % (d['white'].upper(), d['white_why']))
    for pr in d['problems']:
        lines.append('  problem: %s' % pr)
    if d.get('estimate'):
        e = d['estimate']
        lines.append('  converted copy: about %s (%s), about %s on this computer (%.1f fps measured with %s)' % (
            human_bytes(e['bytes']), e['what'], fmt_duration(e['seconds']), e['fps'], e['encoder']))
        if e.get('alternative'):
            x = e['alternative']
            lines.append('    or H.264 High with %s (%s): about %s (%.1f fps)' % (
                x['encoder'], x['option'], fmt_duration(x['seconds']), x['fps']))
    return '\n'.join(lines)


def human_bytes(n):
    if n is None:
        return '?'
    for u in ('B', 'KB', 'MB', 'GB', 'TB'):
        if n < 1000 or u == 'TB':
            return ('%.0f %s' if u in ('B', 'KB') else '%.1f %s') % (n, u)
        n /= 1000.0


# ---- check: files, sizes, PKL hashes ---------------------------------------------------------------------

def sha1_base64(path, progress=None, done_before=0):
    h = hashlib.sha1()
    n = 0
    with open(path, 'rb') as f:
        while True:
            b = f.read(4 << 20)
            if not b:
                break
            h.update(b)
            n += len(b)
            if progress:
                progress.update(done_before + n, os.path.basename(path))
    return base64.b64encode(h.digest()).decode('ascii')


def check(folder, cpl_id=None, ov=(), hashes=True, progress=None, ffprobe=None, rules=None):
    """(problems, notes, info): every asset of the CPL there, sizes and hashes as the PKL says, the CPL's
    entry points and durations inside the files, one edit rate."""
    d, pkg, cpl = info(folder, cpl_id, ov, ffprobe, rules, need_files=False)
    problems, notes = list(pkg.problems), []
    if d['missing']:
        problems.append(d['missing_message'])
    if d['picture'].get('stereoscopic'):
        problems.append('a 3D (stereoscopic) DCP: not supported by the conversion (ask for the 2D version)')
    rates = set()
    for r in cpl.reels:
        for a in r.all_assets():
            if a.kind in ('picture', 'sound', 'stereo') and a.edit_rate:
                rates.add(a.edit_rate)
            if a.intrinsic is not None and a.duration is not None and a.entry + a.duration > a.intrinsic:
                problems.append('reel %d %s: entry point %d + duration %d is past the end of the asset (%d)' % (
                    r.n, a.kind, a.entry, a.duration, a.intrinsic))
        p, s = r.get('picture') or r.get('stereo'), r.get('sound')
        if p is None:
            problems.append('reel %d has no picture' % r.n)
        if p and s and p.edit_rate and s.edit_rate and p.duration is not None and s.duration is not None and \
                abs(p.duration / p.edit_rate - s.duration / s.edit_rate) > Fraction(1, 1000):
            problems.append('reel %d: the sound (%s s) and the picture (%s s) differ in length' % (
                r.n, float(s.duration / s.edit_rate), float(p.duration / p.edit_rate)))
    if len(rates) > 1:
        problems.append('more than one edit rate: %s' % ', '.join(str(x) for x in rates))
    # Files: every asset of the CPL (and the CPL itself, its PKL's other files: fonts) against its PKL entry.
    todo = []
    used = {a.id: a for a in cpl.all_assets() if a.path}
    used[cpl.id] = None
    for pk in [pkg] + sorted(set(a.package for a in used.values() if a and a.package and a.package is not pkg),
                             key=lambda x: x.folder):
        for p in pk.pkls:
            for e in p['assets']:
                path = pk.path_of(e['id'])
                if e['id'] not in used and pk is not pkg:
                    continue
                if not path or not os.path.exists(path):
                    if pk is pkg and e['id'] in pkg.assets:
                        problems.append('%s: named in the ASSETMAP, not there' % pkg.assets[e['id']]['name'])
                    elif pk is pkg:
                        notes.append('PKL asset %s (%s) is not in this package (a VF\'s OV asset?)' % (
                            e['id'], e['name'] or e['type']))
                    continue
                todo.append((path, e))
    total = sum(os.path.getsize(p) for p, e in todo)
    if progress and hashes:
        progress.start('hash', total, 'bytes', 'SHA-1 of %d files' % len(todo))
    done = 0
    bad = 0
    for path, e in todo:
        size = os.path.getsize(path)
        if e['size'] is not None and size != e['size']:
            problems.append('%s: %d bytes, the PKL says %d' % (os.path.basename(path), size, e['size']))
            bad += 1
        if hashes and e['hash']:
            got = sha1_base64(path, progress, done)
            if got != e['hash']:
                problems.append('%s: the SHA-1 hash differs from the PKL (the file is damaged or was changed)'
                                % os.path.basename(path))
                bad += 1
        done += size
    if progress and hashes:
        progress.update(done, force=True)
    notes.append('%d files, %s%s' % (len(todo), human_bytes(total), (', hashes checked' if hashes else
                                                                    ', hashes not checked (--no-hash)')))
    return problems, notes, d


# ---- subtitles: Interop CineCanvas and SMPTE ST 428-7 to SRT and ASS --------------------------------------

def _tc_seconds(text, rate, interop):
    """'HH:MM:SS:TTT' (Interop: TTT in ticks of 4 ms), 'HH:MM:SS:EE' (SMPTE: editable units of the
    TimeCodeRate) or 'HH:MM:SS.sss' -> seconds (Fraction)."""
    t = (text or '').strip()
    if not t:
        return None
    if re.fullmatch(r'\d+', t):        # Interop fades may be a plain tick count
        return Fraction(int(t), 250)
    m = re.fullmatch(r'(\d+):(\d+):(\d+)(?:([:.])(\d+))?', t)
    if not m:
        return None
    h, mi, s = int(m.group(1)), int(m.group(2)), int(m.group(3))
    base = Fraction(h * 3600 + mi * 60 + s)
    if m.group(4) == '.':
        return base + Fraction(int(m.group(5)), 10 ** len(m.group(5)))
    if m.group(4) == ':':
        return base + (Fraction(int(m.group(5)), 250) if interop else Fraction(int(m.group(5))) / rate)
    return base


def _attrs(el):
    return {k.rsplit('}', 1)[-1].lower(): v for k, v in el.attrib.items()}


def _style_of(chain):
    st = {'italic': False, 'bold': False, 'underline': False, 'color': None, 'size': None, 'effect': None,
          'effect_color': None}
    for a in chain:
        if 'italic' in a:
            st['italic'] = a['italic'].lower() == 'yes'
        if 'weight' in a:
            st['bold'] = a['weight'].lower() == 'bold'
        if 'underlined' in a:
            st['underline'] = a['underlined'].lower() == 'yes'
        if 'color' in a:
            st['color'] = a['color']
        if 'size' in a:
            try:
                st['size'] = float(a['size'])
            except ValueError:
                pass
        if 'effect' in a:
            st['effect'] = a['effect'].lower()
        if 'effectcolor' in a:
            st['effect_color'] = a['effectcolor']
    return st


def _runs(el, chain):
    """Text runs [(text, style)] inside a <Text>, with nested <Font> styles."""
    out = []
    if el.text:
        out.append((el.text, _style_of(chain)))
    for c in list(el):
        n = _local(c.tag)
        if n == 'Font':
            out += _runs(c, chain + [_attrs(c)])
        elif n == 'Space':
            out.append((' ', _style_of(chain)))
        else:
            out += _runs(c, chain)
        if c.tail:
            out.append((c.tail, _style_of(chain)))
    return out


def parse_subtitle_xml(data):
    """A DCP subtitle document (bytes) -> {'standard', 'language', 'cues': [{'start', 'end', 'lines':
    [{'runs', 'valign', 'vpos', 'halign', 'hpos'}]}], 'images': n, 'rate', 'id'} with times in seconds
    (Fraction) from the reel's start."""
    try:
        root = ET.fromstring(data)
    except ET.ParseError as e:
        raise DcpError(EXIT_PROBLEMS, 'a subtitle document is not readable XML (%s)' % e)
    interop = _local(root.tag) == 'DCSubtitle'
    rate = _rate(_text(root, 'TimeCodeRate')) or _rate(_text(root, 'EditRate')) or Fraction(24)
    start = Fraction(0)
    if not interop and _text(root, 'StartTime'):
        start = _tc_seconds(_text(root, 'StartTime'), rate, False) or Fraction(0)
    doc = {'standard': 'Interop' if interop else 'SMPTE', 'language': _text(root, 'Language'), 'cues': [],
           'images': 0, 'rate': rate, 'id': _uuid(_text(root, 'SubtitleID') or _text(root, 'Id'))}

    def walk(el, chain):
        for c in list(el):
            n = _local(c.tag)
            if n == 'Font':
                walk(c, chain + [_attrs(c)])
            elif n in ('SubtitleList',):
                walk(c, chain)
            elif n == 'Subtitle':
                a = _attrs(c)
                t_in = _tc_seconds(a.get('timein'), rate, interop)
                t_out = _tc_seconds(a.get('timeout'), rate, interop)
                if t_in is None or t_out is None:
                    continue
                lines = []
                for t in c.iter():
                    tn = _local(t.tag)
                    if tn == 'Image':
                        doc['images'] += 1
                    if tn != 'Text':
                        continue
                    ta = _attrs(t)
                    # Font elements between the Subtitle and this Text.
                    inner = []
                    for f in c.iter():
                        if _local(f.tag) == 'Font' and t in list(f.iter()):
                            inner.append(_attrs(f))
                    runs = _runs(t, chain + inner)
                    if not ''.join(r[0] for r in runs).strip():
                        continue
                    lines.append({'runs': runs, 'valign': (ta.get('valign') or 'center').lower(),
                                  'vpos': float(ta.get('vposition') or 0), 'halign': (ta.get('halign') or 'center').lower(),
                                  'hpos': float(ta.get('hposition') or 0)})
                if lines:
                    doc['cues'].append({'start': t_in - start, 'end': t_out - start, 'lines': lines,
                                        'style': _style_of(chain + [a])})
    walk(root, [])
    return doc


def _line_order(line):
    """Sort key, top of the screen first."""
    v = line['valign']
    if v == 'top':
        return line['vpos']
    if v == 'bottom':
        return 100 - line['vpos']
    return 50 - line['vpos']


def subtitle_tracks(cpl, rules, out_offsets=None, rate=None, read_text=True):
    """The subtitle and closed-caption tracks of the CPL: [{'kind', 'language', 'format', 'reels', 'images',
    'cues' (copy time, seconds)}]."""
    tracks = {}
    t0 = Fraction(0)
    for r in cpl.reels:
        frames = r.frames() or 0
        pr = (r.get('picture') or r.get('stereo'))
        er = pr.edit_rate if pr and pr.edit_rate else (rate or Fraction(24))
        items = ([('subtitle', r.get('subtitle'))] if r.get('subtitle') else []) + [
            ('caption', c) for c in (r.get('captions') or [])]
        for idx, (kind, a) in enumerate(items):
            key = (kind, idx if kind == 'caption' else 0)
            tr = tracks.setdefault(key, {'kind': kind, 'language': None, 'variant': None, 'format': None,
                                         'reels': 0, 'images': 0, 'cues': [], 'xml_language': None})
            tr['reels'] += 1
            if not a.path:
                continue
            data = mxf_timed_text(a.path) if is_mxf(a.path) else open(a.path, 'rb').read()
            if not data:
                continue
            doc = parse_subtitle_xml(data)
            tr['format'] = 'SMPTE ST 428-7 in MXF' if is_mxf(a.path) else 'Interop CineCanvas XML'
            tr['images'] += doc['images']
            lang_text = a.language or doc['language']
            if lang_text and not tr['language']:
                tr['language'], tr['variant'] = language_of(lang_text, rules)
                tr['xml_language'] = lang_text
            if not read_text:
                continue
            ser = a.edit_rate or er
            lo = Fraction(a.entry) / ser
            hi = lo + (Fraction(a.duration) / ser if a.duration is not None else Fraction(frames) / er)
            hi = min(hi, lo + Fraction(frames) / er)
            for c in doc['cues']:
                s, e = max(c['start'], lo), min(c['end'], hi)
                if e <= s:
                    continue
                tr['cues'].append(dict(c, start=t0 + s - lo, end=t0 + e - lo))
        t0 += Fraction(frames) / er
    if not any(t['language'] for t in tracks.values()):
        code = None if cpl.isdcf.get('subtitles_burned_in') else cpl.isdcf.get('subtitle_language')
        for t in tracks.values():
            if t['kind'] == 'subtitle' and code:
                t['language'], t['variant'] = language_of(code, rules, isdcf=True)
    out = [tracks[k] for k in sorted(tracks, key=lambda k: (k[0] != 'subtitle', k[1]))]
    for t in out:
        t['cue_count'] = len(t['cues'])
        if not read_text:
            del t['cues']
    return out


def _srt_time(s):
    ms = int(round(float(s) * 1000))
    return '%02d:%02d:%02d,%03d' % (ms // 3600000, ms // 60000 % 60, ms // 1000 % 60, ms % 1000)


def _ass_time(s):
    cs = int(round(float(s) * 100))
    return '%d:%02d:%02d.%02d' % (cs // 360000, cs // 6000 % 60, cs // 100 % 60, cs % 100)


def _srt_runs(runs):
    out = ''
    for text, st in runs:
        t = text.replace('\r', '').replace('\n', ' ')
        if st['bold']:
            t = '<b>%s</b>' % t
        if st['underline']:
            t = '<u>%s</u>' % t
        if st['italic']:
            t = '<i>%s</i>' % t
        out += t
    return re.sub(r'</i><i>|</b><b>|</u><u>', '', out).strip()


def write_srt(path, cues):
    with open(path, 'w', encoding='utf-8', newline='\n') as f:
        for k, c in enumerate(sorted(cues, key=lambda c: c['start'])):
            lines = [_srt_runs(l['runs']) for l in sorted(c['lines'], key=_line_order)]
            f.write('%d\n%s --> %s\n%s\n\n' % (k + 1, _srt_time(c['start']), _srt_time(c['end']), '\n'.join(lines)))


def _ass_colour(argb, default='&H00FFFFFF'):
    """A DCP colour 'AARRGGBB' -> ASS '&HAABBGGRR' (ASS alpha 00 = opaque)."""
    if not argb or not re.fullmatch(r'[0-9A-Fa-f]{8}', argb):
        return default
    a, r, g, b = argb[0:2], argb[2:4], argb[4:6], argb[6:8]
    return '&H%02X%s%s%s' % (255 - int(a, 16), b.upper(), g.upper(), r.upper())


def write_ass(path, cues, width, height, title=''):
    """ASS with the DCP's positions (one event per line of text, \\an and \\pos), italic, bold, colours;
    font size = DCP points x height / 792 (CineCanvas: points on a screen 11 inches high)."""
    head = ('[Script Info]\nTitle: %s\nScriptType: v4.00+\nPlayResX: %d\nPlayResY: %d\nWrapStyle: 2\n'
            'ScaledBorderAndShadow: yes\n\n[V4+ Styles]\nFormat: Name, Fontname, Fontsize, PrimaryColour, '
            'SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, '
            'Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding\n'
            'Style: Default,Arial,%d,&H00FFFFFF,&H000000FF,&H00000000,&H80000000,0,0,0,0,100,100,0,0,1,%g,0,2,0,0,0,1\n\n'
            '[Events]\nFormat: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\n'
            % (title, width, height, round(42 * height / 792.0), max(1.0, round(height / 540.0, 1))))
    an = {('left', 'top'): 7, ('center', 'top'): 8, ('right', 'top'): 9, ('left', 'center'): 4,
          ('center', 'center'): 5, ('right', 'center'): 6, ('left', 'bottom'): 1, ('center', 'bottom'): 2,
          ('right', 'bottom'): 3}
    with open(path, 'w', encoding='utf-8-sig', newline='\n') as f:
        f.write(head)
        for c in sorted(cues, key=lambda c: c['start']):
            for l in sorted(c['lines'], key=_line_order):
                h, v = l['halign'], l['valign']
                x = {'left': width * l['hpos'] / 100.0, 'right': width * (1 - l['hpos'] / 100.0),
                     'center': width * (0.5 + l['hpos'] / 100.0)}.get(h, width / 2.0)
                y = {'top': height * l['vpos'] / 100.0, 'bottom': height * (1 - l['vpos'] / 100.0),
                     'center': height * (0.5 - l['vpos'] / 100.0)}.get(v, height / 2.0)
                text = ''
                for t, st in l['runs']:
                    tags = ''
                    if st['italic']:
                        tags += r'\i1'
                    if st['bold']:
                        tags += r'\b1'
                    if st['underline']:
                        tags += r'\u1'
                    if st['color']:
                        col = _ass_colour(st['color'])
                        tags += r'\c&H%s&\1a&H%s&' % (col[4:], col[2:4])
                    if st['size']:
                        tags += r'\fs%d' % round(st['size'] * height / 792.0)
                    if st['effect'] == 'border' and st['effect_color']:
                        tags += r'\3c&H%s&' % _ass_colour(st['effect_color'])[4:]
                    elif st['effect'] in ('none',):
                        tags += r'\bord0'
                    t = t.replace('\r', '').replace('\n', ' ').replace('{', '(').replace('}', ')')
                    text += ('{%s}' % tags if tags else '') + t + ('{\\r}' if tags else '')
                f.write('Dialogue: 0,%s,%s,Default,,0,0,0,,{\\an%d\\pos(%d,%d)}%s\n' % (
                    _ass_time(c['start']), _ass_time(c['end']), an.get((h, v), 2), round(x), round(y), text.strip()))


def subtitle_file_stem(t, rules):
    lang = t['language'] or 'und'
    return '%s%s' % (tracks_mkv_language(lang, rules), '.cc' if t['kind'] == 'caption' else '')


def tracks_mkv_language(lang, rules):
    if not lang or lang == 'und':
        return 'und'
    e = rules.lang_entry(lang) if hasattr(rules, 'lang_entry') else {}
    return (e or {}).get('b') or lang


def write_subtitles(cpl, rules, out_dir, stem, width, height, progress=None):
    """SRT and ASS files of every subtitle and caption track: [(track, srt path, ass path)]."""
    os.makedirs(out_dir, exist_ok=True)
    out = []
    names = set()
    for t in subtitle_tracks(cpl, rules):
        if t['images']:
            (progress.say if progress else print)('  %s (%s): %d image subtitles (PNG): not converted (SRT and ASS '
                                                  'carry text only)' % (t['kind'], t['language'] or '?', t['images']))
        if not t['cues']:
            continue
        base = '%s.%s' % (stem, subtitle_file_stem(t, rules))
        k = 2
        while base in names:
            base = '%s.%s.%d' % (stem, subtitle_file_stem(t, rules), k)
            k += 1
        names.add(base)
        srt, ass = os.path.join(out_dir, base + '.srt'), os.path.join(out_dir, base + '.ass')
        write_srt(srt, t['cues'])
        write_ass(ass, t['cues'], width, height, title=cpl.title)
        out.append((t, srt, ass))
    return out


# ---- conversion ----------------------------------------------------------------------------------------

def even(x):
    return max(2, int(round(x / 2.0)) * 2)


def output_size(w, h, width, active=None, stored=None, lowres=0, crop=True):
    """(decoded w, h, crop (w, h, x, y) or None, output w, h)."""
    f = 1 << lowres
    dw, dh = (w + f - 1) // f, (h + f - 1) // f
    cr = None
    if crop and active and stored and tuple(active) != tuple(stored) and active[0] <= stored[0] and active[1] <= stored[1]:
        cw, ch = even(active[0] * dw / float(stored[0])), even(active[1] * dh / float(stored[1]))
        cr = (cw, ch, (dw - cw) // 2, (dh - ch) // 2)
        sw, sh = cw, ch
    else:
        sw, sh = dw, dh
    ow = even(min(width, sw * 4))
    oh = even(ow * sh / float(sw))
    return dw, dh, cr, ow, oh


def raw_format(pix_fmt):
    """The decoder's own sample format, read as rgb48le by the colour filters without any conversion."""
    if pix_fmt and pix_fmt.startswith('xyz12'):
        return 'xyz12le'
    return 'rgb48le'


class Settings:
    def __init__(self, a, enc, white, lowres):
        self.width = a.width
        self.codec = enc[1]
        self.encoder = enc[0]
        self.bitrate = a.bitrate
        self.maxrate = max(a.maxrate, a.bitrate)
        self.preset = a.preset
        self.white = white
        self.lut = os.path.abspath(a.lut) if a.lut else None
        self.lowres = lowres
        self.crop = not a.no_crop
        self.chunk_seconds = a.chunk_seconds

    def key(self):
        return {'width': self.width, 'encoder': self.encoder, 'bitrate': self.bitrate, 'maxrate': self.maxrate,
                'preset': self.preset, 'white': self.white, 'lut': self.lut, 'lowres': self.lowres,
                'crop': self.crop, 'chunk_seconds': self.chunk_seconds}


def plan_chunks(cpl, chunk_frames):
    """[(reel, first frame in the reel's picture asset (after its entry point), frames)]."""
    out = []
    for r in cpl.reels:
        p = r.get('picture')
        n = p.duration or 0
        k = 0
        while k < n:
            m = min(chunk_frames, n - k)
            out.append({'reel': r.n, 'start': p.entry + k, 'frames': m, 'file': p.path})
            k += m
    return out


def video_chain(st, dw, dh, cr, ow, oh, pix):
    parts = []
    if cr:
        parts.append('crop=%d:%d:%d:%d' % cr)
    parts.append(colour_chain(st.white, st.lut))
    parts.append('scale=w=%d:h=%d:flags=lanczos+accurate_rnd+full_chroma_int:out_color_matrix=bt709:out_range=tv'
                 % (ow, oh))
    parts.append('format=%s' % pix)
    parts.append('setparams=color_primaries=bt709:color_trc=bt709:colorspace=bt709:range=tv')
    return ','.join(parts)


_index_cache = {}


def essence_index(path, item=0x15):
    """(value offset, length) of every essence element (item 0x15 picture, 0x16 sound) of a frame-wrapped
    track file, in order: one per edit unit. ffmpeg's MXF demuxer takes every OP-Atom file for clip-wrapped
    and then seeks DCP pictures a frame off now and then, so the frames are cut here."""
    key = (os.path.abspath(path), item)
    if key not in _index_cache:
        out = []
        with open(path, 'rb') as f:
            for pos, k, n, v in klvs(f, _find_header(f) or 0):
                if k[:12] == ESSENCE_PREFIX and k[12] == item:
                    out.append((v, n))
        _index_cache[key] = out
    return _index_cache[key]


def _feed(path, frames, pipe):
    try:
        with open(path, 'rb') as f:
            for v, n in frames:
                f.seek(v)
                pipe.write(f.read(n))
    except (BrokenPipeError, OSError, ValueError):
        pass
    finally:
        try:
            pipe.close()
        except OSError:
            pass


def run_pipeline(ffmpeg, ch, rate, raw_fmt, dw, dh, chain, enc_args, out_path, lowres, logs, on_frame=None,
                 null=False):
    """One chunk: the chunk's J2K frames, cut from the MXF here, into ffmpeg #1 (j2k_pipe, lowres), which decodes
    them into raw X'Y'Z' on a pipe; ffmpeg #2 reads that as rgb48le (no colour conversion on the way: swscale
    would apply its own XYZ conversion), applies the colour filters, scales and encodes. Returns the frames
    written."""
    import threading
    idx = essence_index(ch['file'])
    if len(idx) < ch['start'] + ch['frames']:
        raise DcpError(EXIT_UNSUPPORTED, '%s: %d frame-wrapped pictures, the CPL needs %d (not a DCP picture file?)'
                       % (os.path.basename(ch['file']), len(idx), ch['start'] + ch['frames']))
    dec = [ffmpeg, '-hide_banner', '-nostdin', '-v', 'error'] + (['-lowres', str(lowres)] if lowres else []) + [
        '-f', 'j2k_pipe', '-framerate', str(rate), '-i', 'pipe:0', '-frames:v', str(ch['frames']),
        '-f', 'rawvideo', '-pix_fmt', raw_fmt, 'pipe:1']
    encc = [ffmpeg, '-hide_banner', '-nostdin', '-v', 'error', '-progress', 'pipe:1', '-nostats', '-f', 'rawvideo',
            '-pix_fmt', 'rgb48le', '-s', '%dx%d' % (dw, dh), '-framerate', str(rate), '-i', 'pipe:0',
            '-vf', chain, '-frames:v', str(ch['frames'])] + enc_args + (
        ['-f', 'null', '-'] if null else ['-an', '-f', 'matroska', '-y', out_path])
    with open(logs + '.dec.log', 'wb') as el1, open(logs + '.enc.log', 'wb') as el2:
        p1 = subprocess.Popen(dec, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=el1)
        try:
            p2 = subprocess.Popen(encc, stdin=p1.stdout, stdout=subprocess.PIPE, stderr=el2)
        except OSError:
            p1.kill()
            raise
        p1.stdout.close()
        feeder = threading.Thread(target=_feed, args=(ch['file'], idx[ch['start']:ch['start'] + ch['frames']], p1.stdin),
                                  daemon=True)
        feeder.start()
        frames = 0
        try:
            for line in p2.stdout:
                if line.startswith(b'frame='):
                    try:
                        frames = int(line[6:].strip())
                    except ValueError:
                        pass
                    if on_frame:
                        on_frame(frames)
            p2.wait()
            p1.wait()
            feeder.join(10)
        except BaseException:
            for p in (p1, p2):
                try:
                    p.kill()
                except OSError:
                    pass
            raise
    if p2.returncode or p1.returncode not in (0, None):
        err = ''
        for suf in ('.dec.log', '.enc.log'):
            try:
                err += open(logs + suf, 'rb').read().decode('utf-8', 'replace').strip()[-600:] + ' '
            except OSError:
                pass
        raise DcpError(EXIT_PROBLEMS, 'ffmpeg failed on reel %d at frame %d: %s' % (ch['reel'], ch['start'], err.strip()))
    return frames


def count_frames(ffprobe, path):
    r = subprocess.run([ffprobe, '-v', 'error', '-select_streams', 'v:0', '-count_packets', '-show_entries',
                        'stream=nb_read_packets', '-of', 'csv=p=0', path], capture_output=True)
    try:
        return int(r.stdout.decode().strip().split(',')[0])
    except (ValueError, IndexError):
        return -1


def estimate(folder_or_cpl, ffmpeg, ffprobe, a, enc, white, lowres, rules, frames=48, workdir=None):
    """Measure the conversion speed on this computer: `frames` frames from the middle of the longest reel
    through the whole pipeline (decode, colour, scale, encode) into nothing. Returns fps."""
    cpl = folder_or_cpl
    r = max(cpl.reels, key=lambda r: r.frames() or 0)
    p = r.get('picture')
    st = first_stream(ffprobe_json(ffprobe, p.path), 'video') or {}
    w, h = st.get('width'), st.get('height')
    stt = Settings(a, enc, white, lowres)
    dw, dh, cr, ow, oh = output_size(w, h, a.width, cpl.meta.get('active_area'), cpl.meta.get('stored_area'),
                                     lowres, not a.no_crop)
    n = min(frames, p.duration or 0)
    ch = {'reel': r.n, 'start': p.entry + max(0, (p.duration - n) // 2), 'frames': n, 'file': p.path}
    wd = workdir or os.path.join(os.environ.get('TEMP') or os.path.dirname(os.path.abspath(p.path)), 'dcp-estimate')
    os.makedirs(wd, exist_ok=True)
    t = time.time()
    got = run_pipeline(ffmpeg, ch, cpl.edit_rate(), raw_format(st.get('pix_fmt')), dw, dh,
                       video_chain(stt, dw, dh, cr, ow, oh, enc[2]),
                       encoder_args(enc, stt.bitrate, stt.maxrate, stt.preset), None, lowres,
                       os.path.join(wd, 'estimate'), null=True)
    el = time.time() - t
    return (got / el) if el > 0 and got else None


def copy_size(cpl, snd_channels, bitrate, frames=None):
    rate = cpl.edit_rate() or Fraction(24)
    secs = float((frames if frames is not None else cpl.frames()) / rate)
    return int(secs * (bitrate * 1e6 / 8 + 48000 * 3 * (snd_channels or 0))), secs


def space_kept_free(need):
    """What the drive keeps free besides the copy: as much as the copy, at least 256 MiB, at most 2 GiB (a
    film's copy of several GB keeps 2 GiB; a test DCP's 12 MB copy no longer needs 2 GiB free)."""
    return min(2 << 30, max(256 << 20, int(need)))


def default_output(folder, cpl):
    name = re.sub(r'[\\/:*?"<>|]+', '_', cpl.title or os.path.basename(os.path.abspath(folder))).strip(' ._') or 'dcp'
    return os.path.join(os.path.dirname(os.path.abspath(folder)), name + '.mkv')


def reel_audio(cpl, ffprobe, rules, out_labels_all):
    """Per reel: the sound file, its first sample and sample count (in its own rate), and the pan to the
    copy's channels. The copy's channel count is the largest of the reels' ISDCF layouts."""
    out = []
    for r in cpl.reels:
        p, s = r.get('picture'), r.get('sound')
        frames = p.duration or 0
        er = p.edit_rate
        if not s or not s.path:
            out.append({'reel': r.n, 'file': None, 'frames': frames, 'rate': er})
            continue
        st = first_stream(ffprobe_json(ffprobe, s.path), 'audio') or {}
        sr = int(st.get('sample_rate') or 48000)
        ch = st.get('channels') or 0
        labels, how, groups = channel_labels(cpl, s, ch, rules)
        n_out, pairs, out_labels, notes = channel_map(labels)
        ser = s.edit_rate or er
        first = Fraction(s.entry) * sr / ser
        count = Fraction(frames) * sr / er
        out.append({'reel': r.n, 'file': s.path, 'frames': frames, 'rate': er, 'sample_rate': sr, 'channels': ch,
                    'labels': labels, 'how': how, 'groups': groups, 'n_out': n_out, 'pairs': pairs,
                    'out_labels': out_labels, 'notes': notes, 'first': int(first), 'count': int(count),
                    'exact': first.denominator == 1 and count.denominator == 1,
                    'sound_frames': s.duration})
    n = max([x['n_out'] for x in out if x.get('file')] or [0])
    labels = ['-'] * n
    for x in out:
        for i, lab in enumerate(x.get('out_labels') or []):
            if lab != '-' and labels[i] == '-':
                labels[i] = lab
    out_labels_all[:] = labels
    return out


def audio_graph(reels, n_out, first_input):
    """The filter graph that cuts every reel's sound at its in and out points (sample exact), puts the
    channels on their ISDCF positions, makes it 48 kHz and joins the reels."""
    parts, labs = [], []
    lay = '%dc' % n_out
    for k, x in enumerate(reels):
        i = first_input + k
        if x.get('file'):
            pan = 'pan=%s|%s' % (lay, '|'.join('c%d=c%d' % (o - 1, s - 1) for o, s in x['pairs']))
            chain = '[%d:a]atrim=start_sample=%d:end_sample=%d,asetpts=N/SR/TB,%s' % (
                i, x['first'], x['first'] + x['count'], pan)
            if x['sample_rate'] != 48000:
                chain += ',aresample=48000:resampler=soxr:precision=28'
            want = int(Fraction(x['frames']) * 48000 / x['rate'])
            chain += ',apad=whole_len=%d,atrim=end_sample=%d' % (want, want)
        else:
            chain = '[%d:a]anull' % i
        parts.append(chain + ',aformat=sample_fmts=s32:channel_layouts=%s[a%d]' % (lay, k))
        labs.append('[a%d]' % k)
    if len(reels) == 1:
        parts.append('[a0]anull[aout]')
    else:
        parts.append('%sconcat=n=%d:v=0:a=1[aout]' % (''.join(labs), len(reels)))
    return ';'.join(parts)


def _escape_meta(v):
    return re.sub(r'([=;#\\\n])', r'\\\1', v)


def convert(a, ffmpeg, ffprobe, rules, progress):
    pkg, cpl, missing = open_dcp(a.dcp, a.cpl, a.ov)
    if any(r.get('stereo') for r in cpl.reels):
        raise DcpError(EXIT_UNSUPPORTED, 'a 3D (stereoscopic) DCP: the conversion makes 2D copies only. Ask for '
                                         'the 2D version of the DCP.')
    if any(not r.get('picture') for r in cpl.reels):
        raise DcpError(EXIT_UNSUPPORTED, 'a reel without a picture: not supported')
    rate = cpl.edit_rate()
    out = os.path.abspath(a.out or default_output(a.dcp, cpl))
    work = out + '.work'
    p0 = cpl.reels[0].get('picture')
    pst = first_stream(ffprobe_json(ffprobe, p0.path), 'video') or {}
    if pst.get('codec_name') != 'jpeg2000':
        raise DcpError(EXIT_UNSUPPORTED, 'the picture is %s, not JPEG 2000' % pst.get('codec_name'))
    w, h = pst['width'], pst['height']
    lowres = (1 if w > 2048 else 0) if a.lowres == 'auto' else int(a.lowres)
    white, white_why = choose_white(cpl, a.white)
    progress.say('DCP: %s (%s, %d reel%s, %d frames at %s fps, %dx%d)' % (
        cpl.title, cpl.standard, len(cpl.reels), '' if len(cpl.reels) == 1 else 's', cpl.frames(), rate, w, h))
    # Resume: the work folder's settings must match.
    state_path = os.path.join(work, 'state.json')
    state = None
    if os.path.exists(state_path):
        try:
            state = json.load(open(state_path, encoding='utf-8'))
        except (OSError, ValueError):
            state = None
    if state and a.restart:
        shutil.rmtree(work, ignore_errors=True)
        state = None
    if os.path.exists(out) and not state and not a.restart:
        raise DcpError(EXIT_USAGE, 'the copy %s is there already: delete it, or add --restart to make it again' % out)
    enc = None
    if state and state.get('cpl') == cpl.id and not a.encoder:
        for e in HEVC_ENCODERS + H264_ENCODERS:
            if e[0] == state['settings'].get('encoder') and (a.codec in ('auto', e[1])):
                if encoder_works(ffmpeg, e):
                    enc, enc_why = e, 'the one the first run used (resuming)'
    if enc is None:
        enc, enc_why = choose_encoder(ffmpeg, a.codec, a.encoder)
    st = Settings(a, enc, white, lowres)
    if state and (state.get('cpl') != cpl.id or state.get('settings') != st.key()):
        raise DcpError(EXIT_USAGE, 'the work folder %s holds a conversion with other settings (%s); run the same '
                                   'command as before to resume it, or add --restart to start again' % (
                                       work, ', '.join('%s %s' % (k, v) for k, v in sorted((state.get('settings') or {}).items())
                                                       if st.key().get(k) != v) or 'another CPL'))
    if a.hash and not state:
        progress.say('Checking the files against the PKL hashes (--no-hash skips it) ...')
        problems, notes, _ = check(a.dcp, a.cpl, a.ov, True, progress, ffprobe, rules)
        if problems:
            raise DcpError(EXIT_PROBLEMS, 'the DCP has problems, not converted: ' + ' | '.join(problems))
    dw, dh, cr, ow, oh = output_size(w, h, a.width, cpl.meta.get('active_area'), cpl.meta.get('stored_area'),
                                     lowres, st.crop)
    labels = []
    reels = reel_audio(cpl, ffprobe, rules, labels)
    n_out = len(labels)
    frames_total = cpl.frames()
    need, secs = copy_size(cpl, n_out, st.bitrate)
    os.makedirs(os.path.dirname(out), exist_ok=True)
    free = shutil.disk_usage(os.path.dirname(out)).free
    if not state and free < need * 1.1 + space_kept_free(need):
        raise DcpError(EXIT_NO_SPACE, 'not enough free disk space on %s: the copy needs about %s (and its parts as '
                                      'much again while it is made) and %s stays free, %s free' % (
                                          os.path.dirname(out), human_bytes(need * 2), human_bytes(space_kept_free(need)),
                                          human_bytes(free)))
    progress.say('  picture: %s%s -> %dx%d %s (%s, %s), %g Mbit/s (max %g), %s fps' % (
        '%dx%d' % (w, h), (' decoded at 1/%d (lowres %d)' % (1 << lowres, lowres)) if lowres else '', ow, oh,
        'HEVC Main10' if enc[1] == 'hevc' else 'H.264 High', enc[0], enc_why, st.bitrate, st.maxrate, rate))
    progress.say('  colour: %s' % ('3D LUT %s' % st.lut if st.lut else "X'Y'Z' gamma 2.6, x 52.37/48, %s white%s, "
                                   "Rec.709 matrix and curve" % (white.upper(), ' adapted to D65 (Bradford)' if white == 'dci' else '')))
    progress.say('    (%s)' % white_why)
    if cr:
        progress.say('  the active area: cropped to %dx%d (--no-crop keeps the container)' % cr[:2])
    progress.say('  sound: %s, PCM 24-bit 48 kHz, %d channels: %s' % (
        'from %d reel(s)' % len([x for x in reels if x.get('file')]) if n_out else 'none', n_out, ' '.join(labels)))
    for x in reels:
        for nt in x.get('notes') or []:
            progress.say('    reel %d: %s' % (x['reel'], nt))
        if x.get('file') and not x['exact']:
            progress.say('    reel %d: the sound entry point is not a whole sample: rounded down' % x['reel'])
    os.makedirs(work, exist_ok=True)
    chunk_frames = max(1, int(round(st.chunk_seconds * float(rate))))
    chunks = plan_chunks(cpl, chunk_frames)
    for k, c in enumerate(chunks):
        c['name'] = 'video-%03d-%04d.mkv' % (c['reel'], k + 1)
    if not state:
        state = {'schema': SCHEMA_WORK, 'cpl': cpl.id, 'title': cpl.title, 'settings': st.key(), 'out': out,
                 'started': time.strftime('%Y-%m-%d %H:%M:%S')}
        with open(state_path, 'w', encoding='utf-8') as f:
            json.dump(state, f, ensure_ascii=False, indent=1)
    for n in os.listdir(work):
        if n.endswith('.part'):
            os.remove(os.path.join(work, n))
    done = [c for c in chunks if os.path.exists(os.path.join(work, c['name']))]
    done_frames = sum(c['frames'] for c in done)
    if done:
        progress.say('  resuming: %d of %d parts already made (%d of %d frames)' % (
            len(done), len(chunks), done_frames, frames_total))
    progress.say('  about %s for the copy (%s free); parts in %s' % (human_bytes(need), human_bytes(free), work))
    chain = video_chain(st, dw, dh, cr, ow, oh, enc[2])
    eargs = encoder_args(enc, st.bitrate, st.maxrate, st.preset)
    raw = raw_format(pst.get('pix_fmt'))
    progress.start('convert', frames_total, 'frames', cpl.title)
    progress.update(done_frames, force=True)
    for c in chunks:
        dst = os.path.join(work, c['name'])
        if os.path.exists(dst):
            continue
        part = dst + '.part'
        base = done_frames
        n = run_pipeline(ffmpeg, c, rate, raw, dw, dh, chain, eargs, part, lowres, os.path.join(work, c['name']),
                         on_frame=lambda f, b=base, r=c['reel']: progress.update(b + f, 'reel %d/%d' % (r, len(cpl.reels))))
        got = count_frames(ffprobe, part)
        if n != c['frames'] or got != c['frames']:
            raise DcpError(EXIT_PROBLEMS, 'part %s: %d frames written (%d read back), %d wanted' % (
                c['name'], n, got, c['frames']))
        os.replace(part, dst)
        done_frames += c['frames']
        progress.update(done_frames, 'reel %d/%d' % (c['reel'], len(cpl.reels)), force=True)
    # Subtitles: SRT tracks in the copy, SRT and ASS files next to it.
    stem = os.path.splitext(os.path.basename(out))[0]
    sub_dir = os.path.join(os.path.dirname(out), stem + '.dcp-subtitles')
    subs = write_subtitles(cpl, rules, sub_dir, stem, ow, oh, progress)
    # Assembly: the video parts joined by stream copy, every reel's sound cut at its points, subtitles, chapters.
    lst = os.path.join(work, 'parts.txt')
    with open(lst, 'w', encoding='utf-8', newline='\n') as f:
        for c in chunks:
            f.write("file '%s'\n" % os.path.join(work, c['name']).replace('\\', '/').replace("'", r"'\''"))
    meta = os.path.join(work, 'chapters.txt')
    with open(meta, 'w', encoding='utf-8', newline='\n') as f:
        f.write(';FFMETADATA1\ntitle=%s\n' % _escape_meta(cpl.meta.get('full_title') or cpl.isdcf.get('name') or cpl.title))
        t = Fraction(0)
        for r in cpl.reels:
            d = Fraction(r.frames() or 0) / rate
            f.write('[CHAPTER]\nTIMEBASE=1/1000\nSTART=%d\nEND=%d\ntitle=Reel %d\n' % (
                int(t * 1000), int((t + d) * 1000), r.n))
            t += d
    cmd = [ffmpeg, '-hide_banner', '-nostdin', '-v', 'error', '-progress', 'pipe:1', '-nostats', '-y',
           '-f', 'concat', '-safe', '0', '-i', lst]
    k = 1
    if n_out:
        for x in reels:
            if x.get('file'):
                cmd += ['-i', x['file']]
            else:
                cmd += ['-f', 'lavfi', '-t', '%.6f' % float(Fraction(x['frames']) / x['rate']), '-i',
                        'anullsrc=r=48000:cl=%dc' % n_out]
        k += len(reels)
    sub_in = k
    for t, srt, ass in subs:
        cmd += ['-i', srt]
    k += len(subs)
    cmd += ['-i', meta]
    if n_out:
        cmd += ['-filter_complex', audio_graph(reels, n_out, 1)]
    cmd += ['-map', '0:v:0']
    if n_out:
        cmd += ['-map', '[aout]']
    for i in range(len(subs)):
        cmd += ['-map', '%d:s:0' % (sub_in + i)]
    cmd += ['-map_metadata', str(k), '-map_chapters', str(k), '-c:v', 'copy', '-c:a', 'pcm_s24le', '-c:s', 'srt']
    lang = audio_language(cpl, {'groups': reels[0].get('groups') if reels else []}, rules)
    if n_out:
        cmd += ['-metadata:s:a:0', 'title=%s' % labels_title(labels), '-disposition:a:0', 'default']
        if lang['language']:
            cmd += ['-metadata:s:a:0', 'language=%s' % tracks_mkv_language(lang['language'], rules)]
    for i, (t, srt, ass) in enumerate(subs):
        cmd += ['-metadata:s:s:%d' % i, 'language=%s' % tracks_mkv_language(t['language'], rules),
                '-metadata:s:s:%d' % i, 'title=%s' % ('Closed captions (DCP)' if t['kind'] == 'caption' else
                                                      'Subtitles (DCP)'),
                '-disposition:s:%d' % i, 'hearing_impaired' if t['kind'] == 'caption' else '0']
    cmd += ['-metadata', 'comment=Converted from the DCP %s (CPL %s) by tools/media/dcp.py' % (cpl.title, cpl.id),
            '-f', 'matroska', out + '.part']
    progress.say('Joining %d parts, the sound of %d reel(s) and %d subtitle track(s) ...' % (
        len(chunks), len(reels), len(subs)))
    total_us = int(float(Fraction(frames_total) / rate) * 1e6)
    progress.start('join', max(1, total_us // 1000000), 'seconds', out)
    with open(os.path.join(work, 'join.log'), 'wb') as el:
        p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=el)
        for line in p.stdout:
            if line.startswith(b'out_time_us='):
                try:
                    progress.update(int(line.split(b'=')[1]) // 1000000)
                except ValueError:
                    pass
        p.wait()
    if p.returncode:
        err = open(os.path.join(work, 'join.log'), 'rb').read().decode('utf-8', 'replace')[-800:]
        raise DcpError(EXIT_PROBLEMS, 'joining the parts failed: %s' % err.strip())
    os.replace(out + '.part', out)
    # Self-check: frames, sound length.
    res = self_check(ffprobe, out, frames_total, rate, n_out, len(subs))
    tj = write_tracks_json(out, cpl, rules, a, reels, labels, st, enc, white_why, res, ffprobe, ffmpeg, progress)
    write_film_meta(out, tj, cpl, rules, a, ffmpeg, ffprobe, progress)
    if not a.keep_work and not res['problems']:
        shutil.rmtree(work, ignore_errors=True)
    return {'out': out, 'tracks_json': tj, 'subtitles': [{'srt': s, 'ass': x, 'language': t['language'],
                                                          'kind': t['kind'], 'cues': len(t['cues'])} for t, s, x in subs],
            'check': res, 'encoder': enc[0], 'size': os.path.getsize(out), 'frames': frames_total,
            'width': ow, 'height': oh, 'channels': n_out, 'labels': labels}


def self_check(ffprobe, out, frames, rate, channels, subs):
    info = ffprobe_json(ffprobe, out)
    problems = []
    v = first_stream(info, 'video') or {}
    a = first_stream(info, 'audio')
    got = count_frames(ffprobe, out)
    if got != frames:
        problems.append('the copy has %d frames, the DCP %d' % (got, frames))
    want_s = float(Fraction(frames) / rate)
    if channels:
        if not a or a.get('channels') != channels:
            problems.append('the copy has %s sound channels, %d wanted' % (a.get('channels') if a else 'no', channels))
        else:
            # PCM s24le: the samples are the packet bytes / (3 x channels), exactly (Matroska's timestamps are ms).
            r = subprocess.run([ffprobe, '-v', 'error', '-select_streams', 'a:0', '-show_entries', 'packet=size',
                                '-of', 'csv=p=0', out], capture_output=True)
            samples = sum(int(x) for x in r.stdout.decode().split() if x.strip().isdigit()) // (3 * channels)
            want = int(Fraction(frames) * 48000 / rate)
            if samples != want:
                problems.append('the sound has %d samples (%.4f s), the picture %d frames = %d samples (%.4f s)' % (
                    samples, samples / 48000.0, frames, want, want_s))
    ns = len([s for s in info.get('streams', []) if s.get('codec_type') == 'subtitle'])
    if ns != subs:
        problems.append('%d subtitle tracks in the copy, %d wanted' % (ns, subs))
    return {'frames': got, 'width': v.get('width'), 'height': v.get('height'), 'codec': v.get('codec_name'),
            'pix_fmt': v.get('pix_fmt'), 'problems': problems}


def write_tracks_json(out, cpl, rules, a, reels, labels, st, enc, white_why, res, ffprobe, ffmpeg, progress):
    """<copy>.tracks.json: the recogniser's plan of the copy (the cinema channels read from the track title),
    with the DCP's facts under 'dcp' (an addition to inclusia.film-tracks/1)."""
    import tracks
    path = os.path.splitext(out)[0] + '.tracks.json'
    log = (lambda m: None)
    rec = tracks.Recogniser(rules, ffprobe, ffmpeg, a.sound, True, log)
    res_r = rec.recognise(out, [], [], False)
    hall = None
    if a.hall:
        hall, _ = rules.language(a.hall)
    plan = tracks.make_plan(res_r, rules, a.channels, {}, False, False, None, a.layout, hall, False, True,
                            a.venue, None, {})
    plan['dcp'] = {
        'cpl': cpl.id, 'title': cpl.title, 'standard': cpl.standard, 'kind': cpl.kind, 'isdcf': cpl.isdcf,
        'reels': [{'n': x['reel'], 'frames': x['frames'], 'sound': os.path.basename(x['file']) if x.get('file') else None,
                   'labels': x.get('labels'), 'labels_how': x.get('how')} for x in reels],
        'channels': labels, 'edit_rate': str(cpl.edit_rate()), 'white': st.white, 'white_why': white_why,
        'lut': st.lut, 'encoder': enc[0], 'bitrate_mbit': st.bitrate, 'lowres': st.lowres, 'check': res['problems'],
        'about': 'converted once by tools/media/dcp.py (ADR-0027 point 4); the sound track title lists the DCP '
                 'channels in their ISDCF positions (HI on 7, VI-N on 8)'}
    with open(path, 'w', encoding='utf-8') as f:
        json.dump(plan, f, ensure_ascii=False, indent=1)
    progress.say('tracks.json: %s (%s)' % (path, 'every Auracast broadcast decided' if plan.get('ok') else
                                           'not every broadcast decided: the Show Player asks the operator'))
    return path


def write_film_meta(out, tracks_json, cpl, rules, a, ffmpeg, ffprobe, progress):
    """The copy's film-level tags (film_meta.py): the title (the CPL's full title, else the ISDCF name's), content kind,
    rating, distributor, burned-in subtitles, the CPL; --film-meta FILM.json / NFO / programme CSV adds and wins."""
    import film_meta
    f = film_facts(cpl)
    meta = {}
    if getattr(a, 'film_meta', None) and a.film_meta != 'none':
        meta = film_meta.resolve(a.film_meta, out, a.dcp, getattr(a, 'film_meta_row', None), rules)
    if not (meta.get('title') or meta.get('original_title')):
        meta['title'] = f.get('full_title') or film_meta.tracks.film_name(cpl.title or os.path.basename(a.dcp), rules)['title']
        meta.setdefault('_from', 'the DCP (CPL %s)' % ('FullContentTitleText' if f.get('full_title') else 'ContentTitleText'))
    if f.get('content_kind') and not meta.get('content_type'):
        meta['content_type'] = f['content_kind'].capitalize()
    if f.get('rating') and f['rating'].get('label') and not meta.get('rating'):
        meta['rating'] = f['rating']['label']
    if f.get('distributor') and not meta.get('distributor'):
        meta['distributor'] = f['distributor']
    extra = [('_INCLUSIA_DCP_CPL', cpl.id), ('_INCLUSIA_DCP_TITLE', cpl.title)]
    if f.get('content_kind'):
        extra.append(('_INCLUSIA_CONTENT_KIND', f['content_kind']))
    if f.get('release_territory'):
        extra.append(('_INCLUSIA_TERRITORY', f['release_territory']))
    if f.get('burned_in_subtitles'):
        extra.append(('_INCLUSIA_BURNED_IN_SUBTITLES', f['burned_in_subtitles']['language']))
    try:
        film_meta.apply(out, meta, ffmpeg, ffprobe, rules, a.dcp, tracks_json, extra, 'dcp.py', log=progress.say)
    except film_meta.MetaError as e:
        progress.say('film metadata not written: %s' % e)


# ---- colour check -------------------------------------------------------------------------------------

def _lab(rgb):
    """Rec.709 R'G'B' 0..1 -> CIE L*a*b* (D65)."""
    lin = [bt709_inverse_oetf(c) for c in rgb]
    x, y, z = _mulv(rgb_to_xyz_matrix(), lin)
    wx, wy, wz = _xyz(WHITES['d65'])

    def f(t):
        return t ** (1 / 3.0) if t > (6 / 29.0) ** 3 else t / (3 * (6 / 29.0) ** 2) + 4 / 29.0
    fx, fy, fz = f(x / wx), f(y / wy), f(z / wz)
    return 116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz)


def delta_e2000(lab1, lab2):
    L1, a1, b1 = lab1
    L2, a2, b2 = lab2
    C1, C2 = math.hypot(a1, b1), math.hypot(a2, b2)
    Cb = (C1 + C2) / 2
    G = 0.5 * (1 - math.sqrt(Cb ** 7 / (Cb ** 7 + 25 ** 7)))
    a1p, a2p = (1 + G) * a1, (1 + G) * a2
    C1p, C2p = math.hypot(a1p, b1), math.hypot(a2p, b2)
    h1p = math.degrees(math.atan2(b1, a1p)) % 360
    h2p = math.degrees(math.atan2(b2, a2p)) % 360
    dLp, dCp = L2 - L1, C2p - C1p
    dh = h2p - h1p
    if C1p * C2p == 0:
        dh = 0
    elif dh > 180:
        dh -= 360
    elif dh < -180:
        dh += 360
    dHp = 2 * math.sqrt(C1p * C2p) * math.sin(math.radians(dh / 2))
    Lbp, Cbp = (L1 + L2) / 2, (C1p + C2p) / 2
    if C1p * C2p == 0:
        hbp = h1p + h2p
    elif abs(h1p - h2p) <= 180:
        hbp = (h1p + h2p) / 2
    else:
        hbp = (h1p + h2p + 360) / 2 if h1p + h2p < 360 else (h1p + h2p - 360) / 2
    T = (1 - 0.17 * math.cos(math.radians(hbp - 30)) + 0.24 * math.cos(math.radians(2 * hbp)) +
         0.32 * math.cos(math.radians(3 * hbp + 6)) - 0.20 * math.cos(math.radians(4 * hbp - 63)))
    dth = 30 * math.exp(-((hbp - 275) / 25) ** 2)
    Rc = 2 * math.sqrt(Cbp ** 7 / (Cbp ** 7 + 25 ** 7))
    Sl = 1 + 0.015 * (Lbp - 50) ** 2 / math.sqrt(20 + (Lbp - 50) ** 2)
    Sc, Sh = 1 + 0.045 * Cbp, 1 + 0.015 * Cbp * T
    Rt = -math.sin(math.radians(2 * dth)) * Rc
    return math.sqrt((dLp / Sl) ** 2 + (dCp / Sc) ** 2 + (dHp / Sh) ** 2 + Rt * (dCp / Sc) * (dHp / Sh))


def read_rgb48(ffmpeg, path, w, h, extra_vf='', frame=0, yuv_input=False):
    """One frame of a file as Rec.709 R'G'B' 16-bit (rgb48le) at w x h."""
    vf = 'scale=w=%d:h=%d:flags=area%s,format=rgb48le' % (
        w, h, ':in_color_matrix=bt709:in_range=tv' if yuv_input else '')
    if extra_vf:
        vf = extra_vf + ',' + vf
    cmd = [ffmpeg, '-v', 'error', '-nostdin', '-i', path, '-vf', 'select=gte(n\\,%d)' % frame + ',' + vf,
           '-frames:v', '1', '-f', 'rawvideo', '-']
    r = subprocess.run(cmd, capture_output=True)
    if r.returncode or len(r.stdout) != w * h * 6:
        raise DcpError(EXIT_PROBLEMS, 'could not read a frame of %s: %s' % (path, r.stderr.decode('utf-8', 'replace')[-300:]))
    return struct.unpack('<%dH' % (w * h * 3), r.stdout)


def patch_stats(ref, got, w, h, grid=(16, 9), limit=None):
    """Compare uniform patches: the frame split into grid cells, each cell's centre half compared where the
    reference is uniform (all pixels within 1 %). Returns [{'cell', 'ref', 'got', 'de2000', 'max_code10'}]."""
    gx, gy = grid
    out = []
    for cy in range(gy):
        for cx in range(gx):
            x0, x1 = int((cx + 0.25) * w / gx), int((cx + 0.75) * w / gx)
            y0, y1 = int((cy + 0.25) * h / gy), int((cy + 0.75) * h / gy)
            rs, gs, mn, mx = [0.0] * 3, [0.0] * 3, [65535] * 3, [0] * 3
            n = 0
            for y in range(y0, y1):
                for x in range(x0, x1):
                    i = (y * w + x) * 3
                    for c in range(3):
                        v = ref[i + c]
                        rs[c] += v
                        gs[c] += got[i + c]
                        mn[c], mx[c] = min(mn[c], v), max(mx[c], v)
                    n += 1
            if not n or any(mx[c] - mn[c] > 655 for c in range(3)):
                continue
            rr = [rs[c] / n / 65535.0 for c in range(3)]
            gg = [gs[c] / n / 65535.0 for c in range(3)]
            out.append({'cell': (cx, cy), 'ref': [round(v * 1023, 1) for v in rr], 'got': [round(v * 1023, 1) for v in gg],
                        'de2000': round(delta_e2000(_lab(rr), _lab(gg)), 3),
                        'max_code10': round(max(abs(rr[c] - gg[c]) for c in range(3)) * 1023, 2)})
    return out


def colour_check(a, ffmpeg, ffprobe, rules, progress):
    """Convert a few frames of a colour-bar DCP with the show settings and compare the copy with the image it
    was made from (the reference: the PNG/TIFF given to DCP-o-matic): delta E 2000 and 10-bit code errors of
    every uniform patch."""
    pkg, cpl, missing = open_dcp(a.dcp, a.cpl, a.ov)
    work = os.path.join(a.work or os.path.join(os.environ.get('TEMP') or HERE, 'dcp-colour-check'))
    os.makedirs(work, exist_ok=True)
    out = os.path.join(work, 'colour-check.mkv')

    class A:
        pass
    o = A()
    for k, v in vars(a).items():
        setattr(o, k, v)
    o.out, o.restart, o.keep_work, o.hash, o.sound = out, True, False, False, 'off'
    o.chunk_seconds = 3600
    r = convert(o, ffmpeg, ffprobe, rules, progress)
    w, h = r['width'], r['height']
    ref = read_rgb48(ffmpeg, a.reference, w, h)
    got = read_rgb48(ffmpeg, out, w, h, frame=min(a.frame, max(0, r['frames'] - 1)), yuv_input=True)
    ps = patch_stats(ref, got, w, h)
    if not ps:
        raise DcpError(EXIT_PROBLEMS, 'no uniform patches found in the reference image')
    worst = max(ps, key=lambda p: p['de2000'])
    res = {'patches': len(ps), 'mean_de2000': round(sum(p['de2000'] for p in ps) / len(ps), 3),
           'max_de2000': worst['de2000'], 'worst': worst, 'max_code10': max(p['max_code10'] for p in ps),
           'white': r and choose_white(cpl, a.white)[0], 'lut': a.lut, 'encoder': r['encoder'], 'details': ps}
    res['verdict'] = ('good (delta E 2000 below 1: no visible difference)' if res['max_de2000'] < 1 else
                      'acceptable (delta E 2000 below 2.3, a just noticeable difference)' if res['max_de2000'] < 2.3 else
                      'LARGE: try the other --white, or a 3D LUT (--lut FILE.cube; make-lut writes ours to compare)')
    return res


# ---- main ---------------------------------------------------------------------------------------------

def _add_common(p):
    p.add_argument('dcp', help='the DCP folder (with the ASSETMAP)')
    p.add_argument('--cpl', help='the CPL to use (its id or a part of its title) when there are several')
    p.add_argument('--ov', action='append', default=[], help="a folder with the VF's original version (OV)")
    p.add_argument('--json', action='store_true')
    p.add_argument('--progress', choices=['text', 'json'], default='text')


def _add_convert(p):
    p.add_argument('--out', help='the copy (default <the DCP folder\'s parent>\\<CPL title>.mkv)')
    p.add_argument('--codec', choices=['auto', 'hevc', 'h264'], default='auto',
                   help='auto: HEVC Main10 (hardware first, else libx265), else H.264 High')
    p.add_argument('--encoder', help='a given encoder: hevc_qsv, hevc_nvenc, hevc_amf, libx265, h264_qsv, '
                                     'h264_nvenc, h264_amf, libx264')
    p.add_argument('--bitrate', type=float, default=40.0, help='Mbit/s (default 40; ADR-0027: 30-50)')
    p.add_argument('--maxrate', type=float, default=50.0, help='Mbit/s peak (default 50)')
    p.add_argument('--preset', default='superfast', help="libx265 / libx264 preset (default superfast: at 40 Mbit/s "
                                                        "every preset gives the same picture, measured; medium is 4x slower)")
    p.add_argument('--width', type=int, default=1920, help='the copy\'s width, the height keeps the aspect (1920)')
    p.add_argument('--lowres', default='auto', choices=['auto', '0', '1', '2'],
                   help='decode at 1/2^N size (auto: 1 for 4K, else 0)')
    p.add_argument('--white', choices=['auto', 'd65', 'dci'], default='auto',
                   help="the DCP's white: dci = adapt the DCI white to D65 (Bradford), d65 = none; auto by the creator")
    p.add_argument('--lut', help="a 3D LUT (.cube) from X'Y'Z' to Rec.709 instead of the built-in transform")
    p.add_argument('--no-crop', action='store_true', help="keep the DCP's container (do not crop to the active area)")
    p.add_argument('--no-hash', dest='hash', action='store_false', help='do not check the PKL hashes first')
    p.add_argument('--chunk-seconds', type=float, default=60.0, help='the parts a conversion resumes from (60 s)')
    p.add_argument('--restart', action='store_true', help='throw away an interrupted conversion and start again')
    p.add_argument('--keep-work', action='store_true', help='keep the parts after the copy is made')
    p.add_argument('--sound', choices=['auto', 'on', 'off'], default='auto', help="tracks.json: the recogniser's "
                                                                                  'sound analysis')
    p.add_argument('--channels', type=int, choices=[4, 8, 16], default=8, help='tracks.json: the card (8)')
    p.add_argument('--layout', choices=['pairs', 'mono8', 'mono16'], help='tracks.json: the USB layout')
    p.add_argument('--hall', help="tracks.json: the hall's language (ISO 639-2)")
    p.add_argument('--venue', help="tracks.json: the Broadcast Names' first word")
    p.add_argument('--film-meta', help='film-level tags: a FILM.json, an NFO or a programme CSV (film_meta.py); the '
                                       "DCP's own title, kind, rating and distributor are written anyway")
    p.add_argument('--film-meta-row', type=int, help='the programme CSV row')


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split('\n\n')[0], formatter_class=argparse.RawDescriptionHelpFormatter,
                                 epilog=__doc__.split('\n\n', 1)[1])
    sub = ap.add_subparsers(dest='command')
    p = sub.add_parser('info', help='what is in a DCP')
    _add_common(p)
    p.add_argument('--estimate', action='store_true', help='measure how long a conversion takes on this computer')
    _add_convert(p)
    p = sub.add_parser('check', help='every file there, the PKL hashes')
    _add_common(p)
    p.add_argument('--no-hash', dest='hash', action='store_false')
    p = sub.add_parser('subtitles', help='SRT and ASS files of the subtitles and closed captions')
    _add_common(p)
    p.add_argument('--out', help='the folder (default next to the DCP)')
    p.add_argument('--width', type=int, default=1920)
    p = sub.add_parser('convert', help='the show copy')
    _add_common(p)
    _add_convert(p)
    p = sub.add_parser('make-lut', help='the colour transform as a .cube 3D LUT')
    p.add_argument('--out', required=True)
    p.add_argument('--white', choices=['d65', 'dci'], default='d65')
    p.add_argument('--size', type=int, default=65)
    p = sub.add_parser('colour-check', help='a colour-bar DCP against the image it was made from')
    _add_common(p)
    _add_convert(p)
    p.add_argument('--reference', required=True, help='the image the DCP was made from (PNG, TIFF ...)')
    p.add_argument('--frame', type=int, default=0)
    p.add_argument('--work', help='where the test copy is made (default %%TEMP%%\\dcp-colour-check)')
    a = ap.parse_args(argv)
    if not a.command:
        ap.print_help()
        return EXIT_USAGE
    if a.command == 'make-lut':
        write_cube(a.out, a.white, a.size)
        print('%s: %d^3 LUT, X\'Y\'Z\' (white %s) to Rec.709' % (a.out, a.size, a.white.upper()))
        return EXIT_OK
    import tracks
    rules = tracks.Rules()
    ffmpeg, ffprobe = sound.find_ffmpeg('ffmpeg'), sound.find_ffmpeg('ffprobe')
    progress = Progress(a.progress)
    if not ffmpeg or not ffprobe:
        progress.event('error', code=EXIT_USAGE, message='ffmpeg / ffprobe not found')
        print('ffmpeg / ffprobe not found', file=sys.stderr)
        return EXIT_USAGE
    try:
        if a.command == 'info':
            d, pkg, cpl = info(a.dcp, a.cpl, a.ov, ffprobe, rules)
            if a.estimate and not d['missing'] and not d['picture'].get('stereoscopic'):
                w = d['picture']['width'] or 0
                lowres = (1 if w > 2048 else 0) if a.lowres == 'auto' else int(a.lowres)
                enc, why = choose_encoder(ffmpeg, a.codec, a.encoder)
                fps = estimate(cpl, ffmpeg, ffprobe, a, enc, choose_white(cpl, a.white)[0], lowres, rules)
                ch = len((d['sound'] or {}).get('labels') or [])
                size, secs = copy_size(cpl, ch, a.bitrate)
                total_bytes = sum(os.path.getsize(x.path) for x in cpl.all_assets() if x.path and os.path.exists(x.path))
                hash_s = total_bytes / 150e6
                d['estimate'] = {'fps': round(fps or 0, 2), 'encoder': enc[0], 'bytes': size,
                                 'seconds': round((d['frames'] / fps if fps else 0) + hash_s + secs / 200.0),
                                 'hash_seconds': round(hash_s), 'film_seconds': secs,
                                 'what': '%s %g Mbit/s + PCM %d ch' % ('HEVC' if enc[1] == 'hevc' else 'H.264',
                                                                         a.bitrate, ch), 'alternative': None}
                # HEVC in software only: also measure a hardware H.264 encoder (often 3x quicker).
                if enc[0] == 'libx265' and a.codec == 'auto' and not a.encoder:
                    alt = next((e for e in H264_ENCODERS[:3] if encoder_works(ffmpeg, e)), None)
                    if alt:
                        f2 = estimate(cpl, ffmpeg, ffprobe, a, alt, choose_white(cpl, a.white)[0], lowres, rules)
                        if f2:
                            d['estimate']['alternative'] = {
                                'codec': 'h264', 'encoder': alt[0], 'fps': round(f2, 2), 'option': '--codec h264',
                                'seconds': round(d['frames'] / f2 + hash_s + secs / 200.0)}
            if a.json:
                print(json.dumps(d, ensure_ascii=False, indent=1, default=str))
            else:
                print(describe(d))
            return EXIT_OK
        if a.command == 'check':
            problems, notes, d = check(a.dcp, a.cpl, a.ov, a.hash, progress, ffprobe, rules)
            if a.json:
                print(json.dumps({'problems': problems, 'notes': notes, 'info': d}, ensure_ascii=False, indent=1,
                                 default=str))
            else:
                print(describe(d))
                for n in notes:
                    print('  ' + n)
                print('\n'.join(['PROBLEM: ' + p for p in problems]) if problems else
                      'OK: every file is there%s.' % (' and matches its PKL hash' if a.hash else ''))
            if a.progress == 'json':
                progress.event('done', ok=not problems, problems=problems)
            return EXIT_PROBLEMS if problems else EXIT_OK
        if a.command == 'subtitles':
            pkg, cpl, missing = open_dcp(a.dcp, a.cpl, a.ov, need_files=False)
            rate = cpl.edit_rate()
            p0 = (cpl.reels[0].get('picture') if cpl.reels else None)
            st = first_stream(ffprobe_json(ffprobe, p0.path), 'video') if p0 and p0.path else None
            w, h = (st['width'], st['height']) if st else (1998, 1080)
            ow, oh = a.width, even(a.width * h / float(w))
            outd = a.out or os.path.join(os.path.dirname(os.path.abspath(a.dcp)),
                                         os.path.splitext(os.path.basename(default_output(a.dcp, cpl)))[0] + '.dcp-subtitles')
            subs = write_subtitles(cpl, rules, outd, os.path.splitext(os.path.basename(default_output(a.dcp, cpl)))[0],
                                   ow, oh, progress)
            res = [{'kind': t['kind'], 'language': t['language'], 'cues': len(t['cues']), 'srt': s, 'ass': x}
                   for t, s, x in subs]
            if a.json:
                print(json.dumps(res, ensure_ascii=False, indent=1))
            else:
                for r in res:
                    print('%s (%s): %d cues -> %s, %s' % (r['kind'], r['language'], r['cues'], r['srt'], r['ass']))
                if not res:
                    print('no text subtitles in this DCP')
            return EXIT_OK
        if a.command == 'convert':
            r = convert(a, ffmpeg, ffprobe, rules, progress)
            if a.progress == 'json':
                progress.event('done', **{k: v for k, v in r.items() if k != 'check'}, problems=r['check']['problems'])
            elif a.json:
                print(json.dumps(r, ensure_ascii=False, indent=1, default=str))
            else:
                print('%s: %s, %dx%d %s (%s), %d frames, %d sound channel(s) (%s), %d subtitle track(s)' % (
                    'MADE' if not r['check']['problems'] else 'MADE WITH PROBLEMS', r['out'], r['width'], r['height'],
                    r['check']['codec'], human_bytes(r['size']), r['frames'], r['channels'], ' '.join(r['labels']),
                    len(r['subtitles'])))
                for pr in r['check']['problems']:
                    print('PROBLEM: ' + pr)
            return EXIT_PROBLEMS if r['check']['problems'] else EXIT_OK
        if a.command == 'colour-check':
            r = colour_check(a, ffmpeg, ffprobe, rules, progress)
            if a.json:
                print(json.dumps(r, ensure_ascii=False, indent=1))
            else:
                print('colour check: %d patches, delta E 2000 mean %.2f, max %.2f (cell %s: reference %s, copy %s in '
                      '10-bit codes), largest code error %.1f (10-bit): %s' % (
                          r['patches'], r['mean_de2000'], r['max_de2000'], r['worst']['cell'], r['worst']['ref'],
                          r['worst']['got'], r['max_code10'], r['verdict']))
            return EXIT_OK if r['max_de2000'] < 2.3 else EXIT_PROBLEMS
    except DcpError as e:
        progress.event('error', code=e.code, message=e.message)
        print(('ENCRYPTED: ' if e.code == EXIT_ENCRYPTED else 'ERROR: ') + e.message, file=sys.stderr)
        return e.code
    except KeyboardInterrupt:
        progress.event('error', code=EXIT_INTERRUPTED, message='interrupted: run the same command again to resume')
        print('interrupted: run the same command again to resume (the parts made so far are kept)', file=sys.stderr)
        return EXIT_INTERRUPTED
    return EXIT_USAGE


if __name__ == '__main__':
    sys.exit(main())
