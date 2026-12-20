// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// What the pre-show checks read from the laptop, behind interfaces so the tests use fakes
/// (the design notes of the player "Pre-show checks"). Every probe only reads: nothing here changes a
/// setting.
library;

import '../projector/screen_identity.dart';
import '../sound/sound_card.dart' show WaveFormat;
import '../subtitles/embedded.dart';

/// A power setting of the active plan: the value on mains (AC) and on battery (DC); null = the
/// setting does not exist on this computer (no lid on a desktop).
class PowerSetting {
  const PowerSetting(this.ac, this.dc);

  final int ac;
  final int dc;
}

/// The power settings the checks read (GUIDs as `powercfg /query` prints them).
enum PowerKey {
  /// Sleep after (seconds; 0 = never).
  sleep('238c9fa8-0aad-41ed-83f4-97be242c8f20', '29f6c1db-86da-48c5-9fdb-f2b67b1f44da'),

  /// Hibernate after (seconds; 0 = never).
  hibernate('238c9fa8-0aad-41ed-83f4-97be242c8f20', '9d7815a6-7ee4-497e-8888-515a05f02364'),

  /// Turn off the display after (seconds; 0 = never).
  displayOff('7516b95f-f776-4464-8c53-06167f40cc99', '3c0bc021-c8a8-4e07-a973-6b14cbcb2b7e'),

  /// Lid close action (0 do nothing, 1 sleep, 2 hibernate, 3 shut down).
  lid('4f971e89-eebd-4455-a8de-9e59040e7347', '5ca83367-6e45-459f-a27b-476b1d01c936'),

  /// USB selective suspend (0 disabled, 1 enabled).
  usbSuspend('2a737441-1930-4402-8d77-b2bebba308a3', '48e6b7a6-50f5-4782-a5d4-53bb8f07e226'),

  /// 0.57.3 (Q3): Turn off hard disk after (seconds; 0 = never).
  diskIdle('0012ee47-9041-4b5d-9b77-535fba8b1442', '6738e2c4-e8a5-4a42-b16a-e040e769756e');

  const PowerKey(this.subgroup, this.setting);
  final String subgroup;
  final String setting;
}

/// The power plans (0.12.0, checks/power_plan.dart): the active one, and whether High performance
/// and Ultimate Performance exist on this laptop (they often do even when the Control Panel's list
/// hides them; on some Modern Standby laptops they do not).
class PowerPlans {
  const PowerPlans({required this.active, this.activeName, this.highPerformance = false, this.ultimate = false});

  /// The active plan's GUID, in lower case.
  final String active;

  /// Its name as Windows gives it (in Windows' language), when it could be read.
  final String? activeName;
  final bool highPerformance;
  final bool ultimate;
}

/// SHQueryUserNotificationState's answer (QUERY_USER_NOTIFICATION_STATE).
enum NotificationState {
  notPresent(1), // a screen saver, the lock screen or a fast user switch
  busy(2), // a full-screen application
  d3dFullScreen(3),
  presentationMode(4),
  acceptsNotifications(5),
  quietTime(6), // the first hour after a new user's first logon
  app(7); // a Windows Store app full screen

  const NotificationState(this.code);
  final int code;

  static NotificationState? of(int? code) {
    for (final s in values) {
      if (s.code == code) return s;
    }
    return null;
  }
}

/// A display as Windows enumerates it (the same order as mpv's `--screen` numbers).
class DisplayInfo {
  const DisplayInfo({
    required this.index,
    required this.device,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    required this.primary,
    this.modeWidth,
    this.modeHeight,
    this.refreshHz,
    this.hdr,
    this.identity,
  });

  /// 0.49.0 (P15, item 26a): the monitor's EDID identity (friendly name, maker, product, serial); null = unknown.
  final ScreenIdentity? identity;

  final int index;

  /// \\.\DISPLAY1 ...
  final String device;
  final int left;
  final int top;
  final int right;
  final int bottom;
  final bool primary;

  /// The video mode (pixels) and refresh rate (Hz, whole numbers: 59 means 59.94, 23 means 23.976).
  final int? modeWidth;
  final int? modeHeight;
  final int? refreshHz;

  /// 0.39.0 (P12f): Windows' "Use HDR" is on for this display (Settings > System > Display); null when unknown.
  final bool? hdr;

  String get mode => modeWidth == null ? 'mode unknown' : '${modeWidth}x$modeHeight at ${refreshHz ?? '?'} Hz';
}

/// A Windows audio output (a WASAPI render endpoint).
class AudioEndpoint {
  const AudioEndpoint(
      {required this.id,
      required this.name,
      this.usbId,
      this.usbName,
      required this.active,
      this.isDefault = false,
      this.mixChannels,
      this.deviceFormat,
      this.oemFormat});

  /// mpv's device id: `wasapi/{guid}` (the endpoint's key under MMDevices\Audio\Render).
  final String id;

  /// "Speakers (Inclusia Hub 4ch)", or "Speakers (Auracast Hub 4ch)" from a kit not yet flashed.
  final String name;

  /// "303A:8205" for a USB device, else null.
  final String? usbId;

  /// The USB device's own name, when Windows keeps it ("Inclusia Hub 4ch H2"; "Auracast Hub 4ch H2"
  /// before p4-usb/card-name).
  final String? usbName;

  /// Plugged in and enabled (DeviceState 1).
  final bool active;

  /// 0.43.0 (P12l): Windows' default output for media now (Settings > System > Sound, "Choose your output device").
  final bool isDefault;

  /// 0.43.0 (P12l): the channels Windows mixes for this output in shared mode (2 = stereo, 6 = 5.1, 8 = 7.1, as
  /// Sound > Configure sets them); null when unknown, and never read for Inclusia's card.
  final int? mixChannels;

  /// 0.49.0 (P15, item 33): the format the device opens in (PKEY_AudioEngine_DeviceFormat: its outputs, rate, bits and
  /// speaker mask) and the driver's own (PKEY_AudioEngine_OEMFormat), from the registry (no stream opened); null when
  /// Windows keeps none.
  final WaveFormat? deviceFormat;
  final WaveFormat? oemFormat;
}

/// The laptop.
abstract class SystemProbe {
  /// windows, macos or linux.
  String get os;

  /// The laptop's own offset from UTC now (its time-zone setting).
  Duration get localOffset;

  /// A setting of the active power plan; null = not present here.
  Future<PowerSetting?> power(PowerKey key);

  /// The computer has a lid (a laptop); null = unknown. The lid setting exists in every power plan,
  /// also on a desktop PC.
  Future<bool?> hasLid();

  /// The active power plan and which of the show's plans exist (0.12.0); null = not readable.
  Future<PowerPlans?> powerPlans();

  /// The values of a registry key (REG_SZ as text, REG_DWORD as a decimal number); null = no such
  /// key. [key] starts with HKLM\ or HKCU\.
  Future<Map<String, String>?> registry(String key);

  Future<NotificationState?> notificationState();

  Future<List<DisplayInfo>> displays();

  Future<List<AudioEndpoint>> audioEndpoints();
}

/// One audio track of a film, as mpv's demuxer reports it.
class AudioTrackInfo {
  const AudioTrackInfo({required this.id, this.samplerate, this.channelCount, this.layout, this.codec});

  final int id;
  final int? samplerate;
  final int? channelCount;

  /// mpv's channel layout name: quad, 7.1, 4.0, unknown4 ...
  final String? layout;
  final String? codec;
}

class MediaInfo {
  const MediaInfo({
    required this.path,
    this.duration,
    this.fps,
    this.audio = const [],
    this.subs = const [],
    this.hasVideo = false,
    this.error,
  });

  final String path;
  final double? duration;
  final double? fps;
  final List<AudioTrackInfo> audio;

  /// The film's own subtitle tracks, in the file's order (P10).
  final List<FilmSubTrack> subs;
  final bool hasVideo;

  /// mpv could not open it.
  final String? error;
}

/// Reads films' formats (a short-lived mpv in the app; a fake in tests).
abstract class MediaProbe {
  Future<List<MediaInfo>> probe(List<String> paths);
}

/// SHA-256 of a file (cached by path, size and modification time in the app).
abstract class FileHasher {
  Future<String> sha256(String path);
}

/// macOS and Linux until P5: the checks run their stubs and the shared checks only.
class OtherSystemProbe implements SystemProbe {
  OtherSystemProbe(this.os);

  @override
  final String os;

  @override
  Duration get localOffset => DateTime.now().timeZoneOffset;

  @override
  Future<PowerSetting?> power(PowerKey key) async => null;

  @override
  Future<bool?> hasLid() async => null;

  @override
  Future<PowerPlans?> powerPlans() async => null;


  @override
  Future<Map<String, String>?> registry(String key) async => null;

  @override
  Future<NotificationState?> notificationState() async => null;

  @override
  Future<List<DisplayInfo>> displays() async => const [];

  @override
  Future<List<AudioEndpoint>> audioEndpoints() async => const [];
}
