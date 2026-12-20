// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The hub's whole status as the P9 kit panels read it (hub_status.dart): the documented snapshot
/// parsed field by field, an older hub's missing fields, op-app's display rules (routes, the source
/// picker, the features of an older hub, the kit settings with refused control.ini values, the
/// presentation time), and the history kept between snapshots (peak hold, rates) with op-app's
/// numbers (app-operator/src/lib/view.js, route.js).
library;

import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

/// The snapshot of docs/control-api.md "Status snapshot" (fields as written there).
Map<String, Object?> docStatus() => {
      'api': 1,
      'simulated': false,
      'uptime_ms': 123456,
      'state': 'on_air',
      'on_air': true,
      'mode': 'normal',
      'usb': {
        'mounted': true, 'state': 'streaming', 'channels': 4, 'card': 'Auracast Hub 4ch', //
        'fifo_ms': 8.0, 'feedback_hz': 48000.041, 'underruns': 0,
        'inputs': [
          {'ch': 0, 'rms_dbfs': -20.1, 'peak_dbfs': -9.3, 'hold_dbfs': -6.0, 'clips': 0, 'clipping': false, 'silent': false},
          {'ch': 1, 'rms_dbfs': -120.0, 'peak_dbfs': -120.0, 'hold_dbfs': -120.0, 'clips': 0, 'clipping': false, 'silent': true},
        ],
        'port': 'USB-A port 1', 'card_decided': true,
      },
      'broadcasts': [
        {
          'index': 1, 'enabled': true, 'name': 'Cinema INT', 'lang': 'eng', 'program_info': 'International', //
          'preset': '24_2_1', 'board': 'A', 'slot': 0, 'usb_channel': 0, 'mix': false, 'mix_with': 0,
          'encrypted': false,
          'route': {'ch': 0, 'ch2': -1}, 'route_live': false,
          'air': 'on_air',
          'rms_dbfs': -20.1, 'peak_dbfs': -9.3, 'hold_dbfs': -6.0, 'clips': 0, 'clipping': false, 'silent': false,
          'finding': null,
        },
        {
          'index': 2, 'enabled': true, 'name': 'Cinema EL', 'lang': 'ell', 'program_info': 'Ελληνικά', //
          'preset': '24_2_1', 'board': 'A', 'slot': 1, 'usb_channel': 1, 'mix': true, 'mix_with': 0,
          'route': {'ch': 2, 'ch2': 3}, 'route_live': true, 'air': 'no_link',
          'rms_dbfs': -30.0, 'peak_dbfs': -12.0, 'hold_dbfs': -11.0, 'clips': 2, 'clipping': true, 'silent': false,
          'finding': {
            'kind': 'PAIR_UNMIXED', 'ch': 2, 'ch2': -1, 'other': null, 'suggest': {'ch': 2, 'ch2': 3}, 'dismissed': false,
            'text': 'Cinema EL plays USB 3, one half of the stereo pair USB 3+4. Suggested: USB 3+4 (mono mix).',
          },
        },
      ],
      'routing_check': {'running': true, 'windows': 64},
      'transmitters': [
        {
          'board': 'A', 'state': 'ready', 'link_up': true, 'version_mismatch': false, //
          'link_downs': 0, 'retransmits': 3, 'rejected': 0,
          'info': {'fw': '0.1.0', 'role': 'A', 'chip': 'v0.1', 'bt_addr': '7C:DF:A1:E3:31:0A'},
          'status': {
            'age_ms': 400, 'input': 'locked', 'ring_ms': 20.0, 'drift_ppm': 12.3, 'slips': 0, 'inserts': 0, //
            'resets': 0, 'i2s_overruns': 0, 'cpu_enc_pct': 22, 'cpu_other_pct': 9, 'heap_free': 183512,
            'tx_power_dbm': 0,
            'slots': [
              {'state': 'on_air', 'sent': 1200, 'late': 0},
            ],
          },
          'last_event': 'INFO: slot 1 on air',
        },
        {'board': 'B', 'state': 'offline', 'link_up': false, 'info': null, 'status': null, 'last_event': ''},
      ],
      'multicast': {
        'enabled': false, 'eth_up': true, 'ip': '192.168.50.10', 'running': false, 'dropped_blocks': 0, //
        'streams': [
          {'enabled': true, 'packets': 0, 'errors': 0},
        ],
      },
      'tools': {'routing_test': false, 'monitor_channel': -1, 'monitor_broadcast': 0},
      'profile': {
        'name': 'Cinema', 'extra_delay_ms': 0, 'tx_power_dbm': 0, 'mode': 'normal', 'input_channels': 4, //
        'presentation_ms': 500,
      },
      'profile_source': 'profile.ini',
      'apply': {
        'id': 3, 'what': 'Profile "cinema"', 'started_ms': 120000, 'finished_ms': 0,
        'boards': [
          {'board': 'A', 'state': 'done'},
          {'board': 'B', 'state': 'waiting'},
        ],
      },
      'pending': null,
      'pending_result': null,
      'monitor': {'ready': true, 'channel': -1, 'broadcast': 2, 'no_source': false, 'volume': 70},
      'direct': {
        'on': true, 'port': 5000, 'copies': 37, 'peak': 52, 'cap': 100, 'full': false, //
        'per_broadcast': [14, 18, 5, 0],
        'accepted': 61, 'refused': 3, 'refused_full': 0, 'expired': 4, 'send_errors': 0,
      },
      'microsd': {'mounted': true, 'read_only': false},
      'presentation': {'presentation_ms': 500, 'announced_ms': 468},
    };

Map<String, Object?> docInfo() => {
      'api': 1,
      'firmware': '0.1.0',
      'simulated': false,
      'needs_pin': false,
      'pin_set': false,
      'usb_channels': 4,
      'usb_card': 'Inclusia Hub 4ch',
      'features': {
        'monitor_out': true, 'monitor_broadcast': true, 'multicast': true, 'routing_check': true, //
        'events': true, 'profiles': true, 'log': true,
      },
      'usb_port': 'USB-A port 1',
      'usb_card_decided': true,
      'venue': {
        'wifi_name': 'Cinema Wi-Fi', 'name': 'Σινέ Θησείο', 'url': 'http://ecoframes.gr', //
        'source': {'wifi_name': 'default', 'name': 'control.ini', 'url': 'invalid'},
        'line': {'wifi_name': 0, 'name': 16, 'url': 18},
      },
      'lan_open': true,
      'direct': {
        'on': true, 'max_copies': 100, 'frames': 1, //
        'source': {'on': 'control.ini', 'max_copies': 'default', 'frames': 'invalid'},
        'line': {'on': 21, 'max_copies': 0, 'frames': 23},
      },
    };

void main() {
  group('routes (route.js)', () {
    test('the hub\'s words, and two routes that sound the same', () {
      expect(HubRoute.off.hubText, 'silence');
      expect(const HubRoute(0).hubText, 'USB 1');
      expect(const HubRoute(3, 2).hubText, 'USB 3+4 (mono mix)');
      expect(const HubRoute(2, 3).sameAs(const HubRoute(3, 2)), isTrue);
      expect(const HubRoute(2).sameAs(const HubRoute(2, 3)), isFalse);
      expect(const HubRoute(-1, 3).sameAs(HubRoute.off), isTrue);
      expect(const HubRoute(2, 3).plays(3), isTrue);
      expect(HubRoute.off.plays(0), isFalse);
      expect(const HubRoute(-1, 5).fields, {'ch': '-1', 'ch2': '-1'}, reason: 'silence sends no second channel');
    });

    test('the picker: off, every channel, the stereo pairs (as the touchscreen)', () {
      expect([for (final r in routeChoices(4)) r.hubText],
          ['silence', 'USB 1', 'USB 2', 'USB 3', 'USB 4', 'USB 1+2 (mono mix)', 'USB 3+4 (mono mix)']);
      expect(routeChoices(8), hasLength(1 + 8 + 4));
    });
  });

  group('the snapshot of control-api.md', () {
    final h = HubStatus.fromJson(docStatus(), docInfo());

    test('the header facts, the USB card and its port', () {
      expect(h.state, 'on_air');
      expect(h.onAir, isTrue);
      expect(h.uptimeMs, 123456);
      expect(h.usb.channels, 4);
      expect(h.usb.card, 'Auracast Hub 4ch');
      expect(h.usb.port, 'USB-A port 1');
      expect(h.usb.waitingForLaptop, isFalse);
      expect(h.usb.inputs, hasLength(2));
      expect(h.usb.inputs[1].silent, isTrue);
      expect(h.channels, 4);
    });

    test('broadcasts: the route, the profile\'s route, live, meters, the finding', () {
      final a = h.broadcasts[0], b = h.broadcasts[1];
      expect(a.route, const HubRoute(0));
      expect(a.routeLive, isFalse);
      expect(a.side, 'L');
      expect(b.profileRoute, const HubRoute(1, 0), reason: 'mix_with counts only with mix');
      expect(b.route, const HubRoute(2, 3));
      expect(b.routeLive, isTrue);
      expect(b.meter.clipping, isTrue);
      expect(b.programInfo, 'Ελληνικά');
      expect(b.openFinding!.kind, 'PAIR_UNMIXED');
      expect(b.openFinding!.suggest, const HubRoute(2, 3));
      expect(b.openFinding!.ch, 2);
      expect(h.openFindings, 1);
      expect(h.anyLiveRoute, isTrue);
      expect([for (final x in h.playersOf(3)) x.name], ['Cinema EL']);
    });

    test('transmitters: link, firmware, status; one without a HELLO', () {
      final a = h.transmitters[0], b = h.transmitters[1];
      expect(a.number, 1);
      expect(a.btAddr, '7C:DF:A1:E3:31:0A');
      expect(a.hasStatus, isTrue);
      expect(a.driftPpm, 12.3);
      expect(a.slots.single.sent, 1200);
      expect(b.number, 2);
      expect(b.fw, isNull);
      expect(b.hasStatus, isFalse);
    });

    test('tools, speaker, direct copies, the push, the profile and its T', () {
      expect(h.routingTest, isFalse);
      expect(h.monitor.broadcast, 2);
      expect(h.monitor.volume, 70);
      expect(h.monitor.off, isFalse);
      expect(h.direct!.copies, 37);
      expect(h.direct!.phonesOf(1), 18);
      expect(h.direct!.phonesOf(7), 0);
      expect(h.apply!.finished, isFalse);
      expect(h.apply!.shownAt(h.uptimeMs), isTrue);
      expect(h.apply!.boards[1].state, 'waiting');
      expect(h.profile.t, 500);
      expect(h.profile.announcedMs, 468);
      expect(h.profile.tDiffers, isFalse);
      expect(h.routingCheckWindows, 64);
      expect(h.features.monitorBroadcast, isTrue);
    });

    test('the kit settings with where each came from (view.js kitSettings)', () {
      final rows = {for (final r in h.settings) r.key: r};
      expect(rows.keys, ['venue.wifi_name', 'venue.name', 'venue.url', 'direct.on', 'direct.max_copies', 'direct.frames', 'lan_open']);
      expect(rows['venue.name']!.value, 'Σινέ Θησείο');
      expect(rows['venue.name']!.line, 16);
      expect(rows['venue.url']!.refused, isTrue);
      expect(rows['direct.frames']!.refused, isTrue);
      expect(rows['direct.on']!.notSentNow, isNull, reason: 'the setting and the state agree');
      expect(rows['lan_open']!.value, 'open');
    });

    test('a push is shown for 8 s after it finished, then not', () {
      final s = docStatus();
      (s['apply']! as Map<String, Object?>)['finished_ms'] = 120000;
      s['uptime_ms'] = 128000;
      expect(HubStatus.fromJson(s, null).apply!.shownAt(128000), isTrue);
      expect(HubStatus.fromJson(s, null).apply!.shownAt(128001), isFalse);
    });
  });

  group('an older hub', () {
    test('no info, no monitor, no direct, no presentation: defaults and op-app\'s feature rules', () {
      final s = docStatus()
        ..remove('monitor')
        ..remove('direct')
        ..remove('microsd')
        ..remove('presentation')
        ..remove('apply');
      (s['profile']! as Map).remove('presentation_ms');
      (s['usb']! as Map)
        ..remove('port')
        ..remove('card_decided');
      final h = HubStatus.fromJson(s, const {'features': {}});
      expect(h.features.monitorOut, isTrue, reason: 'there unless the hub says false');
      expect(h.features.profiles, isTrue);
      expect(h.features.log, isTrue);
      expect(h.features.monitorBroadcast, isFalse, reason: 'only when the hub says true');
      expect(h.monitor.volume, isNull);
      expect(h.monitor.channel, -1, reason: 'from tools');
      expect(h.direct, isNull);
      expect(h.profile.t, isNull, reason: 'a hub that reports neither shows nothing about T');
      expect(h.usb.port, isNull);
      expect(h.usb.cardDecided, isNull);
      expect(h.settings, isEmpty);
      expect(h.microsdReadOnly, isFalse);
    });

    test('a hub that says what it cannot do', () {
      final h = HubStatus.fromJson(docStatus(), {
        'features': {'monitor_out': false, 'profiles': false, 'log': false, 'routing_check': false, 'multicast': false},
      });
      expect(h.features.monitorOut, isFalse);
      expect(h.features.profiles, isFalse);
      expect(h.features.log, isFalse);
      expect(h.features.routingCheck, isFalse);
      expect(h.features.multicast, isFalse);
    });

    test('the usbauto build before a laptop talked; T held by the hub differs from the profile\'s', () {
      final s = docStatus();
      (s['usb']! as Map)['card_decided'] = false;
      (s['presentation']! as Map)['presentation_ms'] = 0;
      final h = HubStatus.fromJson(s, null);
      expect(h.usb.waitingForLaptop, isTrue);
      expect(h.profile.tDiffers, isTrue);
    });

    test('direct copies: the setting off while copies run, and on while none are sent', () {
      final info = docInfo();
      (info['direct']! as Map)['on'] = false;
      expect(HubStatus.fromJson(docStatus(), info).settings.firstWhere((r) => r.key == 'direct.on').notSentNow, isFalse);
      final s = docStatus();
      (s['direct']! as Map)['on'] = false;
      expect(HubStatus.fromJson(s, docInfo()).settings.firstWhere((r) => r.key == 'direct.on').notSentNow, isTrue);
    });

    test('a broken snapshot does not throw', () {
      final h = HubStatus.fromJson(const {'broadcasts': [7, null, {}], 'transmitters': ['x'], 'usb': 3}, const {});
      expect(h.broadcasts, hasLength(3));
      expect(h.broadcasts[2].index, 3);
      expect(h.transmitters.single.state, 'offline');
      expect(h.usb.inputs, isEmpty);
    });
  });

  group('history between snapshots (view.js)', () {
    test('the peak hold: 1.5 s, then 20 dB a second down to the level', () {
      final p = PeakHold();
      expect(p.update(0, -6), -6);
      expect(p.update(1000, -20), -6, reason: 'held');
      expect(p.update(1500, -20), -6, reason: 'still held at 1.5 s');
      expect(p.update(2000, -20), closeTo(-16, 1e-9), reason: '0.5 s later: 10 dB down');
      expect(p.update(3000, -20), -20, reason: 'never below the level');
      expect(p.update(3100, -3), -3, reason: 'a higher peak at once');
    });

    test('a counter\'s rate: null until a fifth of the window, null after it went back', () {
      final r = CounterRate(60000, 60000);
      expect(r.update(0, 5), isNull);
      expect(r.update(10000, 7), isNull, reason: 'less than 12 s');
      expect(r.update(30000, 11), closeTo(12, 1e-9), reason: '6 in 30 s = 12 a minute');
      expect(r.update(31000, 1), isNull, reason: 'the counter went back (a restart)');
    });

    test('HubDerived: holds per broadcast and input, the transmitters\' rates; a restarted hub starts over', () {
      final d = HubDerived();
      final s = docStatus();
      d.update(HubStatus.fromJson(s, null));
      expect(d.holds, [-6.0, -11.0]);
      expect(d.inputHolds, [-6.0, -120.0]);
      expect(d.txRates[0].slips, isNull);
      expect(d.txRates[1].slips, isNull, reason: 'no status');
      final later = docStatus()..['uptime_ms'] = 124456;
      ((later['broadcasts']! as List)[0] as Map)['hold_dbfs'] = -30.0;
      d.update(HubStatus.fromJson(later, null));
      expect(d.holds[0], -6.0, reason: 'held for 1.5 s');
      final restarted = docStatus()..['uptime_ms'] = 1000;
      ((restarted['broadcasts']! as List)[0] as Map)['hold_dbfs'] = -30.0;
      d.update(HubStatus.fromJson(restarted, null));
      expect(d.holds[0], -30.0, reason: 'a new boot: no old hold');
    });
  });

  group('kit requests (P9)', () {
    test('the form fields and the labels of each action', () {
      final r = KitRequest.route(2, const HubRoute(2, 3), target: 'Cinema EL');
      expect(r.fields, {'broadcast': '2', 'ch': '2', 'ch2': '3'});
      expect(r.label, 'Cinema EL: play USB 3+4 (mono mix)');
      expect(KitRequest.route(1, HubRoute.off).fields, {'broadcast': '1', 'ch': '-1', 'ch2': '-1'});
      expect(KitRequest.route(1, HubRoute.off).label, 'Broadcast 1: play silence');
      expect(const KitRequest(KitCommand.routeReset).fields, {'broadcast': 'all'});
      expect(KitRequest.suggestion(3, apply: true).fields, {'broadcast': '3'});
      expect(KitRequest.monitor(channel: -1).fields, {'channel': '-1'});
      expect(KitRequest.monitor(broadcast: 2, target: 'EL').fields, {'broadcast': '2'});
      expect(KitRequest.monitor(broadcast: 2, target: 'EL').label, 'Local listening: EL as it is sent');
      expect(KitRequest.volume(55).fields, {'volume': '55'});
      expect(const KitRequest(KitCommand.routingTestOn).fields, {'on': '1'});
      expect(KitRequest.profile(KitCommand.profileSave, 'a.ini', text: 'x').fields, {'name': 'a.ini', 'text': 'x'});
      expect(KitRequest.profile(KitCommand.profileSave, 'a.ini', text: 'Ελ').toLog(),
          {'action': 'profile_save', 'command': 'profileSave', 'name': 'a.ini', 'bytes': 4},
          reason: 'never the text, its size in UTF-8 bytes');
    });

    test('what asks during a film: what the audience could hear', () {
      expect([for (final c in KitCommand.values) if (!c.asksDuringFilm) c.name],
          ['routingTestOff', 'monitor', 'monitorVolume', 'suggestionDismiss', 'profileSave', 'profileDelete']);
    });

    test('a refusal in the hub\'s words, with the lockout\'s wait and a refused profile\'s line', () {
      final l = KitControl.refusedOutcome(const KitAnswer(429, {'ok': false, 'error': 'LOCKED_OUT', 'message': 'Too many wrong PINs: wait and try again.', 'retry_after_ms': 59001}));
      expect(l.message, 'Too many wrong PINs: wait and try again. (60 s)');
      expect(l.msg.code, 'kit.locked_out');
      final i = KitControl.refusedOutcome(const KitAnswer(422, {'ok': false, 'error': 'INVALID', 'message': 'broadcast.1.name: 4..32 bytes', 'line': 7}));
      expect(i.message, 'Line 7: broadcast.1.name: 4..32 bytes');
      expect(i.body['line'], 7);
      final s = KitControl.refusedOutcome(const KitAnswer(409, {'ok': false, 'error': 'SHOW_MODE', 'message': 'Show mode is on: leave show mode first.'}));
      expect(s.message, 'Show mode is on: leave show mode first.');
      expect(s.msg.code, 'text', reason: 'the hub\'s own words stay as they are');
    });
  });
}
