// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The venues' secrets in the laptop's protected settings (ADR-0027 point 1; 0.32.0, P11x): the PJLink
/// password of each hall, kept by venue id in `<state folder>/venues/secrets.dat`, never in a venue
/// file or a show file, never logged. On Windows the file is sealed with DPAPI for the Windows user
/// (CryptProtectData: only this user on this laptop can open it; a copy on another laptop opens to
/// nothing, and the operator types the password again there). Elsewhere (macOS and Linux later) the
/// file is plain and only the folder's permissions protect it ([PlainCipher]).
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import '../util/atomic_file.dart';

/// Seals and opens the secrets file's bytes.
abstract class SecretCipher {
  /// Its name in the file's first line (`dpapi`, `plain`).
  String get kind;
  List<int> seal(List<int> plain);
  List<int> open(List<int> sealed);
}

/// No protection (tests; systems without DPAPI).
class PlainCipher implements SecretCipher {
  const PlainCipher();

  @override
  String get kind => 'plain';
  @override
  List<int> seal(List<int> plain) => plain;
  @override
  List<int> open(List<int> sealed) => sealed;
}

/// The cipher for this system: DPAPI on Windows, else none.
SecretCipher defaultSecretCipher() => Platform.isWindows ? DpapiCipher() : const PlainCipher();

/// The secrets of every venue: venue id -> key (`pjlink_password`) -> value.
class VenueSecrets {
  VenueSecrets(this.path, {SecretCipher? cipher}) : cipher = cipher ?? defaultSecretCipher();

  /// An empty store that keeps nothing on the disk (--smoke, tests).
  VenueSecrets.memory()
      : path = null,
        cipher = const PlainCipher();

  final String? path;
  final SecretCipher cipher;

  /// The secrets known (what [path] held).
  static const keys = ['pjlink_password'];

  Map<String, Map<String, String>>? _all;

  /// Why the file could not be opened (another Windows user's, damaged); null = fine. The secrets
  /// are then empty: the operator types them again.
  String? problem;

  static const _header = 'ECOFRAMES-VENUE-SECRETS 1';

  Map<String, Map<String, String>> get _data => _all ??= _read();

  Map<String, Map<String, String>> _read() {
    final p = path;
    if (p == null || !File(p).existsSync()) return {};
    try {
      final text = File(p).readAsStringSync();
      final nl = text.indexOf('\n');
      final head = nl < 0 ? text : text.substring(0, nl);
      if (!head.startsWith(_header)) throw const FormatException('not a secrets file');
      final kind = head.substring(_header.length).trim();
      if (kind != cipher.kind) throw FormatException('sealed with $kind, this laptop opens ${cipher.kind}');
      final bytes = cipher.open(base64.decode(text.substring(nl + 1).trim()));
      final j = jsonDecode(utf8.decode(bytes));
      if (j is! Map) throw const FormatException('not an object');
      return {
        for (final e in j.entries)
          if (e.value is Map) '${e.key}': {for (final x in (e.value as Map).entries) if (x.value is String) '${x.key}': x.value as String},
      };
    } catch (e) {
      problem = '$e';
      return {};
    }
  }

  void _write() {
    final p = path;
    if (p == null) return;
    final sealed = cipher.seal(utf8.encode(jsonEncode(_data)));
    Directory(File(p).parent.path).createSync(recursive: true);
    writeFileAtomicSync(p, '$_header ${cipher.kind}\n${base64.encode(sealed)}\n');
  }

  String? get(String venue, String key) => _data[venue]?[key];
  bool has(String venue, String key) => get(venue, key) != null;

  /// [key] of [venue] set ([value] null or empty: removed); written at once.
  void set(String venue, String key, String? value) {
    final m = _data.putIfAbsent(venue, () => {});
    if (value == null || value.isEmpty) {
      m.remove(key);
    } else {
      m[key] = value;
    }
    if (m.isEmpty) _data.remove(venue);
    _write();
  }

  void removeVenue(String venue) {
    if (_data.remove(venue) != null) _write();
  }

  void copyVenue(String from, String to) {
    final m = _data[from];
    if (m == null) return;
    _data[to] = Map.of(m);
    _write();
  }
}

// ---- DPAPI (crypt32.dll) -----------------------------------------------------------------------

/// DATA_BLOB.
final class _Blob extends Struct {
  @Uint32()
  external int cbData;
  external Pointer<Uint8> pbData;
}

typedef _ProtectC = Int32 Function(Pointer<_Blob>, Pointer<Utf16>, Pointer<_Blob>, Pointer<Void>, Pointer<Void>, Uint32, Pointer<_Blob>);
typedef _ProtectD = int Function(Pointer<_Blob>, Pointer<Utf16>, Pointer<_Blob>, Pointer<Void>, Pointer<Void>, int, Pointer<_Blob>);
typedef _UnprotectC = Int32 Function(
    Pointer<_Blob>, Pointer<Pointer<Utf16>>, Pointer<_Blob>, Pointer<Void>, Pointer<Void>, Uint32, Pointer<_Blob>);
typedef _UnprotectD = int Function(Pointer<_Blob>, Pointer<Pointer<Utf16>>, Pointer<_Blob>, Pointer<Void>, Pointer<Void>, int, Pointer<_Blob>);

/// Windows DPAPI for the current user (CRYPTPROTECT_UI_FORBIDDEN), with the app's own entropy.
class DpapiCipher implements SecretCipher {
  DpapiCipher();

  static const _uiForbidden = 0x1;
  static final _entropy = utf8.encode('EcoFrames Show Player venue secrets');

  late final DynamicLibrary _crypt = DynamicLibrary.open('crypt32.dll');
  late final DynamicLibrary _k32 = DynamicLibrary.open('kernel32.dll');
  late final _ProtectD _protect = _crypt.lookupFunction<_ProtectC, _ProtectD>('CryptProtectData');
  late final _UnprotectD _unprotect = _crypt.lookupFunction<_UnprotectC, _UnprotectD>('CryptUnprotectData');
  late final Pointer<Void> Function(Pointer<Void>) _localFree =
      _k32.lookupFunction<Pointer<Void> Function(Pointer<Void>), Pointer<Void> Function(Pointer<Void>)>('LocalFree');

  @override
  String get kind => 'dpapi';

  @override
  List<int> seal(List<int> plain) => _run(plain, protect: true);

  @override
  List<int> open(List<int> sealed) => _run(sealed, protect: false);

  List<int> _run(List<int> input, {required bool protect}) {
    final arena = Arena();
    try {
      final inBlob = _blob(arena, input);
      final ent = _blob(arena, _entropy);
      final out = arena<_Blob>();
      final ok = protect
          ? _protect(inBlob, 'EcoFrames venues'.toNativeUtf16(allocator: arena), ent, nullptr, nullptr, _uiForbidden, out)
          : _unprotect(inBlob, nullptr, ent, nullptr, nullptr, _uiForbidden, out);
      if (ok == 0) throw StateError(protect ? 'CryptProtectData failed' : 'CryptUnprotectData failed (another Windows user\'s file?)');
      try {
        return List<int>.of(out.ref.pbData.asTypedList(out.ref.cbData));
      } finally {
        _localFree(out.ref.pbData.cast());
      }
    } finally {
      arena.releaseAll();
    }
  }

  static Pointer<_Blob> _blob(Arena arena, List<int> bytes) {
    final data = arena<Uint8>(bytes.isEmpty ? 1 : bytes.length);
    data.asTypedList(bytes.length).setAll(0, bytes);
    final b = arena<_Blob>();
    b.ref
      ..cbData = bytes.length
      ..pbData = data;
    return b;
  }
}
