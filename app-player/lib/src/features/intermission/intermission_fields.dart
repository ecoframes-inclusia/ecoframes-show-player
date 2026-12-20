// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The intermission's settings as fields (P11c, the design notes of the player "Version 0.14.0 (P11c)"): its
/// length in minutes, how it ends (GO or by itself), the house music on the kit and its level, and
/// (0.44.0, P12m) its own picture on the projector instead of the intermission slide. The split dialog,
/// the intermission's editor and INTERMISSION NOW use them.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../l10n/strings.dart' show IntermissionMusicWords;
import '../../theme/skin.dart';
import '../../ui/toggle_row.dart';
import '../editor/edit_commands.dart';
import '../editor/editor_frame.dart';

/// The working values of the fields.
class IntermissionValues {
  /// [picture]: the config's own picture as the operating system finds it (absolute), null = the slide.
  IntermissionValues.of(IntermissionConfig c, {this.picture})
      : minutes = TextEditingController(text: _minutes(c.lengthS)),
        level = TextEditingController(text: '${c.musicVolume}'),
        end = c.end,
        music = c.music;

  final TextEditingController minutes;
  final TextEditingController level;
  IntermissionEnd end;

  /// An absolute path while editing (made relative to the show file's folder when written).
  String? music;

  /// 0.44.0 (P12m): the picture on the projector instead of the intermission slide (an absolute path while
  /// editing, written as `intermission.picture` relative to the show file's folder); null = the slide.
  String? picture;

  static String _minutes(int s) => s % 60 == 0 ? '${s ~/ 60}' : (s / 60).toStringAsFixed(1);

  /// The length in seconds, or null when the field is not a number of minutes 1..120.
  int? get lengthS {
    final m = double.tryParse(minutes.text.trim().replaceAll(',', '.'));
    if (m == null) return null;
    final s = (m * 60).round();
    return s < IntermissionConfig.minLengthS || s > IntermissionConfig.maxLengthS ? null : s;
  }

  int? get musicVolume {
    final v = int.tryParse(level.text.trim());
    return v == null || v < 1 || v > 100 ? null : v;
  }

  bool get valid => lengthS != null && (music == null || musicVolume != null);

  /// The show file's `intermission` object ([baseDir]: the show file's folder for the music's and the
  /// picture's paths).
  IntermissionConfig config({String? baseDir, Map<String, Object?> extra = const {}}) => IntermissionConfig(
        lengthS: lengthS ?? IntermissionConfig.defaultLengthS,
        end: end,
        music: music == null ? null : showRelativePath(music!, baseDir),
        musicVolume: musicVolume ?? IntermissionConfig.defaultMusicVolume,
        extra: {
          for (final e in extra.entries)
            if (e.key != 'picture') e.key: e.value,
          if (picture != null) 'picture': showRelativePath(picture!, baseDir),
        },
      );

  void dispose() {
    minutes.dispose();
    level.dispose();
  }
}

/// The fields; [music] = false leaves out the house music and the picture (INTERMISSION NOW has none).
class IntermissionFields extends StatelessWidget {
  const IntermissionFields(
      {super.key, required this.values, required this.onChanged, this.music = true, this.autofocus = false, this.onSubmitted});

  final IntermissionValues values;
  final VoidCallback onChanged;

  /// Enter in the minutes field.
  final VoidCallback? onSubmitted;
  final bool music;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.strings;
    final k = Skin.of(context);
    final v = values;
    Future<void> pick() async {
      final files = await scope.editor?.pickFiles(PickKind.music) ?? const <String>[];
      if (files.isEmpty) return;
      v.music = files.first;
      onChanged();
    }

    Future<void> pickPicture() async {
      final files = await scope.editor?.pickFiles(PickKind.picture) ?? const <String>[];
      if (files.isEmpty) return;
      v.picture = files.first;
      onChanged();
    }

    final pic = v.picture;
    final picMissing = pic != null && !File(pic).existsSync();

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: 220,
          child: TextField(
            key: const Key('intermission-minutes'),
            controller: v.minutes,
            autofocus: autofocus,
            decoration: InputDecoration(
              labelText: s.intermissionMinutes,
              helperText: s.intermissionMinutesHint,
              helperMaxLines: 2,
              errorText: v.lengthS == null ? s.intermissionMinutesProblem : null,
            ),
            onChanged: (_) => onChanged(),
            onSubmitted: (_) => onSubmitted?.call(),
          ),
        ),
        SizedBox(width: k.s.xl),
        Expanded(
          child: Semantics(
            label: s.intermissionEndLabel,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.intermissionEndLabel, style: k.text(k.t.label, k.c.textSecondary)),
              SizedBox(height: k.s.xs),
              ToggleRow<IntermissionEnd>(
                key: const Key('intermission-end'),
                segments: [
                  ToggleSegment(value: IntermissionEnd.go, label: s.intermissionEndGo),
                  ToggleSegment(value: IntermissionEnd.auto, label: s.intermissionEndAuto),
                ],
                selected: {v.end},
                onSelectionChanged: (e) {
                  v.end = e.first;
                  onChanged();
                },
              ),
            ]),
          ),
        ),
      ]),
      if (music) ...[
        SizedBox(height: k.s.l),
        PathField(
          key: const Key('intermission-music'),
          // 0.45.1 (P12o): by where the sound goes now (Inclusia, the hall, the laptop, none)
          label: s.intermissionMusicFor(scope.playback.state.show.audio),
          path: v.music == null ? null : fileName(v.music!),
          empty: s.intermissionSilence,
          helper: s.intermissionMusicHintFor(scope.playback.state.show.audio),
          buttons: [
            OutlinedButton(key: const Key('intermission-music-choose'), onPressed: scope.editor == null ? null : pick, child: Text(s.choose)),
            if (v.music != null)
              TextButton(
                key: const Key('intermission-music-clear'),
                onPressed: () {
                  v.music = null;
                  onChanged();
                },
                child: Text(s.intermissionSilenceButton),
              ),
          ],
        ),
        if (v.music != null) ...[
          SizedBox(height: k.s.l),
          SizedBox(
            width: 220,
            child: TextField(
              key: const Key('intermission-level'),
              controller: v.level,
              decoration: InputDecoration(
                labelText: s.intermissionLevel,
                errorText: v.musicVolume == null ? s.intermissionLevelProblem : null,
              ),
              onChanged: (_) => onChanged(),
            ),
          ),
        ],
        // 0.44.0 (P12m): its own picture instead of the intermission slide ("Back at" and the countdown over it)
        SizedBox(height: k.s.l),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: PathField(
              key: const Key('intermission-picture'),
              label: s.intermissionPicture,
              path: pic == null ? null : fileName(pic),
              empty: s.intermissionPictureNone,
              helper: picMissing ? s.intermissionPictureMissing : s.intermissionPictureHint,
              warn: picMissing,
              buttons: [
                OutlinedButton(
                    key: const Key('intermission-picture-choose'),
                    onPressed: scope.editor == null ? null : pickPicture,
                    child: Text(s.choose)),
                if (pic != null)
                  TextButton(
                    key: const Key('intermission-picture-clear'),
                    onPressed: () {
                      v.picture = null;
                      onChanged();
                    },
                    child: Text(s.intermissionPictureSlideButton),
                  ),
              ],
            ),
          ),
          if (pic != null && !picMissing) ...[
            SizedBox(width: k.s.m),
            // what the projector will show, small (16:9)
            ExcludeSemantics(
              child: Container(
                key: const Key('intermission-picture-thumb'),
                width: 128,
                height: 72,
                decoration: BoxDecoration(color: k.c.background, border: Border.all(color: k.c.border)),
                child: Image.file(File(pic), fit: BoxFit.contain, cacheWidth: 256, errorBuilder: (_, _, _) => const SizedBox()),
              ),
            ),
          ],
        ]),
      ],
    ]);
  }
}
