// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// The Settings window's Pre-show group (0.33.0, P11y; ADR-0027 point 3): the laptop's pre-show templates
// (New, Edit, Duplicate, Delete; each at once, as a venue), a venue's own copies (the open show's venue:
// Copy for this venue), and the open show's pre-shows as planned (begins at, the elastic entry, too long).
// Which template a film uses is chosen in Edit film > Playback. Part of settings_window.dart.
part of 'settings_window.dart';

extension _PreShows on _SettingsWindowState {
  List<Widget> _preShows(BuildContext context, AppStrings s) {
    final scope = AppScope.of(context);
    final host = scope.settings;
    final lib = host?.preShows;
    final pg = s.pg;
    final k = Skin.of(context);
    if (host == null || lib == null) return [_hint(context, pg.noTemplates, key: const Key('settings-preshow-none'))];
    final venue = scope.playback.state.show.venue;
    final venueId = venue?.found == true ? venue!.id : null;
    final plans = host.preShowPlans;
    final show = scope.playback.state.show;
    return [
      if (plans.isNotEmpty)
        _section(context, pg.thisShowHeading, [
          for (final p in plans)
            _hint(
              context,
              pg.planLine(
                show.items.where((x) => x.id == p.featureId).firstOrNull?.displayTitle ?? p.featureId,
                p.template?.name ?? p.templateId,
                startsAt: p.startsAt == null ? null : '${p.startsAt}'.substring(0, 5),
                elasticS: p.elasticS,
                overS: p.overS,
                missing: p.template == null,
              ),
              key: Key('settings-preshow-plan-${p.featureId}'),
              color: p.template == null || p.overS > 0 || p.elasticS == 0 ? k.c.warning : null,
            ),
        ], hint: pg.thisShowHint),
      _section(context, pg.libraryHeading, hint: pg.libraryHint(lib.dir), [
        Wrap(spacing: k.s.s, runSpacing: k.s.s, children: [
          FilledButton.icon(
            key: const Key('settings-preshow-new'),
            onPressed: () => _editTemplate(lib, null),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: Text(pg.newTemplate),
          ),
          OutlinedButton(
            key: const Key('settings-preshow-folder'),
            onPressed: () => host.openFolder(lib.dir),
            child: Text(s.se.openFolder),
          ),
        ]),
        if (lib.templates.isEmpty) _hint(context, pg.noTemplateYet, key: const Key('settings-preshow-empty')),
        for (final t in lib.templates) _templateRow(context, s, lib, t, venueId: venueId),
        for (final e in lib.problems.entries) _hint(context, pg.badTemplate(e.key, e.value.join('; ')), color: k.c.warning),
      ]),
      if (venueId != null)
        _section(context, pg.venueCopiesHeading(venue!.name), hint: pg.venueCopiesHint, [
          if (lib.venueTemplates(venueId).isEmpty) _hint(context, pg.noVenueCopies),
          for (final t in lib.venueTemplates(venueId)) _templateRow(context, s, lib, t, venueId: venueId, copy: true),
        ]),
    ];
  }

  Widget _templateRow(BuildContext context, AppStrings s, PreShowLibrary lib, PreShowTemplate t, {String? venueId, bool copy = false}) {
    final k = Skin.of(context);
    final c = k.c;
    final pg = s.pg;
    final key = copy ? 'venue-${t.id}' : t.id;
    return Container(
      key: Key('settings-preshow-$key'),
      padding: EdgeInsets.all(k.s.m),
      decoration: BoxDecoration(color: c.panel, border: Border.all(color: c.border), borderRadius: BorderRadius.circular(k.r.m)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(t.name, style: k.text(k.t.body, c.textPrimary))),
          // 0.45.1 (P12o): one of the player's examples
          if (t.isExample) StatusChip(pg.exampleBadge, key: Key('settings-preshow-example-$key'), tone: Tone.accent),
        ]),
        Text('${t.id}  ·  ${pg.summary(t.lengthMin, t.entries.length, t.fixedS, t.elastic != null)}', style: k.text(k.t.bodySmall, c.textSecondary)),
        Text([for (final e in t.entries) '${pg.kindName(e.kind)} ${e.elastic ? '(${pg.elastic.toLowerCase()})' : '${e.durationS}s'}'].join('  ›  '),
            style: k.text(k.t.bodySmall, c.textSecondary)),
        if (t.isExample) Text(pg.exampleHint, style: k.text(k.t.bodySmall, c.textSecondary)),
        if (t.musicMissing.isNotEmpty) Text(pg.noMusicYet, key: Key('settings-preshow-no-music-$key'), style: k.text(k.t.bodySmall, c.warning)),
        SizedBox(height: k.s.s),
        Wrap(spacing: k.s.s, runSpacing: k.s.xs, children: [
          OutlinedButton(key: Key('settings-preshow-edit-$key'), onPressed: () => _editTemplate(lib, t, venue: copy ? venueId : null), child: Text(pg.edit)),
          if (!copy) OutlinedButton(key: Key('settings-preshow-duplicate-$key'), onPressed: () => _duplicateTemplate(lib, t), child: Text(pg.duplicate)),
          if (!copy && venueId != null && !lib.isOverride(t.id, venueId))
            OutlinedButton(key: Key('settings-preshow-copy-$key'), onPressed: () => _copyForVenue(lib, t, venueId), child: Text(pg.copyForVenue)),
          TextButton(key: Key('settings-preshow-delete-$key'), onPressed: () => _deleteTemplate(lib, t, venue: copy ? venueId : null), child: Text(pg.delete)),
        ]),
      ]),
    );
  }

  Future<void> _editTemplate(PreShowLibrary lib, PreShowTemplate? t, {String? venue}) async {
    final host = AppScope.of(context).settings!;
    final saved = await showPreShowEditor(context, library: lib, template: t, venue: venue);
    if (saved == null || !mounted) return;
    await host.preShowsChanged(saved.id, 'saved');
    if (mounted) _venueNote(_s.pg.templateSaved(saved.name));
  }

  Future<void> _duplicateTemplate(PreShowLibrary lib, PreShowTemplate t) async {
    final host = AppScope.of(context).settings!;
    final name = _s.pg.copyName(t.name);
    final copy = t.copyWith(id: lib.freeId(VenueFile.idFrom(name)), name: name);
    lib.save(copy);
    await host.preShowsChanged(copy.id, 'duplicated');
    if (mounted) _venueNote(_s.pg.templateSaved(copy.name));
  }

  Future<void> _copyForVenue(PreShowLibrary lib, PreShowTemplate t, String venue) async {
    final host = AppScope.of(context).settings!;
    lib.save(t, venue: venue);
    await host.preShowsChanged(t.id, 'venue_copy');
    if (mounted) _venueNote(_s.pg.copiedForVenue(t.name));
  }

  Future<void> _deleteTemplate(PreShowLibrary lib, PreShowTemplate t, {String? venue}) async {
    final host = AppScope.of(context).settings!;
    final s = _s;
    final ok = await askYesNo(context, title: s.pg.deleteTemplateTitle(t.name), body: s.pg.deleteTemplateBody(lib.dir), yes: s.pg.delete, no: s.cancel);
    if (!ok || !mounted) return;
    lib.delete(t.id, venue: venue);
    await host.preShowsChanged(t.id, 'deleted');
    if (mounted) _venueNote(s.pg.templateDeleted(t.name));
  }
}
