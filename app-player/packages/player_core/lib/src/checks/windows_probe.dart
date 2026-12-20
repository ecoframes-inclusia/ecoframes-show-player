// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The laptop's settings on Windows, read through the system's own functions (dart:ffi), never
/// by parsing `powercfg` or `reg` output, whose words Windows translates (the design notes of the player
/// "Pre-show checks"). Read only: no function here changes anything.
///
/// - power: PowerGetActiveScheme, PowerReadACValueIndex / PowerReadDCValueIndex,
///   PowerReadFriendlyName (powrprof);
/// - registry: RegOpenKeyExW, RegEnumValueW, RegEnumKeyExW (advapi32), the 64-bit view;
/// - notifications: SHQueryUserNotificationState (shell32);
/// - displays: EnumDisplayMonitors, GetMonitorInfoW, EnumDisplaySettingsW (user32);
/// - 0.43.0: Windows' default sound output: IMMDeviceEnumerator::GetDefaultAudioEndpoint (ole32, COM).
library;

import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import '../projector/screen_identity.dart';
import '../sound/sound_card.dart' show WaveFormat;
import 'power_plan.dart';
import 'probes.dart';

class WindowsProbe implements SystemProbe {
  WindowsProbe();

  @override
  String get os => 'windows';

  @override
  Duration get localOffset => DateTime.now().timeZoneOffset;

  // ---- power ----------------------------------------------------------------------------------

  @override
  Future<PowerSetting?> power(PowerKey key) async => powerOf(key.subgroup, key.setting);

  /// 0.49.0 (P15, Prepare this laptop): any setting of the active plan by its GUIDs; null = not on this laptop.
  Future<PowerSetting?> powerOf(String subgroup, String settingGuid) async {
    final scheme = calloc<Pointer<_Guid>>();
    final sub = _guid(subgroup), setting = _guid(settingGuid);
    final ac = calloc<Uint32>(), dc = calloc<Uint32>();
    try {
      if (_powerGetActiveScheme(nullptr, scheme) != 0) return null;
      final s = scheme.value;
      try {
        final a = _powerReadAC(nullptr, s, sub, setting, ac);
        final d = _powerReadDC(nullptr, s, sub, setting, dc);
        if (a != 0 || d != 0) return null; // ERROR_FILE_NOT_FOUND: no such setting here (no lid)
        return PowerSetting(ac.value, dc.value);
      } finally {
        _localFree(s.address);
      }
    } finally {
      calloc
        ..free(scheme)
        ..free(sub)
        ..free(setting)
        ..free(ac)
        ..free(dc);
    }
  }

  @override
  Future<PowerPlans?> powerPlans() async {
    final scheme = calloc<Pointer<_Guid>>();
    try {
      if (_powerGetActiveScheme(nullptr, scheme) != 0) return null;
      final s = scheme.value;
      try {
        return PowerPlans(
          active: _guidText(s),
          activeName: _friendlyName(s),
          highPerformance: _schemeExists(PowerPlanIds.highPerformance),
          ultimate: _schemeExists(PowerPlanIds.ultimate),
        );
      } finally {
        _localFree(s.address);
      }
    } finally {
      calloc.free(scheme);
    }
  }

  /// The plan [id] exists here (its name can be read: ERROR_FILE_NOT_FOUND when not).
  static bool _schemeExists(String id) {
    final g = _guid(id);
    final size = calloc<Uint32>();
    try {
      return _powerReadFriendlyName(nullptr, g, nullptr, nullptr, nullptr, size) == 0;
    } finally {
      calloc
        ..free(g)
        ..free(size);
    }
  }

  static String? _friendlyName(Pointer<_Guid> g) {
    final size = calloc<Uint32>();
    try {
      if (_powerReadFriendlyName(nullptr, g, nullptr, nullptr, nullptr, size) != 0 || size.value < 2) return null;
      final buf = calloc<Uint8>(size.value + 2);
      try {
        if (_powerReadFriendlyName(nullptr, g, nullptr, nullptr, buf, size) != 0) return null;
        final name = buf.cast<Utf16>().toDartString().trim();
        return name.isEmpty ? null : name;
      } finally {
        calloc.free(buf);
      }
    } finally {
      calloc.free(size);
    }
  }

  @override
  Future<bool?> hasLid() async {
    final caps = calloc<Uint8>(76); // SYSTEM_POWER_CAPABILITIES
    try {
      // SystemPowerCapabilities = 4; LidPresent is the third BOOLEAN.
      return _callNtPowerInformation(4, nullptr, 0, caps, 76) == 0 ? caps[2] != 0 : null;
    } finally {
      calloc.free(caps);
    }
  }

  // ---- registry -------------------------------------------------------------------------------

  @override
  Future<Map<String, String>?> registry(String key) async => _regValues(key);

  /// 0.49.0 (P15): a key's values (REG_SZ, REG_DWORD, REG_QWORD) and its subkeys, for Prepare this laptop.
  static Map<String, String>? regValues(String key) => _regValues(key);
  static List<String> regSubkeys(String key) => _regSubkeys(key);

  static Map<String, String>? _regValues(String key) {
    final h = _regOpen(key);
    if (h == null) return null;
    final out = <String, String>{};
    final name = calloc<Uint16>(16384), data = calloc<Uint8>(65536);
    final nameLen = calloc<Uint32>(), dataLen = calloc<Uint32>(), type = calloc<Uint32>();
    try {
      for (var i = 0;; i++) {
        nameLen.value = 16384;
        dataLen.value = 65536;
        final r = _regEnumValue(h, i, name, nameLen, nullptr, type, data, dataLen);
        if (r == 259) break; // ERROR_NO_MORE_ITEMS
        if (r != 0) continue; // e.g. a value larger than the buffer: not one the checks need
        final n = String.fromCharCodes(name.asTypedList(nameLen.value));
        switch (type.value) {
          case 1 || 2: // REG_SZ, REG_EXPAND_SZ
            final units = data.cast<Uint16>().asTypedList(dataLen.value ~/ 2);
            final end = units.indexOf(0);
            out[n] = String.fromCharCodes(end < 0 ? units : units.sublist(0, end));
          case 4: // REG_DWORD
            if (dataLen.value >= 4) out[n] = '${data.cast<Uint32>().value}';
          case 11: // REG_QWORD
            if (dataLen.value >= 8) out[n] = '${data.cast<Uint64>().value}';
        }
      }
    } finally {
      _regClose(h);
      calloc
        ..free(name)
        ..free(data)
        ..free(nameLen)
        ..free(dataLen)
        ..free(type);
    }
    return out;
  }

  static List<String> _regSubkeys(String key) {
    final h = _regOpen(key);
    if (h == null) return const [];
    final out = <String>[];
    final name = calloc<Uint16>(256), len = calloc<Uint32>();
    try {
      for (var i = 0;; i++) {
        len.value = 256;
        final r = _regEnumKey(h, i, name, len, nullptr, nullptr, nullptr, nullptr);
        if (r != 0) break;
        out.add(String.fromCharCodes(name.asTypedList(len.value)));
      }
    } finally {
      _regClose(h);
      calloc
        ..free(name)
        ..free(len);
    }
    return out;
  }

  static int? _regOpen(String key) {
    final int root;
    final String sub;
    if (key.startsWith(r'HKLM\')) {
      root = 0x80000002;
      sub = key.substring(5);
    } else if (key.startsWith(r'HKCU\')) {
      root = 0x80000001;
      sub = key.substring(5);
    } else {
      throw ArgumentError('a key under HKLM\\ or HKCU\\: $key');
    }
    final s = sub.toNativeUtf16();
    final h = calloc<IntPtr>();
    try {
      // KEY_READ | KEY_WOW64_64KEY
      final r = _regOpenKeyEx(root, s, 0, 0x20019 | 0x0100, h);
      return r == 0 ? h.value : null;
    } finally {
      calloc
        ..free(s)
        ..free(h);
    }
  }

  // ---- notifications --------------------------------------------------------------------------

  @override
  Future<NotificationState?> notificationState() async {
    final p = calloc<Int32>();
    try {
      return _shQueryUserNotificationState(p) == 0 ? NotificationState.of(p.value) : null;
    } finally {
      calloc.free(p);
    }
  }

  // ---- displays -------------------------------------------------------------------------------

  static final _monitors = <int>[];

  static int _onMonitor(int hMonitor, int hdc, Pointer<Void> rect, int data) {
    _monitors.add(hMonitor);
    return 1;
  }

  @override
  Future<List<DisplayInfo>> displays() async {
    _monitors.clear();
    final cb = Pointer.fromFunction<Int32 Function(IntPtr, IntPtr, Pointer<Void>, IntPtr)>(_onMonitor, 0);
    _enumDisplayMonitors(0, nullptr, cb, 0);
    final handles = List.of(_monitors);
    final out = <DisplayInfo>[];
    final hdr = _advancedColor();
    final ids = _identities();
    final mi = calloc<Uint8>(104); // MONITORINFOEXW
    final dm = calloc<Uint8>(220); // DEVMODEW
    try {
      for (var i = 0; i < handles.length; i++) {
        mi.asTypedList(104).fillRange(0, 104, 0);
        mi.cast<Uint32>().value = 104;
        if (_getMonitorInfo(handles[i], mi) == 0) continue;
        final r = mi.cast<Int32>();
        final flags = (mi + 36).cast<Uint32>().value;
        final dev = (mi + 40).cast<Utf16>().toDartString();
        dm.asTypedList(220).fillRange(0, 220, 0);
        (dm + 68).cast<Uint16>().value = 220; // dmSize
        final name = dev.toNativeUtf16();
        int? w, h, hz;
        try {
          if (_enumDisplaySettings(name, -1, dm) != 0) {
            // ENUM_CURRENT_SETTINGS
            w = (dm + 172).cast<Uint32>().value;
            h = (dm + 176).cast<Uint32>().value;
            hz = (dm + 184).cast<Uint32>().value;
          }
        } finally {
          calloc.free(name);
        }
        out.add(DisplayInfo(
          index: i,
          device: dev,
          left: r[1],
          top: r[2],
          right: r[3],
          bottom: r[4],
          primary: flags & 1 != 0,
          modeWidth: w,
          modeHeight: h,
          refreshHz: hz == null || hz <= 1 ? null : hz,
          hdr: hdr[dev.toUpperCase()],
          identity: ids[dev.toUpperCase()],
        ));
      }
    } finally {
      calloc
        ..free(mi)
        ..free(dm);
    }
    return out;
  }


  /// 0.49.0 (P15, item 26a): each display's EDID identity by its GDI name (\.\DISPLAYn, in capitals): QueryDisplayConfig's
  /// active paths, each source's GDI name and its target's name (DISPLAYCONFIG_DEVICE_INFO_GET_TARGET_NAME: the
  /// friendly name, the EDID maker and product, the monitor's device path), the serial from the EDID Windows keeps
  /// under Enum\DISPLAY (read only). Empty when it cannot be read. Designed for projectors too (the
  /// first one we use it with is an Epson EB-L530U).
  static Map<String, ScreenIdentity> _identities() {
    final out = <String, ScreenIdentity>{};
    final np = calloc<Uint32>(), nm = calloc<Uint32>();
    Pointer<Uint8> paths = nullptr, modes = nullptr;
    final name = calloc<Uint8>(84), target = calloc<Uint8>(420);
    try {
      if (_getDisplayConfigBufferSizes(2, np, nm) != 0) return out; // QDC_ONLY_ACTIVE_PATHS
      paths = calloc<Uint8>(72 * (np.value + 1));
      modes = calloc<Uint8>(64 * (nm.value + 1));
      if (_queryDisplayConfig(2, np, paths, nm, modes, nullptr) != 0) return out;
      for (var k = 0; k < np.value; k++) {
        final p = paths + 72 * k;
        name.asTypedList(84).fillRange(0, 84, 0);
        name.cast<Uint32>()
          ..[0] = 1 // DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME
          ..[1] = 84;
        name.asTypedList(84).setRange(8, 16, p.asTypedList(8));
        (name + 16).cast<Uint32>().value = (p + 8).cast<Uint32>().value;
        if (_displayConfigGetDeviceInfo(name) != 0) continue;
        final gdi = (name + 20).cast<Utf16>().toDartString().toUpperCase();
        if (out.containsKey(gdi)) continue; // a duplicated display: its first target
        target.asTypedList(420).fillRange(0, 420, 0);
        target.cast<Uint32>()
          ..[0] = 2 // DISPLAYCONFIG_DEVICE_INFO_GET_TARGET_NAME
          ..[1] = 420;
        target.asTypedList(420).setRange(8, 16, (p + 20).asTypedList(8));
        (target + 16).cast<Uint32>().value = (p + 28).cast<Uint32>().value;
        if (_displayConfigGetDeviceInfo(target) != 0) continue;
        final flags = (target + 20).cast<Uint32>().value;
        final word = (target + 28).cast<Uint16>().value, productId = (target + 30).cast<Uint16>().value;
        final friendly = (target + 36).cast<Utf16>().toDartString().trim();
        final path = (target + 164).cast<Utf16>().toDartString();
        var maker = '', product = '';
        final fromPath = makerFromDevicePath(path);
        if (fromPath != null) {
          maker = fromPath.maker;
          product = fromPath.product;
        } else if (flags & 4 != 0) {
          // edidIdsValid: the maker word as the EDID has it (big-endian), read little-endian by Windows
          maker = edidMakerFromWord(((word & 0xff) << 8) | (word >> 8));
          if (maker.isEmpty) maker = edidMakerFromWord(word);
          product = productId.toRadixString(16).toUpperCase().padLeft(4, '0');
        }
        out[gdi] = ScreenIdentity(name: friendly, maker: maker, product: product, serial: _edidSerialOf(path));
      }
    } on Object {
      // an older Windows without these calls: unknown
    } finally {
      calloc
        ..free(np)
        ..free(nm)
        ..free(name)
        ..free(target);
      if (paths != nullptr) calloc.free(paths);
      if (modes != nullptr) calloc.free(modes);
    }
    return out;
  }

  /// The EDID serial of the monitor at [devicePath] (`\?\DISPLAY#SEC0A12#5&1a2b&0&UID4352#{guid}`): its EDID under
  /// HKLM\SYSTEM\CurrentControlSet\Enum\DISPLAY\SEC0A12\5&1a2b&0&UID4352\Device Parameters (read only); empty when none.
  static String _edidSerialOf(String devicePath) {
    final parts = devicePath.split('#');
    if (parts.length < 3) return '';
    final edid = _regBinary('HKLM\\SYSTEM\\CurrentControlSet\\Enum\\DISPLAY\\${parts[1]}\\${parts[2]}\\Device Parameters', 'EDID');
    return edid == null ? '' : edidSerial(edid);
  }

  /// One REG_BINARY value of [key]; null when absent.
  static List<int>? _regBinary(String key, String value) {
    final h = _regOpen(key);
    if (h == null) return null;
    final name = calloc<Uint16>(16384), data = calloc<Uint8>(65536);
    final nameLen = calloc<Uint32>(), dataLen = calloc<Uint32>(), type = calloc<Uint32>();
    try {
      for (var i = 0;; i++) {
        nameLen.value = 16384;
        dataLen.value = 65536;
        final r = _regEnumValue(h, i, name, nameLen, nullptr, type, data, dataLen);
        if (r == 259) return null; // ERROR_NO_MORE_ITEMS
        if (r != 0) continue;
        if (type.value != 3) continue; // REG_BINARY
        if (String.fromCharCodes(name.asTypedList(nameLen.value)).toLowerCase() != value.toLowerCase()) continue;
        return List<int>.of(data.asTypedList(dataLen.value));
      }
    } finally {
      _regClose(h);
      calloc
        ..free(name)
        ..free(data)
        ..free(nameLen)
        ..free(dataLen)
        ..free(type);
    }
  }

  /// 0.39.0 (P12f): Windows' HDR switch per display (\\.\DISPLAYn, in capitals): QueryDisplayConfig's active
  /// paths, each source's GDI name and its target's advanced colour (on and not merely the forced wide colour of an
  /// SDR display). Empty when it cannot be read.
  static Map<String, bool> _advancedColor() {
    final out = <String, bool>{};
    final np = calloc<Uint32>(), nm = calloc<Uint32>();
    Pointer<Uint8> paths = nullptr, modes = nullptr;
    final name = calloc<Uint8>(84), color = calloc<Uint8>(32);
    try {
      if (_getDisplayConfigBufferSizes(2, np, nm) != 0) return out; // QDC_ONLY_ACTIVE_PATHS
      paths = calloc<Uint8>(72 * (np.value + 1));
      modes = calloc<Uint8>(64 * (nm.value + 1));
      if (_queryDisplayConfig(2, np, paths, nm, modes, nullptr) != 0) return out;
      for (var k = 0; k < np.value; k++) {
        final p = paths + 72 * k;
        name.asTypedList(84).fillRange(0, 84, 0);
        name.cast<Uint32>()
          ..[0] = 1 // DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME
          ..[1] = 84;
        name.asTypedList(84).setRange(8, 16, p.asTypedList(8)); // the source's adapter
        (name + 16).cast<Uint32>().value = (p + 8).cast<Uint32>().value; // and id
        if (_displayConfigGetDeviceInfo(name) != 0) continue;
        final gdi = (name + 20).cast<Utf16>().toDartString();
        color.asTypedList(32).fillRange(0, 32, 0);
        color.cast<Uint32>()
          ..[0] = 9 // DISPLAYCONFIG_DEVICE_INFO_GET_ADVANCED_COLOR_INFO
          ..[1] = 32;
        color.asTypedList(32).setRange(8, 16, (p + 20).asTypedList(8)); // the target's adapter
        (color + 16).cast<Uint32>().value = (p + 28).cast<Uint32>().value; // and id
        if (_displayConfigGetDeviceInfo(color) != 0) continue;
        final v = (color + 20).cast<Uint32>().value; // bit 1 enabled, bit 2 wide colour enforced (not HDR)
        out[gdi.toUpperCase()] = v & 2 != 0 && v & 4 == 0;
      }
    } on Object {
      // an older Windows without these calls: unknown
    } finally {
      calloc
        ..free(np)
        ..free(nm)
        ..free(name)
        ..free(color);
      if (paths != nullptr) calloc.free(paths);
      if (modes != nullptr) calloc.free(modes);
    }
    return out;
  }

  // ---- audio outputs --------------------------------------------------------------------------

  static const _render = r'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Render';

  @override
  Future<List<AudioEndpoint>> audioEndpoints() async {
    final out = <AudioEndpoint>[];
    // 0.43.0 (P12l): Windows' default output, which the hall output follows when the operator chose none
    final def = defaultRenderEndpoint();
    for (final k in _regSubkeys(_render)) {
      if (!RegExp(r'^\{[0-9A-Fa-f-]{36}\}$').hasMatch(k)) continue;
      final v = _regValues('$_render\\$k') ?? const {};
      final p = _regValues('$_render\\$k\\Properties') ?? const {};
      // PKEY_Device_FriendlyName ("Speakers (Inclusia Hub 4ch)"; unflashed "... (Auracast Hub 4ch)"), else
      // the description ("Speakers")
      // and the device's name ("Inclusia Hub 4ch": {b3f8fa53-...},6 in MMDevices, else
      // PKEY_DeviceInterface_FriendlyName).
      final friendly = p['{a45c254e-df1c-4efd-8020-67d146a850e0},14'];
      final desc = p['{a45c254e-df1c-4efd-8020-67d146a850e0},2'];
      final adapter = p['{b3f8fa53-0004-438e-9003-51a46e139bfc},6'] ?? p['{026e516e-b814-414b-83cd-856d6fef4822},2'];
      final name = friendly ?? [?desc, if (adapter != null) '($adapter)'].join(' ');
      // {b3f8fa53-0004-438e-9003-51a46e139bfc},2 names the device: {1}.USB\VID_303A&PID_8205&MI_00\...
      final inst = p['{b3f8fa53-0004-438e-9003-51a46e139bfc},2'] ?? '';
      final m = RegExp(r'USB\\VID_([0-9A-Fa-f]{4})&PID_([0-9A-Fa-f]{4})').firstMatch(inst);
      out.add(AudioEndpoint(
        id: 'wasapi/$k',
        name: name.isEmpty ? k : name,
        usbId: m == null ? null : '${m[1]}:${m[2]}'.toUpperCase(),
        usbName: _usbBusName(inst),
        active: v['DeviceState'] == '1',
        isDefault: def != null && def.toLowerCase() == k.toLowerCase(),
        // 0.43.0: what Windows mixes for an output the hall may use (never asked of Inclusia's card)
        mixChannels: v['DeviceState'] == '1' && !(m?[1]?.toUpperCase() == '303A') ? mixChannels(k) : null,
        // 0.49.0 (P15, item 33): the device's format and the driver's (outputs, rate, bits, mask) for a plugged-in
        // output, read from the registry only (no stream opened, Inclusia's card included)
        deviceFormat: v['DeviceState'] == '1' ? _formatOf(k, _deviceFormatKey) : null,
        oemFormat: v['DeviceState'] == '1' ? _formatOf(k, _oemFormatKey) : null,
      ));
    }
    return out;
  }

  /// PKEY_AudioEngine_DeviceFormat and PKEY_AudioEngine_OEMFormat (0.49.0, item 33).
  static const _deviceFormatKey = '{f19f064d-082c-4e27-bc73-6882a1bb8e4c},0';
  static const _oemFormatKey = '{e4870e26-3cc5-4cd2-ba46-ca0a9a70ed04},0';

  static WaveFormat? _formatOf(String guid, String value) {
    final b = _regBinary('$_render\\$guid\\Properties', value);
    return b == null ? null : WaveFormat.fromRegistryBlob(b);
  }

  /// 0.43.0 (P12l): the GUID ("{...}", the endpoint's key under MMDevices\Audio\Render) of Windows' default
  /// output for media (eRender, eMultimedia: the one mpv's wasapi takes without --audio-device); null when there
  /// is none or COM fails.
  static String? defaultRenderEndpoint() => _withEnumerator((en) {
        final ppDev = calloc<Pointer<Pointer<IntPtr>>>();
        try {
          // IMMDeviceEnumerator: IUnknown (0..2), EnumAudioEndpoints 3, GetDefaultAudioEndpoint 4
          final getDefault = Pointer<NativeFunction<Int32 Function(Pointer<Void>, Int32, Int32, Pointer<Pointer<Pointer<IntPtr>>>)>>.fromAddress(
                  en.value[4])
              .asFunction<int Function(Pointer<Void>, int, int, Pointer<Pointer<Pointer<IntPtr>>>)>();
          if (getDefault(en.cast(), 0, 1, ppDev) != 0) return null; // eRender, eMultimedia
          final dev = ppDev.value;
          try {
            final id = _deviceId(dev); // "{0.0.0.00000000}.{guid}"
            return id == null ? null : RegExp(r'\{[0-9A-Fa-f-]{36}\}$').firstMatch(id)?[0];
          } finally {
            _release(dev);
          }
        } finally {
          calloc.free(ppDev);
        }
      });

  /// 0.43.0 (P12l): the channel count of the shared-mode mix format of the render endpoint [guid] ("{...}"):
  /// what Windows mixes for it (2 for a laptop's jack, 6 for an HDMI receiver set to 5.1 in Sound > Configure);
  /// null when unknown. IMMDevice::Activate(IAudioClient) and GetMixFormat only read the format: no stream is
  /// opened.
  static int? mixChannels(String guid) => _withEnumerator((en) {
        final ppDev = calloc<Pointer<Pointer<IntPtr>>>();
        final ppClient = calloc<Pointer<Pointer<IntPtr>>>();
        final ppFmt = calloc<Pointer<Uint16>>();
        final id = '{0.0.0.00000000}.$guid'.toNativeUtf16();
        final iid = _guid('1cb9ad4c-dbfa-4c32-b178-c2f568a703b2'); // IAudioClient
        try {
          // IMMDeviceEnumerator::GetDevice 5
          final getDevice = Pointer<NativeFunction<Int32 Function(Pointer<Void>, Pointer<Utf16>, Pointer<Pointer<Pointer<IntPtr>>>)>>.fromAddress(
                  en.value[5])
              .asFunction<int Function(Pointer<Void>, Pointer<Utf16>, Pointer<Pointer<Pointer<IntPtr>>>)>();
          if (getDevice(en.cast(), id, ppDev) != 0) return null;
          final dev = ppDev.value;
          try {
            // IMMDevice::Activate 3 (this, iid, CLSCTX_ALL, no parameters, the interface)
            final activate = Pointer<
                    NativeFunction<Int32 Function(Pointer<Void>, Pointer<_Guid>, Uint32, Pointer<Void>, Pointer<Pointer<Pointer<IntPtr>>>)>>.fromAddress(
                    dev.value[3])
                .asFunction<int Function(Pointer<Void>, Pointer<_Guid>, int, Pointer<Void>, Pointer<Pointer<Pointer<IntPtr>>>)>();
            if (activate(dev.cast(), iid, 0x17, nullptr, ppClient) != 0) return null;
            final client = ppClient.value;
            try {
              // IAudioClient: IUnknown (0..2), Initialize 3, GetBufferSize 4, GetStreamLatency 5, GetCurrentPadding 6,
              // IsFormatSupported 7, GetMixFormat 8
              final getMix = Pointer<NativeFunction<Int32 Function(Pointer<Void>, Pointer<Pointer<Uint16>>)>>.fromAddress(client.value[8])
                  .asFunction<int Function(Pointer<Void>, Pointer<Pointer<Uint16>>)>();
              if (getMix(client.cast(), ppFmt) != 0 || ppFmt.value == nullptr) return null;
              final n = ppFmt.value[1]; // WAVEFORMATEX: wFormatTag, nChannels, ...
              _coTaskMemFree(ppFmt.value.cast());
              return n > 0 ? n : null;
            } finally {
              _release(client);
            }
          } finally {
            _release(dev);
          }
        } finally {
          calloc
            ..free(ppDev)
            ..free(ppClient)
            ..free(ppFmt)
            ..free(id)
            ..free(iid);
        }
      });

  /// [f] with an IMMDeviceEnumerator; null when COM fails. COM is entered as an apartment on this thread when
  /// it is not already (Flutter's thread already is one: RPC_E_CHANGED_MODE, used as it is).
  static T? _withEnumerator<T>(T? Function(Pointer<Pointer<IntPtr>> en) f) {
    final clsid = _guid('bcde0395-e52f-467c-8e3d-c4579291692e'); // MMDeviceEnumerator
    final iid = _guid('a95664d2-9614-4f35-a746-de8db63617e6'); // IMMDeviceEnumerator
    final ppv = calloc<Pointer<Pointer<IntPtr>>>();
    final init = _coInitializeEx(nullptr, 2); // COINIT_APARTMENTTHREADED
    try {
      if (_coCreateInstance(clsid, nullptr, 0x17, iid, ppv.cast()) != 0) return null; // CLSCTX_ALL
      final en = ppv.value;
      try {
        return f(en);
      } finally {
        _release(en);
      }
    } catch (_) {
      return null;
    } finally {
      if (init == 0 || init == 1) _coUninitialize(); // S_OK, S_FALSE: this call entered COM
      calloc
        ..free(clsid)
        ..free(iid)
        ..free(ppv);
    }
  }

  /// IMMDevice::GetId (vtable slot 5).
  static String? _deviceId(Pointer<Pointer<IntPtr>> dev) {
    final ppId = calloc<Pointer<Utf16>>();
    try {
      final getId = Pointer<NativeFunction<Int32 Function(Pointer<Void>, Pointer<Pointer<Utf16>>)>>.fromAddress(dev.value[5])
          .asFunction<int Function(Pointer<Void>, Pointer<Pointer<Utf16>>)>();
      if (getId(dev.cast(), ppId) != 0 || ppId.value == nullptr) return null;
      final id = ppId.value.toDartString();
      _coTaskMemFree(ppId.value.cast());
      return id;
    } finally {
      calloc.free(ppId);
    }
  }

  /// IUnknown::Release (vtable slot 2).
  static void _release(Pointer<Pointer<IntPtr>> p) {
    Pointer<NativeFunction<Uint32 Function(Pointer<Void>)>>.fromAddress(p.value[2]).asFunction<int Function(Pointer<Void>)>()(p.cast());
  }

  /// The USB device's own product string from the device's registry entry (DeviceDesc of the
  /// composite parent is not readable this way; the interface's FriendlyName often is).
  static String? _usbBusName(String inst) {
    final m = RegExp(r'^\{\d+\}\.(USB\\VID_[^\\]+)\\([^\\]+)').firstMatch(inst);
    if (m == null) return null;
    final v = _regValues('HKLM\\SYSTEM\\CurrentControlSet\\Enum\\${m[1]}\\${m[2]}');
    final s = v?['FriendlyName'] ?? v?['DeviceDesc'];
    if (s == null) return null;
    final i = s.lastIndexOf(';'); // "@wdma_usb.inf,%usbaudio.devicedesc%;USB Audio Device"
    return i >= 0 ? s.substring(i + 1) : s;
  }

  // ---- GUIDs ----------------------------------------------------------------------------------

  /// "8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c".
  static String _guidText(Pointer<_Guid> g) {
    String h(int v, int w) => v.toRadixString(16).padLeft(w, '0');
    final d = g.ref.data4;
    return '${h(g.ref.data1, 8)}-${h(g.ref.data2, 4)}-${h(g.ref.data3, 4)}-${h(d[0], 2)}${h(d[1], 2)}-'
        '${[for (var i = 2; i < 8; i++) h(d[i], 2)].join()}';
  }

  static Pointer<_Guid> _guid(String s) {
    final g = calloc<_Guid>();
    final h = s.replaceAll('-', '');
    g.ref
      ..data1 = int.parse(h.substring(0, 8), radix: 16)
      ..data2 = int.parse(h.substring(8, 12), radix: 16)
      ..data3 = int.parse(h.substring(12, 16), radix: 16);
    for (var i = 0; i < 8; i++) {
      g.ref.data4[i] = int.parse(h.substring(16 + i * 2, 18 + i * 2), radix: 16);
    }
    return g;
  }
}

final class _Guid extends Struct {
  @Uint32()
  external int data1;
  @Uint16()
  external int data2;
  @Uint16()
  external int data3;
  @Array(8)
  external Array<Uint8> data4;
}

DynamicLibrary _lib(String name) => DynamicLibrary.open(name);

final _powrprof = Platform.isWindows ? _lib('powrprof.dll') : null;
final _advapi = Platform.isWindows ? _lib('advapi32.dll') : null;
final _shell32 = Platform.isWindows ? _lib('shell32.dll') : null;
final _user32 = Platform.isWindows ? _lib('user32.dll') : null;
final _kernel32 = Platform.isWindows ? _lib('kernel32.dll') : null;
final _ole32 = Platform.isWindows ? _lib('ole32.dll') : null;

final int Function(Pointer<Void>, int) _coInitializeEx =
    _ole32!.lookupFunction<Int32 Function(Pointer<Void>, Uint32), int Function(Pointer<Void>, int)>('CoInitializeEx');
final void Function() _coUninitialize = _ole32!.lookupFunction<Void Function(), void Function()>('CoUninitialize');
final int Function(Pointer<_Guid>, Pointer<Void>, int, Pointer<_Guid>, Pointer<Pointer<Void>>) _coCreateInstance = _ole32!.lookupFunction<
    Int32 Function(Pointer<_Guid>, Pointer<Void>, Uint32, Pointer<_Guid>, Pointer<Pointer<Void>>),
    int Function(Pointer<_Guid>, Pointer<Void>, int, Pointer<_Guid>, Pointer<Pointer<Void>>)>('CoCreateInstance');
final void Function(Pointer<Void>) _coTaskMemFree =
    _ole32!.lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>('CoTaskMemFree');

final int Function(Pointer<Void>, Pointer<_Guid>, Pointer<_Guid>, Pointer<_Guid>, Pointer<Uint8>, Pointer<Uint32>)
    _powerReadFriendlyName = _powrprof!.lookupFunction<
        Uint32 Function(Pointer<Void>, Pointer<_Guid>, Pointer<_Guid>, Pointer<_Guid>, Pointer<Uint8>, Pointer<Uint32>),
        int Function(Pointer<Void>, Pointer<_Guid>, Pointer<_Guid>, Pointer<_Guid>, Pointer<Uint8>, Pointer<Uint32>)>('PowerReadFriendlyName');

final int Function(Pointer<Void>, Pointer<Pointer<_Guid>>) _powerGetActiveScheme = _powrprof!.lookupFunction<

    Uint32 Function(Pointer<Void>, Pointer<Pointer<_Guid>>), int Function(Pointer<Void>, Pointer<Pointer<_Guid>>)>('PowerGetActiveScheme');

typedef _ReadIndexN = Uint32 Function(Pointer<Void>, Pointer<_Guid>, Pointer<_Guid>, Pointer<_Guid>, Pointer<Uint32>);
typedef _ReadIndexD = int Function(Pointer<Void>, Pointer<_Guid>, Pointer<_Guid>, Pointer<_Guid>, Pointer<Uint32>);
final _ReadIndexD _powerReadAC = _powrprof!.lookupFunction<_ReadIndexN, _ReadIndexD>('PowerReadACValueIndex');
final _ReadIndexD _powerReadDC = _powrprof!.lookupFunction<_ReadIndexN, _ReadIndexD>('PowerReadDCValueIndex');

final int Function(int, Pointer<Void>, int, Pointer<Uint8>, int) _callNtPowerInformation = _powrprof!.lookupFunction<
    Int32 Function(Int32, Pointer<Void>, Uint32, Pointer<Uint8>, Uint32),
    int Function(int, Pointer<Void>, int, Pointer<Uint8>, int)>('CallNtPowerInformation');

final int Function(int) _localFree =
    _kernel32!.lookupFunction<IntPtr Function(IntPtr), int Function(int)>('LocalFree');

final int Function(int, Pointer<Utf16>, int, int, Pointer<IntPtr>) _regOpenKeyEx = _advapi!.lookupFunction<
    Int32 Function(IntPtr, Pointer<Utf16>, Uint32, Uint32, Pointer<IntPtr>),
    int Function(int, Pointer<Utf16>, int, int, Pointer<IntPtr>)>('RegOpenKeyExW');

final int Function(int, int, Pointer<Uint16>, Pointer<Uint32>, Pointer<Void>, Pointer<Uint32>, Pointer<Uint8>, Pointer<Uint32>)
    _regEnumValue = _advapi!.lookupFunction<
        Int32 Function(IntPtr, Uint32, Pointer<Uint16>, Pointer<Uint32>, Pointer<Void>, Pointer<Uint32>, Pointer<Uint8>, Pointer<Uint32>),
        int Function(int, int, Pointer<Uint16>, Pointer<Uint32>, Pointer<Void>, Pointer<Uint32>, Pointer<Uint8>,
            Pointer<Uint32>)>('RegEnumValueW');

final int Function(int, int, Pointer<Uint16>, Pointer<Uint32>, Pointer<Void>, Pointer<Void>, Pointer<Void>, Pointer<Void>)
    _regEnumKey = _advapi!.lookupFunction<
        Int32 Function(IntPtr, Uint32, Pointer<Uint16>, Pointer<Uint32>, Pointer<Void>, Pointer<Void>, Pointer<Void>, Pointer<Void>),
        int Function(int, int, Pointer<Uint16>, Pointer<Uint32>, Pointer<Void>, Pointer<Void>, Pointer<Void>,
            Pointer<Void>)>('RegEnumKeyExW');

final int Function(int) _regClose = _advapi!.lookupFunction<Int32 Function(IntPtr), int Function(int)>('RegCloseKey');

final int Function(Pointer<Int32>) _shQueryUserNotificationState =
    _shell32!.lookupFunction<Int32 Function(Pointer<Int32>), int Function(Pointer<Int32>)>('SHQueryUserNotificationState');

final int Function(int, Pointer<Void>, Pointer<NativeFunction<Int32 Function(IntPtr, IntPtr, Pointer<Void>, IntPtr)>>, int)
    _enumDisplayMonitors = _user32!.lookupFunction<
        Int32 Function(IntPtr, Pointer<Void>, Pointer<NativeFunction<Int32 Function(IntPtr, IntPtr, Pointer<Void>, IntPtr)>>, IntPtr),
        int Function(int, Pointer<Void>, Pointer<NativeFunction<Int32 Function(IntPtr, IntPtr, Pointer<Void>, IntPtr)>>,
            int)>('EnumDisplayMonitors');

final int Function(int, Pointer<Uint8>) _getMonitorInfo =
    _user32!.lookupFunction<Int32 Function(IntPtr, Pointer<Uint8>), int Function(int, Pointer<Uint8>)>('GetMonitorInfoW');

final int Function(Pointer<Utf16>, int, Pointer<Uint8>) _enumDisplaySettings = _user32!.lookupFunction<
    Int32 Function(Pointer<Utf16>, Int32, Pointer<Uint8>), int Function(Pointer<Utf16>, int, Pointer<Uint8>)>('EnumDisplaySettingsW');

final int Function(int, Pointer<Uint32>, Pointer<Uint32>) _getDisplayConfigBufferSizes = _user32!.lookupFunction<
    Int32 Function(Uint32, Pointer<Uint32>, Pointer<Uint32>), int Function(int, Pointer<Uint32>, Pointer<Uint32>)>('GetDisplayConfigBufferSizes');

final int Function(int, Pointer<Uint32>, Pointer<Uint8>, Pointer<Uint32>, Pointer<Uint8>, Pointer<Void>) _queryDisplayConfig = _user32!.lookupFunction<
    Int32 Function(Uint32, Pointer<Uint32>, Pointer<Uint8>, Pointer<Uint32>, Pointer<Uint8>, Pointer<Void>),
    int Function(int, Pointer<Uint32>, Pointer<Uint8>, Pointer<Uint32>, Pointer<Uint8>, Pointer<Void>)>('QueryDisplayConfig');

final int Function(Pointer<Uint8>) _displayConfigGetDeviceInfo =
    _user32!.lookupFunction<Int32 Function(Pointer<Uint8>), int Function(Pointer<Uint8>)>('DisplayConfigGetDeviceInfo');
