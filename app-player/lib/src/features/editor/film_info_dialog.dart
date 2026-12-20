// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// Film information (0.39.0, P12f): what the film says about itself and where each field came from (typed here,
/// the programme, a Kodi NFO, the DCP's title, the file's tags, the file name), its picture (HDR, interlacing),
/// cover and sound notes, its chapters, the credits point (marked with Alt+C, else a chapter's title) with a lights
/// cue and an earlier end to choose (never applied by itself), and the places an intermission could go.
library;

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../l10n/strings.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';
import 'editor_frame.dart';

Future<void> showFilmInfo(BuildContext context, String id) => showDialog<void>(
      context: context,
      builder: (_) => FilmInfoDialog(id: id),
    );

/// Where [item]'s title comes from: typed here or the programme when it has its own, else its film_meta record's.
(String, String)? titleAndSource(ShowItem item) {
  if (item.title.isNotEmpty && !(item.autoTitle && item.metaTitle != null)) {
    return (item.title, item.autoTitle ? 'file name' : (item.extra['programme'] is Map ? 'programme' : 'operator'));
  }
  final t = FilmMetaRecord.of(item.extra)?.info.title;
  return t == null ? null : (t.value, t.source);
}

class FilmInfoDialog extends StatefulWidget {
  const FilmInfoDialog({super.key, required this.id});

  final String id;

  @override
  State<FilmInfoDialog> createState() => _FilmInfoDialogState();
}

class _FilmInfoDialogState extends State<FilmInfoDialog> {
  List<String> _problems = const [];
  String? _done;

  ShowItem? _itemOf(AppScope scope) => scope.playback.state.show.items.where((it) => it.id == widget.id).firstOrNull;

  Future<void> _apply(Map<String, Object?> changes, String done) async {
    final scope = AppScope.of(context);
    final ed = scope.editor;
    if (ed == null) return;
    try {
      await ed.apply(EditItem(widget.id, changes));
      if (mounted) {
        setState(() {
          _problems = const [];
          _done = done;
        });
      }
    } on EngineRefused catch (e) {
      if (mounted) setState(() => _problems = [scope.strings.msg(e.msg)]);
    } on ShowFileException catch (e) {
      if (mounted) setState(() => _problems = [for (final p in e.problems) scope.strings.showProblem(p)]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: scope.playback,
      builder: (context, _) {
        final s = scope.strings;
        final item = _itemOf(scope);
        void close() => Navigator.of(context).pop();
        return EditorFrame(
          key: const Key('film-info'),
          title: s.filmInfoTitle(item?.displayTitle ?? ''),
          subtitle: item == null ? null : fileName(item.film),
          width: 760,
          saveLabel: s.close,
          saveKey: 'Esc',
          problems: _problems,
          onSave: close,
          onCancel: close,
          children: item == null ? const [] : _body(context, scope, s, item),
        );
      },
    );
  }

  List<Widget> _body(BuildContext context, AppScope scope, AppStrings s, ShowItem item) {
    final k = Skin.of(context);
    final c = k.c;
    final label = k.text(k.t.label, c.textSecondary), body = k.text(k.t.body, c.textPrimary), small = k.text(k.t.bodySmall, c.textSecondary);
    final rec = FilmMetaRecord.of(item.extra);
    String at(double t) => s.inOutTime(t, null);
    Widget heading(String t) => Padding(padding: EdgeInsets.only(top: k.s.m, bottom: k.s.xs), child: Text(t, style: label));
    Widget row(String name, String value, String? source, {Key? key}) => Padding(
          key: key,
          padding: EdgeInsets.only(bottom: k.s.xs),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 150, child: Text(name, style: label)),
            Expanded(child: SelectableText(value, style: body)),
            if (source != null) ...[SizedBox(width: k.s.s), Text(s.metaSource(source), style: small)],
          ]),
        );
    if (rec == null) {
      return [Text(s.infoNotRead, key: const Key('film-info-not-read'), style: k.text(k.t.body, c.textSecondary))];
    }
    final i = rec.info;
    final title = titleAndSource(item);
    final projectorHdr = scope.playback.state.show.projector.hdr;
    final h = rec.tags.hdr;
    final kind = switch (h.kind) {
      HdrKind.hdr10 => 'HDR10',
      HdrKind.hdr10plus => 'HDR10+',
      HdrKind.hlg => 'HLG',
      HdrKind.dolbyVision => 'Dolby Vision${h.dvProfile == null ? '' : ' ${h.dvProfile}'}',
      HdrKind.sdr => 'SDR',
    };
    final credits = creditsOf(item);
    final places = intermissionPlacesOf(item);
    final canEdit = scope.editor != null && scope.playback.state.showPath != null;
    final hasCreditsCue = item.cues.any((q) => q.lights == 'credits');
    final sound = [
      for (final n in rec.tags.audioNotes) s.audioNote(n.kind, n.stream + 1, n.profile),
      for (final e in rec.dialnorm.entries) s.dialnormHint(e.key + 1, e.value),
    ];
    return [
      if (title != null) row(s.infoTitle, title.$1, title.$2, key: const Key('film-info-title')),
      if (i.originalTitle != null) row(s.infoOriginalTitle, i.originalTitle!.value, i.originalTitle!.source),
      if (i.year != null) row(s.infoYear, '${i.year!.value}', i.year!.source),
      if (i.director != null) row(s.infoDirector, i.director!.value, i.director!.source),
      if (i.country != null) row(s.infoCountry, i.country!.value, i.country!.source),
      if (i.genre != null) row(s.infoGenre, i.genre!.value, i.genre!.source),
      if (i.synopsis != null) row(s.infoSynopsis, i.synopsis!.value, i.synopsis!.source),
      row(s.infoPicture, [
        h.dvWithoutBase && !projectorHdr ? s.infoDv5 : s.infoHdr(kind, projectorHdr: projectorHdr),
        if (rec.tags.interlaced) s.infoInterlaced(rec.tags.fieldOrder),
      ].join('; '), null, key: const Key('film-info-picture')),
      row(s.infoCover, s.infoCoverFrom(rec.poster != null ? 'poster' : (rec.tags.coverStream != null ? 'embedded' : 'frame')), null),
      if (sound.isNotEmpty) row(s.infoSound, sound.join('\n'), null, key: const Key('film-info-sound')),
      heading(s.creditsHeading),
      Text(credits == null ? s.creditsNone : s.creditsAt(at(credits.at), credits.source, credits.chapter),
          key: const Key('film-info-credits'), style: body),
      if (credits != null)
        Padding(
          padding: EdgeInsets.only(top: k.s.xs),
          child: Wrap(spacing: k.s.s, runSpacing: k.s.xs, crossAxisAlignment: WrapCrossAlignment.center, children: [
            SkinButton(
              focusable: true,
              key: const Key('film-info-credits-cue'),
              label: s.creditsCue,
              tooltip: hasCreditsCue ? s.creditsCueThere : s.creditsCueTip,
              onPressed: !canEdit || hasCreditsCue
                  ? null
                  : () => _apply({
                        'cues': [
                          for (final q in item.cues) q.json,
                          {'at': 'start+${(credits.at - (item.inS ?? 0)).clamp(0, double.infinity).toStringAsFixed(1)}', 'lights': 'credits', 'label': s.creditsHeading},
                        ],
                      }, s.creditsCueAdded(at(credits.at))),
            ),
            SkinButton(
              focusable: true,
              key: const Key('film-info-credits-end'),
              label: s.creditsEnd,
              tooltip: s.creditsEndTip,
              onPressed: !canEdit || item.outS == credits.at ? null : () => _apply({'out_s': credits.at}, s.creditsEndSet(at(credits.at))),
            ),
            if (_done != null) Text(_done!, key: const Key('film-info-done'), style: k.text(k.t.bodySmall, c.success)),
          ]),
        ),
      heading(s.placesHeading),
      Text(s.placesNote(places.length), style: small),
      for (final p in places) Text(s.place(p.kind, p.label, at(p.at)), key: Key('film-info-place-${p.at}'), style: body),
      heading(s.infoChapters),
      if (rec.tags.chapters.isEmpty) Text(s.infoNone, style: small),
      for (final ch in rec.tags.chapters.take(40)) Text(s.infoChapter(at(ch.start), ch.title), style: body),
    ];
  }
}
