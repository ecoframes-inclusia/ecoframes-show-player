// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The theme engine (P5): the skin files, the compiled-in Cinema, the contrast of every skin (WCAG
/// AA, AAA for High contrast), and no colour or type size kept in a widget.
library;

import 'dart:convert';
import 'dart:io';

import 'package:ecoframes_show_player/src/theme/skin.dart';
import 'package:ecoframes_show_player/src/theme/skin_check.dart';
import 'package:ecoframes_show_player/src/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

/// The rules are the app's own (lib/src/theme/skin_check.dart, P8): an imported skin passes the same.
void main() {
  final files = {for (final id in Skins.ids) id: File('assets/skins/$id.json').readAsStringSync()};

  test('the four built-in skin files: every role and size, their own id', () {
    for (final e in files.entries) {
      final k = Skin.parse(e.value);
      expect(k.id, e.key);
      expect(k.name, isNotEmpty);
      expect(k.c.toMap().keys, SkinColors.roles);
    }
    expect(testSkins.skins.map((s) => s.id), Skins.ids);
    expect(Skin.parse(files['daylight']!).dark, isFalse);
  });

  test('the Cinema file is the compiled-in default (the app starts in it without the files)', () {
    expect(Skin.parse(files['cinema']!).toJson(), Skins.cinema.toJson());
    expect(jsonDecode(jsonEncode(Skins.cinema.toJson())), Skins.cinema.toJson());
  });

  test('a bad skin file: every problem by key; nothing silently defaulted', () {
    final j = jsonDecode(files['studio']!) as Map<String, Object?>;
    (j['colors']! as Map<String, Object?>)
      ..remove('focusRing')
      ..['accent'] = 'teal';
    (j['type']! as Map<String, Object?>)['body'] = 4;
    j['brightness'] = 'dim';
    try {
      Skin.parse(jsonEncode(j));
      fail('parsed');
    } on SkinException catch (e) {
      expect(e.problems, contains(startsWith('colors.focusRing:')));
      expect(e.problems, contains(startsWith('colors.accent:')));
      expect(e.problems, contains('type.body: at least 8'));
      expect(e.problems, contains(startsWith('brightness:')));
    }
    expect(() => Skin.parse('not json'), throwsA(isA<SkinException>()));
    expect(() => Skin.parse('{"format": "other"}'), throwsA(isA<SkinException>()));
  });

  test('colours as #RRGGBB and #AARRGGBB, written back the same', () {
    expect(Skin.parseHex('#1F4E8C'), const Color(0xFF1F4E8C));
    expect(Skin.parseHex('#801F4E8C'), const Color(0x801F4E8C));
    expect(Skin.parseHex('1F4E8C'), isNull);
    expect(Skin.hex(const Color(0xFF1F4E8C)), '#1F4E8C');
  });

  test('the library from the assets: a broken file is left out with the reason, Cinema always there', () async {
    final lib = await SkinLibrary.load(_Bundle({...files, 'studio': '{"broken": true'}));
    expect(lib.skins.map((s) => s.id), ['cinema', 'high_contrast', 'daylight']);
    expect(lib.problems.single, startsWith('assets/skins/studio.json'));
    expect(lib.byId('studio').id, 'cinema');
    final none = await SkinLibrary.load(_Bundle(const {}));
    expect(none.skins.single.id, 'cinema');
  });

  for (final id in Skins.ids) {
    test('contrast: $id (${id == 'high_contrast' ? 'AAA, 7:1' : 'AA, 4.5:1'} for text)', () {
      final k = Skin.parse(files[id]!);
      // 0.49.0 (item 31): the derived words on a warning fill (LIGHTS UP while held) are checked too
      final m = {...k.c.toMap(), 'onWarningFill': onWarningFill(k)};
      final bad = <String>[];
      for (final (a, b, least) in contrastPairs(k)) {
        final r = contrast(m[a]!, m[b]!);
        if (r < least) bad.add('$a on $b: ${r.toStringAsFixed(2)} < $least');
      }
      expect(bad, isEmpty);
    });

    test('LIGHTS UP while held: its words on the warning fill read (dark on amber): $id', () {
      final k = Skin.parse(files[id]!);
      expect(contrastPairs(k).any((p) => p.$1 == 'onWarningFill' && p.$2 == 'warning'), isTrue);
      final r = contrast(onWarningFill(k), k.c.warning);
      expect(r, greaterThanOrEqualTo(id == 'high_contrast' ? 7.0 : 4.5), reason: '${r.toStringAsFixed(2)} : 1');
      // the white of 0.48.0 on Cinema's amber was about 2.2 : 1
      if (id == 'cinema') expect(onWarningFill(k), k.c.picture);
    });
  }

  test('every skin makes a theme: the focused field and button framed in the focus colour', () {
    for (final k in testSkins.skins) {
      final th = skinTheme(k);
      expect(th.extension<Skin>(), same(k));
      final focused = th.inputDecorationTheme.focusedBorder! as OutlineInputBorder;
      expect(focused.borderSide.color, k.c.focusRing);
      final side = th.filledButtonTheme.style!.side!.resolve({WidgetState.focused});
      expect(side!.color, k.c.focusRing);
      expect(th.textTheme.bodyMedium!.fontFeatures, Skin.tabular, reason: 'tabular digits everywhere');
    }
  });

  test('no widget keeps a literal colour or type size (only the skins and the projector slide do)', () {
    final allowed = {'skin.dart', 'theme.dart', 'slide_renderer.dart', 'glyph_source.dart'}; // the slide's glyphs: white masks (P9)
    final colour = RegExp(r'Color\(0x|Colors\.(?!transparent)[a-z]');
    final size = RegExp(r'fontSize:\s*[0-9]');
    final bad = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      if (allowed.contains(f.uri.pathSegments.last)) continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].trimLeft().startsWith('//')) continue;
        if (colour.hasMatch(lines[i]) || size.hasMatch(lines[i])) bad.add('${f.path}:${i + 1}: ${lines[i].trim()}');
      }
    }
    expect(bad, isEmpty);
  });
}

class _Bundle extends CachingAssetBundle {
  _Bundle(this.files);

  final Map<String, String> files;

  @override
  Future<ByteData> load(String key) async {
    final id = key.split('/').last.replaceAll('.json', '');
    final t = files[id];
    if (t == null) throw FlutterError('no asset $key');
    return ByteData.sublistView(utf8.encode(t));
  }
}
