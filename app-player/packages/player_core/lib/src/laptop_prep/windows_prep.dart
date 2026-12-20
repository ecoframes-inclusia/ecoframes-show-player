// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, items 30 and 30b): Prepare this laptop on Windows 10 and 11. Reads through the checks' probe (the
/// system's own functions) and a few registry values; changes, for this user and with no administrator rights: the
/// active plan's settings and the active plan (powercfg, by GUID: its words are never parsed), the screen saver
/// (SystemParametersInfo) and a display's refresh rate (ChangeDisplaySettingsEx, never during a film: the caller
/// decides). The admin items go to the bundled helper inclusia_laptop.exe, started ONCE with the runas verb.
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import '../checks/power_plan.dart';
import '../checks/probes.dart';
import '../checks/windows_probe.dart';
import 'admin_actions.dart';
import 'laptop_prep.dart';

class WindowsPrepSystem implements PrepSystem {
  WindowsPrepSystem({WindowsProbe? probe, required this.helperExe, required this.tempDir, CommandRunner? run})
      : probe = probe ?? WindowsProbe(),
        _run = run ?? Process.run;

  @override
  final WindowsProbe probe;

  /// inclusia_laptop.exe next to the app.
  final String helperExe;

  /// Where the helper's job and result files go.
  final String tempDir;
  final CommandRunner _run;

  @override
  int? get windowsVersion {
    final m = RegExp(r'Build (\d+)').firstMatch(Platform.operatingSystemVersion);
    final b = m == null ? null : int.tryParse(m[1]!);
    return b == null ? 10 : (b >= 22000 ? 11 : 10);
  }

  @override
  Future<PowerSetting?> power(PrepPower key) => probe.powerOf(key.subgroup, key.setting);

  @override
  Future<List<DisplayMode>> modes(String device) async {
    final out = <DisplayMode>[];
    final dm = calloc<Uint8>(220);
    final name = device.toNativeUtf16();
    try {
      for (var i = 0; i < 2000; i++) {
        dm.cast<Uint16>()[34] = 220; // dmSize at byte 68
        if (_enumDisplaySettings(name, i, dm) == 0) break;
        out.add(DisplayMode(_u32(dm, 172), _u32(dm, 176), _u32(dm, 184)));
      }
    } finally {
      calloc
        ..free(dm)
        ..free(name);
    }
    return out;
  }

  static int _u32(Pointer<Uint8> p, int o) => (p + o).cast<Uint32>().value;

  static const _render = r'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Render';
  static const _capture = r'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Capture';

  /// Words of the Inclusia card's and the measuring microphone's names.
  static const cardWords = ['Inclusia', 'Auracast Hub'];
  static const micWords = ['ZOOM', 'UMIK', 'ECM8000', 'measurement'];

  @override
  Future<List<EndpointAudio>> audioSettings() async {
    final out = <EndpointAudio>[];
    for (final (root, kind, words) in [(_render, 'render', cardWords), (_capture, 'capture', micWords)]) {
      for (final k in WindowsProbe.regSubkeys(root)) {
        if (!RegExp(r'^\{[0-9A-Fa-f-]{36}\}$').hasMatch(k)) continue;
        final v = WindowsProbe.regValues('$root\\$k') ?? const {};
        if (v['DeviceState'] != '1') continue;
        final p = WindowsProbe.regValues('$root\\$k\\Properties') ?? const {};
        final name = p['{a45c254e-df1c-4efd-8020-67d146a850e0},14'] ??
            [p['{a45c254e-df1c-4efd-8020-67d146a850e0},2'], p['{b3f8fa53-0004-438e-9003-51a46e139bfc},6']].whereType<String>().join(' ');
        if (!words.any((w) => name.toLowerCase().contains(w.toLowerCase()))) continue;
        final fx = WindowsProbe.regValues('$root\\$k\\FxProperties') ?? const {};
        final fmt = await _format('$root\\$k\\Properties');
        out.add(EndpointAudio(
          endpointId: '$kind:$k',
          name: name,
          enhancementsOff: fx[disableSysFx] == null ? false : fx[disableSysFx] == '1',
          rate: fmt?.$1,
          bits: fmt?.$2,
        ));
      }
    }
    return out;
  }

  Future<(int, int)?> _format(String key) async {
    try {
      final r = await _run('reg', ['query', key, '/v', deviceFormat, '/reg:64']);
      if (r.exitCode != 0) return null;
      final m = RegExp(r'REG_BINARY\s+([0-9A-Fa-f]+)').firstMatch('${r.stdout}');
      if (m == null) return null;
      final h = m[1]!;
      return formatOf([for (var i = 0; i + 1 < h.length; i += 2) int.parse(h.substring(i, i + 2), radix: 16)]);
    } on ProcessException {
      return null;
    }
  }

  @override
  Future<bool?> hibernateEnabled() async {
    final v = WindowsProbe.regValues(r'HKLM\SYSTEM\CurrentControlSet\Control\Power');
    final h = v?['HibernateEnabled'];
    return h == null ? null : h == '1';
  }

  @override
  Future<DateTime?> updatePausedUntil() async {
    final v = WindowsProbe.regValues(r'HKLM\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings');
    final s = v?['PauseUpdatesExpiryTime'];
    return s == null ? null : DateTime.tryParse(s);
  }

  Future<void> _cmd(String exe, List<String> args) async {
    try {
      final r = await _run(exe, args);
      if (r.exitCode != 0) {
        final w = '${r.stderr}'.trim().isNotEmpty ? '${r.stderr}'.trim() : '${r.stdout}'.trim();
        throw PrepFailed('$exe ${args.first}: exit ${r.exitCode}${w.isEmpty ? '' : ': $w'}');
      }
    } on ProcessException catch (e) {
      throw PrepFailed('$exe: ${e.message}');
    }
  }

  @override
  Future<void> apply(PrepAction a) async {
    switch (a.type) {
      case 'power':
        final k = PrepPower.byName(a.args['key']! as String) ?? (throw PrepFailed('unknown power setting ${a.args['key']}'));
        await _cmd('powercfg', ['/setacvalueindex', 'SCHEME_CURRENT', k.subgroup, k.setting, '${a.args['ac']}']);
        await _cmd('powercfg', ['/setdcvalueindex', 'SCHEME_CURRENT', k.subgroup, k.setting, '${a.args['dc']}']);
        await _cmd('powercfg', ['/setactive', 'SCHEME_CURRENT']);
      case 'disk_timeout':
        // 0.57.1 (M): minutes, on the active plan, for this user (no administrator rights); LaptopPrep reads it back
        await _cmd('powercfg', ['/change', 'disk-timeout-ac', '${a.args['ac']}']);
        await _cmd('powercfg', ['/change', 'disk-timeout-dc', '${a.args['dc']}']);
      case 'plan':
        final e = await setActivePowerPlan(a.args['guid']! as String, run: _run);
        if (e != null) throw PrepFailed(e);
      case 'screensaver':
        // SPI_SETSCREENSAVEACTIVE, written to the user's profile and announced (SPIF_UPDATEINIFILE | SPIF_SENDCHANGE)
        if (_systemParametersInfo(0x0011, a.args['active'] == true ? 1 : 0, nullptr, 3) == 0) {
          throw PrepFailed('SystemParametersInfo failed');
        }
      case 'refresh':
        _setRefresh(a.args['device']! as String, (a.args['hz']! as num).toInt());
      case 'resolution':
        _setSize(a.args['device']! as String, (a.args['w']! as num).toInt(), (a.args['h']! as num).toInt());
      default:
        throw PrepFailed('needs administrator rights: ${a.type}');
    }
  }

  /// 0.57.3 (Q3): [device] at [w]x[h] (its rate as it is), kept after a restart; Restore my laptop puts the old size back.
  void _setSize(String device, int w, int h) {
    final dm = calloc<Uint8>(220);
    final name = device.toNativeUtf16();
    try {
      dm.cast<Uint16>()[34] = 220;
      if (_enumDisplaySettings(name, -1, dm) == 0) throw PrepFailed('$device: its mode could not be read');
      (dm + 172).cast<Uint32>().value = w; // dmPelsWidth
      (dm + 176).cast<Uint32>().value = h; // dmPelsHeight
      (dm + 72).cast<Uint32>().value = 0x80000 | 0x100000; // DM_PELSWIDTH | DM_PELSHEIGHT
      final r = _changeDisplaySettingsEx(name, dm, 0, 0x1, nullptr);
      if (r != 0) throw PrepFailed('$device: Windows refused ${w}x$h (code $r)');
    } finally {
      calloc
        ..free(dm)
        ..free(name);
    }
  }

  /// 0.57.3 (Q2): [hz] on [device] for this run only (not saved: Windows' own rate comes back after a restart).
  Future<void> setRefreshNow(String device, int hz) async => _setRefresh(device, hz, keep: false);

  void _setRefresh(String device, int hz, {bool keep = true}) {
    final dm = calloc<Uint8>(220);
    final name = device.toNativeUtf16();
    try {
      dm.cast<Uint16>()[34] = 220;
      if (_enumDisplaySettings(name, -1, dm) == 0) throw PrepFailed('$device: its mode could not be read');
      (dm + 184).cast<Uint32>().value = hz;
      (dm + 72).cast<Uint32>().value = 0x400000; // DM_DISPLAYFREQUENCY
      // CDS_UPDATEREGISTRY: kept after a restart (0: this run only, 0.57.3 Q2); DISP_CHANGE_SUCCESSFUL = 0
      final r = _changeDisplaySettingsEx(name, dm, 0, keep ? 0x1 : 0, nullptr);
      if (r != 0) throw PrepFailed('$device: Windows refused $hz Hz (code $r)');
    } finally {
      calloc
        ..free(dm)
        ..free(name);
    }
  }

  @override
  Map<int, String> elevatedValues = const {};

  @override
  Future<Map<int, String>> applyElevated(List<PrepAction> actions) async {
    elevatedValues = const {};
    if (!File(helperExe).existsSync()) throw PrepFailed('the helper is missing: $helperExe');
    Directory(tempDir).createSync(recursive: true);
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final job = '$tempDir${Platform.pathSeparator}laptop-job-$stamp.json';
    final res = '$tempDir${Platform.pathSeparator}laptop-result-$stamp.json';
    File(job).writeAsStringSync(jsonEncode({'actions': [for (final a in actions) a.toJson()]}));
    String q(String s) => "'${s.replaceAll("'", "''")}'";
    try {
      // One UAC question: Start-Process -Verb RunAs; saying no makes Start-Process fail.
      final r = await _run('powershell', [
        '-NoProfile', '-NonInteractive', '-Command', //
        'Start-Process -FilePath ${q(helperExe)} -ArgumentList ${q('"$job"')},${q('"$res"')} -Verb RunAs -Wait -WindowStyle Hidden',
      ]);
      if (!File(res).existsSync()) {
        throw PrepFailed(r.exitCode != 0 ? 'the administrator question was answered no (or Windows refused it)' : 'the helper wrote no result');
      }
      final j = jsonDecode(File(res).readAsStringSync()) as Map<String, Object?>;
      if (j['fatal'] != null) throw PrepFailed('${j['fatal']}');
      // 0.51.0 (P17): the values Windows reads back (the helper's `values`)
      elevatedValues = {for (final e in ((j['values'] as Map?) ?? const {}).entries) int.parse('${e.key}'): '${e.value}'};
      return {for (final e in ((j['errors'] as Map?) ?? const {}).entries) int.parse('${e.key}'): '${e.value}'};
    } on ProcessException catch (e) {
      throw PrepFailed('powershell: ${e.message}');
    } finally {
      for (final f in [job, res]) {
        try {
          File(f).deleteSync();
        } on FileSystemException {
          // gone already
        }
      }
    }
  }

  @override
  Future<void> openSettings(String uri) async {
    if (!RegExp(r'^ms-settings:[a-z-]+$').hasMatch(uri)) throw PrepFailed('not a Settings page: $uri');
    await Process.start('explorer.exe', [uri], mode: ProcessStartMode.detached);
  }
}

final _user32 = Platform.isWindows ? DynamicLibrary.open('user32.dll') : null;

final int Function(Pointer<Utf16>, int, Pointer<Uint8>) _enumDisplaySettings = _user32!.lookupFunction<
    Int32 Function(Pointer<Utf16>, Int32, Pointer<Uint8>), int Function(Pointer<Utf16>, int, Pointer<Uint8>)>('EnumDisplaySettingsW');

final int Function(Pointer<Utf16>, Pointer<Uint8>, int, int, Pointer<Void>) _changeDisplaySettingsEx = _user32!.lookupFunction<
    Int32 Function(Pointer<Utf16>, Pointer<Uint8>, IntPtr, Uint32, Pointer<Void>),
    int Function(Pointer<Utf16>, Pointer<Uint8>, int, int, Pointer<Void>)>('ChangeDisplaySettingsExW');

final int Function(int, int, Pointer<Void>, int) _systemParametersInfo = _user32!.lookupFunction<
    Int32 Function(Uint32, Uint32, Pointer<Void>, Uint32), int Function(int, int, Pointer<Void>, int)>('SystemParametersInfoW');
