// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.49.0 (P15, our item 26a, 2026-10-27): THE SCREEN BY ITS NAME. The show file keeps, by addition,
/// `projector.screen_id` (the projector display's EDID identity as Windows reports it: the friendly name, the maker's
/// three-letter code, the product code, the serial where present) next to `projector.screen` (the number). When mpv
/// starts, the display with that identity is used even if Windows renumbered the screens, with one calm line (The
/// projector is now display 2); no match = the number as before plus a WARN in the pre-show check; several matches
/// (two identical projectors) = the number decides.
///
/// Also the pairing of item 26b: the HDMI display's maker (EDID `SEC` = Seiko Epson, friendly name `EPSON PJ`) against
/// the network projector's PJLink INF1 (`EPSON`).
library;

import '../checks/probes.dart';
import '../msg.dart';
import '../show/show.dart' show ProjectorConfig;

/// A display's EDID identity, as Windows reports it (QueryDisplayConfig's target name and the EDID in the registry).
class ScreenIdentity {
  const ScreenIdentity({this.name = '', this.maker = '', this.product = '', this.serial = ''});

  /// Windows' friendly name of the monitor (`EPSON PJ`, `DELL U2419H`); empty when unknown.
  final String name;

  /// The EDID maker code: three capital letters (`SEC` = Seiko Epson, `DEL` = Dell); empty when unknown.
  final String maker;

  /// The EDID product code: four hex digits in capitals (`0A12`); empty when unknown.
  final String product;

  /// The EDID serial (the serial descriptor's text, else the 32-bit number); empty when the display has none.
  final String serial;

  bool get isEmpty => name.isEmpty && maker.isEmpty && product.isEmpty && serial.isEmpty;

  /// `EPSON PJ (SEC 0A12)`.
  String get label {
    final code = [maker, product].where((x) => x.isNotEmpty).join(' ');
    if (name.isEmpty) return code.isEmpty ? '?' : code;
    return code.isEmpty ? name : '$name ($code)';
  }

  /// The same display: maker, product and serial when both have a serial; else maker and product (and the name
  /// when both have one); without codes, the name alone.
  bool sameAs(ScreenIdentity o) {
    if (isEmpty || o.isEmpty) return false;
    final codes = maker.isNotEmpty && o.maker.isNotEmpty;
    if (codes) {
      if (maker != o.maker) return false;
      if (product.isNotEmpty && o.product.isNotEmpty && product != o.product) return false;
      if (serial.isNotEmpty && o.serial.isNotEmpty) return serial == o.serial;
      if (name.isNotEmpty && o.name.isNotEmpty) return name.toLowerCase() == o.name.toLowerCase();
      return product.isNotEmpty && product == o.product;
    }
    return name.isNotEmpty && name.toLowerCase() == o.name.toLowerCase();
  }

  /// `projector.screen_id` as the show file has it.
  Map<String, Object?> toJson() => {
        if (name.isNotEmpty) 'name': name,
        if (maker.isNotEmpty) 'maker': maker,
        if (product.isNotEmpty) 'product': product,
        if (serial.isNotEmpty) 'serial': serial,
      };

  /// Null when [j] is not an object with at least one of the keys (an unknown shape is ignored, never a problem).
  static ScreenIdentity? fromJson(Object? j) {
    if (j is! Map) return null;
    String s(String k) => j[k] is String ? (j[k] as String).trim() : '';
    final id = ScreenIdentity(name: s('name'), maker: s('maker').toUpperCase(), product: s('product').toUpperCase(), serial: s('serial'));
    return id.isEmpty ? null : id;
  }

  @override
  bool operator ==(Object other) =>
      other is ScreenIdentity && other.name == name && other.maker == maker && other.product == product && other.serial == serial;

  @override
  int get hashCode => Object.hash(name, maker, product, serial);

  @override
  String toString() => 'ScreenIdentity($label${serial.isEmpty ? '' : ' #$serial'})';
}

/// The three letters of an EDID maker id (bytes 8-9 of the EDID, big-endian: 0 + three 5-bit letters, 1 = A).
String edidMakerFromWord(int bigEndianWord) {
  final w = bigEndianWord & 0xffff;
  final out = StringBuffer();
  for (final shift in const [10, 5, 0]) {
    final c = (w >> shift) & 31;
    if (c < 1 || c > 26) return '';
    out.writeCharCode(64 + c);
  }
  return out.toString();
}

/// The serial of an EDID block (128 bytes or more): the serial descriptor's text (tag FF), else the 32-bit serial
/// number (bytes 12-15, little-endian) when it is not 0; empty without either.
String edidSerial(List<int> edid) {
  if (edid.length < 128) return '';
  for (final at in const [54, 72, 90, 108]) {
    if (edid[at] == 0 && edid[at + 1] == 0 && edid[at + 2] == 0 && edid[at + 3] == 0xff) {
      final text = String.fromCharCodes(edid.sublist(at + 5, at + 18).takeWhile((b) => b != 0x0a && b != 0)).trim();
      if (text.isNotEmpty) return text;
    }
  }
  final n = edid[12] | (edid[13] << 8) | (edid[14] << 16) | (edid[15] << 24);
  return n == 0 ? '' : '$n';
}

/// The maker's code and the product from a monitor's device path (`\\?\DISPLAY#SEC0A12#5&1a2b&0&UID4352#{...}`):
/// null when the path is not one.
({String maker, String product})? makerFromDevicePath(String path) {
  final m = RegExp(r'DISPLAY#([A-Za-z]{3})([0-9A-Fa-f]{4})#', caseSensitive: false).firstMatch(path);
  return m == null ? null : (maker: m[1]!.toUpperCase(), product: m[2]!.toUpperCase());
}

/// EDID maker codes of projector makers and the word PJLink INF1 uses for them (lower case). The codes are the PNP
/// ids as published; the pairs marked UNCONFIRMED in the design notes of the player are best knowledge until a real projector
/// shows them. A profile's `match.edidMaker` adds more (projector_profile.dart).
const Map<String, String> edidMakers = {
  'SEC': 'epson', // Seiko Epson (our EB-L530U: EPSON PJ / SEC)
  'EPS': 'epson',
  'NEC': 'nec',
  'SHP': 'sharp',
  'MEI': 'panasonic', // Matsushita
  'PNS': 'panasonic',
  'SNY': 'sony',
  'BNQ': 'benq',
  'OTM': 'optoma',
  'OPT': 'optoma',
  'CHR': 'christie',
  'BCO': 'barco',
  'BAR': 'barco',
  'VSC': 'viewsonic',
  'ACR': 'acer',
  'HIT': 'hitachi',
  'MAX': 'maxell',
  'CAN': 'canon',
  'JVC': 'jvc',
  'RIC': 'ricoh',
  'CAS': 'casio',
};

/// The display [screen] and a projector whose PJLink INF1 is [inf1] are the same maker: the maker word of INF1 in
/// the EDID name (`EPSON PJ` for `EPSON`), or the EDID maker code standing for that maker ([extraCodes]: a
/// profile's codes -> its maker word). False when either side is unknown.
bool sameMaker(ScreenIdentity? screen, String? inf1, {Map<String, String> extraCodes = const {}}) {
  if (screen == null || inf1 == null) return false;
  final word = inf1.trim().toLowerCase().split(RegExp(r'\s+')).first;
  if (word.isEmpty) return false;
  if (screen.name.toLowerCase().split(RegExp(r'[^a-z0-9]+')).contains(word)) return true;
  final m = extraCodes[screen.maker] ?? edidMakers[screen.maker];
  return m != null && (m == word || word.startsWith(m) || m.startsWith(word));
}

/// How the projector's display was chosen.
enum ScreenHow {
  /// No identity kept: the number as before.
  number,

  /// The identity is on the display of that number.
  matched,

  /// The identity is on another display now: that one is used.
  renumbered,

  /// No display has the identity: the number as before, and a WARN.
  missing,

  /// Several displays have it (two identical projectors): the number decides.
  several,
}

/// The display mpv uses and what to tell the operator.
class ScreenChoice {
  const ScreenChoice({this.index, required this.how, this.note, this.warn, this.identity});

  /// The display (0 = the first); null = mpv's choice (no number and no match).
  final int? index;
  final ScreenHow how;

  /// The calm line (The projector is now display 2), for the show log and the panel; null = nothing to tell.
  final Msg? note;

  /// The pre-show check's WARN (the projector EPSON PJ is not connected; display 1 is another screen).
  final Msg? warn;

  /// The identity looked for.
  final ScreenIdentity? identity;

  @override
  String toString() => 'ScreenChoice($index, ${how.name})';
}

/// The display for a show's [number] and [identity] among Windows' [displays] (empty: not known = the number).
ScreenChoice chooseScreen({required int? number, required ScreenIdentity? identity, required List<DisplayInfo> displays}) {
  if (identity == null || identity.isEmpty || displays.isEmpty) return ScreenChoice(index: number, how: ScreenHow.number, identity: identity);
  final matches = [for (final d in displays) if (d.identity != null && d.identity!.sameAs(identity)) d.index];
  if (matches.isEmpty) {
    final other = number == null || number < 0 || number >= displays.length ? null : displays[number].identity;
    return ScreenChoice(
      index: number,
      how: ScreenHow.missing,
      identity: identity,
      warn: number == null
          ? Msg('projector.screen_missing_none', 'The projector ${identity.label} is not connected (no display has its name)', {'name': identity.label})
          : Msg(
              'projector.screen_missing',
              'The projector ${identity.label} is not connected; display $number is another screen'
                  '${other == null || other.isEmpty ? '' : ' (${other.label})'}',
              {'name': identity.label, 'n': number, 'other': other?.label}),
    );
  }
  if (matches.length > 1) {
    return ScreenChoice(index: number ?? matches.first, how: ScreenHow.several, identity: identity);
  }
  final i = matches.single;
  if (i == number) return ScreenChoice(index: i, how: ScreenHow.matched, identity: identity);
  return ScreenChoice(
    index: i,
    how: ScreenHow.renumbered,
    identity: identity,
    note: Msg('projector.screen_moved', 'The projector is now display $i', {'n': i, 'was': number, 'name': identity.label}),
  );
}

/// 0.49.0 (P15, item 26a): `projector.screen_id` (kept in the projector object's own keys: an addition, old players
/// keep it untouched).
extension ProjectorScreenId on ProjectorConfig {
  static const key = 'screen_id';

  /// The projector display's identity; null when the show has none (or not this shape).
  ScreenIdentity? get screenId => ScreenIdentity.fromJson(extra[key]);
}
