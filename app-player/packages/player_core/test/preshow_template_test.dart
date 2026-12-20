// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Pre-show templates (0.33.0, P11y, ADR-0027 point 3): the template file (version 1), the library with a
/// venue's own copies, the placeholders in Greek and English, back-timing with one elastic entry, cues as
/// offsets from the template's start or end, the expansion into marked items before the feature (made
/// again when the feature's time or the template changes; the show file stays valid), the engine playing
/// the entries one after the other (their picture, no countdown, the elastic one ending at its time), the
/// scheduler leaving the feature alone while its pre-show plays, the lock on the marked items, and the
/// pre-show check. Fake mpv, files in a temporary folder; busy-PC safe.
library;

import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

import 'fakes/fake_mpv.dart';

Map<String, Object?> _standard() => {
      'format': 'ecoframes-preshow',
      'version': 1,
      'id': 'standard',
      'name': 'Standard 20 min',
      'length_min': 20,
      'entries': [
        {'kind': 'music', 'title': {'en': 'Walk-in: {next_title}', 'el': 'Υποδοχή: {next_title}'}, 'file': 'music/house.mp3', 'picture': 'slides/welcome.png', 'elastic': true},
        {'kind': 'slide', 'title': {'en': 'Sponsor: {sponsor}', 'el': 'Χορηγός: {sponsor}'}, 'picture': 'slides/sponsor.png', 'duration_s': 20},
        {'kind': 'announcement', 'title': 'Phones', 'announce': 'phones_off', 'duration_s': 30},
        {'kind': 'film', 'title': 'Festival trailer', 'file': 'trailers/festival.mkv', 'duration_s': 90},
        {'kind': 'prompt', 'title': 'House lights', 'text': {'en': 'Lights down for {next_title} ({runtime})', 'el': 'Φώτα κάτω για {next_title} ({runtime})'}, 'duration_s': 10},
      ],
      'cues': [
        {'at': 'start+1:00', 'prompt': 'Doors open: {venue}'},
        {'at': 'end-0:30', 'osc': {'target': 'desk', 'path': '/eos/cue/1/fire', 'args': []}},
      ],
    };

Map<String, Object?> _showRoot({String start = '21:00', Map<String, Object?>? preShow}) => {
      'format': 'ecoframes-show',
      'version': 2,
      'title': 'Day 1',
      'schedule': {'date': '2026-10-07', 'time_zone': 'Europe/Athens', 'arm_min': 15},
      'cue_targets': {'desk': {'address': '127.0.0.1', 'port': 9000}},
      'items': [
        {'id': 'short', 'title': 'Salt', 'film': 'salt.mkv', 'end_action': 'holding', 'start_at': '19:00'},
        {
          'id': 'river',
          'title': 'The River Remembers',
          'film': 'river.mkv',
          'start_at': start,
          'end_action': 'holding',
          'cues': [{'at': 'end-10', 'prompt': 'Lights up slowly'}],
          'pre_show': preShow ?? {'template': 'standard'},
          'programme': {'sponsor': 'Εταιρεία Δοκιμής', 'runtime_min': 95, 'director': 'Μ. Παππά'},
        },
      ],
    };

PreShowContext _ctx(PreShowTemplate t, {String lang = 'en'}) =>
    PreShowContext(templates: (id, venue) => id == t.id ? t : null, lang: lang, venueName: 'Cine Aegli');

void main() {
  group('the template file', () {
    test('read and written; every problem by its field', () {
      final t = PreShowTemplate.fromJson(_standard());
      expect([t.id, t.name, t.lengthMin, t.entries.length, t.fixedS, t.elastic!.kind], ['standard', 'Standard 20 min', 20, 5, 150, EntryKind.music]);
      expect(t.entries[4].endGo, isTrue, reason: 'a prompt waits for GO by default');
      expect(PreShowTemplate.parse(t.encode()).toJson(), t.toJson());
      final bad = _standard()
        ..['entries'] = [
          {'kind': 'film', 'file': 'x.mkv', 'elastic': true},
          {'kind': 'slide', 'duration_s': 3},
          {'kind': 'music', 'file': 'm.mp3', 'elastic': true},
          {'kind': 'dance'},
        ]
        ..['cues'] = [{'at': 'middle', 'prompt': 'x'}];
      final e = expectThrows(() => PreShowTemplate.fromJson(bad));
      expect(e.problems, [
        'entries[0].elastic: a film has its own length; the elastic entry is a slide or music',
        'entries[1].duration_s: 3 must be a whole number of seconds 5..7200',
        'entries[1].picture: a slide entry names its picture',
        'entries[3].kind: "dance" is not one of film, slide, announcement, music, prompt',
        'entries[3].duration_s: missing (only the elastic entry has none)',
        'cues[0].at: "middle" must be "start+MM:SS" or "end-MM:SS" (the end is the feature\'s start)',
      ]);
    });

    test('the library: shared templates and a venue\'s own copy, which wins in that venue', () {
      final dir = Directory.systemTemp.createTempSync('preshow_lib');
      addTearDown(() => dir.deleteSync(recursive: true));
      final lib = PreShowLibrary('${dir.path}${Platform.pathSeparator}templates');
      final t = PreShowTemplate.fromJson(_standard());
      lib.save(t);
      lib.save(t.copyWith(name: 'Aegli 25 min', lengthMin: 25), venue: 'cine-aegli');
      final again = PreShowLibrary(lib.dir);
      expect(again.templates.map((x) => x.name), ['Standard 20 min']);
      expect(again.template('standard')!.lengthMin, 20);
      expect(again.template('standard', venue: 'cine-aegli')!.lengthMin, 25);
      expect(again.template('standard', venue: 'anesis')!.lengthMin, 20);
      expect(again.isOverride('standard', 'cine-aegli'), isTrue);
      expect(again.freeId('standard'), 'standard-2');
      again.delete('standard', venue: 'cine-aegli');
      expect(again.template('standard', venue: 'cine-aegli')!.lengthMin, 20);
      expect(Directory('${lib.dir}${Platform.pathSeparator}deleted').listSync(), hasLength(1));
    });

    test('placeholders in Greek and English; an unknown one stays, an empty one goes', () {
      const feature = ShowItem(id: 'river', film: 'r.mkv', title: 'The River', startAt: ClockTime(21, 0), extra: {
        'programme': {'director': 'Μ. Παππά', 'runtime_min': 95, 'languages': ['ell', 'eng'], 'qa_guest': 'Μ. Π.'},
      });
      final en = placeholderValues(feature, lang: 'en', date: ShowDate(2026, 10, 7), venue: 'Cine Aegli', wifiName: 'Cinema');
      final el = placeholderValues(feature, lang: 'el', date: ShowDate(2026, 10, 7), venue: 'Cine Aegli');
      expect(fillPlaceholders('{next_title} by {director}, {runtime}, {start_time} on {date} at {venue}; Wi-Fi {wifi_name}', en),
          'The River by Μ. Παππά, 95 min, 21:00 on 7 Oct 2026 at Cine Aegli; Wi-Fi Cinema');
      expect(fillPlaceholders('{runtime}, {date}', el), '95 λεπτά, 7 Οκτ 2026');
      expect(fillPlaceholders('{sponsor} thanks {unknown}', en), 'thanks {unknown}');
      expect(preShowPlaceholders, hasLength(14));
    });
  });

  group('the expansion', () {
    final t = PreShowTemplate.fromJson(_standard());

    test('back-timed: the fixed entries end at the feature\'s start; the elastic one ends at its time', () {
      final show = ShowFile.parse(jsonEncode(_showRoot()));
      final x = expandTemplate(t, show.items[1], const {}, _ctx(t), date: ShowDate(2026, 10, 7));
      expect(x.plan.lengthS, 1200);
      expect(x.plan.fixedS, 150);
      expect(x.plan.elasticS, 1050);
      expect('${x.plan.startsAt}', '20:40');
      expect([for (final it in x.items) it['id']], ['river-pre1', 'river-pre2', 'river-pre3', 'river-pre4', 'river-pre5']);
      expect([for (final it in x.items) it['title']], [
        'Walk-in: The River Remembers', 'Sponsor: Εταιρεία Δοκιμής', 'Phones', 'Festival trailer', 'House lights',
      ]);
      final music = x.items[0]['intermission']! as Map;
      expect(music, {
        'length_s': 1050, 'end': 'auto', 'music': 'music/house.mp3', 'music_volume': 70, 'picture': 'slides/welcome.png',
        'until': '20:57:30',
      });
      expect((x.items[2]['intermission']! as Map)['announce'], 'phones_off');
      expect(x.items[3]['film'], 'trailers/festival.mkv');
      expect(x.items[3]['out_s'], 90);
      expect(x.items[3]['end_action'], 'next');
      final prompt = x.items[4]['intermission']! as Map;
      expect([prompt['end'], prompt['prompt']], ['go', 'Lights down for The River Remembers (95 min)']);
      expect(x.items[0]['from_template'], {'template': 'standard', 'for': 'river', 'entry': 0});
      expect(x.cues, [
        {'at': 'start-19:00', 'prompt': 'Doors open: Cine Aegli', 'from_template': 'standard'},
        {'at': 'start-0:30', 'osc': {'target': 'desk', 'path': '/eos/cue/1/fire', 'args': []}, 'from_template': 'standard'},
      ]);
      // In Greek
      final el = expandTemplate(t, show.items[1], const {}, _ctx(t, lang: 'el'));
      expect(el.items[0]['title'], 'Υποδοχή: The River Remembers');
    });

    test('the show file: the items before the feature, its own cues kept; the same again changes nothing; a new time moves them', () {
      final root = _showRoot();
      final show = ShowFile.parse(jsonEncode(root));
      final r = expandPreShows(root, show, _ctx(t));
      expect(r.root, isNotNull);
      final s2 = ShowFile.parse(jsonEncode(r.root));
      expect([for (final it in s2.items) it.id], ['short', 'river-pre1', 'river-pre2', 'river-pre3', 'river-pre4', 'river-pre5', 'river']);
      expect(s2.items[2].intermission!.lengthS, 20, reason: 'a template\'s 20 s slide is allowed');
      expect([for (final c in s2.items.last.cues) c.at.text], ['end-10', 'start-19:00', 'start-0:30']);
      expect(expandPreShows(r.root!, s2, _ctx(t)).root, isNull, reason: 'nothing changed');
      // the feature at 21:30: the elastic entry's end moves
      final later = Map<String, Object?>.of(r.root!);
      final items = [for (final x in later['items']! as List) Map<String, Object?>.of(x as Map<String, Object?>)];
      items.last['start_at'] = '21:30';
      later['items'] = items;
      final r2 = expandPreShows(later, ShowFile.parse(jsonEncode(later)), _ctx(t));
      expect(((r2.root!['items'] as List)[1] as Map)['intermission'], containsPair('until', '21:27:30'));
      // the pre-show removed from the feature: its items and cues go
      final none = Map<String, Object?>.of(r.root!);
      final items2 = [for (final x in none['items']! as List) Map<String, Object?>.of(x as Map<String, Object?>)];
      items2.last.remove('pre_show');
      none['items'] = items2;
      final r3 = expandPreShows(none, ShowFile.parse(jsonEncode(none)), _ctx(t));
      final s3 = ShowFile.parse(jsonEncode(r3.root));
      expect([for (final it in s3.items) it.id], ['short', 'river']);
      expect([for (final c in s3.items.last.cues) c.at.text], ['end-10']);
    });

    test('a template this laptop lacks keeps the items the file has; fixed entries too long', () {
      final root = expandPreShows(_showRoot(), ShowFile.parse(jsonEncode(_showRoot())), _ctx(t)).root!;
      final r = expandPreShows(root, ShowFile.parse(jsonEncode(root)), PreShowContext(templates: (id, v) => null));
      expect(r.root, isNull);
      expect(r.plans.single.template, isNull);
      final short = expandPreShows(_showRoot(preShow: {'template': 'standard', 'length_min': 2}), ShowFile.parse(jsonEncode(_showRoot())), _ctx(t));
      final plan = short.plans.single;
      expect([plan.lengthS, plan.fixedS, plan.elasticS, plan.overS], [120, 150, 0, 30]);
      final s = ShowFile.parse(jsonEncode(short.root));
      expect(s.items.where((it) => it.extra['from_template'] != null), hasLength(4), reason: 'no room: the elastic entry is left out');
    });

    test('an intermission of 20 s is refused without the template\'s mark', () {
      final root = _showRoot()
        ..['items'] = [
          {'id': 'x', 'kind': 'intermission', 'title': 'x', 'intermission': {'length_s': 20, 'until': '25:00'}},
        ];
      expect(() => ShowFile.parse(jsonEncode(root)),
          throwsA(isA<ShowFileException>().having((e) => e.problems, 'problems', [
            'items[0].intermission.length_s: 20 must be a whole number 60..7200',
            'items[0].intermission.until: "25:00" must be a time "HH:MM" or "HH:MM:SS" (24 h, Athens) or null',
          ])));
    });
  });

  group('the pre-show check', () {
    final t = PreShowTemplate.fromJson(_standard());

    Future<Map<String, CheckResult>> run(Show show, List<PreShowPlan> plans) async {
      final r = await PreShowChecks(system: _Sys()).run(PreShowInput(show: show, now: DateTime.utc(2026, 10, 7, 15), preShows: plans));
      return {for (final x in r) x.id: x};
    }

    test('fits; too long; no room for the elastic entry; the template missing', () async {
      final ok = expandPreShows(_showRoot(), ShowFile.parse(jsonEncode(_showRoot())), _ctx(t));
      var r = await run(ShowFile.parse(jsonEncode(ok.root)), ok.plans);
      expect(r['preshow:river']!.status, CheckStatus.pass);
      expect(r['preshow:river']!.detail, 'Standard 20 min, 20:00 from 20:40; the elastic entry 17:30');
      final long = expandPreShows(_showRoot(preShow: {'template': 'standard', 'length_min': 2}), ShowFile.parse(jsonEncode(_showRoot())), _ctx(t));
      r = await run(ShowFile.parse(jsonEncode(long.root)), long.plans);
      expect(r['preshow:river']!.status, CheckStatus.warn);
      expect(r['preshow:river']!.detail, 'Standard 20 min: the fixed entries take 2:30, the pre-show is 2:00: the film starts 0:30 late');
      r = await run(ShowFile.parse(jsonEncode(_showRoot())), [const PreShowPlan(featureId: 'river', templateId: 'standard')]);
      expect(r['preshow:river']!.detail, contains('is not on this laptop'));
    });
  });

  group('the engine and the scheduler', () {
    late Directory dir;
    late FakeMpv mpv;
    late MpvIpc ipc;
    late ShowEngine engine;
    late DateTime now;
    final events = <ShowEvent>[];
    String f(String n) => '${dir.path}${Platform.pathSeparator}$n';

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('preshow_engine');
      for (final n in ['salt.mkv', 'river.mkv', 'holding.png', 'inter.png', 'house.mp3', 'welcome.png', 'sponsor.png', 'trailer.mkv']) {
        await File(f(n)).writeAsString('x');
      }
      now = DateTime.utc(2026, 10, 7, 17, 40); // 20:40 in Athens
      events.clear();
      mpv = FakeMpv();
      ipc = MpvIpc(mpv.connect(), timeout: const Duration(seconds: 1));
    });
    tearDown(() async {
      await engine.dispose();
      await ipc.close();
      await dir.delete(recursive: true);
    });

    Show show() => ShowFile.parse(jsonEncode({
          'format': 'ecoframes-show',
          'version': 2,
          'schedule': {'date': '2026-10-07', 'time_zone': 'Europe/Athens', 'arm_min': 15},
          'audio': {'output': null, 'channels': 4},
          'holding_picture': 'holding.png',
          'items': [
            {'id': 'river-pre1', 'kind': 'intermission', 'title': 'Walk-in', 'from_template': {'template': 'standard', 'for': 'river', 'entry': 0},
              'intermission': {'length_s': 600, 'end': 'auto', 'music': 'house.mp3', 'picture': 'welcome.png', 'until': '20:59:30'}},
            {'id': 'river-pre2', 'kind': 'intermission', 'title': 'Sponsor', 'from_template': {'template': 'standard', 'for': 'river', 'entry': 1},
              'intermission': {'length_s': 20, 'end': 'auto', 'picture': 'sponsor.png', 'prompt': 'Lights to half', 'announce': 'phones_off'}},
            {'id': 'river-pre3', 'title': 'Trailer', 'film': 'trailer.mkv', 'out_s': 10, 'end_action': 'next', 'from_template': {'template': 'standard', 'for': 'river', 'entry': 2}},
            {'id': 'river', 'title': 'The River', 'film': 'river.mkv', 'start_at': '21:00', 'end_action': 'holding'},
          ],
        }), baseDir: dir.path);

    Future<void> start() async {
      engine = ShowEngine(show: show(), audioCheckTimeout: const Duration(milliseconds: 300), clock: () => now)
        ..intermissionSlide = ((next) async => f('inter.png'))
        ..musicFadeOut = const Duration(milliseconds: 20);
      engine.events.listen(events.add);
      await engine.bind(ipc, reattached: false);
      await settle();
    }

    test('the entries one after the other: their picture, no countdown, the elastic one ending at its time', () async {
      await start();
      await engine.cue(0);
      await settle(20);
      final v = engine.state.intermission!;
      expect(AthensTime(v.endsUtc).hms, '20:59:30', reason: 'until, not 10 minutes');
      expect(mpv.lastCommand('loadfile')![4], containsPair('cover-art-files', f('welcome.png')));
      expect(mpv.lastCommand('osd-overlay')!.sublist(1, 3), [countdownOverlayId, 'none'], reason: 'no countdown on a template\'s picture');
      now = DateTime.utc(2026, 10, 7, 17, 59, 30);
      await engine.tick();
      await settle(30);
      expect(engine.state.intermission?.itemId, 'river-pre2', reason: 'the next entry begins by itself');
      final began = events.where((e) => e.type == ShowEvent.intermission).last;
      expect(began.data, containsPair('prompt', 'Lights to half'));
      expect(began.data, containsPair('announce', 'phones_off'));
      expect(mpv.lastCommand('loadfile')![1], f('sponsor.png'));
      // the trailer after it: armed behind the slide, then played
      now = now.add(const Duration(seconds: 20));
      await engine.tick();
      await settle(40);
      expect(engine.state.item?.id, 'river-pre3');
    });

    test('the scheduler does not arm the feature while its pre-show plays; it starts as the pre-show ends', () async {
      await start();
      final sched = ShowScheduler(host: engine, clocks: _FixedClocks(() => now));
      addTearDown(sched.dispose);
      sched.updateShow(engine.show);
      await engine.cue(0);
      await settle(20);
      now = DateTime.utc(2026, 10, 7, 17, 50); // 20:50, armed at 15 min before
      await sched.tick();
      expect(engine.state.armedIndex, isNull, reason: 'the pre-show plays: the feature is not armed');
      expect(sched.view.starts.firstWhere((x) => x.id == 'river').noteMsg?.code, 'sched.pre_show');
      expect(engine.state.intermission?.itemId, 'river-pre1');
    });

    test('a template\'s item is changed through its template only', () async {
      await start();
      expect(() => engine.checkEdit(EditItem('river-pre2', const {'title': 'x'})),
          throwsA(isA<EngineRefused>().having((e) => e.msg.code, 'code', 'engine.edit_from_template')));
      expect(() => engine.checkEdit(const RemoveItem('river-pre3')), throwsA(isA<EngineRefused>()));
      engine.checkEdit(EditItem('river', const {'title': 'x'}));
      engine.checkEdit(ReplaceItems(const []));
    });
  });
}

PreShowException expectThrows(void Function() f) {
  try {
    f();
  } on PreShowException catch (e) {
    return e;
  }
  fail('no PreShowException');
}

class _Sys implements SystemProbe {
  @override
  String os = 'linux';
  @override
  Duration localOffset = const Duration(hours: 3);
  @override
  Future<PowerSetting?> power(PowerKey key) async => null;
  @override
  Future<bool?> hasLid() async => null;
  @override
  Future<PowerPlans?> powerPlans() async => null;
  @override
  Future<Map<String, String>?> registry(String key) async => null;
  @override
  Future<NotificationState?> notificationState() async => null;
  @override
  Future<List<DisplayInfo>> displays() async => const [];
  @override
  Future<List<AudioEndpoint>> audioEndpoints() async => const [];
}

class _FixedClocks implements Clocks {
  _FixedClocks(this.now);

  final DateTime Function() now;
  final _mono = Stopwatch()..start();

  @override
  DateTime nowUtc() => now();

  @override
  Duration monotonic() => _mono.elapsed;
}
