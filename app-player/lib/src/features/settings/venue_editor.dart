// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The venue editor and the import's diff (0.32.0, P11x; ADR-0027 point 1; the design notes of the player
/// "Version 0.32.0 (P11x)"): one hall's settings in sections (the hall, the projector, the screen, the
/// sound, the lights and sound outputs, Inclusia, the house rules, the contacts, when things were
/// measured), saved to the venue library at once (Save); the PJLink password goes to the laptop's
/// protected settings, never into the file. Typed values are checked by the venue file's own rules
/// (the problems named by their field). A changed lag or T dates its measurement today unless the
/// operator typed a date.
library;

import 'package:flutter/material.dart';
import 'package:player_core/player_core.dart';

import '../../app/scope.dart';
import '../../l10n/strings.dart';
import '../../theme/skin.dart';
import '../../ui/grouped_window.dart' show WindowSection;
import '../editor/editor_frame.dart' show DropArrow, EditorFrame, FieldPair;
import '../holding/slide_look_fields.dart';
import '../../ui/key_tooltip.dart' show keyedButton;
import '../safety/confirm.dart' show KeyedDialog;

/// Opens the editor on [venue] (null = a new venue); the venue saved, or null (Cancel).
Future<Venue?> showVenueEditor(BuildContext context, {required VenueLibrary library, Venue? venue}) =>
    showDialog<Venue>(context: context, barrierDismissible: false, builder: (_) => VenueEditor(library: library, venue: venue));

class VenueEditor extends StatefulWidget {
  const VenueEditor({super.key, required this.library, this.venue});

  final VenueLibrary library;
  final Venue? venue;

  @override
  State<VenueEditor> createState() => _VenueEditorState();
}

/// The typed fields (dotted keys of the venue file), numbers marked.
const _textFields = [
  'name', 'place', 'notes', //
  'projector.screen', 'projector.lag_ms', 'projector.resolution', 'projector.colour_mode', 'projector.aspect', 'projector.input',
  'projector.pjlink.host', 'projector.pjlink.port',
  'screen.ratio', 'screen.masking', 'screen.scope_mode',
  'audio.output_gain_db', 'audio.reference',
  'kit.url', 'kit.presentation_ms', 'kit.names_venue', 'kit.hub_profile',
  'house.intermission_min', 'house.walk_in_holding',
  // 0.44.0 (P12m): the festival's look on the player's slides in this hall
  'slide_look.logo', 'slide_look.background_picture', 'slide_look.background', 'slide_look.text', 'slide_look.accent',
  'slide_look.scrim',
  'measured.projector_lag', 'measured.presentation', 'measured.lights', 'measured.sound',
];
const _intFields = {
  'projector.screen', 'projector.lag_ms', 'projector.pjlink.port', 'kit.presentation_ms', 'house.intermission_min', //
  'slide_look.scrim',
};

class _VenueEditorState extends State<VenueEditor> {
  final _text = <String, TextEditingController>{};
  final _id = TextEditingController();
  final _password = TextEditingController();
  final _contacts = TextEditingController();
  late bool _fullscreen;
  late bool _powerOn;
  late PaKind _pa;
  late LightsVia _lights;
  late SoundVia _sound;
  bool _idTouched = false;
  List<String> _problems = const [];

  bool get _isNew => widget.venue == null;

  @override
  void initState() {
    super.initState();
    final v = widget.venue;
    for (final f in _textFields) {
      final x = v?.at(f);
      _text[f] = TextEditingController(text: x == null ? '' : '$x');
    }
    _id.text = v?.id ?? '';
    _password.text = v == null ? '' : (widget.library.secret(v.id, 'pjlink_password') ?? '');
    _contacts.text = (v?.contacts ?? const []).map((c) => c.line).join('\n');
    _fullscreen = v?.fullscreen ?? true;
    _powerOn = v?.at('projector.pjlink.power_on_at_arm') == true;
    _pa = v?.pa ?? PaKind.unknown;
    _lights = v?.lights ?? LightsVia.none;
    _sound = v?.sound ?? SoundVia.none;
  }

  @override
  void dispose() {
    for (final c in [..._text.values, _id, _password, _contacts]) {
      c.dispose();
    }
    super.dispose();
  }

  /// A new venue's id follows its name until the operator types one.
  void _nameChanged(String name) {
    if (_isNew && !_idTouched) _id.text = widget.library.freeId(VenueFile.idFrom(name));
    setState(() => _problems = const []);
  }

  static String _today() => AthensTime(DateTime.now().toUtc()).date.toString();

  /// The venue as typed: the changes over the venue (or a blank one); its problems by field.
  Venue? _build() {
    final orig = widget.venue;
    final id = _id.text.trim();
    final name = _text['name']!.text.trim();
    final changes = <String, Object?>{};
    for (final f in _textFields) {
      final t = _text[f]!.text.trim();
      Object? v = t.isEmpty ? null : t;
      if (v != null && _intFields.contains(f)) v = int.tryParse(t) ?? t;
      if (v != null && f == 'audio.output_gain_db') v = num.tryParse(t.replaceAll(',', '.')) ?? t;
      changes[f] = v;
    }
    final hasPjlink = _text['projector.pjlink.host']!.text.trim().isNotEmpty;
    if (!hasPjlink) {
      changes.remove('projector.pjlink.host');
      changes.remove('projector.pjlink.port');
      changes['projector.pjlink'] = null;
    } else {
      changes['projector.pjlink.power_on_at_arm'] = _powerOn ? true : null;
    }
    changes['projector.fullscreen'] = _fullscreen ? null : false;
    changes['audio.pa'] = _pa == PaKind.unknown ? null : _pa.json;
    changes['lights.via'] = _lights.json;
    changes['sound.via'] = _sound.json;
    final contacts = [
      for (final l in _contacts.text.split('\n'))
        if (l.trim().isNotEmpty) VenueContact.parseLine(l).toJson(),
    ];
    // A measured value changed: dated today unless a date was typed.
    for (final (key, field) in const [('projector_lag', 'projector.lag_ms'), ('presentation', 'kit.presentation_ms')]) {
      final before = orig?.at(field);
      final now = changes[field];
      final typed = _text['measured.$key']!.text.trim();
      if (now != null && '$now' != '${before ?? ''}' && typed == (orig?.measured[key] ?? '')) changes['measured.$key'] = _today();
    }
    try {
      final base = orig ?? VenueFile.blank(id: VenueFile.idRe.hasMatch(id) ? id : 'x', name: name.isEmpty ? '-' : name);
      var v = base.copyWith(changes);
      final root = Map<String, Object?>.of(v.json)
        ..['id'] = _isNew ? id : orig!.id
        ..['name'] = name;
      if (contacts.isEmpty) {
        root.remove('contacts');
      } else {
        root['contacts'] = contacts;
      }
      v = VenueFile.fromJson(root);
      if (_isNew && widget.library.contains(v.id)) {
        setState(() => _problems = [AppScope.of(context).strings.ve.idTaken(v.id)]);
        return null;
      }
      return v;
    } on VenueFileException catch (e) {
      setState(() => _problems = e.problems);
      return null;
    }
  }

  Future<void> _save() async {
    final v = _build();
    if (v == null) return;
    final lib = widget.library;
    lib.save(v);
    final pw = _password.text;
    lib.secrets.set(v.id, 'pjlink_password', pw.isEmpty || _text['projector.pjlink.host']!.text.trim().isEmpty ? null : pw);
    if (mounted) Navigator.of(context).pop(v);
  }

  Widget _field(AppStrings s, String f, String label, {String hint = '', int lines = 1, List<String>? choices, Color? hintColour}) => TextField(
        key: Key('venue-$f'),
        controller: _text[f],
        maxLines: lines,
        minLines: 1,
        decoration: InputDecoration(
          labelText: label,
          helperText: hint.isEmpty ? null : hint,
          helperMaxLines: 4,
          helperStyle: hintColour == null ? null : TextStyle(color: hintColour),
          errorText: _problemFor(f),
          errorMaxLines: 3,
          // 0.45.0 (P12n): the values the player applies, one click away (the file's own text stays possible)
          suffixIcon: choices == null
              ? null
              : PopupMenuButton<String>(
                  key: Key('venue-$f-values'),
                  tooltip: s.ve.values,
                  icon: const Icon(Icons.arrow_drop_down),
                  onSelected: (v) => setState(() {
                    _text[f]!.text = v;
                    _problems = const [];
                  }),
                  itemBuilder: (_) => [
                    for (final c in choices) PopupMenuItem(value: c, key: Key('venue-$f-value-$c'), child: Text(s.ve.choiceLabel(f, c))),
                  ],
                ),
        ),
        onChanged: f == 'name' ? _nameChanged : (_) => setState(() => _problems = const []),
      );

  /// 0.45.0 (P12n): the screen as typed (the venue's own rules: [ScreenFit]).
  ScreenFit get _fit => ScreenFit.fromTexts((k) => _text[k]?.text);

  /// The level as typed (null: none or not a number).
  double? get _gain => double.tryParse(_text['audio.output_gain_db']!.text.trim().replaceAll(',', '.'));

  String? _problemFor(String f) => _problems.where((p) => p.startsWith('$f:')).firstOrNull;

  Widget _drop<T>(String key, String label, T value, List<T> values, String Function(T) name, void Function(T) set) =>
      DropdownButtonFormField<T>(
        key: Key('venue-$key'),
        initialValue: value,
        icon: const DropArrow(),
        decoration: InputDecoration(labelText: label, errorText: _problemFor(key)),
        items: [for (final x in values) DropdownMenuItem(value: x, child: Text(name(x)))],
        onChanged: (x) {
          if (x != null) setState(() => set(x));
        },
      );

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).strings;
    final ve = s.ve;
    final k = Skin.of(context);
    final unplaced = [
      for (final p in _problems)
        if (!_textFields.any((f) => p.startsWith('$f:')) && !p.startsWith('lights.via:') && !p.startsWith('sound.via:')) p,
    ];
    return EditorFrame(
      title: _isNew ? ve.newTitle : ve.editTitle,
      subtitle: widget.venue?.name,
      onSave: _save,
      onCancel: () => Navigator.of(context).pop(),
      saveLabel: ve.saveVenue,
      problems: unplaced,
      width: 900,
      children: [
        WindowSection(heading: ve.hallHeading, hint: ve.hallHint, children: [
          FieldPair(
            _field(s, 'name', ve.name),
            TextField(
              key: const Key('venue-id'),
              controller: _id,
              enabled: _isNew,
              decoration: InputDecoration(labelText: ve.id, helperText: ve.idHint, helperMaxLines: 3, errorText: _problemFor('id')),
              onChanged: (_) => setState(() {
                _idTouched = true;
                _problems = const [];
              }),
            ),
          ),
          _field(s, 'place', ve.place),
          _field(s, 'notes', ve.notes, lines: 3),
        ]),
        WindowSection(heading: ve.projectorHeading, children: [
          FieldPair(_field(s, 'projector.screen', ve.display, hint: ve.displayHint), _field(s, 'projector.lag_ms', ve.lag, hint: ve.lagHint)),
          FieldPair(_field(s, 'projector.resolution', ve.resolution, hint: ve.noteHint),
              _field(s, 'projector.aspect', ve.aspect, hint: ve.aspectHint, choices: const ['', ...projectorAspectChoices])),
          FieldPair(
              _field(s, 'projector.colour_mode', ve.colourMode, hint: ve.noteHint),
              _field(s, 'projector.input', ve.input,
                  hint: _text['projector.input']!.text.trim().isEmpty
                      ? ve.inputHint
                      : ve.inputNow(venueInputCode(_text['projector.input']!.text), _text['projector.input']!.text.trim()),
                  hintColour: _text['projector.input']!.text.trim().isNotEmpty && venueInputCode(_text['projector.input']!.text) == null
                      ? k.c.warning
                      : null)),
          CheckboxListTile(
            key: const Key('venue-projector.fullscreen'),
            contentPadding: EdgeInsets.zero,
            value: _fullscreen,
            title: Text(s.fullscreen),
            onChanged: (v) => setState(() => _fullscreen = v ?? true),
          ),
          FieldPair(_field(s, 'projector.pjlink.host', s.pjlinkHost, hint: s.pjlinkHostHint), _field(s, 'projector.pjlink.port', s.pjlinkPort)),
          FieldPair(
            TextField(
              key: const Key('venue-pjlink-password'),
              controller: _password,
              obscureText: true,
              decoration: InputDecoration(labelText: s.pjlinkPassword, helperText: ve.passwordHint, helperMaxLines: 3),
            ),
            CheckboxListTile(
              key: const Key('venue-pjlink-power'),
              contentPadding: EdgeInsets.zero,
              value: _powerOn,
              title: Text(s.pjlinkPowerOnAtArm),
              onChanged: (v) => setState(() => _powerOn = v ?? false),
            ),
          ),
        ]),
        WindowSection(heading: ve.screenHeading, children: [
          FieldPair(_field(s, 'screen.ratio', ve.ratio, hint: ve.ratioHint, choices: screenRatioChoices),
              _field(s, 'screen.masking', ve.masking, hint: ve.maskingHint, choices: const ['none', 'fixed', 'variable'])),
          _field(s, 'screen.scope_mode', ve.scopeMode, hint: ve.scopeHint, choices: const ['letterbox', 'crop']),
          // what the player will do with it (or why it will not), and a small picture of it
          Builder(builder: (_) {
            final fit = _fit;
            final area = fit.area();
            final words = fit.problems.isNotEmpty ? fit.problems.map(s.msg).join('\n') : s.msg(screenFitMsg(fit, area));
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(words,
                  key: const Key('venue-fit-line'),
                  style: k.text(k.t.bodySmall, fit.problems.isNotEmpty ? k.c.warning : k.c.textSecondary)),
              SizedBox(height: k.s.s),
              Text(ve.fitPreview, style: k.text(k.t.caption, k.c.textSecondary)),
              SizedBox(height: k.s.xs),
              Row(children: [
                FitPreview(key: const Key('venue-fit-flat'), fit: fit, filmAspect: 1.85, label: '${ve.fitFlat} 1.85'),
                SizedBox(width: k.s.m),
                FitPreview(key: const Key('venue-fit-scope'), fit: fit, filmAspect: 2.39, label: '${ve.fitScope} 2.39'),
              ]),
            ]);
          }),
        ]),
        WindowSection(heading: ve.soundHeading, children: [
          FieldPair(
            _drop<PaKind>('audio.pa', ve.pa, _pa, PaKind.values, ve.paName, (x) => _pa = x),
            _field(s, 'audio.output_gain_db', ve.gain,
                hint: _gain == null ? ve.gainHint : '${s.msg(hallLevelMsg(_gain!, hall: true))}. ${ve.gainHint}',
                hintColour: (_gain ?? 0) > 0 ? k.c.warning : null),
          ),
          _field(s, 'audio.reference', ve.reference, hint: ve.referenceHint),
        ]),
        WindowSection(heading: ve.outputsHeading, hint: ve.outputsHint, children: [
          FieldPair(
            _drop<LightsVia>('lights.via', ve.lightsVia, _lights, LightsVia.values, ve.lightsName, (x) => _lights = x),
            _drop<SoundVia>('sound.via', ve.soundVia, _sound, SoundVia.values, ve.soundName, (x) => _sound = x),
          ),
        ]),
        WindowSection(heading: ve.kitHeading, children: [
          FieldPair(_field(s, 'kit.url', s.kitAddress, hint: s.kitAddressHint), _field(s, 'kit.presentation_ms', ve.presentation, hint: ve.presentationHint)),
          FieldPair(_field(s, 'kit.names_venue', ve.namesVenue, hint: ve.namesVenueHint), _field(s, 'kit.hub_profile', ve.hubProfile, hint: ve.hubProfileHint)),
          if ((widget.venue?.cueTargets ?? const {}).isNotEmpty)
            Text(ve.cueTargets(widget.venue!.cueTargets.keys.toList()), style: k.text(k.t.bodySmall, k.c.textSecondary)),
        ]),
        WindowSection(heading: ve.houseHeading, children: [
          FieldPair(_field(s, 'house.intermission_min', ve.intermissionMin, hint: ve.intermissionMinHint),
              _field(s, 'house.walk_in_holding', ve.walkIn, hint: ve.walkInHint)),
        ]),
        WindowSection(heading: s.se.lookHeading, hint: s.se.lookVenueHint, children: [
          SlideLookFields(
            keyPrefix: 'venue',
            controller: (key) => _text['slide_look.$key']!,
            onChanged: (_) => setState(() => _problems = const []),
            problemOf: (key) => _problemFor('slide_look.$key'),
            preview: AppScope.of(context).editor == null ? null : (look) => AppScope.of(context).editor!.previewSlides(look),
          ),
        ]),
        WindowSection(heading: ve.contactsHeading, children: [
          TextField(
            key: const Key('venue-contacts'),
            controller: _contacts,
            maxLines: 4,
            minLines: 2,
            decoration: InputDecoration(labelText: ve.contacts, helperText: ve.contactsHint, helperMaxLines: 2, errorText: _problems.where((p) => p.startsWith('contacts')).firstOrNull),
          ),
        ]),
        WindowSection(heading: ve.measuredHeading, hint: ve.measuredHint, children: [
          FieldPair(_field(s, 'measured.projector_lag', ve.measuredLag), _field(s, 'measured.presentation', ve.measuredT)),
          FieldPair(_field(s, 'measured.lights', ve.measuredLights), _field(s, 'measured.sound', ve.measuredSound)),
        ]),
      ],
    );
  }
}

/// What the operator chose for an import that differs from the library's venue.
enum ImportChoice { replace, keepBoth, cancel }

/// The import's diff: the library's venue and the file's, key by key; Replace (refused while the
/// open show uses the venue and a film is loaded: [replaceBlocked]), Keep both, Cancel.
Future<ImportChoice> showImportDiff(BuildContext context, VenueImport i, {String? replaceBlocked}) async {
  final s = AppScope.of(context).strings;
  final ve = s.ve;
  final answer = await showDialog<ImportChoice>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      final k = Skin.of(ctx);
      TableRow row(List<String> cells, {bool head = false}) => TableRow(children: [
            for (final c in cells)
              Padding(
                padding: EdgeInsets.symmetric(vertical: k.s.xs, horizontal: k.s.s),
                child: Text(c, style: k.text(head ? k.t.label : k.t.bodySmall, head ? k.c.textSecondary : k.c.textPrimary)),
              ),
          ]);
      return KeyedDialog(
        title: ve.importTitle(i.venue.name),
        body: SizedBox(
          width: 760,
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(ve.importLead(i.existing!.name, i.changes.length)),
              SizedBox(height: k.s.m),
              Table(
                key: const Key('venue-import-diff'),
                columnWidths: const {0: FlexColumnWidth(2), 1: FlexColumnWidth(3), 2: FlexColumnWidth(3)},
                children: [
                  row([ve.diffKey, ve.diffLibrary, ve.diffFile], head: true),
                  for (final c in i.changes) row([c.path, c.before ?? ve.diffNone, c.after ?? ve.diffNone]),
                ],
              ),
              if (i.secrets.isNotEmpty) ...[SizedBox(height: k.s.m), Text(ve.importSecrets)],
              if (replaceBlocked != null) ...[SizedBox(height: k.s.m), Text(replaceBlocked, style: k.text(k.t.bodySmall, k.c.warning))],
            ]),
          ),
        ),
        onYes: () => Navigator.of(ctx).pop(replaceBlocked == null ? ImportChoice.replace : ImportChoice.keepBoth),
        onNo: () => Navigator.of(ctx).pop(ImportChoice.cancel),
        actions: [
          keyedButton(ctx, s.cancel, 'Esc',
              TextButton(key: const Key('venue-import-cancel'), onPressed: () => Navigator.of(ctx).pop(ImportChoice.cancel), child: Text(s.cancel))),
          OutlinedButton(
              key: const Key('venue-import-both'), onPressed: () => Navigator.of(ctx).pop(ImportChoice.keepBoth), child: Text(ve.keepBoth)),
          keyedButton(
              ctx,
              ve.replace,
              'Enter',
              FilledButton(
                  key: const Key('venue-import-replace'),
                  onPressed: replaceBlocked == null ? () => Navigator.of(ctx).pop(ImportChoice.replace) : null,
                  child: Text(ve.replace))),
        ],
      );
    },
  );
  return answer ?? ImportChoice.cancel;
}

/// 0.45.0 (P12n): a small picture of the projector's window with the venue's screen area (outlined) and a film of
/// [filmAspect] in it as the player places it (letterboxed, pillarboxed or cropped), for the venue editor. The
/// projector's picture (the venue's shape, else 16:9: the laptop's output as the editor cannot know it) is the frame,
/// as the words above it count.
class FitPreview extends StatelessWidget {
  const FitPreview({super.key, required this.fit, required this.filmAspect, required this.label, this.width = 192});

  final ScreenFit fit;
  final double filmAspect;
  final String label;
  final double width;

  @override
  Widget build(BuildContext context) {
    final k = Skin.of(context);
    final area = fit.area();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        width: width,
        height: width / (fit.projectorAspect ?? 16 / 9),
        child: CustomPaint(
            painter: _FitPainter(
                area: area, filmAspect: filmAspect, crop: fit.scopeMode == ScopeMode.crop, film: k.c.accent, line: k.c.textPrimary, black: k.c.picture)),
      ),
      SizedBox(height: k.s.xxs),
      Text(label, style: k.text(k.t.caption, k.c.textSecondary)),
    ]);
  }
}

class _FitPainter extends CustomPainter {
  _FitPainter({required this.area, required this.filmAspect, required this.crop, required this.film, required this.line, required this.black});

  final FitArea area;
  final double filmAspect;
  final bool crop;
  final Color film;
  final Color line;

  /// The projector's black (the skin's picture background).
  final Color black;

  @override
  void paint(Canvas canvas, Size size) {
    final whole = Offset.zero & size;
    canvas.drawRect(whole, Paint()..color = black);
    final a = Rect.fromLTRB(size.width * area.left, size.height * area.top, size.width * (1 - area.right), size.height * (1 - area.bottom));
    // the film: its shape inside the area (wider and crop: the area itself, the sides cut)
    final Rect f;
    if (filmAspect > area.aspect) {
      f = crop ? a : Rect.fromCenter(center: a.center, width: a.width, height: a.width / filmAspect);
    } else {
      f = Rect.fromCenter(center: a.center, width: a.height * filmAspect, height: a.height);
    }
    canvas.drawRect(f, Paint()..color = film.withValues(alpha: 0.8));
    canvas.drawRect(
        a,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = line);
  }

  @override
  bool shouldRepaint(_FitPainter old) =>
      old.area != area || old.filmAspect != filmAspect || old.crop != crop || old.film != film || old.line != line || old.black != black;
}
