// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../theme/skin.dart';
import '../../ui/buttons.dart';
import '../../ui/chips.dart';
import 'kit_actions.dart';
import 'kit_ui.dart';
import 'profile_editor.dart';

/// The Profiles panel (P9; op-app's Profiles tab): the profiles on the kit's microSD card, each to
/// open (the hub may ask for its PIN: a file can hold a broadcast code), apply or delete; a new
/// profile for this hub's card; the editor (profile_editor.dart: a form and the INI text with the
/// hub's own checks, ported from op-app). A hub without the library (`features.profiles` false: the
/// cable) gets "Edit a copy of the live profile" and Download only. The list is read when the panel
/// opens and after each change (the operator asks; nothing polls).
class ProfilesPanel extends StatefulWidget {
  const ProfilesPanel({super.key});

  static const id = 'profiles';

  @override
  State<ProfilesPanel> createState() => _ProfilesPanelState();
}

class _ProfilesPanelState extends State<ProfilesPanel> {
  List<({String name, int bytes})>? _files;
  String? _error;
  var _loading = false;
  var _asked = false;

  Future<void> _refresh() async {
    final scope = AppScope.of(context);
    final reads = scope.kit.reads;
    final h = scope.kit.view.hub;
    if (reads == null || h == null || !h.features.profiles || !scope.kit.view.online) return;
    setState(() => _loading = true);
    try {
      final r = await reads.profiles();
      if (!mounted) return;
      setState(() {
        _files = r.files;
        _error = null;
      });
    } on KitException catch (e) {
      if (mounted) setState(() => _error = e.reason);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_asked) {
      _asked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _refresh();
      });
    }
  }

  Future<void> _open(String name) async {
    final scope = AppScope.of(context);
    final reads = scope.kit.reads;
    if (reads == null) return;
    final r = await reads.profileText(name, askPin: (why) async => mounted ? await askKitPin(context, why) : null);
    if (!mounted) return;
    if (r.error != null) {
      scope.kit.note(r.error!.msg, ok: false, from: ProfilesPanel.id);
      return;
    }
    await _edit(ProfileDraft.fromText(name, r.text ?? ''));
  }

  Future<void> _edit(ProfileDraft d) async {
    await showProfileEditor(context, d, existing: {for (final f in _files ?? const <({String name, int bytes})>[]) f.name});
    if (mounted) await _refresh();
  }

  Future<void> _apply(String name) async {
    final o = await runKitRequest(context, KitRequest.profile(KitCommand.profileApply, name), from: ProfilesPanel.id);
    if (o != null && o.ok && mounted) await _refresh();
  }

  Future<void> _delete(String name) async {
    final kt = context.kt;
    final o = await runKitRequest(context, KitRequest.profile(KitCommand.profileDelete, name),
        from: ProfilesPanel.id, before: (title: kt.deleteTitle(name), body: kt.deleteBody, yes: kt.deleteYes));
    if (o != null && o.ok && mounted) await _refresh();
  }

  @override
  Widget build(BuildContext context) => KitPanelFrame(
        id: ProfilesPanel.id,
        builder: (context, h, v, stale) {
          final kt = context.kt;
          final k = Skin.of(context);
          final c = k.c;
          final lib = h.features.profiles;
          final locked = h.showMode;
          final dim = k.text(k.t.bodySmall, c.textSecondary);
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(kt.liveNow(h.profile), key: const Key('profiles-live'), style: dim),
            SizedBox(height: k.s.s),
            if (lib) ...[
              Row(children: [
                Expanded(child: SectionLabel(kt.onTheCard)),
                KitButton(kt.refresh, key: const Key('profiles-refresh'), onPressed: _refresh),
              ]),
              if (_loading && _files == null) Text(kt.loadingProfiles, style: dim),
              if (_error != null)
                Text(kt.listFailed(AppScope.of(context).strings.kitReason(_error!)), style: k.text(k.t.bodySmall, c.warning)),
              if (_files != null && _files!.isEmpty) Text(kt.emptyLibrary, style: dim),
              for (final f in _files ?? const <({String name, int bytes})>[])
                Padding(
                  key: Key('profile-${f.name}'),
                  padding: EdgeInsets.symmetric(vertical: k.s.xxs),
                  child: Wrap(spacing: k.s.s, runSpacing: k.s.xxs, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    SkinButton(
                      key: Key('profile-open-${f.name}'),
                      label: f.name,
                      focusable: true,
                      semanticLabel: kt.openFile(f.name),
                      onPressed: v.online ? () => _open(f.name) : null,
                    ),
                    if (f.name == h.profile.source) StatusChip(kt.liveChip, tone: Tone.success),
                    Text(kt.bytes(f.bytes), style: dim),
                    KitButton(kt.applyFile,
                        key: Key('profile-apply-${f.name}'),
                        allowed: !locked,
                        semanticLabel: kt.applyFileSemantics(f.name),
                        onPressed: () => _apply(f.name)),
                    KitButton(kt.deleteYes,
                        key: Key('profile-delete-${f.name}'),
                        allowed: !locked,
                        semanticLabel: kt.deleteTitle(f.name),
                        onPressed: () => _delete(f.name)),
                  ]),
                ),
            ] else ...[
              Text(kt.noLibrary, key: const Key('profiles-no-library'), style: k.text(k.t.bodySmall, c.warning)),
              SizedBox(height: k.s.xs),
              Align(
                alignment: Alignment.centerLeft,
                child: SkinButton(
                  key: const Key('profiles-copy-live'),
                  label: kt.editCopy,
                  focusable: true,
                  onPressed: () => _edit(ProfileDraft(name: 'profile.ini', profile: profileFromStatus(h.profileJson), isNew: true)),
                ),
              ),
            ],
            SizedBox(height: k.s.s),
            Align(
              alignment: Alignment.centerLeft,
              child: SkinButton(
                key: const Key('profiles-new'),
                label: kt.newProfile(h.channels),
                focusable: true,
                onPressed: () => _edit(ProfileDraft(
                    name: lib ? 'new.ini' : 'profile.ini', profile: defaultProfile('Cinema', h.channels), isNew: true)),
              ),
            ),
            if (h.usb.waitingForLaptop) Text(kt.usbautoNote(h.channels), style: k.text(k.t.caption, c.textSecondary)),
            if (locked && lib) Text(kt.profilesLocked, key: const Key('profiles-locked'), style: k.text(k.t.bodySmall, c.warning)),
            ApplyLine(h: h),
          ]);
        },
      );
}

/// The Profiles panel's header: the live profile's name.
class ProfilesTrailing extends StatelessWidget {
  const ProfilesTrailing({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: scope.kit,
      builder: (context, _) {
        final v = scope.kit.view;
        final h = v.hub;
        if (!v.configured || h == null || !v.online || h.profile.source.isEmpty) return const SizedBox.shrink();
        return StatusChip(h.profile.source, tone: Tone.neutral);
      },
    );
  }
}
