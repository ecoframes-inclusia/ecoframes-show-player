// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// DCPs in Greek (0.37.0, P12d): every member of [DcpText] overridden.
library;

import 'package:player_core/player_core.dart';

import 'dcp_strings.dart';

class DcpTextEl extends DcpText {
  const DcpTextEl();

  @override
  String span(double s) {
    if (s < 60) return 'λιγότερο από ένα λεπτό';
    final m = (s / 60).round();
    if (m < 60) return 'περίπου $m λεπτά';
    final h = m ~/ 60, r = m % 60;
    return r == 0 ? 'περίπου $h ώρες' : 'περίπου $h ώρες $r λεπτά';
  }

  @override
  String duration(double s) {
    final t = s.round();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t ~/ 3600}:${two(t ~/ 60 % 60)}:${two(t % 60)}';
  }

  @override
  String gb(int bytes) => (bytes >= 1e9 ? '${(bytes / 1e9).toStringAsFixed(1)} GB' : '${(bytes / 1e6).toStringAsFixed(1)} MB').replaceAll('.', ',');

  @override
  String get addFolder => 'Προσθήκη φακέλου DCP…';
  @override
  String get addButton => 'Προσθήκη DCP';
  @override
  String get addButtonTip => 'Προσθήκη DCP: διαλέξτε τον φάκελό του (αυτόν με το ASSETMAP) ή έναν φάκελο που έχει πολλά DCP';
  @override
  String get pickFilter => 'DCP (οποιοδήποτε αρχείο του: MXF, XML, ASSETMAP)';
  @override
  String offerTitle(String folder) => 'DCP στον φάκελο $folder';
  @override
  String get offerBody => 'Αυτός ο φάκελος έχει πολλά DCP. Καθένα που είναι επιλεγμένο γίνεται δικό του στοιχείο στη λίστα.';
  @override
  String offerAdd(int n) => n == 1 ? 'Προσθήκη 1 DCP' : 'Προσθήκη $n DCP';
  @override
  String noDcp(String folder) => 'Δεν υπάρχει DCP στο $folder: ένας φάκελος DCP έχει ASSETMAP (ή ASSETMAP.xml).';
  @override
  String get convertMenu => 'Μετατροπή DCP…';
  @override
  String get stopMenu => 'Διακοπή μετατροπής';
  @override
  String rowNotConverted(double? s) => s == null ? 'DCP · δεν έχει μετατραπεί' : 'DCP · δεν έχει μετατραπεί · ${span(s)} για τη μετατροπή';
  @override
  String rowConverting(double? pct, double? eta) =>
      'DCP · μετατρέπεται${pct == null ? '' : ' ${pct.toStringAsFixed(0)} %'}${eta == null ? '' : ' · απομένουν ${span(eta)}'}';
  @override
  String get rowConverted => 'DCP · μετατράπηκε';
  @override
  String get rowFailed => 'DCP · η μετατροπή απέτυχε';
  @override
  String get rowEncrypted => 'DCP · κρυπτογραφημένο: δεν παίζει';
  @override
  String get rowRefused => 'DCP · δεν μπορεί να μετατραπεί';
  @override
  String get reading => 'Διαβάζεται το DCP…';
  @override
  String added(String name) => 'Προστέθηκε DCP: $name. Μετατρέψτε το πριν από την ημέρα της προβολής (μενού του: Μετατροπή DCP…).';
  @override
  String notRead(String why) => 'Το DCP δεν διαβάστηκε: $why';

  @override
  String title(String name) => 'DCP: $name';
  @override
  String facts(DcpRecord r) => '${r.standard} · ${r.reels} ${r.reels == 1 ? 'τμήμα' : 'τμήματα'} · '
      '${r.fps.toStringAsFixed(r.fps % 1 == 0 ? 0 : 3).replaceAll('.', ',')} καρέ/δευτ. · ${duration(r.seconds)}${r.kind.isEmpty ? '' : ' · ${r.kind}'}';
  @override
  String picture(DcpRecord r) => 'Εικόνα: ${r.width}x${r.height}${r.container.isEmpty ? '' : ' (${r.container})'}';
  @override
  String sound(DcpRecord r) =>
      'Ήχος: ${r.channels} κανάλια${r.labels.isEmpty ? '' : ' (${r.labels.join(' ')})'}${r.audioLanguage == null ? '' : ', ${r.audioLanguage}'}';
  @override
  String subtitles(DcpRecord r) => r.subtitles.isEmpty
      ? 'Υπότιτλοι: κανένας'
      : 'Υπότιτλοι: ${[for (final s in r.subtitles) '${s.language ?? '?'}${s.kind == 'ccap' ? ' (για κωφούς)' : ''}${s.images > 0 ? ', ${s.images} ως εικόνες (δεν μετατρέπονται)' : ''}'].join('· ')}';
  @override
  String size(DcpRecord r) => 'Μέγεθος: ${gb(r.bytes)}';
  @override
  String cplOf(DcpRecord r) => r.cpls > 1 ? 'Αυτό το DCP έχει ${r.cpls} συνθέσεις: μετατρέπεται η πρώτη.' : '';
  @override
  String get estimating => 'Μετριέται πόσο κρατά η μετατροπή σε αυτόν τον υπολογιστή…';
  @override
  String estimate(double s, String? encoder) => 'Η μετατροπή κρατά ${span(s)} εδώ${encoder == null ? '' : ' ($encoder)'}, μία φορά, πριν από την ημέρα της προβολής.';
  @override
  String alternative(double s, String? encoder) => 'Ή H.264 με ${encoder ?? 'κωδικοποιητή υλικού'}: ${span(s)} (η ίδια εικόνα σε αυτό το bitrate).';
  @override
  String get convert => 'Μετατροπή';
  @override
  String get convertH264 => 'Μετατροπή σε H.264 (γρηγορότερη)';
  @override
  String get stop => 'Διακοπή';
  @override
  String get stoppedNote => 'Σταμάτησε: η Μετατροπή συνεχίζει από εκεί που σταμάτησε.';
  @override
  String stage(String s) => switch (s) { 'hash' => 'Έλεγχος των αρχείων', 'join' => 'Ο ήχος, οι υπότιτλοι και το αντίγραφο', _ => 'Μετατροπή της εικόνας' };
  @override
  String progress(String stage, double? pct, double? eta) =>
      '${this.stage(stage)}${pct == null ? '' : ': ${pct.toStringAsFixed(0)} %'}${eta == null ? '' : ' · απομένουν ${span(eta)}'}';
  @override
  String converted(String name) => 'Μετατράπηκε: το «$name» παίζει τώρα το αντίγραφό του. Επιβεβαιώστε το «Ήχος και γλώσσες».';
  @override
  String copyAt(String path) => 'Το αντίγραφο: $path';
  @override
  String get filmOn => 'Παίζει ταινία: ένα DCP μετατρέπεται ανάμεσα στις προβολές, ποτέ ενώ παίζει ταινία.';
  @override
  String get showMode => 'Λειτουργία προβολής: τα DCP μετατρέπονται πριν από την ημέρα της προβολής.';
  @override
  String get encryptedHeading => 'Κρυπτογραφημένο DCP';
  @override
  String get noTools => 'Δεν βρέθηκε το dcp.py των εργαλείων media ή Python 3 (AURACAST_MEDIA_TOOLS, τα εργαλεία media του πακέτου).';
  @override
  String failed(String msg) => 'Η μετατροπή απέτυχε: $msg';
  @override
  String get close => 'Κλείσιμο';
}
