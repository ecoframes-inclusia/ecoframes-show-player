// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.47.0 (P13): the hub's status for the new Inclusia and Auracast panels: the 4-, 8- and 16-channel cards, one
/// S31 board (A, four slots: our kit today) or two (A and B), and the trouble states of the spec (no link,
/// firmware mismatch, CLIP, the phones full, the encoder card lost with waiting and stopped streams, a silent
/// channel, the airtime OVER, Inclusia offline).
library;

import 'package:player_core/player_core.dart';

/// The names the audience sees, per USB channel (Latin, Greek and Cyrillic: the goldens' font has them).
const fixtureNames = [
  'English', 'Ελληνικά', 'English AD', 'Ελληνικά AD', 'Deutsch', 'Français', 'Español', 'Italiano', //
  'Português', 'Nederlands', 'Svenska', 'Polski', 'Čeština', 'Български', 'Română', 'Magyar',
];
const fixtureLangs = ['eng', 'ell', 'eng', 'ell', 'deu', 'fra', 'spa', 'ita', 'por', 'nld', 'swe', 'pol', 'ces', 'bul', 'ron', 'hun'];

/// The trouble states a fixture can have.
enum Fx { noLinkB, firmwareA, clip, phonesFull, cardLost, airOver, silent, quiet }

Map<String, Object?> _meter(int ch, {bool clip = false, bool silent = false}) => {
      'ch': ch,
      'rms_dbfs': silent ? -120.0 : (clip ? -2.0 : -18.0 - (ch % 5) * 2.5),
      'peak_dbfs': silent ? -120.0 : (clip ? 0.0 : -8.0 - (ch % 5) * 2.0),
      'hold_dbfs': silent ? -120.0 : (clip ? 0.0 : -6.0 - (ch % 5) * 2.0),
      'clips': clip ? 3 : 0,
      'clipping': clip,
      'silent': silent,
    };

Map<String, Object?> _tx(String board, {bool link = true, bool mismatch = false}) => {
      'board': board, 'state': link ? 'ready' : 'offline', 'link_up': link, 'version_mismatch': mismatch, //
      'link_downs': link ? 0 : 3, 'retransmits': 2, 'rejected': 0,
      'info': link ? {'fw': mismatch ? '0.0.9' : '0.1.0', 'role': board, 'chip': 'v0.1', 'bt_addr': board == 'A' ? '7C:DF:A1:E3:31:0A' : '7C:DF:A1:E3:42:1B'} : null,
      'status': link
          ? {
              'age_ms': 400, 'input': 'locked', 'ring_ms': 20.0, 'drift_ppm': 8.4, 'slips': 0, 'inserts': 0, 'resets': 0, //
              'i2s_overruns': 0, 'cpu_enc_pct': 31, 'cpu_other_pct': 9, 'heap_free': 183512, 'tx_power_dbm': 0,
              'slots': [for (var i = 0; i < 4; i++) {'state': 'on_air', 'sent': 120000, 'late': 0}],
            }
          : null,
      'last_event': link ? 'INFO: slot 1 on air' : 'WARN: link lost (no HELLO for 3 s)',
    };

/// 0.52.0 (P18): the plan's roles of the fixture's versions, by version: the first is the film's original, the AD pair.
const fixtureRoles = ['original', 'dub', 'ad', 'ad', 'dub', 'dub', 'kids', 'hoh', 'dub', 'dub', 'dub', 'dub', 'dub', 'dub', 'dub', 'dub'];

/// The status of a kit with a [channels]-channel card (4, 8 or 16) and [boards] S31 boards (1: board A with four
/// broadcasts; 2: A and B, four each, on an 8- or 16-channel card), playing a film, with the trouble states [fx].
/// 0.52.0 (P18): [stereo]: the (0-based) first channels of the versions on a stereo pair (`stereo` and `usb_channel_r`
/// as the hub writes them); [unused]: channels no version plays; [sentMono]: the hub streams planned in stereo that go
/// out in mono now; [roles]: the plan's roles; [captions]: `status.captions.sessions`; [lineOut]: `status.line_out`.
Map<String, Object?> inclusiaStatus(
    {int channels = 16,
    int boards = 1,
    Set<Fx> fx = const {},
    Set<int> stereo = const {},
    Set<int> unused = const {},
    Set<int> sentMono = const {},
    bool roles = false,
    List<Map<String, Object?>>? captions,
    Map<String, Object?>? lineOut}) {
  final nb = boards == 2 && channels >= 8 ? 8 : 4;
  final clipCh = fx.contains(Fx.clip) ? 1 : -1;
  final silentCh = fx.contains(Fx.silent) ? 5 % channels : -1;
  // The versions over the channels in order: (first channel, second channel of a pair or -1).
  final versions = <(int, int)>[
    for (var c = 0; c < channels; c++)
      if (!unused.contains(c) && !stereo.contains(c - 1)) (c, stereo.contains(c) ? c + 1 : -1),
  ];
  Map<String, Object?> plan(int v, int ch, int chR) => {
        if (roles) 'role': fixtureRoles[v],
        if (chR >= 0) ...{'stereo': true, 'usb_channel_r': chR},
      };
  final bc = [
    for (final (i, (ch, chR)) in versions.take(nb).indexed)
      {
        'index': i + 1, 'enabled': true, 'name': fixtureNames[i], 'lang': fixtureLangs[i], 'program_info': fixtureNames[i], //
        'preset': i < 4 ? '48_2_1' : '24_2_1', 'board': i < 4 ? 'A' : 'B', 'slot': i % 4, 'usb_channel': ch, 'mix': chR >= 0, 'mix_with': chR >= 0 ? chR : 0,
        'encrypted': false, 'route': {'ch': ch, 'ch2': chR}, 'route_live': false,
        'air': (i >= 4 && fx.contains(Fx.noLinkB)) ? 'no_link' : 'on_air',
        'rms_dbfs': ch == clipCh ? -2.0 : -20.0, 'peak_dbfs': ch == clipCh ? 0.0 : -9.0, 'hold_dbfs': ch == clipCh ? 0.0 : -7.0,
        'clips': ch == clipCh ? 3 : 0, 'clipping': ch == clipCh, 'silent': false, 'finding': null,
        ...plan(i, ch, chR),
      },
  ];
  // The phone-only streams on the channels after the broadcasts (5..16 on the 16-channel card).
  final lost = fx.contains(Fx.cardLost);
  final phones = [
    for (final (i, (ch, chR)) in versions.skip(nb).indexed)
      {
        'index': i + 1, 'stream': 5 + i, 'enabled': true, 'name': fixtureNames[nb + i], 'lang': fixtureLangs[nb + i], //
        'program_info': fixtureNames[nb + i], 'usb_channel': ch, 'mix': chR >= 0, 'mix_with': chR, 'group': '239.255.10.${5 + i}:${5012 + 2 * i}',
        'air': 'on_air', 'copies': fx.contains(Fx.phonesFull) ? 2 : (i % 3 == 2 ? 0 : 3 + i),
        ...plan(nb + i, ch, chR),
      },
  ];
  // The streams in stereo now: every version planned so but those of [sentMono] (a fixture with no stereo: no field).
  final stereoStreams = {
    for (final b in bc) if (b['stereo'] == true) b['index']! as int,
    for (final p in phones) if (p['stereo'] == true) p['stream']! as int,
  };
  // After an encoder-card loss (docs/multicast.md "The hub's fallback load", K = 4): stream 1 at once, 2..4 wait,
  // 5.. ended.
  Map<String, Object?> stream(int s, bool enabled) {
    final quiet = fx.contains(Fx.quiet) && s == 2;
    final (source, sound) = !enabled
        ? ('off', 'off')
        : quiet
            ? ('none', 'active')
            : lost
                ? (s == 1 ? ('hub', 'active') : (s <= 4 ? ('hub', 'not_sent') : ('off', 'off')))
                : (fx.contains(Fx.cardLost) ? ('hub', 'active') : ('encoder', 'active'));
    return {
      'enabled': enabled, 'packets': 186000, 'errors': 0, 'source': source, 'health': quiet ? 'missing' : 'ok', 'sound': sound, 'shared_with': 0,
      if (stereoStreams.isNotEmpty) 'channels': stereoStreams.contains(s) && !sentMono.contains(s) ? 2 : 1,
    };
  }

  final full = fx.contains(Fx.phonesFull);
  final perBc = [for (var i = 0; i < 4; i++) full ? 10 : [14, 18, 5, 4][i]];
  final perPhone = [for (final p in phones) p['copies']! as int];
  final copies = perBc.fold<int>(0, (a, b) => a + b) + perPhone.fold<int>(0, (a, b) => a + b);
  return {
    'api': 1, 'simulated': false, 'uptime_ms': 3723000, 'state': 'on_air', 'on_air': true, 'mode': 'normal',
    'usb': {
      'mounted': true, 'state': 'streaming', 'channels': channels, 'card': 'Inclusia Hub ${channels}ch', 'fifo_ms': 8.0, //
      'feedback_hz': 48000.041, 'underruns': 0,
      'inputs': [for (var c = 0; c < channels; c++) _meter(c, clip: c == clipCh, silent: c == silentCh)],
    },
    'broadcasts': bc,
    'routing_check': {'running': false, 'windows': 0},
    'transmitters': [
      _tx('A', mismatch: fx.contains(Fx.firmwareA)),
      if (boards == 2) _tx('B', link: !fx.contains(Fx.noLinkB)),
    ],
    'multicast': {
      'enabled': true, 'eth_up': true, 'ip': '192.168.50.10', 'running': true, 'dropped_blocks': 0, //
      'streams': [for (var s = 1; s <= 4; s++) stream(s, true)],
      if (phones.isNotEmpty) 'phone_streams': [for (final p in phones) stream(p['stream']! as int, true)],
      'encoder': {
        'state': lost ? 'lost' : 'up', 'channels': 16, 'streams': lost ? 0 : 4 + phones.length, 'kbps': lost ? 0 : 96, //
        'load_permille': lost ? 0 : 640, 'losses': lost ? 1 : 0,
      },
    },
    if (phones.isNotEmpty) 'phone_streams': phones,
    'plan': {
      'streams': 4 + phones.length, 'planned': 4 + phones.length, 'hub_encoded': lost ? 1 : 0, 'laptop_encoded': 0, 'quiet': 0, //
      'bitrate_kbps': 64, 'complexity': 2, 'quality': 'auto', 'reason': fx.contains(Fx.airOver) ? 'airtime' : 'cpu', 'laptop': 'off',
      'text': 'Plan: ${4 + phones.length} phone streams.',
      'card_encoded': lost ? 0 : 4 + phones.length, 'card_kbps': lost ? 0 : 96, 'air_rate_mbps': 24,
      'air_permille': fx.contains(Fx.airOver) ? 1180 : 460, 'air_over': fx.contains(Fx.airOver), 'air_since_ms': 3600000,
    },
    'tools': {'routing_test': false, 'monitor_channel': -1, 'monitor_broadcast': 2},
    'profile': {'name': 'Cinema', 'extra_delay_ms': 0, 'tx_power_dbm': 0, 'mode': 'normal', 'input_channels': channels, 'presentation_ms': 500},
    'profile_source': 'cinema.ini',
    'apply': null,
    'pending': null,
    'pending_result': null,
    'monitor': {'ready': true, 'channel': -1, 'broadcast': 2, 'no_source': false, 'volume': 60},
    'direct': {
      'on': true, 'port': 5000, 'copies': full ? 116 : copies, 'peak': full ? 116 : copies, 'cap': full ? 116 : 250, 'full': full, //
      'per_broadcast': perBc, 'per_phone_stream': perPhone,
      'accepted': 120, 'refused': full ? 6 : 0, 'refused_full': full ? 6 : 0, 'expired': 4, 'send_errors': 0,
    },
    'microsd': {'mounted': true, 'read_only': false},
    'presentation': {
      'presentation_ms': 500, 'announced_ms': 468,
      'auracast': {'latency_us': 131000, 'source': 'measured', 'stored': true, 'delay_us': 369000, 'late_us': 0},
    },
    if (captions != null) 'captions': {'on_air': true, 'stored_bytes': 170640, 'sessions': captions, 'upload': null, 'timeline': null},
    'line_out': ?lineOut,
  };
}

Map<String, Object?> inclusiaInfo({int channels = 16, bool lineOut = false}) => {
      if (lineOut) 'line_out': {'present': true, 'kind': 'line_stereo', 'outputs': 2, 'chip': 'PCM5122', 'level': true, 'text': 'Line out, stereo (PCM5122).'},
      'api': 1, 'firmware': '0.1.0', 'simulated': false, 'needs_pin': false, 'pin_set': false, 'usb_channels': channels, //
      'usb_card': 'Inclusia Hub ${channels}ch',
      'features': {
        'monitor_out': true, 'monitor_broadcast': true, 'multicast': true, 'routing_check': true, 'events': true, //
        'profiles': true, 'log': true, 'show_plan': true, 'encoder_card': true,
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

/// The kit as the client makes it from [inclusiaStatus] (with the derived alarms); [online] false: the last status.
KitView inclusiaKit(
    {int channels = 16,
    int boards = 1,
    Set<Fx> fx = const {},
    bool online = true,
    bool filmPlaying = true,
    Set<int> stereo = const {},
    Set<int> unused = const {},
    Set<int> sentMono = const {},
    bool roles = false,
    List<Map<String, Object?>>? captions,
    Map<String, Object?>? lineOut}) {
  final v = kitViewFrom(
          inclusiaStatus(channels: channels, boards: boards, fx: fx, stereo: stereo, unused: unused, sentMono: sentMono, roles: roles, captions: captions, lineOut: lineOut),
          inclusiaInfo(channels: channels, lineOut: lineOut != null),
          url: Uri.parse('http://127.0.0.1:8810'), now: DateTime(2026, 10, 26, 20, 47, 2), filmPlaying: filmPlaying)
      .withFeed(KitFeed.events, null);
  if (online) return v;
  return KitView(
    configured: true,
    url: v.url,
    online: false,
    error: 'no answer within 1.5 s',
    offlineSince: DateTime(2026, 10, 26, 20, 46, 40),
    updated: v.updated,
    state: v.state,
    onAir: v.onAir,
    card: v.card,
    usbState: v.usbState,
    usbChannels: v.usbChannels,
    broadcasts: v.broadcasts,
    directOn: v.directOn,
    phones: v.phones,
    feed: KitFeed.events,
    hub: v.hub,
  );
}
