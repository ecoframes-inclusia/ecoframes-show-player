# SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
# SPDX-License-Identifier: MIT

"""Spoken subtitles: a voice reads a film's translated subtitles over the film (media part, EcoFrames Inclusia;
ADR-0026 point 3, the pre-rendered "spoken subtitles" version).

Before the show, a text-to-speech voice reads the subtitles' dialogue (no sound tags, music or speaker names). Cues
that continue one sentence are read as one line; each line is fitted into its cue (using up to 0.3 s of free time
before and after it; then spoken faster, up to the engine's measured maximum; then into the gap before the next line;
shortened step by step only then, never dropping a name, a number or a negation; every line that did not fit is
reported). The film's mix (its original version, or the one chosen) is lowered about 10 dB while words sound (from the
speech's envelope, with holds that keep it from pumping), further under lines over loud passages; the voice sits 3 LU
over the film's own dialogue loudness. The result is one more audio version, role "spoken" (rules 1.6; "EL - SUB"), that
prepare_film -SpokenSubs puts into the remux or the master like any version.

  python spoken_subs.py voices                                              the engines and voices here
  python spoken_subs.py text SUBS.srt [--language ell]                      what would be read, cue by cue
  python spoken_subs.py render FILM --subs SUBS.srt --voice onecore[/NAME] [--out OUT.mka] [--report R.json]
  python spoken_subs.py sample FILM --subs SUBS.srt --voice V [--voice V2]... [--start S] [--seconds 60]
                                                                            60 s listening samples, one per voice

--subs takes SRT, WebVTT or ASS (text), or --sub-stream N an embedded text track of FILM. --language is the
subtitles' language (ISO 639-2/3; default: from the file name, else from the text). Voices (--voice ENGINE[/VOICE]):
  onecore[/Microsoft Stefanos]   Windows OneCore voices, offline (tts_onecore.ps1; Greek: Microsoft Stefanos)
  piper[/el_GR-rapunzelina-medium]  Piper, offline neural (CPU), in its own Python (AURACAST_TTS_PYTHON, tts_local.py)
  kokoro[/bf_emma]               Kokoro-82M, offline neural (CPU), English only, same Python as Piper
  chatterbox[/REFERENCE.wav]     Chatterbox Multilingual (MIT), offline, in a Python of its own named by
                                 AURACAST_CHATTERBOX_PYTHON (tts_chatterbox.py says how to install it)
  azure/el-GR-NestorasNeural     Azure Speech (cloud, at preparation time only): AZURE_SPEECH_KEY + AZURE_SPEECH_REGION
                                 or %APPDATA%\\Inclusia\\tts.json {"azure": {"key": "..", "region": ".."}}
  google/el-GR-Wavenet-B         Google Cloud Text-to-Speech: GOOGLE_TTS_KEY or tts.json {"google": {"key": ".."}}
  tone                           a test voice (a tone as long as the text): for tests and dry runs
The bed: --bed-stream N (FILM's audio stream N), default the recogniser's original version. --duck-db 10,
--voice-over-dialogue 3 (or a fixed --voice-lufs), --min-over 10, --max-duck 18, --max-rate (the engine's).
Output: OUT.mka (default <film>.spoken.<lang>.mka): FLAC 24-bit stereo, the voice in both channels (the P4's
(L+R)/2 keeps its level), tagged with the language and a title in that language
("Εκφωνημένοι υπότιτλοι") that tracks.py reads as the role spoken. Exit codes: 0 made, 1 failed, 2 usage,
3 no voice for the language. Python 3.8+ standard library plus ffmpeg/ffprobe.
"""
import argparse
import array
import base64
import json
import math
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
import wave

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import sound  # noqa: E402
import tracks  # noqa: E402

SR = 48000
EXIT_OK, EXIT_FAILED, EXIT_USAGE, EXIT_NO_VOICE = 0, 1, 2, 3
FADE_DOWN, FADE_UP, MIN_UP = 0.15, 0.40, 0.40        # seconds: the bed's fades, the least time it comes back up for
HOLD_GAP = FADE_DOWN + FADE_UP + MIN_UP              # gaps between words the bed stays down through
GAP_MARGIN = 0.05                                     # seconds kept free before the next cue
LEAD, TAIL = 0.30, 0.30          # seconds a line may start before its cue / end after it at 1.0x, when that time is free
JOIN_GAP, JOIN_MAX, JOIN_CUES = 0.5, 12.0, 3          # cues of one sentence read as one: gap, longest span, cues
VOICE_RANGE = (-30.0, -20.0)                          # LUFS: the voice follows the film's dialogue within these
LANG_REGION = {'ell': 'el-GR', 'eng': 'en-GB', 'fra': 'fr-FR', 'deu': 'de-DE', 'spa': 'es-ES', 'ita': 'it-IT',
               'por': 'pt-PT', 'nld': 'nl-NL', 'swe': 'sv-SE', 'fin': 'fi-FI', 'dan': 'da-DK', 'nor': 'nb-NO',
               'tur': 'tr-TR', 'pol': 'pl-PL', 'ron': 'ro-RO', 'bul': 'bg-BG', 'rus': 'ru-RU', 'ukr': 'uk-UA',
               'ara': 'ar-SA', 'heb': 'he-IL', 'zho': 'zh-CN', 'jpn': 'ja-JP', 'kor': 'ko-KR', 'hin': 'hi-IN'}
FILLERS = {'ell': ['λοιπόν', 'ε', 'εεε', 'α', 'ω', 'μμ', 'χμ', 'βασικά', 'δηλαδή'],
           'eng': ['well', 'oh', 'uh', 'um', 'er', 'hmm', 'so', 'okay', 'ok', 'like', 'you know'],
           'fra': ['euh', 'ben', 'bon', 'alors', 'oh'], 'deu': ['äh', 'ähm', 'also', 'na', 'oh'],
           'spa': ['eh', 'bueno', 'pues', 'oh'], 'ita': ['ehm', 'beh', 'allora', 'oh'], 'por': ['é', 'bem', 'pois', 'oh']}


class SpokenError(Exception):
    def __init__(self, code, message):
        Exception.__init__(self, message)
        self.code = code
        self.message = message


# ---- reading and cleaning the subtitles -------------------------------------------------------------------------

SPEAKER_RX = re.compile(r'^\s*[-\u2013\u2014]?\s*([A-Z\u0391-\u03a9\u0386-\u038f\u00c0-\u00de][A-Z\u0391-\u03a9\u0386-\u038f'
                        r'\u00c0-\u00de0-9 .\'\-]{0,30}):(?:\s+|$)')
SOUND_RX = re.compile(r'\[[^\]]*\]|\([^)]*\)|\uff3b[^\uff3d]*\uff3d')
MUSIC_RX = re.compile(r'[\u266a\u266b\u266c\u2669#]')


def clean_cue(lines):
    """(text to read, kind, removed) of one cue: kind 'dialogue', 'sound' (only a sound description), 'music'
    (only a song or music notes) or 'speaker' (only a speaker label); removed lists what was taken out."""
    removed = []
    out = []
    music_only = True
    for ln in lines:
        x = re.sub(r'<[^>]+>|\{[^}]*\}', '', ln).replace('\\N', ' ').strip()
        if not x:
            continue
        if MUSIC_RX.search(x):
            removed.append('music: %s' % x)
            continue
        music_only = False
        for m in SOUND_RX.findall(x):
            removed.append('sound: %s' % m)
        x = SOUND_RX.sub(' ', x)
        m = SPEAKER_RX.match(x)
        if m and m.group(1).strip() and m.group(1).upper() == m.group(1):
            removed.append('speaker: %s' % m.group(1).strip())
            x = x[m.end():]
        x = re.sub(r'^\s*[-\u2013\u2014]+\s*', '', x)          # a dialogue dash
        x = re.sub(r'\s+', ' ', x)
        x = re.sub(r'\s+([.,;:!?\u037e])', r'\1', x).strip(' -')
        if x and re.search(r'\w', x):
            out.append(x)
    text = ' '.join(out).strip()
    if text:
        return text, 'dialogue', removed
    if any(r.startswith('music') for r in removed) and music_only:
        return '', 'music', removed
    if any(r.startswith('speaker') for r in removed) and not any(r.startswith('sound') for r in removed):
        return '', 'speaker', removed
    return '', 'sound', removed


VOICE_TAG = re.compile(r'<v(?:\.[^ >]*)?\s+([^>]+)>')
NAME_BRACKET = re.compile(r'^\s*[-\u2013\u2014]?\s*[\[(]([^\])]{2,40})[\])]\s*(?=\S)')


def cue_speaker(raw_lines, removed):
    """The speaker a cue names, else None: a WebVTT voice (<v Maria>), a speaker label in capitals (MARIA:, kept by
    clean_cue in removed) or a name in brackets before the words, in Title Case ('[Βένια Σταυροπούλου] Καφές.';
    an ALL CAPS or small-letter bracket is a sound)."""
    for ln in raw_lines:
        m = VOICE_TAG.search(ln)
        if m:
            return m.group(1).strip()
    for r in removed:
        if r.startswith('speaker: '):
            return r[len('speaker: '):].strip()
    for ln in raw_lines:
        m = NAME_BRACKET.match(re.sub(r'<(?!v[ .])[^>]+>|\{[^}]*\}', '', ln))
        if m:
            name = m.group(1).strip()
            words = [w for w in name.split() if len(w) >= 3]
            if words and all(w[0].isupper() for w in words) and any(ch.islower() for ch in name):
                return name
    return None


def read_cues(ffmpeg, path, stream=None):
    text, utf8 = tracks.read_subtitle_text(ffmpeg, path, stream)
    if text is None:
        raise SpokenError(EXIT_USAGE, '%s: no text subtitles there (image subtitles need OCR first)' % path)
    cues = []
    raw = sorted(tracks.parse_cues(text, keep_tags=True), key=lambda c: (c[0], c[1]))
    for k, (s, e, lines) in enumerate(sorted(tracks.parse_cues(text), key=lambda c: (c[0], c[1]))):
        t, kind, removed = clean_cue(lines)
        c = {'n': k + 1, 'start': s, 'end': e, 'lines': lines, 'text': t, 'kind': kind, 'removed': removed}
        who = cue_speaker(raw[k][2] if k < len(raw) else lines, removed)
        if who:
            c['speaker'] = who
        cues.append(c)
    if not cues:
        raise SpokenError(EXIT_USAGE, '%s: no cues' % path)
    return cues


def speakers_from_words(cues, path):
    """The speaker of each cue from a transcript's words (a JSON list of {word, start, end, speaker, speaker_name}, our
    .words.json): the one whose words take most of the cue's time; a .speakers.json next to it gives names
    and genders ({map: {id: name}, details: {id: {gender}}}). Returns {speaker name: details} and sets c['speaker']."""
    with open(path, encoding='utf-8') as f:
        words = json.load(f)
    if isinstance(words, dict):
        words = words.get('words') or []
    info = {}
    side = re.sub(r'\.words\.json$', '.speakers.json', path)
    if side != path and os.path.exists(side):
        with open(side, encoding='utf-8') as f:
            sp = json.load(f)
        for k, name in (sp.get('map') or {}).items():
            info[name] = (sp.get('details') or {}).get(k, {})
    words = sorted(words, key=lambda w: w['start'])
    starts = [w['start'] for w in words]
    import bisect
    for c in cues:
        share = {}
        i = max(0, bisect.bisect_right(starts, c['start']) - 1)
        while i < len(words) and words[i]['start'] < c['end']:
            w = words[i]
            lap = min(c['end'], w['end']) - max(c['start'], w['start'])
            if lap > 0:
                name = w.get('speaker_name') or str(w.get('speaker'))
                share[name] = share.get(name, 0.0) + lap
            i += 1
        if share:
            c['speaker'] = max(share, key=share.get)
    return info


FEMALE_WORDS = ['woman', 'women', 'girl', 'mother', 'sister', 'wife', 'daughter', 'lady', 'female', 'mrs', 'ms',
                'γυναίκα', 'κυρία', 'μητέρα', 'μαμά', 'αδελφή', 'αδερφή', 'σύζυγος', 'κόρη', 'φίλη', 'κοπέλα']
MALE_WORDS = ['man', 'men', 'boy', 'father', 'brother', 'husband', 'son', 'gentleman', 'male', 'mr', 'άντρας', 'άνδρας',
              'κύριος', 'πατέρας', 'μπαμπάς', 'αδελφός', 'αδερφός', 'γιος', 'φίλος', 'αγόρι']


def speaker_gender(name, details=None):
    """'female', 'male' or None for a speaker: a word of the label first ('Woman 1', 'Narrator (man)', 'Venia's
    brother', 'Παιδική φίλη'), then the transcript's gender, then the first name's ending (Greek and Latin letters:
    -a, -α, -η, -ω female; -os, -is, -as, -ος, -ης, -ας male)."""
    low = [w for w in re.findall(r"[^\W\d_]+", (name or '').lower())]
    if any(w in FEMALE_WORDS for w in low):
        return 'female'
    if any(w in MALE_WORDS for w in low):
        return 'male'
    g = ((details or {}).get('gender') or '').lower()
    if g in ('woman', 'female', 'f'):
        return 'female'
    if g in ('man', 'male', 'm'):
        return 'male'
    first = low[0] if low else ''
    if re.search(r'(os|is|as|us|ος|ης|ας|ός|ής|άς|ων)$', first):
        return 'male'
    if re.search(r'(a|α|η|ω|ά|ή|ώ|ia|ία|ie)$', first):
        return 'female'
    return None


def subtitle_language(path, cues, rules, given=None):
    if given:
        lang, why = rules.language(given)
        if not lang:
            raise SpokenError(EXIT_USAGE, '--language %s: not a language code' % given)
        return lang, 'given (--language %s)' % given
    m = tracks.SIDECAR_RX.match(os.path.basename(path))
    if m:
        lang, _ = rules.language(m.group('lang'))
        if lang:
            return lang, "the file name ('.%s.')" % m.group('lang')
    res = tracks.text_language([(c['start'], c['end'], [c['text']]) for c in cues if c['text']], rules)
    if res and res[0]:
        return res[0], 'the text (%s)' % res[2]
    raise SpokenError(EXIT_USAGE, 'the language of %s is not known: give --language (e.g. ell)' % path)


# ---- voices ---------------------------------------------------------------------------------------------------

def _settings():
    p = os.path.join(os.environ.get('APPDATA') or os.path.expanduser('~'), 'Inclusia', 'tts.json')
    try:
        with open(p, encoding='utf-8') as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


class Engine:
    name = '?'
    native_rate = False
    max_rate = 1.3                               # the fastest it is spoken (measured per engine: tts_compare.py)
    offline = True

    def __init__(self, voice, lang, rules):
        self.voice, self.lang, self.rules = voice, lang, rules
        self.tag = LANG_REGION.get(lang) or ((rules.lang_entry(lang).get('1') or lang[:2]) + '')

    def label(self):
        return '%s/%s' % (self.name, self.voice) if self.voice else self.name

    def synth(self, items, workdir, progress=None):
        """items: [{'id', 'text', 'rate', 'out'}]: write each item's speech as a WAV at item['out']."""
        raise NotImplementedError


class ToneEngine(Engine):
    """A test voice: a 1 kHz tone with a speech-like envelope, 0.2 s + 60 ms per character (divided by the rate)."""
    name = 'tone'
    native_rate = True

    def synth(self, items, workdir, progress=None):
        for it in items:
            n = int(round((0.2 + 0.06 * len(it['text'])) / float(it.get('rate') or 1.0) * 24000))
            fr = bytearray()
            for k in range(n):
                env = min(1.0, k / 240.0, (n - k) / 240.0) * (0.6 + 0.4 * math.sin(2 * math.pi * 4 * k / 24000.0) ** 2)
                fr += struct.pack('<h', int(9000 * env * math.sin(2 * math.pi * 1000 * k / 24000.0)))
            w = wave.open(it['out'], 'wb')
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(24000)
            # 80 ms of silence before and after, as real engines leave it
            w.writeframes(b'\x00\x00' * 1920 + bytes(fr) + b'\x00\x00' * 1920)
            w.close()


def powershell():
    return shutil.which('powershell') or r'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe'


def onecore_voices():
    """[(name, language tag, gender)] of the Windows OneCore voices ([] off Windows)."""
    if os.name != 'nt':
        return []
    try:
        r = subprocess.run([powershell(), '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File',
                            os.path.join(HERE, 'tts_onecore.ps1'), '-List'], capture_output=True, timeout=60)
    except (OSError, subprocess.TimeoutExpired):
        return []
    out = []
    for ln in r.stdout.decode('utf-8', 'replace').splitlines():
        p = ln.split('\t')
        if len(p) >= 3:
            out.append((p[0].strip(), p[1].strip(), p[2].strip()))
    return out


class OneCoreEngine(Engine):
    name = 'onecore'
    native_rate = True

    def __init__(self, voice, lang, rules):
        Engine.__init__(self, voice, lang, rules)
        vs = onecore_voices()
        two = self.tag.split('-')[0].lower()
        if voice:
            hit = [v for v in vs if v[0].lower() == voice.lower() or v[0].lower().endswith(voice.lower())]
        else:
            hit = [v for v in vs if v[1].lower() == self.tag.lower()] or [v for v in vs if v[1].split('-')[0].lower() == two]
        if not hit:
            raise SpokenError(EXIT_NO_VOICE, 'no Windows OneCore voice %sfor %s here (installed: %s). Windows: Settings > '
                                             'Time & Language > Speech > Add voices (Greek: Microsoft Stefanos)' % (
                                                 ("'%s' " % voice) if voice else '', self.tag,
                                                 ', '.join('%s %s' % (v[0], v[1]) for v in vs) or 'none'))
        self.voice = hit[0][0]
        self.voice_tag = hit[0][1]

    def synth(self, items, workdir, progress=None):
        job = os.path.join(workdir, 'onecore-job-%d.json' % os.getpid())
        with open(job, 'w', encoding='utf-8') as f:
            json.dump({'voice': self.voice, 'language': self.voice_tag, 'items': items}, f, ensure_ascii=False)
        p = subprocess.Popen([powershell(), '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File',
                              os.path.join(HERE, 'tts_onecore.ps1'), '-Job', job], stdout=subprocess.PIPE,
                             stderr=subprocess.PIPE)
        done = 0
        for ln in p.stdout:
            if ln.startswith(b'OK '):
                done += 1
                if progress:
                    progress(done, len(items))
            elif ln.startswith(b'ERROR'):
                raise SpokenError(EXIT_NO_VOICE, ln.decode('utf-8', 'replace').strip())
        err = p.stderr.read().decode('utf-8', 'replace')
        if p.wait() or done != len(items):
            raise SpokenError(EXIT_FAILED, 'the OneCore voice failed (%d of %d lines): %s' % (done, len(items), err[-400:]))


class ChatterboxEngine(Engine):
    """Chatterbox Multilingual (MIT) in a Python of its own (never the shared venvs): tts_chatterbox.py."""
    name = 'chatterbox'

    def __init__(self, voice, lang, rules):
        Engine.__init__(self, voice, lang, rules)
        self.python = os.environ.get('AURACAST_CHATTERBOX_PYTHON')
        if not self.python or not os.path.exists(self.python):
            raise SpokenError(EXIT_NO_VOICE, 'Chatterbox is not installed: set AURACAST_CHATTERBOX_PYTHON to the python.exe '
                                             'of its own venv (tools/media/tts_chatterbox.py says how to make one)')
        if voice and not os.path.exists(voice):
            raise SpokenError(EXIT_USAGE, 'chatterbox/%s: the reference voice WAV is not there' % voice)

    def synth(self, items, workdir, progress=None):
        job = os.path.join(workdir, 'chatterbox-job-%d.json' % os.getpid())
        with open(job, 'w', encoding='utf-8') as f:
            json.dump({'language': self.tag.split('-')[0], 'reference': self.voice, 'items': items}, f, ensure_ascii=False)
        p = subprocess.Popen([self.python, os.path.join(HERE, 'tts_chatterbox.py'), job], stdout=subprocess.PIPE,
                             stderr=subprocess.PIPE)
        done = 0
        for ln in p.stdout:
            if ln.startswith(b'OK '):
                done += 1
                if progress:
                    progress(done, len(items))
        err = p.stderr.read().decode('utf-8', 'replace')
        if p.wait() or done != len(items):
            raise SpokenError(EXIT_FAILED, 'Chatterbox failed (%d of %d lines): %s' % (done, len(items), err[-400:]))


class LocalEngine(Engine):
    """Piper and Kokoro (ONNX, on the CPU) in a Python of its own named by AURACAST_TTS_PYTHON, the voice models in
    AURACAST_TTS_MODELS: tts_local.py (its header says how to install them; tts_install.ps1 does it)."""
    native_rate = True
    voices = {}                                  # language -> default voice

    def __init__(self, voice, lang, rules):
        Engine.__init__(self, voice, lang, rules)
        self.python = os.environ.get('AURACAST_TTS_PYTHON')
        self.models = os.environ.get('AURACAST_TTS_MODELS')
        if not self.python or not os.path.exists(self.python) or not self.models or not os.path.isdir(self.models):
            raise SpokenError(EXIT_NO_VOICE, '%s is not installed: set AURACAST_TTS_PYTHON (the python.exe of its own '
                                             'venv) and AURACAST_TTS_MODELS (the voice models folder); '
                                             'tools/media/tts_install.ps1 makes both' % self.name)
        self.voice = voice or self.voices.get(lang)
        if not self.voice:
            raise SpokenError(EXIT_NO_VOICE, 'no %s voice for %s (there are: %s)' % (
                self.name, lang, ', '.join('%s %s' % kv for kv in sorted(self.voices.items()))))
        if not self.installed(self.voice):
            raise SpokenError(EXIT_NO_VOICE, 'the %s voice %s is not in %s (tools/media/tts_install.ps1)' % (
                self.name, self.voice, self.models))

    def installed(self, voice):
        return True

    def synth(self, items, workdir, progress=None):
        job = os.path.join(workdir, '%s-job-%d.json' % (self.name, os.getpid()))
        with open(job, 'w', encoding='utf-8') as f:
            json.dump({'engine': self.name, 'voice': self.voice, 'language': self.tag.lower(), 'models': self.models,
                       'items': items}, f, ensure_ascii=False)
        p = subprocess.Popen([self.python, os.path.join(HERE, 'tts_local.py'), job], stdout=subprocess.PIPE,
                             stderr=subprocess.PIPE)
        done = 0
        for ln in p.stdout:
            if ln.startswith(b'OK '):
                done += 1
                if progress:
                    progress(done, len(items))
            elif ln.startswith(b'ERROR'):
                raise SpokenError(EXIT_NO_VOICE, ln.decode('utf-8', 'replace').strip())
        err = p.stderr.read().decode('utf-8', 'replace')
        if p.wait() or done != len(items):
            raise SpokenError(EXIT_FAILED, '%s failed (%d of %d lines): %s' % (self.name, done, len(items), err[-400:]))


class PiperEngine(LocalEngine):
    """Piper (piper-tts, GPL-3.0, run as a separate program): only voices whose data allow commercial use."""
    name = 'piper'
    voices = {'ell': 'el_GR-rapunzelina-medium', 'eng': 'en_GB-cori-high'}

    def installed(self, voice):
        return os.path.exists(os.path.join(self.models, 'piper', voice + '.onnx'))


class KokoroEngine(LocalEngine):
    """Kokoro-82M (Apache-2.0 weights, kokoro-onnx MIT): English only (b* voices British, a* American)."""
    name = 'kokoro'
    voices = {'eng': 'bf_emma'}

    def installed(self, voice):
        return os.path.exists(os.path.join(self.models, 'kokoro', 'voices.npz'))


def _post(url, data, headers, timeout=60):
    req = urllib.request.Request(url, data=data, headers=headers, method='POST')
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return r.read()
    except urllib.error.HTTPError as e:
        raise SpokenError(EXIT_FAILED, '%s answered %d: %s' % (url.split('?')[0], e.code, e.read()[:300]))
    except (urllib.error.URLError, OSError) as e:
        raise SpokenError(EXIT_FAILED, '%s: %s' % (url.split('?')[0], e))


def _xml(s):
    return s.replace('&', '&amp;').replace('<', '&lt;').replace('>', '&gt;')


class AzureEngine(Engine):
    """Azure Speech (REST), used only while a film is prepared; the key stays in the user's settings."""
    name = 'azure'
    native_rate = True
    offline = False

    def __init__(self, voice, lang, rules):
        Engine.__init__(self, voice, lang, rules)
        s = _settings().get('azure', {})
        self.key = os.environ.get('AZURE_SPEECH_KEY') or s.get('key')
        self.region = os.environ.get('AZURE_SPEECH_REGION') or s.get('region')
        self.url = os.environ.get('AURACAST_TTS_AZURE_URL') or (
            'https://%s.tts.speech.microsoft.com/cognitiveservices/v1' % self.region if self.region else None)
        if not self.key or not self.url:
            raise SpokenError(EXIT_NO_VOICE, 'Azure Speech: no key (AZURE_SPEECH_KEY and AZURE_SPEECH_REGION, or '
                                             '%APPDATA%\\Inclusia\\tts.json {"azure": {"key": .., "region": ..}})')
        if not voice:
            raise SpokenError(EXIT_USAGE, 'azure needs a voice name, e.g. azure/el-GR-NestorasNeural or azure/el-GR-AthinaNeural')

    def synth(self, items, workdir, progress=None):
        for k, it in enumerate(items):
            ssml = ("<speak version='1.0' xml:lang='%s'><voice name='%s'><prosody rate='%+d%%'>%s</prosody></voice></speak>"
                    % (self.tag, self.voice, round((float(it.get('rate') or 1) - 1) * 100), _xml(it['text'])))
            wav = _post(self.url, ssml.encode('utf-8'), {'Ocp-Apim-Subscription-Key': self.key,
                                                         'Content-Type': 'application/ssml+xml',
                                                         'X-Microsoft-OutputFormat': 'riff-48khz-16bit-mono-pcm',
                                                         'User-Agent': 'inclusia-spoken-subs'})
            with open(it['out'], 'wb') as f:
                f.write(wav)
            if progress:
                progress(k + 1, len(items))


class GoogleEngine(Engine):
    """Google Cloud Text-to-Speech (REST, an API key), used only while a film is prepared."""
    name = 'google'
    native_rate = True
    offline = False

    def __init__(self, voice, lang, rules):
        Engine.__init__(self, voice, lang, rules)
        self.key = os.environ.get('GOOGLE_TTS_KEY') or _settings().get('google', {}).get('key')
        self.url = os.environ.get('AURACAST_TTS_GOOGLE_URL') or 'https://texttospeech.googleapis.com/v1/text:synthesize'
        if not self.key:
            raise SpokenError(EXIT_NO_VOICE, 'Google Text-to-Speech: no key (GOOGLE_TTS_KEY, or %APPDATA%\\Inclusia\\tts.json '
                                             '{"google": {"key": ..}})')

    def synth(self, items, workdir, progress=None):
        for k, it in enumerate(items):
            body = {'input': {'text': it['text']}, 'voice': {'languageCode': self.tag},
                    'audioConfig': {'audioEncoding': 'LINEAR16', 'sampleRateHertz': SR,
                                    'speakingRate': float(it.get('rate') or 1)}}
            if self.voice:
                body['voice']['name'] = self.voice
            ans = json.loads(_post(self.url + '?key=' + self.key, json.dumps(body).encode('utf-8'),
                                   {'Content-Type': 'application/json'}).decode('utf-8'))
            with open(it['out'], 'wb') as f:
                f.write(base64.b64decode(ans['audioContent']))
            if progress:
                progress(k + 1, len(items))


ENGINES = {'tone': ToneEngine, 'onecore': OneCoreEngine, 'chatterbox': ChatterboxEngine, 'azure': AzureEngine,
           'google': GoogleEngine, 'piper': PiperEngine, 'kokoro': KokoroEngine}


def engine_for(spec, lang, rules):
    name, _, voice = (spec or 'onecore').partition('/')
    cls = ENGINES.get(name.lower())
    if not cls:
        raise SpokenError(EXIT_USAGE, '--voice %s: the engines are %s' % (spec, ', '.join(ENGINES)))
    return cls(voice or None, lang, rules)


# The voices per language and gender, the best first (licence-clean, offline; tts_compare.py measures them).
VOICE_POOLS = {'ell': {'female': ['piper/el_GR-rapunzelina-medium'], 'male': ['onecore/Microsoft Stefanos']},
               'eng': {'female': ['kokoro/bf_emma', 'kokoro/bf_isabella', 'kokoro/af_heart', 'piper/en_GB-cori-high',
                                  'onecore/Microsoft Hazel', 'onecore/Microsoft Susan'],
                       'male': ['kokoro/bm_george', 'kokoro/bm_fable', 'onecore/Microsoft George']}}


# A speaker beyond a gender's voices gets the same voice at another pitch (tempo kept): 'piper/x#2' is variant 2.
PITCH_VARIANTS = [1.0, 0.93, 1.07, 0.87, 1.13]


def voice_key(spec, variant):
    return spec if not variant else '%s#%d' % (spec, variant)


def pitch_of(key):
    m = re.search(r'#(\d+)$', key or '')
    return PITCH_VARIANTS[int(m.group(1)) % len(PITCH_VARIANTS)] if m else 1.0


class Cast(Engine):
    """One voice per speaker, the same for the whole film (2026-10-28, a request): each item goes to the
    engine of its 'voice' (a voice key: ENGINE[/VOICE][#variant]); one batch per voice; a variant's lines are moved
    in pitch afterwards (ffmpeg asetrate + atempo: the length stays). Looks like one engine to fit_cues."""
    name = 'cast'

    def __init__(self, engines, default, lang, rules, ffmpeg=None):
        Engine.__init__(self, None, lang, rules)
        self.engines, self.default = engines, default
        self.ffmpeg = ffmpeg or sound.find_ffmpeg('ffmpeg')
        self.native_rate = all(e.native_rate for e in engines.values())
        self.max_rate = min(getattr(e, 'max_rate', 1.3) for e in engines.values())
        self.offline = all(e.offline for e in engines.values())

    def label(self):
        if len(set(e.label() for e in self.engines.values())) == 1:
            return self.engines[self.default].label() + ' (one voice per speaker, pitch variants)'
        return 'cast: ' + ', '.join(sorted(self.engines))

    def synth(self, items, workdir, progress=None):
        done = [0]

        def prog(d, n):
            if progress:
                progress(done[0] + d, len(items))
        for v, eng in sorted(self.engines.items()):
            part = [it for it in items if re.sub(r'#\d+$', '', it.get('voice') or self.default) == v]
            if part:
                eng.synth(part, workdir, prog)
                done[0] += len(part)
            for it in part:
                f = pitch_of(it.get('voice'))
                if f != 1.0:
                    tmp = it['out'] + '.pitch.wav'
                    r = subprocess.run([self.ffmpeg, '-v', 'error', '-nostdin', '-y', '-i', it['out'], '-af',
                                        'aresample=48000,asetrate=%d,aresample=48000,atempo=%.5f' % (int(48000 * f), 1.0 / f),
                                        tmp], capture_output=True)
                    if r.returncode:
                        raise SpokenError(EXIT_FAILED, 'the pitch of %s: %s' % (it['out'], r.stderr.decode('utf-8', 'replace')[-300:]))
                    os.replace(tmp, it['out'])


def cast_voices(cues, lang, rules, default_spec, voice_map=None, info=None, log=print, restrict=None):
    """(Cast or None, {speaker: (voice, gender, why)}): a voice per speaker for the cues that name one. The mapping
    file's choice first, else by gender in order of first appearance from VOICE_POOLS (only installed voices), else
    the default voice (narrators, unknown). restrict (an engine's name, when --voice chose one): only that engine's
    voices, a gender it has none of gets the default voice at another pitch; an engine without a pool (the test
    tone, the cloud voices) is not cast unless the mapping file names voices."""
    speakers = []
    for c in cues:
        if c.get('speaker') and c['speaker'] not in speakers and c['text']:
            speakers.append(c['speaker'])
    if not speakers:
        return None, {}
    usable = {}

    def ok(spec):
        if spec not in usable:
            try:
                usable[spec] = engine_for(spec, lang, rules)
            except SpokenError:
                usable[spec] = None
        return usable[spec]
    default = default_spec or 'onecore'
    if not ok(default):
        raise SpokenError(EXIT_NO_VOICE, 'the default voice %s is not here' % default)
    pools = {g: [v for v in VOICE_POOLS.get(lang, {}).get(g, []) if (not restrict or v.split('/')[0] == restrict) and ok(v)]
             for g in ('female', 'male')}
    if restrict:
        if not any(pools.values()) and not voice_map:
            return None, {}
        for g in pools:
            pools[g] = pools[g] or [default]          # the default voice, its speakers at other pitches
    nxt = {'female': 0, 'male': 0}
    chosen = {}
    for sp in speakers:
        if voice_map and sp in voice_map and ok(voice_map[sp]):
            chosen[sp] = (voice_map[sp], None, 'the mapping file')
            continue
        g = speaker_gender(sp, (info or {}).get(sp))
        if g and pools[g]:
            k = nxt[g]
            v = voice_key(pools[g][k % len(pools[g])], k // len(pools[g]))
            nxt[g] += 1
            chosen[sp] = (v, g, '%s, voice %d of %d%s' % (g, k % len(pools[g]) + 1, len(pools[g]),
                                                          (', pitch x%.2f' % pitch_of(v)) if pitch_of(v) != 1.0 else ''))
        else:
            chosen[sp] = (default, g, 'the default voice (%s)' % ('no %s voice here' % g if g else 'gender unknown'))
    for c in cues:
        c['voice'] = chosen[c['speaker']][0] if c.get('speaker') in chosen else default
    engines = {b: usable[b] for b in set(re.sub(r'#\d+$', '', x[0]) for x in chosen.values()) | {default}}
    for sp, (v, g, why) in chosen.items():
        log('  speaker %s: %s (%s)' % (sp, v, why))
    return Cast(engines, default, lang, rules), chosen


# ---- speech per cue, fitted -----------------------------------------------------------------------------------

def load_speech(ffmpeg, wav, tempo=1.0):
    """A synthesized WAV as 48 kHz mono s16le bytes, its leading and trailing silence cut, sped up by tempo."""
    trim = 'silenceremove=start_periods=1:start_threshold=-50dB:start_silence=0.02'
    af = '%s,areverse,%s,areverse' % (trim, trim)
    if tempo > 1.0001:
        af += ',atempo=%.5f' % tempo
    af += ',aresample=%d' % SR
    r = subprocess.run([ffmpeg, '-v', 'error', '-nostdin', '-i', wav, '-af', af, '-ac', '1', '-f', 's16le', '-'],
                       capture_output=True)
    if r.returncode:
        raise SpokenError(EXIT_FAILED, 'ffmpeg could not read %s: %s' % (wav, r.stderr.decode('utf-8', 'replace')[-300:]))
    return r.stdout


def shorten(text, lang):
    """The text without filler words (a last resort before cutting the speech); None when nothing changes."""
    words = FILLERS.get(lang, [])
    t = text
    for w in sorted(words, key=len, reverse=True):
        t = re.sub(r'(?i)(^|(?<=[.!?;,]\s))%s[,.!]?\s+' % re.escape(w), r'\1', t)
    t = re.sub(r'(?i)\b(\w+)(,? \1\b)+', r'\1', t)    # repeated words ('ξένου, ξένου')
    t = re.sub(r'\s*\.\.\.\s*', ' ', t).strip()
    return t if t and t != text else None


# Smarter shortening (2026-10-28): words that can go, in steps, never a name, a number or a negation.
OPENERS = {'ell': ['και', 'λοιπόν', 'έτσι', 'τότε', 'βασικά', 'δηλαδή', 'άκου', 'κοίτα', 'ναι', 'ε'],
           'eng': ['and', 'so', 'well', 'now', 'then', 'look', 'listen', 'yeah', 'oh', 'okay', 'ok', 'right', 'but then'],
           'fra': ['et', 'alors', 'donc', 'bon', 'ben', 'écoute'], 'deu': ['und', 'also', 'na', 'nun', 'hör mal'],
           'spa': ['y', 'pues', 'bueno', 'entonces', 'mira'], 'ita': ['e', 'allora', 'quindi', 'beh', 'senti'],
           'por': ['e', 'então', 'bem', 'olha']}
TAGS = {'ell': ['ξέρεις', 'ξέρετε', 'έτσι δεν είναι', 'έτσι', 'ε', 'εντάξει', 'καταλαβαίνεις'],
        'eng': ['you know', 'right', 'okay', 'isn\'t it', 'don\'t you think', 'I mean', 'you see', 'huh'],
        'fra': ['tu sais', 'hein', 'quoi', 'non'], 'deu': ['weißt du', 'oder', 'ne', 'ja'],
        'spa': ['sabes', 'no', 'vale'], 'ita': ['sai', 'no', 'vero'], 'por': ['sabe', 'né', 'não é']}
SOFTENERS = {'ell': ['πραγματικά', 'απλά', 'απλώς', 'ακριβώς', 'μάλλον', 'ίσως', 'κάπως', 'ακόμα και', 'πάρα'],
             'eng': ['really', 'just', 'actually', 'very', 'quite', 'pretty', 'basically', 'simply', 'kind of', 'sort of',
                     'literally', 'totally', 'definitely', 'probably'],
             'fra': ['vraiment', 'juste', 'très', 'tout à fait'], 'deu': ['wirklich', 'einfach', 'sehr', 'eigentlich', 'halt'],
             'spa': ['realmente', 'muy', 'solo', 'simplemente'], 'ita': ['davvero', 'proprio', 'molto', 'solo'],
             'por': ['realmente', 'muito', 'só', 'apenas']}
# Shorter ways to say the same (2026-10-28, from our condensed Greek dubbing lines): whole words or phrases,
# matched without regard to case, the first letter's case kept.
CONDENSE = {'ell': [('προκειμένου να', 'για να'), ('με σκοπό να', 'για να'), ('εκεί όπου', 'όπου'),
                    ("παρ' όλα αυτά", 'όμως'), ('ωστόσο', 'όμως'), ('καθώς επίσης', 'και'), ('κατοικούν', 'ζουν'),
                    ('κατοικεί', 'ζει'), ('κατοικώ', 'ζω'), ('βρίσκεται', 'είναι'), ('βρίσκονται', 'είναι'),
                    ('ένα τόσο', 'τόσο'), ('μια τόσο', 'τόσο'), ('ένας τόσο', 'τόσο'), ('με αποτέλεσμα να', 'κι έτσι')],
            'eng': [('in order to', 'to'), ('due to the fact that', 'because'), ('is able to', 'can'),
                    ('are able to', 'can'), ('at this point in time', 'now'), ('a large number of', 'many'),
                    ('in spite of the fact that', 'although'), ('for the purpose of', 'for')]}
KEEP = {'ell': ['δεν', 'μην', 'μη', 'όχι', 'ποτέ', 'τίποτα', 'κανείς'], 'eng': ['not', 'no', 'never', 'nothing', 'nobody'],
        'fra': ['ne', 'pas', 'jamais', 'rien'], 'deu': ['nicht', 'kein', 'nie', 'nichts'], 'spa': ['no', 'nunca', 'nada'],
        'ita': ['non', 'mai', 'niente'], 'por': ['não', 'nunca', 'nada']}


def _protected(word, first, lang):
    """A word shortening never drops: a number, a name (a capital inside a sentence) or a negation."""
    w = word.strip('.,;:!?;«»"\'()-…')
    if not w:
        return False
    if any(ch.isdigit() for ch in w):
        return True
    if not first and w[:1].isupper():
        return True
    return w.lower() in KEEP.get(lang, [])


def _drop_phrases(text, phrases, lang, where):
    """text without the phrases at 'start' (of a sentence), 'tag' (before the sentence's end mark, after a comma) or
    'any' (inside, as a whole word), unless a protected word would go."""
    t = text
    for ph in sorted(phrases, key=len, reverse=True):
        e = re.escape(ph)
        if where == 'start':
            rx = r'(?i)(^|(?<=[.!?;;]\s))%s(?:,\s*|\s+)(?=\w)' % e
        elif where == 'tag':
            rx = r'(?i),\s*%s(?=\s*[.!?;;]|$)' % e
        else:
            rx = r'(?i)(?<![\w\'])%s\s+(?=\w)' % e
        def keep_if_protected(m):
            ws = re.findall(r"[\w']+", m.group(0))
            if any(_protected(w, where == 'start', lang) for w in ws):
                return m.group(0)
            return m.group(1) if where == 'start' else ''
        t = re.sub(rx, keep_if_protected, t)
    t = re.sub(r'\s+', ' ', t).strip()
    if t[:1].islower() and text[:1].isupper():
        t = t[:1].upper() + t[1:]
    return t


def _condense(text, lang):
    t = text
    for long, short in CONDENSE.get(lang, []):
        def keep_case(m, short=short):
            return short[:1].upper() + short[1:] if m.group(0)[:1].isupper() else short
        t = re.sub(r"(?i)(?<![\w'])%s(?![\w'])" % re.escape(long), keep_case, t)
    return t


def shorten_steps(text, lang):
    """The shorter versions of a line, mildest first (each a step further): [(how, text)]. 1 fillers and repeats (as
    shorten), 2 sentence openers ('And', 'So', 'Λοιπόν'), 3 tag questions (', you know?', ', έτσι;'), 4 shorter ways
    to say the same (CONDENSE: 'κατοικούν' -> 'ζουν', 'in order to' -> 'to'), 5 softeners ('really', 'just',
    'πραγματικά'). Names, numbers and negations are never left out (_protected)."""
    def cap(s):
        return s[:1].upper() + s[1:] if text[:1].isupper() else s
    out = []
    t = cap(shorten(text, lang) or text)
    if t != text:
        out.append(('filler words', t))
    for how, words, where in (('openers', OPENERS, 'start'), ('tags', TAGS, 'tag'), ('softeners', SOFTENERS, 'any')):
        t2 = t
        for _ in range(3):                       # 'And then so ...': one opener after another
            t3 = cap(_drop_phrases(t2, words.get(lang, []), lang, where))
            if t3 == t2:
                break
            t2 = t3
        if t2 and t2 != t and re.search(r'\w', t2):
            t = t2
            out.append((how, t))
        if how == 'tags':
            t2 = cap(_condense(t, lang))
            if t2 != t:
                t = t2
                out.append(('shorter words', t))
    return out


SENT_END = re.compile(r'[.!?;\u037e\u3002\uff01\uff1f]["\'\u00bb\u201d)\]]*$')


def group_cues(speak):
    """Utterances: [[cue, ...]]. A cue is read together with the one before when that one does not end its sentence
    (no . ! ? ; at its end; '...' only when this one goes on with '...' or a small letter), this one does not start
    with a dialogue dash (another speaker), has the same speaker (when known), follows within JOIN_GAP, and the whole
    stays within JOIN_MAX seconds and JOIN_CUES cues: one breath of prosody instead of two lines with a pause in the
    middle of a sentence."""
    groups = []
    for c in speak:
        g = groups[-1] if groups else None
        if g:
            last = g[-1]['text'].rstrip()
            ell = last.endswith('...') or last.endswith('\u2026')
            nxt = c['text'].lstrip()
            dash = bool(c['lines']) and re.match(r'^\s*(<[^>]+>)*\s*[-\u2013\u2014]', c['lines'][0]) is not None
            goes_on = (not SENT_END.search(last) and not ell) or (ell and (nxt.startswith(('...', '\u2026')) or nxt[:1].islower()))
            if goes_on and not dash and 0 <= c['start'] - g[-1]['end'] <= JOIN_GAP and \
                    c['end'] - g[0]['start'] <= JOIN_MAX and len(g) < JOIN_CUES and \
                    c.get('speaker') == g[-1].get('speaker'):
                g.append(c)
                continue
        groups.append([c])
    return groups


def joined_text(group):
    t = group[0]['text']
    for c in group[1:]:
        t = re.sub(r'\s*(\.\.\.|\u2026)$', '', t) + ' ' + re.sub(r'^(\.\.\.|\u2026)\s*', '', c['text'])
    return t


def _secs(pcm):
    return len(pcm) / 2.0 / SR


def fit_cues(cues, engine, ffmpeg, workdir, film_end, max_rate=None, log=print):
    """Speech for every dialogue cue, fitted: (placed [(start, pcm bytes)], report [per cue]).

    Cues that continue one sentence are read as one utterance (group_cues). Each utterance gets its own span: from its
    first cue's start (up to LEAD earlier when the gap after the line before is free) to its last cue's end (up to TAIL
    later when the gap before the next is free). In that span at 1.0x; else faster, up to the engine's max rate
    (measured per engine: Engine.max_rate, or --max-rate); else on into the gap before the next utterance (GAP_MARGIN
    kept free); else shortened, step by step (shorten_steps: fillers, openers, tags, softeners; never a name, a number
    or a negation); else cut with a fade. The engine runs in batches (natural lengths, shortened texts, faster
    versions): a local engine loads its model once per batch, not once per line."""
    max_rate = max_rate or getattr(engine, 'max_rate', 1.3)
    speak = [c for c in cues if c['text']]
    os.makedirs(workdir, exist_ok=True)
    groups = group_cues(speak)
    utts = [{'k': k, 'cues': g, 'start': g[0]['start'], 'end': g[-1]['end'], 'text': joined_text(g),
             'voice': g[0].get('voice')} for k, g in enumerate(groups)]
    for i, u in enumerate(utts):
        u['next'] = utts[i + 1]['start'] if i + 1 < len(utts) else film_end
        u['prev_end'] = utts[i - 1]['end'] if i else 0.0

    def wav(prefix, u):
        return os.path.join(workdir, '%s%05d.wav' % (prefix, u['k']))
    t0 = time.time()

    def prog(done, total):
        if done == total or done % 50 == 0:
            log('  voice: %d/%d lines (%.0f s)' % (done, total, time.time() - t0))
    if utts:
        engine.synth([{'id': '%05d' % u['k'], 'text': u['text'], 'rate': 1.0, 'out': wav('', u), 'voice': u['voice']}
                      for u in utts], workdir, prog)
    for u in utts:
        u['natural'] = load_speech(ffmpeg, wav('', u))
        u['pcm'], u['wav'], u['say'] = u['natural'], wav('', u), u['text']

    def place(u, prev_placed_end, d):
        """(start, soft end, hard end) for a line of d seconds, after the line before ended at prev_placed_end."""
        hard = max(u['start'] + 0.05, u['next'] - GAP_MARGIN)
        free = prev_placed_end + GAP_MARGIN if prev_placed_end else 0.0
        start = max(u['start'], free)
        early = max(u['start'] - LEAD, u['prev_end'], free, 0.0)       # never before the cue before has ended
        soft = min(u['end'] + TAIL, hard)
        if start + d > soft and early < start:
            start = max(early, soft - d)                               # only as early as it needs
        return start, max(start + 0.05, soft), max(start + 0.05, hard)

    def simulate():
        """Each utterance's plan from the current lengths: (start, soft, hard, needed rate) in order."""
        prev = 0.0
        for u in utts:
            d = _secs(u['pcm'])
            s, soft, hard = place(u, prev, d)
            if d <= soft - s:
                rate = 1.0
            elif d / max_rate <= soft - s:
                rate = d / (soft - s)
            else:
                rate = max_rate
            u['plan'] = (s, soft, hard, rate)
            prev = s + min(d / rate, hard - s)
    # 1. shorten what cannot fit even at max_rate up to the next line: the mildest step that should fit (length by
    #    the share of letters), else the strongest
    simulate()
    short_items = []
    for u in utts:
        s, soft, hard, rate = u['plan']
        d = _secs(u['pcm'])
        if d / max_rate > hard - s + 0.005:
            steps = shorten_steps(u['text'], engine.lang)
            if steps:
                need = (hard - s) * max_rate / d
                n0 = len(u['text'])
                pick = next((st for st in steps if len(st[1]) / float(n0) <= need), steps[-1])
                u['short'] = pick
                short_items.append({'id': 's%05d' % u['k'], 'text': pick[1], 'rate': 1.0, 'out': wav('s', u),
                                    'voice': u['voice']})
    if short_items:
        engine.synth(short_items, workdir)
        for u in utts:
            if 'short' in u:
                p2 = load_speech(ffmpeg, wav('s', u))
                if _secs(p2) < _secs(u['pcm']):
                    u['pcm'], u['wav'], u['say'] = p2, wav('s', u), u['short'][1]
                else:
                    del u['short']
    # 2. the faster versions, by the engine's own rate (a batch), else by time stretch
    simulate()
    rate_items = []
    for u in utts:
        rate = u['plan'][3]
        if rate > 1.0001 and engine.native_rate:
            rate_items.append({'id': 'r%05d' % u['k'], 'text': u['say'], 'rate': round(rate, 3), 'out': wav('r', u),
                               'voice': u['voice']})
    if rate_items:
        engine.synth(rate_items, workdir)
    # 3. placed in order with the real lengths. A line that starts later than planned (the one before ran on) gets
    #    the rest by time stretch, never past max_rate x 1.1 in all; then it is cut.
    def fitted(u, src, target, d):
        p = load_speech(ffmpeg, src)
        got, tgt = _secs(p), max(target, d / (max_rate * 1.1))
        return load_speech(ffmpeg, src, got / tgt) if got > tgt * 1.0005 else p
    report, placed = [], []
    by_cue = {}
    prev = 0.0
    for u in utts:
        d = _secs(u['pcm'])
        s, soft, hard = place(u, prev, d)
        pcm, rate = u['pcm'], 1.0
        if d > soft - s:
            rate = min(max_rate, d / (soft - s))
            src = wav('r', u) if engine.native_rate and os.path.exists(wav('r', u)) and \
                u['plan'][3] <= rate + 0.02 else u['wav']
            pcm = fitted(u, src, d / rate, d)
            if _secs(pcm) > hard - s + 0.001:            # started late: the rest by time stretch
                rate = min(max_rate * 1.1, d / (hard - s))
                pcm = fitted(u, src, d / rate, d)
        dur = _secs(pcm)
        over = s + dur - u['end']
        if 0 < over <= 0.04:                     # only the 20 ms of silence kept at the end: trim it
            pcm = pcm[:2 * max(0, int((u['end'] - s) * SR))]
            dur = _secs(pcm)
        cut = 0.0
        limit = hard - s
        if dur > limit + 0.001:
            n = int(limit * SR)
            cut = dur - limit
            fade = min(int(0.08 * SR), n)
            arr = list(struct.unpack('<%dh' % n, pcm[:2 * n]))
            for k in range(fade):
                arr[n - fade + k] = int(arr[n - fade + k] * (1 - (k + 1) / float(fade)))
            pcm = struct.pack('<%dh' % n, *arr)
            dur = limit
        placed.append((s, pcm))
        prev = s + dur
        r = {'natural': round(_secs(u['natural']), 3), 'delay': round(max(0.0, s - u['start']), 3),
             'lead': round(max(0.0, u['start'] - s), 3), 'rate': round(rate, 3), 'placed_start': round(s, 3),
             'placed_end': round(s + dur, 3), 'into_gap': round(max(0.0, s + dur - u['end']), 3), 'cut': round(cut, 3)}
        if u['cues'][0].get('speaker'):
            r['speaker'] = u['cues'][0]['speaker']
        if u['voice']:
            r['voice'] = u['voice']
        if 'short' in u:
            r['shortened'] = u['short'][1]
            r['shortened_how'] = u['short'][0]
        if cut > 0:
            r['status'] = 'DID NOT FIT: %.2f s cut at the next line' % cut
        elif r.get('shortened'):
            r['status'] = 'shortened (%s left out)' % u['short'][0]
        elif r['into_gap'] > 0.001:
            r['status'] = 'ran %.2f s into the gap' % r['into_gap']
        elif rate > 1.0001:
            r['status'] = 'spoken %.2fx' % rate
        else:
            r['status'] = 'fits'
        if r['lead'] > 0.001:
            r['status'] += ' (started %.2f s early, in the gap before)' % r['lead']
        if r['delay'] > 0.001:
            r['status'] += ' (started %.2f s late: the line before ran on)' % r['delay']
        if len(u['cues']) > 1:
            r['status'] += ' (read as one sentence with cue%s %s)' % ('s' if len(u['cues']) > 2 else '',
                                                                       ', '.join(str(c['n']) for c in u['cues'][1:]))
        for j, c in enumerate(u['cues']):
            by_cue[c['n']] = dict(r, group=u['cues'][0]['n']) if j else dict(r, joined=[x['n'] for x in u['cues'][1:]]) \
                if len(u['cues']) > 1 else r
    for c in cues:
        r = {'n': c['n'], 'start': round(c['start'], 3), 'end': round(c['end'], 3), 'text': c['text'],
             'kind': c['kind'], 'removed': c['removed']}
        if not c['text']:
            r['status'] = 'not read (%s only)' % c['kind']
        else:
            r.update(by_cue[c['n']])
        report.append(r)
    return placed, report


# ---- the voice stem, the ducking envelope, the mix -------------------------------------------------------------

def write_pcm_file(ffmpeg, path, total, chunks):
    """A mono 48 kHz FLAC of `total` samples from chunks [(first sample, s16le bytes)] (sorted, not overlapping);
    silence elsewhere. Streams into ffmpeg: nothing the size of the film is kept in memory."""
    p = subprocess.Popen([ffmpeg, '-v', 'error', '-nostdin', '-y', '-f', 's16le', '-ar', str(SR), '-ac', '1', '-i', '-',
                          '-c:a', 'flac', path], stdin=subprocess.PIPE, stderr=subprocess.PIPE)
    pos = 0
    block = b'\x00\x00' * SR
    try:
        for first, data in chunks:
            first = max(first, pos)
            gap = first - pos
            while gap > 0:
                k = min(gap, SR)
                p.stdin.write(block[:2 * k])
                gap -= k
            if isinstance(data, tuple):          # ('run', one sample's bytes, count): a constant stretch
                n = min(data[2], total - first)
                if n <= 0:
                    break
                run = data[1] * min(n, SR)
                left = n
                while left > 0:
                    k = min(left, SR)
                    p.stdin.write(run[:2 * k])
                    left -= k
            else:
                n = min(len(data) // 2, total - first)
                if n <= 0:
                    break
                p.stdin.write(data[:2 * n])
            pos = first + n
        while pos < total:
            k = min(total - pos, SR)
            p.stdin.write(block[:2 * k])
            pos += k
        p.stdin.close()
    except BrokenPipeError:
        pass
    err = p.stderr.read()
    if p.wait():
        raise SpokenError(EXIT_FAILED, 'ffmpeg (%s): %s' % (os.path.basename(path), err.decode('utf-8', 'replace')[-300:]))


def speech_spans(pcm, start=0.0):
    """Where words sound in a line (seconds, from start): 20 ms frames over the line's loudest frame less 30 dB (and
    over -50 dBFS), pauses under 0.25 s bridged."""
    n = len(pcm) // 2
    if not n:
        return []
    a = array.array('h')
    a.frombytes(pcm[:2 * n])
    fl = int(0.02 * SR)
    rms = []
    for i in range(0, n - fl + 1, fl):
        s = 0
        for x in a[i:i + fl:3]:
            s += x * x
        rms.append(s / float(len(range(i, i + fl, 3))))
    if not rms or max(rms) <= 0:
        return []
    thr = max(max(rms) * 10 ** (-30 / 10.0), (32768 * 10 ** (-50 / 20.0)) ** 2)
    spans = []
    for k, e in enumerate(rms):
        if e >= thr:
            t0, t1 = k * 0.02, (k + 1) * 0.02
            if spans and t0 - spans[-1][1] < 0.25:
                spans[-1][1] = t1
            else:
                spans.append([t0, t1])
    return [(start + x, start + y) for x, y in spans]


def duck_spans(placed, duck_db, extra=None):
    """[[from, to, dB down]]: the bed goes down while words sound (speech_spans of each line), by duck_db plus the
    line's extra (render's per-line lowering over loud passages), and stays down through gaps under HOLD_GAP (it
    comes back up only when it can stay up MIN_UP at full level: no pumping)."""
    spans = []
    for k, (start, pcm) in enumerate(placed):
        depth = duck_db + ((extra or {}).get(k) or 0.0)
        for a, b in speech_spans(pcm, start):
            if spans and a - spans[-1][1] < HOLD_GAP:
                spans[-1][1] = max(spans[-1][1], b)
                spans[-1][2] = max(spans[-1][2], depth)
            else:
                spans.append([a, b, depth])
    return spans


def duck_segments(placed, total, duck_db, extra=None):
    """The bed's gain as chunks for write_pcm_file (1.0 = full scale minus one step): down while words sound
    (duck_spans), raised-cosine fades of FADE_DOWN before and FADE_UP after."""
    hi = 32767
    fd, fu = int(FADE_DOWN * SR), int(FADE_UP * SR)
    hi_b = struct.pack('<h', hi)
    curves = {}

    def curve(lo):
        if lo not in curves:
            curves[lo] = (struct.pack('<%dh' % fd, *[int(round(hi + (lo - hi) * (0.5 - 0.5 * math.cos(math.pi * k / fd))))
                                                     for k in range(fd)]),
                          struct.pack('<%dh' % fu, *[int(round(lo + (hi - lo) * (0.5 - 0.5 * math.cos(math.pi * k / fu))))
                                                     for k in range(fu)]))
        return curves[lo]
    out, pos = [], 0
    for a, b, depth in duck_spans(placed, duck_db, extra):
        lo = int(round(32767 * 10 ** (-depth / 20.0)))
        down, up = curve(lo)
        s0 = max(pos, int(a * SR) - fd)
        if s0 > pos:
            out.append((pos, ('run', hi_b, s0 - pos)))
        k = int(a * SR) - s0
        out.append((s0, down[2 * (fd - k):] if k < fd else down))
        e0 = int(a * SR) if k >= 0 else s0
        e1 = max(int(b * SR), e0)
        if e1 > e0:
            out.append((e0, ('run', struct.pack('<h', lo), e1 - e0)))
        out.append((e1, up))
        pos = e1 + fu
    if pos < total:
        out.append((pos, ('run', hi_b, total - pos)))
    return [(p0, d) for p0, d in out if p0 < total]


def write_envelope(ffmpeg, path, total, segs):
    """The envelope chunks are contiguous and complete; write them as a FLAC (write_pcm_file would fill gaps with 0)."""
    write_pcm_file(ffmpeg, path, total, segs)


def loudness(ffmpeg, path):
    r = subprocess.run([ffmpeg, '-v', 'info', '-nostdin', '-i', path, '-af', 'ebur128=framelog=quiet', '-f', 'null', '-'],
                       capture_output=True)
    m = re.findall(r'I:\s+(-?[\d.]+) LUFS', r.stderr.decode('utf-8', 'replace'))
    return float(m[-1]) if m else None


def momentary(path):
    """[momentary loudness (LUFS) per 100 ms] from an ffmpeg ametadata print file of ebur128's lavfi.r128.M."""
    out = []
    with open(path, encoding='utf-8', errors='replace') as f:
        for ln in f:
            if ln.startswith('lavfi.r128.M='):
                try:
                    out.append(float(ln.split('=', 1)[1]))
                except ValueError:
                    out.append(-120.0)
    return out


def energy_mean(values):
    """The loudness of a span from momentary values: the mean of their energies (as EBU R128 sums), under -70 left
    out (silence)."""
    vs = [v for v in values if v > -70]
    if not vs:
        return None
    return 10 * math.log10(sum(10 ** (v / 10.0) for v in vs) / len(vs))


def span_values(vals, a, b):
    """The momentary values (one per 100 ms, each over the 400 ms before it) whose window's centre is in a..b."""
    i0, i1 = int(math.ceil((a + 0.2) / 0.1)), int(math.floor((b + 0.2) / 0.1))
    return vals[max(0, i0):max(i0 + 1, i1 + 1)]


def film_levels(ffmpeg, film, bed, work, start=None, seconds=None):
    """The bed's momentary loudness (as the mix hears it, before lowering), one value per 100 ms."""
    seek = ['-ss', '%.3f' % start, '-t', '%.3f' % seconds] if start is not None else []
    graph = '%s,asetnsamples=4800,ebur128=metadata=1,ametadata=mode=print:key=lavfi.r128.M:file=bedlevels.txt[o]' %         bed_chain(bed[0], bed[1], bed[2])
    r = subprocess.run([ffmpeg, '-v', 'error', '-nostdin', '-y'] + seek + sound.input_args(os.path.abspath(film)) +
                       ['-filter_complex', graph, '-map', '[o]', '-f', 'null', '-'], cwd=work, capture_output=True)
    if r.returncode:
        raise SpokenError(EXIT_FAILED, 'measuring the film failed: %s' % r.stderr.decode('utf-8', 'replace')[-400:])
    return momentary(os.path.join(work, 'bedlevels.txt'))


def voice_level(a, levels, cues, placed, voice_lufs):
    """(gain dB, target LUFS, film dialogue LUFS, {line: extra dB}, why). The voice at the film's dialogue loudness
    plus --voice-over-dialogue (the film's momentary loudness inside its dialogue cues, before lowering), within
    VOICE_RANGE; --voice-lufs fixes it instead. A line over a passage so loud that the voice would be under
    --min-over LU over the lowered film lowers the film further for that line, up to --max-duck dB in all. The voice
    never goes over VOICE_RANGE's top (-20 LUFS: a synthetic voice peaks about 19 dB over its loudness, so louder
    would put the -1 dBFS limiter on the words): a loud film is lowered further instead."""
    over_dlg, min_over = getattr(a, 'voice_over_dialogue', 3.0), getattr(a, 'min_over', 10.0)
    max_duck = getattr(a, 'max_duck', 18.0)
    dlg = energy_mean([v for c in cues if c['text'] for v in span_values(levels, c['start'], c['end'])])
    if getattr(a, 'voice_lufs', None) is not None:
        target, why = a.voice_lufs, 'fixed (--voice-lufs)'
    elif dlg is not None:
        target = min(VOICE_RANGE[1], max(VOICE_RANGE[0], dlg + over_dlg))
        why = "the film's dialogue %.1f LUFS %+g LU" % (dlg, over_dlg) + (
            ' (kept within %g..%g LUFS)' % VOICE_RANGE if target != dlg + over_dlg else '')
    else:
        target, why = -20.0, 'no film dialogue measured: -20 LUFS'
    gain = (target - voice_lufs) if voice_lufs is not None and voice_lufs > -70 else 0.0
    extra = {}
    for k, (s0, pcm) in enumerate(placed):
        lb = energy_mean(span_values(levels, s0, s0 + len(pcm) / 2.0 / SR))
        if lb is None:
            continue
        over = target - (lb - a.duck_db)
        if over < min_over and max_duck > a.duck_db:
            extra[k] = round(min(max_duck - a.duck_db, min_over - over), 2)
    return gain, target, dlg, extra, why


def bed_choice(film, rules, ffprobe, ffmpeg, stream=None, log=print):
    """(audio stream index of FILM, pan filter or None, channels, why): the version the voice is mixed over."""
    rec = tracks.Recogniser(rules, ffprobe, ffmpeg, 'off', True, lambda m: None)
    res = rec.recognise(film, [], [], False)
    audio = [a for a in res['audio'] if a['input'] == 0]
    if not audio:
        raise SpokenError(EXIT_USAGE, '%s has no audio track' % film)
    if stream is not None:
        cands = [a for a in audio if a['stream'] == stream and not a['channel']]
        if not cands:
            raise SpokenError(EXIT_USAGE, '--bed-stream %d: FILM has audio streams 0-%d' % (stream, max(a['stream'] for a in audio)))
        a, why = cands[0], 'given (--bed-stream %d)' % stream
    else:
        orig = [a for a in audio if a['role'] == 'original' and not a['channel']]
        if orig:
            a = max(orig, key=lambda x: x['confidence'])
            why = "the original version (the recogniser: %s, %.2f)" % (a['status'], a['confidence'])
        else:
            a = [x for x in audio if not x['channel']][0]
            why = 'the first audio track (no original version recognised; --bed-stream N chooses another)'
    ch = a['source_channels'] if a['pick'] else a['channels']
    return a['stream'], a['pick'], ch or a['channels'], a.get('duration') or res['duration'], why


def bed_chain(stream, pick, channels):
    parts = ['[0:a:%d]' % stream + (pick + ',' if pick else '')]
    pan = tracks.downmix_pan(channels, 'standard')
    if pan:
        parts.append(pan + ',' + tracks.DOWNMIX_LIMITER + ',')
    elif channels == 1:
        parts.append('pan=stereo|c0=c0|c1=c0,')
    elif channels != 2:
        parts.append('aformat=channel_layouts=stereo,')
    return ''.join(parts) + 'aresample=%d,aformat=sample_fmts=fltp:channel_layouts=stereo' % SR


def spoken_title(lang, rules):
    """The track title in the voice's language, a keyword tracks.py reads as the role spoken (rules 1.6)."""
    e = rules.lang_entry(lang) or {}
    pack = e.get('pack') if e.get('pack') in rules.role_words else None
    w = (rules.role_words.get(pack) or {}).get('spoken') if pack == lang else None
    w = w or 'spoken subtitles'
    return w[:1].upper() + w[1:]


def mix(ffmpeg, film, bed, voice_flac, env_flac, gain_db, out, lang, rules, start=None, seconds=None, title=None):
    stream, pick, ch = bed[0], bed[1], bed[2]
    seek = ['-ss', '%.3f' % start, '-t', '%.3f' % seconds] if start is not None else []
    graph = ('%s[bed];[2:a]aformat=sample_fmts=fltp,pan=stereo|c0=c0|c1=c0[env];[bed][env]amultiply[duck];'
             '[1:a]aformat=sample_fmts=fltp,volume=%.3fdB,pan=stereo|c0=c0|c1=c0[v];'
             '[duck][v]amix=inputs=2:normalize=0:duration=first,%s[out]' % (
                 bed_chain(stream, pick, ch), gain_db, tracks.DOWNMIX_LIMITER))
    mkv = tracks._mkv_language(lang, rules)
    cmd = [ffmpeg, '-v', 'error', '-nostdin', '-y'] + seek + sound.input_args(film) + ['-i', voice_flac, '-i', env_flac,
                                                              '-filter_complex', graph, '-map', '[out]',
                                                              '-c:a', 'flac', '-sample_fmt', 's32', '-bits_per_raw_sample', '24',
                                                              '-metadata:s:a:0', 'language=%s' % mkv,
                                                              '-metadata:s:a:0', 'title=%s' % (title or spoken_title(lang, rules)),
                                                              '-metadata', 'comment=Spoken subtitles made by tools/media/spoken_subs.py (ADR-0026 point 3)']
    cmd += ['-f', 'matroska', out]
    r = subprocess.run(cmd, capture_output=True)
    if r.returncode:
        raise SpokenError(EXIT_FAILED, 'the mix failed: %s' % r.stderr.decode('utf-8', 'replace')[-600:])


def render(a, rules, ffmpeg, ffprobe, log=print, start=None, seconds=None, out=None, voice=None, keep=False):
    """The spoken version of FILM (or of its window start..start+seconds for a sample). Returns the report."""
    subs = a.subs
    cues = read_cues(ffmpeg, subs or a.film, a.sub_stream if not subs else None)
    lang, lang_why = subtitle_language(subs or a.film, cues, rules, a.language)
    bed = bed_choice(a.film, rules, ffprobe, ffmpeg, a.bed_stream, log)
    film_end = bed[3] or max(c['end'] for c in cues) + 2
    if start is not None:
        end = start + seconds
        cues = [dict(c, start=c['start'] - start, end=min(c['end'], end) - start) for c in cues
                if c['start'] >= start and c['start'] < end - 0.3]
        film_end = seconds
    engine = engine_for(voice or a.voice, lang, rules)
    # 2026-10-28: one voice per speaker when the cues name their speakers (a transcript, labels, <v Name>)
    info = speakers_from_words(cues, a.speakers) if getattr(a, 'speakers', None) else {}
    chosen = {}
    if not getattr(a, 'one_voice', False) and any(c.get('speaker') for c in cues):
        vm = None
        if getattr(a, 'voice_map', None):
            with open(a.voice_map, encoding='utf-8') as f:
                vm = json.load(f)
        spec = voice or a.voice
        restrict = spec.split('/')[0].lower() if getattr(a, 'voice_given', True) else None
        cast, chosen = cast_voices(cues, lang, rules, spec, vm, info, log, restrict)
        engine = cast or engine
    log('Voice %s, language %s (%s); bed: audio stream %d, %d ch (%s)' % (engine.label(), lang, lang_why, bed[0], bed[2], bed[4]))
    if not engine.offline:
        log('  (a cloud voice: the subtitle text goes to %s while the film is prepared, never during a show)' % engine.name)
    work = tempfile.mkdtemp(prefix='spoken-', dir=a.work or None)
    try:
        placed, report = fit_cues(cues, engine, ffmpeg, os.path.join(work, 'lines'), film_end, a.max_rate, log)
        total = int(round(film_end * SR))
        chunks = [(int(round(s * SR)), pcm) for s, pcm in placed]
        voice_flac, env_flac = os.path.join(work, 'voice.flac'), os.path.join(work, 'envelope.flac')
        write_pcm_file(ffmpeg, voice_flac, total, chunks)
        lufs = loudness(ffmpeg, voice_flac) if placed else None
        levels = film_levels(ffmpeg, a.film, bed, work, start, seconds)
        gain, target, dlg, extra, level_why = voice_level(a, levels, cues, placed, lufs)
        write_envelope(ffmpeg, env_flac, total, duck_segments(placed, total, a.duck_db, extra))
        out = out or a.out or os.path.splitext(a.film)[0] + '.spoken.%s.mka' % tracks._mkv_language(lang, rules)
        mix(ffmpeg, a.film, bed, voice_flac, env_flac, gain, out, lang, rules, start, seconds)
    finally:
        if not keep and not getattr(a, 'keep_work', False):
            shutil.rmtree(work, ignore_errors=True)
    read = [r for r in report if r.get('placed_start') is not None]
    bad = [r for r in read if r.get('cut')]
    summary = {'out': out, 'language': lang, 'language_why': lang_why, 'voice': engine.label(), 'engine': engine.name,
               'offline': engine.offline, 'bed_stream': bed[0], 'bed_why': bed[4], 'cues': len(report), 'read': len(read),
               'not_read': len(report) - len(read), 'sped_up': len([r for r in read if r['rate'] > 1.0001]),
               'into_gap': len([r for r in read if r['into_gap'] > 0.001]),
               'shortened': len([r for r in read if r.get('shortened')]), 'did_not_fit': len(bad),
               'voice_lufs_measured': lufs, 'voice_gain_db': round(gain, 2), 'voice_lufs': round(target, 1),
               'voice_level_why': level_why, 'film_dialogue_lufs': round(dlg, 1) if dlg is not None else None,
               'lowered_more': len(extra), 'speakers': {k: v[0] for k, v in chosen.items()},
               'duck_db': a.duck_db, 'role': 'spoken', 'title': spoken_title(lang, rules), 'report': report}
    if keep:
        summary['work'] = work                   # voice.flac, envelope.flac and the lines (spoken_measure.py)
    return summary


def describe(s):
    lines = ['%s: spoken subtitles in %s (%s), voice %s; %d cues: %d read, %d not read (sound, music, speaker only), '
             '%d spoken faster, %d ran into the gap, %d shortened, %d DID NOT FIT; the film %g dB under the voice, the voice '
             'at %g LUFS' % (s['out'], s['language'], s['language_why'], s['voice'], s['cues'], s['read'], s['not_read'],
                             s['sped_up'], s['into_gap'], s['shortened'], s['did_not_fit'], s['duck_db'], s['voice_lufs'])]
    for r in s['report']:
        if r.get('cut') or r.get('shortened') or r.get('into_gap', 0) > 0.001 or r.get('delay', 0) > 0.001:
            lines.append('  cue %d (%s): %s: %s' % (r['n'], tracks_time(r['start']), r['status'], r['text'][:70]))
    return '\n'.join(lines)


def tracks_time(s):
    return '%d:%02d:%06.3f' % (int(s // 3600), int(s % 3600 // 60), s % 60)


def best_window(cues, seconds):
    """The start of the `seconds` window with the most dialogue cues (a listening sample)."""
    best, at = -1, 0.0
    for c in cues:
        if not c['text']:
            continue
        n = len([d for d in cues if d['text'] and c['start'] <= d['start'] < c['start'] + seconds - 0.3])
        if n > best:
            best, at = n, max(0.0, c['start'] - 1.0)
    return at


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split('\n\n')[0], formatter_class=argparse.RawDescriptionHelpFormatter,
                                 epilog=__doc__.split('\n\n', 1)[1])
    sub = ap.add_subparsers(dest='command')
    sub.add_parser('voices', help='the engines and voices on this computer')
    p = sub.add_parser('text', help='what would be read, cue by cue')
    p.add_argument('subs')
    p.add_argument('--language')
    p.add_argument('--json', action='store_true')
    for name in ('render', 'sample'):
        p = sub.add_parser(name)
        p.add_argument('film')
        p.add_argument('--subs', help='SRT, WebVTT or ASS (default: --sub-stream of FILM)')
        p.add_argument('--sub-stream', type=int, default=0, help="FILM's text subtitle stream (without --subs)")
        p.add_argument('--language', help="the subtitles' language (ISO 639-2/3)")
        p.add_argument('--voice', action='append' if name == 'sample' else 'store', default=None,
                       help='ENGINE[/VOICE]: onecore, chatterbox, azure, google, tone')
        p.add_argument('--bed-stream', type=int, help="FILM's audio stream the voice is mixed over (default the original)")
        p.add_argument('--speakers', help="a transcript's words (.words.json: word, start, end, speaker_name): the speaker of "
                                          "each cue (default: the labels and <v Name> in the subtitles)")
        p.add_argument('--voice-map', help='a JSON {speaker: ENGINE[/VOICE]}: the voice of each speaker')
        p.add_argument('--one-voice', action='store_true', help='one voice for every speaker')
        p.add_argument('--duck-db', type=float, default=10.0, help='how far the film goes down under the voice (10 dB)')
        p.add_argument('--voice-lufs', type=float, help="a fixed loudness for the voice (default: the film's dialogue's)")
        p.add_argument('--voice-over-dialogue', type=float, default=3.0,
                       help="the voice this many LU over the film's dialogue loudness (3)")
        p.add_argument('--min-over', type=float, default=10.0,
                       help='a line less than this many LU over the lowered film lowers the film further (10)')
        p.add_argument('--max-duck', type=float, default=18.0, help='the most the film is lowered under a line (18 dB)')
        p.add_argument('--max-rate', type=float, help="the fastest a line is spoken (default the engine's, 1.3x)")
        p.add_argument('--out', help='the output .mka' if name == 'render' else 'the folder for the samples')
        p.add_argument('--work', help='a folder for the temporary files (default %%TEMP%%)')
        p.add_argument('--keep-work', action='store_true')
        p.add_argument('--report', help='write the per-cue report there (JSON)')
        p.add_argument('--json', action='store_true')
        if name == 'sample':
            p.add_argument('--start', type=float, help='the sample\'s start (s; default the minute with the most lines)')
            p.add_argument('--seconds', type=float, default=60.0)
    a = ap.parse_args(argv)
    if not a.command:
        ap.print_help()
        return EXIT_USAGE
    rules = tracks.Rules()
    ffmpeg, ffprobe = sound.find_ffmpeg('ffmpeg'), sound.find_ffmpeg('ffprobe')
    log = (lambda m: print(m, file=sys.stderr, flush=True))
    try:
        if a.command == 'voices':
            print('tone        a test voice (always there)')
            vs = onecore_voices()
            print('onecore     %s' % ('; '.join('%s (%s)' % (v[0], v[1]) for v in vs) if vs else 'no Windows OneCore voices'))
            cb = os.environ.get('AURACAST_CHATTERBOX_PYTHON')
            print('chatterbox  %s' % (cb if cb and os.path.exists(cb) else 'not installed (tools/media/tts_chatterbox.py)'))
            s = _settings()
            print('azure       %s' % ('a key is set' if os.environ.get('AZURE_SPEECH_KEY') or s.get('azure', {}).get('key')
                                      else 'no key'))
            print('google      %s' % ('a key is set' if os.environ.get('GOOGLE_TTS_KEY') or s.get('google', {}).get('key')
                                      else 'no key'))
            return EXIT_OK
        if a.command == 'text':
            cues = read_cues(ffmpeg, a.subs)
            lang, why = subtitle_language(a.subs, cues, rules, a.language)
            if a.json:
                print(json.dumps({'language': lang, 'why': why, 'cues': cues}, ensure_ascii=False, indent=1))
            else:
                print('%s: %d cues, language %s (%s)' % (a.subs, len(cues), lang, why))
                for c in cues:
                    print('%5d %s  %s%s%s' % (c['n'], tracks_time(c['start']), ('[%s] ' % c['speaker']) if c.get('speaker') else '',
                                          c['text'] or '(not read: %s)' % c['kind'],
                                            ('   [left out: %s]' % '; '.join(c['removed'])) if c['removed'] else ''))
            return EXIT_OK
        a.voice_given = bool(a.voice)                  # --voice chose an engine: cast only within it
        if not a.voice:
            a.voice = ['onecore'] if a.command == 'sample' else 'onecore'
        if a.command == 'render':
            s = render(a, rules, ffmpeg, ffprobe, log)
            outs = [s]
        else:
            cues = read_cues(ffmpeg, a.subs or a.film, a.sub_stream if not a.subs else None)
            start = a.start if a.start is not None else best_window(cues, a.seconds)
            d = a.out or os.path.dirname(os.path.abspath(a.film))
            os.makedirs(d, exist_ok=True)
            outs = []
            for v in a.voice:
                o = os.path.join(d, '%s.sample.%s.mka' % (os.path.splitext(os.path.basename(a.film))[0],
                                                           re.sub(r'[^\w.-]+', '_', v)))
                outs.append(render(a, rules, ffmpeg, ffprobe, log, start, a.seconds, o, v))
                outs[-1]['sample_start'] = start
        if a.report:
            with open(a.report, 'w', encoding='utf-8') as f:
                json.dump(outs if len(outs) > 1 else outs[0], f, ensure_ascii=False, indent=1)
        if a.json:
            print(json.dumps(outs if a.command == 'sample' else outs[0], ensure_ascii=False, indent=1))
        else:
            for s in outs:
                print(describe(s))
        return EXIT_FAILED if any(s['read'] == 0 for s in outs) else EXIT_OK
    except SpokenError as e:
        print('ERROR: ' + e.message, file=sys.stderr)
        return e.code


if __name__ == '__main__':
    sys.exit(main())
