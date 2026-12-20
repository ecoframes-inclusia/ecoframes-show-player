// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Spoken subtitles made by the laptop (0.56.0): the voices. One adapter per provider, chosen in Settings:
/// - `supertonic`: Supertonic 3 on this laptop (offline, free, no account): the package's `inclusia_tts.exe` (sherpa-onnx's
///   C API) at below-normal priority, never while a film plays;
/// - `google`: Google Cloud Text-to-Speech, the Chirp 3: HD voices (REST, an API key);
/// - `azure`: Microsoft Azure Speech, the neural voices (REST, a key and its region).
///
/// The keys are the operator's, typed in Settings: they travel in a request header only, never in a URL, a log, an
/// error text or a file the player writes (show files, exports, caches).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../voice/wav_io.dart';

/// One request: [text] in [voice] (the provider's own id) at [rate] (1.0 = the voice's own pace, faster above).
class TtsAsk {
  const TtsAsk({required this.text, required this.voice, this.rate = 1.0, this.lang = 'ell'});

  final String text;
  final String voice;
  final double rate;

  /// ISO 639-3.
  final String lang;
}

/// Why a request failed: `no_key`, `bad_key`, `offline`, `quota` (the provider's limit), `limit` (the operator's
/// monthly allowance), `too_long`, `http`, `engine` (the laptop voice), `stopped` (a film started: the line is asked
/// again later).
class TtsException implements Exception {
  const TtsException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => 'tts $code: $message';
}

/// A provider's answer to a POST: its status and body.
typedef TtsHttpReply = ({int status, Uint8List body});

/// Sends a POST (tests give their own; no network in tests).
typedef TtsHttp = Future<TtsHttpReply> Function(Uri url, Map<String, String> headers, List<int> body);

/// The default [TtsHttp]: dart:io, 30 s per request. A failure to connect is `offline`; nothing of the request (its
/// headers hold the key) is put in the error.
Future<TtsHttpReply> ioHttp(Uri url, Map<String, String> headers, List<int> body) async {
  final c = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final rq = await c.postUrl(url).timeout(const Duration(seconds: 30));
    headers.forEach(rq.headers.set);
    rq.add(body);
    final rs = await rq.close().timeout(const Duration(seconds: 30));
    final b = BytesBuilder(copy: false);
    await for (final x in rs.timeout(const Duration(seconds: 60))) {
      b.add(x);
    }
    return (status: rs.statusCode, body: b.takeBytes());
  } on SocketException {
    throw TtsException('offline', 'cannot reach ${url.host}');
  } on HandshakeException {
    throw TtsException('offline', 'no secure connection to ${url.host}');
  } on TimeoutException {
    throw TtsException('offline', '${url.host} did not answer');
  } on HttpException {
    throw TtsException('offline', 'the connection to ${url.host} broke');
  } finally {
    c.close(force: true);
  }
}

/// A voice provider.
abstract class TtsProvider {
  /// `supertonic`, `google`, `azure`.
  String get id;

  /// Works without the internet.
  bool get offline;

  /// Sends the text to a company (the privacy note) and counts against a monthly allowance.
  bool get cloud => !offline;

  /// The fastest rate asked for (our 1.3x; 0.57.4 (S): 1.4x, the builder's own limit applies too).
  double get maxRate => 1.4;

  /// The least time between two requests (the provider's rate limit).
  Duration get spacing => Duration.zero;

  /// The most UTF-8 bytes of text in one request.
  int get maxBytes => 4800;

  /// What else makes the same text sound different (the model and its steps): part of the cache key.
  String get cacheTag;

  /// The voice's clip for [a].
  Future<PcmClip> speak(TtsAsk a);

  /// Stops a request in progress (it fails with `stopped`) and frees what the provider holds.
  Future<void> stop() async {}
}

PcmClip _wav(Uint8List bytes, String who) {
  final c = readPcmWav(bytes);
  if (c == null || c.samples.isEmpty) throw TtsException('http', '$who sent no audio');
  return c;
}

String _short(Uint8List body) {
  final t = utf8.decode(body, allowMalformed: true).replaceAll(RegExp(r'\s+'), ' ').trim();
  return t.length > 200 ? '${t.substring(0, 200)}...' : t;
}

// ---- Google Cloud Text-to-Speech, Chirp 3: HD -------------------------------------------------------------------

/// The Greek Chirp 3: HD voices (the research report of 2026-11-14): 14 women, 16 men.
const googleChirpFemale = [
  'Achernar', 'Aoede', 'Autonoe', 'Callirrhoe', 'Despina', 'Erinome', 'Gacrux', 'Kore', 'Laomedeia', 'Leda', //
  'Pulcherrima', 'Sulafat', 'Vindemiatrix', 'Zephyr',
];
const googleChirpMale = [
  'Achird', 'Algenib', 'Algieba', 'Alnilam', 'Charon', 'Enceladus', 'Fenrir', 'Iapetus', 'Orus', 'Puck', //
  'Rasalgethi', 'Sadachbia', 'Sadaltager', 'Schedar', 'Umbriel', 'Zubenelgenubi',
];

/// A Chirp 3: HD voice's id in a language (BCP 47): `el-GR-Chirp3-HD-Callirrhoe`.
String googleVoiceId(String star, {String region = 'el-GR'}) => '$region-Chirp3-HD-$star';

class GoogleTts extends TtsProvider {
  GoogleTts({this.key = '', this.keyFile, TtsHttp? http}) : _http = http ?? ioHttp;

  /// The key typed in Settings.
  final String key;

  /// Our key file (a text file holding the key): read at each request, never copied anywhere; it wins over
  /// [key] when set.
  final String? keyFile;
  final TtsHttp _http;

  /// The key for one request: from [keyFile] (its first line), else [key].
  String _key() {
    final f = keyFile?.trim();
    if (f == null || f.isEmpty) return key.trim();
    try {
      return const LineSplitter().convert(File(f).readAsStringSync()).map((l) => l.trim()).firstWhere((l) => l.isNotEmpty, orElse: () => '');
    } on FileSystemException {
      throw const TtsException('no_key', 'the Google key file cannot be read');
    }
  }

  @override
  String get id => 'google';
  @override
  bool get offline => false;

  /// 200 requests a minute.
  @override
  Duration get spacing => const Duration(milliseconds: 320);

  /// 5,000 bytes a request.
  @override
  int get maxBytes => 4800;
  @override
  String get cacheTag => 'google-v1';

  @override
  Future<PcmClip> speak(TtsAsk a) async {
    final k = _key();
    if (k.isEmpty) throw const TtsException('no_key', 'no Google key in Settings');
    if (utf8.encode(a.text).length > maxBytes) throw const TtsException('too_long', 'a line over 4,800 bytes');
    final region = a.voice.split('-').take(2).join('-');
    List<int> body(bool rate) => utf8.encode(jsonEncode({
          'input': {'text': a.text},
          'voice': {'languageCode': region, 'name': a.voice},
          'audioConfig': {
            'audioEncoding': 'LINEAR16', 'sampleRateHertz': 48000, //
            if (rate) 'speakingRate': double.parse(a.rate.toStringAsFixed(2)),
          },
        }));
    final url = Uri.https('texttospeech.googleapis.com', '/v1/text:synthesize');
    final headers = {'Content-Type': 'application/json; charset=utf-8', 'X-Goog-Api-Key': k};
    var r = await _http(url, headers, body(a.rate != 1.0));
    // a voice that takes no speaking rate: asked again at its own pace (the line is then cut to its window)
    if (r.status == 400 && a.rate != 1.0 && RegExp('speaking.?rate|pace', caseSensitive: false).hasMatch(_short(r.body))) {
      r = await _http(url, headers, body(false));
    }
    if (r.status == 200) {
      final j = jsonDecode(utf8.decode(r.body));
      final audio = j is Map ? j['audioContent'] : null;
      if (audio is! String) throw const TtsException('http', 'Google sent no audio');
      return _wav(base64.decode(audio), 'Google');
    }
    throw switch (r.status) {
      400 when _short(r.body).contains('API key') => const TtsException('bad_key', 'Google refused the key'),
      401 || 403 => TtsException('bad_key', 'Google refused the key (${r.status})'),
      429 => const TtsException('quota', "Google's limit was reached (429)"),
      _ => TtsException('http', 'Google answered ${r.status}: ${_short(r.body)}'),
    };
  }
}

// ---- Microsoft Azure Speech -------------------------------------------------------------------------------------

/// The Greek neural voices.
const azureGreekVoices = ['el-GR-AthinaNeural', 'el-GR-NestorasNeural'];

class AzureTts extends TtsProvider {
  AzureTts({required this.key, required this.region, TtsHttp? http, Future<void> Function(Duration)? wait})
      : _http = http ?? ioHttp,
        _wait = wait ?? Future<void>.delayed;

  final String key;

  /// The resource's region (`westeurope`).
  final String region;
  final TtsHttp _http;
  final Future<void> Function(Duration) _wait;

  @override
  String get id => 'azure';
  @override
  bool get offline => false;

  /// The free tier (F0): 20 requests in 60 s.
  @override
  Duration get spacing => const Duration(milliseconds: 3100);
  @override
  String get cacheTag => 'azure-v1';

  static String ssml(TtsAsk a) {
    final lang = a.voice.split('-').take(2).join('-');
    final pct = ((a.rate - 1) * 100).round();
    const esc = HtmlEscape(HtmlEscapeMode.element);
    return "<speak version='1.0' xml:lang='$lang'><voice name='${esc.convert(a.voice)}'>"
        "<prosody rate='${pct >= 0 ? '+' : ''}$pct%'>${esc.convert(a.text)}</prosody></voice></speak>";
  }

  @override
  Future<PcmClip> speak(TtsAsk a) async {
    if (key.trim().isEmpty) throw const TtsException('no_key', 'no Azure key in Settings');
    if (!RegExp(r'^[a-z0-9]+$').hasMatch(region.trim())) throw const TtsException('no_key', 'no Azure region in Settings');
    final url = Uri.https('${region.trim()}.tts.speech.microsoft.com', '/cognitiveservices/v1');
    final headers = {
      'Ocp-Apim-Subscription-Key': key.trim(),
      'Content-Type': 'application/ssml+xml',
      'X-Microsoft-OutputFormat': 'riff-48khz-16bit-mono-pcm',
      'User-Agent': 'EcoFramesShowPlayer',
    };
    for (var attempt = 0;; attempt++) {
      final r = await _http(url, headers, utf8.encode(ssml(a)));
      if (r.status == 200) return _wav(r.body, 'Azure');
      // F0 is throttled, never billed: wait and ask again
      if (r.status == 429 && attempt < 4) {
        await _wait(Duration(seconds: 10 * (attempt + 1)));
        continue;
      }
      throw switch (r.status) {
        401 || 403 => TtsException('bad_key', 'Azure refused the key (${r.status})'),
        429 => const TtsException('quota', "Azure's limit was reached (429)"),
        _ => TtsException('http', 'Azure answered ${r.status}: ${_short(r.body)}'),
      };
    }
  }
}

// ---- Supertonic 3 on this laptop ----------------------------------------------------------------------------------

/// The laptop voice's process: one request line in, one answer line out (`inclusia_tts.exe`'s protocol).
abstract class TtsWorker {
  Future<String> request(String line);
  void kill();
}

/// [TtsWorker] over `inclusia_tts.exe` (it sets its own below-normal priority).
class ProcessTtsWorker implements TtsWorker {
  ProcessTtsWorker._(this._p) {
    _lines = _p.stdout.transform(const Utf8Decoder(allowMalformed: true)).transform(const LineSplitter()).listen((l) {
      if (_waiting.isNotEmpty) _waiting.removeAt(0).complete(l);
    }, onDone: _ended, onError: (Object _) => _ended());
    _p.stderr.drain<void>();
    _p.exitCode.then((c) => _ended(c));
  }

  final Process _p;
  late final StreamSubscription<String> _lines;
  final _waiting = <Completer<String>>[];
  var _killed = false;

  /// The process ended: `stopped` when the player stopped it (a film), else an engine failure (never restarted in a
  /// loop).
  void _ended([int? code]) => _fail(_killed ? 'err stopped' : 'err the laptop voice ended${code == null ? '' : ' (exit $code)'}');

  /// Starts [exe] with the model in [modelDir]; waits for its `ready` line.
  static Future<ProcessTtsWorker> start(String exe, String modelDir, {int threads = 4}) async {
    final p = await Process.start(exe, ['--model', modelDir, '--threads', '$threads']);
    final w = ProcessTtsWorker._(p);
    final c = Completer<String>();
    w._waiting.add(c);
    final first = await c.future.timeout(const Duration(minutes: 2), onTimeout: () => 'err the voice did not start');
    if (!first.startsWith('ready')) {
      w.kill();
      throw TtsException('engine', first.replaceFirst(RegExp(r'^err\s*'), ''));
    }
    return w;
  }

  void _fail([String answer = 'err stopped']) {
    for (final c in _waiting) {
      if (!c.isCompleted) c.complete(answer);
    }
    _waiting.clear();
  }

  @override
  Future<String> request(String line) {
    final c = Completer<String>();
    _waiting.add(c);
    try {
      _p.stdin.add(utf8.encode('$line\n'));
    } on Object {
      _ended();
    }
    return c.future;
  }

  @override
  void kill() {
    _killed = true;
    _p.kill();
    _lines.cancel();
    _fail();
  }
}

/// Supertonic's ten voices: F1-F5 = speakers 0-4, M1-M5 = 5-9.
const supertonicVoices = ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9'];

/// The steps Settings offers (more: slower; 16 our "highest quality" default).
const supertonicSteps = [8, 16, 24, 32];

class SupertonicTts extends TtsProvider {
  SupertonicTts({required this.scratch, required this.startWorker, this.steps = 16});

  /// Where the worker writes each clip (read, then deleted).
  final String scratch;
  /// Starts the worker (the first request; again after a film stopped it).
  final Future<TtsWorker> Function() startWorker;
  final int steps;
  TtsWorker? _w;
  var _n = 0;

  @override
  String get id => 'supertonic';
  @override
  bool get offline => true;
  @override
  String get cacheTag => 'supertonic3-int8-s$steps';

  static const _langs = {'ell': 'el', 'eng': 'en', 'fra': 'fr', 'deu': 'de', 'spa': 'es', 'ita': 'it', 'por': 'pt', 'kor': 'ko'};

  @override
  Future<PcmClip> speak(TtsAsk a) async {
    final w = _w ??= await startWorker();
    final sep = Platform.pathSeparator;
    Directory(scratch).createSync(recursive: true);
    final out = '$scratch${sep}clip-$pid-${_n++}.wav';
    final text = a.text.replaceAll(RegExp(r'[\t\r\n]+'), ' ');
    final ans = await w.request([a.voice, a.rate.toStringAsFixed(2), '$steps', _langs[a.lang] ?? 'el', out, text].join('\t'));
    if (!ans.startsWith('ok')) {
      final why = ans.replaceFirst(RegExp(r'^err\s*'), '');
      if (why == 'stopped') {
        _w = null;
        throw const TtsException('stopped', 'the laptop voice was stopped');
      }
      if (why.startsWith('the laptop voice ended')) _w = null;
      throw TtsException('engine', why);
    }
    final f = File(out);
    try {
      return _wav(f.readAsBytesSync(), 'The laptop voice');
    } finally {
      if (f.existsSync()) f.deleteSync();
    }
  }

  @override
  Future<void> stop() async {
    _w?.kill();
    _w = null;
  }
}
