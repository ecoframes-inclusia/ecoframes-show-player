// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'dart:convert';
import 'dart:io';

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

class FakeSystem implements SystemProbe {
  @override
  String os = 'windows';
  @override
  Duration localOffset = const Duration(hours: 3);
  final power_ = <PowerKey, PowerSetting?>{
    PowerKey.sleep: const PowerSetting(0, 0),
    PowerKey.hibernate: const PowerSetting(0, 0),
    PowerKey.displayOff: const PowerSetting(0, 0),
    PowerKey.lid: const PowerSetting(0, 0),
    PowerKey.usbSuspend: const PowerSetting(0, 0),
  };
  bool? lid = true;
  final reg = <String, Map<String, String>>{
    r'HKCU\Control Panel\Desktop': {'ScreenSaveActive': '0'},
    r'HKLM\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings': {'ActiveHoursStart': '12', 'ActiveHoursEnd': '2'},
  };
  NotificationState? notif = NotificationState.acceptsNotifications;
  List<DisplayInfo> displays_ = const [
    DisplayInfo(index: 0, device: r'\\.\DISPLAY1', left: 0, top: 0, right: 1920, bottom: 1080, primary: true, modeWidth: 1920, modeHeight: 1080, refreshHz: 60),
    DisplayInfo(index: 1, device: r'\\.\DISPLAY2', left: 1920, top: 0, right: 3840, bottom: 1080, primary: false, modeWidth: 1920, modeHeight: 1080, refreshHz: 24),
  ];
  List<AudioEndpoint> endpoints = const [
    AudioEndpoint(id: 'wasapi/{11111111-1111-1111-1111-111111111111}', name: 'Speakers (Realtek)', active: true),
    AudioEndpoint(id: 'wasapi/{22222222-2222-2222-2222-222222222222}', name: 'Speakers (Inclusia Hub 4ch H2)', usbId: '303A:8205', active: true),
  ];

  @override
  Future<PowerSetting?> power(PowerKey key) async => power_[key];
  @override
  Future<bool?> hasLid() async => lid;
  PowerPlans? plans = const PowerPlans(active: PowerPlanIds.highPerformance, activeName: 'High performance', highPerformance: true);
  @override
  Future<PowerPlans?> powerPlans() async => plans;
  @override
  Future<Map<String, String>?> registry(String key) async => reg[key];
  @override
  Future<NotificationState?> notificationState() async => notif;
  @override
  Future<List<DisplayInfo>> displays() async => displays_;
  @override
  Future<List<AudioEndpoint>> audioEndpoints() async => endpoints;
}

class FakeMedia implements MediaProbe {
  final infos = <String, MediaInfo>{};
  var calls = 0;

  @override
  Future<List<MediaInfo>> probe(List<String> paths) async {
    calls++;
    return [for (final p in paths) infos[p] ?? MediaInfo(path: p, error: 'unknown to the fake')];
  }
}

class FakeHasher implements FileHasher {
  final sums = <String, String>{};
  var calls = 0;

  @override
  Future<String> sha256(String path) async {
    calls++;
    return sums[path] ?? 'f' * 64;
  }
}

void main() {
  late Directory dir;
  late FakeSystem sys;
  late FakeMedia media;
  late FakeHasher hasher;
  final sep = Platform.pathSeparator;
  String f(String n) => '${dir.path}$sep$n';
  final now = DateTime.utc(2026, 10, 1, 16); // 19:00 in Athens
  const quad = AudioTrackInfo(id: 1, samplerate: 48000, channelCount: 4, layout: 'quad', codec: 'flac');

  Show show({List<ShowItem>? items, AudioConfig audio = const AudioConfig(channels: 4), ProjectorConfig? projector, Map<String, Object?> extra = const {}}) => Show(
        title: 't',
        extra: extra,
        baseDir: dir.path,
        audio: audio,
        projector: projector ?? const ProjectorConfig(screen: 1),
        kitUrl: Uri.parse('http://127.0.0.1:8810'),
        items: items ??
            const [
              ShowItem(id: 'opening', film: 'opening.mkv', title: 'Opening', startAt: ClockTime(21, 0)),
            ],
      );

  final kitOk = KitView(
    configured: true,
    url: Uri.parse('http://127.0.0.1:8810'),
    online: true,
    state: 'on_air',
    onAir: true,
    broadcasts: const [BroadcastView(index: 1, name: 'Cinema EL', lang: 'ell', air: 'on_air', enabled: true)],
  );

  Future<Map<String, CheckResult>> run(Show s,
      {KitView? kit,
      ClockStatus? clock,
      bool filmLoaded = false,
      List<DateTime>? starts,
      Map<String, ({DateTime at, NamesResult result})> names = const {},
      Set<int> filmOff = const {},
      bool filmPlaying = false}) async {
    final r = await PreShowChecks(system: sys, media: media, hasher: hasher).run(PreShowInput(
      filmPlaying: filmPlaying,
      show: s,
      now: now,
      kit: kit ?? kitOk,
      clock: clock ?? ClockStatus(
          offset: ClockOffset(offset: const Duration(milliseconds: 50), roundTrip: Duration.zero, server: 's', measuredAt: now), checkedAt: now),
      filmLoaded: filmLoaded,
      starts: starts ?? [DateTime.utc(2026, 10, 1, 18)],
      names: names,
      filmOff: filmOff,
    ));
    return {for (final x in r) x.id: x};
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('preshow_test');
    File(f('opening.mkv')).writeAsStringSync('film bytes');
    sys = FakeSystem();
    media = FakeMedia()..infos[f('opening.mkv')] = MediaInfo(path: f('opening.mkv'), fps: 24, audio: const [quad], hasVideo: true);
    hasher = FakeHasher();
  });
  tearDown(() async => dir.delete(recursive: true));

  test('0.56.5 (F18): kit.url "auto" and Inclusia not found yet: "looking for it", not "no Inclusia in this show file"', () async {
    final s = show();
    final auto = Show(title: s.title, baseDir: s.baseDir, audio: s.audio, projector: s.projector, kitAuto: true, items: s.items);
    final r = await run(auto, kit: KitView.notConfigured);
    expect(r['kit']!.detailMsg.code, 'check.kit.looking');
    expect(r['kit']!.detail, 'looking for it on this network (not found yet)');
    final none = await run(Show(title: s.title, baseDir: s.baseDir, audio: s.audio, projector: s.projector, items: s.items), kit: KitView.notConfigured);
    expect(none['kit']!.detailMsg.code, 'check.kit.none', reason: 'a show without Inclusia keeps its words');
  });

  test('0.56.5 (F19): a missing film\'s spoken-subtitles row points at the film, not at Settings', () async {
    addTearDown(SpokenVersions.instance.clear);
    SpokenVersions.instance.set('opening', const SpokenStatus.notReady('probe'));
    var c = (await run(show()))['spoken:opening']!;
    expect((c.status, c.detailMsg.code, c.fixMsg!.code), (CheckStatus.warn, 'check.spoken.not_ready', 'check.spoken.fix'), reason: 'the film is there');
    File(f('opening.mkv')).deleteSync();
    c = (await run(show()))['spoken:opening']!;
    expect((c.status, c.detailMsg.code, c.fixMsg!.code), (CheckStatus.warn, 'check.spoken.film_missing', 'check.spoken.film_missing_fix'));
    expect(c.detail, 'not made: the film is not found (see "Opening: the file")');
    expect(c.fix, isNot(contains('Settings')));
  });

  test('a laptop set up for a show: everything passes (notifications: a warning, Windows cannot say)', () async {
    sys.reg[r'HKCU\Software\Microsoft\Windows\CurrentVersion\PushNotifications'] = {'ToastEnabled': '0'};
    final r = await run(show());
    final notPass = r.values.where((x) => x.status != CheckStatus.pass).map((x) => '${x.id}: ${x.status.name} ${x.detail}');
    expect(notPass, isEmpty);
    expect(r.keys, containsAll(['sleep', 'display_off', 'lid', 'usb_suspend', 'screensaver', 'notifications', 'active_hours', //
      'pending_restart', 'time_zone', 'clock', 'projector', 'refresh', 'hub_card', 'kit', 'film:opening', 'audio:opening']));
    expect(r['projector']!.detail, 'display 1: 1920x1080 at 24 Hz, extended');
    expect(r['hub_card']!.detail, contains('Inclusia Hub 4ch H2'));
    expect(r['hub_card']!.detail, contains('USB ID 303A:8205'));
    expect(r['audio:opening']!.detail, '48000 Hz, quad, 4 ch (flac)');
  });

  group('the power plan (0.12.0, bench round 4)', () {
    test('High performance or Ultimate Performance active: pass', () async {
      var r = await run(show());
      expect(r['power_plan']!.status, CheckStatus.pass);
      expect(r['power_plan']!.detail, 'High performance is active');
      expect(r['power_plan']!.section, CheckSection.laptop);
      expect(r['power_plan']!.fixAction, isNull);
      sys.plans = const PowerPlans(active: PowerPlanIds.ultimate, highPerformance: true, ultimate: true);
      r = await run(show());
      expect(r['power_plan']!.status, CheckStatus.pass);
      expect(r['power_plan']!.detailMsg.args, {'plan': 'Ultimate Performance', 'guid': PowerPlanIds.ultimate});
    });

    test('Balanced with High performance on the laptop (even hidden from the list): a warning with the switch', () async {
      sys.plans = const PowerPlans(active: PowerPlanIds.balanced, activeName: 'Ισορροπημένο', highPerformance: true, ultimate: true);
      final r = (await run(show()))['power_plan']!;
      expect(r.status, CheckStatus.warn);
      expect(r.detail, startsWith('Balanced is active: on Balanced Windows left up to 14 % of the USB audio slots'));
      expect(r.detailMsg.code, 'check.power_plan.other');
      expect(r.fix, contains('no administrator rights needed'));
      expect(r.fix, contains('run the checks again'));
      expect(r.fixAction, 'power_plan:${PowerPlanIds.highPerformance}');
      expect(r.toJson()['fix_action'], r.fixAction);
    });

    test('only Ultimate Performance there: the switch goes to it; an unknown plan by its Windows name', () async {
      sys.plans = const PowerPlans(active: '629394a1-8e30-42a0-a8e8-60d78235849e', activeName: 'Economy', ultimate: true);
      final r = (await run(show()))['power_plan']!;
      expect(r.status, CheckStatus.warn);
      expect(r.detailMsg.args['plan'], 'Economy');
      expect(r.fixAction, 'power_plan:${PowerPlanIds.ultimate}');
    });

    test('no High performance plan (Modern Standby): a warning, the power mode at Best performance, no switch', () async {
      sys.plans = const PowerPlans(active: PowerPlanIds.balanced);
      final r = (await run(show()))['power_plan']!;
      expect(r.status, CheckStatus.warn);
      expect(r.detail, contains('no High performance plan'));
      expect(r.fix, contains('Best performance'));
      expect(r.fixAction, isNull);
    });

    test('not readable: a warning with the way by hand', () async {
      sys.plans = null;
      final r = (await run(show()))['power_plan']!;
      expect(r.status, CheckStatus.warn);
      expect(r.detail, 'the power plan could not be read');
      expect(r.fixAction, isNull);
    });
  });

  group('power', () {

    test('sleep on mains fails with the fix; on battery only warns', () async {
      sys.power_[PowerKey.sleep] = const PowerSetting(1800, 600);
      var r = await run(show());
      expect(r['sleep']!.status, CheckStatus.fail);
      expect(r['sleep']!.detail, 'the laptop sleeps after 30 min on mains');
      expect(r['sleep']!.fix, contains('Power & sleep'));
      sys.power_[PowerKey.sleep] = const PowerSetting(0, 600);
      r = await run(show());
      expect(r['sleep']!.status, CheckStatus.warn);
      expect(r['sleep']!.detail, contains('on battery it sleeps after 10 min'));
      sys.power_[PowerKey.sleep] = const PowerSetting(0, 0);
      sys.power_[PowerKey.hibernate] = const PowerSetting(3600, 0);
      expect((await run(show()))['sleep']!.detail, contains('hibernates after 60 min'));
    });

    test('display off, lid, USB suspend', () async {
      sys.power_[PowerKey.displayOff] = const PowerSetting(600, 300);
      sys.power_[PowerKey.lid] = const PowerSetting(1, 1);
      sys.power_[PowerKey.usbSuspend] = const PowerSetting(1, 1);
      final r = await run(show());
      expect(r['display_off']!.status, CheckStatus.fail);
      expect(r['display_off']!.detail, contains('turn off after 10 min'));
      expect(r['lid']!.status, CheckStatus.fail);
      expect(r['lid']!.detail, 'closing the lid sleeps the laptop (on mains)');
      expect(r['usb_suspend']!.status, CheckStatus.warn);
      expect(r['usb_suspend']!.fix, contains('USB selective suspend setting: Disabled'));
    });

    test('a desktop PC: no lid, info; an unreadable plan: a warning', () async {
      sys.lid = false;
      sys.power_[PowerKey.lid] = const PowerSetting(1, 1); // present in the plan all the same
      sys.power_[PowerKey.sleep] = null;
      final r = await run(show());
      expect(r['lid']!.status, CheckStatus.info);
      expect(r['sleep']!.status, CheckStatus.warn);
    });
  });

  test('screen saver: on fails, named; set by a policy says so', () async {
    sys.reg[r'HKCU\Control Panel\Desktop'] = {'ScreenSaveActive': '1', 'SCRNSAVE.EXE': r'C:\Windows\system32\Bubbles.scr', 'ScreenSaveTimeOut': '900'};
    var r = await run(show());
    expect(r['screensaver']!.status, CheckStatus.fail);
    expect(r['screensaver']!.detail, 'the screen saver Bubbles.scr starts after 15 min without a key press');
    sys.reg[r'HKCU\Control Panel\Desktop'] = {'ScreenSaveActive': '0'};
    sys.reg[r'HKCU\Software\Policies\Microsoft\Windows\Control Panel\Desktop'] = {'ScreenSaveActive': '1', 'SCRNSAVE.EXE': 'scrnsave.scr'};
    r = await run(show());
    expect(r['screensaver']!.detail, contains('policy'));
  });

  test('notifications: on warns; presentation mode or toasts off pass', () async {
    var r = await run(show());
    expect(r['notifications']!.status, CheckStatus.warn);
    expect(r['notifications']!.fix, contains('Focus assist'));
    sys.notif = NotificationState.presentationMode;
    r = await run(show());
    expect(r['notifications']!.status, CheckStatus.pass);
  });

  group('Windows Update', () {
    test('active hours 08-17 do not cover a 21:00 show: a warning with the hours to set', () async {
      sys.reg[r'HKLM\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings'] = {'ActiveHoursStart': '8', 'ActiveHoursEnd': '17'};
      final r = await run(show());
      expect(r['active_hours']!.status, CheckStatus.warn);
      expect(r['active_hours']!.detail, 'the active hours are 08:00-17:00; the show runs 20:15-00:00: Windows may restart for updates during it');
      expect(r['active_hours']!.fix, contains('from 20 to 1'));
    });

    test('hours across midnight cover it; paused updates cover it', () async {
      expect((await run(show()))['active_hours']!.detail, contains('12:00-02:00 cover the show'));
      sys.reg[r'HKLM\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings'] = {
        'ActiveHoursStart': '8', 'ActiveHoursEnd': '17', 'PauseUpdatesExpiryTime': '2026-10-08T08:00:00Z', //
      };
      final r = await run(show());
      expect(r['active_hours']!.status, CheckStatus.pass);
      expect(r['active_hours']!.detail, contains('paused until Thu 8 Oct 2026'));
    });

    test('no timed starts: the next 4 hours', () async {
      sys.reg[r'HKLM\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings'] = {'ActiveHoursStart': '8', 'ActiveHoursEnd': '20'};
      final r = await run(show(), starts: const []);
      expect(r['active_hours']!.status, CheckStatus.warn);
      expect(r['active_hours']!.detail, contains('19:00-23:00 (the next 4 hours'));
    });

    test('a pending restart fails', () async {
      sys.reg[r'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired'] = {};
      final r = await run(show());
      expect(r['pending_restart']!.status, CheckStatus.fail);
      expect(r['pending_restart']!.fix, contains('Restart the laptop now'));
    });
  });

  test('time zone and clock', () async {
    sys.localOffset = Duration.zero;
    final r = await run(show(), clock: ClockStatus(error: 'no answer', checkedAt: now));
    expect(r['time_zone']!.status, CheckStatus.warn);
    expect(r['time_zone']!.detail, startsWith('the laptop is on UTC+0, Athens is on UTC+3'));
    expect(r['clock']!.status, CheckStatus.warn);
    expect(r['clock']!.fix, contains('Sync now'));
  });

  group('projector', () {
    test('one display: not connected or duplicated', () async {
      sys.displays_ = [sys.displays_.first];
      final r = await run(show());
      expect(r['projector']!.status, CheckStatus.fail);
      expect(r['projector']!.fix, contains('Win+P > Extend'));
      expect(r.containsKey('refresh'), isFalse);
    });

    test('the projector as the main display warns; a screen number too high fails', () async {
      var r = await run(show(projector: const ProjectorConfig(screen: 0)));
      expect(r['projector']!.status, CheckStatus.warn);
      expect(r['projector']!.detail, contains('is the main display'));
      r = await run(show(projector: const ProjectorConfig(screen: 3)));
      expect(r['projector']!.status, CheckStatus.fail);
      expect(r['projector']!.detail, 'the show file says display 3, Windows has 2 (0 to 1)');
    });

    test('a rehearsal window: info', () async {
      final r = await run(show(projector: const ProjectorConfig(fullscreen: false)));
      expect(r['projector']!.status, CheckStatus.info);
    });

    test('refresh rate: 60 Hz judders 24 fps; 24, 48, 23.976 at 23 Hz and 25 at 50 Hz suit', () async {
      // (0.57.3 Q2: with the rate per film, the default, the player switches before each film: here it is off)
      Future<CheckResult> at(int hz, double fps, {bool perFilm = false}) async {
        sys.displays_ = [sys.displays_[0], DisplayInfo(index: 1, device: 'D2', left: 1920, top: 0, right: 3840, bottom: 1080, primary: false, modeWidth: 1920, modeHeight: 1080, refreshHz: hz)];
        media.infos[f('opening.mkv')] = MediaInfo(path: f('opening.mkv'), fps: fps, audio: const [quad], hasVideo: true);
        return (await run(show(extra: perFilm ? const {} : const {displayRateKey: 'off'})))['refresh']!;
      }

      final bad = await at(60, 24);
      expect(bad.status, CheckStatus.warn);
      expect(bad.detail, 'display 1 runs at 60 Hz: Opening (24 fps) would judder (frames shown unevenly)');
      expect(bad.fix, contains('24 fps: 24 Hz'));
      expect((await at(48, 24)).status, CheckStatus.pass);
      expect((await at(23, 23.976)).status, CheckStatus.pass);
      expect((await at(50, 25)).status, CheckStatus.pass);
      expect((await at(24, 25)).status, CheckStatus.warn);
      // 0.57.3 (Q2): per film, a rate that does not suit is said, not a warning
      final per = await at(60, 24, perFilm: true);
      expect(per.status, CheckStatus.info);
      expect(per.detail, contains("switches it to the film's rate (24 fps)"));
      expect((await at(50, 25, perFilm: true)).status, CheckStatus.pass);
    });

    test('0.39.0: Windows HDR on for an SDR projector warns; off for an HDR one warns; matching or unknown: no line', () async {
      Future<CheckResult?> at(bool? on, {bool hdr = false}) async {
        sys.displays_ = [sys.displays_[0], DisplayInfo(index: 1, device: 'D2', left: 1920, top: 0, right: 3840, bottom: 1080, primary: false, modeWidth: 1920, modeHeight: 1080, refreshHz: 24, hdr: on)];
        return (await run(show(projector: ProjectorConfig(screen: 1, extra: {if (hdr) 'hdr': true}))))['windows_hdr'];
      }

      final on = (await at(true))!;
      expect([on.status, on.detail], [CheckStatus.warn, 'Windows HDR is on for display 1, the projector is SDR: the picture looks washed out']);
      expect(on.fix, contains('"Use HDR" off'));
      final off = (await at(false, hdr: true))!;
      expect(off.status, CheckStatus.warn);
      expect(off.fix, contains('"Use HDR" on'));
      expect(await at(false), isNull);
      expect(await at(true, hdr: true), isNull);
      expect(await at(null), isNull);
    });
  });

  group('sound', () {
    test('the hub card: found by USB ID; the 8ch card for a 4ch show fails; none fails', () async {
      sys.endpoints = const [
        AudioEndpoint(id: 'wasapi/{e6c574af-2bdc-4001-855b-6429f0db4d83}', name: 'Speakers (Auracast Hub 8ch)', usbId: '303A:8202', active: true),
      ];
      var r = await run(show());
      expect(r['hub_card']!.status, CheckStatus.fail);
      expect(r['hub_card']!.detail, contains('the show needs the 4-channel card'));
      r = await run(show(audio: const AudioConfig(channels: 8)));
      expect(r['hub_card']!.status, CheckStatus.pass);
      sys.endpoints = const [AudioEndpoint(id: 'wasapi/{1}', name: 'Speakers (Realtek)', active: true)];
      r = await run(show());
      expect(r['hub_card']!.status, CheckStatus.fail);
      expect(r['hub_card']!.detail, contains('not connected'));
      expect(r['hub_card']!.fix, contains('same USB port'));
    });

    test('audio.device set: connected and a hub card passes; unplugged fails; rehearsal is info', () async {
      var r = await run(show(audio: const AudioConfig(channels: 4, device: 'wasapi/{22222222-2222-2222-2222-222222222222}')));
      expect(r['hub_card']!.status, CheckStatus.pass);
      r = await run(show(audio: const AudioConfig(channels: 4, device: 'wasapi/{99999999-9999-9999-9999-999999999999}')));
      expect(r['hub_card']!.status, CheckStatus.fail);
      r = await run(show(audio: const AudioConfig(output: AudioOutput.none)));
      expect(r['hub_card']!.status, CheckStatus.info);
    });

    test("0.42.1: a laptop output warns that Inclusia and the audience get no sound; unplugged it says so", () async {
      sys.endpoints = const [AudioEndpoint(id: 'wasapi/{hp}', name: 'Headphones (Realtek)', active: true)];
      var r = await run(show(audio: const AudioConfig(output: AudioOutput.laptop, device: 'wasapi/{hp}')));
      expect(r['hub_card']!.status, CheckStatus.warn);
      expect(r['hub_card']!.detail, "the sound plays on the laptop's Headphones (Realtek) (rehearsal): Inclusia and the audience get none");
      expect(r['hub_card']!.fix, contains("Inclusia's card"));
      r = await run(show(audio: const AudioConfig(output: AudioOutput.laptop)));
      expect(r['hub_card']!.status, CheckStatus.warn);
      expect(r['hub_card']!.detail, contains('not connected'));
    });

    test('the kit: offline fails, SETUP fails, a broadcast in error warns, no kit is info', () async {
      var r = await run(show(), kit: KitView(configured: true, url: Uri.parse('http://10.0.0.5'), error: 'connection refused'));
      expect(r['kit']!.status, CheckStatus.fail);
      expect(r['kit']!.detail, 'Inclusia does not answer at http://10.0.0.5: connection refused');
      r = await run(show(), kit: KitView(configured: true, url: kitOk.url, online: true, state: 'setup'));
      expect(r['kit']!.status, CheckStatus.fail);
      expect(r['kit']!.fix, contains('START'));
      r = await run(show(),
          kit: KitView(configured: true, url: kitOk.url, online: true, state: 'on_air', onAir: true, broadcasts: const [
            BroadcastView(index: 1, name: 'Cinema EL', lang: 'ell', air: 'on_air', enabled: true),
            BroadcastView(index: 2, name: 'Cinema INT', lang: 'eng', air: 'error', enabled: true),
          ]));
      expect(r['kit']!.status, CheckStatus.warn);
      expect(r['kit']!.detail, contains('Cinema INT (error)'));
      r = await run(show(), kit: KitView.notConfigured);
      expect(r['kit']!.status, CheckStatus.info);
    });
  });

  group('films', () {
    test('missing, another size, another checksum: fail; the right checksum: pass', () async {
      final size = File(f('opening.mkv')).lengthSync();
      var r = await run(show(items: const [ShowItem(id: 'x', film: 'nope.mkv')]));
      expect(r['film:x']!.status, CheckStatus.fail);
      expect(r['film:x']!.detail, startsWith('not found:'));
      r = await run(show(items: const [ShowItem(id: 'opening', film: 'opening.mkv', size: 99)]));
      expect(r['film:opening']!.status, CheckStatus.fail);
      expect(r['film:opening']!.detail, contains('another or an incomplete copy'));
      final sum = 'a' * 64;
      r = await run(show(items: [ShowItem(id: 'opening', film: 'opening.mkv', size: size, sha256: sum)]));
      expect(r['film:opening']!.status, CheckStatus.fail);
      expect(r['film:opening']!.detail, contains('checksum differs'));
      hasher.sums[f('opening.mkv')] = sum;
      r = await run(show(items: [ShowItem(id: 'opening', film: 'opening.mkv', size: size, sha256: sum)]));
      expect(r['film:opening']!.status, CheckStatus.pass);
      expect(r['film:opening']!.detail, contains('the checksum as in the show file'));
    });

    test('0.39.0: the picture from the film metadata: HDR10 tone-mapped, Dolby Vision 5 fails, interlaced deinterlaced', () async {
      Future<CheckResult?> pic(FilmTags tags, {bool hdr = false}) async {
        final rec = FilmMetaRecord.build(film: f('opening.mkv'), tags: tags, name: const FilmName(title: 'opening', how: 'plain'));
        final it = ShowItem(id: 'opening', film: 'opening.mkv', title: 'Opening', extra: {filmMetaKey: rec.toJson()});
        return (await run(show(items: [it], projector: ProjectorConfig(screen: 1, extra: {if (hdr) 'hdr': true}))))['picture:opening'];
      }

      expect(await pic(const FilmTags()), isNull, reason: 'progressive SDR: nothing to say');
      expect((await run(show()))['picture:opening'], isNull, reason: 'no metadata read yet');
      var r = (await pic(const FilmTags(hdr: FilmHdr(kind: HdrKind.hdr10))))!;
      expect([r.status, r.detail], [CheckStatus.pass, 'HDR10, tone-mapped to SDR for the projector']);
      r = (await pic(const FilmTags(hdr: FilmHdr(kind: HdrKind.hlg)), hdr: true))!;
      expect(r.detail, 'HLG, sent as HDR to the projector');
      r = (await pic(const FilmTags(hdr: FilmHdr(kind: HdrKind.dolbyVision, dvProfile: 5, dvCompatibility: 0))))!;
      expect(r.status, CheckStatus.fail);
      expect(r.detail, contains('Dolby Vision profile 5 without an HDR10 or SDR base'));
      expect(r.fix, contains('prepare_film.ps1'));
      r = (await pic(const FilmTags(hdr: FilmHdr(kind: HdrKind.dolbyVision, dvProfile: 8, dvCompatibility: 1))))!;
      expect(r.status, CheckStatus.pass, reason: 'profile 8.1 has an HDR10 base');
      r = (await pic(const FilmTags(interlaced: true, fieldOrder: 'tt')))!;
      expect(r.detail, 'interlaced: mpv deinterlaces it');
    });

    test('while a film is loaded the checksums and formats wait (no disk reads that compete)', () async {
      final size = File(f('opening.mkv')).lengthSync();
      final r = await run(show(items: [ShowItem(id: 'opening', film: 'opening.mkv', size: size, sha256: 'a' * 64)]), filmLoaded: true);
      expect(r['film:opening']!.status, CheckStatus.info);
      expect(r['audio:opening']!.status, CheckStatus.info);
      expect(hasher.calls, 0);
      expect(media.calls, 0);
    });

    test('the sound of a film: 44.1 kHz, wrong channel count, a PCM 4.0 layout, no track: fail', () async {
      Future<CheckResult> withTrack(AudioTrackInfo t, {int aid = 1}) async {
        media.infos[f('opening.mkv')] = MediaInfo(path: f('opening.mkv'), audio: [t]);
        return (await run(show(items: [ShowItem(id: 'opening', film: 'opening.mkv', aid: aid)])))['audio:opening']!;
      }

      expect((await withTrack(const AudioTrackInfo(id: 1, samplerate: 44100, channelCount: 4, layout: 'quad'))).detail, '44100 Hz, not 48000');
      expect((await withTrack(const AudioTrackInfo(id: 1, samplerate: 48000, channelCount: 2, layout: 'stereo'))).detail,
          '2 channels, not 4');
      final pcm = await withTrack(const AudioTrackInfo(id: 1, samplerate: 48000, channelCount: 4, layout: '4.0', codec: 'pcm_s16le'));
      expect(pcm.status, CheckStatus.fail);
      expect(pcm.detail, contains('layout as 4.0, not quad'));
      expect(pcm.fix, contains('prepare_film.ps1'));
      expect((await withTrack(quad, aid: 2)).detail, contains('no audio track 2'));
      media.infos[f('opening.mkv')] = MediaInfo(path: f('opening.mkv'), error: 'unrecognized file format');
      expect((await run(show()))['audio:opening']!.detail, contains('cannot open it'));
    });

    test('0.54.1 (P25): a 16-channel track mpv reads as unknown16 passes on the 16-channel card (the engine relabels it); other layouts fail', () async {
      Future<CheckResult> withTrack(AudioTrackInfo t, {int channels = 16}) async {
        media.infos[f('opening.mkv')] = MediaInfo(path: f('opening.mkv'), audio: [t]);
        return (await run(show(audio: AudioConfig(channels: channels), items: [const ShowItem(id: 'opening', film: 'opening.mkv')])))[
            'audio:opening']!;
      }

      final none = await withTrack(const AudioTrackInfo(id: 1, samplerate: 48000, channelCount: 16, layout: 'unknown16', codec: 'pcm_s24le'));
      expect(none.status, CheckStatus.pass);
      expect(none.detailMsg.code, 'check.audio.ok');
      final named = await withTrack(AudioTrackInfo(id: 1, samplerate: 48000, channelCount: 16, layout: layout16, codec: 'wavpack'));
      expect(named.status, CheckStatus.pass);
      final other = await withTrack(const AudioTrackInfo(id: 1, samplerate: 48000, channelCount: 16, layout: 'hexadecagonal', codec: 'wavpack'));
      expect(other.status, CheckStatus.fail);
      expect(other.detailMsg.code, 'check.audio.wrong');
      expect(other.detail, contains('layout as hexadecagonal, not $layout16'));
      // unknown16 at the wrong rate still fails (for the rate only); an 8-channel unknown layout still fails
      final rate = await withTrack(const AudioTrackInfo(id: 1, samplerate: 44100, channelCount: 16, layout: 'unknown16'));
      expect([rate.status, rate.detail], [CheckStatus.fail, '44100 Hz, not 48000']);
      final eight = await withTrack(const AudioTrackInfo(id: 1, samplerate: 48000, channelCount: 8, layout: 'unknown8'), channels: 8);
      expect(eight.status, CheckStatus.fail);
      expect(eight.detail, contains('layout as unknown8, not 7.1'));
    });

    test('0.42.2 (P12k): a delivery file played live: a mapped 44.1 kHz track warns (mpv resamples it), 48 kHz passes', () async {
      // the live mapping of tracks 1 and 2 on the quad card; track 3 (not mapped) at 32 kHz is not the show's concern;
      // track 4 is an audio file next to the film (not in the probe)
      final rec = {
        'confirmed': true,
        'play': 'live',
        'live': {
          'lavfi_complex': '[aid1]aresample=48000,pan=mono|c0=c0[a1];[aid2]aresample=48000,pan=mono|c0=c0[a2];'
              '[aid4]aresample=48000[a4];[a1][a2][a4]amerge=inputs=3[ao]',
          'usb_layout': 'mono4',
          'audio_channels': 'quad',
          'versions': 3,
        },
      };
      Future<CheckResult> withTracks(List<AudioTrackInfo> ts) async {
        media.infos[f('opening.mkv')] = MediaInfo(path: f('opening.mkv'), audio: ts);
        return (await run(show(items: [ShowItem(id: 'opening', film: 'opening.mkv', extra: {'film_tracks': rec})])))['audio:opening']!;
      }

      var r = await withTracks(const [
        AudioTrackInfo(id: 1, samplerate: 48000, channelCount: 6, layout: '5.1', codec: 'eac3'),
        AudioTrackInfo(id: 2, samplerate: 44100, channelCount: 2, layout: 'stereo', codec: 'aac'),
        AudioTrackInfo(id: 3, samplerate: 32000, channelCount: 2, layout: 'stereo', codec: 'aac'),
      ]);
      expect(r.status, CheckStatus.warn);
      expect(r.detail,
          'the live mapping plays track 2 (aac, 2 ch) at 44100 Hz, not 48000 Hz: mpv resamples it while the film plays; '
          'track(s) 4 not in the film (audio files): not read here');
      expect(r.fix, contains('prepare_film.ps1 -Auto'));
      expect(r.fix, contains('FLAC 48 kHz'));
      expect(r.detailMsg.code, 'check.audio.live_rate');
      expect((r.detailMsg.args['tracks']! as List).single, {'aid': 2, 'rate': 44100, 'channels': 2, 'codec': 'aac'});
      r = await withTracks(const [
        AudioTrackInfo(id: 1, samplerate: 48000, channelCount: 6, layout: '5.1', codec: 'eac3'),
        AudioTrackInfo(id: 2, samplerate: 48000, channelCount: 2, layout: 'stereo', codec: 'aac'),
      ]);
      expect(r.status, CheckStatus.pass, reason: 'channels and layouts are the live graph\'s own');
      expect(r.detail, 'the live mapping: track(s) 1, 2 at 48000 Hz; track(s) 4 not in the film (audio files): not read here');

      // 0.52.1 (P19), rules 1.12: the tracks.json next to the film names each audio file's rate (audio_files_info);
      // mpv numbers the file's track after the film's (here 3 + 1 = aid 4)
      void tracksJson(List<Map<String, Object?>> info) => File(f('opening.tracks.json')).writeAsStringSync(jsonEncode({
            'schema': 'inclusia.film-tracks/1',
            'live': {'lavfi_complex': (rec['live']! as Map)['lavfi_complex'], 'audio_files': [for (final x in info) x['file']], 'audio_files_info': info},
          }));
      const three = [
        AudioTrackInfo(id: 1, samplerate: 48000, channelCount: 6, layout: '5.1', codec: 'eac3'),
        AudioTrackInfo(id: 2, samplerate: 48000, channelCount: 2, layout: 'stereo', codec: 'aac'),
        AudioTrackInfo(id: 3, samplerate: 32000, channelCount: 2, layout: 'stereo', codec: 'aac'),
      ];
      tracksJson([
        {'file': r'D:\films\AD.wav', 'sample_rate': 44100, 'channels': 1, 'rate_ok': false},
      ]);
      r = await withTracks(three);
      expect(r.status, CheckStatus.warn);
      expect(r.detail,
          'the live mapping plays the audio file AD.wav (1 ch) at 44100 Hz, not 48000 Hz: mpv resamples it while the film plays');
      expect(r.fix,
          r'Before the show: make a remux with tools\media\prepare_film.ps1 -Auto -To48k (only the tracks that are not 48 kHz are '
          'coded again, to FLAC 24-bit 48 kHz; the rest is copied), or ask for a FLAC 48 kHz track of that version (media), so mpv '
          'passes the sound untouched.');
      expect((r.detailMsg.args['tracks']! as List).single, {'aid': 4, 'rate': 44100, 'channels': 1, 'codec': null, 'file': 'AD.wav'});
      tracksJson([
        {'file': r'D:\films\AD.flac', 'sample_rate': 48000, 'channels': 1, 'rate_ok': true},
      ]);
      r = await withTracks(three);
      expect((r.status, r.detail), (CheckStatus.pass, 'the live mapping: track(s) 1, 2, 4 at 48000 Hz'));
      tracksJson([
        {'file': r'D:\films\AD.wav', 'sample_rate': null, 'channels': null, 'rate_ok': null},
      ]);
      r = await withTracks(three);
      expect(r.detail, 'the live mapping: track(s) 1, 2 at 48000 Hz; track(s) 4 not in the film (audio files): not read here',
          reason: 'an unknown rate stays unread');
      File(f('opening.tracks.json')).writeAsStringSync('{"schema": "something else"}');
      r = await withTracks(three);
      expect(r.status, CheckStatus.pass, reason: 'a tracks.json that is not one is no audio_files_info');
      File(f('opening.tracks.json')).deleteSync();
    });

    test('subtitles: UTF-8 (with a BOM) passes; Windows-1253 fails; missing fails', () async {
      File(f('el.srt')).writeAsBytesSync([0xEF, 0xBB, 0xBF, ...'1\n00:00:01,000 --> 00:00:02,000\nΚαλησπέρα\n'.codeUnits.expand((c) => c < 128 ? [c] : [0xCE, 0x9A])]);
      File(f('el1253.srt')).writeAsBytesSync([0x31, 0x0A, 0xCA, 0xE1, 0xEB, 0xE7]); // "Καλη" in Windows-1253
      var r = await run(show(items: const [ShowItem(id: 'opening', film: 'opening.mkv', subtitles: ['el.srt'])]));
      expect(r['subs:opening']!.status, CheckStatus.pass);
      r = await run(show(items: const [ShowItem(id: 'opening', film: 'opening.mkv', subtitles: ['el.srt', 'el1253.srt', 'en.srt'])]));
      expect(r['subs:opening']!.status, CheckStatus.fail);
      expect(r['subs:opening']!.detail, 'el1253.srt: not UTF-8 (probably Windows-1253 or ISO-8859-7: Greek letters would show wrong); en.srt: not found');
    });

    test('subtitles within the Greek norms (P3): a warning naming the subtitles, for the files shown', () async {
      File(f('ok.srt')).writeAsStringSync('1\n00:00:01,000 --> 00:00:02,000\nΚαλησπέρα\nσας\n');
      File(f('long.srt')).writeAsStringSync('1\n00:00:01,000 --> 00:00:02,000\n${'α' * 43}\n\n'
          '2\n00:00:03,000 --> 00:00:04,000\na\nb\nc\n');
      var r = await run(show(items: const [ShowItem(id: 'opening', film: 'opening.mkv', subtitles: ['ok.srt'])]));
      expect(r['subnorms:opening']!.status, CheckStatus.pass);
      expect(r['subnorms:opening']!.detail, '1 subtitles in 1 file(s): at most 42 characters a line and 2 lines');
      r = await run(show(items: const [
        ShowItem(id: 'opening', film: 'opening.mkv', subtitles: ['ok.srt', 'long.srt'], subTop: SubTrack(file: 1)),
      ]));
      final w = r['subnorms:opening']!;
      expect(w.status, CheckStatus.warn);
      expect(w.detail, 'long.srt: 2 of 2 subtitles break the norms (42 characters a line, 2 lines): '
          '#1 a line of 43 characters, #2 3 lines');
      // A file in the list but not shown on either track is not checked.
      r = await run(show(items: const [ShowItem(id: 'opening', film: 'opening.mkv', subtitles: ['ok.srt', 'long.srt'])]));
      expect(r['subnorms:opening']!.status, CheckStatus.pass);
      r = await run(show(items: const [ShowItem(id: 'opening', film: 'opening.mkv')]));
      expect(r.containsKey('subnorms:opening'), isFalse);
    });

    test('--fill-checksums writes the size and the sha256 of every film that exists', () async {
      hasher.sums[f('opening.mkv')] = 'b' * 64;
      final s = await fillChecksums(show(items: const [ShowItem(id: 'opening', film: 'opening.mkv'), ShowItem(id: 'x', film: 'nope.mkv')]), hasher);
      expect(s.items[0].size, File(f('opening.mkv')).lengthSync());
      expect(s.items[0].sha256, 'b' * 64);
      expect(s.items[1].sha256, isNull);
    });
  });

  test('macOS and Linux: clear stubs for P5, the shared checks still run', () async {
    sys.os = 'macos';
    final r = await run(show());
    expect(r['mac_awake']!.status, CheckStatus.info);
    expect(r['mac_awake']!.detail, contains('caffeinate -dims'));
    expect(r.containsKey('sleep'), isFalse);
    expect(r['kit']!.status, CheckStatus.pass);
    expect(r['film:opening']!.status, CheckStatus.pass);
    // 0.56.5 (F19): no command-line hint for operators
    expect(r['film:opening']!.detail, endsWith('; no checksum to compare'));
    expect(r['film:opening']!.detail, isNot(contains('--fill-checksums')));
    sys.os = 'linux';
    expect((await run(show()))['linux_awake']!.detail, contains('systemd-inhibit'));
  });

  test('the hasher: SHA-256 of a file, remembered by size and time', () async {
    File(f('abc.bin')).writeAsStringSync('abc');
    final h = CachedFileHasher(cacheFile: f('checksums.json'));
    expect(await h.sha256(f('abc.bin')), 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
    final cache = File(f('checksums.json')).readAsStringSync();
    File(f('checksums.json')).writeAsStringSync(cache.replaceAll('ba7816bf', '00000000'));
    expect(await CachedFileHasher(cacheFile: f('checksums.json')).sha256(f('abc.bin')), startsWith('00000000'),
        reason: 'an unchanged file is not read again');
  });

  test('summary counts', () {
    final s = CheckSummary(const [
      CheckResult(id: 'a', section: CheckSection.laptop, title: 'a', status: CheckStatus.fail, detail: ''),
      CheckResult(id: 'b', section: CheckSection.laptop, title: 'b', status: CheckStatus.warn, detail: ''),
      CheckResult(id: 'c', section: CheckSection.laptop, title: 'c', status: CheckStatus.pass, detail: ''),
    ]);
    expect([s.fail, s.warn, s.pass, s.info], [1, 1, 1, 0]);
  });

  test('the cues (P4): what they do, the kinds this player cannot fire, targets given by name', () async {
    final parsed = ShowFile.parse('''{"format": "ecoframes-show", "version": 1,
      "cue_targets": {"desk": {"address": "192.168.1.50", "port": 8000}, "booth": {"address": "lights.local", "port": 9000}},
      "items": [{"id": "opening", "film": "opening.mkv", "start_at": "21:00", "cues": [
        {"at": "start-5:00", "prompt": "Doors close"},
        {"at": "start", "osc": {"target": "desk", "path": "/house/down"}},
        {"at": "end", "osc": {"target": "booth", "path": "/house/up"}},
        {"at": "end", "artnet": {"universe": 1}}]}]}''');
    final r = await run(show(items: parsed.items).copyWith(cueTargets: parsed.cueTargets));
    expect(r['cues']!.status, CheckStatus.info);
    expect(r['cues']!.detail, '2 OSC messages to desk (192.168.1.50:8000), booth (lights.local:9000), 1 prompt for the operator');
    expect(r['cues:unsupported']!.status, CheckStatus.warn);
    expect(r['cues:unsupported']!.detail, contains('1 cue of the kind "artnet"'));
    expect(r['cues:names']!.detail, startsWith('booth: given by name'));
    expect((await run(show())).containsKey('cues'), isFalse, reason: 'no cues: no line');
  });
  test('every result carries messages with codes (check.*), their English as the strings, values JSON-friendly', () async {
    final progress = <Msg>[];
    final english = <String>[];
    Future<List<CheckResult>> all(Show s) => PreShowChecks(system: sys, media: media, hasher: hasher).run(
        PreShowInput(show: s, now: now, kit: kitOk, starts: [DateTime.utc(2026, 10, 1, 18)]),
        progress: english.add,
        progressMsg: progress.add);
    void expectCoded(List<CheckResult> r) {
      for (final x in r) {
        for (final (m, text) in [(x.titleMsg, x.title), (x.detailMsg, x.detail), (x.fixMsg, x.fix)]) {
          if (m == null) {
            expect(text, isNull, reason: x.id);
            continue;
          }
          expect(m.code, startsWith('check.'), reason: '${x.id}: ${m.en}');
          expect(m.code, isNot('check.text'), reason: x.id);
          expect(m.en, text, reason: x.id);
        }
        expect(() => jsonEncode(x.toJson()), returnsNormally, reason: x.id);
        expect(x.toJson()['code'], x.detailMsg.code);
      }
    }

    // A laptop with problems everywhere, so the warn and fail paths run too.
    sys.power_[PowerKey.sleep] = const PowerSetting(1800, 600);
    sys.power_[PowerKey.lid] = const PowerSetting(1, 1);
    sys.reg[r'HKCU\Control Panel\Desktop'] = {'ScreenSaveActive': '1', 'SCRNSAVE.EXE': 'Bubbles.scr', 'ScreenSaveTimeOut': '900'};
    sys.endpoints = const [AudioEndpoint(id: 'wasapi/{1}', name: 'Speakers (Realtek)', active: true)];
    final r = await all(show(items: const [
      ShowItem(id: 'opening', film: 'opening.mkv', title: 'Opening', startAt: ClockTime(21, 0)),
      ShowItem(id: 'gone', film: 'gone.mkv', subtitles: ['gone.srt']),
    ]));
    expectCoded(r);
    expect(r.firstWhere((x) => x.id == 'sleep').detailMsg.args, {'sleep_s': 1800, 'hibernate_s': null});
    expect(r.firstWhere((x) => x.id == 'hub_card').detailMsg.code, 'check.hub_search.none');
    expect(r.firstWhere((x) => x.id == 'film:gone').detailMsg.code, 'check.film.missing');
    expect([for (final m in progress) m.en], english);
    expect(progress.first.code, 'check.progress.laptop');
    expect(progress.last.code, 'check.progress.done');
    expect(progress.where((m) => m.code == 'check.progress.film').map((m) => m.args['n']), [1, 2]);
    sys.os = 'macos';
    expectCoded(await all(show()));
    sys.os = 'linux';
    expectCoded(await all(show()));
  });

  test('the hub card search says why in a message', () {
    const hub4 = AudioEndpoint(id: 'a', name: 'Speakers (Auracast Hub 4ch)', usbId: '303A:8201', active: true);
    const hub8 = AudioEndpoint(id: 'b', name: 'Speakers (Auracast Hub 8ch)', usbId: '303A:8202', active: true);
    expect(findHubCard(const [hub4], 4).problemMsg, isNull);
    expect(findHubCard(const [hub4], 4).howArgs['how_kind'], 'usb_id');
    final wrong = findHubCard(const [hub8], 4);
    expect(wrong.problemMsg!.code, 'check.hub_search.wrong');
    expect(wrong.problem, wrong.problemMsg!.en);
    expect(findHubCard(const [hub4, AudioEndpoint(id: 'c', name: 'Auracast Hub 4ch', usbId: '303A:8201', active: true)], 4)
        .problemMsg!.code, 'check.hub_search.many');
    expect(findHubCard(const [], 4).problemMsg!.args['outputs'], isEmpty);
  });

  group('the card under both names (P11k: "Inclusia Hub ..." after p4-usb/card-name, "Auracast Hub ..." unflashed)', () {
    HubCard? card(AudioEndpoint e) => hubCardOf(e)?.card;
    String? kind(AudioEndpoint e) => hubCardOf(e)?.howKind;

    test('by the USB ID first, whatever the name; the name as the device says it when it is that model', () {
      for (final (pid, model) in [('8201', 'Hub 4ch'), ('8202', 'Hub 8ch'), ('8204', 'Hub 8ch W'), ('8205', 'Hub 4ch H2'), ('8206', 'Hub 16ch')]) {
        expect(hubCards[pid]!.name, 'Inclusia $model');
        for (final brand in ['Inclusia', 'Auracast']) {
          final e = AudioEndpoint(id: 'x', name: 'Speakers ($brand $model)', usbId: '303A:$pid', active: true);
          expect(kind(e), 'usb_id');
          expect(card(e)!.name, '$brand $model', reason: 'an unflashed kit keeps its old name on the screen');
          expect(card(e)!.channels, hubCards[pid]!.channels);
          expect(card(e)!.wide, hubCards[pid]!.wide);
        }
      }
      // A renamed output: the USB ID's model.
      expect(card(const AudioEndpoint(id: 'x', name: 'Cinema', usbId: '303A:8202', active: true))!.name, 'Inclusia Hub 8ch');
      // Another model's name on this USB ID: the USB ID wins.
      expect(card(const AudioEndpoint(id: 'x', name: 'Speakers (Auracast Hub 8ch)', usbId: '303A:8201', active: true))!.name,
          'Inclusia Hub 4ch');
    });

    test('no USB ID readable: the Windows name, either brand, every model', () {
      for (final brand in ['Inclusia', 'Auracast']) {
        final four = AudioEndpoint(id: 'a', name: 'Speakers ($brand Hub 4ch)', active: true);
        final eight = AudioEndpoint(id: 'b', name: 'Speakers ($brand Hub 8ch)', active: true);
        final wide = AudioEndpoint(id: 'c', name: 'Speakers ($brand Hub 8ch W)', active: true);
        final h2 = AudioEndpoint(id: 'd', name: 'Lautsprecher (${brand.toLowerCase()} hub 4ch h2)', active: true);
        expect(kind(four), 'windows_name');
        expect((card(four)!.name, card(four)!.channels), ('$brand Hub 4ch', 4));
        expect((card(eight)!.name, card(eight)!.channels, card(eight)!.wide), ('$brand Hub 8ch', 8, false));
        expect((card(wide)!.channels, card(wide)!.wide), (8, true));
        expect(card(h2)!.name, '$brand Hub 4ch H2');
        final found = findHubCard([eight], 8);
        expect(found.endpoint, eight);
        expect(found.howArgs['how_kind'], 'windows_name');
        expect(findHubCard([wide], 8).problemMsg!.code, 'check.hub_search.wrong', reason: 'the W build is not a show card');
      }
    });

    test('an unknown USB ID of the vendor: the USB name, either brand', () {
      for (final brand in ['Inclusia', 'Auracast']) {
        final e = AudioEndpoint(id: 'a', name: 'Speakers', usbId: '303A:8299', usbName: '$brand Hub 8ch', active: true);
        expect(kind(e), 'usb_name');
        expect(card(e)!.name, '$brand Hub 8ch');
      }
    });

    test('a name with either brand that is no known card: said so; never a laptop output for the previews', () {
      for (final brand in ['Inclusia', 'Auracast']) {
        final e = AudioEndpoint(id: 'a', name: 'Speakers ($brand Hub 2ch)', active: true);
        final s = findHubCard([e], 4);
        expect(s.problemMsg!.code, 'check.hub_search.unknown');
        expect(s.problemMsg!.args['name'], 'Speakers ($brand Hub 2ch)');
        const sp = AudioEndpoint(id: 'b', name: 'Speakers (Realtek)', active: true);
        expect(laptopOutputChoices([sp, e]).map((o) => o.id), ['b']);
        expect(laptopOutputChoices([sp, AudioEndpoint(id: 'c', name: 'Output', usbName: '$brand Hub 4ch', active: true)]).map((o) => o.id),
            ['b']);
      }
    });
  });

  group('the film\'s own subtitle tracks (P10)', () {
    const ell = FilmSubTrack(id: 1, index: 0, lang: 'ell', title: 'Ελληνικά', codec: 'subrip');
    const eng = FilmSubTrack(id: 2, index: 1, lang: 'eng', codec: 'hdmv_pgs_subtitle');
    const fra = FilmSubTrack(id: 3, index: 2, lang: 'fra', codec: 'subrip', forced: true);

    void film(List<FilmSubTrack> subs) => media.infos[f('opening.mkv')] =
        MediaInfo(path: f('opening.mkv'), fps: 24, audio: const [quad], subs: subs, hasVideo: true);
    Show withTracks({SubTrack? bottom, SubTrack top = SubTrack.none, List<String> files = const []}) => show(items: [
          ShowItem(id: 'opening', film: 'opening.mkv', title: 'Opening', subtitles: files, subBottom: bottom, subTop: top),
        ]);

    test('chosen and still there: pass, the picture-based one noted', () async {
      film(const [ell, eng, fra]);
      final r = await run(withTracks(bottom: SubTrack(embedded: EmbeddedSub.of(ell)), top: SubTrack(embedded: EmbeddedSub.of(eng))));
      final c = r['filmsubs:opening']!;
      expect(c.status, CheckStatus.pass);
      expect(c.title, 'Opening: the film\'s subtitle tracks');
      expect(c.detail, 'bottom: #1 ell "Ελληνικά" (SubRip), in the show\'s bottom look; '
          'top: #2 eng (PGS, picture), a picture: shown as authored');
      expect(c.detailMsg.code, 'check.filmsubs.result');
    });

    test('the film muxed again: a warning naming the new place, with the fix', () async {
      film(const [FilmSubTrack(id: 1, index: 0, lang: 'deu'), FilmSubTrack(id: 2, index: 1, lang: 'ell', title: 'Ελληνικά', codec: 'subrip')]);
      final r = await run(withTracks(bottom: SubTrack(embedded: EmbeddedSub.of(ell))));
      final c = r['filmsubs:opening']!;
      expect(c.status, CheckStatus.warn);
      expect(c.detail, 'bottom: ell "Ελληνικά" is now #2 (it was #1): the film was muxed again');
      expect(c.fixMsg!.code, 'check.filmsubs.moved_fix');
    });

    test('a chosen track not in the film: FAIL with the fix; a file next to it is checked as before', () async {
      File(f('en.srt')).writeAsStringSync('1\n00:00:00,000 --> 00:00:01,000\nHi\n');
      film(const [FilmSubTrack(id: 1, index: 0, lang: 'eng', codec: 'hdmv_pgs_subtitle')]);
      final r = await run(withTracks(
          bottom: SubTrack(embedded: EmbeddedSub.of(ell)), top: const SubTrack(file: 0), files: const ['en.srt']));
      final c = r['filmsubs:opening']!;
      expect(c.status, CheckStatus.fail);
      expect(c.detail, 'bottom: #1 ell "Ελληνικά" (SubRip) is not in the film (it has: #1 eng (PGS, picture))');
      expect(c.fix, startsWith('Open the item (E) and choose the subtitle track again'));
      expect(r['subs:opening']!.status, CheckStatus.pass);
      expect(r['subnorms:opening']!.status, CheckStatus.pass, reason: 'the norms: the file only');
    });

    test('nothing chosen: the tracks listed with the ones mpv may show by itself', () async {
      film(const [ell, eng, fra]);
      final c = (await run(withTracks()))['filmsubs:opening']!;
      // 0.23.0 (P11l): a track mpv would show by itself is a warning (masters carry flagged tracks).
      expect(c.status, CheckStatus.warn);
      expect(c.fixMsg!.code, 'check.filmsubs.auto_fix');
      expect(c.detail, '3 track(s): #1 ell "Ελληνικά" (SubRip), #2 eng (PGS, picture), #3 fra (SubRip, forced); '
          'none chosen: mpv may show #3 by itself (a default track, or a forced one in the sound\'s language)');
      film(const [ell, eng]);
      expect((await run(withTracks()))['filmsubs:opening']!.status, CheckStatus.info, reason: 'none flagged: mpv shows none');
      film(const []);
      expect((await run(withTracks())).containsKey('filmsubs:opening'), isFalse);
    });

    group('P11l: sound versions and subtitles confirmed', () {
      Show withRecord(Map<String, Object?>? rec, {SubTrack? bottom}) => show(items: [
            ShowItem(id: 'opening', film: 'opening.mkv', title: 'Opening', subBottom: bottom, extra: {'film_tracks': ?rec}),
          ]);
      Map<String, Object?> record({bool confirmed = true, int? size}) => {
            'confirmed': confirmed,
            'read_by': 'ffprobe+tracks.json',
            'master': true,
            'size': size ?? File(f('opening.mkv')).lengthSync(),
            'broadcasts': [
              {'slot': 'INT', 'name': 'Cinema INT', 'language': 'eng', 'status': 'ok'},
              {'slot': 'EL', 'name': 'Cinema EL', 'language': 'ell', 'status': 'ok'},
            ],
            'subtitle': {'choice': 'full', 'language': 'ell', 'how': 'operator'},
          };

      test('a film with one audio track and no subtitles needs nothing', () async {
        expect((await run(withRecord(null))).containsKey('filmtracks:opening'), isFalse);
      });
      test('subtitle tracks and no record: not read yet (WARN, the fix names the dialog)', () async {
        film(const [ell]);
        final c = (await run(withRecord(null)))['filmtracks:opening']!;
        expect(c.status, CheckStatus.warn);
        expect(c.detail, 'not read yet: 1 audio track(s), 1 subtitle track(s)');
        expect(c.fix, contains('Sound and languages'));
      });
      test('a tracks.json next to the film is enough to ask', () async {
        File(f('opening.tracks.json')).writeAsStringSync('{}');
        final c = (await run(withRecord(null)))['filmtracks:opening']!;
        expect(c.detailMsg.args['tracks_json'], isTrue);
        File(f('opening.tracks.json')).deleteSync();
      });
      test('proposed, not confirmed: WARN with the names; confirmed: PASS', () async {
        film(const [ell]);
        var c = (await run(withRecord(record(confirmed: false))))['filmtracks:opening']!;
        expect(c.status, CheckStatus.warn);
        expect(c.detail, 'proposed, not confirmed: Cinema INT (eng), Cinema EL (ell), subtitles: full ell; plays: a prepare_film master');
        c = (await run(withRecord(record())))['filmtracks:opening']!;
        expect(c.status, CheckStatus.pass);
        expect(c.detail, 'confirmed: Cinema INT (eng), Cinema EL (ell), subtitles: full ell; plays: a prepare_film master');
      });
      test('0.56.5 (F19): the name or the slot word, never both; a live mono8 record\'s Original copies "not used"', () async {
        Map<String, Object?> mono8Live() => {
              ...record(),
              'master': false,
              'play': 'live',
              'live': {'lavfi_complex': '[aid1]anull[ao]', 'usb_layout': 'mono8', 'audio_channels': 'quad', 'versions': 3, 'gains': false},
              'broadcasts': [
                {'slot': 'INT', 'name': 'EN - ORIG', 'language': 'eng', 'status': 'ok', 'stream': 1},
                {'slot': 'EL', 'name': 'EL - DUB', 'language': 'ell', 'status': 'ok', 'stream': 2},
                {'slot': 'AD', 'name': 'EN - ORIG', 'language': 'eng', 'status': 'missing', 'stream': 1, 'how': 'filled from INT'},
                {'slot': 'KIDS', 'language': 'ell', 'status': 'ok', 'stream': 3},
                {'slot': 'P1', 'name': 'EL - AD', 'language': 'ell', 'status': 'ok', 'stream': 4, 'auracast': false, 'phone': 1},
              ],
            };
        final c = (await run(withRecord(mono8Live())))['filmtracks:opening']!;
        expect(c.detail, contains('EN - ORIG (eng), EL - DUB (ell), AD: not used, KIDS (ell), EL - AD (ell, phones only), subtitles: full ell'));
        expect(c.detail, isNot(contains('EL EL')));
        expect([for (final b in c.detailMsg.args['broadcasts']! as List) (b as Map)['unused'] == true], [false, false, true, false, false]);
        // the same places in a pairs record: the Original again is heard there, so it keeps its name
        final pairs = mono8Live()..['live'] = {...(mono8Live()['live']! as Map), 'usb_layout': 'pairs'};
        expect((await run(withRecord(pairs)))['filmtracks:opening']!.detail, contains('EL - DUB (ell), EN - ORIG (eng), KIDS (ell)'));
      });
      test('the film changed since: WARN', () async {
        final c = (await run(withRecord(record(size: 1))))['filmtracks:opening']!;
        expect(c.status, CheckStatus.warn);
        expect(c.detailMsg.code, 'check.filmtracks.changed');
      });
      test('P11p: which way a film plays; a live mapping chosen for the other card: WARN', () async {
        Map<String, Object?> live(String layout) => {
              ...record(),
              'master': false,
              'play': 'live',
              'live': {'lavfi_complex': '[aid1]anull[ao]', 'usb_layout': 'mono4', 'audio_channels': layout, 'versions': 2, 'gains': true},
            };
        var c = (await run(withRecord(live('quad'))))['filmtracks:opening']!; // the show's card: 4 channels
        expect(c.status, CheckStatus.pass);
        expect(c.detail, endsWith("plays: its own tracks mapped live, 2 version(s), gains to the film's level"));
        expect(c.detailMsg.args['way'], 'live');
        c = (await run(withRecord(live('7.1'))))['filmtracks:opening']!;
        expect(c.status, CheckStatus.warn);
        expect(c.detailMsg.code, 'check.filmtracks.live_not');
        expect(c.detail, contains('its versions were chosen for the 7.1 card, the show has the quad one'));
        c = (await run(withRecord({...record(), 'master': false})))['filmtracks:opening']!;
        // P11u: and why one track
        expect(c.detail, endsWith('plays: one audio track on the first broadcast (one version of its own)'));
        expect(c.detailMsg.args['track_why'], 'one_version');
      });
      test('P11u: the player\'s live mapping of the sure versions: PASS, it says so; one track with two versions says why', () async {
        Map<String, Object?> auto({String layout = 'quad'}) => {
              ...record(confirmed: false),
              'master': false,
              'play': 'live',
              'play_by': 'auto',
              'live': {'lavfi_complex': '[aid1]anull[ao]', 'usb_layout': 'mono4', 'audio_channels': layout, 'versions': 2, 'gains': false},
            };
        var c = (await run(withRecord(auto())))['filmtracks:opening']!;
        expect(c.status, CheckStatus.pass);
        expect(c.detailMsg.code, 'check.filmtracks.auto');
        expect(c.detail, startsWith('its sure versions applied by the player (not confirmed by hand): Cinema INT (eng)'));
        expect(c.detail, endsWith('plays: its own tracks mapped live, 2 version(s) (its sure versions, by the player)'));
        expect(c.detailMsg.args['auto'], isTrue);
        // chosen for the other card: WARN with the reason
        c = (await run(withRecord(auto(layout: '7.1'))))['filmtracks:opening']!;
        expect((c.status, c.detailMsg.code), (CheckStatus.warn, 'check.filmtracks.live_not'));
        // one track although two versions are there (never picked): says how to have them live
        Map<String, Object?> two({String? by}) => {
              ...record(),
              'master': false,
              'play': 'track',
              'play_by': ?by,
              'broadcasts': [
                {'slot': 'INT', 'name': 'Cinema INT', 'language': 'eng', 'status': 'ok', 'stream': 0},
                {'slot': 'EL', 'name': 'Cinema EL', 'language': 'ell', 'status': 'ok', 'stream': 1},
              ],
            };
        c = (await run(withRecord(two())))['filmtracks:opening']!;
        expect(c.detail, endsWith('plays: one audio track on the first broadcast (Sound and languages: Each broadcast its own version)'));
        c = (await run(withRecord(two(by: 'operator'))))['filmtracks:opening']!;
        expect(c.detail, endsWith('plays: one audio track on the first broadcast (chosen in Sound and languages)'));
        c = (await run(withRecord({...two(), 'conflicts': ['two originals']})))['filmtracks:opening']!;
        expect(c.detailMsg.args['track_why'], 'conflict');
      });
    });

    group('P11o: the broadcast names between films', () {
      final kit = KitView(configured: true, url: Uri.parse('http://127.0.0.1:8810'), online: true, state: 'on_air', onAir: true, profiles: true);
      Map<String, Object?> b(String slot, int usb, String name, String lang, {String status = 'ok'}) =>
          {'slot': slot, 'usb': [usb], 'name': name, 'program_info': '', 'language': lang, 'status': status, 'how': 'ok'};
      Show withNames({bool confirmed = true, bool master = true, String kidsStatus = 'ok', Map<String, Object?> extra = const {}, SplitInfo? split}) =>
          Show(
            title: 't',
            baseDir: dir.path,
            audio: const AudioConfig(channels: 4),
            projector: const ProjectorConfig(screen: 1),
            kitUrl: Uri.parse('http://127.0.0.1:8810'),
            extra: extra,
            items: [
              ShowItem(id: 'opening', film: 'opening.mkv', title: 'Opening', split: split, extra: {
                'film_tracks': {
                  'confirmed': confirmed,
                  'read_by': 'ffprobe+tracks.json',
                  'master': master,
                  'broadcasts': [
                    b('INT', 1, 'Cinema INT', 'fra'),
                    b('EL', 2, 'Cinema EL', 'ell'),
                    b('AD', 3, 'Cinema AD', 'ell'),
                    b('KIDS', 4, 'Cinema CLEAR', 'ell', status: kidsStatus),
                  ],
                },
              }),
            ],
          );

      test('0.51.1: a stereo version that will go out in mono on this hub as it is now: one WARN row; none while it fits', () async {
        Show stereoShow() => Show(
              title: 't',
              baseDir: dir.path,
              audio: const AudioConfig(channels: 16),
              projector: const ProjectorConfig(screen: 1),
              kitUrl: Uri.parse('http://127.0.0.1:8810'),
              items: [
                ShowItem(id: 'opening', film: 'opening.mkv', title: 'Opening', extra: {
                  'film_tracks': {
                    'confirmed': true,
                    'read_by': 'ffprobe+tracks.json',
                    'master': true,
                    'broadcasts': [
                      b('INT', 1, 'Cinema INT', 'fra'),
                      {...b('V5', 5, 'Cinema EL', 'ell'), 'usb': [5, 6], 'stereo': true, 'auracast': false, 'phone': 1},
                      {...b('V6', 7, 'Cinema EN', 'eng'), 'usb': [7, 8], 'stereo': true, 'auracast': false, 'phone': 3},
                    ],
                  },
                }),
              ],
            );
        KitView hubWith(int room) => KitView(
            configured: true,
            url: Uri.parse('http://127.0.0.1:8810'),
            online: true,
            state: 'on_air',
            onAir: true,
            profiles: true,
            hub: HubStatus.fromJson(const {'state': 'on_air'}, {
              'stereo': {'phone_streams': room, 'broadcasts': 0, 'text': ''},
            }));
        expect((await run(stereoShow(), kit: hubWith(2))).containsKey('stereo:opening'), isFalse);
        var c = (await run(stereoShow(), kit: hubWith(1)))['stereo:opening']!;
        expect(c.status, CheckStatus.warn);
        expect(c.detail, 'Cinema EN: planned in stereo, but Inclusia sends at most 1 in stereo now; these will go out in mono (both sides mixed)');
        c = (await run(stereoShow(), kit: hubWith(0)))['stereo:opening']!;
        expect(c.detail, 'Cinema EL, Cinema EN: planned in stereo, but Inclusia sends every version in mono now; they will go out in mono (both sides mixed)');
        expect(c.detailMsg.args, {'names': 'Cinema EL, Cinema EN', 'room': 0});
        expect((await run(stereoShow(), kit: kit)).containsKey('stereo:opening'), isFalse, reason: 'no hub status: nothing to say');
      });

      test('0.52.1: a real version on a broadcast the hall switched off: one WARN row with the fix; one this player switched off: none', () async {
        KitView hubOf(ShowProfile p) => KitView(
            configured: true,
            url: Uri.parse('http://127.0.0.1:8810'),
            online: true,
            state: 'on_air',
            onAir: true,
            profiles: true,
            hub: HubStatus.fromJson({'state': 'on_air', 'on_air': true, 'profile': p.toJson()..remove('other')}, const {}));
        final p = defaultProfile('Cinema', 4);
        expect((await run(withNames(), kit: hubOf(p))).containsKey('names_off:opening'), isFalse);
        p.broadcasts[2].enabled = false;
        final c = (await run(withNames(), kit: hubOf(p)))['names_off:opening']!;
        expect(c.status, CheckStatus.warn);
        expect(c.detail, "${p.broadcasts[2].name} is switched off in Inclusia's profile: this film's AD version (ell) will not go to Auracast headsets");
        expect(c.fix, contains('Profiles'));
        expect((c.detailMsg.args['items'] as List).single, containsPair('slot', 'AD'));
        expect((await run(withNames(), kit: hubOf(p), filmOff: {3})).containsKey('names_off:opening'), isFalse,
            reason: 'switched off by this player for an earlier film: on again with this one');
      });

      test("0.53.1: the hall's speakers: what the line out plays in Inclusia's words, and whether it is the film's hall row (why not)",
          () async {
        // the film's hall version is INT on USB 1: the hall row is USB 1 (mono)
        KitView hubOf(LineOut? profileLine, {Map<String, Object?>? line, bool show = false}) {
          final p = defaultProfile('Cinema', 4);
          if (profileLine != null) p.lineOut = profileLine;
          final pj = p.toJson()..remove('other');
          if (profileLine == null) pj.remove('line_out');
          if (profileLine != null && profileLine.isDefault) pj['line_out'] = profileLine.toJson();
          return KitView(
              configured: true,
              url: Uri.parse('http://127.0.0.1:8810'),
              online: true,
              state: show ? 'show' : 'on_air',
              onAir: true,
              profiles: true,
              hub: HubStatus.fromJson({
                'state': show ? 'show' : 'on_air',
                'on_air': true,
                'profile': pj,
                'line_out': line ?? {'state': 'on', 'source': 'usb', 'usb_channel': 0, 'usb_channel_r': -1, 'mono': true, 'level_db': -6, 'text': 'Line out: USB 1 (mono), -6 dB.'},
              }, const {}));
        }

        final hall = LineOut(source: lineSrcUsb, usbChannel: 0);
        expect((await run(withNames(), kit: kit)).containsKey('hall_line'), isFalse, reason: 'no line out: no row');
        expect((await run(withNames(), kit: hubOf(hall, line: {'state': 'absent'}))).containsKey('hall_line'), isFalse);
        var c = (await run(withNames(), kit: hubOf(hall)))['hall_line']!;
        expect(c.status, CheckStatus.pass);
        expect(c.detail, "Line out: USB 1 (mono), -6 dB. Opening's hall row.");
        expect(c.detailMsg.args['line'], containsPair('source', 'usb'));
        // the hub's words come first, else the same words from its fields
        c = (await run(withNames(), kit: hubOf(hall, line: {'state': 'on', 'source': 'usb', 'usb_channel': 0, 'usb_channel_r': 1, 'level_db': -6})))['hall_line']!;
        expect(c.detail, startsWith('Line out: USB 1+2 in stereo, -6 dB. '));
        // differs: why
        final other = LineOut(source: lineSrcUsb, usbChannel: 2);
        c = (await run(withNames(), kit: hubOf(other)))['hall_line']!;
        expect(c.status, CheckStatus.warn);
        expect(c.detail,
            "Line out: USB 1 (mono), -6 dB. Opening's hall row is Line out: USB 1 (mono): not brought yet: it goes when the film is loaded and nothing plays.");
        expect(c.detailMsg.args['why'], 'not_yet');
        expect(c.fix, contains('hand edit'));
        expect((await run(withNames(), kit: hubOf(other, show: true)))['hall_line']!.detailMsg.args['why'], 'show_mode');
        expect((await run(withNames(), kit: hubOf(other), filmPlaying: true))['hall_line']!.detail, endsWith('a film plays: the hall row goes between films.'));
        final at = DateTime.utc(2026, 11, 4, 18, 30);
        c = (await run(withNames(), kit: hubOf(other), names: {'opening': (at: at, result: const NamesResult(NamesResultKind.applied))}))['hall_line']!;
        expect([c.detailMsg.args['why'], c.detailMsg.args['at']], ['hand', at.toIso8601String()]);
        expect(c.detail, endsWith('brought at 20:30:00, changed by hand since (Profiles or the touchscreen).'));
        c = (await run(withNames(), kit: hubOf(other), names: {
          'opening': (at: at, result: const NamesResult(NamesResultKind.notApplied, why: Msg('names.fail.show_rule', 'refused', {'rule': 'film'})))
        }))['hall_line']!;
        expect([c.detailMsg.args['why'], (c.detailMsg.args['reason'] as Map)['code']], ['refused', 'names.fail.show_rule']);
        // an older hub: no status.profile.line_out, not read back; the show leaves the line out alone; hands off
        c = (await run(withNames(), kit: hubOf(null)))['hall_line']!;
        expect([c.status, c.detailMsg.code], [CheckStatus.info, 'check.hall_line.not_reported']);
        c = (await run(withNames(extra: {'hall_line_out': {'follow': false}}), kit: hubOf(other)))['hall_line']!;
        expect([c.status, c.detailMsg.code], [CheckStatus.info, 'check.hall_line.not_follow']);
        c = (await run(withNames(extra: {noKitProfileWriteKey: true}), kit: hubOf(other)))['hall_line']!;
        expect(c.detailMsg.code, 'check.hall_line.hands_off');
      });

      test('a confirmed master: PASS, applied when loaded; once applied: what and when', () async {
        var c = (await run(withNames(), kit: kit))['names:opening']!;
        expect(c.status, CheckStatus.pass);
        expect(c.detail,
            'applied when the film is loaded and nothing plays: Cinema INT (fra), Cinema EL (ell), Cinema AD (ell), Cinema CLEAR (ell)');
        const ch = NameChange(
            broadcast: 4,
            slot: 'KIDS',
            oldName: 'Cinema KIDS',
            oldProgramInfo: '',
            oldLang: 'ell',
            name: 'Cinema CLEAR',
            programInfo: 'Clear dialogue',
            lang: 'ell');
        c = (await run(withNames(), kit: kit, names: {
          'opening': (at: DateTime.utc(2026, 10, 1, 17, 58, 3), result: const NamesResult(NamesResultKind.applied, changes: [ch])),
        }))['names:opening']!;
        expect(c.detail, 'applied at 20:58:03: Cinema KIDS -> Cinema CLEAR (Clear dialogue)');
      });

      test('not confirmed: WARN, the names stay (all sure: PASS); one track: named after it; the setting off: one INFO', () async {
        expect((await run(withNames(confirmed: false), kit: kit))['names:opening']!.status, CheckStatus.pass);
        var c = (await run(withNames(confirmed: false, kidsStatus: 'proposal'), kit: kit))['names:opening']!;
        expect(c.status, CheckStatus.warn);
        expect(c.detail, 'not applied, the names stay: its sound versions are not confirmed (Sound and languages)');
        expect(c.fix, contains('Sound and languages'));
        c = (await run(withNames(master: false), kit: kit))['names:opening']!;
        // 0.38.0 (P12e): a film that plays one track names the first broadcast after it (0.41.0: the others carry nothing;
        // 0.52.1: they are switched off between films, and the row says so)
        expect(c.status, CheckStatus.pass);
        expect(c.detail,
            'applied when the film is loaded and nothing plays: Cinema INT (fra); not used in this film: EL, AD, KIDS (off between films; Inclusia keeps them on air in show mode)');
        final off = await run(withNames(extra: const {'auto_broadcast_names': false}), kit: kit);
        expect(off.containsKey('names:opening'), isFalse);
        expect(off['names']!.status, CheckStatus.info);
      });

      test("Inclusia without its library: WARN; in show mode (0.26.0, U16) the names go between films: PASS; a split film's second part: no row", () async {
        final show = KitView(configured: true, url: Uri.parse('http://127.0.0.1:8810'), online: true, state: 'show', profiles: true);
        final c = (await run(withNames(), kit: show))['names:opening']!;
        expect(c.status, CheckStatus.pass);
        expect(c.detailMsg.code, 'check.names.ready');
        final nolib = KitView(configured: true, url: Uri.parse('http://127.0.0.1:8810'), online: true, state: 'on_air');
        expect((await run(withNames(), kit: nolib))['names:opening']!.detailMsg.args['why'], containsPair('code', 'check.names.no_library'));
        expect((await run(withNames(split: const SplitInfo(group: 'g', part: 2, of: 2)), kit: kit)).containsKey('names:opening'), isFalse);
      });
    });

    test('files chosen: the film\'s tracks listed as not used', () async {
      File(f('en.srt')).writeAsStringSync('1\n00:00:00,000 --> 00:00:01,000\nHi\n');
      film(const [ell]);
      final c = (await run(withTracks(files: const ['en.srt'])))['filmsubs:opening']!;
      expect(c.detail, '1 track(s): #1 ell "Ελληνικά" (SubRip); not used: the item shows its own files');
    });

    test('while a film is loaded the film is not read: the chosen track waits', () async {
      film(const [ell]);
      final r = await run(withTracks(bottom: SubTrack(embedded: EmbeddedSub.of(ell))), filmLoaded: true);
      expect(r['filmsubs:opening']!.status, CheckStatus.info);
      expect(r['filmsubs:opening']!.detailMsg.code, 'check.filmsubs.waits');
    });
  });

  group('P11q: the USB layout and the phone-only streams (ADR-0019)', () {
    Map<String, Object?> v(String slot, int usb, {int? phone}) =>
        {'slot': slot, 'usb': [usb], 'role': 'dub', 'language': 'ell', 'status': 'ok', 'how': 'ok', 'name': 'Cinema $slot', 'program_info': '', if (phone != null) 'auracast': false, 'phone': ?phone};
    ShowItem m8(String id) => ShowItem(id: id, film: 'opening.mkv', title: id, extra: {
          'film_tracks': {
            'confirmed': true,
            'read_by': 'ffprobe+tracks.json',
            'master': true,
            'broadcasts': [v('INT', 1), v('EL', 2), v('AD', 3), v('KIDS', 4), v('CLEAR', 5, phone: 1)],
          },
        });
    Show mono8({bool layout = true}) => Show(
          title: 't',
          baseDir: dir.path,
          audio: const AudioConfig(channels: 8),
          projector: const ProjectorConfig(screen: 1),
          kitUrl: Uri.parse('http://127.0.0.1:8810'),
          extra: {if (layout) 'usb_layout': 'mono8'},
          items: [m8('Eight')],
        );
    KitView hubOf(ShowProfile p, {List<Map<String, Object?>>? phones}) => KitView(
          configured: true,
          url: Uri.parse('http://127.0.0.1:8810'),
          online: true,
          state: 'on_air',
          onAir: true,
          profiles: true,
          hub: HubStatus.fromJson({
            'state': 'on_air',
            'on_air': true,
            'profile': p.toJson()..remove('other'),
            'phone_streams': ?phones,
          }, const {}),
        );

    test('a mono8 hub with its phone streams on air: both rows PASS, with the phones listening', () async {
      final p = defaultMono8('Cinema')..multicast.enabled = true;
      switchPhone(p, 0, true);
      p.phones[0]
        ..name = 'Cinema CLEAR'
        ..lang = 'ell';
      final r = await run(mono8(), kit: hubOf(p, phones: [
        {'index': 1, 'stream': 5, 'enabled': true, 'name': 'Cinema CLEAR', 'lang': 'ell', 'usb_channel': 4, 'air': 'on_air', 'copies': 12},
        for (var i = 2; i <= 4; i++) {'index': i, 'stream': 4 + i, 'enabled': false, 'usb_channel': 3 + i, 'air': 'off', 'copies': 0},
      ]));
      expect(r['usb_layout']!.status, CheckStatus.pass, reason: r['usb_layout']!.detail);
      expect(r['usb_layout']!.detail, startsWith('eight mono versions'));
      expect(r['phone_streams']!.status, CheckStatus.pass, reason: r['phone_streams']!.detail);
      expect(r['phone_streams']!.detail, 'Cinema CLEAR (on air, 12 phones)');
      expect(r['filmtracks:Eight']!.detail, contains('Cinema KIDS (ell), Cinema CLEAR (ell, phones only)'));
    });

    test('the hub routes stereo pairs: the layout WARNs; a show of pairs with phone-only versions WARNs', () async {
      final pairs = defaultProfile('Cinema', 8)..multicast.enabled = true;
      var r = await run(mono8(), kit: hubOf(pairs));
      expect(r['usb_layout']!.status, CheckStatus.warn);
      expect(r['usb_layout']!.detail, contains('Inclusia routes four stereo pairs; Eight (eight mono versions'));
      expect(r['usb_layout']!.fix, contains('Mono 8 layout'));
      r = await run(mono8(layout: false), kit: hubOf(pairs));
      expect(r['phone_streams']!.status, CheckStatus.warn);
      expect(r['phone_streams']!.detailMsg.code, 'check.phone_streams.not_mono8');
    });

    test('multicast off, a 4-channel profile, an older firmware, a stream waiting: WARN with the reason', () async {
      final noMc = defaultMono8('Cinema');
      expect((await run(mono8(), kit: hubOf(noMc)))['phone_streams']!.detailMsg.code, 'check.phone_streams.no_multicast');
      final four = defaultProfile('Cinema', 4)..multicast.enabled = true;
      expect((await run(mono8(), kit: hubOf(four)))['phone_streams']!.detailMsg.code, 'check.phone_streams.four');
      final used = defaultMono8('Cinema')..multicast.enabled = true;
      switchPhone(used, 0, true);
      used.phones[0]
        ..name = 'Cinema CLEAR'
        ..lang = 'ell';
      var c = (await run(mono8(), kit: hubOf(used)))['phone_streams']!;
      expect((c.status, c.detail), (CheckStatus.warn, "this Inclusia's firmware does not send phone-only streams yet"));
      c = (await run(mono8(), kit: hubOf(used, phones: [
        {'index': 1, 'stream': 5, 'enabled': true, 'name': 'Cinema CLEAR', 'lang': 'ell', 'usb_channel': 4, 'air': 'waiting', 'copies': 0},
      ])))['phone_streams']!;
      expect(c.status, CheckStatus.warn);
      expect(c.detail, startsWith('Cinema CLEAR: not sent to the phones now'));
      // none in use yet: the first film switches them on
      final fresh = defaultMono8('Cinema')..multicast.enabled = true;
      expect((await run(mono8(), kit: hubOf(fresh)))['phone_streams']!.status, CheckStatus.info);
    });
  });
}
