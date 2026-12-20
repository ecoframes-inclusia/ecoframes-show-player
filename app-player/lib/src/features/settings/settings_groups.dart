// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// The Settings window's groups (0.20.0, P11i): what each one shows, from today's Settings, Show
// settings (Ctrl+E), the workspace and the checks. Part of settings_window.dart.
part of 'settings_window.dart';

extension _Groups on _SettingsWindowState {
  List<Widget> _groupBody(BuildContext context, AppStrings s, SettingsGroup g) => switch (g) {
        SettingsGroup.general => _general(context, s),
        // 0.48.0 (P14, item 15): the festival plan
        SettingsGroup.guests => [
            _section(context, s.us.planHeading, hint: s.us.planHint, [
              _setting(
                context,
                s,
                SettingHome.laptop,
                FestivalPlanEditor(
                  plan: d.laptop[LaptopDraft.festivalPlan]! as FestivalPlan,
                  onChanged: (p) => _setLaptop(LaptopDraft.festivalPlan, p),
                ),
              ),
            ]),
          ],
        SettingsGroup.venues => _venues(context, s),
        SettingsGroup.projector => _projector(context, s),
        SettingsGroup.audio => _audio(context, s),
        SettingsGroup.kit => _kit(context, s),
        SettingsGroup.playback => _playback(context, s),
        SettingsGroup.showDay => _showDay(context, s),
        SettingsGroup.preShow => _preShows(context, s),
        SettingsGroup.files => _files(context, s),
        SettingsGroup.keyboard => _keyboard(context, s),
      };

  /// 0.50.0 (P16, item 23a): what the search looks through in [g]: its sections' headings.
  List<String> _sectionsOf(AppStrings s, SettingsGroup g) => switch (g) {
        SettingsGroup.general => [
            s.se.thisShow, s.us.levelHeading, s.languageHeading, s.pc.textSizeHeading, s.us.prepTitle, s.skinHeading, //
            s.se.monitorHeading, s.showModeHeading,
          ],
        SettingsGroup.guests => [s.us.planHeading],
        SettingsGroup.venues => [s.se.groupName(g), s.se.groupHint(g)],
        SettingsGroup.projector => [s.se.displayHeading, s.se.idleHeading, s.se.lookHeading, s.pjlinkHeading, s.pf.profilesHeading, s.se.epsonHeading],
        SettingsGroup.audio => [s.se.hallHeading, s.se.laptopHeading, s.vo.hallSettingHeading, s.se.soundCheckHeading],
        SettingsGroup.kit => [s.se.kitHeading, s.se.hallLineHeading, s.se.namesHeading, s.se.pinHeading, s.se.lightsHeading],
        SettingsGroup.playback => [s.se.newFilmsHeading, s.se.autoPlayHeading, s.se.splitHeading, s.se.intermissionHeading, s.vo.autoHeading],
        SettingsGroup.showDay => [s.se.timeZoneHeading, s.se.timedHeading, s.vo.autoHeading, s.se.checksHeading, s.se.reportHeading, s.remoteHeading],
        SettingsGroup.preShow => [s.se.groupName(g), s.se.groupHint(g)],
        SettingsGroup.files => [s.se.stateFolder, s.se.showFile],
        SettingsGroup.keyboard => [s.shortcutsTitle, s.pc.textSizeHeading],
      };

  // ---- the parts every group uses ---------------------------------------------------------------

  /// A heading, its hint, then the settings.
  Widget _section(BuildContext context, String heading, List<Widget> children, {String? hint}) {
    final k = Skin.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: k.s.xl),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // 0.49.0 (item 31, fix 6): the capitals made by the widget
        CapsText(heading, header: true),
        if (hint != null) ...[
          SizedBox(height: k.s.xs),
          Text(hint, style: k.text(k.t.bodySmall, k.c.textSecondary)),
        ],
        SizedBox(height: k.s.m),
        // 0.49.0 (item 31, fix 10): 12 px between field rows
        for (final c in children) Padding(padding: EdgeInsets.only(bottom: k.s.l), child: c),
      ]),
    );
  }

  /// A setting with its label (where it is kept) on the right.
  Widget _setting(BuildContext context, AppStrings s, SettingHome home, Widget child, {Key? key}) {
    final k = Skin.of(context);
    return Row(key: key, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(child: child),
      SizedBox(width: k.s.l),
      Padding(padding: const EdgeInsets.only(top: 6), child: HomeChip(home, strings: s)),
    ]);
  }

  bool _showEditable(String f) =>
      d.show != null && !(AppScope.of(context).playback.state.locked && outputFields.contains(f));

  String? _showProblem(AppStrings s, String f) {
    final p = d.show?.problemFor(f);
    return p == null ? null : s.showProblem(p);
  }

  /// A typed setting of the show file (its key: `settings-<field>`).
  Widget _showField(AppStrings s, String f, String label, String hint, {bool obscure = false, FocusNode? focus}) => TextField(
        key: Key('settings-$f'),
        controller: _text[f],
        focusNode: focus,
        enabled: _showEditable(f),
        obscureText: obscure,
        decoration: InputDecoration(labelText: label, helperText: hint.isEmpty ? null : hint, errorText: _showProblem(s, f), errorMaxLines: 3),
        onChanged: (v) => _setShow(f, _showText[f]!(v)),
      );

  String? _laptopProblem(AppStrings s, String f) => switch (d.laptop.problemOf(f)) {
        null => null,
        LaptopProblem.port => s.remoteBadPort,
        LaptopProblem.address => d.laptop.badAddresses.map(s.remoteBadAddress).join('; '),
        LaptopProblem.fade => s.secondsProblem(NewItemDefaults.maxFadeS),
        LaptopProblem.overlap => s.secondsProblem(NewItemDefaults.maxOverlapS),
        LaptopProblem.minutes => s.intermissionMinutesProblem,
      };

  /// A typed setting of the laptop.
  Widget _laptopField(AppStrings s, String f, String label, String hint, {Key? key}) => TextField(
        key: key ?? Key('settings-$f'),
        controller: _text[f],
        decoration: InputDecoration(labelText: label, helperText: hint.isEmpty ? null : hint, errorText: _laptopProblem(s, f), errorMaxLines: 3),
        onChanged: (v) => _setLaptop(f, v),
      );

  Widget _hint(BuildContext context, String text, {Key? key, Color? color}) {
    final k = Skin.of(context);
    return Text(text, key: key, style: k.text(k.t.bodySmall, color ?? k.c.textSecondary));
  }

  CheckResult? _check(String id) => AppScope.of(context).checks.results.where((r) => r.id == id).firstOrNull;

  // ---- General ----------------------------------------------------------------------------------

  List<Widget> _general(BuildContext context, AppStrings s) {
    final scope = AppScope.of(context);
    final ws = scope.workspace;
    final lang = d.laptop[LaptopDraft.language]! as LanguageChoice;
    final skinId = d.laptop[LaptopDraft.skin]! as String;
    final always = d.laptop[LaptopDraft.showMode]! as bool;
    final monitorOn = d.laptop[LaptopDraft.monitorAtStart]! as bool;
    final k = Skin.of(context);
    final level = d.laptop[LaptopDraft.userLevel]! as UserLevel;
    return [
      _section(context, s.se.thisShow, [
        _setting(context, s, SettingHome.show, _showField(s, 'title', s.showTitle, '', focus: _titleFocus)),
      ]),
      // 0.47.0 (P13, spec items 11 and 13): the one user level of this laptop; the title bar shows it (after the
      // show's title: Tab still reaches the title first).
      _section(context, s.us.levelHeading, hint: s.us.levelHint, [
        _setting(
          context,
          s,
          SettingHome.laptop,
          Column(children: [
            for (final l in UserLevel.values)
              ChoiceRow(
                key: Key('settings-level-${l.json}'),
                label: s.us.levelDescription(l),
                selected: level == l,
                onTap: () => _setLaptop(LaptopDraft.userLevel, l),
              ),
          ]),
        ),
      ]),
      _section(context, s.languageHeading, hint: s.languageHint, [
        _setting(
          context,
          s,
          SettingHome.laptop,
          Column(children: [
            for (final l in LanguageChoice.values)
              ChoiceRow(
                key: Key('language-${l.json}'),
                label: switch (l) {
                  LanguageChoice.system => s.languageSystem(s.languageName(ws.systemLanguage)),
                  LanguageChoice.en => s.languageName('en'),
                  LanguageChoice.el => s.languageName('el'),
                },
                selected: lang == l,
                onTap: () => _setLaptop(LaptopDraft.language, l),
              ),
          ]),
        ),
      ]),
      // 0.50.0 (P16, item 23f): the text size of the whole app on this laptop (also Ctrl + / Ctrl -)
      _section(context, s.pc.textSizeHeading, hint: s.pc.textSizeHint(textSizeKeyLabel, textSizeResetKeyLabel), [
        _setting(
          context,
          s,
          SettingHome.laptop,
          Align(
            alignment: Alignment.centerLeft,
            child: ToggleRow<double>(
              key: const Key('settings-text-size'),
              segments: [
                for (final v in WorkspaceState.textScales) ToggleSegment(value: v, label: s.pc.percent((v * 100).round())),
              ],
              selected: {d.laptop[LaptopDraft.textScale]! as double},
              onSelectionChanged: (m) => _setLaptop(LaptopDraft.textScale, m.first),
            ),
          ),
        ),
      ]),
      // 0.50.0 (P16, item 23g): Prepare this laptop (item 30) has its place here
      _section(context, s.us.prepTitle, hint: s.pc.prepHint, [
        _setting(
          context,
          s,
          SettingHome.laptop,
          Align(
            alignment: Alignment.centerLeft,
            child: SkinButton(
              key: const Key('settings-prepare-laptop'),
              label: '${s.us.prepButton}...',
              icon: Icons.laptop_windows_outlined,
              onPressed: () => unawaited(showPrepareLaptop(context)),
            ),
          ),
        ),
      ]),
      _section(context, s.skinHeading, hint: s.skinHint, [
        _setting(
          context,
          s,
          SettingHome.laptop,
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final skin in ws.skins.skins)
              SkinOption(
                skin: skin,
                name: s.skinName(skin),
                description: ws.skins.isUser(skin.id)
                    ? '${s.skinDescription(skin)}${skin.description.isEmpty ? '' : ' '}(${s.skinImportedTag})'
                    : s.skinDescription(skin),
                selected: skin.id == skinId,
                onTap: () => _setLaptop(LaptopDraft.skin, skin.id),
                // An imported skin can be removed again (P8): the file at once.
                onRemove: ws.skins.isUser(skin.id) ? () => _removeSkin(skin.id) : null,
                removeLabel: s.skinRemove(s.skinName(skin)),
              ),
            if (ws.skins.problems.isNotEmpty) _hint(context, ws.skins.problems.join('\n'), color: k.c.danger),
            if (ws.pickSkinFile != null)
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  key: const Key('skin-import'),
                  onPressed: () => _importSkin(s),
                  icon: const Icon(Icons.file_open_rounded, size: 18),
                  label: Text(s.skinImport),
                ),
              ),
          ]),
        ),
      ]),
      _section(context, s.se.monitorHeading, hint: s.se.monitorHint, [
        _setting(
          context,
          s,
          SettingHome.laptop,
          Column(children: [
            ChoiceRow(
                key: const Key('settings-monitor-off'),
                label: s.se.monitorOff,
                selected: !monitorOn,
                onTap: () => _setLaptop(LaptopDraft.monitorAtStart, false)),
            ChoiceRow(
                key: const Key('settings-monitor-on'),
                label: s.se.monitorOn,
                selected: monitorOn,
                onTap: () => _setLaptop(LaptopDraft.monitorAtStart, true)),
          ]),
        ),
      ]),
      // Show mode for this window and its full screen (P7), when the app has it.
      if (scope.showMode != null)
        _section(context, s.showModeHeading, hint: s.showModeHint, [
          _setting(
            context,
            s,
            SettingHome.laptop,
            Column(children: [
              ChoiceRow(
                  key: const Key('show-mode-film'),
                  label: s.showModeWhileFilm,
                  selected: !always,
                  onTap: () => _setLaptop(LaptopDraft.showMode, false)),
              ChoiceRow(
                  key: const Key('show-mode-always'),
                  label: s.showModeAlways,
                  selected: always,
                  onTap: () => _setLaptop(LaptopDraft.showMode, true)),
            ]),
          ),
          _setting(
            context,
            s,
            SettingHome.laptop,
            MergeSemantics(
              key: const Key('operator-full-screen'),
              child: SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: d.laptop[LaptopDraft.fullScreen]! as bool,
                title: Text(s.operatorFullScreen),
                subtitle: Text(s.operatorFullScreenHint, style: k.text(k.t.bodySmall, k.c.textSecondary)),
                onChanged: (v) => _setLaptop(LaptopDraft.fullScreen, v),
              ),
            ),
          ),
        ]),
    ];
  }

  // ---- Projector --------------------------------------------------------------------------------

  List<Widget> _projector(BuildContext context, AppStrings s) {
    final k = Skin.of(context);
    final check = _check('projector');
    final pic = d.showValue('holding_picture') as String?;
    final host = d.showValue('projector.pjlink.host');
    return [
      _section(context, s.se.displayHeading, [
        _setting(
          context,
          s,
          SettingHome.show,
          FieldPair(
            _showField(s, 'projector.screen', s.projectorDisplay, s.projectorDisplayHint),
            CheckboxListTile(
              key: const Key('settings-fullscreen'),
              contentPadding: EdgeInsets.zero,
              value: d.showValue('projector.fullscreen') != false,
              title: Text(s.fullscreen),
              onChanged: _showEditable('projector.fullscreen') ? (v) => _setShow('projector.fullscreen', v ?? true) : null,
            ),
          ),
        ),
        // 0.57.3 (Q2): the display's rate follows each film (absent = per film)
        _setting(
          context,
          s,
          SettingHome.show,
          MergeSemantics(
            key: const Key('settings-display_rate'),
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: d.showValue('display_rate') != 'off',
              title: Text(s.se.displayRate),
              subtitle: Text(s.se.displayRateHint, style: k.text(k.t.bodySmall, k.c.textSecondary)),
              onChanged: _showEditable('display_rate') ? (v) => _setShow('display_rate', v ? 'per_film' : 'off') : null,
            ),
          ),
        ),
        // 0.49.0 (P15, item 26a): the display by its name and number; choosing one records both
        if (AppScope.of(context).projector.finding != null)
          _setting(
            context,
            s,
            SettingHome.show,
            ProjectorScreenChoice(
              number: d.showValue('projector.screen') is int ? d.showValue('projector.screen')! as int : null,
              identity: ScreenIdentity.fromJson(d.showValue('projector.screen_id')),
              enabled: _showEditable('projector.screen'),
              onChosen: (i, id) {
                _text['projector.screen']!.text = '$i';
                _setShow('projector.screen', i);
                _setShow('projector.screen_id', id?.toJson());
              },
            ),
          ),
        _setting(context, s, SettingHome.show, _showField(s, 'sync.projector_lag_ms', s.projectorLag, s.projectorLagHint)),
        if (check != null) CheckLine(result: check, strings: s),
      ]),
      _section(context, s.se.idleHeading, [
        _setting(
          context,
          s,
          SettingHome.show,
          PathField(
            key: const Key('settings-holding'),
            label: s.holdingPicture,
            path: pic,
            empty: s.holdingNone,
            error: _showProblem(s, 'holding_picture'),
            buttons: [
              OutlinedButton(onPressed: d.show == null ? null : _pickPicture, child: Text(s.choose)),
              TextButton(onPressed: d.show == null || pic == null ? null : () => _setShow('holding_picture', null), child: Text(s.clear)),
            ],
          ),
        ),
        _setting(
          context,
          s,
          SettingHome.show,
          CheckboxListTile(
            key: const Key('settings-slide'),
            contentPadding: EdgeInsets.zero,
            value: d.showValue('holding_slide.on') == true,
            title: Text(s.holdingSlide),
            subtitle: Text(s.holdingSlideHint, style: TextStyle(fontSize: k.t.label)),
            onChanged: d.show == null ? null : (v) => _setShow('holding_slide.on', v ?? false),
          ),
        ),
      ]),
      // 0.44.0 (P12m): the festival's look on the slides the player makes
      _section(context, s.se.lookHeading, hint: s.se.lookHint, [
        _setting(
          context,
          s,
          SettingHome.show,
          SlideLookFields(
            keyPrefix: 'settings',
            controller: (key) => _text['slide_look.$key']!,
            onChanged: (key) => _setShow('slide_look.$key', _showText['slide_look.$key']!(_text['slide_look.$key']!.text)),
            problemOf: (key) => _showProblem(s, 'slide_look.$key'),
            inherited: _venueLook(),
            enabled: d.show != null,
            preview: AppScope.of(context).editor == null || d.show == null
                ? null
                : (look) => AppScope.of(context).editor!.previewSlides(look, venueId: d.showValue('venue') as String?),
          ),
        ),
      ]),
      _section(context, s.pjlinkHeading, [
        _setting(
          context,
          s,
          SettingHome.show,
          FieldPair(
            _showField(s, 'projector.pjlink.host', s.pjlinkHost, s.pf.hostHint),
            _showField(s, 'projector.pjlink.port', s.pjlinkPort, s.pjlinkPortHint),
          ),
        ),
        _setting(
          context,
          s,
          SettingHome.show,
          FieldPair(
            _showField(s, 'projector.pjlink.password', s.pjlinkPassword, s.pjlinkPasswordHint, obscure: true),
            CheckboxListTile(
              key: const Key('settings-pjlink-power'),
              contentPadding: EdgeInsets.zero,
              value: d.showValue('projector.pjlink.power_on_at_arm') == true,
              title: Text(s.pjlinkPowerOnAtArm),
              subtitle: Text(s.pjlinkPowerOnAtArmHint, style: TextStyle(fontSize: k.t.label)),
              onChanged: d.show == null || host == null ? null : (v) => _setShow('projector.pjlink.power_on_at_arm', v ?? false),
            ),
          ),
        ),
        // 0.49.0 (P15, items 26 and 26b): the projector in use and how it was found, Find now
        const ProjectorFoundLine(),
      ]),
      // 0.49.0 (P15, item 27): the projector profiles (data files) and Import
      _section(context, s.pf.profilesHeading, hint: s.pf.profilesHint, [
        _setting(context, s, SettingHome.laptop, const ProjectorProfilesSection()),
      ]),
      _section(context, s.se.epsonHeading, [
        for (final n in s.se.epsonNotes) _hint(context, '•  $n'),
      ]),
    ];
  }

  /// 0.44.0 (P12m): the look of the venue the show names (what an empty field takes).
  Map<String, Object?> _venueLook() {
    final id = d.showValue('venue');
    final v = id is String ? AppScope.of(context).settings?.venues?.venue(id) : null;
    final look = v?.json['slide_look'];
    return look is Map<String, Object?> ? look : const {};
  }

  Future<void> _pickPicture() async {
    final ed = AppScope.of(context).editor;
    if (ed == null) return;
    final files = await ed.pickFiles(PickKind.picture);
    if (files.isNotEmpty) _setShow('holding_picture', files.first.replaceAll(r'\', '/'));
  }

  // ---- Audio ------------------------------------------------------------------------------------

  /// 0.49.0 (P15, item 33): Keep for the venue: the card and its routing into the show's venue file (every show in this
  /// hall gets them); null when the show has no venue in this laptop's library.
  Future<void> Function(Map<String, Object?>)? _keepCardForVenue(AppScope scope) {
    final host = scope.settings;
    final lib = host?.venues;
    final sv = scope.playback.state.show.venue;
    final v = sv == null ? null : lib?.venue(sv.id);
    if (host == null || lib == null || v == null) return null;
    return (card) async {
      lib.save(v.copyWith({'audio.card': card}));
      await host.venueChanged(v.id, 'saved');
    };
  }

  List<Widget> _audio(BuildContext context, AppStrings s) {
    final k = Skin.of(context);
    final scope = AppScope.of(context);
    final host = scope.settings;
    final out = soundValue(d.showValue('audio.output'), d.showValue('audio.laptop_output'));
    final ch = d.showValue('audio.channels');
    final check = _check('hub_card');
    final chosen = d.laptop[LaptopDraft.laptopOutput] as String?;
    final found = _outputs ?? const <String>[];
    if (_outputs == null && host != null && !_outputsLoading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_lookForOutputs());
      });
    }
    return [
      _section(context, s.se.hallHeading, [
        _setting(
          context,
          s,
          SettingHome.show,
          FieldPair(
            DropdownButtonFormField<String>(
              key: const Key('settings-output'),
              initialValue: out,
              isExpanded: true,
              icon: const DropArrow(),
              decoration: InputDecoration(labelText: s.soundOutput, errorText: _showProblem(s, 'audio.output')),
              // 0.42.1: the laptop's outputs for rehearsals and demos, marked as not Inclusia
              items: soundItems(s, out, found),
              onChanged: _showEditable('audio.output')
                  ? (v) {
                      if (v == null) return;
                      final (output, name) = soundChoice(v);
                      _setShow('audio.output', output);
                      _setShow('audio.laptop_output', name);
                    }
                  : null,
            ),
            InputDecorator(
              decoration: InputDecoration(labelText: s.channels, errorText: _showProblem(s, 'audio.channels')),
              // 0.49.0 (item 31, fix 4): the shared toggles, in-field size
              child: Align(
                alignment: Alignment.centerLeft,
                child: ToggleRow<int>(
                  key: const Key('settings-channels'),
                  size: ButtonSize.field,
                  segments: [for (final n in [4, 8, if (ch == 16) 16]) ToggleSegment(value: n, label: s.channelsLabel(n))],
                  selected: {ch == 16 ? 16 : (ch == 8 ? 8 : 4)},
                  onSelectionChanged: _showEditable('audio.channels') ? (v) => _setShow('audio.channels', v.first) : null,
                ),
              ),
            ),
          ),
        ),
        // 0.43.0 (P12l): the hall output for Automatic and the hall output only
        if (usesHallOutput(out)) ...[
          _setting(
            context,
            s,
            SettingHome.show,
            DropdownButtonFormField<String>(
              key: const Key('settings-hall-output'),
              initialValue: (d.showValue('audio.hall_output') as String?) ?? '',
              isExpanded: true,
              icon: const DropArrow(),
              decoration: InputDecoration(labelText: s.hallOutput, errorText: _showProblem(s, 'audio.hall_output')),
              items: hallItems(s, d.showValue('audio.hall_output') as String?, found),
              onChanged: _showEditable('audio.hall_output')
                  ? (v) => _setShow('audio.hall_output', v == null || v.isEmpty ? null : v)
                  : null,
            ),
          ),
          _hint(context, s.se.hallOutputHint, key: const Key('settings-hall-hint')),
          _hint(context, s.audioWhy(scope.playback.state.show.audio, scope.playback.state.soundNote, gainDb: scope.playback.state.show.hallGainDb),
              key: const Key('settings-sound-now')),
          // 0.45.0 (P12n): the venue's level, as the hall output applies it
          if (scope.playback.state.show.venue?.venue case final v? when v.at('audio.output_gain_db') is num)
            _hint(context, '${s.msg(hallLevelMsg((v.at('audio.output_gain_db')! as num).toDouble(), hall: true))}. ${s.se.levelFromVenue(v.name)}',
                key: const Key('settings-hall-level')),
          if (_check('sound_output') case final c?) CheckLine(result: c, strings: s),
        ] else if (out == AudioOutput.card.json) ...[
          // 0.49.0 (P15, item 33): any multichannel sound card: which, its routing, kept per venue; the laptop's devices
          _setting(
            context,
            s,
            SettingHome.show,
            SoundCardSettings(
              value: d.showValue('audio.card'),
              usbChannels: ch is int ? ch : 4,
              layout: ch == 8 && scope.playback.state.show.extra[usbLayoutKey] == 'mono8' ? 'mono8' : (ch == 8 ? 'pairs' : null),
              editable: _showEditable('audio.card'),
              onChanged: (v) => _setShow('audio.card', v),
              host: host is SoundCardHost ? host as SoundCardHost : null,
              venueName: scope.playback.state.show.venue?.venue?.name,
              onKeepForVenue: _keepCardForVenue(scope),
            ),
          ),
          if (_check('sound_card') case final c?) CheckLine(result: c, strings: s),
        ] else
          _hint(context, s.se.hubDevice(scope.playback.state.show.audio.device), key: const Key('settings-hub-device')),
        if (check != null) CheckLine(result: check, strings: s),
      ]),
      _section(context, s.se.laptopHeading, hint: s.se.laptopOutputHint, [
        _setting(
          context,
          s,
          SettingHome.laptop,
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(s.se.laptopOutput, style: k.text(k.t.body, k.c.textPrimary)),
            SizedBox(height: k.s.s),
            ChoiceRow(
              key: const Key('settings-laptop-auto'),
              label: s.se.laptopAuto,
              selected: chosen == null,
              onTap: () => _setLaptop(LaptopDraft.laptopOutput, null),
            ),
            for (final name in found)
              ChoiceRow(
                key: Key('settings-laptop-$name'),
                label: name,
                selected: chosen == name,
                onTap: () => _setLaptop(LaptopDraft.laptopOutput, name),
              ),
            if (chosen != null && !found.contains(chosen))
              ChoiceRow(key: Key('settings-laptop-$chosen'), label: s.se.laptopMissing(chosen), selected: true, onTap: null),
            if (host == null)
              _hint(context, s.se.notHere)
            else if (_outputs != null && found.isEmpty)
              _hint(context, s.se.laptopNone, key: const Key('settings-laptop-none'), color: k.c.warning),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('settings-laptop-look'),
                onPressed: host == null || _outputsLoading ? null : _lookForOutputs,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: Text(s.se.laptopLookAgain),
              ),
            ),
          ]),
        ),
      ]),
      _section(context, s.caps(s.vo.hallSettingHeading), hint: s.vo.hallSettingHint, [
        _setting(
          context,
          s,
          SettingHome.laptop,
          Column(children: [
            for (final h in HallVoice.values)
              ChoiceRow(
                key: Key('settings-announce-hall-${h.json}'),
                label: s.vo.hallChoice(h),
                selected: d.laptop[LaptopDraft.announceHall] == h,
                onTap: () => _setLaptop(LaptopDraft.announceHall, h),
              ),
          ]),
        ),
      ]),
      _section(context, s.se.soundCheckHeading, [
        _hint(context, s.soundLevels),
        _hint(context, s.se.soundCheckFixed),
      ]),
    ];
  }

  /// 0.21.0 (P11j): a switch of the automatic announcements (the show file's; absent = off).
  Widget _announceSwitch(BuildContext context, AppStrings s, String f, String title, String hint) {
    final k = Skin.of(context);
    return _setting(
      context,
      s,
      SettingHome.show,
      MergeSemantics(
        key: Key('settings-$f'),
        child: SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: d.showValue(f) == true,
          title: Text(title),
          subtitle: Text(hint, style: k.text(k.t.bodySmall, k.c.textSecondary)),
          onChanged: _showEditable(f) ? (v) => _setShow(f, v) : null,
        ),
      ),
    );
  }

  // ---- Kit --------------------------------------------------------------------------------------

  /// 0.24.0 (P11o): the broadcast names follow each film between films (absent = on).
  Widget _autoNamesSwitch(BuildContext context, AppStrings s) {
    final k = Skin.of(context);
    const f = 'auto_broadcast_names';
    return _setting(
      context,
      s,
      SettingHome.show,
      MergeSemantics(
        key: const Key('settings-$f'),
        child: SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: d.showValue(f) != false,
          title: Text(s.se.autoNames),
          subtitle: Text(s.se.autoNamesHint, style: k.text(k.t.bodySmall, k.c.textSecondary)),
          onChanged: _showEditable(f) ? (v) => _setShow(f, v) : null,
        ),
      ),
    );
  }

  /// 0.57.1 (I, our 11-22 request): the places a film leaves idle carry a later film's channel ident (music and
  /// the channel's voice) so staff can set up headsets during the film before (absent = on).
  Widget _idleChannelsSwitch(BuildContext context, AppStrings s) {
    final k = Skin.of(context);
    const f = 'idle_channels';
    return _setting(
      context,
      s,
      SettingHome.show,
      MergeSemantics(
        key: const Key('settings-$f'),
        child: SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: d.showValue(f) != 'off',
          title: Text(s.se.idleChannels),
          subtitle: Text(s.se.idleChannelsHint, style: k.text(k.t.bodySmall, k.c.textSecondary)),
          onChanged: _showEditable(f) ? (v) => _setShow(f, v ? 'ident' : 'off') : null,
        ),
      ),
    );
  }

  /// 0.57.4 (T, our switch): test sound (the idents) on the holding picture (absent = on; off: silent, as 0.57.3).
  Widget _holdingIdentsSwitch(BuildContext context, AppStrings s) {
    final k = Skin.of(context);
    const f = 'holding_idents';
    return _setting(
      context,
      s,
      SettingHome.show,
      MergeSemantics(
        key: const Key('settings-$f'),
        child: SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: d.showValue(f) != false,
          title: Text(s.se.holdingIdents),
          subtitle: Text(s.se.holdingIdentsHint, style: k.text(k.t.bodySmall, k.c.textSecondary)),
          onChanged: _showEditable(f) ? (v) => _setShow(f, v) : null,
        ),
      ),
    );
  }

  /// 0.57.2 (N): between films, with nothing loaded and the USB silent, the names may restart more broadcasts than the
  /// changed ones (absent = on).
  Widget _quietRestartSwitch(BuildContext context, AppStrings s) {
    final k = Skin.of(context);
    const f = 'names_restart_when_quiet';
    return _setting(
      context,
      s,
      SettingHome.show,
      MergeSemantics(
        key: const Key('settings-$f'),
        child: SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: d.showValue(f) != false,
          title: Text(s.se.quietRestart),
          subtitle: Text(s.se.quietRestartHint, style: k.text(k.t.bodySmall, k.c.textSecondary)),
          onChanged: _showEditable(f) ? (v) => _setShow(f, v) : null,
        ),
      ),
    );
  }

  /// 0.46.2 (P12s): this show does not write Inclusia's profile (rehearsals and tests; absent = off).
  Widget _noProfileWriteSwitch(BuildContext context, AppStrings s) {
    final k = Skin.of(context);
    const f = 'no_kit_profile_write';
    return _setting(
      context,
      s,
      SettingHome.show,
      MergeSemantics(
        key: const Key('settings-$f'),
        child: SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: d.showValue(f) == true,
          title: Text(s.se.noProfileWrite),
          subtitle: Text(s.se.noProfileWriteHint, style: k.text(k.t.bodySmall, k.c.textSecondary)),
          onChanged: _showEditable(f) ? (v) => _setShow(f, v) : null,
        ),
      ),
    );
  }

  /// 0.53.0 (P20): a switch of the hall's line out (`hall_line_out.*`; absent = [onByDefault]): the default is written as
  /// absent, so a show that keeps it has no key.
  Widget _hallLineSwitch(BuildContext context, AppStrings s, String f, String title, String hint, {bool onByDefault = false}) {
    final k = Skin.of(context);
    final raw = d.showValue(f);
    return _setting(
      context,
      s,
      SettingHome.show,
      MergeSemantics(
        key: Key('settings-$f'),
        child: SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: raw is bool ? raw : onByDefault,
          title: Text(title),
          subtitle: Text(hint, style: k.text(k.t.bodySmall, k.c.textSecondary)),
          onChanged: _showEditable(f) ? (v) => _setShow(f, v == onByDefault ? null : v) : null,
        ),
      ),
    );
  }

  /// 0.54.0 (P24, our cards of 2026-11-09): how the hall's speakers get the Original on the 16-channel card
  /// (`hall_line_out.pair`; absent = [hallPairDefault], said as the default).
  Widget _hallPairChoice(BuildContext context, AppStrings s) {
    const f = 'hall_line_out.pair';
    final v = HallPairWay.of(d.showValue(f));
    // (a show whose films are made for sixteen mono versions keeps them until the operator chooses)
    final byFilms = hallPairByFilms(AppScope.of(context).playback.state.show);
    return _setting(
      context,
      s,
      SettingHome.show,
      DropdownButtonFormField<HallPairWay?>(
        key: ValueKey('settings-$f-${v?.json}'),
        initialValue: v,
        isExpanded: true,
        icon: const DropArrow(),
        decoration: InputDecoration(labelText: s.se.hallPair, helperText: s.se.hallPairHint, helperMaxLines: 5),
        items: [
          DropdownMenuItem<HallPairWay?>(value: null, child: Text(s.se.hallPairDefaultLabel(byFilms ?? hallPairDefault, byFilms: byFilms != null))),
          for (final w in HallPairWay.values) DropdownMenuItem<HallPairWay?>(value: w, child: Text(s.se.hallPairWay(w))),
        ],
        onChanged: _showEditable(f) ? (w) => _setShow(f, w?.json) : null,
      ),
    );
  }

  /// 0.30.0 (P11v, ADR-0023 plan B): the laptop encodes the phone streams the hub cannot. 0.40.0 (P12g,
  /// ADR-0028 point 6): three ways: automatic (absent: on by itself when Inclusia is short, with the patched mpv),
  /// always (true), never ("never").
  Widget _laptopEncoderSwitch(BuildContext context, AppStrings s) {
    const f = laptopEncoderKey;
    final raw = d.showValue(f);
    final v = raw == true ? LaptopEncoderMode.always : (raw == laptopEncoderNever ? LaptopEncoderMode.never : LaptopEncoderMode.auto);
    return _setting(
      context,
      s,
      SettingHome.show,
      DropdownButtonFormField<LaptopEncoderMode>(
        key: ValueKey('settings-$f-${v.json}'),
        initialValue: v,
        isExpanded: true,
        icon: const DropArrow(),
        decoration: InputDecoration(labelText: s.se.laptopEncoder, helperText: s.se.laptopEncoderHint, helperMaxLines: 5),
        items: [
          for (final m in LaptopEncoderMode.values) DropdownMenuItem<LaptopEncoderMode>(value: m, child: Text(s.se.laptopEncoderMode(m))),
        ],
        onChanged: _showEditable(f)
            ? (m) => _setShow(f, switch (m) {
                  LaptopEncoderMode.always => true,
                  LaptopEncoderMode.never => laptopEncoderNever,
                  _ => null,
                })
            : null,
      ),
    );
  }

  /// 0.31.0 (P11w, ADR-0025): a film audio plan setting with its choices (null = auto / Inclusia's own).
  Widget _planChoice(BuildContext context, AppStrings s, String f, String label, String hint, List<(int?, String)> choices) {
    final raw = d.showValue(f);
    final v = raw is num ? raw.toInt() : null;
    final known = choices.any((c) => c.$1 == v);
    return _setting(
      context,
      s,
      SettingHome.show,
      DropdownButtonFormField<int?>(
        key: ValueKey('settings-$f-$v'),
        initialValue: known ? v : null,
        isExpanded: true,
        icon: const DropArrow(),
        decoration: InputDecoration(labelText: label, helperText: hint, helperMaxLines: 3),
        items: [for (final (x, t) in choices) DropdownMenuItem<int?>(value: x, child: Text(t))],
        onChanged: _showEditable(f) ? (x) => _setShow(f, x) : null,
      ),
    );
  }

  /// 0.27.0 (P11s, ADR-0022): the festival's language for program info a version's own language has
  /// no words for (absent = the rules' Greek).
  Widget _festivalLanguage(BuildContext context, AppStrings s) {
    const f = 'names.festival_language';
    final v = d.showValue(f) as String?;
    final langs = [...festivalLanguages, if (v != null && !festivalLanguages.contains(v)) v];
    return _setting(
      context,
      s,
      SettingHome.show,
      DropdownButtonFormField<String?>(
        key: ValueKey('settings-$f-$v'),
        initialValue: v,
        isExpanded: true,
        icon: const DropArrow(),
        decoration: InputDecoration(labelText: s.se.festivalLanguage, helperText: s.se.festivalLanguageHint, helperMaxLines: 3),
        items: [
          DropdownMenuItem<String?>(value: null, child: Text(s.se.festivalLanguageDefault)),
          for (final l in langs) DropdownMenuItem<String?>(value: l, child: Text(s.se.festivalLanguageName(l))),
        ],
        onChanged: _showEditable(f) ? (x) => _setShow(f, x) : null,
      ),
    );
  }

  List<Widget> _kit(BuildContext context, AppStrings s) {
    final host = AppScope.of(context).settings;
    final given = host?.pinGiven ?? false;
    // 0.47.0 (P13, spec item 11): Inclusia's address, T, the names and the plan are the Technician level's (the level
    // chosen in this window: General).
    if (!(d.laptop[LaptopDraft.userLevel]! as UserLevel).tech) return const [TechOnlyNotice(settingsButton: false)];
    return [
      _section(context, s.se.kitHeading, [
        _setting(context, s, SettingHome.show, _showField(s, 'kit.url', s.kitAddress, s.kitAddressHint)),
        _setting(context, s, SettingHome.show, _showField(s, 'sync.presentation_ms', s.presentationMs, s.presentationHint)),
        _autoNamesSwitch(context, s),
        _idleChannelsSwitch(context, s),
        _holdingIdentsSwitch(context, s),
        _quietRestartSwitch(context, s),
        _noProfileWriteSwitch(context, s),
        _laptopEncoderSwitch(context, s),
        _planChoice(context, s, 'phone_quality', s.se.phoneQuality, s.se.phoneQualityHint,
            [(null, s.se.phoneQualityAuto), for (final q in const [128, 96, 64]) (q, '$q kbit/s')]),
        _planChoice(context, s, 'hub_encode_max', s.se.hubEncodeMax, s.se.hubEncodeMaxHint,
            [(null, s.se.hubEncodeMaxDefault), for (var n = 1; n <= 8; n++) (n, '$n')]),
      ]),
      // 0.53.0 (P20): the hall's line out (the hall row: the film's hall version on Inclusia's DAC)
      _section(context, s.se.hallLineHeading, hint: s.se.hallLineHint, [
        _hallPairChoice(context, s),
        _hallLineSwitch(context, s, 'hall_line_out.follow', s.se.hallLineFollow, s.se.hallLineFollowHint, onByDefault: true),
        _hallLineSwitch(context, s, 'hall_line_out.mono', s.se.hallLineMono, s.se.hallLineMonoHint),
        _planChoice(context, s, 'hall_line_out.level_db', s.se.hallLineLevel, s.se.hallLineLevelHint,
            [(null, s.se.hallLineLevelBuild), for (final db in const [0, -3, -6, -9, -12, -15, -20]) (db, '$db dB')]),
      ]),
      // 0.27.0 (P11s, ADR-0022): the Broadcast Names' venue and the festival's language
      _section(context, s.se.namesHeading, hint: s.se.namesHint, [
        _setting(context, s, SettingHome.show, _showField(s, 'names.venue', s.se.venue, s.se.venueHint)),
        _festivalLanguage(context, s),
      ]),
      _section(context, s.se.pinHeading, [
        _hint(context, host == null ? s.se.notHere : (given ? s.se.pinGiven : s.se.pinNotGiven), key: const Key('settings-pin-state')),
        Align(
          alignment: Alignment.centerLeft,
          child: Tooltip(
            message: s.se.forgetPinTip,
            child: OutlinedButton(
              key: const Key('settings-forget-pin'),
              onPressed: given ? () => _forgetPin(s) : null,
              child: Text(s.se.forgetPin),
            ),
          ),
        ),
      ]),
      // 0.56.0: spoken subtitles made by the laptop (its own window; this laptop's settings, saved there)
      if (host?.spoken != null)
        _section(context, s.sp.title, hint: s.sp.buttonTip, [
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              key: const Key('settings-spoken'),
              onPressed: () => showSpokenSettings(context, host!.spoken!, s.sp,
                  filmLoaded: AppScope.of(context).playback.state.output == Output.film),
              child: Text(s.sp.button),
            ),
          ),
        ]),
      _section(context, s.se.lightsHeading, [_hint(context, s.se.lightsLater)]),
    ];
  }

  // ---- Playback ---------------------------------------------------------------------------------

  List<Widget> _playback(BuildContext context, AppStrings s) {
    final scope = AppScope.of(context);
    final end = d.laptop[LaptopDraft.intermissionEnd]! as IntermissionEnd;
    final canAuto = scope.editor != null && scope.playback.state.showPath != null;
    return [
      _section(context, s.se.newFilmsHeading, [
        _setting(
          context,
          s,
          SettingHome.laptop,
          DropdownButtonFormField<EndAction>(
            key: const Key('settings-new.end_action'),
            initialValue: d.laptop[LaptopDraft.endAction]! as EndAction,
            icon: const DropArrow(),
            decoration: InputDecoration(labelText: s.se.newFilmsEnd, helperText: s.se.newFilmsEndHint, helperMaxLines: 2),
            items: [for (final a in EndAction.values) DropdownMenuItem(value: a, child: Text(s.endActionLong(a)))],
            onChanged: (v) => _setLaptop(LaptopDraft.endAction, v ?? EndAction.holding),
          ),
        ),
      ]),
      _section(context, s.se.autoPlayHeading, hint: s.se.autoPlayHint, [
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            key: const Key('settings-auto-play'),
            onPressed: canAuto ? () => runAction(context, PlayerAction.autoPlayAll) : null,
            icon: const Icon(Icons.playlist_play_rounded, size: 18),
            label: Text(s.autoPlayButton),
          ),
        ),
        if (scope.playback.message != null && canAuto) _hint(context, scope.playback.message!, key: const Key('settings-auto-play-note')),
      ]),
      _section(context, s.se.splitHeading, hint: s.se.splitHint, [
        _setting(
          context,
          s,
          SettingHome.laptop,
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: _laptopField(s, LaptopDraft.fadeOut, s.splitFadeOut, s.splitFadeOutHint)),
            SizedBox(width: Skin.of(context).s.l),
            Expanded(child: _laptopField(s, LaptopDraft.overlap, s.splitOverlap, s.splitOverlapHint)),
            SizedBox(width: Skin.of(context).s.l),
            Expanded(child: _laptopField(s, LaptopDraft.fadeIn, s.splitFadeIn, s.splitFadeInHint)),
          ]),
        ),
      ]),
      _section(context, s.se.intermissionHeading, hint: s.se.intermissionHint, [
        _setting(
          context,
          s,
          SettingHome.laptop,
          FieldPair(
            _laptopField(s, LaptopDraft.intermissionMinutes, s.intermissionMinutes, s.intermissionMinutesHint),
            InputDecorator(
              decoration: InputDecoration(labelText: s.intermissionEndLabel),
              child: ToggleRow<IntermissionEnd>(
                key: const Key('settings-new.intermission_end'),
                size: ButtonSize.field,
                expand: true,
                segments: [
                  ToggleSegment(value: IntermissionEnd.go, label: s.intermissionEndGo),
                  ToggleSegment(value: IntermissionEnd.auto, label: s.intermissionEndAuto),
                ],
                selected: {end},
                onSelectionChanged: (v) => _setLaptop(LaptopDraft.intermissionEnd, v.first),
              ),
            ),
          ),
        ),
      ]),
      _section(context, s.caps(s.vo.autoHeading), hint: s.vo.autoHint, [
        _announceSwitch(context, s, 'announcements.intermission', s.vo.autoIntermission, s.vo.autoIntermissionHint),
        _announceSwitch(context, s, 'announcements.end', s.vo.autoEnd, s.vo.autoEndHint),
      ]),
    ];
  }

  // ---- Show day ---------------------------------------------------------------------------------

  List<Widget> _showDay(BuildContext context, AppStrings s) {
    final k = Skin.of(context);
    final scope = AppScope.of(context);
    final checks = scope.checks;
    final tz = _check('time_zone');
    final plan = _check('power_plan');
    final remote = scope.remote;
    final mode = d.laptop[LaptopDraft.remoteMode]! as RemoteMode;
    return [
      _section(context, s.se.timeZoneHeading, [
        _hint(context, s.se.timeZoneLine(ScheduleConfig.timeZone)),
        if (tz != null) CheckLine(result: tz, strings: s),
      ]),
      _section(context, s.se.timedHeading, [
        _setting(
          context,
          s,
          SettingHome.show,
          FieldPair(
            _showField(s, 'schedule.date', s.showDay, s.showDayHint),
            _showField(s, 'schedule.arm_min', s.armMinutes, s.armMinutesHint),
          ),
        ),
      ]),
      _section(context, s.caps(s.vo.autoHeading), hint: s.vo.autoHint, [
        _announceSwitch(context, s, 'announcements.before_start', s.vo.autoBeforeStart, s.vo.autoBeforeStartHint),
      ]),
      _section(context, s.se.checksHeading, [
        _hint(
          context,
          checks.results.isEmpty && !checks.running ? s.se.checksNotRun : s.checksSummary(checks.running, checks.results.isEmpty, checks.summary),
          key: const Key('settings-checks-summary'),
        ),
        if (plan != null) CheckLine(result: plan, strings: s),
        Wrap(spacing: k.s.m, children: [
          OutlinedButton.icon(
            key: const Key('settings-run-checks'),
            onPressed: checks.runner == null || checks.running ? null : () => unawaited(checks.run()),
            icon: const Icon(Icons.fact_check_outlined, size: 18),
            label: Text(s.se.runChecks),
          ),
          keyedButton(
            context,
            s.se.openChecks,
            keyLabel(PlayerAction.checks),
            TextButton(key: const Key('settings-open-checks'), onPressed: () => showChecksSheet(context), child: Text(s.se.openChecks)),
          ),
        ]),
      ]),
      // 0.45.1 (P12o): what the day report's header names (the computer's name by default, as before)
      _section(context, s.se.reportHeading, hint: s.se.reportHint, [
        _setting(
          context,
          s,
          SettingHome.laptop,
          Column(children: [
            for (final o in ReportOrigin.values)
              ChoiceRow(
                key: Key('settings-report-${o.json}'),
                label: s.se.reportOriginLabel(o),
                selected: d.laptop[LaptopDraft.reportOrigin] == o,
                onTap: () => _setLaptop(LaptopDraft.reportOrigin, o),
              ),
          ]),
        ),
        if (d.laptop[LaptopDraft.reportOrigin] == ReportOrigin.name)
          _setting(context, s, SettingHome.laptop,
              _laptopField(s, LaptopDraft.reportName, s.se.reportNameLabel, s.se.reportNameHint, key: const Key('settings-report-name-text'))),
      ]),
      // OSC in (P8), when the app has it.
      if (remote != null)
        _section(context, s.remoteHeading, hint: s.remoteHint, [
          _setting(
            context,
            s,
            SettingHome.laptop,
            Column(children: [
              for (final m in RemoteMode.values)
                ChoiceRow(
                  key: Key('remote-${m.json}'),
                  label: s.remoteModeLabel(m, remote.fromShow),
                  selected: mode == m,
                  onTap: () => _setLaptop(LaptopDraft.remoteMode, m),
                ),
            ]),
          ),
          _setting(
            context,
            s,
            SettingHome.laptop,
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 170, child: _laptopField(s, LaptopDraft.remotePort, s.remotePortLabel, '', key: const Key('remote-port'))),
              SizedBox(width: k.s.l),
              Expanded(child: _laptopField(s, LaptopDraft.remoteAllow, s.remoteAllowLabel, '', key: const Key('remote-allow'))),
            ]),
          ),
          if (mode == RemoteMode.lan && d.laptop.allow.isEmpty) _hint(context, s.remoteAllowNeeded, color: k.c.warning),
          _hint(
            context,
            remote.problem != null ? s.msg(remote.problem!) : (remote.listening == null ? s.remoteOffNow : s.remoteListening(remote.listening!)),
            key: const Key('remote-status'),
            color: remote.problem != null ? k.c.danger : null,
          ),
        ]),
    ];
  }

  // ---- Folders and files ------------------------------------------------------------------------

  List<Widget> _files(BuildContext context, AppStrings s) {
    final scope = AppScope.of(context);
    final host = scope.settings;
    final showPath = scope.playback.state.showPath;
    Widget place(String key, String label, String hint, String? path, List<Widget> buttons) => PathField(
          key: Key('settings-file-$key'),
          label: label,
          path: path,
          empty: host == null ? s.se.notHere : s.se.showFileNone,
          helper: hint,
          buttons: buttons,
        );
    Widget open(String key, String? path, {bool file = false}) => OutlinedButton(
          key: Key('settings-open-$key'),
          onPressed: host == null || path == null ? null : () => host.openFolder(file ? _folderOf(path) : path),
          child: Text(s.se.openFolder),
        );
    return [
      _section(context, s.se.stateFolder, [
        place('state', s.se.stateFolder, s.se.stateFolderHint, host?.stateDir, [open('state', host?.stateDir)]),
        place('logs', s.se.logsFolder, s.se.logsFolderHint, host?.logsDir, [open('logs', host?.logsDir)]),
      ]),
      _section(context, s.se.showFile, [
        place('show', s.se.showFile, '', showPath, [open('show', showPath, file: true)]),
        place('music', s.se.musicList, s.se.musicListHint, host?.musicListPath, [
          OutlinedButton(
            key: const Key('settings-edit-music'),
            onPressed: host == null ? null : () => host.editFile(host.musicListPath),
            child: Text(s.se.editFile),
          ),
          open('music', host?.musicListPath, file: true),
        ]),
      ]),
    ];
  }

  static String _folderOf(String path) {
    final i = path.lastIndexOf(RegExp(r'[\\/]'));
    return i <= 0 ? path : path.substring(0, i);
  }

  // ---- Keyboard ---------------------------------------------------------------------------------

  List<Widget> _keyboard(BuildContext context, AppStrings s) {
    final k = Skin.of(context);
    final scope = AppScope.of(context);
    final rows = keyRows(scope, s);
    final words = MusicList.fold(_keySearch.text).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final keys = rows.where((r) => r.key.isNotEmpty).length;
    final shown = [
      for (final r in rows)
        if (words.isEmpty || (r.key.isNotEmpty && words.every(MusicList.fold('${r.key} ${r.what} ${r.note}').contains))) r,
    ];
    final count = shown.where((r) => r.key.isNotEmpty).length;
    return [
      // 0.50.0 (P16): the shared search field (its hint under it)
      SearchField(
        key: const Key('settings-key-search'),
        controller: _keySearch,
        hint: s.se.keySearch,
        clearTip: s.pc.clearSearch,
        onChanged: (_) => _searchChanged(),
      ),
      _hint(context, s.se.keySearchHint),
      SizedBox(height: k.s.m),
      Semantics(
        liveRegion: true,
        child: _hint(context, count == 0 ? s.se.keyNoMatch : s.se.keyCount(count, keys), key: const Key('settings-key-count')),
      ),
      SizedBox(height: k.s.s),
      Table(
        key: const Key('settings-keys'),
        columnWidths: const {0: FixedColumnWidth(170), 1: FlexColumnWidth(), 2: FixedColumnWidth(240)},
        children: [
          TableRow(children: [
            for (final h in [s.se.keyColumn, s.se.keyWhat, ''])
              Padding(padding: EdgeInsets.only(bottom: k.s.s), child: CapsText(h)),
          ]),
          for (final r in shown)
            TableRow(children: [
              Padding(
                padding: EdgeInsets.symmetric(vertical: k.s.xs),
                child: Text(r.key, style: k.text(k.t.body, k.c.accentForeground)),
              ),
              Padding(
                padding: EdgeInsets.symmetric(vertical: k.s.xs),
                child: Text(r.what, style: k.text(r.key.isEmpty ? k.t.label : k.t.body, r.key.isEmpty ? k.c.textSecondary : k.c.textPrimary)),
              ),
              Padding(
                padding: EdgeInsets.symmetric(vertical: k.s.xs),
                child: Text(r.note, style: k.text(k.t.bodySmall, k.c.textSecondary)),
              ),
            ]),
        ],
      ),
    ];
  }
}
