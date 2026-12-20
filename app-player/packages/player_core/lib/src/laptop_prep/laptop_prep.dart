// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, our items 30 and 30b, 2026-10-28): Prepare this laptop. The pre-show checks find the
/// laptop's problems (sleep after 30 min on mains, the screen off after 10 min, the lid = sleep, a 60 Hz display for
/// 25 fps films); this lists each one with its current value -> the new value, why it matters and its kind:
///
/// - [PrepKind.noAdmin]: the player changes it itself, for this user (the power plan's timers and lid, the active
///   plan, USB selective suspend, PCI Express link state, the Wi-Fi adapter's power mode, the screen saver, the
///   projector's refresh rate);
/// - [PrepKind.admin]: one optional UAC step runs the bundled helper (inclusia_laptop.exe, bin/inclusia_laptop.dart)
///   ONCE for all of them, then it exits; the Show Player itself never runs elevated (hibernation off, Windows Update
///   paused 7 days, the audio endpoints' enhancements and 48 kHz 24-bit format);
/// - [PrepKind.settingsPage]: no supported way to change it: its Settings page opens with a one-line instruction (Do
///   Not Disturb on Windows 11, Focus Assist on Windows 10).
///
/// Nothing changes before Fix selected. The old values are saved first (per laptop, in the user folder: [restoreFile])
/// and Restore my laptop puts them back. Every change is logged (from -> to). Never security settings. The system is
/// behind [PrepSystem] so the tests use a fake: no test ever changes the build PC.
library;

import 'dart:convert';
import 'dart:io';

import '../checks/power_plan.dart';
import '../checks/probes.dart';
import '../msg.dart';

/// How an item is fixed.
enum PrepKind {
  /// The player changes it, for this user, no question.
  noAdmin,

  /// The one UAC step of the bundled helper.
  admin,

  /// Its Settings page opens: the operator switches it there.
  settingsPage,
}

/// The power settings the laptop tool sets beyond the checks' [PowerKey]s (GUIDs as powercfg prints them).
enum PrepPower {
  sleep('238c9fa8-0aad-41ed-83f4-97be242c8f20', '29f6c1db-86da-48c5-9fdb-f2b67b1f44da'),
  hibernate('238c9fa8-0aad-41ed-83f4-97be242c8f20', '9d7815a6-7ee4-497e-8888-515a05f02364'),
  displayOff('7516b95f-f776-4464-8c53-06167f40cc99', '3c0bc021-c8a8-4e07-a973-6b14cbcb2b7e'),
  lid('4f971e89-eebd-4455-a8de-9e59040e7347', '5ca83367-6e45-459f-a27b-476b1d01c936'),
  usbSuspend('2a737441-1930-4402-8d77-b2bebba308a3', '48e6b7a6-50f5-4782-a5d4-53bb8f07e226'),

  /// PCI Express > Link State Power Management (0 off, 1 moderate, 2 maximum savings).
  pcieAspm('501a4d13-42af-4429-9fd1-a8218c268e20', 'ee12f906-d277-404b-b6da-e5fa1a576df5'),

  /// Wireless Adapter Settings > Power Saving Mode (0 maximum performance .. 3 maximum power saving).
  wifiPower('19cbb8fa-5279-450e-9fac-8a3d5fedd0c1', '12bbebe6-58d6-4636-95bb-3217ef867c1a'),

  /// 0.57.1 (M): Hard disk > Turn off hard disk after (DISKIDLE, seconds; 0 never).
  diskIdle('0012ee47-9041-4b5d-9b77-535fba8b1442', '6738e2c4-e8a5-4a42-b16a-e040e769756e');

  const PrepPower(this.subgroup, this.setting);
  final String subgroup;
  final String setting;

  static PrepPower? byName(String n) {
    for (final p in values) {
      if (p.name == n) return p;
    }
    return null;
  }
}

/// One change, as data: what the helper or the player applies, and (with the old value) what Restore applies.
class PrepAction {
  const PrepAction(this.type, this.args);

  /// `power` {key, ac, dc}; `plan` {guid}; `screensaver` {active}; `refresh` {device, hz}; `hibernate` {on};
  /// `update_pause` {days} / {until: ISO or null}; `audio_fx` {endpoint, off}; `audio_format` {endpoint, rate, bits};
  /// 0.57.1 (M) `disk_timeout` {ac, dc} in minutes (powercfg /change disk-timeout-ac|dc, no administrator rights).
  final String type;
  final Map<String, Object?> args;

  /// Same setting (the restore file keeps the first old value of each).
  String get key => switch (type) {
        'power' => 'power:${args['key']}',
        'refresh' => 'refresh:${args['device']}',
        'resolution' => 'resolution:${args['device']}',
        'audio_fx' || 'audio_format' => '$type:${args['endpoint']}',
        _ => type,
      };

  bool get needsAdmin => const {'hibernate', 'update_pause', 'audio_fx', 'audio_format'}.contains(type);

  Map<String, Object?> toJson() => {'type': type, ...args};

  static PrepAction fromJson(Map<String, Object?> j) =>
      PrepAction(j['type']! as String, {for (final e in j.entries) if (e.key != 'type') e.key: e.value});

  @override
  String toString() => jsonEncode(toJson());
}

/// One line of the list.
class PrepItem {
  PrepItem({
    required this.id,
    required this.kind,
    required this.title,
    required this.current,
    required this.target,
    required this.why,
    this.actions = const [],
    this.undo = const [],
    this.settingsUri,
    this.readBack,
    bool? ticked,
  }) : ticked = ticked ?? kind != PrepKind.settingsPage;

  /// sleep, display_off, disk_idle, resolution, lid, power_plan, usb_suspend, pcie, wifi_power, screensaver, refresh, hibernate_off,
  /// update_pause, audio_card, audio_mic, quiet.
  final String id;
  final PrepKind kind;
  final Msg title;
  final Msg current;
  final Msg target;
  final Msg why;

  /// What fixing it applies.
  final List<PrepAction> actions;

  /// What restoring it applies (the values read now).
  final List<PrepAction> undo;

  /// The Settings page (ms-settings:...) for [PrepKind.settingsPage].
  final String? settingsUri;

  /// 0.57.1 (M): the power setting read again after the fix. Anything but never (0, mains and battery) makes the item
  /// fail with what Windows reads; the log carries the value read back.
  final PrepPower? readBack;

  /// Chosen in the list (the safe ones by default).
  bool ticked;
}

/// What a fix or a restore did.
class PrepOutcome {
  PrepOutcome({this.done = const [], this.failed = const {}, this.skipped = const []});

  /// The items changed.
  final List<String> done;

  /// item id -> why it failed.
  final Map<String, String> failed;

  /// The items left (another kind, not ticked).
  final List<String> skipped;
}

/// A display mode the projector offers.
class DisplayMode {
  const DisplayMode(this.width, this.height, this.hz);
  final int width;
  final int height;
  final int hz;
}

/// An audio endpoint's settings the tool reads (Windows' FxProperties and its default shared format).
class EndpointAudio {
  const EndpointAudio({required this.endpointId, required this.name, this.enhancementsOff, this.rate, this.bits});

  /// The MMDevices key ({0.0.0.00000000}.{guid}), render or capture.
  final String endpointId;
  final String name;

  /// Disable_SysFx set (true), clear (false), unknown (null).
  final bool? enhancementsOff;
  final int? rate;
  final int? bits;
}

/// The laptop, behind an interface: the tests use a fake, the app [WindowsPrepSystem] (windows_prep.dart).
abstract class PrepSystem {
  /// The checks' reading of the laptop (power, plans, displays, registry).
  SystemProbe get probe;

  /// windows 10 or 11 (build 22000 and later), null elsewhere.
  int? get windowsVersion;

  /// A power setting of the active plan (any [PrepPower]); null = not on this laptop.
  Future<PowerSetting?> power(PrepPower key);

  /// The modes of display [device] at its current size.
  Future<List<DisplayMode>> modes(String device);

  /// The Inclusia card (render) and the measuring microphone (capture), when Windows lists them.
  Future<List<EndpointAudio>> audioSettings();

  /// Hibernation available (powercfg /a: Hibernate), null when unknown.
  Future<bool?> hibernateEnabled();

  /// Windows Update's pause end, null = not paused.
  Future<DateTime?> updatePausedUntil();

  /// Applies one no-admin action; throws [PrepFailed] with the reason.
  Future<void> apply(PrepAction a);

  /// Runs the admin [actions] in ONE elevated helper run (runas); returns the reasons of the ones that failed (empty =
  /// all done); throws [PrepFailed] when the operator said no to the UAC prompt or the helper is missing.
  Future<Map<int, String>> applyElevated(List<PrepAction> actions);

  /// 0.51.0 (P17, our run of 2026-10-29): what Windows reads back after the last [applyElevated], by action
  /// index ("48000 Hz 24-bit", "enhancements off (1)"): the show log says the real result.
  Map<int, String> get elevatedValues;

  /// Opens a Settings page.
  Future<void> openSettings(String uri);
}

class PrepFailed implements Exception {
  PrepFailed(this.reason);
  final String reason;
  @override
  String toString() => reason;
}

/// The films' frame rates and whether a film is on the projector now (the refresh rate never changes then).
class PrepContext {
  const PrepContext({this.filmFps = const [], this.filmPlaying = false, this.projectorDevice, this.cardName, this.micName});

  final List<double> filmFps;
  final bool filmPlaying;

  /// \\.\DISPLAY2 ... (the show's projector screen), null = none.
  final String? projectorDevice;

  /// A word of the Inclusia card's and the measuring microphone's names ('Inclusia', 'ZOOM').
  final String? cardName;
  final String? micName;
}

String _secs(int s) => s == 0 ? 'never' : s % 60 == 0 ? '${s ~/ 60} min' : '$s s';

Msg _timer(String code, int ac, int dc) =>
    Msg(code, 'mains ${_secs(ac)}, battery ${_secs(dc)}', {'ac': ac, 'dc': dc});

const _lidWords = ['do nothing', 'sleep', 'hibernate', 'shut down'];

/// The list for this laptop now: only what is not already right.
class LaptopPrep {
  LaptopPrep(this.system, {required this.restoreFile, this.log});

  final PrepSystem system;

  /// Per laptop, in the user folder (`<state>/laptop-restore.json`).
  final String restoreFile;

  /// The show log: every change (from -> to).
  final void Function(String type, Map<String, Object?> data)? log;

  Future<List<PrepItem>> plan(PrepContext ctx) async {
    final items = <PrepItem>[];
    Future<void> timer(String id, PrepPower key, String title, String why) async {
      final p = await system.power(key);
      if (p == null || (p.ac == 0 && p.dc == 0)) return;
      items.add(PrepItem(
        id: id,
        kind: PrepKind.noAdmin,
        title: Msg('prep.$id.title', title),
        current: _timer('prep.timer', p.ac, p.dc),
        target: const Msg('prep.never', 'never'),
        why: Msg('prep.$id.why', why),
        actions: [PrepAction('power', {'key': key.name, 'ac': 0, 'dc': 0})],
        undo: [PrepAction('power', {'key': key.name, 'ac': p.ac, 'dc': p.dc})],
      ));
    }

    // (a) power and sleep
    await timer('sleep', PrepPower.sleep, 'Sleep', 'A laptop asleep stops the film, the sound to Inclusia and the timed starts.');
    await timer('hibernate', PrepPower.hibernate, 'Hibernate after', 'Hibernating stops everything, like sleep, and takes longer to wake.');
    await timer('display_off', PrepPower.displayOff, 'Turn off the screens',
        'A screen that turns off can take the projector with it and leaves the operator blind.');
    // 0.57.1 (M, 2026-11-23): hard disks never turn off. On 2026-11-22 the film drive (USB) slept after 22 and
    // 30 minutes idle and the next film's sound broke at its start (16:01:58 a trailer 369 ms + a burst, 17:50:50 Melody
    // 4.1 s); the High performance plan turns disks off after 20 min by default.
    final disk = await system.power(PrepPower.diskIdle);
    if (disk != null && (disk.ac != 0 || disk.dc != 0)) {
      final after = disk.ac != 0 ? disk.ac : disk.dc;
      items.add(PrepItem(
        id: 'disk_idle',
        kind: PrepKind.noAdmin,
        title: const Msg('prep.disk_idle.title', 'Hard disks never turn off'),
        current: _timer('prep.timer', disk.ac, disk.dc),
        target: const Msg('prep.never', 'never'),
        why: Msg(
            'prep.disk_idle.why',
            "A USB film drive that sleeps after ${_secs(after)} makes the next film's sound break for up to 4 s at its start "
                '(seen on 2026-11-22 after 22 and 30 minutes idle; the High performance plan turns disks off after 20 min).',
            {'after': after}),
        actions: const [PrepAction('disk_timeout', {'ac': 0, 'dc': 0})],
        undo: [PrepAction('power', {'key': PrepPower.diskIdle.name, 'ac': disk.ac, 'dc': disk.dc})],
        readBack: PrepPower.diskIdle,
      ));
    }
    final lid = await system.power(PrepPower.lid);
    if (lid != null && (await system.probe.hasLid() ?? true) && (lid.ac != 0 || lid.dc != 0)) {
      String w(int v) => v >= 0 && v < _lidWords.length ? _lidWords[v] : '$v';
      items.add(PrepItem(
        id: 'lid',
        kind: PrepKind.noAdmin,
        title: const Msg('prep.lid.title', 'Closing the lid'),
        current: Msg('prep.lid.now', 'mains: ${w(lid.ac)}, battery: ${w(lid.dc)}', {'ac': lid.ac, 'dc': lid.dc}),
        target: const Msg('prep.lid.target', 'do nothing'),
        why: const Msg('prep.lid.why', 'A closed lid must never send the laptop to sleep during a film.'),
        actions: [const PrepAction('power', {'key': 'lid', 'ac': 0, 'dc': 0})],
        undo: [PrepAction('power', {'key': 'lid', 'ac': lid.ac, 'dc': lid.dc})],
      ));
    }
    final plans = await system.probe.powerPlans();
    if (plans != null && plans.active != PowerPlanIds.highPerformance && plans.active != PowerPlanIds.ultimate && plans.highPerformance) {
      items.add(PrepItem(
        id: 'power_plan',
        kind: PrepKind.noAdmin,
        title: const Msg('prep.power_plan.title', 'Power plan'),
        current: Msg('prep.power_plan.now', plans.activeName ?? plans.active, {'name': plans.activeName ?? plans.active}),
        target: const Msg('prep.power_plan.target', 'High performance'),
        why: const Msg('prep.power_plan.why',
            'Balanced lets the processor and USB slow down: the 10-03 tests heard it as gaps in the sound.'),
        actions: [const PrepAction('plan', {'guid': PowerPlanIds.highPerformance})],
        undo: [PrepAction('plan', {'guid': plans.active})],
      ));
    }
    Future<void> setting(String id, PrepPower key, int want, String title, String Function(int) word, String why) async {
      final p = await system.power(key);
      if (p == null || (p.ac == want && p.dc == want)) return;
      items.add(PrepItem(
        id: id,
        kind: PrepKind.noAdmin,
        title: Msg('prep.$id.title', title),
        current: Msg('prep.$id.now', 'mains: ${word(p.ac)}, battery: ${word(p.dc)}', {'ac': p.ac, 'dc': p.dc}),
        target: Msg('prep.$id.target', word(want)),
        why: Msg('prep.$id.why', why),
        actions: [PrepAction('power', {'key': key.name, 'ac': want, 'dc': want})],
        undo: [PrepAction('power', {'key': key.name, 'ac': p.ac, 'dc': p.dc})],
      ));
    }

    await setting('usb_suspend', PrepPower.usbSuspend, 0, 'USB selective suspend', (v) => v == 0 ? 'off' : 'on',
        'Windows may put the Inclusia card to sleep between sounds: the film would play with no sound to the guests.');
    await setting('pcie', PrepPower.pcieAspm, 0, 'PCI Express link state power saving',
        (v) => const ['off', 'moderate', 'maximum'][v.clamp(0, 2)], 'Power saving on the PCI Express bus adds delays to USB and Wi-Fi.');
    await setting('wifi_power', PrepPower.wifiPower, 0, 'Wi-Fi adapter power saving',
        (v) => const ['maximum performance', 'low saving', 'medium saving', 'maximum saving'][v.clamp(0, 3)],
        'A Wi-Fi adapter that saves power drops the hub control and the phone streams for moments.');
    // (b) quiet during the show
    final hib = await system.hibernateEnabled();
    if (hib == true) {
      items.add(PrepItem(
        id: 'hibernate_off',
        kind: PrepKind.admin,
        title: const Msg('prep.hibernate_off.title', 'Hibernation'),
        current: const Msg('prep.on', 'on'),
        target: const Msg('prep.off', 'off'),
        why: const Msg('prep.hibernate_off.why', 'With hibernation off nothing can put the laptop into it, even on low battery.'),
        actions: [const PrepAction('hibernate', {'on': false})],
        undo: [const PrepAction('hibernate', {'on': true})],
      ));
    }
    final paused = await system.updatePausedUntil();
    if (paused == null || paused.isBefore(DateTime.now().add(const Duration(days: 1)))) {
      items.add(PrepItem(
        id: 'update_pause',
        kind: PrepKind.admin,
        title: const Msg('prep.update_pause.title', 'Windows Update'),
        current: paused == null ? const Msg('prep.update.not_paused', 'not paused') : Msg('prep.update.until', 'paused until ${_day(paused)}', {'day': _day(paused)}),
        target: const Msg('prep.update.target', 'paused 7 days'),
        why: const Msg('prep.update_pause.why', 'An update can download during a film and restart the laptop at night.'),
        actions: [const PrepAction('update_pause', {'days': 7})],
        undo: [PrepAction('update_pause', {'until': paused?.toUtc().toIso8601String()})],
      ));
    }
    final ss = await system.probe.registry(r'HKCU\Control Panel\Desktop');
    if (ss != null && ss['ScreenSaveActive'] == '1' && (ss['SCRNSAVE.EXE'] ?? '').isNotEmpty) {
      items.add(PrepItem(
        id: 'screensaver',
        kind: PrepKind.noAdmin,
        title: const Msg('prep.screensaver.title', 'Screen saver'),
        current: const Msg('prep.on', 'on'),
        target: const Msg('prep.off', 'off'),
        why: const Msg('prep.screensaver.why', 'A screen saver can cover the operator screen or the projector.'),
        actions: [const PrepAction('screensaver', {'active': false})],
        undo: [const PrepAction('screensaver', {'active': true})],
      ));
    }
    final win11 = (system.windowsVersion ?? 10) >= 11;
    items.add(PrepItem(
      id: 'quiet',
      kind: PrepKind.settingsPage,
      title: win11 ? const Msg('prep.quiet.title11', 'Do not disturb') : const Msg('prep.quiet.title10', 'Focus assist'),
      current: const Msg('prep.quiet.now', 'Windows does not let a program read or set it'),
      target: win11 ? const Msg('prep.quiet.target11', 'on') : const Msg('prep.quiet.target10', 'Alarms only'),
      why: win11
          ? const Msg('prep.quiet.why11', 'Notification pop-ups must never show on the projector. Settings opens: switch Do not disturb on.')
          : const Msg('prep.quiet.why10', 'Notification pop-ups must never show on the projector. Settings opens: choose Alarms only.'),
      settingsUri: win11 ? 'ms-settings:notifications' : 'ms-settings:quiethours',
    ));
    // (c) the projector's refresh rate
    final dev = ctx.projectorDevice;
    if (dev != null && ctx.filmFps.isNotEmpty) {
      final d = (await system.probe.displays()).where((x) => x.device == dev).firstOrNull;
      final hz = d?.refreshHz;
      if (d != null && hz != null && !_suits(hz, ctx.filmFps)) {
        final modes = await system.modes(dev);
        final best = _bestHz(modes, d, ctx.filmFps);
        if (best != null) {
          items.add(PrepItem(
            id: 'refresh',
            kind: PrepKind.noAdmin,
            title: const Msg('prep.refresh.title', "The projector's refresh rate"),
            current: Msg('prep.hz', '$hz Hz', {'hz': hz}),
            target: Msg('prep.hz', '$best Hz', {'hz': best}),
            why: Msg('prep.refresh.why', 'At $hz Hz the films (${ctx.filmFps.map(_fps).join(', ')} fps) would judder.',
                {'hz': hz, 'fps': [for (final f in ctx.filmFps) _fps(f)]}),
            actions: [PrepAction('refresh', {'device': dev, 'hz': best})],
            undo: [PrepAction('refresh', {'device': dev, 'hz': hz})],
            ticked: !ctx.filmPlaying,
          ));
        }
      }
    }
    // 0.57.3 (Q3): the projector display at the films' size (1920x1080), when it offers it
    if (dev != null) {
      final d = (await system.probe.displays()).where((x) => x.device == dev).firstOrNull;
      final w = d?.modeWidth, h = d?.modeHeight;
      if (d != null && w != null && h != null && (w != 1920 || h != 1080)) {
        final modes = await system.modes(dev);
        if (modes.any((m) => m.width == 1920 && m.height == 1080)) {
          items.add(PrepItem(
            id: 'resolution',
            kind: PrepKind.noAdmin,
            title: const Msg('prep.resolution.title', "The projector display's size"),
            current: Msg('prep.resolution.now', '${w}x$h', {'w': w, 'h': h}),
            target: const Msg('prep.resolution.target', '1920x1080'),
            why: const Msg('prep.resolution.why', 'The films are 1920x1080: at another size the picture is scaled and softer.'),
            actions: [PrepAction('resolution', {'device': dev, 'w': 1920, 'h': 1080})],
            undo: [PrepAction('resolution', {'device': dev, 'w': w, 'h': h})],
            ticked: !ctx.filmPlaying,
          ));
        }
      }
    }
    // (d) audio: enhancements off, 48 kHz 24-bit
    for (final e in await system.audioSettings()) {
      final isMic = ctx.micName != null && e.name.toLowerCase().contains(ctx.micName!.toLowerCase());
      final id = isMic ? 'audio_mic' : 'audio_card';
      final acts = <PrepAction>[], undo = <PrepAction>[];
      if (e.enhancementsOff != true) {
        acts.add(PrepAction('audio_fx', {'endpoint': e.endpointId, 'off': true}));
        undo.add(PrepAction('audio_fx', {'endpoint': e.endpointId, 'off': false}));
      }
      if (e.rate != 48000 || e.bits != 24) {
        acts.add(PrepAction('audio_format', {'endpoint': e.endpointId, 'rate': 48000, 'bits': 24}));
        if (e.rate != null && e.bits != null) undo.add(PrepAction('audio_format', {'endpoint': e.endpointId, 'rate': e.rate, 'bits': e.bits}));
      }
      if (acts.isEmpty) continue;
      items.add(PrepItem(
        id: id,
        kind: PrepKind.admin,
        title: isMic
            ? Msg('prep.audio_mic.title', 'The measuring microphone (${e.name})', {'name': e.name})
            : Msg('prep.audio_card.title', 'The Inclusia sound card (${e.name})', {'name': e.name}),
        current: Msg('prep.audio.now', '${e.enhancementsOff == true ? 'no enhancements' : 'enhancements on'}, ${e.rate ?? '?'} Hz ${e.bits ?? '?'}-bit',
            {'fx': e.enhancementsOff, 'rate': e.rate, 'bits': e.bits}),
        target: const Msg('prep.audio.target', 'no enhancements, 48000 Hz 24-bit'),
        why: isMic
            ? const Msg('prep.audio_mic.why', "Windows' voice processing cut the 10-27 EQ test's first runs (an 8 kHz cut and a noise gate).")
            : const Msg('prep.audio_card.why', 'The films go to Inclusia untouched only without enhancements, at 48 kHz 24-bit.'),
        actions: acts,
        undo: undo,
      ));
    }
    return items;
  }

  /// Applies the ticked no-admin items (all at once), after saving their old values.
  Future<PrepOutcome> fix(List<PrepItem> items) => _run(items, PrepKind.noAdmin);

  /// Applies the ticked admin items in ONE elevated helper run, after saving their old values.
  Future<PrepOutcome> fixAdmin(List<PrepItem> items) => _run(items, PrepKind.admin);

  Future<PrepOutcome> _run(List<PrepItem> items, PrepKind kind) async {
    final mine = [for (final i in items) if (i.kind == kind && i.ticked) i];
    final skipped = [for (final i in items) if (!mine.contains(i)) i.id];
    if (mine.isEmpty) return PrepOutcome(skipped: skipped);
    _save([for (final i in mine) ...i.undo]);
    final done = <String>[], failed = <String, String>{};
    if (kind == PrepKind.noAdmin) {
      for (final i in mine) {
        try {
          for (final a in i.actions) {
            await system.apply(a);
          }
          String? back;
          final rb = i.readBack;
          if (rb != null) {
            final p = await system.power(rb);
            if (p == null) throw PrepFailed('Windows does not read the new value back');
            back = _timer('prep.timer', p.ac, p.dc).en;
            if (p.ac != 0 || p.dc != 0) throw PrepFailed('Windows still reads $back');
          }
          done.add(i.id);
          log?.call('laptop_prep', {'item': i.id, 'from': i.current.en, 'to': i.target.en, 'read_back': ?back});
        } on PrepFailed catch (e) {
          failed[i.id] = e.reason;
          log?.call('laptop_prep_failed', {'item': i.id, 'why': e.reason});
        }
      }
    } else {
      final all = [for (final i in mine) ...i.actions];
      Map<int, String> errs;
      try {
        errs = await system.applyElevated(all);
      } on PrepFailed catch (e) {
        for (final i in mine) {
          failed[i.id] = e.reason;
        }
        log?.call('laptop_prep_failed', {'items': [for (final i in mine) i.id], 'why': e.reason});
        return PrepOutcome(failed: failed, skipped: skipped);
      }
      var k = 0;
      for (final i in mine) {
        final mineErr = [for (var j = 0; j < i.actions.length; j++) errs[k + j]].whereType<String>().toList();
        k += i.actions.length;
        final now = [for (var j = 0; j < i.actions.length; j++) system.elevatedValues[k - i.actions.length + j]].whereType<String>().toList();
        if (mineErr.isEmpty) {
          done.add(i.id);
          log?.call('laptop_prep', {'item': i.id, 'from': i.current.en, 'to': i.target.en, 'admin': true, if (now.isNotEmpty) 'read_back': now});
        } else {
          failed[i.id] = mineErr.join('; ');
          log?.call('laptop_prep_failed', {'item': i.id, 'why': failed[i.id]});
        }
      }
    }
    return PrepOutcome(done: done, failed: failed, skipped: skipped);
  }

  /// Opens the Settings page of a [PrepKind.settingsPage] item.
  Future<void> openPage(PrepItem i) async {
    if (i.settingsUri != null) await system.openSettings(i.settingsUri!);
  }

  /// What Restore would put back (the saved old values), null when nothing was saved.
  List<PrepAction>? saved() {
    final f = File(restoreFile);
    if (!f.existsSync()) return null;
    try {
      final j = jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
      return [for (final a in (j['actions']! as List).cast<Map<String, Object?>>()) PrepAction.fromJson(a)];
    } on Object {
      return null;
    }
  }

  /// Restore my laptop: the saved old values back (no-admin ones by the player, admin ones in one helper run when
  /// [admin]); the file is removed when all came back. Returns what was restored and what failed.
  Future<PrepOutcome> restore({bool admin = false}) async {
    final acts = saved() ?? const [];
    final done = <String>[], failed = <String, String>{}, left = <PrepAction>[];
    final user = [for (final a in acts) if (!a.needsAdmin) a], adm = [for (final a in acts) if (a.needsAdmin) a];
    for (final a in user) {
      try {
        await system.apply(a);
        done.add(a.key);
        log?.call('laptop_restore', {'what': a.key, 'to': a.args});
      } on PrepFailed catch (e) {
        failed[a.key] = e.reason;
        left.add(a);
      }
    }
    if (adm.isNotEmpty) {
      if (!admin) {
        left.addAll(adm);
      } else {
        try {
          final errs = await system.applyElevated(adm);
          for (var k = 0; k < adm.length; k++) {
            if (errs[k] == null) {
              done.add(adm[k].key);
              log?.call('laptop_restore', {'what': adm[k].key, 'to': adm[k].args, 'admin': true});
            } else {
              failed[adm[k].key] = errs[k]!;
              left.add(adm[k]);
            }
          }
        } on PrepFailed catch (e) {
          for (final a in adm) {
            failed[a.key] = e.reason;
          }
          left.addAll(adm);
        }
      }
    }
    final f = File(restoreFile);
    if (left.isEmpty) {
      if (f.existsSync()) f.deleteSync();
    } else {
      _write(left);
    }
    return PrepOutcome(done: done, failed: failed, skipped: [for (final a in left) if (!failed.containsKey(a.key)) a.key]);
  }

  /// Keeps the FIRST old value of each setting (a second Fix never overwrites the laptop's own value).
  void _save(List<PrepAction> undo) {
    final have = saved() ?? <PrepAction>[];
    final keys = {for (final a in have) a.key};
    _write([...have, for (final a in undo) if (!keys.contains(a.key)) a]);
  }

  void _write(List<PrepAction> acts) {
    final f = File(restoreFile);
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(const JsonEncoder.withIndent('  ').convert({
      'format': 'ecoframes-laptop-restore',
      'version': 1,
      'about': 'The laptop settings before Prepare this laptop changed them (Restore my laptop puts them back).',
      'actions': [for (final a in acts) a.toJson()],
    }));
  }
}

String _day(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String _fps(double f) => f == f.roundToDouble() ? '${f.round()}' : f.toStringAsFixed(3).replaceFirst(RegExp(r'0+$'), '');

double _real(int hz) => const {23: 23.976, 29: 29.97, 47: 47.952, 59: 59.94, 71: 71.928, 119: 119.88}[hz] ?? hz.toDouble();

bool _suits(int hz, List<double> fps) => fps.every((f) {
      final r = _real(hz) / f;
      return r.round() >= 1 && (r - r.round()).abs() <= 0.002 * r;
    });

/// The lowest refresh rate at the display's size that suits every film (50 Hz for 25 fps), null when none.
int? _bestHz(List<DisplayMode> modes, DisplayInfo d, List<double> fps) {
  final hz = {
    for (final m in modes)
      if ((d.modeWidth == null || m.width == d.modeWidth) && (d.modeHeight == null || m.height == d.modeHeight) && m.hz >= 24) m.hz,
  }.toList()
    ..sort();
  for (final h in hz) {
    if (_suits(h, fps)) return h;
  }
  return null;
}
