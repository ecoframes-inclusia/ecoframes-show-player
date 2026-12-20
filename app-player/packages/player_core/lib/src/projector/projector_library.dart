// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, our item 27b): the projector profiles this laptop has: the shipped ones (`app\projectors\` in
/// the package, `app-player/projectors/` in the repo) and the imported ones (Settings > Picture and projector > Import: a pack file
/// copied into `<state>/projectors/`, kept per laptop and preferred over a shipped profile with the same id). A file
/// that is not right disables only itself (a problem naming the file and the line); the others load.
library;

import 'dart:io';

import '../msg.dart';
import 'projector_profile.dart';

class ProjectorLibrary {
  ProjectorLibrary({this.shippedDir, this.userDir});

  /// Null = none (tests).
  final String? shippedDir;
  final String? userDir;

  final _profiles = <String, ProjectorProfile>{};
  final _problems = <ProfileProblem>[];

  /// By id (an imported one where both have the id), sorted by id.
  List<ProjectorProfile> get profiles => _profiles.values.toList()..sort((a, b) => a.id.compareTo(b.id));
  List<ProfileProblem> get problems => List.unmodifiable(_problems);

  ProjectorProfile? byId(String id) => _profiles[id];

  /// Reads both folders again.
  void reload() {
    _profiles.clear();
    _problems.clear();
    for (final (dir, user) in [(shippedDir, false), (userDir, true)]) {
      if (dir == null) continue;
      final d = Directory(dir);
      if (!d.existsSync()) continue;
      final files = d.listSync().whereType<File>().where((f) => f.path.toLowerCase().endsWith('.json')).toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      for (final f in files) {
        final name = f.uri.pathSegments.last;
        String text;
        try {
          text = f.readAsStringSync();
        } on FileSystemException catch (e) {
          _problems.add(ProfileProblem(name, 0, Msg('projector_profile.unreadable', 'cannot be read: ${e.message}', {'why': e.message})));
          continue;
        }
        final r = parseProfileFile(name, text, user: user);
        _problems.addAll(r.problems);
        for (final p in r.profiles) {
          // the laptop's import wins over the shipped one; within one folder the first file wins
          final had = _profiles[p.id];
          if (had != null && had.user == user) {
            _problems.add(ProfileProblem(name, 0, Msg('projector_profile.same_id', 'profile "${p.id}" is also in ${had.file}: that one is used', {'id': p.id, 'other': had.file})));
            continue;
          }
          _profiles[p.id] = p;
        }
      }
    }
  }

  /// The profile that fits a projector best (its INF1, INF2, the EDID's maker and name); null when none (not even the
  /// generic one).
  ProjectorProfile? match({String? inf1, String? inf2, String? edidMaker, String? edidName}) {
    ProjectorProfile? best;
    var bestScore = 0;
    for (final p in profiles) {
      final s = p.score(inf1: inf1, inf2: inf2, edidMaker: edidMaker, edidName: edidName);
      if (s > bestScore || (s == bestScore && s > 0 && best != null && ((p.tested && !best.tested) || (p.user && !best.user)))) {
        best = p;
        bestScore = s;
      }
    }
    return best;
  }

  /// The EDID maker codes the profiles name -> their maker word (lower case), for the pairing of item 26b.
  Map<String, String> get edidCodes => {
        for (final p in profiles)
          for (final c in p.edidMaker) c: p.maker.toLowerCase().split(RegExp(r'\s+')).first,
      };

  /// What to set on the projector when no projector answered: the profile of [edidMaker] / [edidName] (the HDMI
  /// display's) or of [inf1] (the projector remembered), else every maker's.
  List<Msg> fixesFor({String? inf1, String? inf2, String? edidMaker, String? edidName}) {
    final p = match(inf1: inf1, inf2: inf2, edidMaker: edidMaker, edidName: edidName);
    final from = p == null || p.generic ? const <ProjectorProfile>[] : [p];
    return [
      for (final q in from)
        for (final s in q.settings)
          Msg('projector.fix_setting', '${q.maker}: ${s.menu} = ${s.value}', {'maker': q.maker, 'menu': s.menu, 'value': s.value, 'why': s.why}),
    ];
  }

  /// Settings > Picture and projector > Import: the file at [path] (one profile or a pack) checked and copied into [userDir];
  /// returns what it holds. Nothing is copied when it has no good profile.
  ProfileFileResult import(String path) {
    final f = File(path);
    final name = f.uri.pathSegments.last;
    final r = parseProfileFile(name, f.readAsStringSync(), user: true);
    final dir = userDir;
    if (r.profiles.isNotEmpty && dir != null) {
      Directory(dir).createSync(recursive: true);
      f.copySync('$dir${Platform.pathSeparator}$name');
      reload();
    }
    return r;
  }
}

/// The shipped profiles' folder: `projectors` next to the app's exe (the package), else the repo's
/// `app-player/projectors` above the running build (a developer's run); null when neither is there.
String? shippedProjectorsDir(String exeDir) {
  final sep = Platform.pathSeparator;
  final near = '$exeDir${sep}projectors';
  if (Directory(near).existsSync()) return near;
  var d = Directory(exeDir);
  for (var i = 0; i < 8; i++) {
    final c = '${d.path}${sep}projectors';
    if (File('${d.path}${sep}pubspec.yaml').existsSync() && Directory(c).existsSync()) return c;
    if (d.parent.path == d.path) break;
    d = d.parent;
  }
  return null;
}
