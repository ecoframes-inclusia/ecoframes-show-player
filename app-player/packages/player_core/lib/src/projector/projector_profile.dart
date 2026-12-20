// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, our item 27, 2026-10-27): PROJECTOR PROFILES AS DATA FILES, NO BUILD FOR A NEW MODEL. A
/// profile is a JSON file that only DESCRIBES a projector (the design notes of the player "Projector profiles"): match rules
/// (PJLink INF1/INF2, the EDID name and maker of item 26), the connections (one of the player's built-in engines:
/// `pjlink` class 1/2, `text` over TCP with templates and a reply end, `bytes` over TCP in hex with a named checksum;
/// the port and the password scheme) and FUNCTIONS from a fixed list mapped to that model's commands and the answers
/// to expect. No scripts, no code: the engines are the app's (projector_engines.dart). A file that is not right
/// disables only itself (in a pack: only that profile), with a problem naming the file and the line. Unknown keys are
/// kept ([ProjectorProfile.json]). A pack = `{"format": "inclusia-projector-pack", "formatVersion": 1, "profiles": [...]}`.
library;

import 'dart:convert';

import '../msg.dart';

/// The functions a profile may map, in the Test-each-function order (queries first, then the reversible changes,
/// then lens and power, which the test only runs when asked).
const profileFunctions = <String>[
  'model', 'serial', 'power.state', 'input.state', 'mute.state', 'shutter.state', 'hours.light', 'errors', 'temperature', //
  'status',
  'mute.av.on', 'mute.av.off', 'mute.picture.on', 'mute.picture.off', 'mute.sound.on', 'mute.sound.off', //
  'shutter.close', 'shutter.open', 'input.select', 'lens.memory', 'power.off', 'power.on',
];

/// The functions that only ask (never change the projector).
const profileQueries = {'model', 'serial', 'power.state', 'input.state', 'mute.state', 'shutter.state', 'hours.light', 'errors', 'temperature', 'status'};

/// The engines this Show Player has, and the password schemes. Names in [laterEngines]/[laterAuth] are known from the
/// research but need a newer Show Player (a new transport or password scheme = one build).
const profileEngines = {'pjlink', 'text', 'bytes'};
const laterEngines = {'jsonrpc', 'http'};
const profileAuth = {'none', 'pjlink-md5', 'escvpnet-header', 'ntcontrol-md5', 'adcp-sha256'};
const laterAuth = {'pulse-code', 'http-digest'};
const profileChecksums = {'none', 'sum8', 'sum8-skip1'};
const profileDecodes = {'text', 'u8', 'u16le', 'u16be', 'u32le', 'u32be'};

const profileFormat = 'inclusia-projector-profile';
const packFormat = 'inclusia-projector-pack';
const profileFormatVersion = 1;

/// A problem of one file: the file, the line (1 = the first; 0 = the whole file) and what is wrong.
class ProfileProblem {
  const ProfileProblem(this.file, this.line, this.msg);
  final String file;
  final int line;
  final Msg msg;

  /// `epson.json line 12: ...`.
  String get en => '$file${line > 0 ? ' line $line' : ''}: ${msg.en}';

  @override
  String toString() => en;
}

/// One setting the projector needs (the menu path on the projector, the value, why), shown when it is not found.
class ProfileSetting {
  const ProfileSetting({required this.menu, required this.value, this.why = ''});
  final String menu;
  final String value;
  final String why;
}

/// A connection of [ProjectorProfile.connections].
class ProfileConnection {
  const ProfileConnection({
    required this.id,
    required this.engine,
    required this.port,
    this.auth = 'none',
    this.pjlinkClass = 1,
    this.user = '',
    this.preamble,
    this.sendPrefix = '',
    this.lineEnd = '\r',
    this.replyEnd = '\r',
    this.replyError,
    this.replyIgnore,
    this.checksum = 'none',
    this.replyLength,
    this.replyLengthAt,
    this.replyLengthAdd = 0,
    this.replyEndByte,
    this.minGapMs = 0,
    this.timeoutMs = 5000,
  });

  final String id;

  /// `pjlink`, `text` or `bytes`.
  final String engine;
  final int port;
  final String auth;
  final int pjlinkClass;

  /// The user name of a scheme that has one (NTCONTROL); the password is the show's, never in a profile.
  final String user;

  /// Bytes sent first (text and bytes engines; `escvpnet-header` adds the ESC/VP.net hello by itself).
  final List<int>? preamble;

  /// Text engine: before and after each command; the reply's end (`\r`, `\r\n`, `:`, `)`), an error pattern and lines
  /// to skip (echoes, prompts).
  final String sendPrefix;
  final String lineEnd;
  final String replyEnd;
  final RegExp? replyError;
  final RegExp? replyIgnore;

  /// Bytes engine: the checksum named in a command's `{cks}`, the reply's length (fixed, or the byte at [replyLengthAt]
  /// plus [replyLengthAdd]) or its end byte; an error pattern on the reply's hex (`a0 ..` = NEC's NAK).
  final String checksum;
  final int? replyLength;
  final int? replyLengthAt;
  final int replyLengthAdd;
  final int? replyEndByte;

  /// The gap kept between two commands (Optoma 200 ms) and each step's timeout.
  final int minGapMs;
  final int timeoutMs;
}

/// An input of `input.select`: the model's own name and its code.
class ProfileInput {
  const ProfileInput({required this.name, required this.code, this.confirmed = true});
  final String name;
  final String code;
  final bool confirmed;
}

/// One function: through which connection, what to send, the answer to expect.
class ProfileFunction {
  const ProfileFunction({
    required this.name,
    this.via,
    this.send,
    this.expect,
    this.map = const {},
    this.inputs = const [],
    this.memories = 0,
    this.unsupported,
    this.confirmed = true,
    this.timeoutMs,
    this.decode = 'text',
    this.line = 0,
  });

  final String name;

  /// The connection's id; null = [unsupported].
  final String? via;

  /// The command (a template: `{code}`, `{n}`, bytes `{cks}`); null on a `pjlink` connection = the engine's own.
  final String? send;

  /// The answer it must match; group 1 = the value.
  final RegExp? expect;

  /// The value -> a word (`01` -> `on`).
  final Map<String, String> map;
  final List<ProfileInput> inputs;

  /// lens.memory: how many memories.
  final int memories;

  /// Why the model has no such function (the test reports it so).
  final String? unsupported;

  /// False: the command was not checked against the maker's document yet.
  final bool confirmed;
  final int? timeoutMs;

  /// Bytes engine: how group 1's hex reads (`u16le`...).
  final String decode;

  /// The line of its key in the file.
  final int line;

  bool get isQuery => profileQueries.contains(name);
}

/// One projector profile.
class ProjectorProfile {
  ProjectorProfile({
    required this.id,
    required this.maker,
    this.models = const [],
    this.tested = false,
    this.testedNote = '',
    this.inf1 = const [],
    this.inf2 = const [],
    this.edidMaker = const [],
    this.edidName = const [],
    this.settings = const [],
    this.connections = const {},
    this.functions = const {},
    this.json = const {},
    this.file = '',
    this.user = false,
  });

  final String id;
  final String maker;
  final List<String> models;

  /// Tested on a real projector of the model (our EB-L530U); false = from the maker's documents only.
  final bool tested;
  final String testedNote;

  /// match: patterns (case-insensitive) on PJLink INF1, INF2, and the EDID's maker code and name.
  final List<RegExp> inf1;
  final List<RegExp> inf2;
  final List<String> edidMaker;
  final List<RegExp> edidName;

  final List<ProfileSetting> settings;
  final Map<String, ProfileConnection> connections;
  final Map<String, ProfileFunction> functions;

  /// The profile as its file has it (unknown keys kept).
  final Map<String, Object?> json;

  /// The file it came from; [user] = this laptop's import (preferred over a shipped one with the same id).
  final String file;
  final bool user;

  /// No match rules at all: the generic profile (any PJLink projector).
  bool get generic => inf1.isEmpty && inf2.isEmpty && edidMaker.isEmpty && edidName.isEmpty;

  /// How well it fits a projector (0 = not at all): INF2 (the model) 4, INF1 (the maker) 2, the EDID 1 each; the generic
  /// profile fits everything with 1.
  int score({String? inf1, String? inf2, String? edidMaker, String? edidName}) {
    if (generic) return 1;
    var s = 0;
    bool any(List<RegExp> rs, String? v) => v != null && v.isNotEmpty && rs.any((r) => r.hasMatch(v));
    if (this.inf2.isNotEmpty && any(this.inf2, inf2)) s += 4;
    if (this.inf1.isNotEmpty && any(this.inf1, inf1)) s += 2;
    if (this.edidMaker.isNotEmpty && edidMaker != null && this.edidMaker.contains(edidMaker.toUpperCase())) s += 1;
    if (this.edidName.isNotEmpty && any(this.edidName, edidName)) s += 1;
    // a model rule that does not fit rules the profile out for a projector that names its model
    if (this.inf2.isNotEmpty && inf2 != null && inf2.isNotEmpty && !any(this.inf2, inf2)) return 0;
    return s == 0 ? 0 : s + 1;
  }

  String get label => models.isEmpty ? maker : '$maker ${models.join(', ')}';
}

// ---- the files -------------------------------------------------------------------------------------------

/// What one file gave: its profiles (the good ones) and its problems.
class ProfileFileResult {
  const ProfileFileResult(this.profiles, this.problems);
  final List<ProjectorProfile> profiles;
  final List<ProfileProblem> problems;
}

/// Reads one profile or pack file's [text] ([file]: its name, for the problems).
ProfileFileResult parseProfileFile(String file, String text, {bool user = false}) {
  final Object? root;
  final _Lines lines;
  try {
    (root, lines) = _parseWithLines(text);
  } on FormatException catch (e) {
    final at = e.offset ?? 0;
    final line = at <= 0 ? 1 : '\n'.allMatches(text.substring(0, at.clamp(0, text.length))).length + 1;
    return ProfileFileResult(const [], [
      ProfileProblem(file, line, Msg('projector_profile.not_json', 'not JSON: ${e.message}', {'why': e.message})),
    ]);
  }
  if (root is! Map<String, Object?>) {
    return ProfileFileResult(const [], [ProfileProblem(file, 1, const Msg('projector_profile.not_object', 'must be a JSON object'))]);
  }
  final fmt = root['format'];
  if (fmt == packFormat) {
    final v = root['formatVersion'];
    if (v is! int || v < 1 || v > profileFormatVersion) {
      return ProfileFileResult(const [], [ProfileProblem(file, lines.of('formatVersion'), _versionMsg(v))]);
    }
    final list = root['profiles'];
    if (list is! List) {
      return ProfileFileResult(const [], [
        ProfileProblem(file, lines.of('profiles'), const Msg('projector_profile.no_profiles', 'a pack needs "profiles": a list of profiles')),
      ]);
    }
    final out = <ProjectorProfile>[], problems = <ProfileProblem>[];
    for (var i = 0; i < list.length; i++) {
      final r = _profile(file, list[i], lines, 'profiles[$i]', user: user);
      if (r.$1 != null) out.add(r.$1!);
      problems.addAll(r.$2);
    }
    return ProfileFileResult(out, problems);
  }
  final r = _profile(file, root, lines, '', user: user);
  return ProfileFileResult([?r.$1], r.$2);
}

Msg _versionMsg(Object? v) => Msg('projector_profile.version',
    'formatVersion ${jsonEncode(v)}: this Show Player reads 1 to $profileFormatVersion (a newer file needs a newer Show Player)', {'v': '$v'});

final _idRe = RegExp(r'^[a-z0-9][a-z0-9._-]{0,63}$');

(ProjectorProfile?, List<ProfileProblem>) _profile(String file, Object? j, _Lines lines, String base, {required bool user}) {
  final problems = <ProfileProblem>[];
  String path(String k) => base.isEmpty ? k : '$base.$k';
  void bad(String at, String code, String en, [Map<String, Object?> args = const {}]) {
    _count++;
    problems.add(ProfileProblem(file, lines.of(at), Msg('projector_profile.$code', en, {'key': at, ...args})));
  }
  if (j is! Map<String, Object?>) {
    bad(base, 'not_object', 'must be a JSON object');
    return (null, problems);
  }
  if (j['format'] != profileFormat) {
    bad(path('format'), 'format', 'format must be "$profileFormat" (or a pack\'s "$packFormat")');
    return (null, problems);
  }
  final v = j['formatVersion'];
  if (v is! int || v < 1 || v > profileFormatVersion) {
    problems.add(ProfileProblem(file, lines.of(path('formatVersion')), _versionMsg(v)));
    return (null, problems);
  }
  String? str(String k, {bool required = false}) {
    final x = j[k];
    if (x == null && !required) return null;
    if (x is String && x.trim().isNotEmpty) return x.trim();
    bad(path(k), 'text', '$k must be a text', {'what': k});
    return null;
  }

  List<String> strings(Map<String, Object?> m, String k, String at) {
    final x = m[k];
    if (x == null) return const [];
    if (x is String) return [x];
    if (x is List && x.every((e) => e is String)) return x.cast<String>();
    bad(at, 'texts', '$k must be a text or a list of texts', {'what': k});
    return const [];
  }

  List<RegExp> patterns(Map<String, Object?> m, String k, String at) {
    final out = <RegExp>[];
    for (final s in strings(m, k, at)) {
      try {
        out.add(RegExp(s, caseSensitive: false));
      } on FormatException catch (e) {
        bad(at, 'pattern', '$k: "$s" is not a pattern (${e.message})', {'what': k, 'pattern': s});
      }
    }
    return out;
  }

  final id = str('id', required: true);
  if (id != null && !_idRe.hasMatch(id)) bad(path('id'), 'id', 'id "$id" must be lower-case letters, digits, . _ - (at most 64)', {'id': id});
  final maker = str('maker', required: true) ?? '';
  final models = strings(j, 'models', path('models'));
  final tested = j['tested'] == true;

  // match
  var inf1 = <RegExp>[], inf2 = <RegExp>[], edidName = <RegExp>[];
  var edidMaker = <String>[];
  final m = j['match'];
  if (m != null) {
    if (m is! Map<String, Object?>) {
      bad(path('match'), 'match', 'match must be an object (pjlinkInf1, pjlinkInf2, edidMaker, edidName)');
    } else {
      inf1 = patterns(m, 'pjlinkInf1', path('match.pjlinkInf1'));
      inf2 = patterns(m, 'pjlinkInf2', path('match.pjlinkInf2'));
      edidName = patterns(m, 'edidName', path('match.edidName'));
      edidMaker = [for (final s in strings(m, 'edidMaker', path('match.edidMaker'))) s.toUpperCase()];
      for (final c in edidMaker) {
        if (!RegExp(r'^[A-Z]{3}$').hasMatch(c)) bad(path('match.edidMaker'), 'edid_maker', 'edidMaker "$c" must be three letters (SEC)', {'code': c});
      }
    }
  }

  // settings
  final settings = <ProfileSetting>[];
  final st = j['settings'];
  if (st != null) {
    if (st is! List) {
      bad(path('settings'), 'settings', 'settings must be a list of {"menu", "value", "why"}');
    } else {
      for (var i = 0; i < st.length; i++) {
        final s = st[i];
        if (s is Map && s['menu'] is String && s['value'] is String) {
          settings.add(ProfileSetting(menu: s['menu'] as String, value: s['value'] as String, why: s['why'] is String ? s['why'] as String : ''));
        } else {
          bad(path('settings[$i]'), 'setting', 'each setting needs "menu" and "value" (texts)');
        }
      }
    }
  }

  // connections
  final conns = <String, ProfileConnection>{};
  final cs = j['connections'];
  if (cs is! List || cs.isEmpty) {
    bad(path('connections'), 'connections', 'connections must be a list of at least one connection');
  } else {
    for (var i = 0; i < cs.length; i++) {
      final c = _connection(cs[i], path('connections[$i]'), bad);
      if (c == null) continue;
      if (conns.containsKey(c.id)) {
        bad(path('connections[$i].id'), 'duplicate', 'two connections are called "${c.id}"', {'id': c.id});
      }
      conns[c.id] = c;
    }
  }

  // functions
  final fns = <String, ProfileFunction>{};
  final fs = j['functions'];
  if (fs is! Map<String, Object?>) {
    bad(path('functions'), 'functions', 'functions must be an object: function name -> how');
  } else {
    for (final e in fs.entries) {
      final at = path('functions.${e.key}');
      if (!profileFunctions.contains(e.key)) {
        bad(at, 'function', '"${e.key}" is not one of the functions: ${profileFunctions.join(', ')}', {'name': e.key});
        continue;
      }
      final f = _function(e.key, e.value, at, conns, bad, lines.of(at));
      if (f != null) fns[e.key] = f;
    }
  }
  if (problems.isNotEmpty || id == null) return (null, problems);
  return (
    ProjectorProfile(
      id: id,
      maker: maker,
      models: models,
      tested: tested,
      testedNote: j['testedNote'] is String ? j['testedNote'] as String : '',
      inf1: inf1,
      inf2: inf2,
      edidMaker: edidMaker,
      edidName: edidName,
      settings: settings,
      connections: conns,
      functions: fns,
      json: j,
      file: file,
      user: user,
    ),
    problems
  );
}

typedef _Bad = void Function(String at, String code, String en, [Map<String, Object?> args]);

ProfileConnection? _connection(Object? c, String at, _Bad bad) {
  if (c is! Map<String, Object?>) {
    bad(at, 'not_object', 'must be a JSON object');
    return null;
  }
  final n0 = _count;
  final id = c['id'];
  if (id is! String || id.isEmpty) bad('$at.id', 'conn_id', 'a connection needs an "id" (a text)');
  final engine = c['engine'];
  if (engine is! String || !profileEngines.contains(engine)) {
    if (engine is String && laterEngines.contains(engine)) {
      bad('$at.engine', 'engine_later', 'engine "$engine" needs a newer Show Player (this one has ${profileEngines.join(', ')})', {'engine': engine});
    } else {
      bad('$at.engine', 'engine', 'engine ${jsonEncode(engine)} is not one of ${profileEngines.join(', ')}', {'engine': '$engine'});
    }
  }
  final port = c['port'] ?? (engine == 'pjlink' ? 4352 : null);
  if (port is! int || port < 1 || port > 65535) bad('$at.port', 'port', 'port must be a whole number 1..65535');
  final auth = c['auth'] ?? (engine == 'pjlink' ? 'pjlink-md5' : 'none');
  if (auth is! String || !profileAuth.contains(auth)) {
    if (auth is String && laterAuth.contains(auth)) {
      bad('$at.auth', 'auth_later', 'auth "$auth" needs a newer Show Player (this one has ${profileAuth.join(', ')})', {'auth': auth});
    } else {
      bad('$at.auth', 'auth', 'auth ${jsonEncode(auth)} is not one of ${profileAuth.join(', ')}', {'auth': '$auth'});
    }
  } else if ((auth == 'pjlink-md5') != (engine == 'pjlink') && !(engine == 'pjlink' && auth == 'none')) {
    bad('$at.auth', 'auth_engine', 'auth "$auth" does not go with engine "$engine"', {'auth': auth, 'engine': '$engine'});
  }
  final cls = c['class'] ?? 1;
  if (cls != 1 && cls != 2) bad('$at.class', 'class', 'class must be 1 or 2');
  List<int>? preamble;
  if (c['preamble'] != null) {
    preamble = hexBytes(c['preamble']);
    if (preamble == null) bad('$at.preamble', 'hex', 'preamble must be "hex:" and two-digit hex bytes');
  }
  final send = c['send'] is Map ? c['send'] as Map : const {};
  final reply = c['reply'] is Map ? c['reply'] as Map : const {};
  RegExp? re(Object? s, String k) {
    if (s == null) return null;
    try {
      return RegExp('$s', caseSensitive: false);
    } on FormatException {
      bad('$at.reply.$k', 'pattern', 'reply.$k "$s" is not a pattern', {'what': 'reply.$k', 'pattern': '$s'});
      return null;
    }
  }

  final checksum = c['checksum'] ?? 'none';
  if (checksum is! String || !profileChecksums.contains(checksum)) {
    bad('$at.checksum', 'checksum', 'checksum ${jsonEncode(checksum)} is not one of ${profileChecksums.join(', ')}', {'checksum': '$checksum'});
  }
  int? intOf(Object? x) => x is int ? x : null;
  int? endByte;
  if (reply['endByte'] != null) {
    final b = hexBytes('hex:${reply['endByte']}');
    if (b == null || b.length != 1) {
      bad('$at.reply.endByte', 'hex', 'reply.endByte must be one hex byte (FF)');
    } else {
      endByte = b.single;
    }
  }
  if (engine == 'bytes' && reply['length'] == null && reply['lengthAt'] == null && endByte == null) {
    bad('$at.reply', 'bytes_reply', 'a bytes connection needs reply.length, reply.lengthAt or reply.endByte');
  }
  if (_count > n0) return null;
  return ProfileConnection(
    id: id! as String,
    engine: engine! as String,
    port: port! as int,
    auth: auth as String,
    pjlinkClass: cls as int,
    user: c['user'] is String ? c['user'] as String : '',
    preamble: preamble,
    sendPrefix: send['prefix'] is String ? send['prefix'] as String : '',
    lineEnd: send['lineEnd'] is String ? send['lineEnd'] as String : '\r',
    replyEnd: reply['end'] is String && (reply['end'] as String).isNotEmpty ? reply['end'] as String : '\r',
    replyError: re(reply['error'], 'error'),
    replyIgnore: re(reply['ignore'], 'ignore'),
    checksum: checksum as String,
    replyLength: intOf(reply['length']),
    replyLengthAt: intOf(reply['lengthAt']),
    replyLengthAdd: intOf(reply['lengthAdd']) ?? 0,
    replyEndByte: endByte,
    minGapMs: intOf(c['minGapMs']) ?? 0,
    timeoutMs: intOf(c['timeoutMs']) ?? 5000,
  );
}

/// Counts the problems added (a connection that added one is left out).
int _count = 0;

ProfileFunction? _function(String name, Object? f, String at, Map<String, ProfileConnection> conns, _Bad bad0, int line) {
  void bad(String a, String code, String en, [Map<String, Object?> args = const {}]) {
    _count++;
    bad0(a, code, en, args);
  }

  if (f is! Map<String, Object?>) {
    bad(at, 'not_object', 'must be a JSON object');
    return null;
  }
  if (f['unsupported'] != null) {
    return ProfileFunction(name: name, unsupported: '${f['unsupported']}', line: line);
  }
  final via = f['via'];
  final conn = via is String ? conns[via] : null;
  if (conn == null) {
    bad('$at.via', 'via', 'via ${jsonEncode(via)} names no connection of this profile (${conns.keys.join(', ')})', {'via': '$via'});
    return null;
  }
  final send = f['send'];
  if (send != null && send is! String) bad('$at.send', 'send', 'send must be a text (a template)');
  if (conn.engine != 'pjlink' && send == null) bad('$at.send', 'send_missing', 'send is needed on a ${conn.engine} connection');
  if (conn.engine == 'bytes' && send is String && hexBytes(send.replaceAll(RegExp(r'\{(cks|code|n)\}'), '00')) == null) {
    bad('$at.send', 'hex', 'send must be "hex:" and two-digit hex bytes ({cks}, {code}, {n} allowed)');
  }
  if (conn.engine == 'pjlink' && send is String && !RegExp(r'^%[12][A-Za-z0-9]{4} \S').hasMatch(send)) {
    bad('$at.send', 'pjlink_send', 'send on a pjlink connection must be a PJLink command (%1AVMT 31)');
  }
  RegExp? expect;
  if (f['expect'] != null) {
    try {
      expect = RegExp('${f['expect']}', caseSensitive: false);
    } on FormatException {
      bad('$at.expect', 'pattern', 'expect "${f['expect']}" is not a pattern', {'what': 'expect', 'pattern': '${f['expect']}'});
    }
  }
  final map = <String, String>{};
  if (f['map'] is Map) {
    for (final e in (f['map'] as Map).entries) {
      map['${e.key}'] = '${e.value}';
    }
  }
  final inputs = <ProfileInput>[];
  if (f['inputs'] is List) {
    for (final x in f['inputs'] as List) {
      if (x is Map && x['name'] is String && x['code'] is String) {
        inputs.add(ProfileInput(name: x['name'] as String, code: x['code'] as String, confirmed: x['confirmed'] != false));
      } else {
        bad('$at.inputs', 'input', 'each input needs "name" and "code" (texts)');
      }
    }
  }
  final decode = f['decode'] ?? 'text';
  if (decode is! String || !profileDecodes.contains(decode)) bad('$at.decode', 'decode', 'decode ${jsonEncode(decode)} is not one of ${profileDecodes.join(', ')}');
  return ProfileFunction(
    name: name,
    via: conn.id,
    send: send is String ? send : null,
    expect: expect,
    map: map,
    inputs: inputs,
    memories: f['memories'] is int ? f['memories'] as int : 0,
    confirmed: f['confirmed'] != false,
    timeoutMs: f['timeoutMs'] is int ? f['timeoutMs'] as int : null,
    decode: decode is String ? decode : 'text',
    line: line,
  );
}

/// `hex:45 53 43` -> the bytes; null when it is not that.
List<int>? hexBytes(Object? s) {
  if (s is! String || !s.startsWith('hex:')) return null;
  final t = s.substring(4).trim();
  if (t.isEmpty) return const [];
  final parts = t.split(RegExp(r'\s+'));
  final out = <int>[];
  for (final p in parts) {
    if (!RegExp(r'^[0-9A-Fa-f]{2}$').hasMatch(p)) return null;
    out.add(int.parse(p, radix: 16));
  }
  return out;
}

// ---- JSON with the line of each key ---------------------------------------------------------------------------

/// The line (1-based) of each value's key path (`connections[1].engine`); the nearest parent's line for a path not
/// in the file.
class _Lines {
  final map = <String, int>{};

  int of(String path) {
    var p = path;
    while (true) {
      final l = map[p];
      if (l != null) return l;
      if (p.isEmpty) return 1;
      final dot = p.lastIndexOf('.'), br = p.lastIndexOf('[');
      final cut = dot > br ? dot : br;
      p = cut <= 0 ? '' : p.substring(0, cut);
    }
  }
}

/// A small JSON reader that remembers where each key is (dart:convert's does not); FormatException with the offset as
/// jsonDecode gives. The values are the same as jsonDecode's.
(Object?, _Lines) _parseWithLines(String text) {
  _count = 0;
  final lines = _Lines();
  // the values come from jsonDecode (so they are exactly JSON's); the walk below only finds the lines
  final value = jsonDecode(text);
  var i = 0, line = 1;
  void ws() {
    while (i < text.length) {
      final c = text.codeUnitAt(i);
      if (c == 10) {
        line++;
      } else if (c != 32 && c != 9 && c != 13) {
        break;
      }
      i++;
    }
  }

  String str() {
    // at the opening quote
    final b = StringBuffer();
    i++;
    while (i < text.length) {
      final c = text[i];
      if (c == '"') {
        i++;
        break;
      }
      if (c == '\\') {
        b.write(text[i + 1]);
        i += 2;
        continue;
      }
      b.write(c);
      i++;
    }
    return b.toString();
  }

  void val(String path) {
    ws();
    lines.map.putIfAbsent(path, () => line);
    if (i >= text.length) return;
    final c = text[i];
    if (c == '{') {
      i++;
      ws();
      if (text[i] == '}') {
        i++;
        return;
      }
      while (true) {
        ws();
        final kLine = line;
        final k = str();
        final p = path.isEmpty ? k : '$path.$k';
        lines.map[p] = kLine;
        ws();
        i++; // :
        ws();
        final save = lines.map[p];
        val(p);
        lines.map[p] = save!;
        ws();
        if (text[i] == ',') {
          i++;
          continue;
        }
        i++; // }
        return;
      }
    } else if (c == '[') {
      i++;
      ws();
      if (text[i] == ']') {
        i++;
        return;
      }
      var n = 0;
      while (true) {
        val('$path[$n]');
        n++;
        ws();
        if (text[i] == ',') {
          i++;
          continue;
        }
        i++; // ]
        return;
      }
    } else if (c == '"') {
      str();
    } else {
      while (i < text.length && !',}] \t\r\n'.contains(text[i])) {
        i++;
      }
    }
  }

  val('');
  return (value, lines);
}
