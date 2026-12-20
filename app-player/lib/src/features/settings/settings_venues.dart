// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// The Settings window's Venues group (0.32.0, P11x; ADR-0027 point 1): which venue the open show uses
// (show file, at Save, only when nothing is loaded, armed or playing) and the laptop's venue library
// (new, edit, duplicate, delete, import with a diff, export without secrets; each acts at once, as a
// skin import does). Part of settings_window.dart.
part of 'settings_window.dart';

extension _Venues on _SettingsWindowState {
  List<Widget> _venues(BuildContext context, AppStrings s) {
    final scope = AppScope.of(context);
    final host = scope.settings;
    final lib = host?.venues;
    final ve = s.ve;
    final k = Skin.of(context);
    if (host == null || lib == null) return [_hint(context, ve.noLibrary, key: const Key('settings-venues-none'))];
    final blocked = host.venueBlocked;
    final chosen = d.showValue('venue') as String?;
    final saved = d.show == null ? null : (d.show!.changed('venue') ? null : chosen);
    final list = lib.venues;
    final canChoose = d.show != null && blocked == null;
    final current = chosen == null ? null : lib.venue(chosen);
    return [
      _section(context, ve.thisShowHeading, hint: ve.thisShowHint, [
        if (blocked != null) _hint(context, s.msg(blocked), key: const Key('settings-venue-blocked'), color: k.c.warning),
        _setting(
          context,
          s,
          SettingHome.show,
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ChoiceRow(
              key: const Key('settings-venue-none'),
              label: ve.noVenue,
              selected: chosen == null,
              onTap: canChoose ? () => _setShow('venue', null) : null,
            ),
            for (final v in list)
              ChoiceRow(
                key: Key('settings-venue-use-${v.id}'),
                label: ve.useLabel(v.name, v.place),
                selected: chosen == v.id,
                onTap: canChoose ? () => _setShow('venue', v.id) : null,
              ),
            if (chosen != null && current == null)
              _hint(context, ve.missing(chosen), key: const Key('settings-venue-missing'), color: k.c.warning),
          ]),
        ),
        if (current != null) _hint(context, ve.gives(_gives(ve, current)), key: const Key('settings-venue-gives')),
        if (chosen != saved && d.show != null) _hint(context, ve.switchAtSave, color: k.c.accentForeground),
        _hint(context, ve.precedence),
      ]),
      _section(context, ve.libraryHeading, hint: ve.libraryHint(lib.dir), [
        Wrap(spacing: k.s.s, runSpacing: k.s.s, children: [
          FilledButton.icon(
            key: const Key('settings-venue-new'),
            onPressed: () => _editVenue(lib, null),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: Text(ve.newVenue),
          ),
          OutlinedButton.icon(
            key: const Key('settings-venue-import'),
            onPressed: () => _importVenue(lib),
            icon: const Icon(Icons.file_open_outlined, size: 18),
            label: Text(ve.importVenue),
          ),
        ]),
        if (list.isEmpty) _hint(context, ve.empty, key: const Key('settings-venues-empty')),
        for (final v in list) _venueRow(context, s, lib, v, inUse: saved == v.id, blocked: blocked),
        for (final p in lib.problems) _hint(context, ve.badFile(p.file, p.problems.join('; ')), color: k.c.warning),
        if (lib.secrets.problem != null) _hint(context, ve.secretsUnreadable, color: k.c.warning),
      ]),
    ];
  }

  /// What venue [v] gives a show, in words (the settings it has).
  String _gives(VenueText ve, Venue v) => [
        if (v.screen != null) ve.givesDisplay(v.screen!),
        if (v.lagMs != null) ve.givesLag(v.lagMs!),
        if (v.pjlinkHost != null) ve.givesPjlink(v.pjlinkHost!),
        if (v.kitUrl != null) ve.givesKit(v.kitUrl!),
        if (v.presentationMs != null) ve.givesT(v.presentationMs!),
        if (v.namesVenue != null) ve.givesNames(v.namesVenue!),
        if (v.hubProfile != null) ve.givesProfile(v.hubProfile!),
        if (v.intermissionMin != null) ve.givesIntermission(v.intermissionMin!),
        if (v.walkInHolding != null) ve.givesWalkIn,
        if (v.cueTargets.isNotEmpty) ve.cueTargets(v.cueTargets.keys.toList()),
        if (v.lights != LightsVia.none) '${ve.lightsVia}: ${ve.lightsName(v.lights)}',
        if (v.sound != SoundVia.none) '${ve.soundVia}: ${ve.soundName(v.sound)}',
      ].join('; ');

  Widget _venueRow(BuildContext context, AppStrings s, VenueLibrary lib, Venue v, {required bool inUse, Msg? blocked}) {
    final k = Skin.of(context);
    final c = k.c;
    final ve = s.ve;
    final locked = inUse && blocked != null;
    final pw = lib.secrets.has(v.id, 'pjlink_password');
    return Container(
      key: Key('settings-venue-${v.id}'),
      padding: EdgeInsets.all(k.s.m),
      decoration: BoxDecoration(
        color: inUse ? c.selection : c.panel,
        border: Border.all(color: inUse ? c.accentBorder : c.border),
        borderRadius: BorderRadius.circular(k.r.m),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(v.name, style: k.text(k.t.body, c.textPrimary))),
          if (inUse) Text(ve.inUse, style: k.text(k.t.caption, c.accentForeground)),
        ]),
        Text([v.id, if (v.place.isNotEmpty) v.place, if (pw) ve.passwordKept].join('  ·  '), style: k.text(k.t.bodySmall, c.textSecondary)),
        if (_gives(ve, v).isNotEmpty) Text(_gives(ve, v), style: k.text(k.t.bodySmall, c.textSecondary)),
        SizedBox(height: k.s.s),
        Wrap(spacing: k.s.s, runSpacing: k.s.xs, children: [
          OutlinedButton(
              key: Key('settings-venue-edit-${v.id}'), onPressed: locked ? null : () => _editVenue(lib, v), child: Text(ve.edit)),
          OutlinedButton(key: Key('settings-venue-duplicate-${v.id}'), onPressed: () => _duplicateVenue(lib, v), child: Text(ve.duplicate)),
          OutlinedButton(key: Key('settings-venue-export-${v.id}'), onPressed: () => _exportVenue(lib, v), child: Text(ve.export)),
          // 0.34.0 (P12a): the route's settings, the technician's confirmations, the test.
          OutlinedButton(key: Key('settings-venue-lights-${v.id}'), onPressed: () => _venueLights(lib, v), child: Text(s.li.open)),
          // 0.35.0 (P12b): the sound processor's settings, the confirmation, the test.
          OutlinedButton(key: Key('settings-venue-sound-${v.id}'), onPressed: () => _venueSound(lib, v), child: Text(s.so.open)),
          // 0.49.0 (item 31, fix 3): Destructive (red outline, red words)
          OutlinedButton(
              key: Key('settings-venue-delete-${v.id}'),
              style: destructiveStyle(k),
              onPressed: locked ? null : () => _deleteVenue(lib, v),
              child: Text(ve.delete)),
        ]),
      ]),
    );
  }

  AppStrings get _s => _strings(AppScope.of(context));

  void _venueNote(String text) {
    _refresh(() => _note = text);
    announce(context, text);
  }

  Future<void> _editVenue(VenueLibrary lib, Venue? v) async {
    final host = AppScope.of(context).settings!;
    final saved = await showVenueEditor(context, library: lib, venue: v);
    if (saved == null || !mounted) return;
    await host.venueChanged(saved.id, 'saved');
    if (mounted) _venueNote(_s.ve.saved(saved.name));
  }

  Future<void> _venueLights(VenueLibrary lib, Venue v) async {
    final host = AppScope.of(context).settings!;
    final saved = await showLightsWindow(context, library: lib, venue: v);
    if (!saved || !mounted) return;
    await host.venueChanged(v.id, 'lights');
    if (mounted) _venueNote(_s.li.saved);
  }

  Future<void> _venueSound(VenueLibrary lib, Venue v) async {
    final host = AppScope.of(context).settings!;
    final saved = await showSoundWindow(context, library: lib, venue: v);
    if (!saved || !mounted) return;
    await host.venueChanged(v.id, 'sound');
    if (mounted) _venueNote(_s.so.saved);
  }

  Future<void> _duplicateVenue(VenueLibrary lib, Venue v) async {
    final host = AppScope.of(context).settings!;
    final copy = lib.duplicate(v.id, name: _s.ve.copyName(v.name));
    await host.venueChanged(copy.id, 'duplicated');
    if (mounted) _venueNote(_s.ve.duplicated(copy.name));
  }

  Future<void> _exportVenue(VenueLibrary lib, Venue v) async {
    final host = AppScope.of(context).settings!;
    final path = await host.pickVenueExport(VenueFile.fileName(v.id));
    if (path == null || !mounted) return;
    try {
      lib.export(v.id, path);
      _venueNote(_s.ve.exported(v.name, path));
    } catch (e) {
      _venueNote(_s.ve.notWritten('$e'));
    }
  }

  Future<void> _deleteVenue(VenueLibrary lib, Venue v) async {
    final host = AppScope.of(context).settings!;
    final s = _s;
    final ok = await askYesNo(context,
        title: s.ve.deleteTitle(v.name), body: s.ve.deleteBody(lib.dir), yes: s.ve.delete, no: s.cancel, destructive: true);
    if (!ok || !mounted) return;
    lib.delete(v.id);
    await host.venueChanged(v.id, 'deleted');
    if (mounted) _venueNote(s.ve.deleted(v.name));
  }

  Future<void> _importVenue(VenueLibrary lib) async {
    final host = AppScope.of(context).settings!;
    final s = _s;
    final path = await host.pickVenueFile();
    if (path == null || !mounted) return;
    final VenueImport i;
    try {
      i = lib.readImport(path);
    } on VenueFileException catch (e) {
      if (mounted) await showMessage(context, s.ve.importRefused, [path, for (final p in e.problems) s.showProblem(p)]);
      return;
    }
    if (!mounted) return;
    var choice = ImportChoice.replace;
    if (!i.isNew && !i.same) {
      final inUse = (d.show == null ? null : d.showValue('venue')) == i.venue.id || AppScope.of(context).playback.state.show.venue?.id == i.venue.id;
      final blocked = inUse ? host.venueBlocked : null;
      choice = await showImportDiff(context, i, replaceBlocked: blocked == null ? null : s.msg(blocked));
    }
    if (choice == ImportChoice.cancel || !mounted) return;
    final v = lib.commitImport(i, asNew: choice == ImportChoice.keepBoth);
    await host.venueChanged(v.id, 'imported');
    if (!mounted) return;
    _venueNote(i.same ? s.ve.importSame(v.name) : (i.isNew || choice == ImportChoice.keepBoth ? s.ve.imported(v.name) : s.ve.replaced(v.name)));
  }
}
