// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// One film's spoken subtitles (0.56.0) made as the player makes them, without its screens: the show's item read, its
// text found (Describa's reader pair next to the film, else its subtitle list in the language), its free phone place,
// the voices, the track built through the chosen voice into the cache, then the version laid over the item and the
// names and graph it would play printed.
//
//   dart run tool/make_spoken_track.dart --show <show.json> [--item <id>] [--cache <dir>] [--lang ell]
//       [--provider supertonic] [--steps 16] [--threads 4] [--tts-dir <dir with inclusia_tts.exe>] [--model <dir>]
//       [--cached-only true] [--delay auto|<s>] [--mpv <mpv.exe>]
//
// Supertonic only (the cloud voices need our key, typed in the player's Settings), or with --cached-only true
// any provider's clips already in --cache (google, azure: nothing is sent; a line not in the cache ends it). --cache:
// the player's `<state folder>\spoken` makes its next preparation instant (never write into our: use a copy).
// 0.56.1: --delay auto (the default) measures the film's reading delay with --mpv (default the pinned mpv in
// C:\tools\mpv), or a fixed delay in seconds. Exit 0 ready; 3 not ready (the reason printed); 2 a wrong argument.
import 'dart:io';

import 'package:player_core/player_core.dart';

/// A voice that only has the clips in the cache (`--cached-only true`): any other line ends the build.
class _CachedOnly extends TtsProvider {
  _CachedOnly(this.id, this.cacheTag);

  @override
  final String id;
  @override
  final String cacheTag;
  @override
  bool get offline => true;

  @override
  Future<PcmClip> speak(TtsAsk a) async =>
      throw TtsException('not_cached', 'not in the cache: ${a.text.length} characters, voice ${a.voice}, rate ${a.rate.toStringAsFixed(2)}');
}

Never _fail(String why, [int code = 2]) {
  stderr.writeln('make_spoken_track: $why');
  exit(code);
}

Future<void> main(List<String> argv) async {
  final a = <String, String>{};
  for (var i = 0; i + 1 < argv.length; i += 2) {
    if (!argv[i].startsWith('--')) _fail('unexpected argument ${argv[i]}');
    a[argv[i].substring(2)] = argv[i + 1];
  }
  final showPath = a['show'] ?? _fail('--show <show.json> is needed');
  final show = await ShowFile.load(showPath);
  final films = [for (final it in show.items) if (!it.isIntermission) it];
  final item = a['item'] == null ? films.firstOrNull : films.where((it) => it.id == a['item']).firstOrNull;
  if (item == null) _fail('no film item ${a['item'] ?? ''} in $showPath');
  final film = show.resolve(item.film);
  if (!File(film).existsSync()) _fail('the film is not there: $film');
  final sep = Platform.pathSeparator;
  final cache = SpokenCache(a['cache'] ?? 'G:${sep}cache${sep}player${sep}spoken');
  final lang = a['lang'] ?? 'ell';
  final steps = int.tryParse(a['steps'] ?? '') ?? 16;
  final threads = int.tryParse(a['threads'] ?? '') ?? 4;
  final ttsDir = a['tts-dir'] ?? r'C:\tools\tts_worker';
  final model = a['model'] ?? r'C:\tools\tts\sherpa-supertonic3-int8';
  final providerId = a['provider'] ?? 'supertonic';
  final TtsProvider provider;
  if (a['cached-only'] == 'true') {
    final tag = switch (providerId) {
      'google' => GoogleTts(key: '').cacheTag,
      'azure' => AzureTts(key: '', region: '').cacheTag,
      _ => SupertonicTts(scratch: cache.scratch, steps: steps, startWorker: () => throw StateError('cached only')).cacheTag,
    };
    provider = _CachedOnly(providerId, tag);
  } else {
    if (providerId != 'supertonic') _fail('only --provider supertonic here (or --cached-only true)');
    final exe = '$ttsDir${sep}inclusia_tts.exe';
    if (!File(exe).existsSync()) _fail('no $exe (app-player\\tools\\tts_worker\\build.ps1)');
    provider = SupertonicTts(scratch: cache.scratch, steps: steps, startWorker: () => ProcessTtsWorker.start(exe, model, threads: threads));
  }
  final delayArg = a['delay'] ?? 'auto';
  final fixedDelay = delayArg == 'auto' ? null : double.tryParse(delayArg) ?? _fail('--delay auto or seconds');
  final mpv = a['mpv'] ?? r'C:\tools\mpv-0.40.0\mpv.exe';
  final ffprobe = findFfmpegTool('ffprobe') ?? _fail('no ffprobe');
  final rulesPath = findTrackRules(start: Directory.current.path);
  final rules = rulesPath == null ? null : TrackRules.load(rulesPath);
  final info = await probeForSpoken(ffprobe, film);
  stdout.writeln('film: $film');
  stdout.writeln('audio tracks: ${info?.audioTracks}, ${info?.durationS.toStringAsFixed(1)} s');
  final script = SpokenScript.find(film, lang, subtitles: subtitleFileIn([for (final f in item.subtitles) show.resolve(f)], lang));
  if (script != null) {
    stdout.writeln('text: ${script.file} (${script.reader ? 'reader' : 'subtitles'}), ${script.lines.length} lines, ${script.characters} characters');
    if (script.voices.problems.isNotEmpty) stdout.writeln('voices file: ${script.voices.problems.join('; ')}');
    final v = assignVoices(script.lines, script.voices, defaultVoiceTable(providerId), providerId);
    stdout.writeln('voices: ${[for (final e in v.bySpeaker.entries) '${e.key}=${voiceWords(providerId, e.value)}'].join(', ')}');
    for (final n in v.notes) {
      stdout.writeln('note: $n');
    }
  }
  final aid = dialogueAidOf(item.extra['film_tracks']);
  stdout.writeln('reading delay: ${fixedDelay == null ? 'auto, measured on mpv audio track $aid with $mpv' : 'fixed ${fixedDelay.toStringAsFixed(2)} s'}');
  final started = DateTime.now();
  var lastPct = -1;
  final builder = SpokenBuilder(
    provider: provider,
    cache: cache,
    onProgress: (done, total, _) {
      final pct = done * 100 ~/ total;
      if (pct ~/ 5 != lastPct ~/ 5) {
        lastPct = pct;
        stdout.writeln('  $done / $total lines (${DateTime.now().difference(started).inSeconds} s)');
      }
    },
  );
  int? size;
  try {
    size = File(film).lengthSync();
  } on FileSystemException {
    size = null;
  }
  final s = await prepareSpokenVersion(
    item: item,
    film: film,
    raw: item.extra['film_tracks'],
    size: size,
    builder: builder,
    lang: lang,
    table: defaultVoiceTable(providerId),
    info: info,
    subtitleFiles: [for (final f in item.subtitles) show.resolve(f)],
    rules: rules,
    delays: ReadingDelayFinder(cache: cache, mpv: File(mpv).existsSync() ? mpv : null),
    fixedDelayS: fixedDelay,
  );
  await provider.stop();
  final v = s.version;
  if (v == null) {
    stdout.writeln('NOT READY: ${spokenWhyWords(s.why ?? '')} (${s.why})');
    exit(3);
  }
  final t = v.track;
  stdout.writeln('READY in ${DateTime.now().difference(started).inSeconds} s: ${t.path}');
  stdout.writeln('  ${t.lines} lines, ${t.characters} characters, sped up ${t.spedUp}, cut ${t.cut}, '
      'loudness ${t.lufs?.toStringAsFixed(1)} LUFS + ${t.gainDb.toStringAsFixed(1)} dB, ${t.durationS.toStringAsFixed(3)} s${t.reused ? ' (found again)' : ''}');
  final d = t.delay;
  stdout.writeln('  ${readingDelayWords(d)}: delay ${d.delayS.toStringAsFixed(2)} s, source ${d.source}'
      '${d.score == null ? '' : ', match score ${d.score!.toStringAsFixed(3)} at ${d.lagS?.toStringAsFixed(2)} s'}');
  if (d.parts.isNotEmpty) {
    stdout.writeln('  per 5-minute part: '
        '${[for (final p in d.parts) '${(p.fromS / 60).round()} min ${p.lagS == null ? '-' : '+${p.lagS!.toStringAsFixed(2)} s'}'].join(', ')}');
  }
  stdout.writeln('  ${v.name} on ${v.place.slot}, USB ${v.place.usb}, mpv audio track ${v.place.aid}');
  SpokenVersions.instance.set(item.id, s);
  final names = filmNamesOf(item, fileSize: size, show: show);
  stdout.writeln('names (${names.ready ? 'ready' : 'not ready: ${names.why?.en}'}):');
  for (final n in names.slots) {
    stdout.writeln('  ${n.slot} USB ${n.usbChannel + 1}${n.auracast ? ' Auracast' : ' phones'} "${n.name}" ${n.profileRole} "${n.programInfo}"');
  }
  final live = liveAudioOf(item, cardChannels: show.audio.channels, fileSize: size, layout: usbLayoutOf(show));
  stdout.writeln('live: ${live.live == null ? 'none (${live.why?.en})' : 'audio files ${live.live!.audioFiles}'}');
}
