// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Captions on phones as the screens see them (0.36.0, P12c; ADR-0026 point 1): each film's choices (the item's
/// `captions` record, else every text subtitle it has), the lists made from them (warnings, notes), and the hub's
/// copy: every 5 s while the kit answers and takes captions, the lists of the film now (the armed, the loaded or
/// the selected one) and of the next film are brought to the hub between films ([syncCaptions]: the lists of the
/// film that plays never change during it; the next film's go into sessions it does not use). Live cues from the
/// operator. A film's own text tracks are read with ffmpeg only while no film is on (P10's rule), then kept.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:player_core/player_core.dart';

import '../editor/edit_commands.dart' show FilmTracksRead;

/// What the controller needs from the app (AppServices, or a test's fake).
class CaptionsHost {
  const CaptionsHost({
    required this.state,
    required this.client,
    required this.online,
    required this.hub,
    required this.readFilm,
    required this.log,
    this.pin,
    this.rules,
    this.embedded,
    this.schedule,
    this.mpvPath,
    this.ffmpeg,
    this.mediaTools,
  });

  final PlayerState Function() state;

  /// A client of the open show's kit; null without one.
  final KitClient? Function() client;
  final bool Function() online;
  final HubStatus? Function() hub;

  /// The Sound and subtitles reading of a film (cached by the app; [read] even while a film is on).
  final Future<FilmTracksRead> Function(String path, {bool read, List<String> subFiles}) readFilm;
  final void Function(String type, Map<String, Object?> data) log;
  final String? Function()? pin;
  final TrackRules? Function()? rules;

  /// A film's text track as SRT (ffmpeg); null without ffmpeg.
  final SubtitleTextReader? embedded;
  final ScheduleView? Function()? schedule;

  /// The mpv that plays the voices' samples (on the laptop's own output, never the hub's card).
  final String? mpvPath;

  /// ffmpeg, to add a spoken version to a copy of the film.
  final String? ffmpeg;

  /// media's spoken_subs.py and its Python ([MediaTools.find] by default).
  final Future<MediaTools?> Function()? mediaTools;
}

/// One film's captions.
class FilmCaptions {
  const FilmCaptions({required this.itemId, required this.film, required this.choices, this.prepared = const {}, this.problem, this.notRead = false});

  final String itemId;

  /// Its number in the lists and the reports.
  final int film;
  final List<CaptionChoice> choices;

  /// By [CaptionChoice.id].
  final Map<String, PreparedCaption> prepared;

  /// Why the film's subtitles could not be read.
  final String? problem;

  /// Not read yet (a film is on): its lists come between films.
  final bool notRead;

  List<CaptionChoice> get on => [for (final c in choices) if (c.on) c];
}

class CaptionsController extends ChangeNotifier {
  CaptionsController(this.host, {this.interval = const Duration(seconds: 5)});

  final CaptionsHost host;
  final Duration interval;

  final _films = <String, FilmCaptions>{};
  final _keys = <String, String>{};
  final _embeddedText = <String, String?>{};
  Timer? _timer;
  var _busy = false;
  var _disposed = false;

  /// The last round and when it ran.
  CaptionSyncReport? lastSync;
  DateTime? lastSyncAt;

  /// The hub's answer to the last live cue (`ok`, or its error).
  String? lastLive;

  /// The live cues sent this session, newest first (their words and where).
  final liveHistory = <String>[];

  /// 0.51.0 (P17, the captions kit test of 2026-10-29): the film that started last (its number; 0 = none yet): its
  /// lists stay on the hub while it may be replayed, and go only when another film really starts.
  int startedFilm = 0;

  /// 0.51.0 (P17): the live sessions this player opened (a live session it did not open is another program's).
  final _myLive = <int>{};

  /// 0.51.0 (P17, bench-8d's check of 2026-10-29): after a BUSY or no answer the next rounds wait about 1, 2, 4 s, then
  /// the normal interval; logged once per burst.
  int _backOff = 0;
  DateTime? _notBefore;

  /// The sessions another program uses on the hub (from the last round), by number.
  List<HubCaptionSession> get otherPrograms => lastSync?.others ?? const [];

  /// The hub takes captions (its `info.captions`), as the kit panel's view says.
  bool get hubAccepts => host.hub()?.captionsInfo?.accepts == true;
  bool get hubOnAir => host.hub()?.captionsInfo?.onAir == true;
  HubCaptions? get hubCaptions => host.hub()?.captions;

  void start() {
    _timer ??= Timer.periodic(interval, (_) => unawaited(tick()));
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  /// The film's number of [item] in the open show.
  int filmOf(ShowItem item) => captionFilmNumber(NowPlayingReport.filmKey(host.state().show.resolve(item.film)));

  FilmCaptions? of(String itemId) => _films[itemId];

  /// The hub's session holding [c]'s list of [itemId] now, or null.
  HubCaptionSession? sessionOf(String itemId, CaptionChoice c) {
    final f = _films[itemId];
    final p = f?.prepared[c.id];
    if (f == null || p == null || !p.ready) return null;
    return hubCaptions?.sessions.where((s) => s.film == f.film && s.hash == p.hashHex).firstOrNull;
  }

  /// The item's choices and lists, made again when the film, its subtitles or the record changed. [read]: read
  /// the film's tracks even while a film is on (the operator asked).
  Future<FilmCaptions?> prepare(ShowItem item, {bool read = false}) async {
    if (item.isIntermission) return null;
    final st = host.state();
    final show = st.show;
    final path = show.resolve(item.film);
    final subFiles = [for (final s in item.subtitles) show.resolve(s)];
    final film = filmOf(item);
    final record = CaptionsRecord.of(item);
    final stat = _stat(path);
    final key = [path, stat, subFiles.join('|'), for (final s in subFiles) _stat(s), record?.toJson()].join('\u0001');
    final known = _films[item.id];
    if (known != null && _keys[item.id] == key && !known.notRead) return known;
    final filmOn = st.output == Output.film;
    final r = await host.readFilm(path, read: read, subFiles: subFiles);
    final p = r.proposal;
    if (p == null) {
      final f = FilmCaptions(itemId: item.id, film: film, choices: const [], problem: r.notRead ? null : r.error, notRead: r.notRead);
      _films[item.id] = f;
      _keys[item.id] = key;
      _changed();
      return f;
    }
    final rules = host.rules?.call() ?? r.rules;
    final choices = captionChoicesFor(p.subtitles, record, rules, proposed: p.proposedSubtitle, hall: p.hallLanguage);
    final prepared = <String, PreparedCaption>{};
    var notRead = false;
    for (final c in choices) {
      if (!c.on) continue;
      if (c.source == 'embedded' && filmOn && !read && !_embeddedText.containsKey('$path|$stat|${c.stream}')) {
        notRead = true;
        continue;
      }
      prepared[c.id] = await prepareCaption(c, film: film, filmPath: path, resolve: show.resolve, readEmbedded: _readEmbedded(stat), speakersOf: _speakersOf(path));
    }
    final f = FilmCaptions(itemId: item.id, film: film, choices: choices, prepared: prepared, notRead: notRead);
    _films[item.id] = f;
    _keys[item.id] = key;
    _changed();
    return f;
  }

  /// One choice's list (the Preview), made now when it was not (a choice off, a film not read).
  Future<PreparedCaption> prepareOne(ShowItem item, CaptionChoice c) async {
    final show = host.state().show;
    final path = show.resolve(item.film);
    return prepareCaption(c, film: filmOf(item), filmPath: path, resolve: show.resolve, readEmbedded: _readEmbedded(_stat(path)), speakersOf: _speakersOf(path));
  }

  /// 0.51.0 (P17, rules 1.11): the speakers of a subtitle file of [film] from our transcript or dubbing sheet.
  Map<int, String> Function(String file, String text)? _speakersOf(String film) {
    final rules = host.rules?.call();
    if (rules == null || !rules.since111) return null;
    return (file, text) {
      try {
        return Recogniser(rules).ownerCueSpeakers(film, file, text);
      } catch (_) {
        return const {};
      }
    };
  }

  SubtitleTextReader? _readEmbedded(String stat) {
    final r = host.embedded;
    if (r == null) return null;
    return (path, stream) async {
      final k = '$path|$stat|$stream';
      if (_embeddedText.containsKey(k)) return _embeddedText[k];
      final t = await r(path, stream);
      _embeddedText[k] = t;
      return t;
    };
  }

  static String _stat(String p) {
    try {
      final s = File(p).statSync();
      return '${s.size}|${s.modified.millisecondsSinceEpoch}';
    } on FileSystemException {
      return '-';
    }
  }

  /// The film whose lists may not change now: one that plays, is paused or under BLACKOUT, or armed to start
  /// within 15 s or without a timed start (the hub's rule says 10 s); an armed film further from its start may
  /// still get its lists.
  int playingFilm() {
    final st = host.state();
    final items = st.show.items;
    final armed = st.armedIndex;
    if (armed != null && armed < items.length) {
      final t = host.schedule?.call()?.starts.where((s) => s.index == armed).firstOrNull;
      return t != null && t.remaining >= const Duration(seconds: 15) ? 0 : filmOf(items[armed]);
    }
    final i = st.itemIndex;
    if (st.output == Output.film && i != null && i < items.length && !items[i].isIntermission) return filmOf(items[i]);
    return 0;
  }

  /// The items whose lists the hub should have: the film now (armed, loaded or selected), then the next one.
  List<ShowItem> wantedItems() {
    final st = host.state();
    final items = st.show.items;
    final now = st.armedIndex ?? (st.output == Output.film ? st.itemIndex : null) ?? st.selected;
    final out = <ShowItem>[];
    for (final i in [now, st.nextIndex]) {
      if (i == null || i < 0 || i >= items.length) continue;
      final it = items[i];
      if (it.isIntermission || out.any((x) => x.id == it.id)) continue;
      out.add(it);
    }
    return out;
  }

  /// The film numbers of the open show's films (the player's own lists; any other film's list is another program's).
  Set<int> ownFilms() => {for (final it in host.state().show.items) if (!it.isIntermission && it.film.isNotEmpty) filmOf(it)};

  /// The film that plays now, really started (0 = none): only then may other films' lists go.
  int _playsNow() {
    final st = host.state();
    final i = st.itemIndex;
    if (st.output != Output.film || !st.started || i == null || i >= st.show.items.length || st.show.items[i].isIntermission) return 0;
    return filmOf(st.show.items[i]);
  }

  Future<List<CaptionUploadable>> _listsOf(List<ShowItem> items, {bool read = false}) async {
    final lists = <CaptionUploadable>[];
    for (final item in items) {
      final f = await prepare(item, read: read);
      if (f == null) continue;
      for (final c in f.on) {
        final p = f.prepared[c.id];
        if (p == null || !p.ready) continue;
        lists.add(CaptionUploadable(
          WantedCaption(film: f.film, lang: c.lang!, kind: c.listKind, hash: p.hashHex, label: c.label.isEmpty ? c.lang! : c.label, key: '${item.id}|${c.id}'),
          p.bytes!,
        ));
      }
    }
    return lists;
  }

  /// One round: the lists made, the hub brought to them (nothing while the kit is offline or takes no captions).
  /// 0.51.0 (P17): a film's lists stay while it may be replayed (another item armed or selected never removes them);
  /// lists of films not wanted go only while another film really plays; another program's sessions are left alone;
  /// after a BUSY or no answer the next round waits (1, 2, 4 s).
  Future<CaptionSyncReport?> tick({bool read = false}) async {
    if (_busy || _disposed) return null;
    final client = host.client();
    if (client == null || !host.online() || !hubAccepts) return null;
    final wait = _notBefore;
    if (wait != null && DateTime.now().isBefore(wait)) return null;
    _busy = true;
    try {
      final plays = _playsNow();
      if (plays != 0) startedFilm = plays;
      final lists = await _listsOf(wantedItems(), read: read);
      final r = await syncCaptions(client, lists,
          playingFilm: playingFilm(),
          pin: host.pin?.call(),
          own: ownFilms(),
          keep: {if (startedFilm != 0) startedFilm},
          removeUnwanted: plays != 0,
          myLive: _myLive);
      _after(r);
      return r;
    } finally {
      _busy = false;
    }
  }

  void _after(CaptionSyncReport r) {
    final first = lastSync == null;
    lastSync = r;
    lastSyncAt = DateTime.now();
    if (r.busy) {
      _backOff++;
      if (_backOff <= 3) {
        final s = 1 << (_backOff - 1);
        _notBefore = DateTime.now().add(Duration(seconds: s));
        if (_backOff == 1) host.log('captions_backoff', {'answer': r.error, 'wait_s': s});
      } else {
        _notBefore = null;
      }
    } else {
      if (_backOff > 0) host.log('captions_back', {'tries': _backOff});
      _backOff = 0;
      _notBefore = null;
    }
    final others = [for (final s in r.others) s.session].join(',');
    final othersChanged = others != _othersSaid;
    _othersSaid = others;
    if (r.changed || r.failed.isNotEmpty || (first && r.unsupported) || othersChanged) host.log('captions_sync', r.toJson());
    _changed();
  }

  String _othersSaid = '';

  /// 0.51.0 (P17, the captions kit test of 2026-10-29): before [item] starts (Play, GO, PLAY NOW, a replay, an item out
  /// of order), its lists go to the hub while it is still between films (the caller holds the now-playing report "between
  /// films"): its film's text tracks are read now if they were not (ffmpeg), no other film's list is removed (a free
  /// session, else one of a film not wanted gives room), another program's sessions are left alone. Waits for a round
  /// on its way first. Null when nothing could be done (offline, no captions, no time).
  Future<CaptionSyncReport?> prepareForStart(ShowItem item, {required DateTime deadline}) async {
    if (_disposed || item.isIntermission) return null;
    final client = host.client();
    if (client == null || !host.online() || !hubAccepts) return null;
    while (_busy && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (_busy) return null;
    _busy = true;
    try {
      final lists = await _listsOf([item], read: true);
      final r = await syncCaptions(client, lists,
          pin: host.pin?.call(), own: ownFilms(), keep: {if (startedFilm != 0) startedFilm}, removeUnwanted: false, myLive: _myLive);
      _after(r);
      return r;
    } finally {
      _busy = false;
    }
  }

  /// Has the hub (as last seen) every list of [item] that is ready? True when it takes no captions or is offline (nothing
  /// to wait for), false when a ready list is missing or the film's text tracks were not read yet.
  bool hasListsFor(ShowItem item) {
    final hc = hubCaptions;
    if (!hubAccepts || hc == null || !host.online()) return true;
    final f = _films[item.id];
    if (f == null || f.notRead) return false;
    final info = host.hub()?.captionsInfo;
    for (final c in f.on) {
      final p = f.prepared[c.id];
      if (p == null || !p.ready || !(info?.takes(c.listKind) ?? true)) continue;
      if (!hc.sessions.any((s) => s.kind != 'live' && s.film == f.film && s.hash == p.hashHex)) return false;
    }
    return true;
  }

  /// A live cue now ([LiveCaption.session]: the session of its language; a session without a list takes
  /// [LiveCaption.lang] and [LiveCaption.label]).
  Future<KitAnswer?> sendLive(LiveCaption cue) async {
    final client = host.client();
    if (client == null) return null;
    try {
      final opens = cue.lang != null && hubCaptions?.session(cue.session) == null;
      final a = await sendLiveCaption(client, cue, pin: host.pin?.call());
      lastLive = a.ok ? 'ok' : (a.error ?? '?');
      // a cue into a session without a list opens a live session of this player's
      if (a.ok && opens) _myLive.add(cue.session);
      if (a.ok) liveHistory.insert(0, cue.clear ? '× ${cue.session}' : '${cue.session}: ${[cue.line1, cue.line2].where((x) => x.trim().isNotEmpty).join(' / ')}');
      host.log('caption_live', {'session': cue.session, 'clear': cue.clear, 'answer': lastLive, if (a.ok) 'id': a.body['id']});
      _changed();
      return a;
    } on KitException catch (e) {
      lastLive = 'no answer';
      host.log('caption_live', {'session': cue.session, 'answer': lastLive, 'error': e.reason});
      _changed();
      return null;
    }
  }

  /// Removes every list from the hub (between films; the operator's "Remove from the hub").
  Future<KitAnswer?> deleteAll() async {
    final client = host.client();
    if (client == null) return null;
    try {
      final a = await deleteCaptionSession(client, 0, pin: host.pin?.call());
      host.log('captions_delete', {'answer': a.ok ? 'ok' : a.error});
      return a;
    } on KitException {
      return null;
    }
  }

  /// Where a live cue can go: the sessions the hub has now (lists and live sessions), then a new live session in
  /// [lang] on the first free number.
  List<LiveTarget> liveTargets({String lang = 'ell', String? label}) {
    final hc = hubCaptions;
    final out = <LiveTarget>[
      for (final s in hc?.sessions ?? const <HubCaptionSession>[]) LiveTarget(s.session, s.label, s.lang, s.kind),
    ];
    final used = {for (final t in out) t.session};
    final free = [for (var n = 1; n <= (host.hub()?.captionsInfo?.sessions ?? captionSessions); n++) n].where((n) => !used.contains(n)).firstOrNull;
    if (free != null && !out.any((t) => t.lang == lang)) out.add(LiveTarget(free, label ?? lang, lang, 'new'));
    return out;
  }
}

/// A session a live cue can go to.
class LiveTarget {
  const LiveTarget(this.session, this.label, this.lang, this.kind);

  final int session;
  final String label;
  final String lang;

  /// subtitles, sdh, live, or `new` (a live session made by this cue).
  final String kind;
}
