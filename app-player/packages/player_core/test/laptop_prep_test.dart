// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
// 0.49.0 (P15, items 30 and 30b): Prepare this laptop with a FAKE system layer: no test ever changes the build PC
// or runs the elevated helper. The case is our screening-test laptop of 2026-10-28: sleep after 30 min on
// mains, the screen off after 10 min, the lid = sleep, High performance already, a 60 Hz projector for 25 fps films.
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

class _Probe implements SystemProbe {
  _Probe(this.plans, this.displaysNow);
  PowerPlans plans;
  List<DisplayInfo> displaysNow;
  Map<String, String> desktop = {'ScreenSaveActive': '1', 'SCRNSAVE.EXE': r'C:\Windows\system32\Mystify.scr'};

  @override
  String get os => 'windows';
  @override
  Duration get localOffset => const Duration(hours: 2);
  @override
  Future<PowerSetting?> power(PowerKey key) async => null;
  @override
  Future<bool?> hasLid() async => true;
  @override
  Future<PowerPlans?> powerPlans() async => plans;
  @override
  Future<Map<String, String>?> registry(String key) async => key == r'HKCU\Control Panel\Desktop' ? desktop : null;
  @override
  Future<NotificationState?> notificationState() async => NotificationState.acceptsNotifications;
  @override
  Future<List<DisplayInfo>> displays() async => displaysNow;
  @override
  Future<List<AudioEndpoint>> audioEndpoints() async => const [];
}

class _Fake implements PrepSystem {
  _Fake(this.probe);

  @override
  final _Probe probe;
  @override
  int? windowsVersion = 10;

  final power_ = <PrepPower, PowerSetting>{
    PrepPower.sleep: const PowerSetting(1800, 900),
    PrepPower.hibernate: const PowerSetting(0, 0),
    PrepPower.displayOff: const PowerSetting(600, 300),
    PrepPower.lid: const PowerSetting(1, 1),
    PrepPower.usbSuspend: const PowerSetting(0, 0),
    PrepPower.pcieAspm: const PowerSetting(0, 2),
    PrepPower.wifiPower: const PowerSetting(0, 0),
  };
  bool hib = true;
  DateTime? paused;
  List<EndpointAudio> audio = const [
    EndpointAudio(endpointId: 'render:{aaaa}', name: 'Speakers (Inclusia Hub 16ch)', enhancementsOff: false, rate: 48000, bits: 16),
  ];
  final applied = <PrepAction>[];
  final elevated = <List<PrepAction>>[];
  final opened = <String>[];
  String? refuse; // a type apply refuses
  bool uacNo = false;
  bool diskStuck = false; // 0.57.1 (M): powercfg /change succeeds but Windows keeps the old disk timeout

  @override
  Future<PowerSetting?> power(PrepPower key) async => power_[key];
  @override
  Future<List<DisplayMode>> modes(String device) async =>
      const [DisplayMode(1920, 1080, 60), DisplayMode(1920, 1080, 50), DisplayMode(1920, 1080, 24), DisplayMode(1280, 720, 25)];
  @override
  Future<List<EndpointAudio>> audioSettings() async => audio;
  @override
  Future<bool?> hibernateEnabled() async => hib;
  @override
  Future<DateTime?> updatePausedUntil() async => paused;

  @override
  Future<void> apply(PrepAction a) async {
    if (a.type == refuse) throw PrepFailed('refused');
    applied.add(a);
    if (a.type == 'power') power_[PrepPower.byName(a.args['key']! as String)!] = PowerSetting(a.args['ac']! as int, a.args['dc']! as int);
    if (a.type == 'disk_timeout' && !diskStuck) {
      power_[PrepPower.diskIdle] = PowerSetting((a.args['ac']! as int) * 60, (a.args['dc']! as int) * 60);
    }
  }

  @override
  Map<int, String> get elevatedValues => const {};

  @override
  Future<Map<int, String>> applyElevated(List<PrepAction> actions) async {
    if (uacNo) throw PrepFailed('the administrator question was answered no');
    elevated.add(actions);
    return {};
  }

  @override
  Future<void> openSettings(String uri) async => opened.add(uri);
}

/// 0.51.0 (P17): the Inclusia endpoint's two values behind the helper's commands: `reg query` of the format, and the
/// PowerShell SetValue / read-back scripts (read from their -EncodedCommand). Null for any other command.
class _FakeAudioReg {
  /// WAVEFORMATEXTENSIBLE, 16 channels, 48000 Hz 16-bit, PCM
  static final format16 = _bytes('FEFF100080BB0000007017002000100016001000000000000100000000001000800000AA00389B71');

  static List<int> _bytes(String h) => [for (var i = 0; i + 1 < h.length; i += 2) int.parse(h.substring(i, i + 2), radix: 16)];
  static String _hex(List<int> b) => [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join().toUpperCase();

  final values = <String, Object>{deviceFormat: format16}; // no Disable_SysFx value yet: enhancements on
  bool denied = false; // SetValue refused, as reg add was for us
  int? readsBack; // Windows reads this DWORD whatever was set

  ProcessResult? run(String exe, List<String> args) {
    if (exe == 'reg' && args.first == 'query') {
      final v = values[deviceFormat];
      if (v is! List<int>) return ProcessResult(0, 1, '', 'ERROR: The system was unable to find the specified registry key or value.');
      return ProcessResult(0, 0, '\r\nHKEY_LOCAL_MACHINE\\...\\Properties\r\n    $deviceFormat    REG_BINARY    ${_hex(v)}\r\n', '');
    }
    final s = exe == 'powershell' ? scriptOfArgs(args) : null;
    if (s == null) return null;
    final name = RegExp(r"^\$name = '(.*)'\r?$", multiLine: true).firstMatch(s)![1]!;
    if (s.contains('SetValue(')) {
      if (denied) return ProcessResult(0, 1, '', 'Requested registry access is not allowed.\r\n');
      final d = RegExp(r'\[int\](\d+), \[Microsoft\.Win32\.RegistryValueKind\]::DWord').firstMatch(s);
      final b = RegExp(r'\[byte\[\]\]\(([^)]*)\), \[Microsoft\.Win32\.RegistryValueKind\]::Binary').firstMatch(s);
      values[name] = d != null ? (readsBack ?? int.parse(d[1]!)) : [for (final x in b![1]!.split(',')) int.parse(x)];
    }
    final v = values[name];
    return ProcessResult(0, 0, 'now: ${v == null ? '(none)' : v is List<int> ? _hex(v) : '$v'}\r\n', '');
  }
}

const _projector = DisplayInfo(
    index: 1, device: r'\\.\DISPLAY2', left: 1920, top: 0, right: 3840, bottom: 1080, primary: false, modeWidth: 1920, modeHeight: 1080, refreshHz: 60);

void main() {
  late Directory tmp;
  late _Fake sys;
  late LaptopPrep prep;
  final log = <(String, Map<String, Object?>)>[];

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('laptop_prep_');
    sys = _Fake(_Probe(const PowerPlans(active: PowerPlanIds.highPerformance, highPerformance: true), [_projector]));
    log.clear();
    prep = LaptopPrep(sys, restoreFile: '${tmp.path}/laptop-restore.json', log: (t, d) => log.add((t, d)));
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  const ctx = PrepContext(filmFps: [25], projectorDevice: r'\\.\DISPLAY2');

  test("the screening test's laptop: each problem with its value now -> the new one, why and its kind", () async {
    final items = await prep.plan(ctx);
    final byId = {for (final i in items) i.id: i};
    expect(byId.keys, containsAll(['sleep', 'display_off', 'lid', 'pcie', 'screensaver', 'hibernate_off', 'update_pause', 'quiet', 'refresh', 'audio_card']));
    expect(byId.keys, isNot(contains('power_plan')), reason: 'High performance already');
    expect(byId.keys, isNot(contains('hibernate')), reason: 'already never');
    expect(byId['sleep']!.current.en, 'mains 30 min, battery 15 min');
    expect(byId['sleep']!.target.en, 'never');
    expect(byId['lid']!.current.en, 'mains: sleep, battery: sleep');
    expect(byId['refresh']!.current.en, '60 Hz');
    expect(byId['refresh']!.target.en, '50 Hz', reason: 'the lowest rate at 1920x1080 that suits 25 fps');
    expect(byId['sleep']!.kind, PrepKind.noAdmin);
    expect(byId['update_pause']!.kind, PrepKind.admin);
    expect(byId['audio_card']!.kind, PrepKind.admin);
    expect(byId['audio_card']!.current.en, 'enhancements on, 48000 Hz 16-bit');
    expect(byId['quiet']!.kind, PrepKind.settingsPage);
    expect(byId['quiet']!.settingsUri, 'ms-settings:quiethours', reason: 'Windows 10: Focus assist');
    expect(byId['quiet']!.ticked, isFalse, reason: 'a Settings page is opened by hand');
    for (final i in items) {
      expect(i.why.en, isNotEmpty, reason: i.id);
    }
  });

  test('Windows 11: Do not disturb on the notifications page', () async {
    sys.windowsVersion = 11;
    final q = (await prep.plan(ctx)).firstWhere((i) => i.id == 'quiet');
    expect(q.settingsUri, 'ms-settings:notifications');
    expect(q.title.en, 'Do not disturb');
  });

  test('Fix selected: every no-admin item at once, nothing elevated; the old values saved first; each change logged', () async {
    final items = await prep.plan(ctx);
    final r = await prep.fix(items);
    expect(r.done, containsAll(['sleep', 'display_off', 'lid', 'pcie', 'screensaver', 'refresh']));
    expect(sys.elevated, isEmpty, reason: 'the admin items wait for their own button');
    expect(r.skipped, containsAll(['hibernate_off', 'update_pause', 'audio_card', 'quiet']));
    expect(sys.applied.map((a) => a.type), containsAll(['power', 'screensaver', 'refresh']));
    final saved = prep.saved()!;
    expect(saved.firstWhere((a) => a.key == 'power:sleep').args, {'key': 'sleep', 'ac': 1800, 'dc': 900});
    expect(saved.firstWhere((a) => a.key == r'refresh:\\.\DISPLAY2').args['hz'], 60);
    expect(log.where((l) => l.$1 == 'laptop_prep').map((l) => l.$2['item']), containsAll(['sleep', 'refresh']));
    expect(log.firstWhere((l) => l.$2['item'] == 'sleep').$2, containsPair('from', 'mains 30 min, battery 15 min'));
    // re-run the checks: the fixed ones are gone
    final again = await prep.plan(ctx);
    expect(again.map((i) => i.id), isNot(contains('sleep')));
  });

  test('an unticked item is left; a refusal is said and the others go on', () async {
    final items = await prep.plan(ctx);
    items.firstWhere((i) => i.id == 'display_off').ticked = false;
    sys.refuse = 'screensaver';
    final r = await prep.fix(items);
    expect(r.skipped, contains('display_off'));
    expect(r.failed, {'screensaver': 'refused'});
    expect(r.done, contains('sleep'));
  });

  test('the refresh rate is not ticked while a film plays', () async {
    final items = await prep.plan(const PrepContext(filmFps: [25], projectorDevice: r'\\.\DISPLAY2', filmPlaying: true));
    expect(items.firstWhere((i) => i.id == 'refresh').ticked, isFalse);
  });

  test('Also fix these (needs administrator): ONE helper run for all the admin items', () async {
    final items = await prep.plan(ctx);
    final r = await prep.fixAdmin(items);
    expect(sys.elevated, hasLength(1));
    expect(sys.elevated.single.map((a) => a.type), ['hibernate', 'update_pause', 'audio_fx', 'audio_format']);
    expect(r.done, containsAll(['hibernate_off', 'update_pause', 'audio_card']));
    expect(log.where((l) => l.$2['admin'] == true), hasLength(3));
  });

  test('saying no to the UAC question harms nothing: every admin item is told, nothing else changes', () async {
    sys.uacNo = true;
    final items = await prep.plan(ctx);
    final r = await prep.fixAdmin(items);
    expect(r.done, isEmpty);
    expect(r.failed.keys, containsAll(['hibernate_off', 'update_pause', 'audio_card']));
    expect(sys.applied, isEmpty);
  });

  test('Restore my laptop: the saved old values back, the first old value kept over a second fix', () async {
    await prep.fix(await prep.plan(ctx));
    // a second fix after the operator set sleep to 5 min by hand: the laptop's own 30 min stays the one to restore
    sys.power_[PrepPower.sleep] = const PowerSetting(300, 300);
    await prep.fix(await prep.plan(ctx));
    sys.applied.clear();
    final r = await prep.restore();
    expect(r.done, containsAll(['power:sleep', r'refresh:\\.\DISPLAY2', 'screensaver']));
    expect(sys.applied.firstWhere((a) => a.key == 'power:sleep').args, {'key': 'sleep', 'ac': 1800, 'dc': 900});
    expect(File(prep.restoreFile).existsSync(), isFalse, reason: 'all came back');
    expect(log.where((l) => l.$1 == 'laptop_restore'), isNotEmpty);
  });

  test('Restore with admin values: kept for the administrator step unless asked', () async {
    final items = await prep.plan(ctx);
    await prep.fixAdmin(items);
    final r = await prep.restore();
    expect(r.skipped, isNotEmpty);
    expect(File(prep.restoreFile).existsSync(), isTrue);
    final r2 = await prep.restore(admin: true);
    expect(r2.done, contains('hibernate'));
    expect(sys.elevated.last.map((a) => a.type), contains('hibernate'));
    expect(File(prep.restoreFile).existsSync(), isFalse);
  });

  group('the helper (fake commands)', () {
    test('hibernation, the update pause and the audio endpoint, then the audio service restarts', () async {
      final calls = <List<String>>[];
      final reg = _FakeAudioReg();
      Future<ProcessResult> run(String exe, List<String> args) async {
        calls.add([exe, ...args]);
        return reg.run(exe, args) ?? ProcessResult(0, 0, '', '');
      }

      final values = <int, String>{};
      final errs = await runAdminActions([
        const PrepAction('hibernate', {'on': false}),
        const PrepAction('update_pause', {'days': 7}),
        const PrepAction('audio_fx', {'endpoint': 'render:{aaaa}', 'off': true}),
        const PrepAction('audio_format', {'endpoint': 'render:{aaaa}', 'rate': 48000, 'bits': 24}),
      ], run, now: () => DateTime.utc(2026, 10, 28, 18), values: values);
      expect(errs, isEmpty);
      expect(calls.first, ['powercfg', '/hibernate', 'off']);
      expect(calls.where((c) => c.contains('PauseUpdatesExpiryTime')).single, contains('2026-11-04T18:00:00Z'));
      // 0.51.0 (P17): no reg add for the audio endpoints (Access is denied even elevated), a SetValue-only script
      expect(calls.where((c) => c[0] == 'reg' && c[1] == 'add' && (c.contains(disableSysFx) || c.contains(deviceFormat))), isEmpty);
      final bytes = reg.values[deviceFormat]! as List<int>;
      expect(formatOf(bytes), (48000, 24));
      expect(bytes[2] | bytes[3] << 8, 16, reason: 'the channels kept');
      expect(reg.values[disableSysFx], 1);
      final restart = calls.indexWhere((c) => c.last == 'Restart-Service -Force -Name Audiosrv');
      expect(restart, greaterThan(0));
      // read back again after the restart, one per value
      final after = [for (final c in calls.skip(restart + 1)) scriptOfArgs(c.sublist(1))];
      expect(after, hasLength(2));
      expect(after.every((s) => s != null && !s.contains('SetValue(') && s.contains(r'$base.OpenSubKey($path, $false)')), isTrue);
      expect(values, {2: 'enhancements off (1)', 3: '48000 Hz 24-bit'});
    });

    test('0.51.0 (P17): the audio script opens the EXISTING key with SetValue rights only, sets, then reads back', () async {
      const fxKey = r'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Render\{aaaa}\FxProperties';
      final s = setValueScript(fxKey, disableSysFx, dword: 1);
      expect(s, contains(r"$path = 'SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Render\{aaaa}\FxProperties'"));
      expect(s, contains("\$name = '$disableSysFx'"));
      expect(s, contains('OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)'));
      expect(s, contains(r'OpenSubKey($path, [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadWriteSubTree, '
          '[System.Security.AccessControl.RegistryRights]::SetValue)'));
      expect(s, contains(r'$w.SetValue($name, [int]1, [Microsoft.Win32.RegistryValueKind]::DWord)'));
      expect(s, isNot(contains('CreateSubKey')), reason: 'a missing key is an error, never created');
      expect(s, isNot(contains('reg add')));
      // the read-back after the write, with ReadKey only
      expect(s.indexOf(r'$base.OpenSubKey($path, $false)'), greaterThan(s.indexOf(r'$w.SetValue(')));
      expect(s, contains("'now: '"));
      expect(s.codeUnits.every((c) => c < 128), isTrue, reason: 'ASCII');

      const fmtKey = r'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Render\{aaaa}\Properties';
      final b = setValueScript(fmtKey, deviceFormat, binary: const [0xFE, 0xFF, 0x10, 0x00]);
      expect(b, contains("\$name = '$deviceFormat'"));
      expect(b, contains(r'$w.SetValue($name, [byte[]](0xFE,0xFF,0x10,0x00), [Microsoft.Win32.RegistryValueKind]::Binary)'));

      // the command line: -EncodedCommand (UTF-16LE base64) and back
      final args = powerShellArgs(s);
      expect(args, containsAllInOrder(['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-EncodedCommand']));
      expect(args.join(' '), isNot(contains(disableSysFx)), reason: 'nothing to quote on the command line');
      expect(scriptOfArgs(args), s);
      // a quote in a name is doubled inside the single-quoted PowerShell string
      expect(setValueScript(fxKey, "a'b", dword: 0), contains("\$name = 'a''b'"));
    });

    test("0.51.0 (P17): our Access is denied is reported with Windows' own words, never as done", () async {
      final reg = _FakeAudioReg()..denied = true;
      final values = <int, String>{};
      final errs = await runAdminActions([
        const PrepAction('audio_fx', {'endpoint': 'render:{aaaa}', 'off': true}),
        const PrepAction('audio_format', {'endpoint': 'render:{aaaa}', 'rate': 48000, 'bits': 24}),
      ], (exe, args) async => reg.run(exe, args) ?? ProcessResult(0, 0, '', ''), values: values);
      expect(errs.keys, [0, 1]);
      expect(errs[0], contains('Requested registry access is not allowed.'));
      expect(errs[0], startsWith('powershell: exit 1'));
      expect(values, isEmpty);
    });

    test('0.51.0 (P17): a value that reads back different is an error (right after the write and after the restart)', () async {
      final reg = _FakeAudioReg()..readsBack = 0;
      final errs = await runAdminActions([const PrepAction('audio_fx', {'endpoint': 'render:{aaaa}', 'off': true})],
          (exe, args) async => reg.run(exe, args) ?? ProcessResult(0, 0, '', ''));
      expect(errs[0], contains('Windows reads back enhancements on (0), not enhancements off (1)'));

      // the audio service puts the old format back on its restart
      final reg2 = _FakeAudioReg();
      final values = <int, String>{};
      Future<ProcessResult> run2(String exe, List<String> args) async {
        if (exe == 'powershell' && args.last == 'Restart-Service -Force -Name Audiosrv') reg2.values[deviceFormat] = _FakeAudioReg.format16;
        return reg2.run(exe, args) ?? ProcessResult(0, 0, '', '');
      }

      final errs2 = await runAdminActions([const PrepAction('audio_format', {'endpoint': 'render:{aaaa}', 'rate': 48000, 'bits': 24})], run2,
          values: values);
      expect(errs2[0], contains('after the audio service restarted Windows reads back 48000 Hz 16-bit, not 48000 Hz 24-bit'));
      expect(values, isEmpty);
    });

    test('0.51.0 (P17): Restore my laptop takes the same SetValue path (enhancements back on, the old format)', () async {
      final calls = <List<String>>[];
      final reg = _FakeAudioReg()
        ..values[disableSysFx] = 1
        ..values[deviceFormat] = withFormat(_FakeAudioReg.format16, 48000, 24);
      Future<ProcessResult> run(String exe, List<String> args) async {
        calls.add([exe, ...args]);
        return reg.run(exe, args) ?? ProcessResult(0, 0, '', '');
      }

      // the undo actions Prepare this laptop saved for the 0.49.0 case (laptop_prep.dart: audio_card)
      final errs = await runAdminActions([
        const PrepAction('audio_fx', {'endpoint': 'render:{aaaa}', 'off': false}),
        const PrepAction('audio_format', {'endpoint': 'render:{aaaa}', 'rate': 48000, 'bits': 16}),
      ], run);
      expect(errs, isEmpty);
      expect(reg.values[disableSysFx], 0);
      expect(formatOf(reg.values[deviceFormat]! as List<int>), (48000, 16));
      expect(calls.where((c) => c[0] == 'reg' && c[1] == 'add'), isEmpty);
      final sets = [for (final c in calls) if (c[0] == 'powershell') scriptOfArgs(c.sublist(1))].whereType<String>().where((s) => s.contains('SetValue('));
      expect(sets, hasLength(2));
      expect(sets.every((s) => s.contains('[System.Security.AccessControl.RegistryRights]::SetValue)')), isTrue);
      expect(sets.first, contains('[int]0, [Microsoft.Win32.RegistryValueKind]::DWord'));
    });

    test('0.51.0 (P17): the result file carries the values read back', () async {
      final reg = _FakeAudioReg();
      final job = File('${tmp.path}/job.json')
        ..writeAsStringSync('{"actions":[${const PrepAction('audio_fx', {'endpoint': 'render:{aaaa}', 'off': true})}]}');
      final res = '${tmp.path}/result.json';
      final code = await runAdminJob(job.path, res, (exe, args) async => reg.run(exe, args) ?? ProcessResult(0, 0, '', ''));
      expect(code, 0);
      final text = File(res).readAsStringSync();
      expect(text, contains('"errors":{}'));
      expect(text, contains('"values":{"0":"enhancements off (1)"}'));
    });

    test('a failing step is reported with its index; the others still run', () async {
      Future<ProcessResult> run(String exe, List<String> args) async => ProcessResult(0, exe == 'powercfg' ? 1 : 0, '', 'Access is denied.');
      final errs = await runAdminActions([const PrepAction('hibernate', {'on': false}), const PrepAction('update_pause', {'until': null})], run);
      expect(errs.keys, [0]);
      expect(errs[0], contains('Access is denied.'));
    });
  });

  // 0.57.3 (Q3): the projector display at the films' size, with its undo
  test("Q3: the projector display at another size: 1920x1080 when it offers it; Restore puts the old size back", () async {
    sys.probe.displaysNow = [
      const DisplayInfo(
          index: 1, device: r'\\.\DISPLAY2', left: 1920, top: 0, right: 3200, bottom: 720, primary: false, modeWidth: 1280, modeHeight: 720, refreshHz: 50),
    ];
    final items = await prep.plan(ctx);
    final r = items.firstWhere((i) => i.id == 'resolution');
    expect((r.kind, r.current.en, r.target.en, r.ticked), (PrepKind.noAdmin, '1280x720', '1920x1080', true));
    expect(r.actions.single.args, {'device': r'\\.\DISPLAY2', 'w': 1920, 'h': 1080});
    final out = await prep.fix([for (final i in items) i..ticked = i.id == 'resolution']);
    expect(out.done, ['resolution']);
    expect(prep.saved()!.single.args, {'device': r'\\.\DISPLAY2', 'w': 1280, 'h': 720});
    expect(prep.saved()!.single.key, r'resolution:\\.\DISPLAY2');
    // at 1920x1080 already: no item; a film playing: not ticked
    sys.probe.displaysNow = [_projector];
    expect((await prep.plan(ctx)).map((i) => i.id), isNot(contains('resolution')));
  });

  // 0.57.1 (M, 2026-11-23): hard disks never turn off. On 2026-11-22 the USB film drive slept after 22 and 30
  // minutes idle and the next film's sound broke for up to 4 s at its start.
  group('M: hard disks never turn off', () {
    test('a disk timeout on mains or battery is an item, with the reason and its minutes; never (0) is none', () async {
      sys.power_[PrepPower.diskIdle] = const PowerSetting(1200, 600);
      final d = (await prep.plan(ctx)).firstWhere((i) => i.id == 'disk_idle');
      expect(d.kind, PrepKind.noAdmin);
      expect(d.ticked, isTrue);
      expect(d.title.en, 'Hard disks never turn off');
      expect(d.current.en, 'mains 20 min, battery 10 min');
      expect(d.target.en, 'never');
      expect(d.why.en, contains('USB film drive that sleeps after 20 min'));
      expect(d.why.en, contains('up to 4 s'));
      expect(d.why.args['after'], 1200);
      sys.power_[PrepPower.diskIdle] = const PowerSetting(0, 300);
      final b = (await prep.plan(ctx)).firstWhere((i) => i.id == 'disk_idle');
      expect(b.why.en, contains('after 5 min'), reason: 'mains never: the battery value is the reason');
      sys.power_[PrepPower.diskIdle] = const PowerSetting(0, 0);
      expect((await prep.plan(ctx)).map((i) => i.id), isNot(contains('disk_idle')));
      sys.power_.remove(PrepPower.diskIdle);
      expect((await prep.plan(ctx)).map((i) => i.id), isNot(contains('disk_idle')), reason: 'no such setting here');
    });

    test('the fix sets never on mains and battery, reads it back, logs it; Restore puts the old seconds back', () async {
      sys.power_[PrepPower.diskIdle] = const PowerSetting(1200, 600);
      final r = await prep.fix(await prep.plan(ctx));
      expect(r.done, contains('disk_idle'));
      expect(sys.applied.where((a) => a.type == 'disk_timeout').single.args, {'ac': 0, 'dc': 0});
      final l = log.firstWhere((l) => l.$1 == 'laptop_prep' && l.$2['item'] == 'disk_idle').$2;
      expect(l, containsPair('from', 'mains 20 min, battery 10 min'));
      expect(l, containsPair('to', 'never'));
      expect(l, containsPair('read_back', 'mains never, battery never'));
      expect(prep.saved()!.firstWhere((a) => a.key == 'power:diskIdle').args, {'key': 'diskIdle', 'ac': 1200, 'dc': 600});
      expect((await prep.plan(ctx)).map((i) => i.id), isNot(contains('disk_idle')), reason: 'fixed');
      sys.applied.clear();
      final back = await prep.restore();
      expect(back.done, contains('power:diskIdle'));
      expect(sys.power_[PrepPower.diskIdle], isA<PowerSetting>().having((p) => (p.ac, p.dc), 'value', (1200, 600)));
    });

    test('a value that reads back other than never is a failure with what Windows reads, never done', () async {
      sys.power_[PrepPower.diskIdle] = const PowerSetting(1200, 1200);
      sys.diskStuck = true;
      final r = await prep.fix(await prep.plan(ctx));
      expect(r.done, isNot(contains('disk_idle')));
      expect(r.failed['disk_idle'], 'Windows still reads mains 20 min, battery 20 min');
      expect(log.where((l) => l.$1 == 'laptop_prep_failed' && l.$2['item'] == 'disk_idle'), hasLength(1));
      expect(r.done, contains('sleep'), reason: 'the others go on');
    });

    test("Windows: the fix runs powercfg /change disk-timeout-ac 0 and -dc 0 (a fake powercfg), its refusal said", () async {
      final calls = <List<String>>[];
      var exitDc = 0;
      Future<ProcessResult> run(String exe, List<String> args) async {
        calls.add([exe, ...args]);
        return ProcessResult(0, args.contains('disk-timeout-dc') ? exitDc : 0, '', exitDc == 0 ? '' : 'Invalid Parameters');
      }

      final w = WindowsPrepSystem(helperExe: '${tmp.path}/none.exe', tempDir: tmp.path, run: run);
      await w.apply(const PrepAction('disk_timeout', {'ac': 0, 'dc': 0}));
      expect(calls, [
        ['powercfg', '/change', 'disk-timeout-ac', '0'],
        ['powercfg', '/change', 'disk-timeout-dc', '0'],
      ]);
      exitDc = 1;
      await expectLater(w.apply(const PrepAction('disk_timeout', {'ac': 0, 'dc': 0})),
          throwsA(isA<PrepFailed>().having((e) => e.reason, 'reason', 'powercfg /change: exit 1: Invalid Parameters')));
    }, skip: Platform.isWindows ? false : 'WindowsPrepSystem loads user32.dll');
  });
}
