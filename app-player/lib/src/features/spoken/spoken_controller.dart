// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Spoken subtitles made by the laptop (0.56.0, our cards of 2026-11-14; the design notes of the player "Version 0.56.0"):
/// the settings (this laptop's `spoken.json` in the state folder: the provider, its key, the voices; never in a show
/// file, a log or an export) and the preparation: when the feature is on, every film of the open show that plays its
/// own versions gets its spoken version ("EL - SUB", phones only) made in the background, one film after the other,
/// never while a film is loaded (a film stops the laptop voice; the line is asked again after it), from the cache when
/// it was made before. Off by default, no provider until we choose; anything that fails leaves the film as it
/// was.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:player_core/player_core.dart';

/// This laptop's spoken-subtitle settings.
class SpokenSettings {
  SpokenSettings({
    this.on = false,
    this.provider = '',
    this.lang = 'ell',
    this.lang2 = '',
    this.steps = 16,
    this.threads = 4,
    this.googleKey = '',
    this.googleKeyFile = '',
    this.azureKey = '',
    this.azureRegion = '',
    this.delayS,
    this.level = spokenTargetLufs,
    this.speed = spokenBaseRate,
    this.underOn = true,
    this.underLevel = spokenUnderDefault,
    Map<String, int>? allowance,
    Map<String, Map<String, String>>? tables,
  })  : allowance = allowance ?? {},
        tables = tables ?? {};

  bool on;

  /// '' (none: the default), `supertonic`, `google`, `azure`.
  String provider;

  /// The language read (ISO 639-3), Greek first.
  String lang;

  /// 0.57.8 (our card "Player change: two languages", 2026-11-26): a second language read on its own phone
  /// place (ISO 639-3; '' = none, the default), from Describa's reader file only (`<film_id>.<lang>.reader.srt`).
  /// `lang2` in spoken.json.
  String lang2;

  /// The second language when it is set and not the first.
  String? get second => lang2.length == 3 && lang2 != lang ? lang2 : null;

  /// Supertonic: its steps and threads.
  int steps, threads;
  String googleKey, azureKey, azureRegion;

  /// Our Google key file (its path only: the key is read from it at each request, never copied here).
  String googleKeyFile;

  /// 0.56.1: the reading delay (s) Settings fix, -0.50..+1.50 in steps of 0.05; null: Auto (measured per film, the
  /// default). `"delay"` in spoken.json: "auto" or the number.
  double? delayS;

  /// 0.57.4 (S, 2026-11-24): the track's level (LUFS, [spokenLevels]), the pace of every line ([spokenSpeeds])
  /// and the Original under the voice: on or off (the card: "on/off switches"), and its level (`low`, `medium`:
  /// [spokenUnderDb]). `level`, `speed`, `under_on`, `under_level` in spoken.json.
  double level;
  double speed;
  bool underOn;
  String underLevel;

  /// The Original under the voice in dB under its own level, null when off.
  double? get underDb => underOn ? spokenUnderDb[underLevel] : null;

  /// The operator's monthly allowance per cloud provider (absent: the free allowance).
  final Map<String, int> allowance;

  /// The voice table per provider (absent slots: the provider's defaults).
  final Map<String, Map<String, String>> tables;

  Map<String, String> tableOf(String provider) => {...defaultVoiceTable(provider), ...?tables[provider]};

  int allowanceOf(String provider) => allowance[provider] ?? UsageMeter.freeAllowance(provider);

  /// The key of [provider] is typed.
  bool hasKey(String provider) => switch (provider) {
        'google' => googleKey.trim().isNotEmpty || (googleKeyFile.trim().isNotEmpty && File(googleKeyFile.trim()).existsSync()),
        'azure' => azureKey.trim().isNotEmpty && azureRegion.trim().isNotEmpty,
        _ => true,
      };

  static SpokenSettings load(String path) {
    try {
      final j = jsonDecode(File(path).readAsStringSync());
      if (j is! Map) return SpokenSettings();
      return SpokenSettings(
        on: j['on'] == true,
        provider: ttsProviderIds.contains(j['provider']) ? j['provider'] as String : '',
        lang: j['lang'] is String && (j['lang'] as String).length == 3 ? j['lang'] as String : 'ell',
        lang2: j['lang2'] is String && (j['lang2'] as String).length == 3 ? j['lang2'] as String : '',
        steps: supertonicSteps.contains(j['steps']) ? j['steps'] as int : 16,
        threads: j['threads'] is int && (j['threads'] as int) > 0 && (j['threads'] as int) <= 16 ? j['threads'] as int : 4,
        googleKey: j['google_key'] is String ? j['google_key'] as String : '',
        googleKeyFile: j['google_key_file'] is String ? j['google_key_file'] as String : '',
        azureKey: j['azure_key'] is String ? j['azure_key'] as String : '',
        azureRegion: j['azure_region'] is String ? j['azure_region'] as String : '',
        delayS: j['delay'] is num ? snapReadingDelay(j['delay'] as num) : null,
        level: j['level'] is num && spokenLevels.contains((j['level'] as num).toDouble()) ? (j['level'] as num).toDouble() : spokenTargetLufs,
        speed: j['speed'] is num && spokenSpeeds.contains((j['speed'] as num).toDouble()) ? (j['speed'] as num).toDouble() : spokenBaseRate,
        underOn: j['under_on'] is bool ? j['under_on'] as bool : true,
        underLevel: j['under_level'] == 'low' || j['under_level'] == 'medium' ? j['under_level'] as String : spokenUnderDefault,
        allowance: {
          if (j['allowance'] is Map)
            for (final e in (j['allowance'] as Map).entries)
              if (e.value is int) '${e.key}': e.value as int,
        },
        tables: {
          if (j['voices'] is Map)
            for (final e in (j['voices'] as Map).entries)
              if (e.value is Map) '${e.key}': {for (final x in (e.value as Map).entries) '${x.key}': '${x.value}'},
        },
      );
    } on Object {
      return SpokenSettings();
    }
  }

  /// Our key file on the desktop (`google-tts-key.txt`, the decision of 2026-11-14 "store key in settings"): its path
  /// taken when no key and no key file are set (the path only; the key is read at each request). [desktops]: the
  /// folders looked in (tests); by default the user's Desktop and OneDrive's.
  bool takeDesktopKeyFile({List<String>? desktops}) {
    if (googleKey.trim().isNotEmpty || googleKeyFile.trim().isNotEmpty) return false;
    final sep = Platform.pathSeparator;
    final env = Platform.environment;
    for (final d in desktops ?? [for (final r in [env['USERPROFILE'], env['OneDrive']]) if (r != null && r.isNotEmpty) '$r${sep}Desktop']) {
      final f = File('$d${sep}google-tts-key.txt');
      if (f.existsSync()) {
        googleKeyFile = f.path;
        return true;
      }
    }
    return false;
  }

  /// The file's JSON: the keys are in it (this laptop's file only).
  Map<String, Object?> toJson() => {
        'on': on, 'provider': provider, 'lang': lang, 'lang2': lang2, 'steps': steps, 'threads': threads, //
        'google_key': googleKey, 'google_key_file': googleKeyFile, 'azure_key': azureKey, 'azure_region': azureRegion,
        'allowance': allowance, 'voices': tables, 'delay': delayS ?? 'auto',
        'level': level, 'speed': speed, 'under_on': underOn, 'under_level': underLevel,
      };

  /// What the log may say about them: never a key.
  Map<String, Object?> toLog() =>
      {'on': on, 'provider': provider, 'lang': lang, 'lang2': lang2, 'steps': steps, 'threads': threads, 'key': hasKey(provider), 'delay': delayS ?? 'auto', //
        'level': level, 'speed': speed, 'under_on': underOn, 'under_level': underLevel};

  void save(String path) {
    final f = File(path);
    f.parent.createSync(recursive: true);
    final tmp = File('$path.part')..writeAsStringSync(const JsonEncoder.withIndent('  ').convert(toJson()), flush: true);
    tmp.renameSync(f.path);
  }
}

/// The laptop voice's files: `data\tts\inclusia_tts.exe` with its DLLs and `data\tts\supertonic3-int8\` next to the app
/// (the package), `AURACAST_TTS_DIR` (the same layout), or the developer's build and the research copy of the model.
({String exe, String model})? findLaptopVoice({String? exeDir}) {
  final sep = Platform.pathSeparator;
  final dirs = [
    Platform.environment['AURACAST_TTS_DIR'],
    '${exeDir ?? File(Platform.resolvedExecutable).parent.path}${sep}data${sep}tts',
  ];
  for (final d in dirs) {
    if (d == null || d.isEmpty) continue;
    final exe = '$d${sep}inclusia_tts.exe', model = '$d${sep}supertonic3-int8';
    if (File(exe).existsSync() && File('$model${sep}tts.json').existsSync()) return (exe: exe, model: model);
  }
  const devExe = r'C:\tools\tts_worker\inclusia_tts.exe';
  const devModel = r'C:\tools\tts\sherpa-supertonic3-int8';
  if (Platform.isWindows && File(devExe).existsSync() && File('$devModel\\tts.json').existsSync()) return (exe: devExe, model: devModel);
  return null;
}

/// What the Settings dialog shows about the preparation.
class SpokenView {
  const SpokenView({this.busy = false, this.film, this.done = 0, this.total = 0, this.paused = false, this.estimateS});

  final bool busy;

  /// The film being made, its lines done and its lines.
  final String? film;
  final int done, total;

  /// Waiting for the loaded film to end.
  final bool paused;

  /// The time the remaining films are expected to take (s).
  final double? estimateS;
}

/// What the controller needs from the app.
class SpokenHost {
  const SpokenHost({required this.stateDir, required this.state, required this.log, this.rules, this.ffprobe, this.mpvPath});

  final String stateDir;
  final PlayerState Function() state;
  final void Function(String type, Map<String, Object?> data) log;
  final TrackRules? Function()? rules;
  final String? ffprobe;
  final String? mpvPath;
}

class SpokenController extends ChangeNotifier {
  SpokenController(this.host)
      : settings = SpokenSettings.load('${host.stateDir}${Platform.pathSeparator}spoken.json')..takeDesktopKeyFile(),
        meter = UsageMeter('${host.stateDir}${Platform.pathSeparator}spoken${Platform.pathSeparator}usage.json'),
        cache = SpokenCache('${host.stateDir}${Platform.pathSeparator}spoken') {
    SpokenVersions.instance.underDb = settings.underDb;
    SpokenVersions.instance.secondLang = settings.second;
  }

  final SpokenHost host;
  SpokenSettings settings;
  final UsageMeter meter;
  final SpokenCache cache;
  SpokenView view = const SpokenView();

  TtsProvider? _provider;
  var _run = 0;
  String _sig = '';
  Show? _lastShow;
  String? _lastPath;
  Timer? _later;
  Completer<void>? _filmOver;

  String get _settingsPath => '${host.stateDir}${Platform.pathSeparator}spoken.json';

  /// The statuses of this run (the pre-show rows read them too).
  Map<String, SpokenStatus> get statuses => SpokenVersions.instance.statuses;

  bool get _filmLoaded => host.state().output == Output.film;

  /// New settings (Settings > Spoken subtitles): kept, and every film made again with them (from the cache what can).
  void apply(SpokenSettings s) {
    settings = s;
    // 0.57.4 (S): the Original under the voice, for the films laid over from now (a loaded film keeps what it had)
    SpokenVersions.instance.underDb = s.underDb;
    SpokenVersions.instance.secondLang = s.second;
    settings.save(_settingsPath);
    host.log('spoken_settings', s.toLog());
    _restart();
  }

  void _restart() {
    _run++;
    unawaited(_provider?.stop());
    _provider = null;
    SpokenVersions.instance.clear();
    _sig = '';
    _lastShow = null;
    view = const SpokenView();
    notifyListeners();
    if (settings.on) _schedule();
  }

  /// The player's state changed: a film loaded stops the laptop voice; another show or other versions start a pass.
  void onState(PlayerState s) {
    if (s.output == Output.film) {
      if (view.busy && _filmOver == null) {
        _filmOver = Completer<void>();
        unawaited(_provider?.stop());
        view = SpokenView(busy: true, film: view.film, done: view.done, total: view.total, paused: true, estimateS: view.estimateS);
        notifyListeners();
      }
      return;
    }
    if (_filmOver != null) {
      final c = _filmOver!;
      _filmOver = null;
      c.complete();
      view = SpokenView(busy: view.busy, film: view.film, done: view.done, total: view.total, estimateS: view.estimateS);
      notifyListeners();
    }
    if (!settings.on) return;
    // (the state ticks often; the show is a new object only when it changed)
    if (identical(s.show, _lastShow) && s.showPath == _lastPath) return;
    _lastShow = s.show;
    _lastPath = s.showPath;
    final sig = _signature(s);
    if (sig != _sig) {
      _sig = sig;
      _schedule();
    }
  }

  static String _signature(PlayerState s) =>
      '${s.showPath}\u0001${[for (final it in s.show.items) '${it.id}|${it.film}|${jsonEncode(it.extra['film_tracks'])}|${it.subtitles.join(';')}'].join('\u0002')}';

  void _schedule() {
    _later?.cancel();
    _later = Timer(const Duration(seconds: 2), () => unawaited(prepareAll()));
  }

  /// Waits while a film is loaded.
  Future<void> _ready() async {
    while (_filmLoaded) {
      final c = _filmOver ??= Completer<void>();
      await c.future.timeout(const Duration(seconds: 5), onTimeout: () {});
    }
  }

  TtsProvider? _makeProvider() {
    final sep = Platform.pathSeparator;
    switch (settings.provider) {
      case 'supertonic':
        final v = findLaptopVoice();
        if (v == null) return null;
        return SupertonicTts(
            scratch: cache.scratch,
            steps: settings.steps,
            startWorker: () => ProcessTtsWorker.start(v.exe, v.model, threads: settings.threads));
      case 'google':
        return GoogleTts(key: settings.googleKey, keyFile: settings.googleKeyFile.trim().isEmpty ? null : settings.googleKeyFile.trim());
      case 'azure':
        return AzureTts(key: settings.azureKey, region: settings.azureRegion);
    }
    assert(sep.isNotEmpty);
    return null;
  }

  /// The expected time for [chars] characters in [lines] lines (s): Supertonic about RTF 1.0 at 16 steps with 4 threads
  /// on the festival laptop (measured 2026-11-14), a cloud provider its spacing per line.
  double estimateS(int chars, int lines) {
    final speech = chars / spokenCharsPerSecond;
    return switch (settings.provider) {
      'supertonic' => speech * settings.steps / 16 * (settings.threads >= 4 ? 1.0 : 1.6),
      'azure' => lines * 3.1,
      'google' => lines * 0.6,
      _ => 0,
    };
  }

  /// One pass over the open show: each film that has no ready version gets one (or a reason).
  Future<void> prepareAll() async {
    if (!settings.on) return;
    final run = ++_run;
    final st = host.state();
    final show = st.show;
    final films = [for (final it in show.items) if (!it.isIntermission && it.film.isNotEmpty) it];
    if (settings.provider.isEmpty || !ttsProviderIds.contains(settings.provider)) {
      for (final it in films) {
        SpokenVersions.instance.set(it.id, const SpokenStatus.notReady('off'));
      }
      notifyListeners();
      return;
    }
    if (!settings.hasKey(settings.provider)) {
      for (final it in films) {
        SpokenVersions.instance.set(it.id, const SpokenStatus.notReady('no_key'));
      }
      notifyListeners();
      return;
    }
    final provider = _provider ??= _makeProvider();
    if (provider == null) {
      for (final it in films) {
        SpokenVersions.instance.set(it.id, const SpokenStatus.notReady('no_voice'));
      }
      notifyListeners();
      return;
    }
    // the estimate of what is left (the films' text, before anything is asked)
    var left = 0.0;
    for (final it in films) {
      final s = SpokenScript.find(show.resolve(it.film), settings.lang, subtitles: subtitleFileIn([for (final f in it.subtitles) show.resolve(f)], settings.lang));
      if (s != null) left += estimateS(s.characters, s.lines.length);
      // 0.57.8: the second language's reader file
      final s2 = settings.second == null ? null : SpokenScript.find(show.resolve(it.film), settings.second!);
      if (s2 != null) left += estimateS(s2.characters, s2.lines.length);
    }
    for (final it in films) {
      if (run != _run) return;
      final film = show.resolve(it.film);
      int? size;
      try {
        size = File(film).lengthSync();
      } on FileSystemException {
        size = null;
      }
      final raw = it.extra['film_tracks'];
      // a ready version stays laid over until its new result (the names between films never flap)
      final wasReady = SpokenVersions.instance.of(it.id)?.ready ?? false;
      if (!wasReady) SpokenVersions.instance.set(it.id, const SpokenStatus.working(0));
      view = SpokenView(busy: true, film: it.displayTitle, estimateS: left, paused: _filmLoaded);
      notifyListeners();
      final started = DateTime.now();
      final info = host.ffprobe == null ? null : await probeForSpoken(host.ffprobe!, film);
      // (0.57.8: one builder per language: its progress goes to that language's status)
      SpokenBuilder builderFor(void Function(SpokenStatus s)? working) => SpokenBuilder(
            provider: provider,
            cache: cache,
            meter: meter,
            allowance: settings.allowanceOf(provider.id),
            ready: _ready,
            cancelled: () => run != _run,
            // 0.57.4 (S): the level and the pace of Settings
            targetLufs: settings.level,
            baseRate: settings.speed,
            onProgress: (done, total, sent) {
              if (run != _run) return;
              working?.call(SpokenStatus.working(total == 0 ? 0 : done / total));
              view = SpokenView(busy: true, film: it.displayTitle, done: done, total: total, estimateS: left, paused: _filmOver != null);
              notifyListeners();
            },
          );
      final builder = builderFor(wasReady ? null : (s) => SpokenVersions.instance.set(it.id, s));
      final s = await prepareSpokenVersion(
        item: it,
        film: film,
        raw: raw,
        size: size,
        builder: builder,
        lang: settings.lang,
        table: settings.tableOf(provider.id),
        info: info,
        subtitleFiles: [for (final f in it.subtitles) show.resolve(f)],
        rules: host.rules?.call(),
        // 0.56.1: the reading delay, measured once per film on its dialogue with the package's mpv (never while a film
        // is loaded: stopped and measured again after it), or Settings' fixed value
        delays: ReadingDelayFinder(
          cache: cache,
          mpv: host.mpvPath,
          ready: _ready,
          stop: () => _filmLoaded || run != _run,
          cancelled: () => run != _run,
        ),
        fixedDelayS: settings.delayS,
      );
      if (run != _run) return;
      SpokenVersions.instance.set(it.id, s);
      final t = s.version?.track;
      if (t != null) left -= estimateS(t.characters, t.lines);
      // characters only: never the text, never a key
      host.log('spoken_prepare', {
        'item': it.id,
        'title': it.displayTitle,
        'provider': provider.id,
        'ready': s.ready,
        if (!s.ready) 'why': s.why,
        if (t != null) ...{'lines': t.lines, 'characters': t.characters, 'sent': t.sent, 'reused': t.reused, 'usb': s.version!.place.usb, 'cut': t.cut},
        // 0.56.1: the reading delay used (delay_s, delay_source, match_score, ...)
        if (t != null) ...t.delay.toJson(),
        'ms': DateTime.now().difference(started).inMilliseconds,
        // 0.57.8: the language, and the provider's characters this month (we see any cost)
        'lang': settings.lang,
        if (provider.cloud) 'month_sent': meter.sent(provider.id),
      });
      notifyListeners();
      // 0.57.8 (our card "Player change: two languages"): the second language on its own phone place
      final lang2 = settings.second;
      if (lang2 == null || run != _run) continue;
      final started2 = DateTime.now();
      final wasReady2 = SpokenVersions.instance.ofSecond(it.id)?.ready ?? false;
      if (!wasReady2) SpokenVersions.instance.setSecond(it.id, const SpokenStatus.working(0));
      final s2 = await prepareSpokenVersion(
        item: it,
        film: film,
        raw: raw,
        size: size,
        builder: builderFor(wasReady2 ? null : (x) => SpokenVersions.instance.setSecond(it.id, x)),
        lang: lang2,
        table: settings.tableOf(provider.id),
        info: info,
        rules: host.rules?.call(),
        delays: ReadingDelayFinder(
          cache: cache,
          mpv: host.mpvPath,
          ready: _ready,
          stop: () => _filmLoaded || run != _run,
          cancelled: () => run != _run,
        ),
        fixedDelayS: settings.delayS,
        second: true,
        afterFirst: s.ready,
      );
      if (run != _run) return;
      SpokenVersions.instance.setSecond(it.id, s2);
      final t2 = s2.version?.track;
      if (t2 != null) left -= estimateS(t2.characters, t2.lines);
      host.log('spoken_prepare', {
        'item': it.id,
        'title': it.displayTitle,
        'provider': provider.id,
        'ready': s2.ready,
        if (!s2.ready) 'why': s2.why,
        if (t2 != null) ...{'lines': t2.lines, 'characters': t2.characters, 'sent': t2.sent, 'reused': t2.reused, 'usb': s2.version!.place.usb, 'cut': t2.cut},
        if (t2 != null) ...t2.delay.toJson(),
        'ms': DateTime.now().difference(started2).inMilliseconds,
        'lang': lang2,
        'second': true,
        if (provider.cloud) 'month_sent': meter.sent(provider.id),
      });
      notifyListeners();
    }
    if (run == _run) {
      unawaited(provider.stop());
      view = const SpokenView();
      notifyListeners();
    }
  }

  /// A listening sample of [voice] (a fixed sentence; from the cache after the first time), played on the laptop's
  /// own output. Never while a film is loaded. Null when played, else why not.
  Future<String?> sample(String provider, String voice) async {
    if (_filmLoaded) return 'film';
    final p = provider == settings.provider ? (_provider ??= _makeProvider()) : null;
    if (p == null) return provider == 'supertonic' ? 'no_voice' : 'no_key';
    final text = settings.lang == 'ell' ? 'Καλησπέρα σας. Αυτή είναι η φωνή που θα διαβάσει τους υπότιτλους.' : 'Good evening. This is the voice that reads the subtitles.';
    final ask = TtsAsk(text: text, voice: voice, lang: settings.lang);
    final key = SpokenCache.clipKey(p.cacheTag, ask);
    try {
      var clip = cache.clip(key);
      if (clip == null) {
        if (p.cloud && !meter.allows(p.id, text.length, settings.allowanceOf(p.id))) return 'limit';
        clip = await p.speak(ask);
        cache.putClip(key, clip);
        if (p.cloud) meter.add(p.id, text.length);
        notifyListeners();
      }
      final f = File('${cache.scratch}${Platform.pathSeparator}sample.wav');
      f.parent.createSync(recursive: true);
      f.writeAsBytesSync(wav16(toPcm16(clip.samples), rate: clip.rate));
      final mpv = host.mpvPath;
      if (mpv == null) return 'no_player';
      await Process.start(mpv, ['--no-config', '--no-video', '--force-window=no', '--really-quiet', f.path]);
      return null;
    } on TtsException catch (e) {
      return e.code;
    } finally {
      if (!view.busy) unawaited(p.stop());
    }
  }

  @override
  void dispose() {
    _run++;
    _later?.cancel();
    unawaited(_provider?.stop());
    super.dispose();
  }
}
