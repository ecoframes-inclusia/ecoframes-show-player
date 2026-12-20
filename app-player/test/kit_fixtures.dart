// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The hub's status for the P9 kit panels' tests and goldens: the demo kit of support.dart
/// (`kitOnline`: 4 channels, three broadcasts on air, 37 phones, T 500) and a busier one (the
/// laptop's layout mixed up, a live route, a clipping broadcast, the hub full of phones, one S31
/// without its link, a profile push on its way).
library;

import 'package:player_core/player_core.dart';

Map<String, Object?> _bc(int i, String name, String lang, String info,
        {bool enabled = true,
        int ch = -1,
        int ch2 = -1,
        int? profileCh,
        bool mix = false,
        int mixWith = 0,
        String air = 'on_air',
        double rms = -20,
        double peak = -9,
        double hold = -7,
        bool clipping = false,
        bool silent = false,
        Map<String, Object?>? finding}) =>
    {
      'index': i, 'enabled': enabled, 'name': name, 'lang': lang, 'program_info': info, 'preset': '24_2_1', //
      'board': i <= 2 ? 'A' : 'B', 'slot': (i - 1) % 2, 'usb_channel': profileCh ?? ch, 'mix': mix, 'mix_with': mixWith,
      'encrypted': false, 'route': {'ch': ch, 'ch2': ch2}, 'route_live': profileCh != null && (profileCh != ch || ch2 >= 0) && !mix,
      'air': enabled ? air : 'off', 'rms_dbfs': rms, 'peak_dbfs': peak, 'hold_dbfs': hold, 'clips': clipping ? 3 : 0,
      'clipping': clipping, 'silent': silent, 'finding': finding,
    };

Map<String, Object?> _tx(String board, {bool link = true, String state = 'ready', bool mismatch = false, double drift = 12.3}) => {
      'board': board, 'state': state, 'link_up': link, 'version_mismatch': mismatch, 'link_downs': link ? 0 : 2, //
      'retransmits': 3, 'rejected': 0,
      'info': link ? {'fw': mismatch ? '0.0.9' : '0.1.0', 'role': board, 'chip': 'v0.1', 'bt_addr': board == 'A' ? '7C:DF:A1:E3:31:0A' : '7C:DF:A1:E3:42:1B'} : null,
      'status': link
          ? {
              'age_ms': 400, 'input': 'locked', 'ring_ms': 20.0, 'drift_ppm': drift, 'slips': 0, 'inserts': 0, 'resets': 0, //
              'i2s_overruns': 0, 'cpu_enc_pct': 22, 'cpu_other_pct': 9, 'heap_free': 183512, 'tx_power_dbm': 0,
              'slots': [
                {'state': 'on_air', 'sent': 120000, 'late': 0},
                {'state': 'on_air', 'sent': 119998, 'late': 1},
              ],
            }
          : null,
      'last_event': link ? 'INFO: slot 1 on air' : 'WARN: link lost (no HELLO for 3 s)',
    };

/// The demo kit (support.dart `kitOnline`): what Setup shows by default. No `usb.port`, as an older
/// hub, so the compact Kit panel reads as before P9.
Map<String, Object?> demoStatusJson({String state = 'on_air'}) => {
      'api': 1, 'simulated': false, 'uptime_ms': 3723000, 'state': state, 'on_air': true, 'mode': state == 'show' ? 'show' : 'normal',
      'usb': {
        'mounted': true, 'state': 'streaming', 'channels': 4, 'card': 'Inclusia Hub 4ch', 'fifo_ms': 8.0, //
        'feedback_hz': 48000.041, 'underruns': 0,
        'inputs': [
          {'ch': 0, 'rms_dbfs': -21.4, 'peak_dbfs': -9.8, 'hold_dbfs': -7.2, 'clips': 0, 'clipping': false, 'silent': false},
          {'ch': 1, 'rms_dbfs': -20.9, 'peak_dbfs': -9.1, 'hold_dbfs': -6.5, 'clips': 0, 'clipping': false, 'silent': false},
          {'ch': 2, 'rms_dbfs': -26.0, 'peak_dbfs': -14.3, 'hold_dbfs': -12.0, 'clips': 0, 'clipping': false, 'silent': false},
          {'ch': 3, 'rms_dbfs': -120.0, 'peak_dbfs': -120.0, 'hold_dbfs': -120.0, 'clips': 0, 'clipping': false, 'silent': true},
        ],
      },
      'broadcasts': [
        _bc(1, 'Cinema Original', 'eng', 'Original version', ch: 0, rms: -21.4, peak: -9.8, hold: -7.2),
        _bc(2, 'Cinema EL', 'ell', 'Ελληνικά', ch: 1, rms: -20.9, peak: -9.1, hold: -6.5),
        _bc(3, 'Audio description', 'ell', 'Ακουστική περιγραφή', ch: 2, rms: -26.0, peak: -14.3, hold: -12.0),
        _bc(4, 'Kids', 'ell', 'Παιδική εκδοχή', enabled: false, ch: 3, rms: -120, peak: -120, hold: -120, silent: true),
      ],
      'routing_check': {'running': true, 'windows': 64},
      'transmitters': [_tx('A'), _tx('B', drift: -4.1)],
      'multicast': {
        'enabled': true, 'eth_up': true, 'ip': '192.168.50.10', 'running': true, 'dropped_blocks': 0, //
        'streams': [
          {'enabled': true, 'packets': 186000, 'errors': 0},
          {'enabled': true, 'packets': 186000, 'errors': 0},
          {'enabled': true, 'packets': 186000, 'errors': 0},
          {'enabled': false, 'packets': 0, 'errors': 0},
        ],
      },
      'tools': {'routing_test': false, 'monitor_channel': -1, 'monitor_broadcast': 0},
      'profile': {'name': 'Cinema', 'extra_delay_ms': 0, 'tx_power_dbm': 0, 'mode': 'normal', 'input_channels': 4, 'presentation_ms': 500},
      'profile_source': 'cinema.ini',
      'apply': null,
      'pending': null,
      'pending_result': null,
      'monitor': {'ready': true, 'channel': -1, 'broadcast': 0, 'no_source': false, 'volume': 70},
      'direct': {
        'on': true, 'port': 5000, 'copies': 37, 'peak': 41, 'cap': 250, 'full': false, 'per_broadcast': [14, 18, 5, 0], //
        'accepted': 52, 'refused': 0, 'refused_full': 0, 'expired': 15, 'send_errors': 0,
      },
      'microsd': {'mounted': true, 'read_only': false},
      'presentation': {'presentation_ms': 500, 'announced_ms': 468},
    };

Map<String, Object?> demoInfoJson({bool simulated = false}) => {
      'api': 1, 'firmware': '0.1.0', 'simulated': simulated, 'needs_pin': false, 'pin_set': false, 'usb_channels': 4, //
      'usb_card': 'Inclusia Hub 4ch',
      'features': {
        'monitor_out': true, 'monitor_broadcast': true, 'multicast': true, 'routing_check': true, 'events': true, //
        'profiles': true, 'log': true,
      },
      'usb_card_decided': true,
      'venue': {
        'wifi_name': 'Cinema Wi-Fi', 'name': 'EcoFrames', 'url': 'http://ecoframes.gr', //
        'source': {'wifi_name': 'default', 'name': 'default', 'url': 'default'},
        'line': {'wifi_name': 0, 'name': 0, 'url': 0},
      },
      'lan_open': true,
      'direct': {
        'on': true, 'max_copies': 250, 'frames': 1, //
        'source': {'on': 'control.ini', 'max_copies': 'default', 'frames': 'default'},
        'line': {'on': 21, 'max_copies': 0, 'frames': 0},
      },
    };

HubStatus demoHub() => HubStatus.fromJson(demoStatusJson(), demoInfoJson());

/// The busy kit: the laptop sends the 8-channel card's stereo pairs to the 4-channel hub (the routing
/// check finds the split pairs and suggests the mixes), Cinema EL already moved to USB 3+4 by hand
/// (amber), Cinema Original clipping, 30 of 30 phones (full, 4 refused), S31 #2 without its link, S31 #1
/// with an older firmware, a profile push half done, the speaker on Cinema EL, the routing test on,
/// a refused control.ini value; [show]: show mode with "Leave show mode" waiting for a tap (api_sim).
Map<String, Object?> busyStatusJson({bool show = false}) {
  final s = demoStatusJson(state: show ? 'show' : 'on_air');
  (s['usb']! as Map<String, Object?>)
    ..['port'] = 'USB-A port 1'
    ..['card_decided'] = true
    ..['inputs'] = [
      {'ch': 0, 'rms_dbfs': -2.4, 'peak_dbfs': 0.0, 'hold_dbfs': 0.0, 'clips': 3, 'clipping': true, 'silent': false},
      {'ch': 1, 'rms_dbfs': -19.0, 'peak_dbfs': -8.0, 'hold_dbfs': -6.0, 'clips': 0, 'clipping': false, 'silent': false},
      {'ch': 2, 'rms_dbfs': -22.0, 'peak_dbfs': -11.0, 'hold_dbfs': -9.5, 'clips': 0, 'clipping': false, 'silent': false},
      {'ch': 3, 'rms_dbfs': -22.5, 'peak_dbfs': -11.5, 'hold_dbfs': -10.0, 'clips': 0, 'clipping': false, 'silent': false},
    ];
  s['broadcasts'] = [
    _bc(1, 'Cinema Original', 'eng', 'Original version', ch: 0, rms: -2.4, peak: 0, hold: 0, clipping: true, finding: {
      'kind': 'PAIR_SPLIT', 'ch': 0, 'ch2': -1, 'other': 2, 'suggest': {'ch': 0, 'ch2': 1}, 'dismissed': false,
      'text': 'Cinema Original and Cinema EL play the two halves of the stereo pair USB 1+2. Suggested: USB 1+2 (mono mix).',
    }),
    _bc(2, 'Cinema EL', 'ell', 'Ελληνικά', ch: 2, ch2: 3, profileCh: 1, rms: -22, peak: -11, hold: -9.5),
    _bc(3, 'Audio description', 'ell', 'Ακουστική περιγραφή', ch: 2, rms: -22, peak: -11, hold: -9.5, finding: {
      'kind': 'DUPLICATE', 'ch': 2, 'ch2': -1, 'other': 2, 'suggest': null, 'dismissed': false,
      'text': 'Audio description carries the same audio as Cinema EL. Choose a source.',
    }),
    _bc(4, 'Kids', 'ell', 'Παιδική εκδοχή', ch: 3, air: 'no_link', rms: -22.5, peak: -11.5, hold: -10),
  ];
  s['transmitters'] = [_tx('A', mismatch: true), _tx('B', link: false, state: 'offline')];
  s['tools'] = {'routing_test': !show, 'monitor_channel': -1, 'monitor_broadcast': 2};
  s['monitor'] = {'ready': true, 'channel': -1, 'broadcast': 2, 'no_source': false, 'volume': 55};
  s['apply'] = {
    'id': 4, 'what': 'Profile "cinema"', 'started_ms': 3720000, 'finished_ms': 0,
    'boards': [
      {'board': 'A', 'state': 'done'},
      {'board': 'B', 'state': 'waiting'},
    ],
  };
  s['direct'] = {
    'on': true, 'port': 5000, 'copies': 30, 'peak': 30, 'cap': 30, 'full': true, 'per_broadcast': [9, 14, 4, 3], //
    'accepted': 41, 'refused': 6, 'refused_full': 4, 'expired': 11, 'send_errors': 2,
  };
  if (show) {
    s['pending'] = {'id': 7, 'action': 'show_mode', 'what': 'Leave show mode', 'expires_ms': 52000, 'origin': 'lan 127.0.0.1 show-player/0.10.0'};
  }
  return s;
}

Map<String, Object?> busyInfoJson({bool simulated = false}) {
  final i = demoInfoJson(simulated: simulated);
  i['usb_port'] = 'USB-A port 1';
  i['venue'] = {
    'wifi_name': 'Σινέ Θησείο Wi-Fi', 'name': 'Σινέ Θησείο', 'url': 'http://ecoframes.gr', //
    'source': {'wifi_name': 'control.ini', 'name': 'control.ini', 'url': 'invalid'},
    'line': {'wifi_name': 15, 'name': 16, 'url': 18},
  };
  i['direct'] = {
    'on': true, 'max_copies': 30, 'frames': 1, //
    'source': {'on': 'control.ini', 'max_copies': 'control.ini', 'frames': 'default'},
    'line': {'on': 21, 'max_copies': 22, 'frames': 0},
  };
  return i;
}

/// [status] and [info] as the kit client makes them (with the derived alarms).
KitView viewOf(Map<String, Object?> status, Map<String, Object?> info, {bool online = true}) {
  final v = kitViewFrom(status, info, url: Uri.parse('http://127.0.0.1:8810'), now: DateTime(2026, 10, 1, 21, 47, 2))
      .withFeed(KitFeed.events, null);
  if (online) return v;
  return KitView(
    configured: true,
    url: v.url,
    online: false,
    error: 'no answer within 1.5 s',
    offlineSince: DateTime(2026, 10, 1, 21, 46, 40),
    updated: v.updated,
    state: v.state,
    onAir: v.onAir,
    card: v.card,
    usbState: v.usbState,
    broadcasts: v.broadcasts,
    directOn: v.directOn,
    phones: v.phones,
    feed: KitFeed.events,
    hub: v.hub,
  );
}

/// P11s: the loaded film's planned names on the busy kit's four broadcasts, one in each state (the
/// Broadcasts panel, its golden and the guide's picture).
const demoNamesPlan = NamesPlan('Rio, 2026', [
  PlannedName(index: 1, phone: false, slot: 'INT', live: 'Cinema Original', planned: 'Cinema EN', programInfo: 'English · original', state: PlannedState.applied),
  PlannedName(
      index: 2,
      phone: false,
      slot: 'PT',
      live: 'Cinema EL',
      planned: 'Cinema PT-BR',
      programInfo: 'Português (Brasil) · dublagem',
      state: PlannedState.waiting,
      why: Msg('names.gate.usb_sound', 'Inclusia hears sound on USB 3', {
        'channels': [3],
      })),
  PlannedName(
      index: 3,
      phone: false,
      slot: 'AD',
      live: 'Cinema AD',
      planned: 'Cinema PT-BR AD',
      programInfo: 'Português (Brasil) · audiodescrição',
      state: PlannedState.notConfirmed,
      why: Msg('names.why.unconfirmed', 'its sound versions are not confirmed (Sound and languages)')),
  PlannedName(
      index: 4,
      phone: false,
      slot: 'KIDS',
      live: 'Cinema KIDS',
      planned: 'Cinema EN 2',
      programInfo: 'English · original (no own version)',
      state: PlannedState.notApplied,
      why: Msg('names.gate.playing', 'the film has started')),
]);
