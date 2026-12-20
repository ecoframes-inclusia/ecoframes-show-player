// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, item 30b): the administrator's part of Prepare this laptop, run by the bundled helper
/// (bin/inclusia_laptop.dart -> inclusia_laptop.exe) ONCE with the runas verb, then it exits: hibernation, Windows
/// Update's pause, the audio endpoints' enhancements and 48 kHz 24-bit format. Never security settings. Through a
/// [CommandRunner] (powercfg, reg, PowerShell's Restart-Service), so the tests use a fake and never change the build PC.
///
/// 0.51.0 (P17): the audio endpoints' values are set by a PowerShell script ([setValueScript]), no longer by
/// `reg add`. On MMDevices\Audio\...\{endpoint}\FxProperties and \Properties (owner SYSTEM) the Administrators have
/// only SetValue + ReadKey, and reg.exe opens the key asking for more, so our "Fix all as administrator" of
/// 2026-10-30 (0.49.0) got "Access is denied." even elevated. The script opens the EXISTING key with SetValue only,
/// sets the value, then reads it back (ReadKey); the helper reports the value Windows reads, never a success unread.
library;

import 'dart:convert';
import 'dart:io';

import '../checks/power_plan.dart' show CommandRunner;
import 'laptop_prep.dart';

const _mmRender = r'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Render';
const _mmCapture = r'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Capture';
const _wuKey = r'HKLM\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings';

/// PKEY_AudioEndpoint_Disable_SysFx (1 = enhancements off), in the endpoint's FxProperties.
const disableSysFx = '{1da5d803-d492-4edd-8c23-e0c0ffee7f0e},5';

/// PKEY_AudioEngine_DeviceFormat (WAVEFORMATEX / EXTENSIBLE), in the endpoint's Properties.
const deviceFormat = '{f19f064d-082c-4e27-bc73-6882a1bb8e4c},0';

/// The endpoint's key: `render:{guid}` or `capture:{guid}` -> its MMDevices path.
String endpointKey(String endpoint) {
  final i = endpoint.indexOf(':');
  final kind = i < 0 ? 'render' : endpoint.substring(0, i);
  final id = i < 0 ? endpoint : endpoint.substring(i + 1);
  return '${kind == 'capture' ? _mmCapture : _mmRender}\\$id';
}

/// A WAVEFORMATEX(TENSIBLE) [bytes] set to [rate] Hz [bits]-bit, channels and mask kept.
List<int> withFormat(List<int> bytes, int rate, int bits) {
  final b = List<int>.of(bytes);
  void u16(int o, int v) {
    b[o] = v & 0xFF;
    b[o + 1] = (v >> 8) & 0xFF;
  }

  void u32(int o, int v) {
    for (var k = 0; k < 4; k++) {
      b[o + k] = (v >> (8 * k)) & 0xFF;
    }
  }

  // A registry value may carry an 8-byte prefix before the WAVEFORMATEX (seen as 41 00 00 00 ...): find wFormatTag.
  final base = b.length >= 8 + 18 && (b[8] == 0xFE && b[9] == 0xFF || b[8] == 0x01 && b[9] == 0x00) ? 8 : 0;
  final ch = b[base + 2] | b[base + 3] << 8;
  final align = ch * ((bits + 7) ~/ 8);
  u32(base + 4, rate);
  u32(base + 8, rate * align);
  u16(base + 12, align);
  u16(base + 14, bits);
  if (b.length >= base + 40 && b[base] == 0xFE && b[base + 1] == 0xFF) u16(base + 18, bits); // wValidBitsPerSample
  return b;
}

/// The (rate, bits) of a WAVEFORMATEX value, null when it cannot be read.
(int, int)? formatOf(List<int> b) {
  if (b.length < 18) return null;
  final base = b.length >= 8 + 18 && (b[8] == 0xFE && b[9] == 0xFF || b[8] == 0x01 && b[9] == 0x00) ? 8 : 0;
  final rate = b[base + 4] | b[base + 5] << 8 | b[base + 6] << 16 | b[base + 7] << 24;
  final bits = (b.length >= base + 40 && b[base] == 0xFE && b[base + 1] == 0xFF) ? (b[base + 18] | b[base + 19] << 8) : (b[base + 14] | b[base + 15] << 8);
  return (rate, bits);
}

String _hex(List<int> b) => [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join().toUpperCase();

List<int>? _binaryOf(String regQueryOut, String name) {
  for (final line in const LineSplitter().convert(regQueryOut)) {
    final t = line.trim();
    if (!t.startsWith(name)) continue;
    final m = RegExp(r'REG_BINARY\s+([0-9A-Fa-f]+)').firstMatch(t);
    if (m == null) return null;
    final h = m[1]!;
    return [for (var i = 0; i + 1 < h.length; i += 2) int.parse(h.substring(i, i + 2), radix: 16)];
  }
  return null;
}

String _iso(DateTime d) => '${d.toUtc().toIso8601String().split('.').first}Z';

/// 0.51.0 (P17): the Windows PowerShell 5.1 arguments that run [script]: -EncodedCommand (UTF-16LE, base64), so the
/// "{GUID},N" value names and the [byte[]] literal need no quoting through the command line. [scriptOfArgs] gives
/// the plain text back (the tests, a log).
List<String> powerShellArgs(String script) {
  final b = <int>[];
  for (final c in script.codeUnits) {
    b
      ..add(c & 0xFF)
      ..add(c >> 8);
  }
  return ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-EncodedCommand', base64.encode(b)];
}

/// The script of [powerShellArgs]' arguments, null when they carry none.
String? scriptOfArgs(List<String> args) {
  final i = args.indexOf('-EncodedCommand');
  if (i < 0 || i + 1 >= args.length) return null;
  final b = base64.decode(args[i + 1]);
  return String.fromCharCodes([for (var k = 0; k + 1 < b.length; k += 2) b[k] | b[k + 1] << 8]);
}

String _psq(String s) => "'${s.replaceAll("'", "''")}'";

/// `HKLM\SOFTWARE\...` -> `SOFTWARE\...` (the .NET key is opened under LocalMachine).
String _hklmSub(String key) => key.toUpperCase().startsWith(r'HKLM\') ? key.substring(5) : key;

// Plain text on stderr ([Console]::Error) and an exit code: PowerShell's own error records would come out as CLIXML
// under -EncodedCommand. Progress records off for the same reason.
const _psHead = r'''$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
''';
const _psOpenBase = r'''  $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
''';
// The read-back: ReadKey only (OpenSubKey with writable $false); prints `now: <decimal>` or `now: <hex bytes>`.
const _psReadBack = r'''  $r = $base.OpenSubKey($path, $false)
  if ($r -eq $null) { [Console]::Error.WriteLine('the key is missing: HKLM\' + $path); exit 3 }
  $v = $r.GetValue($name)
  $r.Close()
  if ($v -eq $null) { 'now: (none)' } elseif ($v -is [byte[]]) { 'now: ' + (($v | ForEach-Object { $_.ToString('X2') }) -join '') } else { 'now: ' + $v }
''';
const _psCatch = r'''} catch {
  $e = $_.Exception
  while ($e.InnerException) { $e = $e.InnerException }
  [Console]::Error.WriteLine($e.Message)
  exit 1
}
''';

/// 0.51.0 (P17): the script that sets [name] in the EXISTING HKLM [key] to [dword] (REG_DWORD) or [binary]
/// (REG_BINARY), opening the key with SetValue rights only, then reads it back and prints `now: <value>` (a DWORD in
/// decimal, a binary value as upper-case hex). ReadWriteSubTree is only .NET's own flag: with Default, .NET Framework
/// marks the opened key read-only and its SetValue throws "Cannot write to the registry key." before asking Windows;
/// RegOpenKeyEx is asked for exactly the rights given (KEY_SET_VALUE). A missing key is an error (exit 3), never
/// created. ASCII only.
String setValueScript(String key, String name, {int? dword, List<int>? binary}) {
  assert((dword == null) != (binary == null), 'a DWORD or a binary value');
  final bytes = [for (final x in binary ?? const <int>[]) '0x${x.toRadixString(16).padLeft(2, '0').toUpperCase()}'];
  final value = dword != null
      ? '[int]$dword, [Microsoft.Win32.RegistryValueKind]::DWord'
      : '[byte[]]${bytes.isEmpty ? '@()' : '(${bytes.join(',')})'}, [Microsoft.Win32.RegistryValueKind]::Binary';
  return '$_psHead'
      '\$path = ${_psq(_hklmSub(key))}\n'
      '\$name = ${_psq(name)}\n'
      'try {\n'
      '$_psOpenBase'
      '  \$w = \$base.OpenSubKey(\$path, [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadWriteSubTree, '
      '[System.Security.AccessControl.RegistryRights]::SetValue)\n'
      "  if (\$w -eq \$null) { [Console]::Error.WriteLine('the key is missing: HKLM\\' + \$path); exit 3 }\n"
      '  \$w.SetValue(\$name, $value)\n'
      '  \$w.Close()\n'
      '$_psReadBack'
      '$_psCatch';
}

/// 0.51.0 (P17): the read-back part of [setValueScript] alone (after the audio service's restart).
String readValueScript(String key, String name) => '$_psHead'
    '\$path = ${_psq(_hklmSub(key))}\n'
    '\$name = ${_psq(name)}\n'
    'try {\n'
    '$_psOpenBase'
    '$_psReadBack'
    '$_psCatch';

/// The error text of PowerShell's stderr: plain, or the Error strings of a CLIXML block.
String _psErr(String s) {
  if (!s.contains('#< CLIXML')) return s.trim();
  return [for (final m in RegExp(r'<S S="Error">(.*?)</S>', dotAll: true).allMatches(s)) m[1]!]
      .join()
      .replaceAll('_x000D__x000A_', ' ')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&amp;', '&')
      .trim();
}

/// Runs a [setValueScript] / [readValueScript]: the value Windows reads now, or why not.
Future<({String? now, String? err})> _runScript(CommandRunner run, String script) async {
  try {
    final r = await run('powershell', powerShellArgs(script));
    final out = '${r.stdout}';
    final m = RegExp(r'^now: (.*)$', multiLine: true).firstMatch(out);
    if (r.exitCode == 0 && m != null) return (now: m[1]!.trim(), err: null);
    final e = _psErr('${r.stderr}');
    final w = e.isNotEmpty ? e : out.trim();
    return (now: null, err: 'powershell: exit ${r.exitCode}${w.isEmpty ? '' : ': $w'}');
  } on ProcessException catch (e) {
    return (now: null, err: 'powershell: ${e.message}');
  }
}

String _showFx(String v) => switch (v) { '1' => 'enhancements off (1)', '0' => 'enhancements on (0)', _ => v };

String _showFormat(String v) {
  final hex = RegExp(r'^([0-9A-F]{2})+$').hasMatch(v);
  final f = hex ? formatOf([for (var i = 0; i + 1 < v.length; i += 2) int.parse(v.substring(i, i + 2), radix: 16)]) : null;
  return f == null ? v : '${f.$1} Hz ${f.$2}-bit';
}

/// Runs the admin [actions] in order; returns index -> why it failed (empty = all done). [now] for the pause dates.
/// 0.51.0 (P17): [values] gets index -> the value Windows reads back for each audio action that worked (after the
/// audio service's restart when it restarted), e.g. "48000 Hz 24-bit".
Future<Map<int, String>> runAdminActions(List<PrepAction> actions, CommandRunner run,
    {DateTime Function()? now, Map<int, String>? values}) async {
  final errs = <int, String>{};
  var audio = false;
  // the audio values set and read back: index, key, value name, the value wanted, how to say it
  final written = <(int, String, String, String, String Function(String))>[];
  Future<String?> setChecked(int i, String key, String name, String script, String want, String Function(String) show) async {
    final r = await _runScript(run, script);
    if (r.err != null) return r.err;
    if (r.now != want) return 'Windows reads back ${show(r.now!)}, not ${show(want)} (HKLM\\${_hklmSub(key)})';
    values?[i] = show(r.now!);
    written.add((i, key, name, want, show));
    return null;
  }

  Future<String?> cmd(String exe, List<String> args) async {
    try {
      final r = await run(exe, args);
      if (r.exitCode == 0) return null;
      final w = '${r.stderr}'.trim().isNotEmpty ? '${r.stderr}'.trim() : '${r.stdout}'.trim();
      return '$exe ${args.first}: exit ${r.exitCode}${w.isEmpty ? '' : ': $w'}';
    } on ProcessException catch (e) {
      return '$exe: ${e.message}';
    }
  }

  for (var i = 0; i < actions.length; i++) {
    final a = actions[i];
    String? err;
    switch (a.type) {
      case 'hibernate':
        err = await cmd('powercfg', ['/hibernate', a.args['on'] == true ? 'on' : 'off']);
      case 'update_pause':
        final days = (a.args['days'] as num?)?.toInt();
        final until = a.args['until'] as String?;
        const names = ['PauseUpdatesExpiryTime', 'PauseFeatureUpdatesEndTime', 'PauseQualityUpdatesEndTime'];
        const starts = ['PauseUpdatesStartTime', 'PauseFeatureUpdatesStartTime', 'PauseQualityUpdatesStartTime'];
        if (days != null || until != null) {
          final t0 = (now ?? DateTime.now)();
          final end = until != null ? DateTime.parse(until) : t0.add(Duration(days: days!));
          for (final n in starts) {
            err ??= await cmd('reg', ['add', _wuKey, '/v', n, '/t', 'REG_SZ', '/d', _iso(t0), '/f', '/reg:64']);
          }
          for (final n in names) {
            err ??= await cmd('reg', ['add', _wuKey, '/v', n, '/t', 'REG_SZ', '/d', _iso(end), '/f', '/reg:64']);
          }
        } else {
          for (final n in [...starts, ...names]) {
            await cmd('reg', ['delete', _wuKey, '/v', n, '/f', '/reg:64']); // absent already: fine
          }
        }
      case 'audio_fx':
        audio = true;
        final key = '${endpointKey(a.args['endpoint']! as String)}\\FxProperties';
        final v = a.args['off'] == false ? 0 : 1;
        err = await setChecked(i, key, disableSysFx, setValueScript(key, disableSysFx, dword: v), '$v', _showFx);
      case 'audio_format':
        audio = true;
        final key = '${endpointKey(a.args['endpoint']! as String)}\\Properties';
        try {
          final q = await run('reg', ['query', key, '/v', deviceFormat, '/reg:64']);
          final bytes = q.exitCode == 0 ? _binaryOf('${q.stdout}', deviceFormat) : null;
          if (bytes == null) {
            err = 'the endpoint has no default format to change';
          } else {
            final nb = withFormat(bytes, (a.args['rate']! as num).toInt(), (a.args['bits']! as num).toInt());
            err = await setChecked(i, key, deviceFormat, setValueScript(key, deviceFormat, binary: nb), _hex(nb), _showFormat);
          }
        } on ProcessException catch (e) {
          err = 'reg: ${e.message}';
        }
      default:
        err = 'not an administrator action: ${a.type}';
    }
    if (err != null) errs[i] = err;
  }
  if (audio) {
    // Windows reads the endpoints' settings when its audio service starts.
    final e = await cmd('powershell', ['-NoProfile', '-NonInteractive', '-Command', 'Restart-Service -Force -Name Audiosrv']);
    if (e != null) {
      for (var i = 0; i < actions.length; i++) {
        if (actions[i].type.startsWith('audio_') && !errs.containsKey(i)) errs[i] = 'set, but the audio service did not restart ($e): restart the laptop';
      }
    } else {
      // 0.51.0 (P17): read again after the restart: the value the audio service kept is the real result.
      for (final (i, key, name, want, show) in written) {
        final r = await _runScript(run, readValueScript(key, name));
        if (r.err != null) {
          errs[i] = 'set, but it could not be read after the audio service restarted: ${r.err}';
          values?.remove(i);
        } else if (r.now != want) {
          errs[i] = 'set, but after the audio service restarted Windows reads back ${show(r.now!)}, not ${show(want)}';
          values?.remove(i);
        } else {
          values?[i] = show(r.now!);
        }
      }
    }
  }
  return errs;
}

/// The helper's job file: the actions; its result file: {errors: {index: why}}. 0.51.0 (P17): plus
/// {values: {index: the value read back}} for the audio actions that worked (an addition: older readers ignore it).
Future<int> runAdminJob(String jobPath, String resultPath, CommandRunner run) async {
  Map<int, String> errs;
  final values = <int, String>{};
  try {
    final j = jsonDecode(File(jobPath).readAsStringSync()) as Map<String, Object?>;
    final acts = [for (final a in (j['actions']! as List).cast<Map<String, Object?>>()) PrepAction.fromJson(a)];
    errs = await runAdminActions(acts, run, values: values);
  } on Object catch (e) {
    File(resultPath).writeAsStringSync(jsonEncode({'fatal': '$e'}));
    return 2;
  }
  File(resultPath).writeAsStringSync(jsonEncode({
    'errors': {for (final e in errs.entries) '${e.key}': e.value},
    'values': {for (final e in values.entries) '${e.key}': e.value},
  }));
  return errs.isEmpty ? 0 : 1;
}
