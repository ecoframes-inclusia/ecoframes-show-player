// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// A show file with one film, made by the player's own plan code (no screens): the film read as the Sound and
// languages dialog reads it, its versions placed as a spec says, the record and the captions' choices written as the
// dialog writes them, then the new file read back with the player's parser and its plan printed.
//
//   dart run tool/make_show_item.dart --template <show.json> --spec <spec.json> --out <new.show.json>
//       [--rules <tracks_rules.json>] [--ffprobe <exe>] [--ffmpeg <exe>] [--force]
//
// The template's settings are kept (its items are replaced by the spec's film); --out is never the template and an
// existing --out is only replaced with --force. The spec (JSON):
//
//   {"id": "silver", "title": "...", "film": "D:/.../film.mkv", "hall": "ell",
//    "hall_line_out": {"level_db": -30},              // merged into the template's hall_line_out (optional)
//    "versions": [                                     // the rows in order: Auracast ones on positions 1..4
//      {"title": "Greek AD", "auracast": true, "name": "EL - AD", "program_info": "...", "el": "..."},
//      {"stream": 3, "auracast": false, "name": "EL - ORIG"}],   // a track by its title words or its stream
//    "captions_off": ["Εύκολη", "Easy"]}               // caption sources whose title, label or file has these words
//
// Exit 0 written and read back; 2 a wrong spec or film; 1 anything else.
import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';

Never _fail(String why, [int code = 2]) {
  stderr.writeln('make_show_item: $why');
  exit(code);
}

Map<String, String> _args(List<String> argv) {
  final out = <String, String>{};
  for (var i = 0; i < argv.length; i++) {
    final a = argv[i];
    if (!a.startsWith('--')) _fail('unexpected argument $a');
    if (a == '--force') {
      out['force'] = 'true';
    } else if (i + 1 < argv.length) {
      out[a.substring(2)] = argv[++i];
    } else {
      _fail('$a needs a value');
    }
  }
  return out;
}

bool _samePath(String a, String b) => File(a).absolute.path.toLowerCase() == File(b).absolute.path.toLowerCase();

/// The one audio track a spec row means: by its stream, else by words of its title (case and accents as written).
RecognisedTrack _track(FilmRecognition res, Map<String, Object?> row) {
  final audio = res.audio;
  String list() => [for (final t in audio) '  stream ${t.stream} ${t.language ?? '?'} ${t.role} "${t.title ?? ''}"'].join('\n');
  final s = row['stream'];
  if (s is int) {
    final t = audio.where((t) => t.stream == s).toList();
    if (t.length != 1) _fail('no audio stream $s; the film has:\n${list()}');
    return t.single;
  }
  final w = row['title'];
  if (w is! String || w.isEmpty) _fail('a version needs "stream" or "title": $row');
  final t = audio.where((t) => (t.title ?? '').toLowerCase().contains(w.toLowerCase())).toList();
  if (t.length != 1) _fail('"$w" matches ${t.length} audio tracks (one needed); the film has:\n${list()}');
  return t.single;
}

Future<void> main(List<String> argv) async {
  final a = _args(argv);
  final templatePath = a['template'] ?? _fail('--template is needed');
  final specPath = a['spec'] ?? _fail('--spec is needed');
  final outPath = a['out'] ?? _fail('--out is needed');
  if (_samePath(templatePath, outPath)) _fail('--out is the template: write a new file');
  if (File(outPath).existsSync() && a['force'] != 'true') _fail('$outPath exists (--force replaces it)');

  final root = (jsonDecode(File(templatePath).readAsStringSync()) as Map).cast<String, Object?>();
  final spec = (jsonDecode(File(specPath).readAsStringSync()) as Map).cast<String, Object?>();
  final film = spec['film'] as String? ?? _fail('the spec needs "film"');
  if (!File(film).existsSync()) _fail('film not found: $film');
  final rows = [for (final r in (spec['versions'] as List? ?? const [])) (r as Map).cast<String, Object?>()];
  if (rows.isEmpty) _fail('the spec needs "versions"');

  final rules = TrackRules.load(findTrackRules(explicit: a['rules']) ?? _fail('no tracks_rules.json found (--rules)'));
  final outDir = File(outPath).absolute.parent.path;

  // the template's show: its venue, festival language, channels and layout, as the dialog reads them
  final tShow = ShowFile.parse(File(templatePath).readAsStringSync(), baseDir: File(templatePath).absolute.parent.path);
  final layout = usbLayoutOf(tShow);
  final channels = tShow.audio.channels;
  final hall = spec['hall'] as String? ?? root['hall_language'] as String? ?? defaultHallLanguage;
  final venue = showVenueOf(tShow), festival = festivalLanguageOf(tShow);

  final reader = FilmTrackReader.find(rules: rules, ffprobe: a['ffprobe'], ffmpeg: a['ffmpeg']);
  final res = await reader.read(film);
  final p = buildProposal(film, res, rules, channels: channels, hall: hall, layout: layout, venue: venue, festival: festival);

  // the rows as the dialog's: each its track and its Auracast tick, placed by livePositions
  final picked = [for (final r in rows) (row: r, track: _track(res, r))];
  final choice = [for (final x in picked) (track: x.track as RecognisedTrack?, auracast: x.row['auracast'] != false)];
  final live = livePlan(res, rules,
      channels: channels, hall: hall, layout: layout, venue: venue, festival: festival, choice: livePositions(choice, layout: layout));
  if (live.live == null) _fail('the live mapping has no graph (an original is needed on position 1)', 1);

  // each position's words: the row's typed ones, else the plan's
  final names = <String, BroadcastName>{};
  for (final v in live.versions) {
    final x = picked.where((x) => v.track != null && identical(v.track, x.track)).firstOrNull ??
        picked.where((x) => v.track != null && v.track!.stream == x.track.stream && v.track!.input == x.track.input).firstOrNull;
    final planned = v.broadcast;
    if (x == null) {
      if (planned != null) names[v.slot] = planned;
      continue;
    }
    final n = x.row['name'] as String?, i = x.row['program_info'] as String?, el = x.row['el'] as String?;
    names[v.slot] = n == null && i == null && el == null
        ? planned!
        : BroadcastName(name: n ?? planned?.name ?? '', programInfo: i ?? planned?.programInfo ?? '', el: el ?? planned?.el ?? '');
  }
  final used = [for (final v in live.versions) names[v.slot]?.name ?? ''];
  final dup = {for (final n in used) if (n.isNotEmpty && used.where((x) => x == n).length > 1) n};
  if (dup.isNotEmpty) _fail('two positions have the same name: ${dup.join(', ')} (the dialog refuses that too)');

  final c = FilmTracksChoice(
      proposal: p,
      confirmed: true,
      aid: p.proposedAid,
      names: names,
      subtitle: p.proposedSubtitle,
      subtitleHow: 'proposal',
      play: SoundWay.live,
      playBy: 'operator',
      livePlan: live);
  final tItem = ((root['items'] as List?)?.whereType<Map<String, Object?>>().firstOrNull ?? const {}).cast<String, Object?>();
  final item = <String, Object?>{
    'id': spec['id'] as String? ?? 'film',
    'title': spec['title'] as String? ?? File(film).uri.pathSegments.last,
    'film': film,
    'subtitles': <Object?>[],
    'in_s': 0,
    'out_s': null,
    'end_action': tItem['end_action'] ?? 'holding',
    'start_at': null,
    'start_mode': tItem['start_mode'] ?? 'go',
    'sub_bottom': {'file': null, 'embedded': 'none', 'delay_s': 0.0, 'on': true},
  };
  final size = File(film).lengthSync();
  item.addAll(filmTracksChanges(item, c, baseDir: outDir, size: size));
  item.removeWhere((k, v) => identical(v, deleteKey));

  // the captions: the dialog's defaults, those with the spec's words off; with "captions_on" only the sources it names
  // ({"stream": n} an embedded track, {"file": "end of the name"} a sidecar; "kind" sets the list's kind) are on
  final off = [for (final w in (spec['captions_off'] as List? ?? const [])) '$w'.toLowerCase()];
  bool isOff(CaptionChoice ch) => off.any((w) => [ch.title, ch.label, ch.file].any((s) => (s ?? '').toLowerCase().contains(w)));
  final onlyList = spec['captions_on'] as List?;
  final only = [for (final o in onlyList ?? const []) (o as Map).cast<String, Object?>()];
  Map<String, Object?>? named(CaptionChoice ch) => only.where((o) {
        final s = o['stream'], f = o['file'];
        if (s is int) return ch.source == 'embedded' && ch.stream == s;
        return f is String && ch.file != null && ch.file!.toLowerCase().endsWith(f.toLowerCase());
      }).firstOrNull;
  final cc = <CaptionChoice>[];
  for (final ch in captionChoicesFor(p.subtitles, null, rules, proposed: p.proposedSubtitle, hall: p.hallLanguage)) {
    if (onlyList == null) {
      cc.add(isOff(ch) ? ch.copyWith(on: false) : ch);
      continue;
    }
    final o = named(ch);
    cc.add(o == null ? ch.copyWith(on: false) : ch.copyWith(on: true, kind: o['kind'] as String?));
  }
  for (final o in only) {
    if (!cc.any((ch) => ch.on && named(ch) == o)) _fail('captions_on: no subtitle source matches $o');
  }
  item[captionsKey] = CaptionsRecord(choices: cc).toJson();

  if (spec['hall_line_out'] is Map) {
    root['hall_line_out'] = {...((root['hall_line_out'] as Map?) ?? const {}).cast<String, Object?>(), ...(spec['hall_line_out'] as Map).cast<String, Object?>()};
  }
  root['items'] = [item];
  if (spec['show_title'] is String) root['title'] = spec['show_title'];
  Directory(outDir).createSync(recursive: true);
  await writeFileAtomic(outPath, ShowFile.encodeRaw(root));

  // read back as the player opens it
  final show = ShowFile.parse(File(outPath).readAsStringSync(), baseDir: outDir);
  final it = show.items.single;
  final rec = FilmTracksRecord.of(it) ?? _fail('read back: no film_tracks', 1);
  final la = liveAudioOf(it, cardChannels: channels, fileSize: size);
  final fn = filmNamesOf(it, fileSize: size, show: show);
  final lo = hallLineOutFor(fn, hallLineOf(show));
  stdout.writeln('written $outPath (rules ${rules.version}, layout $layout, $channels channels, hall $hall)');
  stdout.writeln('read back: confirmed ${rec.confirmed}, play ${rec.play?.name}, play_by ${rec.playBy}, live graph ${la.live != null ? 'yes' : 'NO (${la.why?.en})'}');
  stdout.writeln('names ${fn.ready ? 'ready' : 'NOT READY: ${fn.why?.en}'}; hall pair ${fn.hallPair}; '
      'line out ${lo == null ? '-' : 'USB ${lo.usbChannel + 1}+${lo.usbChannelR + 1} level ${lo.levelDb ?? 'default'}'}');
  for (final s in fn.slots) {
    final usb = 'USB ${s.usbChannel + 1}${s.usbChannelR == null ? '' : '+${s.usbChannelR! + 1}'}';
    stdout.writeln('  ${s.slot.padRight(5)} $usb${s.stereo ? ' stereo' : ''} ${s.auracast ? 'Auracast+phone' : 'phone ${s.phone ?? ''}'.trim()} '
        '"${s.name}" role ${s.profileRole} lang ${s.lang} ${s.own ? '' : '(not own)'}| ${s.programInfo}');
  }
  for (final ch in CaptionsRecord.of(it)!.choices) {
    final src = ch.source == 'embedded' ? 'stream ${ch.stream}' : (ch.file ?? '?').split(RegExp(r'[\\/]')).last;
    stdout.writeln('  caption ${ch.on ? 'ON ' : 'off'} ${ch.kind.padRight(6)} ${ch.lang ?? '?'} ${ch.label} [$src] "${ch.title ?? ''}"');
  }
}
