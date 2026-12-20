// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The hub's USB sound card among Windows' audio outputs, by its USB ID first, as show.ps1 step 3
/// (docs/research/usb_device_uac.md, ADR-0011): VID 303A, PID 8201 "Inclusia Hub 4ch", 8202
/// "Inclusia Hub 8ch", 8204 "Inclusia Hub 8ch W", 8205 "Inclusia Hub 4ch H2", 8206 "Inclusia Hub 16ch"
/// (ADR-0020's 24-bit card, bench builds only; P11r). The USB ID wins over
/// the Windows name, which anyone can change. P11k: we renamed the box on 2026-10-04 (U15,
/// p4-usb/card-name): same USB IDs, new names; a kit not yet flashed still says "Auracast Hub ...",
/// so every name fallback accepts both, and a card keeps the brand its device reports.
library;

import '../msg.dart';
import 'probes.dart';

class HubCard {
  const HubCard(this.name, this.channels, {this.wide = false});

  final String name;
  final int channels;

  /// The 8-channel "W" build (not the show cards' layout).
  final bool wide;
}

const hubVendorId = '303A';
const hubCards = {
  '8201': HubCard('Inclusia Hub 4ch', 4),
  '8202': HubCard('Inclusia Hub 8ch', 8),
  '8204': HubCard('Inclusia Hub 8ch W', 8, wide: true),
  '8205': HubCard('Inclusia Hub 4ch H2', 4),
  '8206': HubCard('Inclusia Hub 16ch', 16),
};

/// Both brands: "Inclusia Hub 8ch" (p4-usb/card-name) and "Auracast Hub 8ch" (a kit not yet flashed).
final _nameRe = RegExp(r'(Auracast|Inclusia) Hub (16|[48])ch(?:\s+(W|H2)\b)?', caseSensitive: false);

/// A Windows or USB name that looks like one of the hub's cards (either brand), even one not known.
bool looksLikeHubCardName(String? text) => text != null && RegExp('auracast|inclusia', caseSensitive: false).hasMatch(text);

HubCard? _fromName(String? text) {
  final m = text == null ? null : _nameRe.firstMatch(text);
  if (m == null) return null;
  final brand = m[1]!.toLowerCase() == 'auracast' ? 'Auracast' : 'Inclusia';
  final v = m[3]?.toUpperCase();
  return HubCard('$brand Hub ${m[2]}ch${v == null ? '' : ' $v'}', int.parse(m[2]!), wide: v == 'W');
}

/// Which hub card [e] is, and how that was found ([how] in English; [howKind] `usb_id`, `usb_name`
/// or `windows_name`, with [usb] and [usbName], for the operator's language); null for other outputs.
({HubCard card, String how, String howKind, String? usb, String? usbName})? hubCardOf(AudioEndpoint e) {
  final usb = e.usbId?.toUpperCase();
  if (usb != null && usb.startsWith('$hubVendorId:')) {
    final byId = hubCards[usb.substring(5)];
    if (byId != null) {
      // The model from the USB ID; its name as the device says it when that is the same model (an
      // unflashed kit's "Auracast Hub 8ch" stays so: the operator sees it is not updated yet).
      final said = _fromName(e.usbName) ?? _fromName(e.name);
      final card = said != null && said.name.replaceFirst('Auracast', 'Inclusia') == byId.name ? said : byId;
      return (card: card, how: 'its USB ID $usb', howKind: 'usb_id', usb: usb, usbName: e.usbName);
    }
    final byBus = _fromName(e.usbName);
    if (byBus != null) {
      return (card: byBus, how: "its USB name '${e.usbName}' ($usb)", howKind: 'usb_name', usb: usb, usbName: e.usbName);
    }
  }
  final byName = _fromName(e.name);
  if (byName != null) {
    return (
      card: byName,
      how: 'its Windows name${usb == null ? ' (no USB ID readable)' : ' (USB ID $usb)'}',
      howKind: 'windows_name',
      usb: usb,
      usbName: e.usbName,
    );
  }
  return null;
}

/// The values of [how] for a message: how (English), how_kind, usb, usb_name.
Map<String, Object?> hubHowArgs(({HubCard card, String how, String howKind, String? usb, String? usbName}) c) =>
    {'how': c.how, 'how_kind': c.howKind, 'usb': c.usb, 'usb_name': c.usbName};

/// The result of looking for the hub's card with [channels] channels.
class HubSearch {
  const HubSearch({this.endpoint, this.card, this.how, this.howArgs = const {}, this.problemMsg, this.others = const []});

  /// The one card found (active, the right channel count).
  final AudioEndpoint? endpoint;
  final HubCard? card;
  final String? how;

  /// [how]'s values for a message (`hubHowArgs`).
  final Map<String, Object?> howArgs;

  /// Why none was taken (null when [endpoint] is set), in English and as a message.
  String? get problem => problemMsg?.en;
  final Msg? problemMsg;

  /// Every Windows output, for the message.
  final List<AudioEndpoint> others;
}

HubSearch findHubCard(List<AudioEndpoint> endpoints, int channels) {
  final active = endpoints.where((e) => e.active).toList();
  final cards = [
    for (final e in active)
      if (hubCardOf(e) case final c?) (e: e, card: c.card, how: c.how, args: hubHowArgs(c)),
  ];
  final right = cards.where((c) => c.card.channels == channels && !c.card.wide).toList();
  if (right.length == 1) {
    final c = right.single;
    return HubSearch(endpoint: c.e, card: c.card, how: c.how, howArgs: c.args, others: endpoints);
  }
  if (right.length > 1) {
    final list = [for (final c in right) '${c.e.name} = ${c.e.id}'];
    return HubSearch(
        problemMsg: Msg('check.hub_search.many',
            'more than one $channels-channel Inclusia USB sound card: ${list.join(', ')}: put the right one into audio.device in the show file',
            {'channels': channels, 'cards': list}),
        others: endpoints);
  }
  if (cards.isNotEmpty) {
    final o = cards.first;
    return HubSearch(
        problemMsg: Msg('check.hub_search.wrong',
            "found '${o.e.name}' = the ${o.card.name} (by ${o.how}), but the show needs the $channels-channel card",
            {'name': o.e.name, 'card': o.card.name, ...o.args, 'channels': channels}),
        others: endpoints);
  }
  final unknown = active.where((e) => looksLikeHubCardName(e.name) || (e.usbId?.toUpperCase().startsWith(hubVendorId) ?? false));
  if (unknown.isNotEmpty) {
    return HubSearch(
        problemMsg: Msg('check.hub_search.unknown',
            "found '${unknown.first.name}', but not which card it is (no known USB ID or name of Inclusia's cards)", {'name': unknown.first.name}),
        others: endpoints);
  }
  final names = [for (final e in active) e.name];
  return HubSearch(
      problemMsg: Msg('check.hub_search.none',
          "Inclusia's USB sound card is not connected (Windows has: ${active.isEmpty ? 'no audio output' : names.join('; ')})",
          {'outputs': names}),
      others: endpoints);
}
