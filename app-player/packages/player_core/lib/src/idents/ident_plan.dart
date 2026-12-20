// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.57.1 (I): which places of a film carry a channel ident, and how it is laid into the film's record for this run
/// (as the spoken version is: [FilmTracksRecord.played], the show file never changes).
///
/// A place carries an ident while the loaded film does not use it and a later item of the day does: it stays on air
/// with that later film's name (so the hub keeps it on and the next film's change of that place is no change), and its
/// sound is the ident file looped by ffmpeg's `amovie` inside the film's live graph (its own clock: a seek in the film
/// never reaches it). The film's own places, their chains and gains stay exactly as they were.
///
/// 0.57.3 (P, our words of 11-22: "for each channel when the film has not those channels available, all the
/// time"): EVERY mono place of the film's live mapping that it does not use carries its ident, whether a later film uses
/// it or not (the festival's 11-23 films were all INT only: I gave none), and between films every place but the hall's.
/// Its name is fixed for the film ([identNameOf]): a later film's own broadcast there, else a neutral name of the place
/// that says the hall's language and a role ("EL - DUB", "EL - AD", "EL - CLEAR" ...). 0.57.4 (R, the field bug of
/// 2026-11-24 13:20:04): never Inclusia's own names (they were another day's: two phone streams with one name made the
/// profile invalid and no film got its names), every name unique in the film's set (" 2", " 3"), and a set the profile
/// refuses falls back to the names without idents (film_names.dart). Never the hall's pair; between films never position 1 outside the hall layouts (the hall's line
/// out may play broadcast 1 there: the headset test of change O does it with the hall silent).
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import '../show/show.dart';
import '../tracks/film_proposal.dart';
import '../tracks/live_audio.dart';
import '../tracks/track_plan.dart';
import 'channel_idents.dart';

/// One idle place of a film and the later item that uses it.
class IdentPlace {
  const IdentPlace({
    required this.index,
    required this.place,
    required this.usb,
    required this.slot,
    required this.auracast,
    required this.laterId,
    required this.later,
    this.unique,
  });

  /// 0.57.5: the name as the hub shows it when [withUniqueNames] numbered it ("EL - DUB 2"); null = [later]'s name.
  final String? unique;

  /// The name as the hub shows it.
  IdentPlace named(String n) => IdentPlace(
      index: index, place: place, usb: usb, slot: slot, auracast: auracast, laterId: laterId, later: later, unique: n == rawName.trim() ? null : n);

  /// The place's index in the layout ([usbPlaces]), its channel name (FC, BL ...), its USB channel (1-based) and slot.
  final int index;
  final String place;
  final int usb;
  final String slot;

  /// An Auracast place (1..4), else a phone-only one.
  final bool auracast;

  /// The later item that uses the place, and its broadcast there (name, programme, language, role). 0.57.3 (P): else an
  /// earlier item's, else none (`laterId` empty, `later` only {name: "Channel N"}).
  final String laterId;
  final Map<String, Object?> later;

  /// 0.57.5 (our card of 11-25: two places both "EL - DUB" on the voice and in the log): the name the hub shows,
  /// numbered when another place of the set has the same one; the voice says it ([numbered]).
  String get name => unique ?? rawName;

  /// The later broadcast's own name (or the neutral one), before [withUniqueNames].
  String get rawName => '${later['name'] ?? ''}';

  /// The name carries a number the plain words do not: the ident's voice must say it.
  bool get numbered => unique != null;
  String? get programInfo => later['program_info'] as String?;
  String? get language => later['language'] as String?;

  /// What the voice says and the music under it depend on: the USB channel and the later broadcast's words.
  String get key => '$usb|$name|${programInfo ?? ''}|${language ?? ''}';
}

/// The card's channel names for [layout] (USB 1 = the first), or null when the layout has no mono places to idents.
List<String>? _card(String layout) {
  final places = usbPlaces[layout];
  if (places == null || layout == 'pairs') return null;
  if (layout == 'mono4') return usbPlaces['mono4'];
  return places.length > 8 || isHallLayout(layout) || layout == 'mono16' ? usbPlaces['mono16'] : usbPlaces['mono8'];
}

bool _own(Map<String, Object?> b) => b['how'] != 'filled from INT' && b['status'] != 'missing' && b['silent'] != true;

Iterable<int> _usbs(Map<String, Object?> b) => b['usb'] is List ? (b['usb'] as List).whereType<num>().map((x) => x.toInt()) : const [];

/// The graph's chain of place [k] (it ends in `[a$k]`), or null.
String? _segment(String graph, int k) {
  for (final s in graph.split(';')) {
    if (s.endsWith('[a$k]')) return s;
  }
  return null;
}

/// 0.57.3 (P), 0.57.4 (R): the name place [k] (USB [usb], [layout]) keeps while it carries an ident: the own broadcast
/// there of the first film from item [from] on (same layout, playing its live mapping), with its id; else the place's
/// neutral name ([identDefaultName], id '').
(String, Map<String, Object?>) identNameOf(Show show, String layout, int usb, int k, {required int from}) {
  for (var j = from < 0 ? 0 : from; j < show.items.length; j++) {
    final r = FilmTracksRecord.of(show.items[j]);
    if (r == null || !r.playsLive || r.live?.usbLayout != layout) continue;
    final b = r.broadcasts.where((b) => _own(b) && _usbs(b).contains(usb) && '${b['name'] ?? ''}'.trim().isNotEmpty).firstOrNull;
    if (b != null) return (show.items[j].id, b);
  }
  return ('', identDefaultName(show, k));
}

/// The roles the neutral names give the places from position 2 on (Auracast 2..4, then the phones), in turn.
const _defaultRoles = [('dub', 'DUB'), ('ad', 'AD'), ('hoh', 'CLEAR'), ('easy', 'EASY'), ('kids', 'KIDS')];

/// ISO 639-2 codes whose name code is not their first two letters.
const _twoLetter = {
  'spa': 'ES', 'por': 'PT', 'tur': 'TR', 'bul': 'BG', 'ron': 'RO', 'rum': 'RO', 'srp': 'SR', 'hrv': 'HR', 'pol': 'PL',
  'ces': 'CS', 'cze': 'CS', 'nld': 'NL', 'dut': 'NL', 'swe': 'SV', 'dan': 'DA', 'fin': 'FI', 'zho': 'ZH', 'chi': 'ZH',
  'jpn': 'JA', 'kor': 'KO', 'sqi': 'SQ', 'alb': 'SQ', 'mkd': 'MK', 'mac': 'MK', 'slk': 'SK', 'slo': 'SK', 'lit': 'LT',
  'lav': 'LV', 'gle': 'GA', 'cat': 'CA', 'eus': 'EU', 'baq': 'EU', 'glg': 'GL', 'gre': 'EL', 'ger': 'DE', 'fre': 'FR',
};

/// 0.57.4 (R): the neutral name of place [k] (0 = position 1): the hall's language and a role in turn from position 2
/// ("EL - DUB", "EL - AD", "EL - CLEAR", "EL - EASY", "EL - KIDS", then again: [withUniqueNames] numbers a repeat).
Map<String, Object?> identDefaultName(Show show, int k) {
  final lang = hallLanguageOf(show);
  final code = _twoLetter[lang] ?? (lang.length >= 2 ? lang.substring(0, 2).toUpperCase() : 'UND');
  final (role, word) = _defaultRoles[(k <= 0 ? 0 : k - 1) % _defaultRoles.length];
  return {'name': '$code - $word', 'role': role, 'language': lang};
}

/// 0.57.4 (R): [names] made unique in order (case and spaces aside): a repeat gets " 2", " 3" ... (as "ORIG 2"), its
/// base cut so the name stays within [maxBytes] UTF-8 bytes.
List<String> withUniqueNames(List<String> names, {Iterable<String> taken = const [], int maxBytes = 32}) {
  String key(String n) => n.trim().toUpperCase().replaceAll(RegExp(r'\s+'), ' ');
  final used = {for (final t in taken) key(t)};
  final out = <String>[];
  for (final n in names) {
    var name = n.trim();
    for (var i = 2; used.contains(key(name)); i++) {
      final tail = ' $i';
      var base = n.trim();
      while (base.isNotEmpty && utf8Length('$base$tail') > maxBytes) {
        base = base.substring(0, base.length - 1).trimRight();
      }
      name = '$base$tail';
    }
    used.add(key(name));
    out.add(name);
  }
  return out;
}

int utf8Length(String s) => utf8.encode(s).length;

/// The idle places of item [index] of [show] whose film tracks record (this run's, the spoken version laid over) is
/// [raw]: places of its live mapping it does not use (a mono place; never the hall's pair), each named by
/// [identNameOf] (0.57.1 took only the places a later film uses). Empty when the film does not play its live mapping.
List<IdentPlace> identPlacesOf(Show show, int index, Object? raw) {
  final rec = FilmTracksRecord.fromJson(raw);
  final live = rec?.live;
  if (rec == null || !rec.playsLive || live == null || index < 0 || index >= show.items.length) return const [];
  final layout = live.usbLayout;
  final places = usbPlaces[layout];
  final card = _card(layout);
  if (places == null || card == null) return const [];
  final room = layoutPlaces(layout);
  final usedNow = {for (final b in rec.broadcasts) if (_own(b)) ..._usbs(b)};
  final out = <IdentPlace>[];
  for (var k = 0; k < places.length; k++) {
    final name = places[k];
    if (name.contains('+')) continue;
    final usb = card.indexOf(name) + 1;
    if (usb <= 0 || usedNow.contains(usb)) continue;
    final seg = _segment(live.graph, k);
    if (seg == null || !seg.contains('channelmap=map=0-$name:channel_layout=$name')) continue;
    final (id, b) = identNameOf(show, layout, usb, k, from: index + 1);
    out.add(IdentPlace(
      index: k,
      place: name,
      usb: usb,
      slot: k < positionNames.length ? positionNames[k] : 'V${k + 1}',
      auracast: k < room.auracast,
      laterId: id,
      later: b,
    ));
  }
  // 0.57.5: the names as [withIdents] sends them to the hub (the film's own broadcasts first, then the idents in place
  // order), so the voice, the log and the hub say the same
  final idle = {for (final p in out) p.usb};
  final kept = [
    for (final b in rec.broadcasts)
      if (!_usbs(b).any(idle.contains) && b['silent'] != true) '${b['name'] ?? ''}',
  ].where((n) => n.trim().isNotEmpty);
  return _named(out, kept);
}

/// [places] with the names [withUniqueNames] gives them after [taken].
List<IdentPlace> _named(List<IdentPlace> places, Iterable<String> taken) {
  final names = withUniqueNames([for (final p in places) p.rawName], taken: taken);
  return [for (final (j, p) in places.indexed) p.named(names[j])];
}

/// [path] as a value of an ffmpeg filter option inside mpv's `lavfi-complex` (quoted at the graph's level, its colons
/// and backslashes escaped at the option's level); null when it cannot be written so (a quote in the path).
String? lavfiPath(String path) {
  if (path.contains("'")) return null;
  final p = path.replaceAll(r'\', '/').replaceAll(':', r'\:');
  return "'$p'";
}

/// The chain of an ident on place [place] (`[a$k]`): [file] looped for ever by amovie, mono 48 kHz on its channel.
String identChain(int k, String place, String file) =>
    'amovie=filename=${lavfiPath(file)}:loop=0,aformat=sample_fmts=fltp:channel_layouts=mono,aresample=48000,'
    // 0.57.1: amovie's loop starts its timestamps at 0 again each time (measured 11-23): counted from the samples
    // instead, so a graph whose first input is an ident (the holding picture's) never goes back in time
    'asetpts=N/SR/TB,channelmap=map=0-$place:channel_layout=$place[a$k]';

/// [raw] with the idents of [places] ([files]: each place's ident file by [IdentPlace.key]; a place without one is left
/// as it was): the place's chain in the live graph replaced by the ident (what it read before is taken by `anullsink`,
/// so the graph stays whole), its broadcasts of the film (filled from INT, silent) replaced by the later film's one
/// (`how: ident`).
Map<String, Object?> withIdents(Map<Object?, Object?> raw, List<IdentPlace> places, Map<String, String> files) {
  final out = raw.cast<String, Object?>().map((k, v) => MapEntry(k, v));
  final live = (raw['live'] as Map).cast<String, Object?>().map((k, v) => MapEntry(k, v));
  var graph = '${live['lavfi_complex']}';
  final laid = <IdentPlace>[];
  for (final p in places) {
    final f = files[p.key];
    if (f == null || lavfiPath(f) == null) continue;
    final seg = _segment(graph, p.index);
    if (seg == null) continue;
    final inputs = RegExp(r'^((?:\[[^\]]+\])+)').firstMatch(seg)?.group(1);
    final chain = identChain(p.index, p.place, f);
    graph = graph.replaceFirst(seg, inputs == null ? chain : '${inputs}anullsink;$chain');
    laid.add(p);
  }
  if (laid.isEmpty) return out;
  live['lavfi_complex'] = graph;
  out['live'] = live;
  final usbs = {for (final p in laid) p.usb};
  // 0.57.4 (R): every name unique in the set: the film's own broadcasts first, then the idents in place order
  final kept = [
    for (final b in (raw['broadcasts'] is List ? raw['broadcasts'] as List : const []))
      if (b is Map && !_usbs(b.cast<String, Object?>()).any(usbs.contains) && b['silent'] != true) '${b['name'] ?? ''}',
  ].where((n) => n.trim().isNotEmpty);
  final names = withUniqueNames([for (final p in laid) p.name], taken: kept);
  out['broadcasts'] = [
    for (final b in (raw['broadcasts'] is List ? raw['broadcasts'] as List : const []))
      if (b is! Map || !_usbs(b.cast<String, Object?>()).any(usbs.contains)) b,
    for (final (j, p) in laid.indexed)
      {
        'slot': p.slot,
        'usb': [p.usb],
        'role': ?p.later['role'],
        'language': ?p.later['language'],
        'name': names[j],
        'program_info': ?p.programInfo,
        if (!p.auracast) 'auracast': false,
        if (p.later['phone'] != null) 'phone': p.later['phone'],
        'status': 'ok',
        'how': 'ident',
        'ident_for': p.laterId,
        'track_channels': 1,
      },
  ];
  return out;
}

/// The channel idents of this run: the show they follow, its setting, and the ident files made so far (by
/// [IdentPlace.key]). Its overlay lays them over each film's record ([identTracksOverlay]); off, or before a file is
/// made, nothing changes anywhere.
class ChannelIdents {
  ChannelIdents._();

  static final instance = ChannelIdents._();

  Show? _show;
  final _files = <String, String>{};
  (Show, String, Object?, Map<String, Object?>?)? _last;

  Show? get show => _show;

  /// The show the engine plays now (its items' order and records).
  set show(Show? s) {
    if (identical(s, _show)) return;
    _show = s;
    _last = null;
    _hook();
  }

  IdleChannels get setting => _show == null ? const IdleChannels(mode: IdleMode.off) : idleChannelsOf(_show!);

  Map<String, String> get files => Map.unmodifiable(_files);

  /// The ident file of the place [key] is ready.
  void ready(String key, String path) {
    _files[key] = path;
    _last = null;
    _hook();
  }

  void clear() {
    _files.clear();
    _show = null;
    _last = null;
    _hook();
  }

  /// The idle places of every item of the show now, and (0.57.3, P) every place between films: what the app makes files
  /// for.
  Map<String, IdentPlace> wanted() {
    final s = _show;
    if (s == null || !setting.on) return const {};
    final out = <String, IdentPlace>{};
    for (var i = 0; i < s.items.length; i++) {
      for (final p in identPlacesOf(s, i, filmTracksOverlay == null ? s.items[i].extra['film_tracks'] : filmTracksOverlay!(s.items[i], s.items[i].extra['film_tracks']))) {
        out.putIfAbsent(p.key, () => p);
      }
    }
    for (var from = 0; from <= s.items.length; from++) {
      for (final p in identPlacesBetween(s, from)?.places ?? const <IdentPlace>[]) {
        out.putIfAbsent(p.key, () => p);
      }
    }
    return out;
  }

  /// (only for a show on Inclusia's USB: a sound card or the hall output gets no idents)
  void _hook() =>
      identTracksOverlay = _show != null && _show!.audio.output == AudioOutput.hub && setting.on && _files.isNotEmpty ? _overlay : null;

  Object? _overlay(ShowItem item, Object? raw) {
    final s = _show;
    if (s == null || raw is! Map || raw['live'] is! Map) return raw;
    final last = _last;
    if (last != null && identical(last.$1, s) && last.$2 == item.id && identical(last.$3, raw)) return last.$4 ?? raw;
    final i = s.items.indexWhere((it) => it.id == item.id);
    Map<String, Object?>? made;
    if (i >= 0) {
      final places = identPlacesOf(s, i, raw);
      final ready = {
        for (final p in places)
          if (_files[p.key] != null && File(_files[p.key]!).existsSync()) p.key: _files[p.key]!,
      };
      if (ready.isNotEmpty) made = withIdents(raw, places, ready);
    }
    _last = (s, item.id, raw, made);
    return made ?? raw;
  }
}

/// Between films (the holding picture): 0.57.3 (P) every mono place of the layout (the first film from item [from] on
/// that plays its live mapping, else the show's own), each named by [identNameOf] (the next film's own places carry its
/// own names). Never the hall's pair; outside the hall layouts never position 1 (USB 1: the hall's line out may play
/// broadcast 1). Null when the layout has no mono places (pairs) or none is left.
({String layout, List<IdentPlace> places})? identPlacesBetween(Show show, int from) {
  String? layout;
  FilmTracksRecord? next;
  for (var j = from < 0 ? 0 : from; j < show.items.length && layout == null; j++) {
    final r = FilmTracksRecord.of(show.items[j]);
    if (r != null && r.playsLive && r.live != null) {
      layout = r.live!.usbLayout;
      next = r;
    }
  }
  layout ??= usbLayoutOf(show);
  // 0.57.5: after the last film the hub keeps that film's names: the idents numbered as in its set
  for (var j = math.min(from, show.items.length) - 1; j >= 0 && next == null; j--) {
    final r = FilmTracksRecord.of(show.items[j]);
    if (r != null && r.playsLive && r.live != null) {
      if (r.live!.usbLayout == layout) next = r;
      break;
    }
  }
  final places = usbPlaces[layout];
  final card = _card(layout);
  if (places == null || card == null) return null;
  final room = layoutPlaces(layout);
  final out = <IdentPlace>[];
  for (var k = 0; k < places.length; k++) {
    final name = places[k];
    if (name.contains('+') || (k == 0 && !isHallLayout(layout))) continue;
    final usb = card.indexOf(name) + 1;
    if (usb <= 0) continue;
    final (id, b) = identNameOf(show, layout, usb, k, from: from);
    out.add(IdentPlace(
      index: k,
      place: name,
      usb: usb,
      slot: k < positionNames.length ? positionNames[k] : 'V${k + 1}',
      auracast: k < room.auracast,
      laterId: id,
      later: b,
    ));
  }
  if (out.isEmpty) return null;
  // 0.57.5: unique as the next film's set on the hub: its own broadcasts keep their names, the idents numbered after them
  final own = [
    for (final b in next?.broadcasts ?? const <Map<String, Object?>>[])
      if (_own(b) && '${b['name'] ?? ''}'.trim().isNotEmpty) (usbs: _usbs(b).toSet(), name: '${b['name']}'),
  ];
  final idents = [for (final p in out) if (!own.any((o) => o.usbs.contains(p.usb))) p];
  final named = {for (final p in _named(idents, own.map((o) => o.name))) p.usb: p};
  return (layout: layout, places: [for (final p in out) named[p.usb] ?? p]);
}

/// The holding picture's sound between films: on [layout]'s places the idents of [places] ([files] by key; a place
/// without its file, or not in [places], silent), merged as a film's live graph ends (`[ao]`); null when none is ready.
String? holdingIdentGraph(String layout, List<IdentPlace> places, Map<String, String> files) {
  final names = usbPlaces[layout];
  if (names == null) return null;
  final byIndex = {for (final p in places) if (files[p.key] != null && lavfiPath(files[p.key]!) != null) p.index: p};
  if (byIndex.isEmpty) return null;
  final parts = <String>[];
  for (var k = 0; k < names.length; k++) {
    final p = byIndex[k];
    final n = names[k].split('+');
    // (as track_plan's buildGraph writes an empty place)
    parts.add(p != null
        ? identChain(k, names[k], files[p.key]!)
        : 'anullsrc=r=48000:cl=${n.length > 1 ? 'stereo' : 'mono'},'
            'channelmap=map=${[for (var i = 0; i < n.length; i++) '$i-${n[i]}'].join('|')}:channel_layout=${names[k]}[a$k]');
  }
  return '${parts.join(';')};${[for (var k = 0; k < names.length; k++) '[a$k]'].join()}amerge=inputs=${names.length}[ao]';
}

/// The holding picture's ident graph of [show] now (the next film from item [from]), or null: off, not on Inclusia's
/// USB, nothing later, or no ident file made yet.
String? holdingIdentsOf(Show show, int from) {
  final ci = ChannelIdents.instance;
  if (!identical(ci.show, show) || !ci.setting.on || show.audio.output != AudioOutput.hub || !holdingIdentsOnIn(show)) return null;
  final b = identPlacesBetween(show, from);
  if (b == null) return null;
  final ready = {
    for (final p in b.places)
      if (ci.files[p.key] != null && File(ci.files[p.key]!).existsSync()) p.key: ci.files[p.key]!,
  };
  return holdingIdentGraph(b.layout, b.places, ready);
}

/// The show file's keys (additions only; in `Show.extra`).
const idleChannelsKey = 'idle_channels';

/// 0.57.4 (T, our switch "Test sound on the holding picture"): a boolean at the top level, absent = on; false =
/// the holding picture silent, as 0.57.3 had it.
const holdingIdentsKey = 'holding_idents';

/// The show's switch [holdingIdentsKey].
bool holdingIdentsOnIn(Show show) => show.extra[holdingIdentsKey] != false;
const idleChannelsMusicKey = 'idle_channels_music';
const idleChannelsIntervalKey = 'idle_channels_interval_s';

/// The show's setting for idle places: idents unless the show says `"idle_channels": "off"`.
IdleChannels idleChannelsOf(Show show) {
  final m = IdleMode.of(show.extra[idleChannelsKey]) ?? IdleMode.ident;
  final music = show.extra[idleChannelsMusicKey];
  final every = show.extra[idleChannelsIntervalKey];
  return IdleChannels(
    mode: m,
    music: music is String && music.trim().isNotEmpty ? music.trim() : null,
    intervalS: every is num && every >= 10 && every <= 120 ? every.round() : IdleChannels.defaultIntervalS,
  );
}

/// The problems of the idle-channel keys in a show file's [root] (`idle_channels: ...`).
List<String> idleChannelsProblems(Map<String, Object?> root) => [
      if (root.containsKey(idleChannelsKey) && IdleMode.of(root[idleChannelsKey]) == null)
        '$idleChannelsKey: must be "ident" or "off"',
      if (root[idleChannelsMusicKey] != null && root[idleChannelsMusicKey] is! String) '$idleChannelsMusicKey: must be a folder',
      if (root[idleChannelsIntervalKey] != null &&
          (root[idleChannelsIntervalKey] is! num || (root[idleChannelsIntervalKey] as num) < 10 || (root[idleChannelsIntervalKey] as num) > 120))
        '$idleChannelsIntervalKey: must be a number of seconds, 10..120',
    ];
