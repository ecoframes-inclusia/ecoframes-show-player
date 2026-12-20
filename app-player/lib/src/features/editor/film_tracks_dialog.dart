// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The Sound and subtitles dialog (0.23.0, P11l; the design notes of the player "Version 0.23.0 (P11l)"): what
/// media's recogniser and prepare_film's tracks.json say about a film, as proposals the operator
/// confirms or changes: the four broadcasts (version, language, how sure, why, conflicts) and their
/// names for the kit profile; an unprepared film's tracks and the prepare_film command; one subtitle
/// track or file, or none, proposed from the film's language and the hall's; the Check film report.
/// Confirm writes the item's `film_tracks` (an addition to the show file), its bottom subtitle track
/// and (an unprepared film) its audio track, as one step of Ctrl+Z.
///
/// 0.25.0 (P11p, ADR-0019 point 4): an unprepared film plays either its own tracks mapped live to the
/// four broadcasts (any version on any broadcast, the gains to the film's level measured with ffmpeg)
/// or one track on every broadcast as before.
///
/// 0.26.0 (P11q, ADR-0019 points 2 and 3): the show's USB layout (four stereo pairs, or eight mono
/// versions on the 8-channel card); in mono8 up to eight rows, each version with an Auracast tick (at
/// most four: the others go to the phones only, USB 5..8, the profile's [phone.N]); a mono8 master
/// shows its phone-only versions too.
///
/// 0.51.0 (P17, ADR-0036 points 1, 6 and 7): the Operator's rows get a Sound column (Auto / Mono / Stereo per version,
/// the per-channel layouts mono8 and mono16), each row's result and why, the consequences in plain words (never
/// blocking), and the summary of stereo versions, USB channels and the encoder's room; Confirm writes the film's Sound
/// plan (the stereo pairs and the places they move the versions to). Never changed while this film is loaded.
library;

import 'dart:async';
import 'dart:convert' show jsonEncode, utf8;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../captions/captions_section.dart';
import '../kit/kit_controller.dart';
import '../playlist/film_checks.dart' show FilmChecks;
import '../safety/confirm.dart' show askYesNo;
import '../../l10n/strings.dart';
import '../../l10n/tracks_strings.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';
import '../../ui/chips.dart';
import '../../ui/toggle_row.dart';
import '../../workspace/arrange.dart' show announce;
import '../source/source_controller.dart';
import 'edit_commands.dart';
import 'editor_frame.dart';
import 'inspector_sound.dart' show versionKindOfRole;
import 'sound_switch_cell.dart';

/// The languages offered for the hall (the show's own is added when it is another one).
const hallLanguages = ['ell', 'eng', 'fra', 'deu', 'spa', 'ita'];

/// Opens the dialog for item [id]; [ask] reads the film even while another plays.
Future<void> showFilmTracks(BuildContext context, String id, {bool ask = false}) => showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => FilmTracksDialog(id: id, ask: ask),
    );

class FilmTracksDialog extends StatefulWidget {
  const FilmTracksDialog({super.key, required this.id, this.ask = false});

  final String id;
  final bool ask;

  @override
  State<FilmTracksDialog> createState() => _FilmTracksDialogState();
}

class _FilmTracksDialogState extends State<FilmTracksDialog> {
  FilmTracksRead? _read;
  bool _reading = false;
  bool _saving = false;
  List<String> _problems = const [];

  int? _aid;
  final _streams = <String, int?>{};

  /// The broadcasts whose track the operator chose (also the proposed one again: a conflict resolved).
  final _touched = <String>{};

  /// P11s: the rows whose name or program info the operator typed (the per-film override, ADR-0022
  /// point 3): the names proposed from the film's languages leave them as they are.
  final _typed = <String>{};
  final _names = <String, TextEditingController>{};
  final _infos = <String, TextEditingController>{};

  /// The subtitle chosen: an option's id, `none`, or null (not chosen yet).
  String? _sub;

  /// 0.36.0 (P12c): which subtitles go to the phones (the item's record, else the defaults).
  List<CaptionChoice> _cc = const [];
  List<CaptionChoice> _ccDefaults = const [];
  String? _hall;

  /// 0.57.0 (C): the dialog's choices when it read the film ([_draftKey]): Apply now saves first what changed since.
  String? _draftAtLoad;

  /// P11p, an unprepared film: how it plays, each broadcast's version for the live mapping (an index
  /// into the film's audio tracks, -1 = the original again), the gains and the measured loudness.
  SoundWay _play = SoundWay.track;
  final _live = <String, int>{};

  /// P11u: the operator picked the way here (kept when the film is read again); the way the player
  /// chose ([FilmTracksRecord.liveAuto]: the film's sure versions) is said in a note.
  bool _playChosen = false;
  bool _playAuto = false;

  /// P11u: the downmix of each 5.1 or 7.1 version, by track (absent: its default).
  final _downmix = <(int?, int, int?), String>{};

  /// P11q: the live rows' Auracast ticks (row id -> also on Auracast); the rows are the proposal's
  /// four broadcasts, then (mono8) the phone rows P1..P4.
  final _aur = <String, bool>{};
  List<String> _rows = const [];

  /// 0.54.1 (P25, our card of 2026-11-12: "allow phones off"): the rows whose version is not sent (row id -> the
  /// phone-only place kept empty for it, 5.., or null: it left Auracast too, no place). A kept place is never given to
  /// another version, so the other phone streams keep their numbers and USB channels (no renumbering; the hub keeps a
  /// stream that stays on on its route, also in show mode).
  final _off = <String, int?>{};

  /// The phone-only places kept empty ([_off]).
  Set<int> get _gaps => {for (final n in _off.values) ?n};

  /// 0.56.2 (F02, our card of 2026-11-18): the Auracast rows a confirmed record holds without a version of their
  /// own (`filled from INT`, `missing`, or no place at all: the operator switched their version off). They open with
  /// Headphones and Phones off, are not counted, keep their "not used (off)" label, and stay off at the next Confirm (the
  /// plan fills the empty Auracast places with the original as before: the record and the names do not change).
  final _unused = <String>{};

  /// The phone-only places in use: the versions sent to the phones only, and the places kept empty.
  int get _phonePlaces => _rows.where((id) => !(_aur[id] ?? true) && (_live[id] ?? -1) >= 0 && !_off.containsKey(id)).length + _gaps.length;

  /// 0.51.0 (P17, ADR-0036): the operator's Sound switch per row (row id -> Auto / Mono / Stereo): the record's `sound`
  /// or the operator's change here; a row left out takes its kind's starting value ([defaultSound]).
  final _sound = <String, SoundSwitch>{};

  /// The show's USB layout (pairs, mono8, mono4): the drop-down's; the plan's is the proposal's (it was
  /// read for the show's layout).
  String _layout = 'pairs';
  String get _planLayout => _read?.proposal?.usbLayout ?? _layout;
  bool _gains = true;
  Map<(int?, int, int?), MeasuredLoudness> _measured = const {};
  double? _filmLufs;
  bool _measuring = false;
  String? _measureNote;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // 0.51.1 (P17b): the hub's stereo room read again before planning, and followed while the dialog is open
      final kit = _kit = AppScope.of(context).kit;
      _roomSeen = _roomKey(kit);
      kit.addListener(_roomChanged);
      unawaited(kit.refreshInfo());
      unawaited(_load(ask: widget.ask));
    });
  }

  KitController? _kit;
  String _roomSeen = '';
  bool _planning = false;

  static String _roomKey(KitController kit) {
    final r = kit.view.hub?.stereoRoom ?? StereoRoom.none;
    return '${r.phoneStreams}/${r.broadcasts}/${r.text}';
  }

  void _roomChanged() {
    final kit = _kit;
    if (kit == null || !mounted || _roomKey(kit) == _roomSeen) return;
    setState(() => _roomSeen = _roomKey(kit));
  }

  @override
  void dispose() {
    _kit?.removeListener(_roomChanged);
    for (final c in [..._names.values, ..._infos.values]) {
      c.dispose();
    }
    // 0.49.0 (P15, item 15): the version heard stops with the dialog
    final src = _listenSource;
    if (_listening != null && src != null) unawaited(src.stop().then((_) => src.engine.setSound(false)));
    super.dispose();
  }

  ShowItem? get _item => AppScope.of(context).playback.state.show.items.where((it) => it.id == widget.id).firstOrNull;

  Future<void> _load({bool ask = false}) async {
    final scope = AppScope.of(context);
    final ed = scope.editor;
    final item = _item;
    if (ed == null || item == null) return;
    final show = scope.playback.state.show;
    // 0.56.4 (F21, our card of 2026-11-18): a confirmed film opens with its own hall language (Silver Robins:
    // Greek, its audio description on the hall's pair), not the show's (German, set for another film), and is planned
    // with it; the show's is only the default for a film never confirmed
    final own = _hallChosen ?? _ownHall(item);
    setState(() => _reading = true);
    final r = await ed.readFilmTracks(show.resolve(item.film),
        read: ask, subFiles: [for (final s in item.subtitles) show.resolve(s)], hall: own);
    if (!mounted) return;
    setState(() {
      _reading = false;
      _read = r;
      _hall = own ?? hallLanguageOf(show);
      _layout = usbLayoutOf(show);
      final p = r.proposal;
      if (p != null) _initChoices(p, item, show);
      // 0.56.4 (F21): the hall language changed here for a confirmed film: its places are planned again, so every row's
      // name comes from the new plan (the record's names belong to the old places: two rows could share one)
      final rules = r.rules;
      if (_hallChosen != null && p != null && !p.isMaster && rules != null) {
        _typed.clear();
        _namesFromPlan(p, rules);
      }
      // (the first read only: a hall language changed here reads the film again, and is a change of the dialog's own)
      if (p != null) _draftAtLoad ??= _draftKey();
    });
  }

  /// 0.57.0 (C): every choice of the dialog in one string (the hall, the versions and their rows, names, switches,
  /// gains, subtitles, captions), to see whether the operator changed something since the film was read.
  String _draftKey() => jsonEncode([
        _hall, _aid, _sub, _play.name, _playChosen, _gains, _layout, //
        {for (final e in _live.entries) e.key: e.value},
        {for (final e in _aur.entries) e.key: e.value},
        {for (final e in _off.entries) e.key: e.value},
        {for (final e in _sound.entries) e.key: e.value.name},
        {for (final e in _streams.entries) e.key: e.value},
        {for (final e in _names.entries) e.key: e.value.text},
        {for (final e in _infos.entries) e.key: e.value.text},
        CaptionsRecord(choices: _cc).toJson(),
      ]);

  /// 0.57.0 (C): something to apply to the film on the projector: a choice changed here, a film never confirmed, or a
  /// confirmed choice the film does not play with yet (the engine's [PlayerState.soundChanged]).
  bool get _applyNowUseful {
    final item = _item;
    final rec = item == null ? null : FilmTracksRecord.of(item);
    return AppScope.of(context).playback.state.soundChanged ||
        (_draftAtLoad != null && _draftKey() != _draftAtLoad) ||
        (_read?.proposal != null && !(rec?.confirmed ?? false));
  }

  /// 0.57.0 (C, our 11-20 request): asks first (Keep playing is the default), saves what changed here (as
  /// Confirm), then the film is loaded again at its place with it ([EditCommands.applySoundNow]).
  Future<void> _applyNow() async {
    final scope = AppScope.of(context);
    final s = scope.strings, tk = s.tk;
    final item = _item;
    if (item == null || scope.editor == null) return;
    final st = scope.playback.state;
    final ok = await askYesNo(context,
        title: tk.applyNowTitle,
        body: tk.applyNowBody(item.displayTitle, _hms(st.position)),
        yes: tk.applyNowYes,
        no: s.us.keepPlaying,
        keepDefault: true);
    if (!ok || !mounted) return;
    final rec = FilmTracksRecord.of(item);
    if ((_draftAtLoad != null && _draftKey() != _draftAtLoad) || !(rec?.confirmed ?? false)) {
      await _confirm(applyNow: true);
      return;
    }
    Navigator.of(context).pop();
    await _runApplyNow(scope, item.displayTitle);
  }

  static Future<void> _runApplyNow(AppScope scope, String title) async {
    final s = scope.strings;
    try {
      await scope.editor!.applySoundNow();
      scope.playback.message = s.tk.applyNowDone(title);
    } on EngineRefused catch (e) {
      scope.playback.message = s.msg(e.msg);
    }
  }

  static String _hms(double s) {
    final t = s.floor();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t ~/ 3600}:${two(t ~/ 60 % 60)}:${two(t % 60)}';
  }

  void _initChoices(FilmTracksProposal p, ShowItem item, Show show) {
    final rec = FilmTracksRecord.of(item);
    for (final b in [...p.broadcasts, if (p.isMaster) ...p.phones]) {
      final name = _keptName(rec?.nameOf(b.slot), b.name);
      (_names[b.slot] ??= TextEditingController()).text = name.name;
      (_infos[b.slot] ??= TextEditingController()).text = name.programInfo;
      if (b.name != null && (name.name != b.name!.name || name.programInfo != b.name!.programInfo)) _typed.add(b.slot);
      final kept = rec?.broadcasts.where((x) => x['slot'] == b.slot).firstOrNull;
      _streams[b.slot] = rec != null && rec.confirmed && kept != null && kept.containsKey('stream') ? kept['stream'] as int? : b.stream;
      if (rec != null && rec.confirmed && kept?['status'] == 'operator') _touched.add(b.slot);
    }
    _aid = p.isMaster ? null : (rec != null ? item.aid : (p.proposedAid ?? item.aid));
    if (!p.isMaster) _initLive(p, rec);
    // The subtitle: what the item shows once a choice was made, else the proposal.
    final now = _currentSub(item, p, show);
    _sub = rec != null && now != null ? now : (p.proposedSubtitle?.id ?? 'none');
    final rules = _read?.rules;
    _ccDefaults = captionChoicesFor(p.subtitles, null, rules, proposed: p.proposedSubtitle, hall: p.hallLanguage);
    _cc = captionChoicesFor(p.subtitles, CaptionsRecord.of(item), rules, proposed: p.proposedSubtitle, hall: p.hallLanguage);
  }

  /// The name a row starts with: the record's, unless it is the rules' own 1.3 name of a version the
  /// rules 1.4 now name from its language (then the proposal's, ADR-0022).
  static BroadcastName _keptName(BroadcastName? kept, BroadcastName? proposed) {
    if (kept == null) return proposed ?? const BroadcastName(name: '');
    if (proposed != null && proposed.named14 && !kept.named14 && (kept.name.isEmpty || kept.name == proposed.name13)) return proposed;
    return kept;
  }

  /// P11s (rules 1.4): every row the operator has not typed gets its name and program info from the
  /// plan of the rows as they are now (the film's languages, the show's venue and festival language).
  void _namesFromPlan(FilmTracksProposal p, TrackRules rules) {
    final TrackPlan? plan;
    try {
      plan = _livePlan(p, rules, measured: false);
    } on ArgumentError {
      return;
    }
    if (plan == null) return;
    final pos = _positions();
    for (final id in _rows) {
      if (_typed.contains(id)) continue;
      final n = pos[id];
      final b = n == null ? null : plan.at(n)?.broadcast;
      _names[id]!.text = b?.name ?? '';
      _infos[id]!.text = b?.programInfo ?? '';
    }
  }

  /// P11p: the live mapping's versions as the record has them (a live record), else as proposed (a
  /// conflict is not chosen by itself), the way it plays, the gains and the measured loudness.
  void _initLive(FilmTracksProposal p, FilmTracksRecord? rec) {
    final audio = p.recognition?.audio ?? const <RecognisedTrack>[];
    int at(Object? stream, Object? channel) => audio.indexWhere((t) => t.stream == stream && t.channel == channel);
    // P11u: the player's own plan (sure versions only) shows the proposal's rows again, probable ones too:
    // the operator confirms them here
    final liveRec = rec != null && rec.play == SoundWay.live && !(rec.liveAuto && !rec.confirmed);
    // P11q: in mono8 the four broadcasts' rows, then four phone rows (P11w: twelve in mono16); the
    // record by its positions
    final phoneRows = layoutPlaces(p.usbLayout).phones;
    final mono8 = phoneRows > 0;
    _rows = [for (final b in p.broadcasts) b.slot, for (var i = 1; i <= phoneRows; i++) 'P$i'];
    for (final id in _rows) {
      _names.putIfAbsent(id, TextEditingController.new);
      _infos.putIfAbsent(id, TextEditingController.new);
      _aur[id] = !id.startsWith('P') || !mono8;
    }
    final recLayout = liveRec ? rec.live?.usbLayout : null;
    _sound.clear();
    _off.clear();
    _unused.clear();
    if (liveRec && mono8 && recLayout == p.usbLayout) {
      // (0.51.0, P17: an Auracast place left silent for a stereo pair's right channel is no row)
      final aurRec = [for (final x in rec.broadcasts) if (x['auracast'] != false && x['silent'] != true) x];
      final phoneRec = [for (final x in rec.broadcasts) if (x['auracast'] == false) x];
      void take(String id, Map<String, Object?>? x, {required bool phone}) {
        _live[id] = x == null || x['how'] == 'filled from INT' || x['stream'] == null ? -1 : at(x['stream'], x['channel']);
        // 0.51.0 (P17): the row keeps the operator's Sound switch of the version it takes
        if (SoundSwitch.of(x?['sound']) case final s?) _sound[id] = s;
        if (phone && x != null) {
          _names[id]!.text = '${x['name'] ?? ''}';
          _infos[id]!.text = '${x['program_info'] ?? ''}';
        }
        // 0.56.6: a headphone row takes the record's words of its place too (by position, as the phone rows): the
        // record names its places INT, EL, AD, KIDS whatever the proposal calls them (a German hall: DE), and after a
        // Speaker change each place has another version than the proposal's; the words stay the operator's when they
        // differ from the proposal's for that row
        if (!phone && x != null && '${x['name'] ?? ''}'.isNotEmpty) {
          _names[id]!.text = '${x['name']}';
          _infos[id]!.text = '${x['program_info'] ?? ''}';
          final b = p.broadcasts.where((y) => y.slot == id).firstOrNull;
          final same = b?.name != null && b!.name!.name == _names[id]!.text && b.name!.programInfo == _infos[id]!.text;
          same ? _typed.remove(id) : _typed.add(id);
        }
      }

      // 0.54.1 (P25): a version not sent with a kept place goes back among the phone rows at its place; one that left
      // Auracast too takes a row without a version of its own
      for (final x in rec.notSent.where((x) => x['phone'] is num).toList()..sort((a, b) => (a['phone']! as num).compareTo(b['phone']! as num))) {
        phoneRec.insert(((x['phone']! as num).toInt() - 1).clamp(0, phoneRec.length), x);
      }
      for (final (i, b) in p.broadcasts.indexed) {
        take(b.slot, i < aurRec.length ? aurRec[i] : null, phone: false);
      }
      for (var i = 0; i < phoneRows; i++) {
        final x = i < phoneRec.length ? phoneRec[i] : null;
        take('P${i + 1}', x, phone: true);
        if (x?['sent'] == false) _off['P${i + 1}'] = (x!['phone']! as num).toInt() + 4;
      }
      for (final x in rec.notSent.where((x) => x['phone'] is! num)) {
        final id = _rows.where((r) => (_live[r] ?? -1) < 0 && !_off.containsKey(r)).firstOrNull;
        if (id == null) break;
        take(id, x, phone: true);
        _aur[id] = false;
        _off[id] = null;
      }
      // 0.56.2 (F02): an Auracast place after the first without a version of its own: off, not counted (the first, the
      // Original's place, stays: Inclusia needs one broadcast)
      for (final b in p.broadcasts.skip(1)) {
        if ((_live[b.slot] ?? -1) < 0 && !_off.containsKey(b.slot)) {
          _aur[b.slot] = false;
          _unused.add(b.slot);
        }
      }
    } else {
      for (final b in p.broadcasts) {
        final kept = liveRec ? rec.broadcasts.where((x) => x['slot'] == b.slot).firstOrNull : null;
        if (kept != null) {
          _live[b.slot] = kept['how'] == 'filled from INT' || kept['stream'] == null ? -1 : at(kept['stream'], kept['channel']);
        } else {
          _live[b.slot] = b.stream == null || b.status == 'conflict' ? -1 : at(b.stream, b.channel);
        }
      }
      if (mono8) {
        // the proposal's phone-only versions on the phone rows
        for (var i = 0; i < phoneRows; i++) {
          final b = i < p.phones.length ? p.phones[i] : null;
          final id = 'P${i + 1}';
          _live[id] = b == null || b.stream == null || b.status == 'conflict' ? -1 : at(b.stream, b.channel);
          if (b?.name != null) {
            _names[id]!.text = b!.name!.name;
            _infos[id]!.text = b.name!.programInfo;
          }
        }
        // 0.56.5 (step A's leftover, our card of 2026-11-18): a film opened before it is confirmed: an Auracast place
        // after the first that the film has no version for (missing; not a conflict, which waits for the operator's
        // choice) is off and not counted from the start, as F02 reads a confirmed one
        if (!liveRec) {
          for (final b in p.broadcasts.skip(1)) {
            if ((_live[b.slot] ?? -1) < 0 && b.stream == null && b.status != 'conflict') {
              _aur[b.slot] = false;
              _unused.add(b.slot);
            }
          }
        }
      }
    }
    // a broadcast that carries the original again gets that name and program info (no own version)
    final rules = _read?.rules;
    if (rules != null && audio.isNotEmpty) {
      for (final b in p.broadcasts.skip(1)) {
        if (_live[b.slot] == -1 && _names[b.slot]!.text.trim().isEmpty) _proposeName(p, b, -1, rules);
      }
    }
    // 0.48.0 (P14, item 15): a film not confirmed yet follows the festival plan (its headphones); a confirmed one keeps
    // its own choice (the dialog marks it as changed from the plan)
    if ((rec == null || !rec.confirmed) && mono8 && audio.isNotEmpty) {
      final want = _planHeadphones(audio);
      if (want != null) {
        for (final id in _rows) {
          _aur[id] = want.contains(id);
        }
      }
    }
    // rules 1.4: the rows not typed take the names of their plan (a record not confirmed yet)
    if (rules != null && rules.naming.isNotEmpty && audio.isNotEmpty && (rec == null || !rec.confirmed)) _namesFromPlan(p, rules);
    final first = p.broadcasts.isEmpty ? -1 : _live[p.broadcasts.first.slot]!;
    // P11u (our finding on 0.28.0): two or more versions play live unless the operator picked
    // one track here; a film with a single version keeps playing one track
    final own = {for (final id in _rows) if ((_live[id] ?? -1) >= 0) _live[id]};
    final kept = rec?.play != null && (rec!.playChosen || rec.play == SoundWay.live);
    _play = kept ? rec.play! : (first >= 0 && own.length >= 2 ? SoundWay.live : SoundWay.track);
    _playChosen = rec?.playChosen ?? false;
    _playAuto = rec?.liveAuto ?? false;
    _downmix
      ..clear()
      ..addAll(rec?.downmixByTrack ?? const {});
    _gains = rec?.gains ?? true;
    _measured = rec?.measured ?? const {};
    _filmLufs = rec?.filmLufs;
  }

  /// The live plan of the versions chosen now (null for a master or without the rules).
  TrackPlan? _livePlan(FilmTracksProposal p, TrackRules? rules, {bool measured = true}) {
    final res = p.recognition;
    if (res == null || rules == null || p.isMaster || p.broadcasts.isEmpty) return null;
    final show = AppScope.of(context).playback.state.show;
    return livePlan(res, rules,
        venue: showVenueOf(show),
        festival: festivalLanguageOf(show),
        channels: p.channels,
        hall: _hall ?? p.hallLanguage,
        layout: _planLayout,
        choice: _placed(res),
        measured: measured ? _measured : const {},
        gains: _gains,
        downmix: _downmix);
  }

  /// The rows as the operator left them: each row's track (null: the original again on an Auracast row,
  /// nothing on a phone row) and its Auracast tick. 0.54.1 (P25): a version not sent ([_off]) is left out.
  List<LiveChoice> _choices(FilmRecognition res) => [
        for (final id in _rows)
          if (!_off.containsKey(id)) (track: (_live[id] ?? -1) >= 0 ? res.audio[_live[id]!] : null, auracast: _aur[id] ?? true),
      ];

  /// The plan's positions ([livePositions]) with the phone-only places kept empty for the versions not sent ([_gaps]):
  /// the other phone-only versions keep their places. Throws [ArgumentError] as [livePositions] does, also when the kept
  /// places leave too little room.
  List<RecognisedTrack?> _placed(FilmRecognition res) {
    final base = livePositions(_choices(res), layout: _planLayout);
    final gaps = _gaps;
    if (gaps.isEmpty) return base;
    final places = layoutPlaces(_planLayout);
    final out = base.sublist(0, places.auracast);
    final phones = base.sublist(places.auracast);
    var i = 0;
    for (var n = places.auracast + 1; i < phones.length || gaps.any((g) => g >= n); n++) {
      // 0.56.2 (F04): a place before a kept one with no version left for it (its version went to the headphones) stays
      // empty (0.56.1 read past the list: "Not possible: Invalid value")
      out.add(gaps.contains(n) || i >= phones.length ? null : phones[i++]);
    }
    if (out.length - places.auracast > places.phones) {
      throw ArgumentError('${out.length - places.auracast} phone-only places: at most ${places.phones}');
    }
    return out;
  }

  /// Each row's place in the plan: its position (1..8) and USB channel, or null (a phone row without a
  /// version): the Auracast rows in their order on 1..4, then the phone rows with a version on 5..
  Map<String, int> _positions() {
    final out = <String, int>{};
    final gaps = _gaps;
    var a = 0, ph = 4;
    for (final id in _rows) {
      // 0.54.1 (P25): a version not sent has no place (its kept place stays empty)
      if (_off.containsKey(id)) continue;
      if (_aur[id] ?? true) {
        out[id] = ++a;
      } else if ((_live[id] ?? -1) >= 0) {
        do {
          ++ph;
        } while (gaps.contains(ph));
        out[id] = ph;
      }
    }
    return out;
  }

  /// 0.56.6 (our report of 2026-11-19: "speaker buttons ... not opening"): the film plays its own tracks live,
  /// so the speaker is a version's (position 1, the hall), not a language's.
  bool _speakerPerVersion(FilmTracksProposal p) => !p.isMaster && _play == SoundWay.live;

  /// 0.56.6: the row the hall's speaker plays: the row on position 1 (the first on the headphones: hall16's hall pair
  /// USB 1+2, which broadcast 1 shares; INT on mono8 / mono16), when it has a version of its own; null otherwise. The
  /// line out writes that place (hallLineOutFor / hallVersionOf), whatever the hall language.
  String? get _speakerRow {
    final first = _positions().entries.where((e) => e.value == 1).firstOrNull?.key;
    return first != null && (_live[first] ?? -1) >= 0 ? first : null;
  }

  /// 0.56.6 (our choice "Real fix tonight"): Speaker on row [id] puts its version on position 1 (the hall), as the
  /// Technician's first-row track does (0.55.0); the version that was there takes row [id]'s place (a swap: nothing
  /// lost), back on the phones when that row was not sent, and on the headphones too when a headphone slot is free.
  /// The names are planned again; the hall language (the film's names and subtitles) stays as it is.
  void _speakerTo(FilmTracksProposal p, TrackRules rules, String id) => setState(() {
        final first = _positions().entries.where((e) => e.value == 1).firstOrNull?.key;
        final nv = _live[id] ?? -1;
        if (first == null || first == id || nv < 0) return;
        final ov = _live[first] ?? -1;
        final audio = p.recognition?.audio ?? const <RecognisedTrack>[];
        _live[first] = nv;
        _live[id] = ov;
        // a name is its version's: the names (and whether the operator chose them) move with the versions, then the rows
        // whose names are the plan's are planned again (the Original's own name on the first row would be two rows' name)
        final nf = _names[first]!.text, inf = _infos[first]!.text, tf = _typed.contains(first);
        final ni = _names[id]!.text, ii = _infos[id]!.text, ti = _typed.contains(id);
        _names[first]!.text = ni;
        _infos[first]!.text = ii;
        _names[id]!.text = nf;
        _infos[id]!.text = inf;
        ti ? _typed.add(first) : _typed.remove(first);
        tf ? _typed.add(id) : _typed.remove(id);
        // ... and so does its Sound choice (our stereo Original stays stereo where it goes)
        final sf = _sound.remove(first), si = _sound.remove(id);
        if (si != null) _sound[first] = si;
        if (sf != null) _sound[id] = sf;
        for (final r in [first, id]) {
          _touched.add(r);
          final b = p.broadcasts.where((x) => x.slot == r).firstOrNull;
          if (b != null) _streams[b.slot] = (_live[r] ?? -1) >= 0 ? audio[_live[r]!].stream : null;
        }
        if (ov >= 0) {
          _unused.remove(id);
          _off.remove(id);
          if (!(_aur[id] ?? true) && _onHeadphones.length < _slots) _aur[id] = true;
        }
        _swapped = null;
        _proposeRowName(p, first, nv, rules);
        _proposeRowName(p, id, ov, rules);
      });

  /// 0.55.0: the first row's name when its track is not the Original (another version plays in the hall's pair); null
  /// otherwise.
  String? _hallOther(FilmTracksProposal p) {
    final audio = p.recognition?.audio ?? const <RecognisedTrack>[];
    final first = _positions().entries.where((e) => e.value == 1).firstOrNull?.key;
    final i = first == null ? -1 : (_live[first] ?? -1);
    if (i < 0 || i >= audio.length || audio[i].role == 'original') return null;
    final n = _names[first]!.text.trim();
    return n.isEmpty ? null : n;
  }

  /// 0.54.1 (P25): row [id]'s version can come off the phones: it has a version of its own, and it is not the last
  /// version on the headphones (Inclusia needs one broadcast).
  bool _canPhonesOff(String id) =>
      !_saving && !_reading && hasPhonePlaces(_planLayout) && (_live[id] ?? -1) >= 0 && !_off.containsKey(id) && !((_aur[id] ?? true) && _onHeadphones.length <= 1);

  /// 0.54.1 (P25): row [id]'s version on or off the phones. Off: a phone-only version keeps its place empty; an Auracast
  /// version leaves the headphones too (Inclusia sends every broadcast to the phones as well), with no place. On again: a
  /// phone-only version (in its kept place when the rows did not move meanwhile).
  void _setPhones(FilmTracksProposal p, TrackRules rules, String id, bool on) => setState(() {
        if (on) {
          _off.remove(id);
        } else {
          final aur = _aur[id] ?? true;
          _off[id] = aur ? null : _positions()[id];
          _aur[id] = false;
        }
        _touched.add(id);
        _swapped = null;
        if (rules.naming.isNotEmpty) _namesFromPlan(p, rules);
      });

  /// The name and program info proposed for broadcast [b] carrying the film's track [v] (-1 = the
  /// original again): the rules' name for its role, the track's own title as program info (P11o); a
  /// track already on an earlier broadcast keeps its words under this broadcast's own name (the original
  /// again: "the (language) version", tracks.py's repeat).
  void _proposeName(FilmTracksProposal p, BroadcastProposal b, int v, TrackRules rules) => _proposeRowName(p, b.slot, v, rules);

  /// [_proposeName] for live row [id] (a broadcast's slot, or P1..P4: a phone row, whose name is the
  /// rules' name for its version, or empty without one).
  void _proposeRowName(FilmTracksProposal p, String id, int v, TrackRules rules) {
    if (rules.naming.isNotEmpty) {
      _namesFromPlan(p, rules);
      return;
    }
    final audio = p.recognition!.audio;
    final hall = _hall ?? p.hallLanguage;
    final intB = p.broadcasts.first;
    final phoneRow = id.startsWith('P') && !p.broadcasts.any((x) => x.slot == id);
    if (phoneRow) {
      final t = v >= 0 ? audio[v] : null;
      final n = t == null
          ? null
          : programInfoFor(broadcastFor(t.role != 'unknown' ? t.role : 'original', t.language, rules), t.title, rules, hall: hall);
      _names[id]!.text = n?.name ?? '';
      _infos[id]!.text = n?.programInfo ?? '';
      return;
    }
    final b = p.broadcasts.firstWhere((x) => x.slot == id);
    BroadcastName? n;
    if (v < 0) {
      final intInfo = _infos[intB.slot]!.text.trim();
      n = programInfoFor(BroadcastName(name: 'Cinema ${slotNameWord(b.slot)}', programInfo: '$intInfo (no own version)', el: intB.name?.el ?? ''), null, rules,
          hall: hall, filled: true, intName: BroadcastName(name: intB.slot, programInfo: intInfo, el: intB.name?.el ?? ''));
    } else {
      final t = audio[v];
      final earlier = p.broadcasts.takeWhile((x) => x.slot != b.slot).any((x) => _live[x.slot] == v);
      if (earlier && t.role != 'original') {
        // the same version twice: its words, under this broadcast's own name (names stay unique)
        n = programInfoFor(broadcastFor(t.role != 'unknown' ? t.role : (slotRole[b.slot] ?? 'original'), t.language, rules), t.title, rules,
                hall: hall)
            ?.copyWith(name: 'Cinema ${slotNameWord(b.slot)}');
      } else if (earlier) {
        n = programInfoFor(
            BroadcastName(
                name: 'Cinema ${slotNameWord(b.slot)}', programInfo: '${rules.nameEn(t.language)} version', el: 'Πρωτότυπη εκδοχή (${rules.nameEl(t.language)})'),
            null,
            rules,
            hall: hall);
      } else {
        n = programInfoFor(broadcastFor(t.role != 'unknown' ? t.role : (slotRole[b.slot] ?? 'original'), t.language, rules), t.title, rules,
            hall: hall);
      }
    }
    if (n == null) return;
    _names[b.slot]!.text = n.name;
    _infos[b.slot]!.text = n.programInfo;
  }

  /// Measures the loudness of the versions chosen now (ffmpeg, one pass over the film).
  Future<void> _measure(FilmTracksProposal p, TrackRules rules) async {
    final scope = AppScope.of(context);
    final ed = scope.editor;
    final tk = scope.strings.tk;
    final plan = _livePlan(p, rules, measured: false);
    if (ed == null || plan == null || plan.versions.every((v) => v.use == null)) return;
    setState(() {
      _measuring = true;
      _measureNote = null;
    });
    try {
      final log = await ed.measureLoudness(plan, rules);
      if (!mounted) return;
      setState(() {
        _measuring = false;
        if (log == null) {
          _measureNote = tk.noFfmpeg;
          return;
        }
        applyLoudnessLog(plan, rules, log);
        _measured = {..._measured, ...measuredByTrack(plan)};
        _filmLufs = plan.loudness.filmLufs ?? _filmLufs;
        // (0.54.2: media's warnings start with the position's id: the Original on screen, never INT)
        _measureNote = [tk.measuredLine(_filmLufs), for (final w in plan.warnings) w.startsWith('INT') ? '${tk.slot('INT')}${w.substring(3)}' : w].join(' ');
      });
      announce(context, _measureNote!);
    } on FilmReadException catch (e) {
      if (!mounted) return;
      setState(() {
        _measuring = false;
        _measureNote = tk.measureFailed(e.message);
      });
    }
  }

  /// The item's bottom track as one of [p]'s options (`none`; null = mpv's own choice).
  static String? _currentSub(ShowItem item, FilmTracksProposal p, Show show) {
    final b = item.subBottom;
    final e = b.embedded;
    if (e != null) return p.subtitles.where((o) => o.source == 'embedded' && o.stream == e.index).firstOrNull?.id;
    final f = item.subFile(SubRole.bottom);
    if (f != null) {
      final abs = show.resolve(f).toLowerCase();
      return p.subtitles.where((o) => o.path != null && o.path!.toLowerCase() == abs).firstOrNull?.id;
    }
    return b.explicitNone ? 'none' : null;
  }

  /// 0.56.4 (F21): the hall language chosen in this dialog for a confirmed film (its own; null: its record's).
  String? _hallChosen;

  /// 0.56.5 (F04): each row's place on the screen (the Operator's row, the Technician's patch row): a name shared by two
  /// rows scrolls the dialog to them.
  final _rowKeys = <String, GlobalKey>{};
  GlobalKey _rowKey(String id) => _rowKeys.putIfAbsent(id, GlobalKey.new);

  /// 0.56.4 (F21): [item]'s own hall language when its record is confirmed and says one; null = the show's.
  static String? _ownHall(ShowItem item) {
    final rec = FilmTracksRecord.of(item);
    return rec != null && rec.confirmed ? rec.hallLanguage : null;
  }

  Future<void> _setHall(String lang) async {
    final scope = AppScope.of(context);
    final ed = scope.editor;
    if (ed == null || lang == _hall) return;
    // 0.56.4 (F21): a confirmed film's hall language is its own: changed here and written at Confirm; the show's (the
    // default of the films never confirmed) stays as it is
    final item = _item;
    if (item != null && _ownHall(item) != null) {
      _hallChosen = lang;
      await _load(ask: true);
      return;
    }
    try {
      final r = await ed.apply(EditSettings({'hall_language': lang == defaultHallLanguage ? deleteKey : lang}));
      scope.source.rememberEdit(r, scope.strings.tk.hallLanguage);
    } on EngineRefused catch (e) {
      setState(() => _problems = [scope.strings.msg(e.msg)]);
      return;
    }
    if (!mounted) return;
    setState(() => _hall = lang);
    await _load(ask: true);
  }

  /// [applyNow] (0.57.0, C): once saved, the film on the projector is loaded again at its place with it.
  Future<void> _confirm({bool applyNow = false}) async {
    final scope = AppScope.of(context);
    final s = scope.strings, tk = s.tk;
    final ed = scope.editor;
    final item = _item;
    final p = _read?.proposal;
    if (ed == null || item == null || p == null || _planning) return;
    // 0.51.1 (P17b, control-api.md: "a client reads it again before it plans a film"): the plan by the hub's room as it is now
    _planning = true;
    try {
      await scope.kit.refreshInfo();
    } finally {
      _planning = false;
    }
    if (!mounted) return;
    final filmOn = _filmOn;
    final show = scope.playback.state.show;
    final sub = _sub == null || _sub == 'none' ? null : p.subtitles.where((o) => o.id == _sub).firstOrNull;
    final audio = p.recognition?.audio ?? const <RecognisedTrack>[];
    // 0.54.1 (P25): a headphone version switched off with the phones full: one too many until another goes on
    final phoneMax = layoutPlaces(_planLayout).phones;
    final phoneCount = _phonePlaces;
    if (!p.isMaster && _play == SoundWay.live && phoneMax > 0 && phoneCount > phoneMax) {
      setState(() => _problems = [s.us.phonesOver(phoneCount, phoneMax)]);
      return;
    }
    final TrackPlan? live;
    try {
      live = !p.isMaster && _play == SoundWay.live ? _livePlan(p, _read?.rules) : null;
    } on ArgumentError catch (e) {
      setState(() => _problems = [tk.tooManyAuracast('${e.message}')]);
      return;
    }
    if (live != null && live.live == null) {
      setState(() => _problems = [tk.liveNeedsInt]);
      return;
    }
    // 0.51.0 (P17, ADR-0036): the rows' Sound switches decide the film's stereo pairs (and the places they move the
    // versions to) before it starts; the layouts without places of their own (pairs, mono4) stay as they were
    final rules = _read?.rules;
    final sound = live == null || rules == null ? null : _soundPlanOf(live, (id) => _rowName(tk, p.recognition?.audio ?? const [], id));
    if (live != null && rules != null && sound != null) applySoundPlan(live, rules, sound);
    // a row whose texts are the plan's (or the proposal's) keeps how they were made (rules 1.4: the code
    // the show's venue goes in front of); a typed one is the operator's own
    BroadcastName rowName(String id, BroadcastName? planned, {String el = ''}) {
      final n = _names[id]!.text.trim(), i = _infos[id]!.text.trim();
      if (planned != null && planned.name == n && planned.programInfo == i) return planned;
      return BroadcastName(name: n, programInfo: i, el: el);
    }

    final names = <String, BroadcastName>{
      for (final (i, b) in [...p.broadcasts, if (p.isMaster) ...p.phones].indexed)
        b.slot: rowName(b.slot, live != null ? live.at(i + 1)?.broadcast : b.name, el: b.name?.el ?? ''),
    };
    if (live != null && (hasPhonePlaces(_planLayout) || live.versions.any((v) => !v.auracast))) {
      // P11q: the plan's slots by position (INT..KIDS, V5..V8): each row's words go to its position
      names.clear();
      final pos = _positions();
      for (final v in live.versions) {
        final id = pos.entries.where((e) => e.value == v.n).firstOrNull?.key;
        if (id != null) {
          names[v.slot] = rowName(id, v.broadcast);
        } else if (v.filled && (v.broadcast?.named14 ?? false)) {
          // rules 1.4: named after the original it carries (Cinema EN 2, "(no own version)")
          names[v.slot] = v.broadcast!;
        } else if (v.filled) {
          // an Auracast broadcast without a row carries the original: its words say so, under a name no
          // row has (the row of that name may sit on another position now)
          final intInfo = _infos[p.broadcasts.first.slot]!.text.trim();
          final taken = {for (final id in pos.keys) _names[id]!.text.trim()};
          final name = ['Cinema ${slotNameWord(v.slot)}', 'Cinema ORIG', 'Cinema ORIG${v.n}'].firstWhere((x) => !taken.contains(x), orElse: () => 'Cinema ORIG${v.n}');
          names[v.slot] = BroadcastName(name: name, programInfo: utf8Prefix('$intInfo (no own version)', programInfoMaxBytes));
        }
      }
    }
    // Inclusia needs a name of its own for each broadcast and phone-only stream (the names of a film that
    // plays one track on every broadcast go nowhere)
    // 0.56.5 (F04, our card of 2026-11-18): a place without a version of its own (the Original's copy, switched off
    // between films) is never counted: its name is the plan's, and no operator chose it
    final used = live != null
        ? [for (final v in live.versions) if (!v.filled) names[v.slot]?.name ?? '']
        : (p.isMaster ? [for (final n in names.values) n.name] : const <String>[]);
    final dup = {for (final n in used) if (n.isNotEmpty && used.where((x) => x == n).length > 1) n};
    if (dup.isNotEmpty) {
      // 0.56.5 (F04): the message names the rows that share the name, and the dialog scrolls to the first
      final pos = _positions();
      final audio = p.recognition?.audio ?? const <RecognisedTrack>[];
      final rows = live == null
          ? const <String>[]
          : [
              for (final v in live.versions)
                if (!v.filled && dup.contains(names[v.slot]?.name))
                  ?pos.entries.where((e) => e.value == v.n).firstOrNull?.key,
            ];
      setState(() => _problems = [
            rows.length < 2 ? tk.sameNames(dup.toList()) : tk.sameNamesRows(dup.first, [for (final id in rows) _rowName(tk, audio, id)]),
          ]);
      if (rows.isNotEmpty) {
        final ctx = _rowKeys[rows.first]?.currentContext;
        if (ctx != null && ctx.mounted) unawaited(Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 200), alignment: 0.3));
      }
      return;
    }
    final choice = FilmTracksChoice(
      proposal: p,
      confirmed: true,
      // 0.56.4 (F21): the hall language as the dialog has it (a confirmed film's own, else the show's)
      hall: _hall,
      aid: _aid,
      names: names,
      streams: {
        for (final b in p.broadcasts)
          if (!p.isMaster && _touched.contains(b.slot)) b.slot: _streams[b.slot],
      },
      subtitle: sub,
      subtitleChosen: _sub != null,
      subtitleHow: sub?.id == p.proposedSubtitle?.id ? 'proposal' : 'operator',
      play: p.isMaster ? null : _play,
      playBy: p.isMaster || !_playChosen ? null : 'operator',
      livePlan: live,
      gains: _gains,
      measured: _measured,
      filmLufs: _filmLufs,
      // the switch of every row the operator changed or the record had, by its version's slot in the plan
      sound: live == null || sound == null
          ? const {}
          : {
              for (final e in _soundSlots(live).entries)
                if (_sound[e.key] != null) e.value: _sound[e.key]!,
            },
      // 0.54.1 (P25): the versions not sent, kept for the dialog (with the phone-only place kept empty)
      notSent: live == null
          ? const []
          : [
              for (final e in _off.entries)
                if ((_live[e.key] ?? -1) >= 0)
                  {
                    'slot': e.value == null ? 'OFF' : positionNames[e.value! - 1],
                    'stream': audio[_live[e.key]!].stream,
                    if (audio[_live[e.key]!].channel != null) 'channel': audio[_live[e.key]!].channel,
                    'language': audio[_live[e.key]!].language,
                    'role': audio[_live[e.key]!].role,
                    'status': 'operator',
                    'auracast': false,
                    if (e.value != null) 'phone': e.value! - 4,
                    'name': _names[e.key]!.text.trim(),
                    'program_info': _infos[e.key]!.text.trim(),
                  },
            ],
    );
    final size = fileSize(show.resolve(item.film));
    // 0.36.0 (P12c): the captions' choices once they differ from the defaults (or were written before)
    final ccChanged = CaptionsRecord.of(item) != null || !listEquals(_cc, _ccDefaults);
    // 0.56.5 (F05, our card of 2026-11-18): a Confirm counts as the film's check read (its notes: the playlist's
    // "film: N to check" becomes a quiet tick until the film or its notes change; points to fix never clear so)
    final checkedOk = p.recognition == null || rules == null ? null : filmCheckOkFor(show, p.recognition!, rules);
    Map<String, Object?> withCaptions(Map<String, Object?> m) => {
          ...(ccChanged ? {...m, captionsKey: CaptionsRecord(choices: _cc).toJson()} : m),
          filmCheckOkKey: ?checkedOk,
        };
    final changes = withCaptions(filmTracksChanges(ShowFile.encodeItem(item), choice, baseDir: show.baseDir, size: size));
    // A split film's parts share the film: the same choice for every part.
    final parts = item.split == null
        ? [item]
        : [for (final it in show.items) if (it.split?.group == item.split!.group) it];
    final ShowEdit edit = parts.length == 1
        ? EditItem(item.id, changes)
        : EditItems({for (final it in parts) it.id: withCaptions(filmTracksChanges(ShowFile.encodeItem(it), choice, baseDir: show.baseDir, size: size))});
    setState(() => _saving = true);
    try {
      final r = await ed.apply(edit);
      scope.source.rememberEdit(r, tk.button);
      if (!mounted) return;
      // 0.56.2 (F03): confirmed while this film is loaded: what applies now and what waits for the next film
      final msg = filmOn ? tk.confirmedLoaded(item.displayTitle, hallNow: _hallNow) : tk.confirmed(item.displayTitle);
      scope.playback.message = msg;
      announce(context, msg);
      Navigator.of(context).pop();
      // 0.57.0 (C): Apply now: the film again at its place with what was just saved
      if (applyNow && filmOn) await _runApplyNow(scope, item.displayTitle);
    } on EngineRefused catch (e) {
      setState(() {
        _saving = false;
        _problems = [s.msg(e.msg)];
      });
    } on ShowFileException catch (e) {
      setState(() {
        _saving = false;
        _problems = [for (final x in e.problems) s.showProblem(x)];
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings, tk = s.tk;
    final k = Skin.of(context);
    final item = _item;
    final r = _read;
    final p = r?.proposal;
    final film = item == null ? '' : fileName(item.film);
    return EditorFrame(
      title: tk.title(item?.displayTitle ?? film),
      subtitle: p == null ? null : film,
      width: 1040,
      saveLabel: tk.confirm,
      canSave: p != null && !_reading,
      saving: _saving,
      problems: _problems,
      onCancel: () => Navigator.of(context).pop(),
      onSave: _confirm,
      children: [
        _topRow(context, tk, p, r),
        if (_reading)
          Text(tk.reading, key: const Key('tracks-reading'), style: k.text(k.t.body, k.c.textSecondary))
        else if (r != null && p == null)
          Row(children: [
            Expanded(
              child: Text(r.notRead ? tk.notRead : tk.cannotRead(r.error ?? '?'),
                  key: const Key('tracks-not-read'), style: k.text(k.t.body, r.notRead ? k.c.textSecondary : k.c.danger)),
            ),
            if (r.notRead) SkinButton(focusable: true, key: const Key('tracks-read-now'), label: tk.readNow, onPressed: () => _load(ask: true)),
          ]),
        if (p != null) ...[
          // 0.56.2 (F03): this film is loaded: what applies now and what waits for the next film
          if (_filmOn)
            Row(children: [
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Text(tk.whenApplies(hallNow: _hallNow), key: const Key('tracks-when-applies'), style: k.text(k.t.body, k.c.warning)),
                ),
              ),
              SizedBox(width: k.s.m),
              // 0.57.0 (C): or now, after a question: the film again at its place with it (the name fields count as they
              // are typed)
              ListenableBuilder(
                listenable: Listenable.merge([..._names.values, ..._infos.values]),
                builder: (context, _) {
                  final useful = _applyNowUseful;
                  return SkinButton(
                    key: const Key('tracks-apply-now'),
                    focusable: true,
                    label: tk.applyNow,
                    tooltip: useful ? tk.applyNowTip : tk.applyNowNothing,
                    kind: ButtonKind.destructive,
                    onPressed: useful && !_saving && !_reading ? () => unawaited(_applyNow()) : null,
                  );
                },
              ),
            ]),
          _versions(context, tk, p, r!.rules),
          _subtitles(context, tk, p, r.rules),
          // 0.36.0 (P12c, ADR-0026): the text subtitles that go to the phones
          if (item != null && _cc.isNotEmpty) CaptionsSection(item: item, choices: _cc, rules: r.rules, onChanged: (l) => setState(() => _cc = l)),
        ],
      ],
    );
  }

  static List<String> _metaNotes(AppStrings s, ShowItem? item) {
    final rec = item == null ? null : FilmMetaRecord.of(item.extra);
    if (rec == null) return const [];
    return [
      for (final n in rec.tags.audioNotes) s.audioNote(n.kind, n.stream + 1, n.profile),
      for (final e in rec.dialnorm.entries) s.dialnormHint(e.key + 1, e.value),
    ];
  }

  /// P11q: the show's USB layout (the 8-channel card only), saved in the show file; the film is read
  /// again for it.
  Future<void> _setLayout(String layout) async {
    final scope = AppScope.of(context);
    final ed = scope.editor;
    if (ed == null || layout == _layout) return;
    try {
      final r = await ed.apply(EditSettings({usbLayoutKey: layout == 'mono8' ? 'mono8' : deleteKey}));
      scope.source.rememberEdit(r, scope.strings.tk.usbLayout);
    } on EngineRefused catch (e) {
      setState(() => _problems = [scope.strings.msg(e.msg)]);
      return;
    }
    if (!mounted) return;
    setState(() => _layout = layout);
    await _load(ask: true);
  }

  Widget _topRow(BuildContext context, TracksText tk, FilmTracksProposal? p, FilmTracksRead? r) {
    final k = Skin.of(context);
    final hall = _hall ?? defaultHallLanguage;
    final langs = [...hallLanguages, if (!hallLanguages.contains(hall)) hall];
    final card8 = AppScope.of(context).playback.state.show.audio.channels == 8;
    return Row(children: [
      SizedBox(
        width: 260,
        child: Tooltip(
          message: tk.hallTip,
          excludeFromSemantics: true,
          child: DropdownButtonFormField<String>(
            key: ValueKey('tracks-hall-$hall'),
            initialValue: hall,
            isExpanded: true,
            icon: const DropArrow(),
            decoration: InputDecoration(isDense: true, labelText: tk.hallLanguage),
            items: [for (final l in langs) DropdownMenuItem(value: l, child: Text(tk.language(l, r?.rules)))],
            onChanged: _reading || _saving ? null : (v) => v == null ? null : unawaited(_setHall(v)),
          ),
        ),
      ),
      if (card8) ...[
        SizedBox(width: k.s.m),
        SizedBox(
          width: 380,
          child: Tooltip(
            message: tk.usbLayoutTip,
            excludeFromSemantics: true,
            child: DropdownButtonFormField<String>(
              key: ValueKey('tracks-layout-$_layout'),
              initialValue: _layout == 'mono8' ? 'mono8' : 'pairs',
              isExpanded: true,
              icon: const DropArrow(),
              decoration: InputDecoration(isDense: true, labelText: tk.usbLayout),
              items: [for (final l in const ['pairs', 'mono8']) DropdownMenuItem(value: l, child: Text(tk.layoutName(l), overflow: TextOverflow.ellipsis))],
              onChanged: _reading || _saving ? null : (v) => v == null ? null : unawaited(_setLayout(v)),
            ),
          ),
        ),
      ],
      SizedBox(width: k.s.xl),
      Expanded(
        // 0.56.4 (F21): after how it was read, whose hall language this is (the film's own once confirmed; the show's for
        // the films not yet), in the same two lines (the dialog keeps its height)
        child: Text(
            [
              if (p != null) tk.readBy(p.readBy),
              if (_item case final it?)
                _ownHall(it) != null ? tk.hallOwn(tk.language(hallLanguageOf(AppScope.of(context).playback.state.show), r?.rules)) : tk.hallShow,
            ].join(' · '),
            key: const Key('tracks-hall-whose'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: k.text(k.t.label, k.c.textSecondary)),
      ),
      SizedBox(width: k.s.m),
      SkinButton(
        focusable: true,
        key: const Key('tracks-check-film'),
        label: tk.checkFilm,
        icon: Icons.fact_check_outlined,
        tooltip: tk.checkFilmTip,
        semanticLabel: '${tk.checkFilm}. ${tk.checkFilmTip}',
        onPressed: p?.recognition == null ? null : () => showFilmCheck(context, p!.recognition!, r!.rules!),
      ),
    ]);
  }

  Tone _tone(String status) => switch (status) {
        'ok' || 'operator' => Tone.success,
        'fallback' || 'proposal' => Tone.warning,
        'conflict' || 'missing' => Tone.danger,
        _ => Tone.neutral,
      };

  Widget _versions(BuildContext context, TracksText tk, FilmTracksProposal p, TrackRules? rules) {
    if (!p.isMaster && _play == SoundWay.live && rules != null && p.recognition != null) {
      // 0.48.0 (P14, item 15): the Operator's rows with switches; the Technician's patch grid over the full table
      if (!AppScope.of(context).workspace.state.userLevel.tech) return _soundRows(context, tk, p, rules);
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [_patchGrid(context, tk, p, rules), _liveVersions(context, tk, p, rules)]);
    }
    final k = Skin.of(context);
    final c = k.c;
    final small = k.text(k.t.bodySmall, c.textSecondary);
    final audio = p.recognition?.audio ?? const <RecognisedTrack>[];
    String trackName(RecognisedTrack t) => tk.trackItem(t.label, tk.role(t.role), t.language);
    Widget head(String t) => Text(t, style: k.text(k.t.label, c.textSecondary));
    final rows = <TableRow>[
      TableRow(children: [head(tk.colBroadcast), head(tk.colVersion), head(tk.colTrack), head(tk.colName), head(tk.colInfo)]),
    ];
    for (final b in [...p.broadcasts, if (p.isMaster) ...p.phones]) {
      final chosen = _streams[b.slot];
      final track = p.isMaster ? null : audio.where((t) => t.stream == chosen).firstOrNull;
      final touched = !p.isMaster && _touched.contains(b.slot);
      final role = touched ? track?.role : b.role;
      final lang = touched ? track?.language : b.language;
      final status = touched ? 'operator' : b.status;
      final why = [...b.reasons, if (p.isMaster) tk.how(b.how), ...b.conflicts];
      rows.add(TableRow(children: [
        Padding(
          padding: EdgeInsets.only(top: k.s.s),
          child: Text('${tk.slot(b.slot)}\n${tk.usb(b.usb)}${b.auracast ? '' : '\n${tk.phonesOnly}'}', style: k.text(k.t.body, c.textPrimary)),
        ),
        Padding(
          padding: EdgeInsets.only(top: k.s.s, right: k.s.m),
          child: Tooltip(
            message: tk.reasonsTip(why),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${tk.role(role)}, ${tk.language(lang, rules)}', key: Key('tracks-version-${b.slot}')),
              SizedBox(height: k.s.xxs),
              StatusChip(tk.status(status), tone: _tone(status), textKey: Key('tracks-status-${b.slot}')),
            ]),
          ),
        ),
        Padding(
          padding: EdgeInsets.only(top: k.s.xs, right: k.s.m),
          child: p.isMaster
              ? Text(b.trackLabel ?? '-', style: small)
              : DropdownButtonFormField<int?>(
                  key: ValueKey('tracks-track-${b.slot}-$chosen'),
                  initialValue: chosen,
                  isExpanded: true,
                  icon: const DropArrow(),
                  decoration: const InputDecoration(isDense: true),
                  items: [
                    DropdownMenuItem<int?>(value: null, child: Text(tk.noTrack)),
                    for (final t in audio) DropdownMenuItem<int?>(value: t.stream, child: Text(trackName(t), overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (v) => setState(() {
                    final before = _streams[b.slot];
                    _streams[b.slot] = v;
                    _touched.add(b.slot);
                    // The played track follows the original's broadcast unless chosen apart.
                    if (b.slot == 'INT' && v != null && (_aid == null || _aid == (before ?? -1) + 1)) _aid = v + 1;
                  }),
                ),
        ),
        Padding(
          padding: EdgeInsets.only(right: k.s.m),
          child: Tooltip(
            message: tk.colNameTip,
            excludeFromSemantics: true,
            child: TextField(
                key: Key('tracks-name-${b.slot}'),
                controller: _names[b.slot],
                onChanged: (_) => _typed.add(b.slot),
                decoration: InputDecoration(isDense: true, hintText: tk.slot(b.slot))),
          ),
        ),
        Tooltip(
          message: b.trackTitle == null ? tk.colInfoTip : '${tk.colInfoTip}\n${tk.trackTitle(b.trackTitle!)}',
          excludeFromSemantics: true,
          child: TextField(
              key: Key('tracks-info-${b.slot}'), controller: _infos[b.slot], onChanged: (_) => _typed.add(b.slot), decoration: const InputDecoration(isDense: true)),
        ),
      ]));
    }
    final cmd = p.prepareCommand(streams: {for (final e in _streams.entries) if (e.value != null) e.key: e.value});
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionLabel(AppScope.of(context).strings.caps(
          p.phones.isNotEmpty && p.isMaster ? tk.versionsHeadingMono(layoutPlaces(p.usbLayout).phones) : tk.versionsHeading)),
      if (!p.isMaster) _waySelector(context, tk, p),
      Text(p.isMaster ? (p.usbLayout == 'mono16' ? tk.masterMono16Note : (hasPhonePlaces(p.usbLayout) ? tk.masterMono8Note : tk.masterNote)) : tk.notMasterNote,
          key: const Key('tracks-kind-note'), style: small),
      if (p.isMaster) Text(tk.autoNamesNote, key: const Key('tracks-auto-names'), style: small),
      if (!p.isMaster && audio.isNotEmpty) ...[
        SizedBox(height: k.s.s),
        SizedBox(
          width: 420,
          child: DropdownButtonFormField<int>(
            key: ValueKey('tracks-aid-$_aid'),
            initialValue: _aid != null && _aid! >= 1 && _aid! <= audio.length ? _aid : null,
            isExpanded: true,
            icon: const DropArrow(),
            decoration: InputDecoration(isDense: true, labelText: tk.plays),
            items: [for (final t in audio) DropdownMenuItem(value: t.stream + 1, child: Text(trackName(t), overflow: TextOverflow.ellipsis))],
            onChanged: (v) => setState(() => _aid = v),
          ),
        ),
      ],
      SizedBox(height: k.s.s),
      Table(
        columnWidths: const {0: FixedColumnWidth(84), 1: FlexColumnWidth(2.2), 2: FlexColumnWidth(2.4), 3: FlexColumnWidth(1.6), 4: FlexColumnWidth(2)},
        defaultVerticalAlignment: TableCellVerticalAlignment.top,
        children: rows,
      ),
      if (p.conflicts.isNotEmpty) ...[
        SizedBox(height: k.s.m),
        Text(tk.conflictsHeading, style: k.text(k.t.label, c.danger)),
        for (final x in p.conflicts) Text('• $x', key: const Key('tracks-conflict'), style: k.text(k.t.bodySmall, c.danger)),
      ],
      if (p.unplaced.isNotEmpty) Padding(padding: EdgeInsets.only(top: k.s.s), child: Text(tk.unplaced(p.unplaced), style: small)),
      if (p.notes.isNotEmpty) ...[
        SizedBox(height: k.s.s),
        for (final n in p.notes) Text('• $n', style: small),
      ],
      if (cmd != null) ...[
        SizedBox(height: k.s.m),
        Text(tk.prepareHeading, style: k.text(k.t.label, c.textSecondary)),
        Row(children: [
          Expanded(child: SelectableText(cmd, key: const Key('tracks-command'), style: k.text(k.t.bodySmall, c.textPrimary).copyWith(fontFamily: 'Consolas'))),
          SkinButton(
            focusable: true,
            key: const Key('tracks-copy-command'),
            label: tk.copyCommand,
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: cmd));
              if (context.mounted) announce(context, tk.commandCopied);
            },
          ),
        ]),
      ],
    ]);
  }

  /// P11u: a live row's downmix: a choice for a 5.1 or 7.1 version (standard, dialogue boost), else
  /// what it is (none for stereo or mono; the standard one for the original under a voice stem).
  Widget _downmixOf(BuildContext context, TracksText tk, String id, RecognisedTrack t, PlanSlot version) {
    final k = Skin.of(context);
    final small = k.text(k.t.bodySmall, k.c.textSecondary);
    final mode = version.downmix;
    if (mode == null || version.bed != null) {
      return Padding(
        padding: EdgeInsets.only(top: k.s.xxs),
        child: Tooltip(
          message: tk.downmixTip,
          child: Text(mode == null ? tk.downmixNone(version.source?.channels) : tk.downmixBed, key: Key('tracks-downmix-$id'), style: small),
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.only(top: k.s.xs),
      child: Tooltip(
        message: tk.downmixTip,
        excludeFromSemantics: true,
        child: DropdownButtonFormField<String>(
          key: ValueKey('tracks-downmix-$id-$mode'),
          initialValue: mode,
          isExpanded: true,
          icon: const DropArrow(),
          decoration: InputDecoration(isDense: true, labelText: tk.downmix),
          // the field shows the short name, the menu what each does
          selectedItemBuilder: (_) => [
            for (final x in [tk.downmixStandardShort, tk.downmixDialogueShort]) Text(x, overflow: TextOverflow.ellipsis),
          ],
          items: [
            DropdownMenuItem(value: 'standard', child: Text(tk.downmixStandard, overflow: TextOverflow.ellipsis)),
            DropdownMenuItem(value: 'dialogue', child: Text(tk.downmixDialogue, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: _saving
              ? null
              : (m) => setState(() {
                    if (m == null || m == mode) return;
                    _downmix[t.key] = m;
                    // the version's loudness was measured with the other downmix: its gain is measured again
                    if (_measured.containsKey(t.key)) {
                      _measured = {..._measured}..remove(t.key);
                      _measureNote = tk.downmixChanged;
                    }
                  }),
        ),
      ),
    );
  }

  /// P11p: live or one track (an unprepared film).
  Widget _waySelector(BuildContext context, TracksText tk, FilmTracksProposal p) {
    final k = Skin.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: k.s.s),
      child: Row(children: [
        Text(tk.wayLabel, style: k.text(k.t.label, k.c.textSecondary)),
        SizedBox(width: k.s.m),
        ToggleRow<SoundWay>(
          key: const Key('tracks-way'),
          segments: [
            ToggleSegment(value: SoundWay.live, label: tk.wayLive, tooltip: tk.wayLiveTip),
            ToggleSegment(value: SoundWay.track, label: tk.wayTrack, tooltip: tk.wayTrackTip),
          ],
          selected: {_play},
          onSelectionChanged: _saving
              ? null
              : (v) => setState(() {
                    _play = v.first;
                    _playChosen = true;
                    _playAuto = false;
                  }),
        ),
      ]),
    );
  }

  /// P11p: the live mapping's four broadcasts: any of the film's versions on any of them (or the
  /// original again), the gain to the film's level, the name and program info; the loudness. P11q, the
  /// mono8 layout: up to eight rows, each with an Auracast tick (at most four; the others go to the
  /// phones only), each row's place (Auracast N or phones only N, its USB channel) shown.
  // ---- 0.48.0 (P14, our item 15): Sound and languages ------------------------------------------------

  /// 0.51.0 (P17, ADR-0036 point 1; spec item 19): the Sound column (Auto / Mono / Stereo; a chip menu of about 130 px
  /// at 1366, toggles from [soundTogglesFrom]) between the kind and Headphones, in the per-channel layouts (mono8,
  /// mono16) where a stereo version can take a pair of USB channels. Shown with any hub: a hub without stereo room
  /// keeps every version mono and the rows say so in its words.
  bool get _soundColumn => hasPhonePlaces(_planLayout);

  /// 0.56.2 (F03): the hall's line out (Speaker, Mono/Stereo) applies during a film. Not in 0.56.2: every change waits for
  /// the next film (0.57.0 reads the hub's live line-out flag here).
  bool get _hallNow => false;

  /// This film is loaded on the projector (playing, paused or armed): its sound is chosen before it starts, never
  /// during it (a split film's parts are one film).
  bool get _filmOn {
    final st = AppScope.of(context).playback.state;
    final on = st.item, me = _item;
    if (!st.locked || on == null || me == null) return false;
    return on.id == me.id || (me.split != null && on.split?.group == me.split!.group);
  }

  /// The hub's stereo room (`info.stereo`); none without a hub (every version mono).
  StereoRoom get _stereoRoom => AppScope.of(context).kit.view.hub?.stereoRoom ?? StereoRoom.none;

  /// Each row's version in [plan]: row id -> its slot (a phone row without a version has none).
  Map<String, String> _soundSlots(TrackPlan plan) => {
        for (final e in _positions().entries)
          if (plan.at(e.value) case final v?) e.key: v.slot,
      };

  /// 0.51.0 (P17, ADR-0036): the film's Sound plan for [plan] ([soundPlanOf]): each version with its row's switch and
  /// words ([label] of the row), with the hub's room.
  SoundPlan? _soundPlanOf(TrackPlan plan, String Function(String id) label) {
    final pos = _positions();
    return soundPlanOf(plan,
        room: _stereoRoom,
        chosen: {for (final e in pos.entries) e.value: ?_sound[e.key]},
        labels: {for (final e in pos.entries) e.value: label(e.key)});
  }

  /// Reserved (spec item 17): the Analog out column (the DAC board's outputs 1-8), shown once Inclusia reports the DAC
  /// board (p4-ctl's future info.features flag). No DAC code before that contract.
  static const _analogColumn = false;

  /// The Auracast slots of this plan (one board).
  static const _slots = 4;

  /// The version a switch moved to the phones to make room (said under the rows).
  String? _swapped;

  /// 0.49.0 (P15, item 15): the row heard in the source viewer now (Listen per version), or null.
  String? _listening;
  SourceController? _listenSource;

  /// Listen per version: [t] of this film in the source viewer on the laptop output (mpv's aid = its place among the
  /// film's audio streams + 1); again on the same row: the viewer's sound off.
  Future<void> _listen(String id, RecognisedTrack t) async {
    final scope = AppScope.of(context);
    final show = scope.playback.state.show;
    final index = show.items.indexWhere((it) => it.id == widget.id);
    if (index < 0) return;
    _listenSource = scope.source;
    if (_listening == id) {
      setState(() => _listening = null);
      await scope.source.stop();
      await scope.source.engine.setSound(false);
      return;
    }
    setState(() => _listening = id);
    await scope.source.listen(index, t.stream + 1);
  }

  /// The row's Listen button (a version of the film itself; a separate sound file cannot be heard here).
  Widget _listenButton(String id, RecognisedTrack? t, String version, TracksText tk) {
    final scope = AppScope.of(context);
    final k = Skin.of(context);
    final own = t != null && (t.input ?? 0) == 0;
    final sound = scope.source.engine.state.soundName != null || scope.source.engine.state.itemId == null;
    final on = _listening == id;
    return SizedBox(
      width: 64,
      child: t == null
          ? const SizedBox.shrink()
          : Tooltip(
              message: !own ? tk.listenNotHere : (!sound ? tk.listenNoSound : (on ? tk.listenStop : tk.listenTip(version))),
              child: IconButton(
                key: Key('sound-listen-$id'),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(width: 32, height: 26),
                iconSize: 18,
                isSelected: on,
                onPressed: own && sound ? () => unawaited(_listen(id, t)) : null,
                icon: Icon(on ? Icons.stop_circle_outlined : Icons.headphones_outlined,
                    semanticLabel: on ? tk.listenStop : '${tk.listen}: $version', color: on ? k.c.accentForeground : null),
              ),
            ),
    );
  }

  static VersionKind _kindOfRole(String role) => versionKindOfRole(role);

  /// Each row's language and role (the festival plan's matching).
  List<(String, String)> _rowLangs(List<RecognisedTrack> audio) => [
        for (final id in _rows)
          if ((_live[id] ?? -1) >= 0) (audio[_live[id]!].language ?? '', audio[_live[id]!].role) else ('', ''),
      ];

  /// The rows the festival plan puts on the headphones, or null when the plan says nothing for this film (or the
  /// layout has no choice: four versions on four broadcasts).
  Set<String>? _planHeadphones(List<RecognisedTrack> audio) {
    final plan = AppScope.of(context).workspace.state.festivalPlan;
    if (plan.headphones.isEmpty || !hasPhonePlaces(_planLayout) || _rows.isEmpty) return null;
    final picks = plan.headphonesFor(_rowLangs(audio), _slots);
    if (picks.isEmpty) return null;
    // the first row (the original, Inclusia's position 1) stays; never more than the slots
    final out = <String>{_rows.first, for (final i in picks) _rows[i]};
    while (out.length > _slots) {
      out.remove(out.lastWhere((id) => id != _rows.first));
    }
    // the versions left for the phones must fit their places: the next rows in order fill the free headphone slots
    final phoneMax = layoutPlaces(_planLayout).phones;
    List<String> left() => [for (final id in _rows) if (!out.contains(id) && (_live[id] ?? -1) >= 0) id];
    while (left().length > phoneMax && out.length < _slots) {
      out.add(left().first);
    }
    return out;
  }

  /// The rows on the headphones now.
  Set<String> get _onHeadphones => {for (final id in _rows) if (_aur[id] ?? true) id};

  /// Use the festival plan: the headphones as the plan says (the first row, the original, stays when Inclusia needs
  /// it on position 1); the speaker's language when the plan names one.
  void _usePlan(FilmTracksProposal p, TrackRules rules) {
    final want = _planHeadphones(p.recognition!.audio);
    final plan = AppScope.of(context).workspace.state.festivalPlan;
    if (want != null) {
      setState(() {
        for (final id in _rows) {
          _aur[id] = want.contains(id);
        }
        _touched.addAll(_rows);
        if (rules.naming.isNotEmpty) _namesFromPlan(p, rules);
      });
    }
    if (plan.speaker.isNotEmpty && plan.speaker != profileLang(_hall ?? p.hallLanguage)) unawaited(_setHall(plan.speaker));
  }

  /// A row's name as the audience hears it ("Greek audio description"; the original again, no version).
  String _rowName(TracksText tk, List<RecognisedTrack> audio, String id) {
    final us = AppScope.of(context).strings.us;
    final v = _live[id] ?? -1;
    if (v < 0 || v >= audio.length) return (_aur[id] ?? true) || _unused.contains(id) ? us.originalAgainRow : us.noVersionRow;
    final t = audio[v];
    // the kinds the version words have no short word for (easy to understand, commentary, spoken subtitles)
    if (const {'easy', 'commentary', 'spoken', 'dub'}.contains(t.role)) {
      final l = us.language(t.language ?? '');
      if (l != null) return t.role == 'dub' ? l : '$l, ${t.role == 'easy' ? us.planRole('easy') : tk.role(t.role)}';
    }
    return us.versionLabel(t.language ?? '', _kindOfRole(t.role), t.label);
  }

  /// The Operator's rows: one per version as the audience hears it, with Headphones, Phones and Speaker switches.
  Widget _soundRows(BuildContext context, TracksText tk, FilmTracksProposal p, TrackRules rules) {
    final scope = AppScope.of(context);
    final us = scope.strings.us;
    final k = Skin.of(context);
    final c = k.c;
    final small = k.text(k.t.bodySmall, c.textSecondary);
    final audio = p.recognition!.audio;
    final mono8 = hasPhonePlaces(_planLayout);
    final hall = profileLang(_hall ?? p.hallLanguage);
    final aurCount = _onHeadphones.length;
    final phoneCount = _phonePlaces;
    final phoneMax = layoutPlaces(_planLayout).phones;
    final withVersion = _rows.where((id) => ((_live[id] ?? -1) >= 0 || (_aur[id] ?? true)) && !_off.containsKey(id)).length;
    final sure = [for (final (i, id) in _rows.indexed) if ((_live[id] ?? -1) >= 0 && const {'ok', 'operator'}.contains(_statusOf(p, i, id))) id].length;
    final plan = scope.workspace.state.festivalPlan;
    final want = _planHeadphones(audio);
    final changed = want != null && (want.length != _onHeadphones.length || !want.containsAll(_onHeadphones));
    String rowName(String id) => _rowName(tk, audio, id);
    // 0.51.0 (P17, ADR-0036): the Sound plan of the rows as they are now: each row's result and why, the summary
    SoundPlan? sound;
    if (_soundColumn) {
      try {
        final live = _livePlan(p, rules, measured: false);
        sound = live == null ? null : _soundPlanOf(live, rowName);
      } on ArgumentError {
        sound = null;
      }
    }
    final pos = _positions();
    final filmOn = _filmOn;
    final toggles = MediaQuery.sizeOf(context).width >= soundTogglesFrom;
    final soundW = soundColumnWidth(toggles);

    // 0.56.6 (our report of 2026-11-19): live, the speaker is the version the hall really plays (position 1);
    // a master or one track: the hall language's first version, as before
    final perVersion = _speakerPerVersion(p);
    final speakerRow = perVersion
        ? _speakerRow
        : _rows.where((id) => (_live[id] ?? -1) >= 0 && profileLang(audio[_live[id]!].language) == hall).firstOrNull;
    Widget head(String t, {double? w, String? tip}) {
      final text = Text(t, style: k.text(k.t.label, c.textSecondary));
      final box = w == null ? text : SizedBox(width: w, child: Center(child: text));
      return tip == null ? box : Tooltip(message: tip, child: box);
    }

    const sw = 104.0;
    final rows = <Widget>[
      Row(children: [
        Expanded(child: head(us.colVersion)),
        SizedBox(width: 110, child: head(us.colCheck)),
        // 0.49.0 (P15, item 15): Listen per version
        SizedBox(width: 64, child: head(tk.listen, w: 64)),
        // 0.51.0 (P17, ADR-0036): Sound (Auto / Mono / Stereo)
        if (_soundColumn) head(tk.colSound, w: soundW, tip: tk.colSoundTip),
        head(us.colHeadphones, w: sw, tip: us.headphonesTip),
        head(us.colPhones, w: sw, tip: us.phonesAlwaysTip),
        head(us.colSpeaker, w: sw, tip: us.soundSpeakerTip),
        if (_analogColumn) const SizedBox(width: 120),
      ]),
      SizedBox(height: k.s.xs),
    ];
    for (final (i, id) in _rows.indexed) {
      final v = _live[id] ?? -1;
      final aur = _aur[id] ?? true;
      final status = _statusOf(p, i, id);
      final right = status == 'ok' || status == 'operator';
      // headphones and phones both full (eight versions on mono8): switching a phone version on swaps it with the last
      // headphone version, which goes to the phones (a single switch could never move anything otherwise)
      final swap = mono8 && !_saving && !aur && v >= 0 && aurCount >= _slots && phoneCount >= phoneMax;
      // 0.54.1 (P25, our report of 2026-11-12): a headphone version can always be switched off, also with the
      // phones full (one too many on the phones until another goes on: said below, Confirm waits for it)
      // 0.56.2 (F02/F04): a row without a version never goes on the headphones (an empty place is switched off: it would
      // only carry a copy of the original under a name of its own)
      final canAur = swap || mono8 && !_saving && !((!aur && aurCount >= _slots) || (aur && aurCount <= 1) || (!aur && v < 0));
      // 0.51.0 (P17): the row's Sound decision (its version's result and why, the consequences)
      final d = pos[id] == null ? null : sound?.byN[pos[id]];
      // 0.54.1 (P25): a version not sent (off the phones) has no place
      final off = _off.containsKey(id);
      final hasVersion = (v >= 0 || aur) && !off;
      final soundNow = _sound[id] ?? d?.version.choice ?? defaultSound(v >= 0 ? audio[v].role : null);
      final line = SizedBox(
        key: Key('sound-row-$id'),
        height: 30,
        child: Row(children: [
          Expanded(
            child: Text(rowName(id),
                key: Key('sound-name-$id'), maxLines: 1, overflow: TextOverflow.ellipsis, style: k.text(k.t.body, (v < 0 && !aur) || off ? c.textSecondary : c.textPrimary)),
          ),
          SizedBox(
            width: 110,
            child: status == null
                ? const SizedBox.shrink()
                : Align(
                    alignment: Alignment.centerLeft,
                    child: StatusChip(right ? us.trackRight : us.trackCheckIt,
                        key: Key('sound-check-$id'),
                        tone: right ? Tone.success : (status == 'conflict' || status == 'missing' ? Tone.danger : Tone.warning),
                        symbol: true,
                        tooltip: us.trackCheckTip(tk.status(status))),
                  ),
          ),
          _listenButton(id, v >= 0 ? audio[v] : null, rowName(id), tk),
          if (_soundColumn)
            SizedBox(
              width: soundW,
              child: !hasVersion
                  ? const SizedBox.shrink()
                  : Align(
                      alignment: Alignment.centerLeft,
                      child: SoundSwitchCell(
                        id: id,
                        value: soundNow,
                        question: tk.colSound,
                        label: tk.soundChoice,
                        short: tk.soundShort,
                        toggles: toggles,
                        // never during the film: chosen before it starts
                        tooltip: filmOn ? scope.strings.checkFixNotDuringFilm : (d == null ? null : scope.strings.msg(d.reason)),
                        onChanged: filmOn || _saving || _reading ? null : (x) => setState(() => _sound[id] = x),
                      ),
                    ),
            ),
          SizedBox(
            width: sw,
            child: Tooltip(
              message: '${!mono8 ? us.headphonesFixedTip : (!aur && aurCount >= _slots ? us.headphonesFull(_slots) : us.headphonesTip)}'
                  // 0.49.0 (P15, item 15): the slot it is on (A1..A4; B1.. on a second board)
                  '${aur && _positions()[id] != null && _positions()[id]! <= _slots ? ' - ${auracastSlotCodes(scope.kit.view.hub, _slots)[_positions()[id]! - 1]}' : ''}',
              child: Switch(
                key: Key('sound-aur-$id'),
                value: aur,
                onChanged: canAur
                    ? (x) => setState(() {
                          if (swap) {
                            final out = _onHeadphones.lastWhere((o) => o != _rows.first);
                            _aur[out] = false;
                            _touched.add(out);
                            _swapped = rowName(out);
                          } else {
                            _swapped = null;
                          }
                          if (x) _off.remove(id);
                          _aur[id] = x;
                          _touched.add(id);
                          if (rules.naming.isNotEmpty) _namesFromPlan(p, rules);
                        })
                    : null,
              ),
            ),
          ),
          SizedBox(
            width: sw,
            // 0.54.1 (P25, our card of 2026-11-12): a version's phone stream on or off
            child: Tooltip(
              message: aur && aurCount <= 1 && v >= 0 ? us.phonesLastTip : (aur ? us.phonesAuracastTip : us.phonesAlwaysTip),
              child: Switch(
                key: Key('sound-phones-$id'),
                value: hasVersion,
                onChanged: off
                    ? (_saving || _reading || !mono8 ? null : (x) => _setPhones(p, rules, id, true))
                    : (_canPhonesOff(id) ? (x) => _setPhones(p, rules, id, false) : null),
              ),
            ),
          ),
          SizedBox(
            width: sw,
            child: Tooltip(
              // 0.56.6: a row without a version of its own says why its switch stays off
              message: v < 0 ? scope.strings.pc.speakerNoVersionTip : (perVersion ? scope.strings.pc.speakerVersionTip : us.soundSpeakerTip),
              child: Switch(
                key: Key('sound-speaker-$id'),
                value: speakerRow == id,
                onChanged: v < 0 || speakerRow == id || _saving || _reading
                    ? null
                    : (_) => perVersion ? _speakerTo(p, rules, id) : unawaited(_setHall(profileLang(audio[v].language))),
              ),
            ),
          ),
          if (_analogColumn) const SizedBox(width: 120),
        ]),
      );
      rows.add(KeyedSubtree(
          key: _rowKey(id),
          child: !_soundColumn || d == null || !hasVersion
          ? line
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              line,
              // the result and why in plain words; the consequences as small warnings (never blocking)
              Padding(
                padding: EdgeInsets.only(left: k.s.m, bottom: k.s.xs),
                child: Wrap(spacing: k.s.m, children: [
                  Text(scope.strings.msg(d.reason), key: Key('sound-why-$id'), style: small),
                  for (final (j, n) in d.notes.indexed)
                    Text(scope.strings.msg(n), key: Key('sound-note-$id-$j'), style: k.text(k.t.bodySmall, c.warning)),
                ]),
              ),
            ])));
    }
    final speakerName = speakerRow == null ? '' : rowName(speakerRow);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionLabel(scope.strings.caps(us.soundHeading)),
      Text(
          us.soundSummary(
              found: audio.length, sure: sure, headphones: aurCount, slots: _slots, phones: withVersion, speaker: speakerName),
          key: const Key('sound-summary'),
          style: k.text(k.t.body, c.textPrimary)),
      // 0.51.0 (P17, ADR-0036 point 7): the stereo versions, the USB channels and the encoder's room, live as rows change
      if (sound != null)
        Semantics(
          liveRegion: true,
          child: Text(scope.strings.msg(sound.summary), key: const Key('sound-stereo-summary'), style: k.text(k.t.body, c.textPrimary)),
        ),
      if (_soundColumn && filmOn) Text(scope.strings.checkFixNotDuringFilm, key: const Key('sound-locked'), style: k.text(k.t.bodySmall, c.warning)),
      SizedBox(height: k.s.xs),
      Row(children: [
        if (plan.headphones.isEmpty)
          Expanded(child: Text(us.noPlan, style: small))
        else ...[
          StatusChip(changed ? us.changedFromPlan : us.followsPlan,
              key: const Key('sound-plan-state'), tone: changed ? Tone.warning : Tone.success, symbol: true),
          SizedBox(width: k.s.m),
          SkinButton(
            focusable: true,
            key: const Key('sound-use-plan'),
            label: us.usePlan,
            icon: Icons.playlist_add_check_rounded,
            tooltip: us.usePlanTip,
            onPressed: _saving || _reading ? null : () => _usePlan(p, rules),
          ),
          const Spacer(),
        ],
      ]),
      SizedBox(height: k.s.s),
      ...rows,
      // the limits in plain words, when reached
      if (mono8 && aurCount >= _slots)
        Text(phoneCount >= phoneMax ? us.headphonesSwap(_slots) : us.headphonesFull(_slots), key: const Key('sound-limit-aur'), style: k.text(k.t.bodySmall, c.warning)),
      if (_swapped != null) Text(us.swappedToPhones(_swapped!), key: const Key('sound-swapped'), style: small),
      if (mono8 && phoneMax > 0 && phoneCount >= phoneMax)
        Text(phoneCount > phoneMax ? us.phonesOver(phoneCount, phoneMax) : us.phonesFull(phoneMax),
            key: const Key('sound-limit-phones'), style: k.text(k.t.bodySmall, c.warning)),
      // 0.54.1 (P25): versions not sent: fewer phone streams (the hub's Wi-Fi plan was over at 15)
      if (_off.isNotEmpty) Text(us.phonesOffAirtime(_off.length), key: const Key('sound-not-sent'), style: small),
      SizedBox(height: k.s.xs),
      Tooltip(message: us.soundHelp, child: Text(_measured.isNotEmpty ? tk.measuredLine(_filmLufs) : tk.notMeasured, key: const Key('sound-loudness'), style: small)),
    ]);
  }

  /// A row's track check: the proposal's status, the operator's choice, or missing (the first row without a track).
  String? _statusOf(FilmTracksProposal p, int i, String id) {
    final b = i < p.broadcasts.length ? p.broadcasts[i] : null;
    final v = _live[id] ?? -1;
    final first = _positions()[id] == 1;
    return v < 0 ? (first ? 'missing' : null) : (_touched.contains(id) || b == null ? 'operator' : b.status);
  }

  /// 0.48.0 (item 15): a name's byte counter (UTF-8, against the S31's limit).
  String _bytesOf(String text, int max) => AppScope.of(context).strings.us.bytes(utf8.encode(text.trim()).length, max);
  bool _over(String text, int max) => utf8.encode(text.trim()).length > max;

  /// The Technician's patch grid: rows = versions (USB n, short name), columns = the Auracast slots, Wi-Fi, the
  /// speaker; a click on an Auracast cell moves the version on or off the headphones. The table under it has each
  /// row's details (track, gain, downmix, names with their byte counters).
  Widget _patchGrid(BuildContext context, TracksText tk, FilmTracksProposal p, TrackRules rules) {
    final scope = AppScope.of(context);
    final us = scope.strings.us;
    final k = Skin.of(context);
    final c = k.c;
    final audio = p.recognition!.audio;
    final mono8 = hasPhonePlaces(_planLayout);
    TrackPlan? plan;
    // 0.51.0 (P17, ADR-0036): each version's place after the Sound plan (a stereo version holds its pair)
    SoundPlan? sound;
    try {
      plan = _livePlan(p, rules, measured: false);
      sound = plan == null || !_soundColumn ? null : _soundPlanOf(plan, (id) => _rowName(tk, audio, id));
    } on ArgumentError {
      plan = null;
    }
    final pos = _positions();
    final hall = profileLang(_hall ?? p.hallLanguage);
    final aurCount = _onHeadphones.length;
    // 0.56.6: the speaker per version (live), as the Operator's rows
    final perVersion = _speakerPerVersion(p);
    final speakerRow = perVersion ? _speakerRow : null;
    Widget cell(bool on, {Key? key, VoidCallback? tap, String? tip}) {
      final box = Container(
        key: key,
        width: 44,
        height: 26,
        alignment: Alignment.center,
        decoration: BoxDecoration(border: Border.all(color: c.border), color: on ? c.accent.withValues(alpha: 0.25) : null),
        child: on ? Icon(Icons.check_rounded, size: 16, color: c.accentForeground) : null,
      );
      final w = tap == null ? box : InkWell(onTap: tap, child: box);
      return tip == null ? w : Tooltip(message: tip, child: w);
    }

    Widget head(String t) => SizedBox(width: 44, child: Center(child: Text(t, style: k.text(k.t.label, c.textSecondary))));
    final lines = <Widget>[
      Row(children: [
        const SizedBox(width: 260),
        // 0.49.0 (P15, item 15): the slots as Inclusia places them (A1..A4; B1.. on a second board)
        for (final code in auracastSlotCodes(scope.kit.view.hub, _slots)) head(code),
        SizedBox(width: k.s.s),
        head('Wi-Fi'),
        head(us.colSpeaker.substring(0, us.colSpeaker.length.clamp(0, 6))),
        if (_analogColumn) for (var o = 1; o <= 8; o++) head('$o'),
      ]),
    ];
    for (final id in _rows) {
      final v = _live[id] ?? -1;
      final t = v >= 0 ? audio[v] : null;
      final aur = _aur[id] ?? true;
      final n = pos[id];
      final d = n == null ? null : sound?.byN[n];
      final at = d?.at ?? (n == null ? null : plan?.at(n)?.usbChannel);
      final usb = at == null ? null : [at, if (d?.stereo ?? false) at + 1];
      // (0.54.1, P25: a headphone version can leave with the phones full, as in the Operator's switches)
      final canAur = mono8 && !_saving && !((!aur && aurCount >= _slots) || (aur && aurCount <= 1) || (!aur && v < 0));
      void toggle() => setState(() {
            if (!aur) _off.remove(id);
            _aur[id] = !aur;
            _touched.add(id);
            if (rules.naming.isNotEmpty) _namesFromPlan(p, rules);
          });
      lines.add(KeyedSubtree(key: _rowKey(id), child: Row(key: Key('patch-row-$id'), children: [
        SizedBox(
          width: 260,
          child: Text(
              '${usb == null ? '-' : tk.usb(usb)}  ${t == null ? (aur || _unused.contains(id) ? tk.originalAgain : tk.noVersion) : us.versionShort(t.language ?? '', _kindOfRole(t.role), t.label)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: k.text(k.t.bodySmall, c.textPrimary)),
        ),
        for (var slot = 1; slot <= _slots; slot++)
          cell(aur && n == slot,
              key: Key('patch-$id-A$slot'),
              tip: auracastSlotCodes(scope.kit.view.hub, _slots)[slot - 1],
              tap: canAur && (aur ? n == slot : true) ? toggle : null),
        SizedBox(width: k.s.s),
        // 0.54.1 (P25): the version's phone stream on or off (as the Operator's Phones switch)
        cell((v >= 0 || aur) && !_off.containsKey(id),
            key: Key('patch-$id-wifi'),
            tip: aur && aurCount <= 1 && v >= 0 ? us.phonesLastTip : (aur ? us.phonesAuracastTip : us.phonesAlwaysTip),
            tap: _off.containsKey(id)
                ? (_saving || _reading || !mono8 ? null : () => _setPhones(p, rules, id, true))
                : (_canPhonesOff(id) ? () => _setPhones(p, rules, id, false) : null)),
        // 0.54.1 (P25): the speaker moves to another version here too (as the Operator's Speaker switch). 0.56.6: live, the
        // version on position 1 (what the hall plays), and a click moves the row's version there
        if (perVersion)
          cell(speakerRow == id,
              key: Key('patch-$id-speaker'),
              tip: t == null ? scope.strings.pc.speakerNoVersionTip : null,
              tap: t == null || speakerRow == id || _saving || _reading ? null : () => _speakerTo(p, rules, id))
        else
          cell(t != null && profileLang(t.language) == hall,
              key: Key('patch-$id-speaker'),
              tap: t == null || profileLang(t.language) == hall || _saving || _reading ? null : () => unawaited(_setHall(profileLang(t.language)))),
        if (_analogColumn) for (var o = 1; o <= 8; o++) cell(false),
      ])));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Tooltip(message: us.patchTip, child: SectionLabel(scope.strings.caps(us.patchHeading))),
      ...lines,
      SizedBox(height: k.s.m),
    ]);
  }

  Widget _liveVersions(BuildContext context, TracksText tk, FilmTracksProposal p, TrackRules rules) {
    final k = Skin.of(context);
    final c = k.c;
    final small = k.text(k.t.bodySmall, c.textSecondary);
    final audio = p.recognition!.audio;
    final mono8 = hasPhonePlaces(_planLayout);
    final us = AppScope.of(context).strings.us;
    // 0.41.0 (P12h): rows the layout cannot carry (our grey screen with a 16-version film: eight Auracast
    // rows) say why here; the dialog never fails to build
    TrackPlan? plan;
    String? planError;
    try {
      plan = _livePlan(p, rules);
    } on ArgumentError catch (e) {
      planError = '${e.message}';
    }
    final pos = _positions();
    final aurCount = _rows.where((id) => _aur[id] ?? true).length;
    // P11w: mono16 has twelve phone-only places
    final phoneMax = layoutPlaces(_planLayout).phones;
    String trackName(RecognisedTrack t) => tk.trackItem(t.label, tk.role(t.role), t.language);
    Widget head(String t) => Text(t, style: k.text(k.t.label, c.textSecondary));
    final rows = <TableRow>[
      TableRow(children: [
        head(tk.colBroadcast),
        if (mono8) Tooltip(message: tk.colAuracastTip, child: head(tk.colAuracast)),
        head(tk.colVersion),
        head(tk.colTrack),
        Tooltip(message: tk.colGainTip, child: head(tk.colGain)),
        head(tk.colName),
        head(tk.colInfo),
      ]),
    ];
    for (final (i, id) in _rows.indexed) {
      final b = i < p.broadcasts.length ? p.broadcasts[i] : null;
      final aur = _aur[id] ?? true;
      final v = _live[id] ?? -1;
      final t = v >= 0 ? audio[v] : null;
      final touched = _touched.contains(id);
      final n = pos[id];
      final version = n == null ? null : plan?.at(n);
      final first = n == 1;
      final status = t == null ? (first ? 'missing' : null) : (touched || b == null ? 'operator' : b.status);
      final own = b?.reasons ?? const <String>[];
      final why = [if (!touched && t != null) ...own, ...?version?.reasons.where((r) => !own.contains(r)), if (t != null) ...t.conflicts];
      final place = !mono8
          ? '${tk.slot(b!.slot)}\n${tk.usb(b.usb)}'
          : (_off.containsKey(id) ? us.notSent : (n == null ? tk.rowUnused : (n <= 4 ? tk.rowAuracast(n, n) : tk.rowPhones(n - 4, n))));
      rows.add(TableRow(children: [
        Padding(
          padding: EdgeInsets.only(top: k.s.s),
          child: Text(place, key: Key('tracks-place-$id'), style: k.text(k.t.body, n == null ? c.textSecondary : c.textPrimary)),
        ),
        if (mono8)
          Padding(
            padding: EdgeInsets.only(top: k.s.xs),
            child: Tooltip(
              message: !aur && aurCount >= 4 ? tk.auracastFull : tk.colAuracastTip,
              excludeFromSemantics: true,
              child: Checkbox(
                key: Key('tracks-aur-$id'),
                value: aur,
                semanticLabel: '${tk.colAuracast}: ${_names[id]!.text}',
                // a phone row without a version has nothing to put on Auracast (0.54.1, P25: unticking with the phones full
                // is allowed; one too many on the phones until another row is ticked)
                onChanged: _saving || (!aur && aurCount >= 4) || (aur && aurCount <= 1) || (!aur && v < 0)
                    ? null
                    : (x) => setState(() {
                          if (x == true) _off.remove(id);
                          _aur[id] = x == true;
                          _touched.add(id);
                          if (rules.naming.isNotEmpty) _namesFromPlan(p, rules);
                        }),
              ),
            ),
          ),
        Padding(
          padding: EdgeInsets.only(top: k.s.s, right: k.s.m),
          child: Tooltip(
            message: tk.reasonsTip(why),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t == null ? (aur || _unused.contains(id) ? tk.noOwnVersion : tk.noVersion) :'${tk.role(t.role)}, ${tk.language(t.language, rules)}${_off.containsKey(id) ? ' · ${us.notSent}' : (aur ? '' : ' · ${tk.phonesOnly}')}',
                  key: Key('tracks-version-$id')),
              SizedBox(height: k.s.xxs),
              if (status != null) StatusChip(tk.status(status), tone: _tone(status), textKey: Key('tracks-status-$id')),
            ]),
          ),
        ),
        Padding(
          padding: EdgeInsets.only(top: k.s.xs, right: k.s.m),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            DropdownButtonFormField<int>(
              key: ValueKey('tracks-live-$id-$v'),
              initialValue: v >= 0 || i > 0 ? v : null,
              isExpanded: true,
              icon: const DropArrow(),
              decoration: const InputDecoration(isDense: true),
              items: [
                if (i > 0) DropdownMenuItem<int>(value: -1, child: Text(aur || _unused.contains(id) ? tk.originalAgain : tk.noVersion, overflow: TextOverflow.ellipsis)),
                for (final (j, a) in audio.indexed) DropdownMenuItem<int>(value: j, child: Text(trackName(a), overflow: TextOverflow.ellipsis)),
              ],
              onChanged: _saving
                  ? null
                  : (nv) => setState(() {
                        if (nv == null) return;
                        // 0.54.1 (P25): with places for phones every version has one row: a version another row carries
                        // changes places with this row's (no version twice, no name twice)
                        final other = !mono8 || nv < 0 ? null : _rows.where((o) => o != id && _live[o] == nv).firstOrNull;
                        if (other != null) {
                          _live[other] = v;
                          _touched.add(other);
                          _sound.remove(other);
                          final ob = p.broadcasts.where((x) => x.slot == other).firstOrNull;
                          if (ob != null) _streams[ob.slot] = v >= 0 ? audio[v].stream : null;
                        }
                        _live[id] = nv;
                        _touched.add(id);
                        // 0.51.0 (P17): another version: its kind's starting Sound again
                        _sound.remove(id);
                        if (b != null) _streams[b.slot] = nv >= 0 ? audio[nv].stream : null;
                        if (other != null) _proposeRowName(p, other, v, rules);
                        _proposeRowName(p, id, nv, rules);
                      }),
            ),
            if (t != null && version != null && version.use != null) _downmixOf(context, tk, id, t, version),
          ]),
        ),
        Padding(
          padding: EdgeInsets.only(top: k.s.s, right: k.s.m),
          child: Text(tk.gain(version?.use == null ? null : version!.gainDb), key: Key('tracks-gain-$id'), style: k.text(k.t.body, c.textPrimary)),
        ),
        Padding(
          padding: EdgeInsets.only(right: k.s.m),
          child: Tooltip(
            message: tk.colNameTip,
            excludeFromSemantics: true,
            child: TextField(
                key: Key('tracks-name-$id'),
                controller: _names[id],
                onChanged: (_) => setState(() => _typed.add(id)),
                decoration: InputDecoration(
                    isDense: true,
                    hintText: b?.slot,
                    helperText: _bytesOf(_names[id]!.text, auracastNameMaxBytes),
                    helperStyle: _over(_names[id]!.text, auracastNameMaxBytes) ? k.text(k.t.caption, c.danger) : null)),
          ),
        ),
        Tooltip(
          message: t?.title == null ? tk.colInfoTip : '${tk.colInfoTip}\n${tk.trackTitle(t!.title!)}',
          excludeFromSemantics: true,
          child: TextField(
              key: Key('tracks-info-$id'),
              controller: _infos[id],
              onChanged: (_) => setState(() => _typed.add(id)),
              decoration: InputDecoration(
                  isDense: true,
                  helperText: _bytesOf(_infos[id]!.text, auracastInfoMaxBytes),
                  helperStyle: _over(_infos[id]!.text, auracastInfoMaxBytes) ? k.text(k.t.caption, c.danger) : null)),
        ),
      ]));
    }
    final cmd = p.prepareCommand(streams: {for (final e in _streams.entries) if (e.value != null) e.key: e.value});
    final measured = _measured.isNotEmpty;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionLabel(AppScope.of(context).strings.caps(mono8 ? tk.versionsHeadingMono(phoneMax) : tk.versionsHeading)),
      _waySelector(context, tk, p),
      if (_playAuto && !_playChosen) Text(tk.wayAutoNote, key: const Key('tracks-way-auto'), style: small),
      Text(
          isHallLayout(_planLayout)
              ? tk.liveNoteHall(_planLayout, hall: _hallOther(p))
              : (_planLayout == 'mono16' ? tk.liveNoteMono16 : (mono8 ? tk.liveNoteMono8 : tk.liveNote)),
          key: const Key('tracks-kind-note'),
          style: small),
      Text(tk.autoNamesNote, key: const Key('tracks-auto-names'), style: small),
      SizedBox(height: k.s.s),
      Table(
        columnWidths: mono8
            ? const {
                0: FixedColumnWidth(124),
                1: FixedColumnWidth(64),
                2: FlexColumnWidth(1.8),
                3: FlexColumnWidth(2.2),
                4: FixedColumnWidth(76),
                5: FlexColumnWidth(1.5),
                6: FlexColumnWidth(1.8),
              }
            : const {
                0: FixedColumnWidth(84),
                1: FlexColumnWidth(1.9),
                2: FlexColumnWidth(2.4),
                3: FixedColumnWidth(80),
                4: FlexColumnWidth(1.5),
                5: FlexColumnWidth(1.9),
              },
        defaultVerticalAlignment: TableCellVerticalAlignment.top,
        children: rows,
      ),
      // P11q: an Auracast broadcast no row fills carries the original (a row moved to the phones only)
      for (final v in plan?.versions ?? const <PlanSlot>[])
        if (mono8 && v.auracast && v.filled && !pos.containsValue(v.n))
          Padding(
            padding: EdgeInsets.only(top: k.s.xs),
            child: Text(tk.filledAuracast(v.n, v.usbChannel), key: Key('tracks-filled-${v.n}'), style: small),
          ),
      if (planError != null)
        Padding(
          padding: EdgeInsets.only(top: k.s.s),
          child: Text(tk.tooManyAuracast(planError), key: const Key('tracks-plan-error'), style: k.text(k.t.bodySmall, c.danger)),
        ),
      if (plan != null && plan.live == null)
        Padding(
          padding: EdgeInsets.only(top: k.s.s),
          child: Text(tk.liveNeedsInt, key: const Key('tracks-live-needs-int'), style: k.text(k.t.bodySmall, c.danger)),
        ),
      SizedBox(height: k.s.m),
      Wrap(spacing: k.s.m, runSpacing: k.s.s, crossAxisAlignment: WrapCrossAlignment.center, children: [
        SkinButton(
          focusable: true,
          key: const Key('tracks-measure'),
          label: tk.measure,
          icon: Icons.graphic_eq,
          tooltip: tk.measureTip,
          semanticLabel: '${tk.measure}. ${tk.measureTip}',
          onPressed: _measuring || _saving || (plan?.versions ?? const <PlanSlot>[]).every((v) => v.use == null) ? null : () => unawaited(_measure(p, rules)),
        ),
        Text(_measuring ? tk.measuring : (_measureNote ?? (measured ? tk.measuredLine(_filmLufs) : tk.notMeasured)),
            key: const Key('tracks-loudness-note'), style: small),
        // 0.39.0 (P12f): the film's own notes on its sound (Atmos and DTS:X beds, TrueHD; the Dolby dialnorm)
        for (final line in _metaNotes(AppScope.of(context).strings, _item)) Text(line, key: const Key('tracks-meta-note'), style: small),
        Tooltip(
          message: tk.gainsTip,
          excludeFromSemantics: true,
          child: MergeSemantics(
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Switch(
                key: const Key('tracks-gains'),
                value: _gains,
                onChanged: _saving || !measured ? null : (v) => setState(() => _gains = v),
              ),
              Text(tk.gains, style: k.text(k.t.bodySmall, measured ? c.textPrimary : c.textSecondary)),
            ]),
          ),
        ),
      ]),
      if (p.conflicts.isNotEmpty) ...[
        SizedBox(height: k.s.m),
        Text(tk.conflictsHeading, style: k.text(k.t.label, c.danger)),
        for (final x in p.conflicts) Text('• $x', key: const Key('tracks-conflict'), style: k.text(k.t.bodySmall, c.danger)),
      ],
      if (p.unplaced.isNotEmpty) Padding(padding: EdgeInsets.only(top: k.s.s), child: Text(tk.unplaced(p.unplaced), style: small)),
      if (cmd != null) ...[
        SizedBox(height: k.s.m),
        Text(tk.prepareHeading, style: k.text(k.t.label, c.textSecondary)),
        Row(children: [
          Expanded(child: SelectableText(cmd, key: const Key('tracks-command'), style: k.text(k.t.bodySmall, c.textPrimary).copyWith(fontFamily: 'Consolas'))),
          SkinButton(
            focusable: true,
            key: const Key('tracks-copy-command'),
            label: tk.copyCommand,
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: cmd));
              if (context.mounted) announce(context, tk.commandCopied);
            },
          ),
        ]),
      ],
    ]);
  }

  Widget _subtitles(BuildContext context, TracksText tk, FilmTracksProposal p, TrackRules? rules) {
    final k = Skin.of(context);
    final c = k.c;
    final small = k.text(k.t.bodySmall, c.textSecondary);
    Widget option(String id, String title, String? detail, {bool proposed = false, Tone tone = Tone.neutral, String? status}) => RadioListTile<String>(
          key: Key('tracks-sub-$id'),
          value: id,
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Row(children: [
            Flexible(child: Text(title, overflow: TextOverflow.ellipsis)),
            if (status != null) ...[SizedBox(width: k.s.s), StatusChip(status, tone: tone)],
            if (proposed) ...[SizedBox(width: k.s.s), StatusChip(tk.proposed, tone: Tone.accent, textKey: Key('tracks-proposed-$id'))],
          ]),
          subtitle: detail == null ? null : Text(detail, maxLines: 2, overflow: TextOverflow.ellipsis, style: small),
        );
    final proposedId = p.proposedSubtitle?.id ?? 'none';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionLabel(AppScope.of(context).strings.caps(tk.subtitlesHeading)),
      Text(tk.why(p.subtitleWhyCode, p.filmLanguage, p.hallLanguage, rules), key: const Key('tracks-sub-why'), style: small),
      if (p.subtitles.isEmpty) Text(tk.noSubtitles, style: small),
      RadioGroup<String>(
        groupValue: _sub,
        onChanged: (v) => setState(() => _sub = v),
        child: Column(children: [
          option('none', tk.subNone, null, proposed: proposedId == 'none'),
          for (final o in p.subtitles)
            option(
              o.id,
              '${o.label}: ${tk.language(o.language, rules)}, ${tk.kind(o.kind)}',
              [
                tk.source(o.source),
                if (o.title != null) '"${o.title}"',
                if (o.flags.isNotEmpty) '[${o.flags.join(', ')}]',
                if (o.picture) tk.picture,
                if (o.textCandidates.isNotEmpty) tk.textCandidates(o.textCandidates, rules),
                ...o.conflicts,
              ].join(' · '),
              proposed: o.id == proposedId,
              status: o.sure ? null : tk.status(o.status == 'likely' ? 'proposal' : o.status),
              tone: _tone(o.status == 'likely' ? 'proposal' : o.status),
            ),
        ]),
      ),
    ]);
  }
}

// ---- the check report -----------------------------------------------------------------------------

/// media's check of the film (check_film.py) in a dialog: Greek, English or both.
Future<void> showFilmCheck(BuildContext context, FilmRecognition res, TrackRules rules, {String? note}) => showDialog<void>(
      context: context,
      builder: (_) => FilmCheckDialog(res: res, rules: rules, note: note),
    );

/// 0.56.5 (F05, our card of 2026-11-18): the "Checked" value of the film [res] (its English report's notes, as the
/// playlist's check counts them), or null when there is nothing to mark: points to fix (never cleared so) or no notes.
Map<String, Object?>? filmCheckOkFor(Show show, FilmRecognition res, TrackRules rules, {DateTime? now}) {
  final rep = checkFilmReport(res, rules,
      lang: ReportLang.en, hall: hallLanguageOf(show), sizes: fileSizesOf(res), venue: showVenueOf(show), festival: festivalLanguageOf(show));
  if (rep.errors > 0 || rep.warnings == 0) return null;
  return filmCheckOkValue(hash: rep.notesHash, size: fileSize(res.file), at: now ?? DateTime.now());
}

/// 0.56.5 (F05): every item of the show that plays the film [film] (a split film's parts, the same film twice).
List<ShowItem> itemsOfFilm(Show show, String film) =>
    [for (final it in show.items) if (!it.isIntermission && it.film.isNotEmpty && FilmChecks.key(show.resolve(it.film)) == FilmChecks.key(film)) it];

class FilmCheckDialog extends StatefulWidget {
  const FilmCheckDialog({super.key, required this.res, required this.rules, this.note});

  /// 0.38.0 (P12e): a line above the report (the film on a slow drive).
  final String? note;

  final FilmRecognition res;
  final TrackRules rules;

  @override
  State<FilmCheckDialog> createState() => _FilmCheckDialogState();
}

class _FilmCheckDialogState extends State<FilmCheckDialog> {
  ReportLang? _lang;

  /// 0.56.5 (F05): "Checked": every item of this film keeps the notes' hash; the report closes.
  Future<void> _markChecked(BuildContext context) async {
    final scope = AppScope.of(context);
    final ed = scope.editor;
    final show = scope.playback.state.show;
    final ok = filmCheckOkFor(show, widget.res, widget.rules);
    final items = itemsOfFilm(show, widget.res.file);
    if (ed == null || ok == null || items.isEmpty) return;
    try {
      final r = await ed.apply(items.length == 1 ? EditItem(items.single.id, {filmCheckOkKey: ok}) : EditItems({for (final it in items) it.id: {filmCheckOkKey: ok}}));
      final words = scope.strings.dy.checkedSaved(items.first.displayTitle);
      scope.source.rememberEdit(r, scope.strings.dy.checkedButton);
      scope.playback.message = words;
      if (context.mounted) {
        announce(context, words);
        Navigator.of(context).pop();
      }
    } on EngineRefused catch (e) {
      scope.playback.message = scope.strings.msg(e.msg);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final tk = scope.strings.tk;
    final k = Skin.of(context);
    final c = k.c;
    final lang = _lang ?? (scope.strings.locale.languageCode == 'el' ? ReportLang.el : ReportLang.en);
    final show = scope.playback.state.show;
    final r = checkFilmReport(widget.res, widget.rules,
        lang: lang, hall: hallLanguageOf(show), sizes: fileSizesOf(widget.res), venue: showVenueOf(show), festival: festivalLanguageOf(show));
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.of(context).pop()},
      child: Dialog(
        backgroundColor: c.panelRaised,
        insetPadding: EdgeInsets.all(k.s.xxl),
        child: SizedBox(
          width: 980,
          child: Padding(
            padding: EdgeInsets.all(k.s.xl),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(tk.checkTitle(baseName(widget.res.file)), overflow: TextOverflow.ellipsis, style: k.text(k.t.heading, c.textPrimary)),
                  ),
                ),
                ToggleRow<ReportLang>(
                  key: const Key('check-lang'),
                  segments: [
                    ToggleSegment(value: ReportLang.el, label: tk.reportGreek),
                    ToggleSegment(value: ReportLang.en, label: tk.reportEnglish),
                    ToggleSegment(value: ReportLang.both, label: tk.reportBoth),
                  ],
                  selected: {lang},
                  onSelectionChanged: (v) => setState(() => _lang = v.first),
                ),
              ]),
              SizedBox(height: k.s.m),
              Semantics(
                liveRegion: true,
                child: StatusChip(tk.reportResult(r.ready, r.errors, r.warnings),
                    tone: r.ready ? Tone.success : Tone.danger, large: true, textKey: const Key('check-result')),
              ),
              if (widget.note != null) ...[
                SizedBox(height: k.s.s),
                Text(widget.note!, key: const Key('check-note'), style: k.text(k.t.body, c.warning)),
              ],
              SizedBox(height: k.s.m),
              Flexible(
                child: Container(
                  padding: EdgeInsets.all(k.s.m),
                  decoration: BoxDecoration(color: c.panel, borderRadius: BorderRadius.circular(k.r.m), border: Border.all(color: c.border)),
                  child: SingleChildScrollView(
                    child: SelectableText(r.text,
                        key: const Key('check-report'), style: k.text(k.t.bodySmall, c.textPrimary).copyWith(fontFamily: 'Consolas', height: 1.35)),
                  ),
                ),
              ),
              SizedBox(height: k.s.m),
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                // 0.56.5 (F05): the notes read: the playlist shows the film as checked until the film or its notes change
                if (r.errors == 0 && r.warnings > 0 && scope.editor != null && itemsOfFilm(show, widget.res.file).isNotEmpty) ...[
                  SkinButton(
                    focusable: true,
                    key: const Key('check-checked'),
                    label: scope.strings.dy.checkedButton,
                    icon: Icons.task_alt_rounded,
                    tooltip: scope.strings.dy.checkedButtonTip,
                    semanticLabel: '${scope.strings.dy.checkedButton}. ${scope.strings.dy.checkedButtonTip}',
                    onPressed: () => _markChecked(context),
                  ),
                  SizedBox(width: k.s.m),
                ],
                SkinButton(
                  focusable: true,
                  key: const Key('check-copy'),
                  label: tk.copyReport,
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: r.text));
                    if (context.mounted) announce(context, tk.reportCopied);
                  },
                ),
                SizedBox(width: k.s.m),
                FilledButton(key: const Key('check-close'), onPressed: () => Navigator.of(context).pop(), child: Text(tk.close)),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

/// The film's size in the Film tab's line: unchanged since it was read?
bool filmChangedSince(FilmTracksRecord rec, String path) {
  final now = fileSize(path);
  return rec.size != null && now != null && rec.size != now;
}

/// The Film tab's short state of [item]'s sound and subtitles (null: an intermission).
String? filmTracksState(TracksText tk, ShowItem item, Show show) {
  if (item.isIntermission) return null;
  final rec = FilmTracksRecord.of(item);
  if (rec == null) return tk.stateNone;
  if (filmChangedSince(rec, show.resolve(item.film))) return tk.stateChanged;
  if (!rec.confirmed) return rec.conflicts.isEmpty ? tk.stateProposed : '${tk.stateProposed}, ${tk.stateConflicts(rec.conflicts.length)}';
  final phones = rec.broadcasts.where((b) => b['auracast'] == false).length;
  final more = phones == 0 || (!rec.isMaster && !rec.playsLive) ? '' : ', ${tk.statePhones(phones)}';
  return rec.playsLive ? '${tk.stateConfirmed}, ${tk.stateLive}$more' : '${tk.stateConfirmed}$more';
}

/// The films just added ([ids]) read and their sure parts applied as one edit (P11l): nothing while
/// a film is on the projector (said in the message). One film: the dialog opens.
Future<void> proposeForNewItems(BuildContext context, List<String> ids, {bool open = true}) async {
  final scope = AppScope.of(context);
  final ed = scope.editor;
  final tk = scope.strings.tk;
  if (ed == null || ids.isEmpty) return;
  var show = scope.playback.state.show;
  final changes = <String, Map<String, Object?>>{};
  var notRead = false;
  for (final id in ids) {
    final item = show.items.where((it) => it.id == id).firstOrNull;
    if (item == null || item.isIntermission) continue;
    final path = show.resolve(item.film);
    final r = await ed.readFilmTracks(path, subFiles: [for (final s in item.subtitles) show.resolve(s)]);
    if (r.notRead) {
      notRead = true;
      break;
    }
    final p = r.proposal;
    if (p == null) continue;
    // P11s: a remux of prepare_film whose versions are decided plays live at once
    // 0.49.0 (P15, item 15): the player's own sure plan follows the festival plan (Settings > Languages for guests)
    final choice = FilmTracksChoice.sureParts(p,
        rules: r.rules, venue: showVenueOf(show), festival: festivalLanguageOf(show), festivalPlan: scope.workspace.state.festivalPlan);
    changes[id] = filmTracksChanges(ShowFile.encodeItem(item), choice, baseDir: show.baseDir, size: fileSize(path));
  }
  if (!context.mounted) return;
  final pb = scope.playback;
  if (notRead) {
    pb.message = '${pb.message ?? ''}${pb.message == null ? '' : '. '}${tk.addedNotRead}';
    return;
  }
  if (changes.isEmpty) return;
  try {
    final r = await ed.apply(changes.length == 1 ? EditItem(changes.keys.single, changes.values.single) : EditItems(changes));
    scope.source.rememberEdit(r, tk.applyWhat);
    show = r.after;
  } on EngineRefused catch (e) {
    pb.message = scope.strings.msg(e.msg);
    return;
  } on ShowFileException {
    return;
  }
  if (!context.mounted) return;
  pb.message = '${pb.message ?? ''}${pb.message == null ? '' : '. '}${tk.addedRead(changes.length)}';
  if (open && changes.length == 1) await showFilmTracks(context, changes.keys.single);
}

