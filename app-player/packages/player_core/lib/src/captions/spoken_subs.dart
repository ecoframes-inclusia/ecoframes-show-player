// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Spoken subtitles from the player (0.36.0, P12c; ADR-0026 point 3, tools/media/README.md "Spoken subtitles"):
/// media's `spoken_subs.py` reads the film's translated subtitles with a voice over the film lowered 10 dB and
/// writes one more audio version (role spoken, "Cinema EL SUB"). The player lists the voices, makes the 60 s
/// listening samples, renders the version, and adds it to a copy of the film with ffmpeg (stream copy), which
/// the operator then uses for the film. Short processes of their own, never during a film.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// The script and the Python that runs it.
class MediaTools {
  const MediaTools({required this.python, required this.script});

  final String python;
  final String script;

  /// `spoken_subs.py` from `AURACAST_MEDIA_TOOLS`, a `tools/media` above [from] (the repository), or the
  /// package's `data/media` next to the app; a Python from `AURACAST_PY`, the tools venv, or the PATH.
  static Future<MediaTools?> find({String? from, String? exeDir}) async {
    final script = findSpokenSubs(from: from, exeDir: exeDir);
    if (script == null) return null;
    final py = await findPython();
    return py == null ? null : MediaTools(python: py, script: script);
  }
}

String? findSpokenSubs({String? from, String? exeDir}) => findMediaScript('spoken_subs.py', from: from, exeDir: exeDir);

/// One of media's tools ([name]: `spoken_subs.py`, `dcp.py`) from `AURACAST_MEDIA_TOOLS`, a `tools/media` above
/// [from] (the repository), or the package's `data/media` next to the app.
String? findMediaScript(String name, {String? from, String? exeDir}) {
  final sep = Platform.pathSeparator;
  final env = Platform.environment['AURACAST_MEDIA_TOOLS'];
  if (env != null && File('$env$sep$name').existsSync()) return '$env$sep$name';
  var d = Directory(from ?? Directory.current.path).absolute;
  for (var i = 0; i < 8; i++) {
    final f = File('${d.path}${sep}tools${sep}media$sep$name');
    if (f.existsSync()) return f.path;
    if (d.parent.path == d.path) break;
    d = d.parent;
  }
  final x = exeDir ?? File(Platform.resolvedExecutable).parent.path;
  final p = File('$x${sep}data${sep}media$sep$name');
  return p.existsSync() ? p.path : null;
}

Future<String?> findPython() async {
  final env = Platform.environment['AURACAST_PY'];
  if (env != null && File(env).existsSync()) return env;
  const venv = r'C:\tools\python\python.exe';
  if (Platform.isWindows && File(venv).existsSync()) return venv;
  for (final p in Platform.isWindows ? const ['python', 'py'] : const ['python3', 'python']) {
    try {
      final r = await Process.run(p, ['--version']).timeout(const Duration(seconds: 10));
      if (r.exitCode == 0 && '${r.stdout}${r.stderr}'.contains('Python 3')) return p;
    } on ProcessException {
      continue;
    } on TimeoutException {
      continue;
    }
  }
  return null;
}

/// One voice the operator can choose: `onecore/Microsoft Stefanos`, `chatterbox`, `azure/el-GR-NestorasNeural`,
/// `tone`.
class SpokenVoice {
  const SpokenVoice(this.spec, this.label, {this.offline = true, this.lang});

  /// The `--voice` value.
  final String spec;
  final String label;

  /// Offline (a cloud voice sends the subtitles' text while the film is prepared, never during a show).
  final bool offline;

  /// Its language tag (`el-GR`), when known.
  final String? lang;

  @override
  String toString() => spec;
}

/// The cloud voices offered when a key is set, by engine and language (the README's; others can be typed).
const cloudVoices = {
  'azure': {
    'ell': ['el-GR-NestorasNeural', 'el-GR-AthinaNeural'],
    'eng': ['en-GB-RyanNeural', 'en-GB-SoniaNeural'],
  },
  'google': {
    'ell': ['el-GR-Wavenet-B'],
    'eng': ['en-GB-Wavenet-B'],
  },
};

/// `spoken_subs.py voices` as a list: the OneCore voices one by one (those of [lang] first: an ISO 639-3 code,
/// matched by its BCP 47 region), Chatterbox when installed, the cloud voices when a key is set, the test tone.
List<SpokenVoice> parseVoices(String text, {String? lang}) {
  final out = <SpokenVoice>[];
  final region = lang == null ? null : spokenRegion[lang];
  for (final l in const LineSplitter().convert(text)) {
    final m = RegExp(r'^(\w+)\s+(.*)$').firstMatch(l.trim());
    if (m == null) continue;
    final engine = m[1]!, rest = m[2]!.trim();
    switch (engine) {
      case 'onecore':
        final vs = [
          for (final v in RegExp(r'([^;()]+?) \(([A-Za-z]{2,3}-[A-Za-z0-9]+)\)').allMatches(rest)) SpokenVoice('onecore/${v[1]!.trim()}', v[1]!.trim(), lang: v[2]),
        ];
        vs.sort((a, b) => (a.lang == region ? 0 : 1).compareTo(b.lang == region ? 0 : 1));
        out.addAll(vs);
      case 'chatterbox':
        if (!rest.startsWith('not installed')) out.add(const SpokenVoice('chatterbox', 'Chatterbox Multilingual'));
      case 'azure' || 'google':
        if (rest.startsWith('a key')) {
          for (final n in cloudVoices[engine]![lang] ?? const <String>[]) {
            out.add(SpokenVoice('$engine/$n', '${engine == 'azure' ? 'Azure' : 'Google'} $n', offline: false));
          }
        }
      case 'tone':
        out.add(const SpokenVoice('tone', 'Test tone'));
    }
  }
  return out;
}

/// spoken_subs.py's LANG_REGION (the voices' regions by ISO 639-3).
const spokenRegion = {
  'ell': 'el-GR', 'eng': 'en-GB', 'fra': 'fr-FR', 'deu': 'de-DE', 'spa': 'es-ES', 'ita': 'it-IT', 'por': 'pt-PT', //
  'nld': 'nl-NL', 'swe': 'sv-SE', 'fin': 'fi-FI', 'dan': 'da-DK', 'nor': 'nb-NO', 'tur': 'tr-TR', 'pol': 'pl-PL',
};

/// A subtitle source for the voice: a file, or the film's text track [stream].
class SpokenSource {
  const SpokenSource.file(String this.path) : stream = null;
  const SpokenSource.film(int this.stream) : path = null;

  final String? path;
  final int? stream;

  List<String> get args => path != null ? ['--subs', path!] : ['--sub-stream', '$stream'];
}

/// What a render or a sample made (the script's JSON summary).
class SpokenResult {
  const SpokenResult({required this.out, required this.summary});

  final String out;
  final Map<String, Object?> summary;

  int get cues => _i('cues');
  int get read => _i('read');
  int get spedUp => _i('sped_up');
  int get intoGap => _i('into_gap');
  int get shortened => _i('shortened');
  int get didNotFit => _i('did_not_fit');
  String get voice => '${summary['voice'] ?? ''}';
  String get language => '${summary['language'] ?? ''}';
  bool get offline => summary['offline'] != false;
  int _i(String k) => (summary[k] as num?)?.toInt() ?? 0;
}

/// A run that failed: the script's exit code and its last lines.
class SpokenSubsException implements Exception {
  const SpokenSubsException(this.code, this.message);

  /// 1 failed, 2 usage, 3 no voice for the language, -1 not started or stopped.
  final int code;
  final String message;

  @override
  String toString() => 'spoken_subs ($code): $message';
}

/// Runs spoken_subs.py. [onLine] hears its progress (stderr).
class SpokenSubs {
  SpokenSubs(this.tools, {this.onLine});

  final MediaTools tools;
  final void Function(String line)? onLine;
  Process? _p;
  var _stopped = false;

  Future<List<SpokenVoice>> voices({String? lang}) async {
    final r = await Process.run(tools.python, [tools.script, 'voices'], stdoutEncoding: utf8).timeout(const Duration(minutes: 1));
    if (r.exitCode != 0) throw SpokenSubsException(r.exitCode, '${r.stderr}'.trim());
    return parseVoices('${r.stdout}', lang: lang);
  }

  /// 60 s samples, one per voice, in [outDir] (the minute with the most lines unless [startS]).
  Future<List<SpokenResult>> sample(String film, SpokenSource src, List<String> voices, {required String outDir, String? lang, double? startS, double seconds = 60}) async {
    final j = await _run([
      'sample', film, ...src.args, for (final v in voices) ...['--voice', v], '--out', outDir, '--seconds', '$seconds', //
      if (startS != null) ...['--start', '$startS'], if (lang != null) ...['--language', lang], '--json',
    ]);
    final list = j is List ? j : [j];
    return [for (final x in list) if (x is Map) SpokenResult(out: '${x['out']}', summary: x.cast<String, Object?>())];
  }

  /// The whole version into [out] (`.mka`), its per-cue report next to it.
  Future<SpokenResult> render(String film, SpokenSource src, String voice, {required String out, String? lang}) async {
    final j = await _run([
      'render', film, ...src.args, '--voice', voice, '--out', out, '--report', out.replaceFirst(RegExp(r'\.mka$'), '.report.json'), //
      if (lang != null) ...['--language', lang], '--json',
    ]);
    if (j is! Map) throw const SpokenSubsException(1, 'no summary');
    return SpokenResult(out: '${j['out'] ?? out}', summary: j.cast<String, Object?>());
  }

  /// Stops a run (the operator's Cancel).
  void stop() {
    _stopped = true;
    _p?.kill();
  }

  Future<Object?> _run(List<String> args) async {
    _stopped = false;
    final p = await Process.start(tools.python, [tools.script, ...args], environment: const {'PYTHONIOENCODING': 'utf-8'});
    _p = p;
    final tail = <String>[];
    final out = p.stdout.transform(utf8.decoder).join();
    final err = p.stderr.transform(utf8.decoder).transform(const LineSplitter()).forEach((l) {
      tail.add(l);
      if (tail.length > 8) tail.removeAt(0);
      onLine?.call(l);
    });
    final code = await p.exitCode;
    final text = (await out).trim();
    await err;
    _p = null;
    if (_stopped) throw const SpokenSubsException(-1, 'stopped');
    Object? j;
    try {
      j = text.isEmpty ? null : jsonDecode(text);
    } on FormatException {
      j = null;
    }
    // exit 1 with a summary: a voice that read nothing; the caller decides
    if (j == null || (code != 0 && code != 1)) throw SpokenSubsException(code, tail.join('\n'));
    return j;
  }
}

/// [film] with [spoken] added as its last audio track, by stream copy, into [out] (Matroska): every track of
/// the film kept, the spoken track's language and title with it. Null when done, else ffmpeg's last lines.
Future<String?> addSpokenTrack(String ffmpeg, String film, String spoken, String out) async {
  final r = await Process.run(ffmpeg, [
    '-v', 'error', '-nostdin', '-y', '-i', film, '-i', spoken, //
    '-map', '0', '-map', '1:a:0', '-c', 'copy', '-map_metadata', '0', out,
  ], stderrEncoding: const Utf8Codec(allowMalformed: true));
  if (r.exitCode == 0) return null;
  final lines = const LineSplitter().convert('${r.stderr}');
  return lines.skip(lines.length > 6 ? lines.length - 6 : 0).join('\n');
}

/// The spoken version's file names next to [film]: `<stem>.spoken.<lang>.mka` and `<stem>.spoken.mkv`.
({String mka, String mkv}) spokenNames(String film, String lang) {
  final sep = film.contains('\\') ? '\\' : '/';
  final i = film.lastIndexOf(sep);
  final dir = i < 0 ? '' : film.substring(0, i + 1);
  final name = film.substring(i + 1);
  final dot = name.lastIndexOf('.');
  final stem = dot > 0 ? name.substring(0, dot) : name;
  return (mka: '$dir$stem.spoken.$lang.mka', mkv: '$dir$stem.spoken.mkv');
}
