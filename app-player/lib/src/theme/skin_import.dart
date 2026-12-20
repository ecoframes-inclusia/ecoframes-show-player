// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Imported skins (P8, the design notes of the player "Workspace and skins"): a skin file the operator picks in
/// the Settings is checked with the same rules as the built-in skins (skin_check.dart) and refused
/// with the reasons when it fails one; a safety colour that fails (BLACKOUT, the alarms, the focus
/// ring) is named as such. A skin that passes is copied into the user's settings folder
/// (`%LOCALAPPDATA%\EcoFramesShowPlayer\skins\<id>.json`), never over a built-in skin, and can be
/// removed again.
library;

import 'dart:io';

import 'package:player_core/player_core.dart' show writeFileAtomic;
import 'skin.dart';
import 'skin_check.dart';

/// Why a skin file was refused: every problem, the safety colours' marked.
class SkinImportException implements Exception {
  SkinImportException(this.problems);

  final List<SkinProblem> problems;

  @override
  String toString() => problems.map((p) => p.en).join('; ');
}

/// The imported skins in [dir].
class UserSkins {
  UserSkins(this.dir);

  final String dir;

  static final _idRe = RegExp(r'^[a-z0-9_-]{1,40}$');

  String _file(String id) => '$dir${Platform.pathSeparator}$id.json';

  /// The skins in the folder that still pass the rules; the others into [problems] (left out).
  Future<List<Skin>> load({required Set<String> builtInIds, List<String>? problems}) async {
    final out = <Skin>[];
    final d = Directory(dir);
    if (!d.existsSync()) return out;
    final files = d.listSync().whereType<File>().where((f) => f.path.toLowerCase().endsWith('.json')).toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    for (final f in files) {
      try {
        out.add(check(await f.readAsString(), builtInIds: builtInIds));
      } catch (e) {
        problems?.add('${f.path}: $e');
      }
    }
    return out;
  }

  /// The skin in [text] when it passes every rule; throws [SkinImportException] with every problem.
  static Skin check(String text, {required Set<String> builtInIds}) {
    final Skin k;
    try {
      k = Skin.parse(text.startsWith('﻿') ? text.substring(1) : text);
    } on SkinException catch (e) {
      throw SkinImportException([for (final p in e.problems) SkinProblem('file', p, args: {'problem': p})]);
    }
    final problems = <SkinProblem>[
      if (!_idRe.hasMatch(k.id))
        SkinProblem('id', 'id: "${k.id}" must be 1 to 40 small letters, digits, _ or -', args: {'id': k.id}),
      if (builtInIds.contains(k.id))
        SkinProblem('builtin', 'id: "${k.id}" is a built-in skin; give the file its own id', args: {'id': k.id}),
      ...checkSkin(k),
    ];
    if (problems.isNotEmpty) throw SkinImportException(problems);
    return k;
  }

  /// Imports the skin file at [path]: checked, then written as `<id>.json` into [dir] (replacing an
  /// imported skin of the same id). Returns the skin and whether it replaced one.
  Future<(Skin, bool)> import(String path, {required Set<String> builtInIds}) async {
    final String text;
    try {
      text = await File(path).readAsString();
    } on FileSystemException catch (e) {
      throw SkinImportException([
        SkinProblem('read', 'cannot read the file: ${e.osError?.message ?? e.message}', args: {'error': e.osError?.message ?? e.message}),
      ]);
    } on FormatException {
      throw SkinImportException([const SkinProblem('read', 'the file is not UTF-8 text')]);
    }
    final k = check(text, builtInIds: builtInIds);
    await Directory(dir).create(recursive: true);
    final target = _file(k.id);
    final replaced = File(target).existsSync();
    await writeFileAtomic(target, '${text.trim()}\n');
    return (k, replaced);
  }

  /// Removes the imported skin [id] (never a built-in one: those are not in this folder).
  Future<void> remove(String id) async {
    if (!_idRe.hasMatch(id)) return;
    final f = File(_file(id));
    if (f.existsSync()) await f.delete();
  }
}
