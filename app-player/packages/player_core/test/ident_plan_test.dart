// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.57.1 (I): which places carry an ident (the places a film leaves idle that a later film of the day uses, each with
/// that later film's name) and how it is laid over the film's record for this run: the graph's place reads the ident
/// file looped by amovie (what it read before taken by anullsink), its broadcast is the later film's, the film's own
/// places unchanged; through [FilmTracksRecord.played] into the names and the live audio; off, or no file: nothing.
///
/// 0.57.3 (P): EVERY mono place a film does not use carries its ident (a later film or not), named by the first later
/// film that uses it, else the last earlier one, else "Channel N"; between films every place but the hall's pair (and
/// outside the hall layouts not USB 1). The festival's 11-23 day: films with the Original alone.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/fake_mpv.dart';
import 'tracks_support.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('ident_plan_test'));
  tearDown(() {
    ChannelIdents.instance.clear();
    tmp.deleteSync(recursive: true);
  });

  final rules = repoRules();

  /// A hall16 film with the Greek tracks of the spoken test's Silver: [auracast] versions on Auracast (AD, Easy, Clear
  /// dialogue, ...), [phones] of them on the phones only.
  Future<ShowItem> film(String id, {required int auracast, required int phones}) async {
    final path = '${tmp.path}${Platform.pathSeparator}$id.mkv';
    Map<String, Object?> audio(int i, String title, List<String> flags) => {
          'index': i, 'codec_type': 'audio', 'codec_name': 'flac', 'sample_fmt': 's32', 'sample_rate': '48000', 'channels': 2, //
          'channel_layout': 'stereo', 'tags': {'language': 'ell', 'title': title}, 'disposition': {for (final f in flags) f: 1},
        };
    final probe = {
      'format': {'format_name': 'matroska,webm', 'duration': '1195.334000'},
      'streams': [
        {'index': 0, 'codec_type': 'video', 'codec_name': 'h264', 'disposition': {'default': 1}},
        audio(1, 'Original version (Greek)', ['default', 'original']),
        audio(2, 'Audio description (Greek)', ['visual_impaired']),
        audio(3, 'Clear dialogue (hard of hearing)', ['hearing_impaired']),
        audio(4, 'Ελληνικά – Εύκολη Γλώσσα (Easy Greek)', ['dub']),
        audio(5, 'Ελληνικά – Εύκολη Γλώσσα με ακουστική περιγραφή (Easy Greek, AD)', ['dub', 'visual_impaired']),
      ],
    };
    final res = await Recogniser(rules).recognise(path, ProbeInfo.fromFfprobe(probe), sidecars: false);
    final p = buildProposal(path, res, rules, channels: 16, hall: 'ell', layout: 'hall16');
    final order = [res.audio[1], res.audio[3], res.audio[2], res.audio[4]];
    final live = livePlan(res, rules, channels: 16, hall: 'ell', layout: 'hall16', choice: livePositions([
      for (var i = 0; i < auracast; i++) (track: order[i], auracast: true),
      for (var i = 0; i < phones; i++) (track: order[(auracast + i) % order.length], auracast: false),
    ], layout: 'hall16'));
    final c = FilmTracksChoice(
        proposal: p,
        confirmed: true,
        names: {for (final v in live.versions) if (v.broadcast != null) v.slot: v.broadcast!},
        play: SoundWay.live,
        playBy: 'operator',
        livePlan: live);
    final raw = <String, Object?>{'id': id, 'film': path};
    raw.addAll(filmTracksChanges(raw, c, size: 1));
    return ShowItem(id: id, film: path, extra: {'film_tracks': raw['film_tracks']});
  }

  Show day(List<ShowItem> items, {Map<String, Object?> extra = const {}}) =>
      Show(title: 'day', audio: const AudioConfig(output: AudioOutput.hub, channels: 16), extra: {'usb_layout': 'hall16', ...extra}, items: items);

  List<int> ownUsbs(FilmTracksRecord r) => [
        for (final b in r.broadcasts)
          if (b['how'] != 'filled from INT' && b['silent'] != true && b['status'] != 'missing') ...(b['usb'] as List).cast<int>(),
      ]..sort();

  test('P: every place this film does not use, named by the first later film that uses it, else its neutral name (R)', () async {
    final a = await film('a', auracast: 2, phones: 0);
    final b = await film('b', auracast: 3, phones: 2);
    final c = await film('c', auracast: 4, phones: 3);
    final s = day([a, const ShowItem(id: 'break', film: 'x.mkv'), b, c]);
    final ra = FilmTracksRecord.of(a)!, rb = FilmTracksRecord.of(b)!, rc = FilmTracksRecord.of(c)!;
    final places = identPlacesOf(s, 0, a.extra['film_tracks']);
    final aOwn = ownUsbs(ra).toSet();
    // every USB 3..16 place a does not use (hall16: the pair USB 1+2 is the hall's and a's Original)
    expect({for (final p in places) p.usb}, {for (var u = 3; u <= 16; u++) u}.difference(aOwn));
    for (final p in places) {
      final by = ownUsbs(rb).contains(p.usb) ? 'b' : (ownUsbs(rc).contains(p.usb) ? 'c' : '');
      expect(p.laterId, by, reason: 'USB ${p.usb}: the first later film that uses it, else none');
      if (by.isEmpty) expect(p.rawName, identDefaultName(s, p.index)['name']);
    }
    // 0.57.4 (R): the last film: no later film, so every idle place has its neutral name (never an earlier one's)
    final last = identPlacesOf(s, 3, c.extra['film_tracks']);
    expect({for (final p in last) p.usb}, {for (var u = 3; u <= 16; u++) u}.difference(ownUsbs(rc).toSet()));
    for (final p in last) {
      expect((p.laterId, p.rawName), ('', identDefaultName(s, p.index)['name']));
    }
    expect([...places, ...last].any((p) => p.place.contains('+')), isFalse, reason: "the hall's pair never");
  });

  test("P: the festival's 11-23 day, the Original alone in every film: every other place carries its ident, neutral names",
      () async {
    final a = await film('a', auracast: 1, phones: 0);
    final b = await film('b', auracast: 1, phones: 0);
    final s = day([a, b]);
    for (final (i, it) in [a, b].indexed) {
      final places = identPlacesOf(s, i, it.extra['film_tracks']);
      expect([for (final p in places) p.usb], [for (var u = 3; u <= 16; u++) u], reason: '${it.id}: USB 3..16');
      // 0.57.4 (R): the hall's language and a role in turn; 0.57.5: a repeat numbered as the hub shows it (this
      // fixture's own broadcast on USB 1+2 is "EL - AD": the idents' AD come after it)
      expect([for (final p in places) p.rawName].take(7),
          ['EL - DUB', 'EL - AD', 'EL - CLEAR', 'EL - EASY', 'EL - KIDS', 'EL - DUB', 'EL - AD']);
      expect([for (final p in places) p.name].take(7),
          ['EL - DUB', 'EL - AD 2', 'EL - CLEAR', 'EL - EASY', 'EL - KIDS', 'EL - DUB 2', 'EL - AD 3']);
      expect([for (final p in places) p.auracast], [for (var k = 2; k <= 15; k++) k <= 4], reason: 'Auracast 2..4, then the phones');
    }
    final between = identPlacesBetween(s, 0)!;
    expect([for (final p in between.places) p.usb], [for (var u = 3; u <= 16; u++) u]);
    expect(ChannelIdents.instance..show = s, isNotNull);
    expect(ChannelIdents.instance.wanted().length, 14, reason: 'one file per place: the same name in and between films');
  });

  // 0.57.4 (R, the field bug of 2026-11-24 13:20:04): tuesday-1124's trailer, the Original alone, on a hub whose profile
  // still carried 11-20's names (INT ORIG, EL - DUB, EL - AD, HE - CLEAR, two phone streams with one name): the idents'
  // names come from the show only, never from the hub, and the whole set is unique
  test("R: tuesday-1124's trailer: neutral names, never the hub's stale ones, every name unique when laid over", () async {
    final trailer = await film('trailer', auracast: 1, phones: 0);
    final s = day([trailer]);
    final raw = trailer.extra['film_tracks']! as Map;
    final places = identPlacesOf(s, 0, raw);
    expect([for (final p in places) p.name], isNot(contains('HE - CLEAR')), reason: "11-20's name");
    expect({for (final p in places) p.laterId}, {''});
    final f = '${tmp.path}${Platform.pathSeparator}i.wav';
    final out = withIdents(raw, places, {for (final p in places) p.key: f});
    final names = [
      for (final b in FilmTracksRecord.fromJson(out)!.broadcasts)
        if (b['silent'] != true && '${b['name'] ?? ''}'.isNotEmpty) '${b['name']}'.toUpperCase(),
    ];
    expect(names.toSet(), hasLength(names.length), reason: 'unique across the broadcasts and the phone places: $names');
    expect(names, containsAll(['EL - DUB', 'EL - DUB 2', 'EL - AD', 'EL - AD 2', 'EL - CLEAR']));
  });

  test('R: a later film\'s name that repeats the film\'s own or another place\'s is numbered (" 2", " 3")', () async {
    // a: the Original and its AD on Auracast 1 and 2; b: the same AD on Auracast 2 and more: its AD name would repeat a's
    final a = await film('a', auracast: 2, phones: 0);
    final b = await film('b', auracast: 4, phones: 2);
    final s = day([a, b]);
    final raw = a.extra['film_tracks']! as Map;
    final places = identPlacesOf(s, 0, raw);
    final out = withIdents(raw, places, {for (final p in places) p.key: '${tmp.path}${Platform.pathSeparator}i.wav'});
    final names = [
      for (final x in FilmTracksRecord.fromJson(out)!.broadcasts)
        if (x['silent'] != true && '${x['name'] ?? ''}'.isNotEmpty) '${x['name']}'.toUpperCase(),
    ];
    expect(names.toSet(), hasLength(names.length), reason: '$names');
  });

  test('R: names the profile refuses with the idents go once more without them (as 0.57.2), logged; other results as they are',
      () async {
    final a = await film('a', auracast: 2, phones: 0);
    File(a.film).writeAsStringSync('x');
    final s = day([a]);
    final idents = ChannelIdents.instance..show = s;
    final f = File('${tmp.path}${Platform.pathSeparator}i.wav')..writeAsBytesSync(const [0]);
    for (final k in idents.wanted().keys) {
      idents.ready(k, f.path);
    }
    final withIdents = filmNamesOf(a, fileSize: 1, show: s);
    final plain = filmNamesOf(a, fileSize: 1, show: s, idents: false);
    expect(withIdents.slots.length, greaterThan(plain.slots.where((x) => x.own).length));
    final sent = <FilmNames>[];
    final logs = <(String, Map<String, Object?>)>[];
    Future<NamesResult> apply(FilmNames n) async {
      sent.add(n);
      return const NamesResult(NamesResultKind.applied);
    }

    const refused = NamesResult(NamesResultKind.notApplied,
        why: Msg('names.fail.invalid', 'the names do not fit the profile: line 0: phone.1 and phone.3 have the same name'));
    final r = await namesWithoutIdentsIfRefused(refused, a, withIdents, s, 1, apply, log: (t, d) => logs.add((t, d)));
    expect(r.kind, NamesResultKind.applied);
    expect(sent.single.slots.map((x) => x.name), plain.slots.map((x) => x.name), reason: 'the names without idents');
    expect(logs.single.$1, 'film_names_ident_fallback');
    // another refusal (Inclusia's own words) or a film without idents: as it is, nothing sent again
    const other = NamesResult(NamesResultKind.notApplied, why: Msg('names.fail.apply', 'Inclusia refused: busy'));
    expect(identical(await namesWithoutIdentsIfRefused(other, a, withIdents, s, 1, apply), other), isTrue);
    expect(identical(await namesWithoutIdentsIfRefused(refused, a, plain, s, 1, apply), refused), isTrue);
    expect(sent, hasLength(1));
  });

  // 0.57.5 (our card of 11-25: ident_ready said "EL - DUB" for both USB 3 and USB 8, "EL - AD" for USB 4 and 9)
  test('0.57.5: the ident carries the name the hub shows ("EL - DUB 2"): its key, the laid-over set, between films; the voice says it',
      () async {
    final a = await film('a', auracast: 1, phones: 0);
    final s = day([a]);
    final raw = a.extra['film_tracks']! as Map;
    final places = identPlacesOf(s, 0, raw);
    final byUsb = {for (final p in places) p.usb: p};
    // (the film's own broadcast on USB 1+2 is "EL - AD": it keeps its name, the idents' AD are numbered after it)
    expect([for (final u in [3, 8, 4, 9]) byUsb[u]!.name], ['EL - DUB', 'EL - DUB 2', 'EL - AD 2', 'EL - AD 3']);
    expect([for (final u in [3, 8]) byUsb[u]!.numbered], [false, true]);
    expect(byUsb[8]!.rawName, 'EL - DUB');
    expect(byUsb[8]!.key, startsWith('8|EL - DUB 2|'), reason: 'the voice follows the name: its own file');
    // the hub gets exactly these names
    final out = withIdents(raw, places, {for (final p in places) p.key: '${tmp.path}${Platform.pathSeparator}i.wav'});
    final sent = {
      for (final b in FilmTracksRecord.fromJson(out)!.broadcasts)
        if (b['how'] == 'ident') ((b['usb'] as List).single as int): '${b['name']}',
    };
    expect(sent, {for (final p in places) p.usb: p.name});
    // between films: the next film's set (its own names kept, the idents numbered after them)
    final between = {for (final p in identPlacesBetween(s, 0)!.places) p.usb: p.name};
    for (final p in places) {
      expect(between[p.usb], p.name, reason: 'USB ${p.usb}: the same name under the holding picture');
    }
    // the voice: a numbered name said whole by Windows' speech; the others as before (the recorded clips); no speech: as before
    final said = <String>[];
    final maker = SoundCheckMaker(dir: tmp.path, speech: _Speech(said));
    final dub2 = await maker.channelIdentVoiceOf(ChannelName(7, 'EL - DUB 2', lang: 'ell'), sayName: true);
    expect((dub2.source, said.single), (VoiceSource.speech, 'Channel eight. E L - D U B 2.'));
    expect(dub2.key, contains('D U B 2'));
    final dub = await maker.channelIdentVoiceOf(ChannelName(2, 'EL - DUB', lang: 'ell'));
    expect(dub.key, (await maker.voiceOf(ChannelName(2, 'EL - DUB', lang: 'ell'))).key);
    final mute = SoundCheckMaker(dir: tmp.path);
    expect((await mute.channelIdentVoiceOf(ChannelName(7, 'EL - DUB 2', lang: 'ell'), sayName: true)).source, VoiceSource.beeps);
  });

  test('R: withUniqueNames numbers repeats (case and spaces aside), within 32 bytes', () {
    expect(withUniqueNames(['EL - DUB', 'EL - DUB', 'el  -  dub'.replaceAll('  ', ' ')]), ['EL - DUB', 'EL - DUB 2', 'el - dub 3']);
    expect(withUniqueNames(['EN - ORIG'], taken: ['en - orig']), ['EN - ORIG 2']);
    final long = 'Ελληνικά μεταγλώττιση'; // 41 bytes in UTF-8
    final out = withUniqueNames([long, long], maxBytes: 32);
    expect(utf8Length(out[1]), lessThanOrEqualTo(32));
    expect(out[1], endsWith(' 2'));
  });

  test('P: between films on the 8-channel card (mono8) with no film yet: USB 2..8, never USB 1 (the line out)', () {
    const s = Show(audio: AudioConfig(output: AudioOutput.hub, channels: 8), extra: {'usb_layout': 'mono8'});
    final b = identPlacesBetween(s, 0)!;
    expect(b.layout, 'mono8');
    expect([for (final p in b.places) (p.usb, p.rawName)], [for (var u = 2; u <= 8; u++) (u, identDefaultName(s, u - 1)['name'])]);
    expect([for (final p in b.places) p.name], ['EL - DUB', 'EL - AD', 'EL - CLEAR', 'EL - EASY', 'EL - KIDS', 'EL - DUB 2', 'EL - AD 2']);
  });

  test('laid over: the graph reads the looped file on that place, the rest of the graph as it was; the later name', () async {
    final a = await film('a', auracast: 2, phones: 0);
    final b = await film('b', auracast: 4, phones: 2);
    final s = day([a, b]);
    final raw = a.extra['film_tracks']! as Map;
    final places = identPlacesOf(s, 0, raw);
    final f = '${tmp.path}${Platform.pathSeparator}ident 1.wav';
    final files = {for (final p in places) p.key: f};
    final out = withIdents(raw, places, files);
    final g = (out['live']! as Map)['lavfi_complex'] as String;
    final before = (raw['live']! as Map)['lavfi_complex'] as String;
    for (final p in places) {
      expect(g, contains(identChain(p.index, p.place, f)));
    }
    final esc = f.replaceAll(r'\', '/').replaceAll(':', r'\:');
    expect(g, contains("amovie=filename='$esc':loop=0"));
    expect(g, contains('aresample=48000,asetpts=N/SR/TB,'), reason: "the loop's timestamps from its samples (amovie restarts them at 0)");
    // every place still ends in its label, the merge as before; the film's own chains untouched
    expect(g.split(';').last, before.split(';').last);
    final rec = FilmTracksRecord.fromJson(out)!;
    for (final p in places) {
      final bc = rec.broadcasts.where((x) => (x['usb'] as List).contains(p.usb)).single;
      expect((bc['how'], bc['ident_for']), ('ident', p.laterId));
      expect('${bc['name']}', startsWith(p.name), reason: 'its name, numbered when it repeats another (R)');
      expect(p.laterId, anyOf('b', ''));
    }
    for (final seg in before.split(';')) {
      if (seg.contains('[aid') && !places.any((p) => seg.endsWith('[a${p.index}]'))) expect(g, contains(seg));
    }
    // a place without its file is left as it was
    expect(withIdents(raw, places, const {}), raw);
  });

  test("through the run's overlay: played() and the names carry the idents once a file is ready; off: nothing", () async {
    final a = await film('a', auracast: 2, phones: 0);
    final b = await film('b', auracast: 4, phones: 2);
    final s = day([a, b]);
    final idents = ChannelIdents.instance..show = s;
    final wanted = idents.wanted();
    expect(wanted, isNotEmpty);
    expect(identTracksOverlay, isNull, reason: 'no file yet: nothing changes');
    expect(FilmTracksRecord.played(a)!.live!.graph, FilmTracksRecord.of(a)!.live!.graph);
    final f = File('${tmp.path}${Platform.pathSeparator}i.wav')..writeAsBytesSync(const [0]);
    for (final k in wanted.keys) {
      idents.ready(k, f.path);
    }
    final played = FilmTracksRecord.played(a)!;
    expect(played.live!.graph, contains('amovie='));
    expect(FilmTracksRecord.of(a)!.live!.graph, isNot(contains('amovie=')), reason: 'the show file never changes');
    expect(FilmTracksRecord.played(b)!.live!.graph, contains('amovie='), reason: 'P: the last film too');
    final names = filmNamesOf(a, fileSize: 1, show: s);
    expect(names.ready, isTrue);
    // (0.57.4 R: film a's own idle places; wanted() also has the places after the last film, named neutrally)
    for (final p in identPlacesOf(s, 0, a.extra['film_tracks'])) {
      // (0.57.4 R: a name repeated in the set is numbered, "EL - DUB 2")
      expect(names.slots.where((x) => x.usbChannel == p.usb - 1 && x.name.startsWith(p.name) && x.own && !x.silent), hasLength(1),
          reason: 'USB ${p.usb} ${p.name} (${p.laterId}): ${[for (final x in names.slots) if (x.usbChannel == p.usb - 1) (x.name, x.own, x.silent)]}');
    }
    // the show says off: the overlay goes
    idents.show = day([a, b], extra: {idleChannelsKey: 'off'});
    expect(identTracksOverlay, isNull);
    expect(FilmTracksRecord.played(a)!.live!.graph, isNot(contains('amovie=')));
  });

  test('the engine on the fake mpv: the film loads with its idents in the graph, logged on and off per place', () async {
    final a = await film('a', auracast: 2, phones: 0);
    final b = await film('b', auracast: 4, phones: 2);
    File(a.film).writeAsStringSync('x'); // size 1, as its record says
    File(b.film).writeAsStringSync('x');
    final s = day([a, b]);
    final idents = ChannelIdents.instance..show = s;
    final f = File('${tmp.path}${Platform.pathSeparator}i.wav')..writeAsBytesSync(const [0]);
    for (final k in idents.wanted().keys) {
      idents.ready(k, f.path);
    }
    final mpv = FakeMpv()..durations[a.film] = 600;
    final ipc = MpvIpc(mpv.connect(), timeout: const Duration(seconds: 1));
    final engine = ShowEngine(show: s, audioCheckTimeout: const Duration(milliseconds: 300));
    final events = <ShowEvent>[];
    engine.events.listen(events.add);
    await engine.bind(ipc, reattached: false);
    await settle();
    try {
      await engine.cue(0);
      await settle();
      final opts = mpv.lastCommand('loadfile')![4] as Map;
      expect('${opts['lavfi-complex']}', contains('amovie='), reason: 'the idle places read their idents');
      final on = events.where((e) => e.type == ShowEvent.idents).single;
      expect(on.data['on'], isTrue);
      expect([for (final p in on.data['places']! as List) (p as Map)['for']], everyElement(anyOf('b', '')));
      expect(on.data['places'] as List, hasLength(16 - 2 - ownUsbs(FilmTracksRecord.of(a)!).where((u) => u > 2).length));
      await engine.showHolding();
      await settle();
      final off = events.where((e) => e.type == ShowEvent.idents).last;
      expect((off.data['on'], off.data['how']), (false, 'stopped'), reason: 'no holding picture in this show: black');
    } finally {
      await engine.dispose();
      await ipc.close();
    }
  });

  test('between films: every place but the hall pair carries its ident under the holding picture; off: silent as before',
      () async {
    final a = await film('a', auracast: 2, phones: 0);
    final b = await film('b', auracast: 4, phones: 2);
    final pic = File('${tmp.path}${Platform.pathSeparator}holding.png')..writeAsStringSync('x');
    Show withHolding(Map<String, Object?> extra) => Show(
        title: 'day',
        audio: const AudioConfig(output: AudioOutput.hub, channels: 16),
        holdingPicture: pic.path,
        extra: {'usb_layout': 'hall16', ...extra},
        items: [a, b]);
    final s = withHolding(const {});
    // the plan: from the first film on, a's own places with a's names, then b's, the rest Channel N
    final between = identPlacesBetween(s, 0)!;
    expect(between.layout, 'hall16');
    final ra = FilmTracksRecord.of(a)!, rb = FilmTracksRecord.of(b)!;
    expect([for (final p in between.places) p.usb], [for (var u = 3; u <= 16; u++) u]);
    for (final p in between.places) {
      expect(p.laterId, ownUsbs(ra).contains(p.usb) ? 'a' : (ownUsbs(rb).contains(p.usb) ? 'b' : ''));
    }
    // P: after the last film every place too; R: with their neutral names (no later film)
    final after = identPlacesBetween(s, 2)!;
    expect({for (final p in after.places) p.laterId}, {''});
    final idents = ChannelIdents.instance..show = s;
    final f = File('${tmp.path}${Platform.pathSeparator}i.wav')..writeAsBytesSync(const [0]);
    for (final p in between.places) {
      idents.ready(p.key, f.path);
    }
    final g = holdingIdentsOf(s, 0)!;
    expect(g, endsWith('amerge=inputs=15[ao]'));
    expect('amovie='.allMatches(g).length, between.places.length);
    expect(g, contains('anullsrc=r=48000:cl=stereo,channelmap=map=0-FL|1-FR:channel_layout=FL+FR[a0]'), reason: "the hall's pair silent");
    // the engine: the holding picture with the idents' graph
    final mpv = FakeMpv();
    final ipc = MpvIpc(mpv.connect(), timeout: const Duration(seconds: 1));
    final engine = ShowEngine(show: s, audioCheckTimeout: const Duration(milliseconds: 300));
    final events = <ShowEvent>[];
    engine.events.listen(events.add);
    await engine.bind(ipc, reattached: false);
    await settle();
    try {
      final load = mpv.lastCommand('loadfile')!;
      expect(load.sublist(0, 2), ['loadfile', pic.path]);
      expect((load[4] as Map)['lavfi-complex'], g);
      expect(events.where((e) => e.type == ShowEvent.idents).single.data['holding'], isTrue);
      // the show says off: the holding picture silent again
      final off = withHolding({idleChannelsKey: 'off'});
      idents.show = off;
      await engine.applyEdit(off);
      await engine.showHolding();
      await settle();
      expect(mpv.lastCommand('loadfile'), ['loadfile', pic.path, 'replace']);
    } finally {
      await engine.dispose();
      await ipc.close();
    }
  });

  // 0.57.4 (T, the field evidence of 2026-11-24: the holding picture's idents never reached Inclusia): mpv keeps `pause`
  // from the film before (keep-open pauses it at its end), and a paused still plays no sound
  test('T: after a film ended paused, the holding picture with its idents plays unpaused; a cued film is paused again',
      () async {
    final a = await film('a', auracast: 1, phones: 0);
    final b = await film('b', auracast: 1, phones: 0);
    File(a.film).writeAsStringSync('x');
    File(b.film).writeAsStringSync('x');
    final pic = File('${tmp.path}${Platform.pathSeparator}holding.png')..writeAsStringSync('x');
    final s = Show(
        title: 'day',
        audio: const AudioConfig(output: AudioOutput.hub, channels: 16),
        holdingPicture: pic.path,
        extra: const {'usb_layout': 'hall16'},
        items: [a, b]);
    final idents = ChannelIdents.instance..show = s;
    final f = File('${tmp.path}${Platform.pathSeparator}i.wav')..writeAsBytesSync(const [0]);
    for (final k in idents.wanted().keys) {
      idents.ready(k, f.path);
    }
    final mpv = FakeMpv()..durations[a.film] = 600;
    final ipc = MpvIpc(mpv.connect(), timeout: const Duration(seconds: 1));
    final engine = ShowEngine(show: s, audioCheckTimeout: const Duration(milliseconds: 300));
    await engine.bind(ipc, reattached: false);
    await settle();
    try {
      await engine.cue(0);
      await settle();
      expect(mpv.props['pause'], isTrue, reason: 'a cued film waits');
      // the film at its end: keep-open pauses it, as mpv does
      mpv.props['pause'] = true;
      await engine.showHolding();
      await settle();
      expect(mpv.lastCommand('loadfile')!.sublist(0, 2), ['loadfile', pic.path]);
      expect('${(mpv.lastCommand('loadfile')![4] as Map)['lavfi-complex']}', contains('amovie='));
      expect(mpv.props['pause'], isFalse, reason: 'the idents play under the holding picture');
      // the next film cued: paused again before it loads, nothing starts by itself
      await engine.cue(1);
      await settle();
      expect(mpv.props['pause'], isTrue);
      expect(mpv.lastCommand('loadfile')![1], b.film);
      // under a silent BLACKOUT the holding picture stays paused (silent)
      await engine.setBlackout(true, keepSound: false);
      await settle();
      await engine.showHolding();
      await settle();
      expect(mpv.props['pause'], isTrue);
      // BLACKOUT lifted: the idents go on; on again (silent): they stop
      await engine.setBlackout(false);
      await settle();
      expect(mpv.props['pause'], isFalse);
      await engine.setBlackout(true, keepSound: false);
      await settle();
      expect(mpv.props['pause'], isTrue);
    } finally {
      await engine.dispose();
      await ipc.close();
    }
  });

  // 0.57.4 (T, we: show mode's rule 3, Inclusia takes names between films only after 2 s of silence on its USB)
  test("T: the holding picture's idents wait for the app (the next film's names first); a cue silences them before Inclusia is prepared",
      () async {
    final a = await film('a', auracast: 1, phones: 0);
    final b = await film('b', auracast: 1, phones: 0);
    File(a.film).writeAsStringSync('x');
    File(b.film).writeAsStringSync('x');
    final pic = File('${tmp.path}${Platform.pathSeparator}holding.png')..writeAsStringSync('x');
    final s = Show(
        title: 'day',
        audio: const AudioConfig(output: AudioOutput.hub, channels: 16),
        holdingPicture: pic.path,
        extra: const {'usb_layout': 'hall16'},
        items: [a, b]);
    final idents = ChannelIdents.instance..show = s;
    final f = File('${tmp.path}${Platform.pathSeparator}i.wav')..writeAsBytesSync(const [0]);
    for (final k in idents.wanted().keys) {
      idents.ready(k, f.path);
    }
    final mpv = FakeMpv()..durations[a.film] = 600;
    final ipc = MpvIpc(mpv.connect(), timeout: const Duration(seconds: 1));
    final engine = ShowEngine(show: s, audioCheckTimeout: const Duration(milliseconds: 300));
    final events = <ShowEvent>[];
    engine.events.listen(events.add);
    engine.holdingIdentsMayPlay = () => false;
    Object? pauseWhenPrepared;
    engine.beforeFilmStart = (item, {required play, required arm}) async => pauseWhenPrepared = mpv.props['pause'];
    await engine.bind(ipc, reattached: false);
    await settle();
    try {
      await engine.showHolding();
      await settle();
      expect(engine.identsHeld, isTrue);
      expect(mpv.props['pause'], isTrue, reason: 'silent until the names are on Inclusia');
      await engine.releaseHoldingIdents();
      await settle();
      expect(engine.identsHeld, isFalse);
      expect(mpv.props['pause'], isFalse, reason: 'the idents play');
      expect(events.where((e) => e.type == ShowEvent.idents).last.data['released'], 'names');
      // our quiet window: playing idents held again for an apply, then released
      expect(engine.holdingIdentsPlaying, isTrue);
      await engine.holdHoldingIdents(why: 'usb_sound');
      await settle();
      expect((engine.identsHeld, engine.holdingIdentsPlaying, mpv.props['pause']), (true, false, true));
      expect(events.where((e) => e.type == ShowEvent.idents).last.data['quiet'], 'usb_sound');
      await engine.releaseHoldingIdents();
      await settle();
      expect(mpv.props['pause'], isFalse);
      await engine.cue(0);
      await settle();
      expect(pauseWhenPrepared, isTrue, reason: 'Inclusia hears silence while the film is prepared');
    } finally {
      await engine.dispose();
      await ipc.close();
    }
  });

  test('T: the idents start once the next film is named since the holding picture came, with no next film, or after 30 s', () {
    final since = DateTime.utc(2026, 11, 25, 12);
    bool may({bool hasNext = true, bool busy = false, DateTime? at, int s = 5}) =>
        holdingIdentsMayStart(hasNext: hasNext, namerBusy: busy, resultAt: at, since: since, now: since.add(Duration(seconds: s)));
    expect(may(), isFalse, reason: 'no result yet');
    expect(may(at: since.subtract(const Duration(minutes: 3))), isFalse, reason: 'a result from before the holding picture');
    expect(may(at: since.add(const Duration(seconds: 3))), isTrue);
    expect(may(at: since.add(const Duration(seconds: 3)), busy: true), isFalse, reason: 'an apply on its way');
    expect(may(hasNext: false), isTrue);
    expect(may(s: 30), isTrue, reason: 'never longer than 30 s');
  });

  test("T: the quiet window: idents playing and the names waiting for Inclusia's USB: quiet; the second time in a break: off for it",
      () {
    const usb = NamesDecision(NamesGate.wait, Msg('names.gate.usb_sound', 'Inclusia hears sound on USB 3'));
    const offline = NamesDecision(NamesGate.wait, Msg('names.gate.offline', 'Inclusia does not answer'));
    expect(holdingIdentsQuietWindow(identsPlaying: true, gate: usb, quietsThisBreak: 0), (quiet: true, offForBreak: false));
    expect(holdingIdentsQuietWindow(identsPlaying: true, gate: usb, quietsThisBreak: 1), (quiet: true, offForBreak: true));
    expect(holdingIdentsQuietWindow(identsPlaying: false, gate: usb, quietsThisBreak: 0).quiet, isFalse);
    expect(holdingIdentsQuietWindow(identsPlaying: true, gate: offline, quietsThisBreak: 0).quiet, isFalse);
    expect(holdingIdentsQuietWindow(identsPlaying: true, gate: null, quietsThisBreak: 0).quiet, isFalse, reason: 'nothing to bring');
    final since = DateTime.utc(2026, 11, 25);
    expect(
        holdingIdentsMayStart(
            hasNext: false, namerBusy: false, since: since, now: since.add(const Duration(minutes: 5)), offThisBreak: true),
        isFalse,
        reason: 'off for the rest of the break');
  });

  test('T: the switch "Test sound on the holding picture": absent = on; off = the holding picture silent', () async {
    final a = await film('a', auracast: 1, phones: 0);
    final on = day([a]);
    final off = day([a], extra: {holdingIdentsKey: false});
    expect((holdingIdentsOnIn(on), holdingIdentsOnIn(off)), (true, false));
    final ci = ChannelIdents.instance..show = on;
    final f = File('${tmp.path}${Platform.pathSeparator}i.wav')..writeAsBytesSync(const [0]);
    for (final k in ci.wanted().keys) {
      ci.ready(k, f.path);
    }
    expect(holdingIdentsOf(on, 0), isNotNull);
    ci.show = off;
    for (final k in ci.wanted().keys) {
      ci.ready(k, f.path);
    }
    expect(holdingIdentsOf(off, 0), isNull);
  });

  test('the show setting in the file: checked, idents by default', () {
    expect(idleChannelsOf(const Show()).on, isTrue);
    expect(idleChannelsOf(const Show(extra: {idleChannelsKey: 'off', idleChannelsIntervalKey: 30})).intervalS, 30);
    expect(idleChannelsProblems({idleChannelsKey: 'loud'}), [contains('"ident" or "off"')]);
    expect(idleChannelsProblems({idleChannelsIntervalKey: 5}), [contains('10..120')]);
    expect(lavfiPath(r"C:\a'b.wav"), isNull);
    expect(lavfiPath(r'C:\Users\x\ident.wav'), r"'C\:/Users/x/ident.wav'");
  });
}

class _Speech implements SpeechSource {
  _Speech(this.said);

  final List<String> said;

  @override
  Future<({Int16List samples, int rate})?> speak(String text) async {
    said.add(text);
    return (samples: Int16List.fromList([for (var i = 0; i < 4800; i++) (i % 48 < 24 ? 3000 : -3000)]), rate: 48000);
  }
}
