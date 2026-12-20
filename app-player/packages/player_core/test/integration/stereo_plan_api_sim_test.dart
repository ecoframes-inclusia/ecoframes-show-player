// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.51.1 (P17b): the Show Player's REAL stereo film plan (player_core: soundPlanOf, track_plan, film_proposal, film_names,
/// KitControl) against the REAL tools/api_sim, on 127.0.0.1 only: phone-only stereo plans, writes, applies and returns to
/// mono; the limits; show mode. Made from our plan test of 2026-11-02. Its regressions: the hub's room read again
/// (the poller kept `info` for the whole connection), stereo keys left on the hub after a mono film, half a pair on a hub at
/// capacity 0, and the words of an Auracast row. The film is a synthetic ffprobe answer (no file is read); the rows are what
/// the dialog holds, everything after them is the player's own code.
library;

import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import '../fakes/api_sim_process.dart';

const _langs = ['eng', 'ell', 'fra', 'deu', 'ita', 'spa', 'por', 'nld', 'pol', 'ces', 'ron', 'bul', 'tur', 'ara'];

Map<String, Object?> _ffprobe() => {
      'format': {'format_name': 'matroska,webm', 'duration': '5400.000000'},
      'streams': [
        {
          'index': 0,
          'codec_name': 'h264',
          'codec_type': 'video',
          'tags': <String, Object?>{},
          'disposition': {'default': 0},
        },
        for (final (i, l) in _langs.indexed)
          {
            'index': i + 1,
            'codec_name': 'flac',
            'codec_type': 'audio',
            'channels': l == 'ara' ? 1 : 2,
            'channel_layout': l == 'ara' ? 'mono' : 'stereo',
            'sample_rate': '48000',
            'tags': {'language': l, 'title': i == 0 ? 'Original version' : '$l dub', 'DURATION': '01:30:00.000000000'},
            'disposition': {'default': i == 0 ? 1 : 0, 'original': i == 0 ? 1 : 0, 'dub': i == 0 ? 0 : 1},
          },
      ],
    };

/// One row of the dialog: a track (index into the 14) or none, its Auracast tick, its Sound switch (null = untouched).
class _Row {
  const _Row(this.id, this.audio, {this.aur = true, this.sound});
  final String id;
  final int? audio;
  final bool aur;
  final SoundSwitch? sound;
}

class _Film {
  _Film(this.res, this.rules);
  final FilmRecognition res;
  final TrackRules rules;

  /// What the dialog's save does with its rows: _positions(), the live plan, [soundPlanOf], [filmTracksChanges].
  ({TrackPlan plan, SoundPlan sound, ShowItem item}) make(String id, List<_Row> rows, StereoRoom room) {
    final p = buildProposal('$id.mkv', res, rules, channels: 16, layout: 'mono16', hall: 'ell');
    final plan = livePlan(res, rules,
        channels: 16,
        hall: 'ell',
        layout: 'mono16',
        choice: livePositions([for (final r in rows) (track: r.audio == null ? null : res.audio[r.audio!], auracast: r.aur)], layout: 'mono16'),
        gains: true);
    final pos = <String, int>{};
    var a = 0, ph = 4;
    for (final r in rows) {
      if (r.aur) {
        pos[r.id] = ++a;
      } else if (r.audio != null) {
        pos[r.id] = ++ph;
      }
    }
    final byId = {for (final r in rows) r.id: r};
    final sound = soundPlanOf(plan,
        room: room,
        chosen: {for (final e in pos.entries) e.value: ?byId[e.key]!.sound},
        labels: {for (final e in pos.entries) e.value: e.key})!;
    applySoundPlan(plan, rules, sound);
    final names = {for (final v in plan.versions) if (v.broadcast != null) v.slot: v.broadcast!};
    final slots = {for (final e in pos.entries) if (plan.at(e.value) case final v?) e.key: v.slot};
    final choice = FilmTracksChoice(
      proposal: p,
      confirmed: true,
      aid: p.proposedAid,
      names: names,
      subtitleChosen: false,
      play: SoundWay.live,
      playBy: 'operator',
      livePlan: plan,
      sound: {for (final e in slots.entries) if (byId[e.key]?.sound != null) e.value: byId[e.key]!.sound!},
    );
    final changes = filmTracksChanges({'id': id, 'film': '$id.mkv'}, choice, size: 1);
    // as the show file holds it
    final rec = jsonDecode(jsonEncode(changes['film_tracks'])) as Map<String, Object?>;
    return (plan: plan, sound: sound, item: ShowItem(id: id, film: '$id.mkv', title: id, extra: {'film_tracks': rec}));
  }
}

void main() {
  final skip = apiSimSkip();
  const t = Timeout(Duration(seconds: 180));
  const mono = SoundSwitch.mono, stereo = SoundSwitch.stereo;
  const had8 = StereoRoom(phoneStreams: 8, known: true, text: 'Stereo: up to 8 phone streams; Auracast in mono.');
  late _Film f;
  // a dub's Broadcast Name by the repo's rules: '<venue> FR' before 1.14, 'FR - DUB' with rules 1.14 (venue_in_name false)
  String dub(String code) => f.rules.naming['venue_in_name'] == false ? '$code - DUB' : 'Cinema $code';

  final rulesPath = findTrackRules(start: File(apiSimPath() ?? '.').parent.path, env: const {});

  setUpAll(() async {
    if (skip != false) return;
    final rules = TrackRules.load(rulesPath!);
    final res = await Recogniser(rules, readSubtitleText: (p, n) async => null).recognise('film.mkv', ProbeInfo.fromFfprobe(_ffprobe()), sidecars: false);
    f = _Film(res, rules);
  });

  late ApiSim sim;
  late KitClient client;
  late KitControl control;
  final logs = <(String, Map<String, Object?>)>[];

  Future<void> start(List<String> args) async {
    sim = await ApiSim.start(['--mono16', '--no-pin', ...args]);
    client = KitClient(sim.base);
    logs.clear();
    control = KitControl(client, log: (t, d) => logs.add((t, d)));
    await sim.until(client, (h) => !pushRunning(h));
  }

  Future<void> stop() async {
    client.close();
    await control.dispose();
    await sim.stop();
  }

  Future<KitView> view() async =>
      KitView(configured: true, url: sim.base, online: true, profiles: true, hub: await sim.status(client), state: 'on_air', onAir: true);

  Show show(ShowItem item, {Map<String, Object?> extra = const {}}) => Show(audio: const AudioConfig(channels: 16), items: [item], extra: extra);

  /// The player's path before a film: BroadcastNamer.prepareFor -> applyFilmNames -> profile_save + profile_apply.
  Future<NamesResult?> apply(ShowItem item, {Duration deadline = const Duration(seconds: 8), Map<String, Object?> extra = const {}}) async {
    final namer = BroadcastNamer(
      control: () => control,
      report: (m, {required ok}) {},
      log: (t, d) => logs.add((t, d)),
      planOf: (show, kit) => planSettingsOf(show, kit.hub),
    );
    return namer.prepareFor(item, await view(), show: show(item, extra: extra), fileSize: 1, deadline: DateTime.now().add(deadline));
  }

  Future<bool> hasPlan(ShowItem item) async {
    final namer = BroadcastNamer(control: () => control, report: (m, {required ok}) {}, log: (t, d) {}, planOf: (show, kit) => planSettingsOf(show, kit.hub));
    return namer.hasPlanFor(item, await view(), show: show(item), fileSize: 1);
  }

  List<Map<String, Object?>> phones(Map<String, Object?> s) => (s['phone_streams'] as List? ?? const []).cast<Map<String, Object?>>();
  List<Map<String, Object?>> bcs(Map<String, Object?> s) => (s['broadcasts'] as List).cast<Map<String, Object?>>();
  List<Map<String, Object?>> impacts() => [for (final (k, d) in logs) if (k == 'kit_asked' && d['impact'] != null) d];

  test('the stereo capacity through KitClient and HubStatus', () async {
    await start(['--enc-card', '--stereo-phones', '8', '--roles']);
    try {
      final h = await sim.status(client);
      expect([h.stereoRoom.known, h.stereoRoom.phoneStreams, h.stereoRoom.broadcasts], [true, 8, 0]);
      expect([h.profileStereoKeys, h.profileRoleKeys], [true, true]);
      final ps = planSettingsOf(const Show(audio: AudioConfig(channels: 16)), h);
      expect([ps.stereoKeys, ps.roleKeys, ps.card], [true, true, true]);
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);

  test('two stereo and two mono on the phones: mono first, then Stereo, the same again, then mono; on air', () async {
    await start(['--enc-card', '--stereo-phones', '8', '--roles']);
    try {
      final room = (await sim.status(client)).stereoRoom;
      // French (Auto) and German (Mono) on Auracast; Greek and English on the phones; Italian, Spanish Mono on the phones
      List<_Row> rows(SoundSwitch? a, SoundSwitch? b) => [
            const _Row('INT', 2),
            const _Row('EL', 3, sound: mono),
            const _Row('AD', null),
            const _Row('KIDS', null),
            _Row('P1', 1, aur: false, sound: a),
            _Row('P2', 0, aur: false, sound: b),
            const _Row('P3', 4, aur: false, sound: mono),
            const _Row('P4', 5, aur: false, sound: mono),
          ];
      final m = f.make('Film1', rows(mono, mono), room);
      expect(m.sound.stereoCount, 0);
      await apply(m.item);
      var s = await client.status();
      expect([...bcs(s), ...phones(s)].every((x) => x['stereo'] == false && x['usb_channel_r'] == -1), isTrue);

      final st = f.make('Film1', rows(stereo, stereo), room);
      expect(st.sound.stereoCount, 2);
      expect([for (final d in st.sound.decisions) if (d.stereo) d.usb], [
        [5, 6],
        [7, 8],
      ]);
      logs.clear();
      final r = await apply(st.item);
      expect(r?.kind, NamesResultKind.applied, reason: r?.why?.en);
      s = await client.status();
      final asked = impacts();
      expect(asked, hasLength(1), reason: 'on air: the hub asked once');
      expect((asked.last['impact'] as List).every(const {'live', 'phone'}.contains), isTrue, reason: '${asked.last}');
      expect(asked.last['restarts'], isNull, reason: 'no broadcast restarts');
      final p1 = phones(s)[0], p3 = phones(s)[2];
      expect([p1['stereo'], p1['usb_channel'], p1['usb_channel_r'], p1['mix'], p1['mix_with'], p1['enabled']], [true, 4, 5, true, 5, true]);
      expect([p3['stereo'], p3['usb_channel'], p3['usb_channel_r'], p3['mix_with'], p3['enabled']], [true, 6, 7, 7, true]);
      expect([phones(s)[1]['enabled'], phones(s)[3]['enabled']], [false, false], reason: 'the right channels are no streams of their own');
      expect(p1['role'], 'dub');
      final sec = RegExp(r'\[phone\.1\][^\[]*').firstMatch((await control.readProfile('profile.ini')).text!)?[0];
      expect(sec, matches(RegExp(r'^mix_with = 5\s*$', multiLine: true)));
      expect(sec, matches(RegExp(r'^stereo = 1\s*$', multiLine: true)));

      final again = await apply(st.item);
      expect(again?.kind, NamesResultKind.same);

      logs.clear();
      final back = await apply(m.item);
      expect(back?.kind, NamesResultKind.applied, reason: back?.why?.en);
      s = await client.status();
      expect([...bcs(s), ...phones(s)].every((x) => x['stereo'] == false && x['usb_channel_r'] == -1 && x['mix'] == false), isTrue);
      expect(impacts().last['restarts'], isNull);
      expect((await control.readProfile('profile.ini')).text!, isNot(matches(RegExp(r'^\s*(stereo|mix_with)\s*=', multiLine: true))));
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);

  test('Auto on the phones: a stereo track stereo, a mono track mono, the stereo ones move first', () async {
    await start(['--enc-card', '--stereo-phones', '8', '--roles']);
    try {
      final room = (await sim.status(client)).stereoRoom;
      final x = f.make('Film1e', const [
        _Row('INT', 0),
        _Row('EL', 1, sound: mono),
        _Row('AD', null),
        _Row('KIDS', null),
        _Row('P1', 13, aur: false), // Arabic, a mono track, Auto
        _Row('P2', 2, aur: false, sound: stereo), // French
        _Row('P3', 3, aur: false), // German, Auto
        _Row('P4', 4, aur: false, sound: mono), // Italian
      ], room);
      final r = await apply(x.item);
      expect(r?.kind, NamesResultKind.applied, reason: r?.why?.en);
      final s = await client.status();
      expect([for (final p in phones(s)) if (p['enabled'] == true) '${p['name']}:${p['usb_channel']}:${p['stereo']}'],
          ['${dub('FR')}:4:true', '${dub('DE')}:6:true', '${dub('AR')}:8:false', '${dub('IT')}:9:false']);
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);

  test('a test show whose names do not follow the films: the plan alone, the names stay', () async {
    await start(['--enc-card', '--stereo-phones', '8', '--roles']);
    try {
      final room = (await sim.status(client)).stereoRoom;
      final x = f.make('Film1f', const [
        _Row('INT', 0),
        _Row('EL', null),
        _Row('AD', null),
        _Row('KIDS', null),
        _Row('P1', 1, aur: false, sound: stereo),
        _Row('P2', 2, aur: false, sound: stereo),
        _Row('P3', 3, aur: false, sound: mono),
      ], room);
      logs.clear();
      final r = await apply(x.item, extra: const {autoNamesKey: false});
      expect([r?.kind, r?.planOnly], [NamesResultKind.applied, true], reason: r?.why?.en);
      expect(impacts().every((d) => d['restarts'] == null), isTrue);
      final s = await client.status();
      expect([bcs(s)[0]['name'], bcs(s)[1]['name']], ['Cinema INT', 'Cinema EL']);
      expect([phones(s)[0]['stereo'], phones(s)[0]['name'], phones(s)[2]['stereo'], phones(s)[2]['name']], [true, 'Cinema CLEAR', true, 'Cinema FR']);
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);

  test('regression: Stereo on an Auracast row stays mono there, says why in plain words, and its phone copy is mono too', () async {
    await start(['--enc-card', '--stereo-phones', '8', '--roles']);
    try {
      final room = (await sim.status(client)).stereoRoom;
      final x = f.make('Film2', const [
        _Row('INT', 0, sound: stereo),
        _Row('EL', 1),
        _Row('AD', 2),
        _Row('KIDS', 3, sound: mono),
        _Row('P1', 4, aur: false, sound: stereo),
      ], room);
      final d = x.sound.byN;
      expect(d[1]!.stereo, isFalse);
      expect(d[1]!.reason.code, 'sound.auracast_mono');
      expect(d[1]!.reason.en, contains('stereo works on phone-only versions'));
      expect(d[1]!.reason.en, contains('untick Auracast to send it in stereo to phones'));
      expect(d[1]!.reason.en, isNot(contains('slots')), reason: 'the old "no two Auracast slots left"');
      expect(d[2]!.reason.en, 'Auto: mono (on Auracast; stereo works on phone-only versions)');
      expect(d[4]!.reason.en, 'Mono (chosen)', reason: "the operator's own choice, nothing more to say");
      expect(d[5]!.stereo, isTrue, reason: 'never blocking: the phone-only row beside it goes stereo');
      final r = await apply(x.item);
      expect(r?.kind, NamesResultKind.applied, reason: r?.why?.en);
      final s = await client.status();
      expect(bcs(s).every((b) => b['stereo'] == false && b['mix'] == false), isTrue);
      final copies = ((s['multicast'] as Map)['streams'] as List).cast<Map<String, Object?>>();
      expect(copies.every((c) => c['channels'] == 1), isTrue, reason: "a broadcast's phone copy plays its one USB channel");
      expect(phones(s)[0]['stereo'], isTrue);
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);

  test('six, eight, nine and twelve Stereo on the phones: the USB channels limit them, and the summary says so', () async {
    await start(['--enc-card', '--stereo-phones', '8', '--roles']);
    try {
      final room = (await sim.status(client)).stereoRoom;
      List<_Row> rows(int n) => [
            const _Row('INT', 0),
            const _Row('EL', null),
            const _Row('AD', null),
            const _Row('KIDS', null),
            for (var i = 0; i < n; i++) _Row('P${i + 1}', i + 1, aur: false, sound: stereo),
          ];
      for (final (n, want) in const [(6, 6), (8, 4), (9, 3), (12, 0)]) {
        final x = f.make('Film$n', rows(n), room);
        expect(x.sound.stereoCount, want, reason: '$n asked');
        expect(x.sound.usbUsed, 16, reason: '$n asked');
        if (want > 0) expect(x.sound.summary.en, '$want in stereo, USB channels 16 of 16: all in use, so no more stereo fits');
        expect(x.sound.summary.args['room'], 0);
        final r = await apply(x.item);
        expect(r?.kind, NamesResultKind.applied, reason: '$n asked: ${r?.why?.en}');
        final s = await client.status();
        expect(phones(s).where((p) => p['stereo'] == true), hasLength(want), reason: '$n asked');
        expect(phones(s).where((p) => p['enabled'] == true), hasLength(n), reason: 'all $n phone versions sent');
      }
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);

  test('the room below the limit: --stereo-phones 2, four asked; info.stereo decides', () async {
    await start(['--enc-card', '--stereo-phones', '2', '--roles']);
    try {
      final room = (await sim.status(client)).stereoRoom;
      final x = f.make('Film', [
        const _Row('INT', 0),
        const _Row('EL', null),
        const _Row('AD', null),
        const _Row('KIDS', null),
        for (var i = 0; i < 4; i++) _Row('P${i + 1}', i + 1, aur: false, sound: stereo),
      ], room);
      expect(x.sound.stereoCount, 2);
      expect(x.sound.summary.en, '2 in stereo, USB channels 10 of 16; the encoder: no room for more stereo phone streams');
      final r = await apply(x.item);
      expect(r?.kind, NamesResultKind.applied, reason: r?.why?.en);
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);

  test('show mode: between films it takes the plan; while a film plays it refuses with the rule film', () async {
    await start(['--scenario', 'idle', '--enc-card', '--stereo-phones', '8', '--roles']);
    try {
      final room = (await sim.status(client)).stereoRoom;
      List<_Row> rows(SoundSwitch a) => [
            const _Row('INT', 2),
            const _Row('EL', 3, sound: mono),
            const _Row('AD', null),
            const _Row('KIDS', null),
            _Row('P1', 1, aur: false, sound: a),
            _Row('P2', 0, aur: false, sound: a),
            const _Row('P3', 4, aur: false, sound: mono),
          ];
      final m = f.make('Film1', rows(mono), room);
      await apply(m.item);
      final on = await client.action('show_mode', {'on': '1'});
      expect(on.ok, isTrue, reason: on.message);
      await sim.until(client, (h) => h.showMode && (h.apply == null || h.apply!.finished));
      await Future<void>.delayed(const Duration(milliseconds: 2200));
      final st = f.make('Film1', rows(stereo), room);
      final r = await apply(st.item);
      expect(r?.kind, NamesResultKind.applied, reason: '${r?.why?.en} rule=${r?.showRule}');
      await client.action('now_playing', {'state': 'playing', 'show': 'x', 'item_id': 'Film1', 'title': 'Film1', 'pos_ms': '1000', 'dur_ms': '5400000'});
      final r2 = await apply(m.item, deadline: const Duration(seconds: 2));
      expect([r2?.kind, r2?.showRule], [NamesResultKind.notApplied, 'film'], reason: r2?.why?.en);
      expect(phones(await client.status())[0]['stereo'], isTrue, reason: 'the stereo plan stayed');
      await client.action('now_playing', {'state': 'off'});
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);

  test('not in show mode, a film plays: the namer between films stops at stillQuiet', () async {
    await start(['--enc-card', '--stereo-phones', '8', '--roles']);
    try {
      final room = (await sim.status(client)).stereoRoom;
      final st = f.make('Film1', [
        const _Row('INT', 2),
        const _Row('EL', null),
        const _Row('AD', null),
        const _Row('KIDS', null),
        const _Row('P1', 1, aur: false, sound: stereo),
      ], room);
      final film = filmNamesOf(st.item, fileSize: 1, show: show(st.item));
      final q = await applyFilmNames(control, film, stillQuiet: () => false, plan: planSettingsOf(show(st.item), await sim.status(client)));
      expect([q.kind, q.why?.code], [NamesResultKind.notApplied, 'names.fail.started']);
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);

  for (final flags in const [
    ['--enc-card'],
    ['--enc-card', '--stereo'],
  ]) {
    test('capacity 0 (${flags.join(' ')}): a fresh plan is mono; regression: a stereo record plays its pair as the mix, never USB 5 alone', () async {
      await start(flags);
      try {
        final room = (await sim.status(client)).stereoRoom;
        final x = f.make('Film1', [
          const _Row('INT', 0),
          const _Row('EL', 1, sound: stereo),
          const _Row('AD', null),
          const _Row('KIDS', null),
          const _Row('P1', 2, aur: false, sound: stereo),
          const _Row('P2', 3, aur: false),
          const _Row('P3', 4, aur: false, sound: mono),
        ], room);
        expect(x.sound.allMono, isTrue);
        expect([for (final d in x.sound.decisions) d.at == d.version.n].every((b) => b), isTrue, reason: 'nothing moved');
        expect(x.plan.live!.lavfiComplex, isNot(contains('channelsplit')));
        final r = await apply(x.item);
        expect(r?.kind, NamesResultKind.applied, reason: r?.why?.en);
        expect((await control.readProfile('profile.ini')).text!, isNot(matches(RegExp(r'^\s*(stereo|mix_with|role)\s*=', multiLine: true))));

        // a record made while the hub had room (the show file keeps it), played on this hub
        final stale = f.make('Film2', [
          const _Row('INT', 0),
          const _Row('EL', null),
          const _Row('AD', null),
          const _Row('KIDS', null),
          const _Row('P1', 1, aur: false, sound: stereo),
          const _Row('P2', 2, aur: false, sound: mono),
        ], had8);
        expect(stale.plan.live!.lavfiComplex, contains('channelsplit'));
        final r2 = await apply(stale.item);
        expect(r2?.kind, NamesResultKind.applied, reason: r2?.why?.en);
        final p1 = phones(await client.status())[0];
        expect([p1['usb_channel'], p1['mix'], p1['mix_with'], p1['enabled']], [4, true, 5, true]);
        expect(await hasPlan(stale.item), isTrue);
        expect((await apply(stale.item))?.kind, NamesResultKind.same);
      } finally {
        await stop();
      }
    }, skip: skip, timeout: t);
  }

  test('regression: the live profile has a stereo version, the hub now says capacity 0: the next mono film goes on', () async {
    await start(['--enc-card', '--stereo']);
    try {
      final h0 = await sim.status(client);
      expect(h0.stereoRoom.phoneStreams, 0);
      final st = f.make('Film1', const [
        _Row('INT', 0),
        _Row('EL', null),
        _Row('AD', null),
        _Row('KIDS', null),
        _Row('P1', 1, aur: false, sound: stereo),
        _Row('P2', 2, aur: false, sound: mono),
      ], had8);
      final r0 = await applyFilmNames(control, filmNamesOf(st.item, fileSize: 1, show: show(st.item)),
          statusProfile: h0.profileJson, plan: const PlanSettings(stereoKeys: true, card: true, encoderCard: true, cardKbps: 128), presentationMs: 500);
      expect(r0.kind, NamesResultKind.applied, reason: r0.why?.en);
      expect(phones(await client.status())[0]['stereo'], isTrue);
      final mo = f.make('Film2', const [
        _Row('INT', 0),
        _Row('EL', null),
        _Row('AD', null),
        _Row('KIDS', null),
        _Row('P1', 1, aur: false),
        _Row('P2', 2, aur: false),
      ], (await sim.status(client)).stereoRoom);
      final r = await apply(mo.item);
      expect(r?.kind, NamesResultKind.applied, reason: r?.why?.en);
      final s = await client.status();
      expect([phones(s)[0]['stereo'], phones(s)[0]['mix'], phones(s)[1]['enabled'], phones(s)[1]['name']], [false, false, true, dub('FR')]);
      expect((await control.readProfile('profile.ini')).text!, isNot(matches(RegExp(r'^\s*(stereo|mix_with)\s*=', multiLine: true))));
      expect(await hasPlan(mo.item), isTrue);
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);

  test('regression: a pair on a stream the next film does not use goes too, on and off', () async {
    await start(['--enc-card', '--stereo-phones', '8', '--roles']);
    try {
      final room = (await sim.status(client)).stereoRoom;
      final st = f.make('Film1', const [
        _Row('INT', 0),
        _Row('EL', null),
        _Row('AD', null),
        _Row('KIDS', null),
        _Row('P1', 1, aur: false, sound: stereo),
        _Row('P2', 2, aur: false, sound: stereo),
      ], room);
      expect((await apply(st.item))?.kind, NamesResultKind.applied);
      final one = f.make('Film2', const [
        _Row('INT', 0),
        _Row('EL', null),
        _Row('AD', null),
        _Row('KIDS', null),
        _Row('P1', 1, aur: false, sound: mono),
      ], room);
      final r = await apply(one.item);
      expect(r?.kind, NamesResultKind.applied, reason: r?.why?.en);
      expect((await control.readProfile('profile.ini')).text!, isNot(matches(RegExp(r'^\s*(stereo|mix_with)\s*=', multiLine: true))));
    } finally {
      await stop();
    }
  }, skip: skip, timeout: t);

  test("regression: the hub's room is read again: the card adopted, the card lost, a restart, and before planning", () async {
    await start(['--enc-card', '--stereo-phones', '8', '--roles']);
    HttpServer? stub;
    try {
      final info0 = await client.info();
      final status0 = await client.status();
      var cap = 0, card = 'identifying', uptime = 100000, infoReads = 0;
      stub = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      stub.listen((q) async {
        Map<String, Object?> body;
        if (q.uri.path == '/api/v1/info') {
          infoReads++;
          body = {
            ...info0,
            'stereo': {'phone_streams': cap, 'broadcasts': 0, 'text': cap == 0 ? 'This firmware sends every version in mono.' : 'Stereo: up to $cap phone streams; Auracast in mono.'},
          };
        } else {
          body = {
            ...status0,
            'uptime_ms': uptime,
            'multicast': {...(status0['multicast'] as Map).cast<String, Object?>(), 'encoder': {...((status0['multicast'] as Map)['encoder'] as Map).cast<String, Object?>(), 'state': card}},
          };
        }
        q.response.headers.contentType = ContentType.json;
        q.response.write(jsonEncode(body));
        await q.response.close();
      });
      final c2 = KitClient(Uri.parse('http://127.0.0.1:${stub.port}'));
      final poller = KitPoller(c2);
      Future<int?> polled() async {
        await poller.poll();
        await poller.refreshing;
        return poller.view.hub?.stereoRoom.phoneStreams;
      }

      expect(await polled(), 0);
      final reads = infoReads;
      cap = 8; // the hub says more, its status the same: only asking finds it
      expect(await polled(), 0);
      expect(infoReads, reads, reason: 'no read of info per status');
      await poller.refreshInfo();
      expect(poller.view.hub?.stereoRoom.phoneStreams, 8, reason: 'before planning');
      cap = 0;
      card = 'lost';
      expect(await polled(), 0, reason: 'the card lost');
      cap = 8;
      card = 'up';
      expect(await polled(), 8, reason: 'the card adopted');
      cap = 0;
      uptime = 500;
      expect(await polled(), 0, reason: 'a restart: the uptime went back');
      c2.close();
    } finally {
      await stub?.close(force: true);
      await stop();
    }
  }, skip: skip, timeout: t);
}
