// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// DCPs (0.37.0, P12d; ADR-0027 point 4): the playlist's DCP line, the item's Convert DCP… window, the Show file
/// menu's Add a DCP folder…. English here, Greek in [DcpTextEl] (dcp_strings_el.dart: every member overridden;
/// test/dcp_window_test.dart checks it).
library;

import 'package:player_core/player_core.dart';

class DcpText {
  const DcpText();

  /// "about 21 h", "about 40 min", "under a minute".
  String span(double s) {
    if (s < 60) return 'under a minute';
    final m = (s / 60).round();
    if (m < 60) return 'about $m min';
    final h = m ~/ 60, r = m % 60;
    return r == 0 ? 'about $h h' : 'about $h h $r min';
  }

  String duration(double s) {
    final t = s.round();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t ~/ 3600}:${two(t ~/ 60 % 60)}:${two(t % 60)}';
  }

  String gb(int bytes) => bytes >= 1e9 ? '${(bytes / 1e9).toStringAsFixed(1)} GB' : '${(bytes / 1e6).toStringAsFixed(1)} MB';

  String get addFolder => 'Add a DCP folder…';
  // 0.42.2 (P12k, our report of 2026-10-15): Add DCP folder above the playlist, the Add films dialog's
  // filter, a folder that holds several DCPs.
  String get addButton => 'Add DCP folder';
  String get addButtonTip => 'Add a DCP: choose its folder (the one with the ASSETMAP), or a folder that holds several DCPs';
  String get pickFilter => 'DCP (any file of it: MXF, XML, ASSETMAP)';
  String offerTitle(String folder) => 'DCPs in $folder';
  String get offerBody => 'This folder holds several DCPs. Each one ticked becomes its own item in the playlist.';
  String offerAdd(int n) => n == 1 ? 'Add 1 DCP' : 'Add $n DCPs';
  String noDcp(String folder) => 'No DCP in $folder: a DCP folder has an ASSETMAP (or ASSETMAP.xml).';
  String get convertMenu => 'Convert DCP…';
  String get stopMenu => 'Stop converting';
  String rowNotConverted(double? s) => s == null ? 'DCP · not converted' : 'DCP · not converted · ${span(s)} to convert';
  String rowConverting(double? pct, double? eta) =>
      'DCP · converting${pct == null ? '' : ' ${pct.toStringAsFixed(0)} %'}${eta == null ? '' : ' · ${span(eta)} left'}';
  String get rowConverted => 'DCP · converted';
  String get rowFailed => 'DCP · the conversion failed';
  String get rowEncrypted => 'DCP · encrypted: cannot play';
  String get rowRefused => 'DCP · cannot be converted';
  String get reading => 'Reading the DCP…';
  String added(String name) => 'DCP added: $name. Convert it before the show day (its menu: Convert DCP…).';
  String notRead(String why) => 'The DCP could not be read: $why';

  String title(String name) => 'DCP: $name';
  String facts(DcpRecord r) => '${r.standard} · ${r.reels} ${r.reels == 1 ? 'reel' : 'reels'} · ${r.fps.toStringAsFixed(r.fps % 1 == 0 ? 0 : 3)} fps · '
      '${duration(r.seconds)}${r.kind.isEmpty ? '' : ' · ${r.kind}'}';
  String picture(DcpRecord r) => 'Picture: ${r.width}x${r.height}${r.container.isEmpty ? '' : ' (${r.container})'}';
  String sound(DcpRecord r) =>
      'Sound: ${r.channels} channels${r.labels.isEmpty ? '' : ' (${r.labels.join(' ')})'}${r.audioLanguage == null ? '' : ', ${r.audioLanguage}'}';
  String subtitles(DcpRecord r) => r.subtitles.isEmpty
      ? 'Subtitles: none'
      : 'Subtitles: ${[for (final s in r.subtitles) '${s.language ?? '?'}${s.kind == 'ccap' ? ' (captions)' : ''}${s.images > 0 ? ', ${s.images} as pictures (not converted)' : ''}'].join('; ')}';
  String size(DcpRecord r) => 'Size: ${gb(r.bytes)}';
  String cplOf(DcpRecord r) => r.cpls > 1 ? 'This DCP has ${r.cpls} compositions: the first one is converted.' : '';
  String get estimating => 'Measuring how long a conversion takes on this computer…';
  String estimate(double s, String? encoder) => 'A conversion takes ${span(s)} here${encoder == null ? '' : ' ($encoder)'}, once, before the show day.';
  String alternative(double s, String? encoder) => 'Or H.264 with ${encoder ?? 'a hardware encoder'}: ${span(s)} (the same picture at this bitrate).';
  String get convert => 'Convert';
  String get convertH264 => 'Convert with H.264 (faster)';
  String get stop => 'Stop';
  String get stoppedNote => 'Stopped: Convert again goes on where it stopped.';
  String stage(String s) => switch (s) { 'hash' => 'Checking the files', 'join' => 'The sound, the subtitles and the copy', _ => 'Converting the picture' };
  String progress(String stage, double? pct, double? eta) =>
      '${this.stage(stage)}${pct == null ? '' : ': ${pct.toStringAsFixed(0)} %'}${eta == null ? '' : ' · ${span(eta)} left'}';
  String converted(String name) => 'Converted: $name now plays its copy. Confirm its Sound and languages.';
  String copyAt(String path) => 'The copy: $path';
  String get filmOn => 'A film is on: a DCP is converted between shows, never during a film.';
  String get showMode => 'Show mode: DCPs are converted before the show day.';
  String get encryptedHeading => 'An encrypted DCP';
  String get noTools => 'media\'s dcp.py or Python 3 was not found (AURACAST_MEDIA_TOOLS, the package\'s media tools).';
  String failed(String msg) => 'The conversion failed: $msg';
  String get close => 'Close';
}
