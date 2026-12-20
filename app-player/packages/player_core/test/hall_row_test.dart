// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.53.0 (P20, our hall layout of 2026-11-04): the hall row. With a film's names and plan, between films, the
/// hall's line out (`[line_out]`, contract/profile-line-out) takes the film's hall version (its original, INT) as the
/// pair or the one channel the record routes, `mono` for a mono PA, `level_db` when the show sets it; only for a hub that
/// reports a line out, in show mode only under the plan rule. And what 0.52.1 did with a live `[line_out]`: the names
/// apply kept it (a line edit), so the port changes nothing there.
library;

import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

const repo = '../../..';
String readRepo(String path) => File('$repo/$path').readAsStringSync();

Map<String, Object?> _v(String slot, List<int> usb, String lang, String role, {bool stereo = false}) => {
      'slot': slot,
      'usb': usb,
      'role': role,
      'language': lang,
      'status': 'ok',
      'how': 'ok',
      'name': 'Cinema $slot',
      'program_info': '$slot info',
      'el': '',
      if (stereo) 'stereo': true,
    };

ShowItem _film(String id, List<Map<String, Object?>> bs) => ShowItem(id: id, film: '$id.mkv', title: id, extra: {
      'film_tracks': {'confirmed': true, 'read_by': 'ffprobe+tracks.json', 'master': true, 'broadcasts': bs},
    });

/// A master for the 8-channel card's four pairs: INT on USB 1+2 (the hall's), EL 3+4, AD 5+6, KIDS 7+8.
final _pairs = filmNamesOf(_film('P', [
  _v('INT', [1, 2], 'eng', 'original'),
  _v('EL', [3, 4], 'ell', 'dub'),
  _v('AD', [5, 6], 'ell', 'ad'),
  _v('KIDS', [7, 8], 'ell', 'kids'),
]));

/// A master for the 4-channel card: INT on USB 1 alone.
final _mono = filmNamesOf(_film('M', [
  _v('INT', [1], 'eng', 'original'),
  _v('EL', [2], 'ell', 'dub'),
  _v('AD', [3], 'ell', 'ad'),
  _v('KIDS', [4], 'ell', 'kids'),
]));

HubStatus _hub({bool lineOut = true}) => HubStatus.fromJson({
      'state': 'on_air',
      if (lineOut) 'line_out': {'state': 'on', 'source': 'stream', 'stream': 1, 'name': 'Cinema INT', 'level_db': -6, 'muted': false},
    }, null);

class _Hub extends KitControl {
  _Hub(this.text) : super(KitClient(Uri.parse('http://127.0.0.1:9')), log: (_, _) {});

  String text;
  String? saved;
  HubQuestion? question;
  bool? answer;

  @override
  Future<({String? text, KitOutcome? error})> readProfile(String name, {Future<String?> Function(Msg reason)? askPin}) async =>
      (text: text, error: null);

  @override
  Future<KitOutcome> run(KitRequest r,
      {String? filmLoaded, required Future<bool> Function(KitQuestion q) ask, Future<String?> Function(Msg reason)? askPin}) async {
    if (r.command == KitCommand.profileSave) {
      saved = r.text;
      return const KitOutcome(KitOutcomeKind.done, 'saved');
    }
    final q = question;
    if (q != null) {
      answer = await ask(q);
      if (answer != true) return const KitOutcome(KitOutcomeKind.declined, 'not confirmed');
    }
    return const KitOutcome(KitOutcomeKind.done, 'applied', body: {'apply': 7});
  }
}

HubQuestion _audioQuestion() => HubQuestion(KitRequest.profile(KitCommand.profileApply, KitControl.profileName),
    confirmText: "Applying changes what the hall's speakers play (the line out); the broadcasts and phones are not touched.",
    impact: const ['audio']);

void main() {
  test('the hall version is the film\'s original (INT): its pair, or its one channel', () {
    expect(hallVersionOf(_pairs)!.slot, 'INT');
    var lo = hallLineOutFor(_pairs, const HallLineSettings())!;
    expect([lo.source, lo.usbChannel, lo.usbChannelR, lo.mono, lo.levelDb], [lineSrcUsb, 0, 1, false, null]);
    expect(lineOutText(lo), 'Line out: USB 1+2 in stereo');
    lo = hallLineOutFor(_pairs, const HallLineSettings(mono: true, levelDb: -6))!;
    expect([lo.usbChannelR, lo.mono, lo.levelDb], [1, true, -6]);
    expect(lineOutText(lo), 'Line out: USB 1+2 (mono), -6 dB');
    lo = hallLineOutFor(_mono, const HallLineSettings(mono: true, levelDb: -12))!;
    expect([lo.usbChannel, lo.usbChannelR, lo.mono, lo.levelDb], [0, lineNone, false, -12], reason: 'one channel: nothing to mix');
    expect(lineOutText(lo), 'Line out: USB 1 (mono), -12 dB');
    expect(hallLineOutFor(_pairs, const HallLineSettings(follow: false)), isNull);
    // a stereo version (ADR-0036) is its pair; a film without INT: its original, else its first own version
    final st = filmNamesOf(_film('S', [_v('EL', [3], 'ell', 'dub'), _v('V5', [1, 2], 'fra', 'original', stereo: true)]));
    expect([hallVersionOf(st)!.slot, hallVersionOf(st)!.usbChannelR], ['V5', 1]);
    expect(hallVersionOf(filmNamesOf(_film('D', [_v('EL', [3], 'ell', 'dub'), _v('AD', [4], 'ell', 'ad')])))!.slot, 'EL');
    // INT filled from nothing (prepare_film's "filled from INT" is never INT itself): an empty place is not the hall's
    final filled = filmNamesOf(_film('F', [
      {..._v('INT', [1], 'eng', 'original'), 'how': 'filled from INT'},
      _v('EL', [2], 'ell', 'dub'),
    ]));
    expect(hallVersionOf(filled)!.slot, 'EL');
    expect(lineOutText(LineOut(source: lineSrcOff)), 'Line out: off');
    expect(lineOutText(LineOut(stream: 2)), 'Line out: stream 2');
  });

  test('the show\'s settings (hall_line_out) and the hub: only a hub that reports a line out gets the hall row', () {
    expect(hallLineOf(const Show()).follow, isTrue);
    final s = hallLineOf(const Show(extra: {
      'hall_line_out': {'mono': true, 'level_db': -9}
    }));
    expect([s.follow, s.mono, s.levelDb], [true, true, -9]);
    expect(hallLineOf(const Show(extra: {'hall_line_out': {'follow': false, 'level_db': 3}})).follow, isFalse);
    expect(hallLineOf(const Show(extra: {'hall_line_out': {'level_db': 3}})).levelDb, isNull, reason: 'outside -60..0');
    expect(hallLineOf(const Show(extra: {'hall_line_out': {'level_db': -6.5}})).levelDb, isNull);
    expect(planSettingsOf(const Show(), _hub()).hallLine, isNotNull);
    expect(planSettingsOf(const Show(), _hub(lineOut: false)).hallLine, isNull, reason: 'no status.line_out: no DAC');
    expect(planSettingsOf(const Show(), null).hallLine, isNull);

    // The Settings window's fields: written only when set (an old show file stays as it was), removed when back.
    final d = SettingsDraft.fromRoot(jsonDecode(ShowFile.encode(const Show())) as Map<String, Object?>);
    expect(d.values.containsKey('hall_line_out'), isFalse);
    d
      ..set('hall_line_out.mono', true)
      ..set('hall_line_out.level_db', -9);
    expect(d.changes['hall_line_out'], {'mono': true, 'level_db': -9});
    final root = EditSettings(d.values).applyTo(jsonDecode(ShowFile.encode(const Show())) as Map<String, Object?>);
    final again = SettingsDraft.fromRoot(root)..set('hall_line_out.mono', null);
    expect(again.changes['hall_line_out'], {'mono': deleteKey});
  });

  test('namesChanges: the line out joins the film audio plan; the same pair, show mode without the plan rule, or a pair the '
      'other card has not got: unchanged', () {
    final live = defaultProfile('Cinema', 8);
    const plan = PlanSettings(hallLine: HallLineSettings(levelDb: -6));
    var d = namesChanges(live, _pairs, plan: plan);
    expect(d.plan!.lineOut!.toJson(), {'source': 'usb', 'stream': 1, 'usb_channel': 0, 'usb_channel_r': 1, 'mono': false, 'level_db': -6});
    expect([d.plan!.changes, d.plan!.audio, d.plan!.encode], [true, true, false]);
    expect(d.plan!.en, endsWith('. Line out: USB 1+2 in stereo, -6 dB'));
    expect(d.plan!.toJson()['line_out'], {
      'from': {'source': 'stream', 'stream': 1, 'usb_channel': -1, 'usb_channel_r': -1, 'mono': false, 'level_db': null},
      'to': {'source': 'usb', 'stream': 1, 'usb_channel': 0, 'usb_channel_r': 1, 'mono': false, 'level_db': -6},
    });
    // without the show's wish (a hub without a line out) nothing changes, as 0.52.1
    expect(namesChanges(live, _pairs, plan: const PlanSettings()).plan!.lineOut, isNull);
    // in show mode: only under the plan rule (the hub refuses a [line_out] change under names only)
    expect(namesChanges(live, _pairs, plan: plan, showMode: true).plan!.lineOut, isNull);
    expect(namesChanges(live, _pairs, plan: plan, showMode: true, showPlan: true).plan!.lineOut, isNotNull);
    // the hub has it: no change
    live.lineOut = LineOut(source: lineSrcUsb, usbChannel: 0, usbChannelR: 1, levelDb: -6);
    d = namesChanges(live, _pairs, plan: plan);
    expect(d.plan!.lineOut, isNull);
    // a pair the profile's other card (4 channels) has not got: the names go, the line out stays
    final film78 = filmNamesOf(_film('X', [_v('INT', [7, 8], 'eng', 'original')]));
    final two = setOtherCard(defaultProfile('Cinema', 8), 4)!;
    expect(namesChanges(two, film78, plan: plan).plan!.lineOut, isNull);
    expect(namesChanges(defaultProfile('Cinema', 8), film78, plan: plan).plan!.lineOut!.usbChannel, 6);
  });

  test('setProfileTexts: [line_out] written last as the hub\'s writer has it; an existing section edited in place', () {
    final live = defaultProfile('Cinema', 8);
    const plan = PlanSettings(hallLine: HallLineSettings(levelDb: -6));
    final d = namesChanges(live, _pairs, plan: plan);
    final out = setProfileTexts(serializeProfile(live), d.changes, plan: d.plan);
    expect(out, endsWith('\n[line_out]\nsource = usb\nusb_channel = 0\nusb_channel_r = 1\nlevel_db = -6\n'));
    final p = parseProfile(out);
    expect(p.ok, isTrue, reason: p.message);
    expect(p.profile.lineOut.toJson(), d.plan!.lineOut!.toJson());

    // Our file: its comments stay, a one-channel film drops usb_channel_r, a mono PA writes mono = 1.
    final hallPair = readRepo('tools/ui_sim/profiles/festival_hall_pair.ini');
    final owner = parseProfile(hallPair).profile;
    final one = namesChanges(owner, filmNamesOf(_film('Y', [_v('INT', [3], 'eng', 'original')])),
        plan: const PlanSettings(hallLine: HallLineSettings(levelDb: -6)), planOnly: true);
    expect(lineOutText(one.plan!.lineOut!), 'Line out: USB 3 (mono), -6 dB');
    final t1 = setProfileTexts(hallPair, one.changes, plan: one.plan);
    expect(t1, contains("# the hall's speakers: USB 1 left, USB 2 right, 6 dB below the DAC's full scale\nsource = usb\nusb_channel = 2\nlevel_db = -6"));
    expect(t1, isNot(contains('usb_channel_r')));
    final mono = namesChanges(owner, _pairs, plan: const PlanSettings(hallLine: HallLineSettings(mono: true)), planOnly: true);
    final t2 = parseProfile(setProfileTexts(hallPair, mono.changes, plan: mono.plan));
    expect(t2.ok, isTrue, reason: t2.message);
    expect([t2.profile.lineOut.usbChannel, t2.profile.lineOut.usbChannelR, t2.profile.lineOut.mono, t2.profile.lineOut.levelDb], [0, 1, true, null]);
  });

  test('between films: the hub\'s question for the line out (audio) is answered yes only when the hall row changes it', () async {
    final live = defaultProfile('Cinema', 8);
    // names already there: only the line out changes
    final named = parseProfile(setProfileTexts(serializeProfile(live), namesChanges(live, _pairs).changes)).profile;
    final hub = _Hub(serializeProfile(named))..question = _audioQuestion();
    final plan = planSettingsOf(const Show(extra: {'hall_line_out': {'level_db': -6}}), _hub());
    final r = await applyFilmNames(hub, _pairs, plan: plan);
    expect(r.kind, NamesResultKind.applied, reason: '${r.why?.en}');
    expect(hub.answer, isTrue);
    expect(parseProfile(hub.saved!).profile.lineOut.toJson()['usb_channel_r'], 1);
    final m = namesMessage('P', r);
    expect(m.en, contains('Line out: USB 1+2 in stereo, -6 dB. Nothing restarts.'));
    expect(m.args['plan'], isA<Map<String, Object?>>());

    // the same film again: nothing to send
    expect((await applyFilmNames(_Hub(hub.saved!), _pairs, plan: plan)).kind, NamesResultKind.same);
    // a question about audio when the player sends no line out (a hub without one): not ours, nothing applied
    final other = _Hub(serializeProfile(live))..question = _audioQuestion();
    final r2 = await applyFilmNames(other, _pairs, plan: const PlanSettings());
    expect([r2.kind, other.answer], [NamesResultKind.notApplied, false]);
  });

  test('0.52.1 and a live [line_out]: the names apply keeps the section as it is (line edits; the port parses it now)', () async {
    final hallPair = readRepo('tools/ui_sim/profiles/festival_hall_pair.ini');
    final film = filmNamesOf(_film('E', [_v('INT', [3], 'eng', 'original'), _v('EL', [4], 'ell', 'dub')]));
    final hub = _Hub(hallPair);
    final r = await applyFilmNames(hub, film); // no plan: a hub without a line out, or the show's follow off
    expect(r.kind, NamesResultKind.applied, reason: '${r.why?.en}');
    final section = hallPair.substring(hallPair.indexOf('\n[line_out]\n')); // (the file's comments name it too)
    expect(hub.saved, endsWith(section));
    expect(parseProfile(hub.saved!).profile.lineOut.toJson(), parseProfile(hallPair).profile.lineOut.toJson());
  });
}
