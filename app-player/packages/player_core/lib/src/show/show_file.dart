// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Reading, checking and writing show files (the design notes of the player "The show file (version 1)").
library;

import 'dart:convert';
import 'dart:io';

import '../cues/cue.dart';
import '../holding/slide_config.dart';
import '../holding/slide_look.dart';
import '../idents/ident_plan.dart' show idleChannelsProblems;
import '../remote/osc_remote.dart';
import '../sound/sound_card.dart' show CardOutputConfig;
import '../subtitles/embedded.dart';
import '../subtitles/subtitles.dart';
import '../util/atomic_file.dart';
import '../venue/venue.dart';
import '../venue/venue_library.dart';
import 'show.dart';

/// A show file that cannot be used; [problems] name the field each, e.g.
/// `items[2].end_action: "stop" is not one of next, cue_next, hold, black, holding`.
class ShowFileException implements Exception {
  ShowFileException(this.problems, {this.path});

  final List<String> problems;
  final String? path;

  @override
  String toString() => '${path ?? 'show file'}: ${problems.join('; ')}';
}

class ShowFile {
  ShowFile._();

  static const _topKeys = {
    'format', 'version', 'title', 'projector', 'audio', 'kit', 'sync', 'schedule', 'holding_picture', //
    'blackout_keeps_sound', 'subtitle_style', 'items', 'cue_targets', 'holding_slide', 'mpv',
    'osc_in', 'layout', 'announcements', 'venue', 'slide_look',
  };
  static const _itemKeys = {
    'id', 'title', 'film', 'subtitles', 'in_s', 'out_s', 'end_action', 'start_at', 'start_mode', 'fps', 'aid', //
    'size', 'sha256', 'sub_bottom', 'sub_top', 'cues', 'kind', 'split', 'fade_in_s', 'fade_out_s',
  };

  /// The film keys an intermission item may not have (P11c).
  static const _filmOnlyKeys = [
    'film', 'subtitles', 'in_s', 'out_s', 'start_at', 'start_mode', 'sub_bottom', 'sub_top', 'cues', 'split', //
    'fade_in_s', 'fade_out_s',
  ];
  static final _idRe = RegExp(r'^[A-Za-z0-9_-]{1,40}$');

  /// 0.32.0 (P11x, ADR-0027): where a show's `venue` is looked up (the app sets the venue library at
  /// start); null = no venues (the show file's own settings; tests, tools). The venue's settings are
  /// read through ([VenueOverlay]): a show file is never rewritten with them.
  static VenueSource? venueSource;

  /// Reads the show file at [path]; relative paths in it are resolved against its folder.
  static Future<Show> load(String path, {VenueSource? venues}) async {
    final String text;
    try {
      text = await File(path).readAsString();
    } on FileSystemException catch (e) {
      throw ShowFileException(['cannot read the file: ${e.osError?.message ?? e.message}'], path: path);
    }
    try {
      // A byte-order mark (Notepad's "UTF-8 with BOM", PowerShell 5.1's Out-File) is not JSON.
      return parse(text.startsWith('﻿') ? text.substring(1) : text, baseDir: File(path).absolute.parent.path, venues: venues);
    } on ShowFileException catch (e) {
      throw ShowFileException(e.problems, path: path);
    }
  }

  /// Writes [show] to [path] atomically (a temporary file, then a rename).
  static Future<void> save(Show show, String path) => writeFileAtomic(path, encode(show));

  /// Changes only the keys [changes] of the item [id] in the file at [path] (what the operator
  /// edited: subtitle offsets, in and out points) and leaves everything else as it is: the app's
  /// own changes for this run (`--rehearsal`, the hub's card found by its USB ID) never reach the
  /// file. The result is checked before it is written (atomically).
  static Future<void> patchItem(String path, String id, Map<String, Object?> changes) async {
    final String text;
    try {
      text = await File(path).readAsString();
    } on FileSystemException catch (e) {
      throw ShowFileException(['cannot read the file: ${e.osError?.message ?? e.message}'], path: path);
    }
    final Object? root;
    try {
      root = jsonDecode(text.startsWith('\uFEFF') ? text.substring(1) : text);
    } on FormatException catch (e) {
      throw ShowFileException(['not JSON: ${e.message}'], path: path);
    }
    final items = root is Map<String, Object?> ? root['items'] : null;
    Map<String, Object?>? item;
    if (items is List<Object?>) {
      for (final it in items) {
        if (it is Map<String, Object?> && it['id'] == id) item = it;
      }
    }
    if (item == null) throw ShowFileException(['items: no item "$id" (was the file changed?)'], path: path);
    item.addAll(changes);
    final out = '${const JsonEncoder.withIndent('  ').convert(root)}\n';
    try {
      parse(out);
    } on ShowFileException catch (e) {
      throw ShowFileException(e.problems, path: path);
    }
    await writeFileAtomic(path, out);
  }

  /// Parses and checks [text]. Throws [ShowFileException] with every problem found.
  ///
  /// A show that names a venue (`"venue": "<id>"`, 0.32.0) gets the venue's hall settings where the
  /// file does not set them ([VenueOverlay]), from [venues] (default [venueSource]); a venue this
  /// laptop does not have leaves the show file's own settings ([ShowVenue.found] false).
  static Show parse(String text, {String? baseDir, VenueSource? venues}) {
    final Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException catch (e) {
      throw ShowFileException(['not JSON: ${e.message}${e.offset != null ? ' at character ${e.offset}' : ''}']);
    }
    final p = <String>[];
    if (decoded is! Map<String, Object?>) throw ShowFileException(['the file is not a JSON object']);
    var root = decoded;
    if (root['format'] != Show.format) {
      throw ShowFileException(['format: must be "${Show.format}" (is this a show file?)']);
    }
    final version = root['version'];
    if (version is! int || version < 1) {
      throw ShowFileException(['version: must be a whole number, 1 for this app']);
    }
    if (version > Show.version) {
      throw ShowFileException(['version: $version was made by a newer Show Player (this one reads 1 to ${Show.version})']);
    }

    // 0.32.0 (P11x): the venue first: its settings fill what the file does not set.
    ShowVenue? venue;
    final vid = root['venue'];
    if (vid != null) {
      if (vid is! String || !VenueFile.idRe.hasMatch(vid)) {
        p.add('venue: ${jsonEncode(vid)} must be a venue id (1-40 lowercase letters, digits, - or _) or null');
      } else {
        final src = venues ?? venueSource;
        final v = src?.venue(vid);
        if (v == null) {
          venue = ShowVenue(id: vid);
        } else {
          final (filled, from) = VenueOverlay.apply(root, v,
              pjlinkPassword: src!.secret(vid, 'pjlink_password'), venueDir: src.folder);
          root = filled;
          venue = ShowVenue(id: vid, venue: v, fromVenue: from);
        }
      }
    }

    final title = _string(root, 'title', p, 'title', def: '')!;
    final projector = _projector(root['projector'], p);
    final audio = _audio(root['audio'], p);
    final (kitUrl, kitAuto) = _kit(root['kit'], p);
    _names(root['names'], p);
    // 0.57.1 (I): the idle places' idents (checked only: kept in Show.extra)
    p.addAll(idleChannelsProblems(root));
    final sync = _sync(root['sync'], p);
    final schedule = _schedule(root['schedule'], p);
    final holding = _string(root, 'holding_picture', p, 'holding_picture', nullable: true, nonEmpty: true);
    final keepsSound = _bool(root, 'blackout_keeps_sound', p, 'blackout_keeps_sound', def: true);
    final subStyle = _subtitleStyle(root['subtitle_style'], p);
    final targets = CueRules.targets(root['cue_targets'], p);
    final slide = HoldingSlideConfig.parse(root['holding_slide'], p);
    // 0.44.0 (P12m): the festival's look on the player's own slides.
    final look = SlideLook.parse(root['slide_look'], p);
    // P7: the mpv to start when none is next to the app (the design notes of the player "Festival build").
    final mpv = _string(root, 'mpv', p, 'mpv', nullable: true, nonEmpty: true);
    // P8: the OSC input for remotes, and the operator screen's layout for this show.
    final oscIn = OscInConfig.parse(root['osc_in'], p);
    final layout = _string(root, 'layout', p, 'layout', nullable: true, nonEmpty: true);
    if (layout != null && !Show.layouts.contains(layout)) p.add('layout: "$layout" is not one of ${Show.layouts.join(', ')}');
    // 0.21.0 (P11j): the automatic announcements.
    final announcements = _announcements(root['announcements'], p);

    final items = <ShowItem>[];
    final rawItems = root['items'] ?? const <Object?>[];
    if (rawItems is! List<Object?>) {
      p.add('items: must be a list');
    } else {
      final ids = <String>{};
      for (var i = 0; i < rawItems.length; i++) {
        final item = _item(rawItems[i], 'items[$i]', p, targets);
        if (item == null) continue;
        if (!ids.add(item.id)) p.add('items[$i].id: "${item.id}" is used twice');
        items.add(item);
      }
    }
    if (p.isNotEmpty) throw ShowFileException(p);
    return Show(
      title: title,
      projector: projector,
      audio: audio,
      kitUrl: kitUrl,
      kitAuto: kitAuto,
      sync: sync,
      schedule: schedule,
      holdingPicture: holding,
      blackoutKeepsSound: keepsSound,
      subtitleStyle: subStyle,
      items: items,
      baseDir: baseDir,
      cueTargets: targets,
      holdingSlide: slide,
      mpv: mpv,
      oscIn: oscIn,
      layout: layout,
      announcements: announcements,
      venue: venue,
      slideLook: look,
      extra: _extra(root, _topKeys),
    );
  }

  /// The file's text: JSON, two-space indents, keys in the documented order, unknown keys kept.
  static String encode(Show s) => encodeRaw(encodeRoot(s));

  /// 0.57.5: the file's JSON as a map (what [encode] writes; live_edit.dart compares two).
  static Map<String, Object?> encodeRoot(Show s) {
    final root = <String, Object?>{
      'format': Show.format,
      'version': Show.fileVersion(s.items),
      'title': s.title,
      if (s.venue != null) 'venue': s.venue!.id,
      'projector': {
        ...s.projector.extra,
        'screen': s.projector.screen,
        'fullscreen': s.projector.fullscreen,
        if (s.projector.pjlink != null) 'pjlink': s.projector.pjlink!.toJson(),
      },
      'audio': {
        ...s.audio.extra,
        // (0.43.0: a show the app chose an output for is written as its file had it)
        'output': s.audio.fileOutput.json,
        'device': s.audio.from == null ? s.audio.device : null,
        'channels': s.audio.fileChannels ?? s.audio.channels,
      },
      // 0.49.0 (P15, item 25): auto stays auto (the address found is the player's, never the file's)
      'kit': {'url': s.kitAuto ? 'auto' : s.kitUrl?.toString()},
      'sync': {
        ...s.sync.extra,
        'presentation_ms': s.sync.presentationMs,
        'projector_lag_ms': s.sync.projectorLagMs,
      },
      'schedule': {
        ...s.schedule.extra,
        'date': s.schedule.date?.toString(),
        'time_zone': ScheduleConfig.timeZone,
        'arm_min': s.schedule.armMin,
      },
      'holding_picture': s.holdingPicture,
      if (s.holdingSlide != null) 'holding_slide': s.holdingSlide!.toJson(),
      // (0.44.0: written only when the show has a look, so older shows' files stay as they were)
      if (s.slideLook != null) 'slide_look': s.slideLook!.toJson(),
      'blackout_keeps_sound': s.blackoutKeepsSound,
      if (!s.subtitleStyle.isDefault) 'subtitle_style': s.subtitleStyle.toJson(),
      if (s.cueTargets.isNotEmpty) 'cue_targets': encodeTargets(s.cueTargets),
      if (s.mpv != null) 'mpv': s.mpv,
      if (s.oscIn != null) 'osc_in': s.oscIn!.toJson(),
      if (s.layout != null) 'layout': s.layout,
      // (0.21.0: written only when the show turns one on, so older shows' files stay as they were)
      if (s.announcements.any || s.announcements.extra.isNotEmpty) 'announcements': s.announcements.toJson(),
      'items':[for (final it in s.items) encodeItem(it)],
      ...s.extra,
    };
    return root;
  }

  /// One item as the file has it (keys in the documented order, unknown keys kept).
  static Map<String, Object?> encodeItem(ShowItem it) => it.isIntermission
      ? {
          'id': it.id,
          'kind': it.kind.json,
          'title': it.title,
          'intermission': (it.intermission ?? const IntermissionConfig()).toJson(),
          ...it.extra,
        }
      : {
        'id': it.id,
        'title': it.title,
        'film': it.film,
        'subtitles': [...it.subtitles],
        'in_s': it.inS,
        'out_s': it.outS,
        'end_action': it.endAction.json,
        'start_at': it.startAt?.toString(),
        if (it.startMode != StartMode.go) 'start_mode': it.startMode.json,
        if (it.fps != null) 'fps': it.fps,
        if (it.aid != 1) 'aid': it.aid,
        if (it.size != null) 'size': it.size,
        if (it.sha256 != null) 'sha256': it.sha256,
        if (it.subtitles.isNotEmpty || it.subBottom != SubTrack.none) 'sub_bottom': it.subBottom.toJson(),
        if (it.subtitles.isNotEmpty || it.subTop != SubTrack.none) 'sub_top': it.subTop.toJson(),
        if (it.cues.isNotEmpty) 'cues': [for (final c in it.cues) c.json],
        if (it.fadeInS > 0) 'fade_in_s': it.fadeInS,
        if (it.fadeOutS > 0) 'fade_out_s': it.fadeOutS,
        if (it.split != null) 'split': it.split!.toJson(),
        ...it.extra,
      };

  /// The text of a show file's JSON: two-space indents, a newline at the end.
  static String encodeRaw(Map<String, Object?> root) => '${const JsonEncoder.withIndent('  ').convert(root)}\n';

  /// The show file at [path] as JSON, unchanged (a byte-order mark skipped): for edits that must
  /// keep every key and its order (the playlist editor, P3b).
  static Map<String, Object?> readRawSync(String path) {
    final String text;
    try {
      text = File(path).readAsStringSync();
    } on FileSystemException catch (e) {
      throw ShowFileException(['cannot read the file: ${e.osError?.message ?? e.message}'], path: path);
    }
    final Object? root;
    try {
      root = jsonDecode(text.startsWith('﻿') ? text.substring(1) : text);
    } on FormatException catch (e) {
      throw ShowFileException(['not JSON: ${e.message}'], path: path);
    }
    if (root is! Map<String, Object?>) throw ShowFileException(['the file is not a JSON object'], path: path);
    return root;
  }

  /// The problems of one item in its JSON form, checked with the loader's rules, each named by its
  /// field without the `items[i].` part (`start_at: "25:00" must be a time ...`). Empty = fine.
  static List<String> itemProblems(Map<String, Object?> item, {Map<String, CueTarget> cueTargets = const {}}) {
    try {
      parse(jsonEncode({
        'format': Show.format,
        'version': Show.version,
        if (cueTargets.isNotEmpty) 'cue_targets': encodeTargets(cueTargets),
        'items': [item],
      }));
      return const [];
    } on ShowFileException catch (e) {
      return [for (final p in e.problems) p.replaceFirst(RegExp(r'^items\[0\]\.?'), '')];
    }
  }

  /// The problems of the show's own settings in [root] (everything but the items), checked with the
  /// loader's rules (`sync.presentation_ms: 3000 must be a whole number 0..2000`). Empty = fine.
  static List<String> settingsProblems(Map<String, Object?> root) {
    try {
      parse(jsonEncode({...root, 'items': const <Object?>[]}));
      return const [];
    } on ShowFileException catch (e) {
      return e.problems;
    }
  }

  // ---- parts ------------------------------------------------------------------------------------

  /// 0.27.0 (P11s, ADR-0022): the names' settings (`names`): `venue` (the Broadcast Names' first word,
  /// at most 64 characters; written in Latin letters on the hub) and `festival_language` (ISO 639-2/T).
  /// Checked only: the show keeps them as they are (Show.extra).
  static void _names(Object? v, List<String> p) {
    if (v == null) return;
    if (v is! Map<String, Object?>) {
      p.add('names: must be an object');
      return;
    }
    final venue = v['venue'];
    if (venue != null && (venue is! String || venue.length > 64)) p.add('names.venue: must be a text of at most 64 characters');
    final fl = v['festival_language'];
    if (fl != null && (fl is! String || !RegExp(r'^[a-z]{3}$').hasMatch(fl))) {
      p.add('names.festival_language: must be a language code of three letters (ISO 639-2, e.g. ell, eng)');
    }
  }

  static AnnouncementsConfig _announcements(Object? v, List<String> p) {
    if (v == null) return const AnnouncementsConfig();
    if (v is! Map<String, Object?>) {
      p.add('announcements: must be an object');
      return const AnnouncementsConfig();
    }
    return AnnouncementsConfig(
      beforeStart: _bool(v, 'before_start', p, 'announcements.before_start', def: false),
      intermission: _bool(v, 'intermission', p, 'announcements.intermission', def: false),
      end: _bool(v, 'end', p, 'announcements.end', def: false),
      extra: _extra(v, {'before_start', 'intermission', 'end'}),
    );
  }

  static ProjectorConfig _projector(Object? v, List<String> p) {
    if (v == null) return const ProjectorConfig();
    if (v is! Map<String, Object?>) {
      p.add('projector: must be an object');
      return const ProjectorConfig();
    }
    final screen = _int(v, 'screen', p, 'projector.screen', min: 0, max: 32, nullable: true);
    final fs = _bool(v, 'fullscreen', p, 'projector.fullscreen', def: true);
    final pjlink = _pjlink(v['pjlink'], p);
    return ProjectorConfig(screen: screen, fullscreen: fs, pjlink: pjlink, extra: _extra(v, {'screen', 'fullscreen', 'pjlink'}));
  }

  static final _hostRe = RegExp(r'^[A-Za-z0-9.:\[\]_-]{1,253}$');

  /// `projector.pjlink` (P6): the projector's PJLink address and password.
  static PjlinkConfig? _pjlink(Object? v, List<String> p) {
    if (v == null) return null;
    if (v is! Map<String, Object?>) {
      p.add('projector.pjlink: must be an object or null');
      return null;
    }
    final n = p.length;
    final host = _string(v, 'host', p, 'projector.pjlink.host', nonEmpty: true);
    if (host == null && v['host'] == null) p.add("projector.pjlink.host: missing (the projector's IP address or name)");
    if (host != null && !_hostRe.hasMatch(host)) {
      p.add('projector.pjlink.host: ${jsonEncode(host)} must be an IP address or a name, without spaces or a port');
    }
    final port = _int(v, 'port', p, 'projector.pjlink.port', min: 1, max: 65535, def: PjlinkConfig.defaultPort)!;
    // The value itself is never repeated in a problem: it is a password.
    final pw = v['password'];
    String? password;
    if (pw is String && pw.isNotEmpty && pw.length <= 32 && pw.codeUnits.every((c) => c >= 0x21 && c <= 0x7e)) {
      password = pw;
    } else if (pw != null) {
      p.add("projector.pjlink.password: must be text of 1..32 plain characters (letters, digits, signs, no spaces; PJLink's "
          'limit) or null for none');
    }
    final power = _bool(v, 'power_on_at_arm', p, 'projector.pjlink.power_on_at_arm', def: false);
    final timeout = _int(v, 'timeout_ms', p, 'projector.pjlink.timeout_ms', min: 500, max: 30000, def: 5000)!;
    final poll = _int(v, 'poll_s', p, 'projector.pjlink.poll_s', min: 2, max: 300, def: 10)!;
    if (p.length > n || host == null) return null;
    return PjlinkConfig(
      host: host,
      port: port,
      password: password,
      powerOnAtArm: power,
      timeoutMs: timeout,
      pollS: poll,
      extra: _extra(v, {'host', 'port', 'password', 'power_on_at_arm', 'timeout_ms', 'poll_s'}),
    );
  }

  static AudioConfig _audio(Object? v, List<String> p) {
    if (v == null) return const AudioConfig();
    if (v is! Map<String, Object?>) {
      p.add('audio: must be an object');
      return const AudioConfig();
    }
    var output = AudioOutput.hub;
    final o = v['output'];
    if (o != null) {
      final parsed = o is String ? AudioOutput.fromJson(o) : null;
      if (parsed == null) {
        p.add('audio.output: ${jsonEncode(o)} is not one of auto, hub, hall, laptop, card, null');
      } else {
        output = parsed;
      }
    }
    final device = _string(v, 'device', p, 'audio.device', nullable: true, nonEmpty: true);
    // 0.42.1: the laptop output's name (kept in `extra`, written back as it was)
    _string(v, AudioConfig.laptopOutputKey, p, 'audio.${AudioConfig.laptopOutputKey}', nullable: true, nonEmpty: true);
    // 0.43.0: the hall output's name (absent: Windows' default output)
    _string(v, AudioConfig.hallOutputKey, p, 'audio.${AudioConfig.hallOutputKey}', nullable: true, nonEmpty: true);
    // 0.49.0 (P15, item 33): the multichannel sound card (kept in `extra`, written back as it was)
    CardOutputConfig.fromJson(v[CardOutputConfig.key], p);
    final ch = v['channels'] ?? 4;
    var channels = 4;
    if (ch != 4 && ch != 8 && ch != 16) {
      p.add('audio.channels: ${jsonEncode(ch)} must be 4 (quad), 8 (7.1) or 16 (the 24-bit card)');
    } else {
      channels = ch as int;
    }
    return AudioConfig(
        output: output, device: device, channels: channels, extra: _extra(v, {'output', 'device', 'channels'}));
  }

  /// `kit.url`: an http:// address, or 0.49.0's `auto` (item 25: the player finds Inclusia by itself).
  static (Uri?, bool) _kit(Object? v, List<String> p) {
    if (v == null) return (null, false);
    if (v is! Map<String, Object?>) {
      p.add('kit: must be an object');
      return (null, false);
    }
    final s = _string(v, 'url', p, 'kit.url', nullable: true, nonEmpty: true);
    if (s == null) return (null, false);
    if (s.trim().toLowerCase() == 'auto') return (null, true);
    final u = Uri.tryParse(s);
    if (u == null || u.scheme != 'http' || u.host.isEmpty) {
      p.add('kit.url: "$s" must be auto or an http:// address such as http://127.0.0.1:8810');
      return (null, false);
    }
    return (u, false);
  }

  static SyncConfig _sync(Object? v, List<String> p) {
    if (v == null) return const SyncConfig();
    if (v is! Map<String, Object?>) {
      p.add('sync: must be an object');
      return const SyncConfig();
    }
    return SyncConfig(
      presentationMs: _int(v, 'presentation_ms', p, 'sync.presentation_ms', min: 0, max: 2000, def: 0)!,
      projectorLagMs: _int(v, 'projector_lag_ms', p, 'sync.projector_lag_ms', min: 0, max: 500, def: 0)!,
      extra: _extra(v, {'presentation_ms', 'projector_lag_ms'}),
    );
  }

  static ScheduleConfig _schedule(Object? v, List<String> p) {
    if (v == null) return const ScheduleConfig();
    if (v is! Map<String, Object?>) {
      p.add('schedule: must be an object');
      return const ScheduleConfig();
    }
    ShowDate? date;
    final d = v['date'];
    if (d != null) {
      date = d is String ? ShowDate.tryParse(d) : null;
      if (date == null) p.add('schedule.date: ${jsonEncode(d)} must be a date "YYYY-MM-DD" or null');
    }
    final tz = v['time_zone'];
    if (tz != null && tz != ScheduleConfig.timeZone) {
      p.add('schedule.time_zone: ${jsonEncode(tz)} is not known; this app knows "${ScheduleConfig.timeZone}"');
    }
    return ScheduleConfig(
      date: date,
      armMin: _int(v, 'arm_min', p, 'schedule.arm_min', min: 1, max: 120, def: 15)!,
      extra: _extra(v, {'date', 'time_zone', 'arm_min'}),
    );
  }

  /// The show's cue targets as the file has them (P4).
  static Map<String, Object?> encodeTargets(Map<String, CueTarget> t) => {
        for (final e in t.entries) e.key: {...e.value.extra, 'address': e.value.address, 'port': e.value.port},
      };

  static ShowItem? _item(Object? v, String at, List<String> p, Map<String, CueTarget> targets) {
    if (v is! Map<String, Object?>) {
      p.add('$at: must be an object');
      return null;
    }
    final before = p.length;
    final id = _string(v, 'id', p, '$at.id', nullable: true);
    if (id == null) {
      p.add('$at.id: missing (letters, digits, _ and -, up to 40)');
    } else if (!_idRe.hasMatch(id)) {
      p.add('$at.id: "$id" must be 1-40 letters, digits, _ or -');
    }
    // P11c: an item is a film (no `kind`) or an intermission.
    var kind = ItemKind.film;
    final k = v['kind'];
    if (k != null) {
      final parsed = k is String ? ItemKind.fromJson(k) : null;
      if (parsed == null) {
        p.add('$at.kind: ${jsonEncode(k)} is not one of film, intermission');
      } else {
        kind = parsed;
      }
    }
    if (kind == ItemKind.intermission) return _intermissionItem(v, at, id, p, before);
    final film = _string(v, 'film', p, '$at.film', nonEmpty: true);
    if (film == null && !p.any((e) => e.startsWith('$at.film'))) p.add('$at.film: missing (the film file)');
    final title = _string(v, 'title', p, '$at.title', def: '')!;
    final subs = <String>[];
    final rs = v['subtitles'];
    if (rs != null) {
      if (rs is! List<Object?>) {
        p.add('$at.subtitles: must be a list of files');
      } else {
        for (var i = 0; i < rs.length; i++) {
          final s = rs[i];
          if (s is String && s.isNotEmpty) {
            subs.add(s);
          } else {
            p.add('$at.subtitles[$i]: must be a file name');
          }
        }
      }
    }
    final inS = _num(v, 'in_s', p, '$at.in_s');
    final outS = _num(v, 'out_s', p, '$at.out_s');
    if (inS != null && outS != null && outS <= inS) p.add('$at.out_s: $outS must be after in_s $inS');
    var end = EndAction.holding;
    final e = v['end_action'];
    if (e != null) {
      final parsed = e is String ? EndAction.fromJson(e) : null;
      if (parsed == null) {
        p.add('$at.end_action: ${jsonEncode(e)} is not one of ${EndAction.values.map((a) => a.json).join(', ')}');
      } else {
        end = parsed;
      }
    }
    ClockTime? startAt;
    final sa = v['start_at'];
    if (sa != null) {
      startAt = sa is String ? ClockTime.tryParse(sa) : null;
      if (startAt == null) p.add('$at.start_at: ${jsonEncode(sa)} must be a time "HH:MM" or "HH:MM:SS" (24 h)');
    }
    var mode = StartMode.go;
    final sm = v['start_mode'];
    if (sm != null) {
      final parsed = sm is String ? StartMode.fromJson(sm) : null;
      if (parsed == null) {
        p.add('$at.start_mode: ${jsonEncode(sm)} is not one of go, auto');
      } else {
        mode = parsed;
      }
    }
    final fps = _num(v, 'fps', p, '$at.fps');
    if (fps != null && (fps < 1 || fps > 240)) p.add('$at.fps: $fps must be 1..240');
    final aid = _int(v, 'aid', p, '$at.aid', min: 1, max: 99, def: 1)!;
    final size = v['size'];
    if (size != null && (size is! int || size < 0)) p.add('$at.size: ${jsonEncode(size)} must be the size of the film in bytes');
    final sha = v['sha256'];
    if (sha != null && (sha is! String || !RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(sha))) {
      p.add('$at.sha256: must be 64 hexadecimal digits (the SHA-256 of the film)');
    }
    final subBottom = _subTrack(v, 'sub_bottom', '$at.sub_bottom', subs.length, p);
    final subTop = _subTrack(v, 'sub_top', '$at.sub_top', subs.length, p);
    final eb = subBottom?.embedded, et = subTop?.embedded;
    if (eb != null && et != null && eb.index == et.index) {
      p.add('$at.sub_top.embedded: the same film track as sub_bottom (#${eb.index + 1}); mpv shows a track once');
    }
    final cues = CueRules.cues(v['cues'], at, targets, startAt != null, p);
    final fadeIn = _fade(v, 'fade_in_s', '$at.fade_in_s', p);
    final fadeOut = _fade(v, 'fade_out_s', '$at.fade_out_s', p);
    final split = _split(v['split'], '$at.split', p, inS);
    if (p.length != before) return null;
    return ShowItem(
      id: id!,
      film: film!,
      split: split,
      fadeInS: fadeIn,
      fadeOutS: fadeOut,
      title: title,
      subtitles: subs,
      inS: inS,
      outS: outS,
      endAction: end,
      startAt: startAt,
      startMode: mode,
      fps: fps,
      aid: aid,
      size: size as int?,
      sha256: (sha as String?)?.toLowerCase(),
      subBottom: subBottom,
      subTop: subTop ?? SubTrack.none,
      cues: cues,
      extra: _extra(v, _itemKeys),
    );
  }

  /// The longest fade in or out (s).
  static const maxFadeS = 10.0;

  /// `fade_in_s` / `fade_out_s` (P11c): 0..10 s; absent or 0 = none.
  static double _fade(Map<String, Object?> item, String key, String at, List<String> p) {
    final f = item[key];
    if (f == null) return 0;
    if (f is! num || f.isNaN || f < 0 || f > maxFadeS) {
      p.add('$at: ${jsonEncode(f)} must be a number of seconds, 0..${maxFadeS.toStringAsFixed(0)}');
      return 0;
    }
    return f.toDouble();
  }

  static final _groupRe = RegExp(r'^[A-Za-z0-9_-]{1,40}$');

  /// `split` (P11c): {"group", "part", "of", "title", "cut_s"}; the parts after the first need
  /// `cut_s`, and their in point is at or before it (the overlap).
  static SplitInfo? _split(Object? v, String at, List<String> p, double? inS) {
    if (v == null) return null;
    if (v is! Map<String, Object?>) {
      p.add('$at: must be an object {"group", "part", "of", "title", "cut_s"} or null');
      return null;
    }
    final before = p.length;
    final group = v['group'];
    if (group is! String || !_groupRe.hasMatch(group)) {
      p.add('$at.group: ${jsonEncode(group)} must be the id of the film before the split (1-40 letters, digits, _ or -)');
    }
    final of = _int(v, 'of', p, '$at.of', min: 2, max: 20);
    if (of == null && v['of'] == null) p.add('$at.of: missing (how many parts, 2..20)');
    final part = _int(v, 'part', p, '$at.part', min: 1, max: 20);
    if (part == null && v['part'] == null) p.add("$at.part: missing (this part's number, 1..of)");
    if (part != null && of != null && part > of) p.add('$at.part: $part must be 1..$of');
    final title = _string(v, 'title', p, '$at.title', def: '')!;
    final cut = _num(v, 'cut_s', p, '$at.cut_s');
    if (part != null && part > 1 && cut == null && v['cut_s'] == null) {
      p.add('$at.cut_s: missing (where the film was cut, in seconds)');
    }
    if (cut != null && inS != null && inS > cut) p.add('$at.cut_s: $cut must not be before in_s $inS');
    if (p.length != before) return null;
    return SplitInfo(
      group: group! as String,
      part: part!,
      of: of!,
      title: title,
      cutS: cut,
      extra: _extra(v, {'group', 'part', 'of', 'title', 'cut_s'}),
    );
  }

  /// An intermission item (P11c): `id`, `kind`, `title` and `intermission`
  /// {"length_s", "end", "music", "music_volume"}; a film's keys are refused.
  static ShowItem? _intermissionItem(Map<String, Object?> v, String at, String? id, List<String> p, int before) {
    for (final key in _filmOnlyKeys) {
      if (v[key] != null) p.add('$at.$key: an intermission has no $key (it is not a film)');
    }
    final title = _string(v, 'title', p, '$at.title', def: '')!;
    final c = v['intermission'];
    var config = const IntermissionConfig();
    if (c != null && c is! Map<String, Object?>) {
      p.add('$at.intermission: must be an object {"length_s", "end", "music", "music_volume"}');
    } else if (c is Map<String, Object?>) {
      final n = p.length;
      // 0.33.0 (P11y): a pre-show template's entry may be shorter (a 20 s sponsor slide).
      final fromTemplate = v['from_template'] != null;
      final len = _int(c, 'length_s', p, '$at.intermission.length_s',
          min: fromTemplate ? IntermissionConfig.minTemplateLengthS : IntermissionConfig.minLengthS,
          max: IntermissionConfig.maxLengthS,
          def: IntermissionConfig.defaultLengthS)!;
      for (final k in ['picture', 'prompt', 'announce']) {
        _string(c, k, p, '$at.intermission.$k', nullable: true, nonEmpty: true);
      }
      final until = c['until'];
      if (until != null && (until is! String || ClockTime.tryParse(until) == null)) {
        p.add('$at.intermission.until: ${jsonEncode(until)} must be a time "HH:MM" or "HH:MM:SS" (24 h, Athens) or null');
      }
      var end = IntermissionEnd.go;
      final e = c['end'];
      if (e != null) {
        final parsed = e is String ? IntermissionEnd.fromJson(e) : null;
        if (parsed == null) {
          p.add('$at.intermission.end: ${jsonEncode(e)} is not one of go, auto');
        } else {
          end = parsed;
        }
      }
      final music = _string(c, 'music', p, '$at.intermission.music', nullable: true, nonEmpty: true);
      final vol = _int(c, 'music_volume', p, '$at.intermission.music_volume',
          min: 1, max: 100, def: IntermissionConfig.defaultMusicVolume)!;
      if (p.length == n) {
        config = IntermissionConfig(
            lengthS: len, end: end, music: music, musicVolume: vol, extra: _extra(c, {'length_s', 'end', 'music', 'music_volume'}));
      }
    }
    if (p.length != before) return null;
    return ShowItem(
      id: id!,
      film: '',
      kind: ItemKind.intermission,
      title: title,
      intermission: config,
      extra: _extra(v, {'id', 'kind', 'title', 'intermission', ..._filmOnlyKeys, 'end_action'}),
    );
  }

  /// `sub_bottom` / `sub_top`: absent = the default (a null result), null = no track.
  static SubTrack? _subTrack(Map<String, Object?> item, String key, String at, int files, List<String> p) {
    if (!item.containsKey(key)) return null;
    final v = item[key];
    if (v == null) return SubTrack.none;
    if (v is! Map<String, Object?>) {
      p.add('$at: must be an object {"file", "embedded", "delay_s", "on"} or null');
      return null;
    }
    int? file;
    final f = v['file'];
    if (f != null) {
      if (f is! int || f < 0 || f >= files) {
        p.add('$at.file: ${jsonEncode(f)} must be the number of a file in subtitles '
            '(${files == 0 ? 'there is none' : '0..${files - 1}'}) or null');
      } else {
        file = f;
      }
    }
    var delay = 0.0;
    final d = v['delay_s'];
    if (d != null) {
      if (d is! num || d.isNaN || d.abs() > 600) {
        p.add('$at.delay_s: ${jsonEncode(d)} must be a number of seconds, -600..600');
      } else {
        delay = d.toDouble();
      }
    }
    final on = _bool(v, 'on', p, '$at.on', def: true);
    EmbeddedSub? embedded;
    var none = false;
    final e = v['embedded'];
    if (e == 'none') {
      none = true;
      if (f != null) p.add('$at.embedded: "none" (no subtitles) with a file: choose one of them');
    } else if (e is Map<String, Object?>) {
      embedded = _embedded(e, '$at.embedded', p);
      if (f != null) p.add('$at: a file or a track of the film, not both');
    } else if (e != null) {
      p.add('$at.embedded: ${jsonEncode(e)} must be a track of the film {"index", "lang", "title", ...}, "none" or null');
    }
    // 0.57.0 (G): the film's own look for this track, only the keys the operator changed
    final st = v['style'];
    SubLook? style;
    if (st is Map<String, Object?>) {
      style = _subLook(st, '$at.style', p);
    } else if (st != null) {
      p.add('$at.style: must be an object {"size", "margin", "color"} or null');
    }
    return SubTrack(
      file: file,
      embedded: embedded,
      explicitNone: none,
      delayS: delay,
      on: on,
      style: style == null || style.isEmpty ? null : style,
      extra: _extra(v, {'file', 'embedded', 'delay_s', 'on', 'style'}),
    );
  }

  /// 0.57.0 (G): a track's own look in an item (`sub_bottom.style`, `sub_top.style`): size 20..120, margin 0..400,
  /// color "#RRGGBB", each optional (the show's `subtitle_style` for the rest).
  static SubLook? _subLook(Map<String, Object?> v, String at, List<String> p) {
    double? range(String key, double lo, double hi) {
      final x = v[key];
      if (x == null) return null;
      if (x is! num || x < lo || x > hi) {
        p.add('$at.$key: ${jsonEncode(x)} must be a number ${lo.toStringAsFixed(0)}..${hi.toStringAsFixed(0)}');
        return null;
      }
      return x.toDouble();
    }

    String? color;
    final c = v['color'];
    if (c != null) {
      if (c is! String || !RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(c)) {
        p.add('$at.color: ${jsonEncode(c)} must be a colour "#RRGGBB"');
      } else {
        color = c.toUpperCase();
      }
    }
    return SubLook(
      size: range('size', 20, 120),
      margin: range('margin', 0, 400),
      color: color,
      extra: _extra(v, {'size', 'margin', 'color'}),
    );
  }

  /// `embedded` (P10): `index` (0 = the film's first subtitle track) and its `lang` and `title` are
  /// the key; `codec` and mpv's `id` are hints.
  static EmbeddedSub? _embedded(Map<String, Object?> e, String at, List<String> p) {
    final before = p.length;
    final index = e['index'];
    if (index is! int || index < 0 || index > 99) {
      p.add('$at.index: ${jsonEncode(index)} must be the place of the track among the film\'s subtitle tracks, 0..99');
    }
    final lang = _string(e, 'lang', p, '$at.lang', nullable: true);
    final title = _string(e, 'title', p, '$at.title', nullable: true);
    final codec = _string(e, 'codec', p, '$at.codec', nullable: true);
    final id = _int(e, 'id', p, '$at.id', min: 1, max: 9999, nullable: true);
    if (p.length != before) return null;
    return EmbeddedSub(
      index: index as int,
      lang: lang,
      title: title,
      codec: codec,
      id: id,
      extra: _extra(e, {'index', 'lang', 'title', 'codec', 'id'}),
    );
  }

  static SubtitleStyles _subtitleStyle(Object? v, List<String> p) {
    if (v == null) return const SubtitleStyles();
    if (v is! Map<String, Object?>) {
      p.add('subtitle_style: must be an object {"bottom", "top"}');
      return const SubtitleStyles();
    }
    return SubtitleStyles(
      bottom: _subStyle(v['bottom'], 'subtitle_style.bottom', SubStyle.bottomDefault, p),
      top: _subStyle(v['top'], 'subtitle_style.top', SubStyle.topDefault, p),
      extra: _extra(v, {'bottom', 'top'}),
    );
  }

  static SubStyle _subStyle(Object? v, String at, SubStyle def, List<String> p) {
    if (v == null) return def;
    if (v is! Map<String, Object?>) {
      p.add('$at: must be an object');
      return def;
    }
    double range(String key, double lo, double hi, double d) {
      final x = v[key];
      if (x == null) return d;
      if (x is! num || x < lo || x > hi) {
        p.add('$at.$key: ${jsonEncode(x)} must be a number ${lo.toStringAsFixed(0)}..${hi.toStringAsFixed(0)}');
        return d;
      }
      return x.toDouble();
    }

    var color = _string(v, 'color', p, '$at.color', def: def.color)!;
    if (!RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(color)) {
      p.add('$at.color: "$color" must be a colour "#RRGGBB"');
      color = def.color;
    }
    return SubStyle(
      font: _string(v, 'font', p, '$at.font', def: def.font, nonEmpty: true)!,
      size: range('size', 20, 120, def.size),
      color: color.toUpperCase(),
      outline: range('outline', 0, 10, def.outline),
      box: _bool(v, 'box', p, '$at.box', def: def.box),
      margin: range('margin', 0, 400, def.margin),
      extra: _extra(v, {'font', 'size', 'color', 'outline', 'box', 'margin'}),
    );
  }

  // ---- field helpers: each adds one problem naming [at] --------------------------------------------

  static Map<String, Object?> _extra(Map<String, Object?> m, Set<String> known) =>
      {for (final e in m.entries) if (!known.contains(e.key)) e.key: e.value};

  static String? _string(Map<String, Object?> m, String key, List<String> p, String at,
      {String? def, bool nullable = false, bool nonEmpty = false}) {
    final v = m[key];
    if (v == null) return def;
    if (v is! String) {
      p.add('$at: ${jsonEncode(v)} must be text${nullable ? ' or null' : ''}');
      return def;
    }
    if (nonEmpty && v.isEmpty) {
      p.add('$at: must not be empty${nullable ? ' (use null for none)' : ''}');
      return def;
    }
    return v;
  }

  static bool _bool(Map<String, Object?> m, String key, List<String> p, String at, {required bool def}) {
    final v = m[key];
    if (v == null) return def;
    if (v is! bool) {
      p.add('$at: ${jsonEncode(v)} must be true or false');
      return def;
    }
    return v;
  }

  static int? _int(Map<String, Object?> m, String key, List<String> p, String at,
      {required int min, required int max, int? def, bool nullable = false}) {
    final v = m[key];
    if (v == null) return def;
    if (v is! int || v < min || v > max) {
      p.add('$at: ${jsonEncode(v)} must be a whole number $min..$max${nullable ? ' or null' : ''}');
      return def;
    }
    return v;
  }

  static double? _num(Map<String, Object?> m, String key, List<String> p, String at) {
    final v = m[key];
    if (v == null) return null;
    if (v is! num || v < 0 || v.isNaN || v.isInfinite) {
      p.add('$at: ${jsonEncode(v)} must be a number of seconds, 0 or more, or null');
      return null;
    }
    return v.toDouble();
  }
}
