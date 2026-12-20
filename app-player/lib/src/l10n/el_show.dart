// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The show file's problems in Greek (P6, the design notes of the player "Languages"): the loader writes each
/// as `<the key in the file>: <the rule>` in English (show_file.dart, cue.dart, slide_config.dart);
/// the key stays as the file has it, the rule is said in Greek. A rule not known here stays English.
library;

/// One rule: its English (a pattern over the text after the key) and its Greek.
typedef _Rule = (RegExp, String Function(Match m));

final List<_Rule> _rules = [
  (RegExp(r'^must be a list$'), (m) => 'πρέπει να είναι λίστα'),
  (RegExp(r'^must be a list of objects$'), (m) => 'πρέπει να είναι λίστα αντικειμένων'),
  (RegExp(r'^must be a list of files$'), (m) => 'πρέπει να είναι λίστα αρχείων'),
  (RegExp(r'^must be a list of cues$'), (m) => 'πρέπει να είναι λίστα από cue'),
  (RegExp(r'^must be a file name$'), (m) => 'πρέπει να είναι όνομα αρχείου'),
  (RegExp(r'^must be an object$'), (m) => 'πρέπει να είναι αντικείμενο'),
  (RegExp(r'^must be an object or null$'), (m) => 'πρέπει να είναι αντικείμενο ή null'),
  (RegExp(r'^must be an object (\{.*\})( or null)?$'), (m) => 'πρέπει να είναι αντικείμενο ${m[1]}${m[2] == null ? '' : ' ή null'}'),
  (RegExp(r'^(".*") is used twice$'), (m) => 'το ${m[1]} υπάρχει δύο φορές'),
  (RegExp(r"^missing \(the projector's IP address or name\)$"), (m) => 'λείπει (η διεύθυνση IP ή το όνομα του προβολέα)'),
  (RegExp(r'^(.*) must be an IP address or a name, without spaces or a port$'),
      (m) => 'το ${m[1]} πρέπει να είναι διεύθυνση IP ή όνομα, χωρίς κενά και χωρίς θύρα'),
  (RegExp(r'^must be text of 1\.\.32 plain characters .*or null for none$'),
      (m) => 'πρέπει να είναι κείμενο 1..32 απλών χαρακτήρων (γράμματα, ψηφία, σύμβολα, χωρίς κενά· το όριο του PJLink) '
          'ή null για κανέναν'),
  (RegExp(r'^(.*) is not one of (.*)$'), (m) => 'το ${m[1]} δεν είναι ένα από: ${m[2]}'),
  (RegExp(r'^(.*) must be 4 \(quad\), 8 \(7\.1\) or 16 \(the 24-bit card\)$'),
      (m) => 'το ${m[1]} πρέπει να είναι 4 (quad), 8 (7.1) ή 16 (η κάρτα 24 bit)'),
  (RegExp(r'^(".*") must be an http:// address such as (.*)$'), (m) => 'το ${m[1]} πρέπει να είναι διεύθυνση http://, όπως ${m[2]}'),
  (RegExp(r'^(".*") must be auto or an http:// address such as (.*)$'), (m) => 'το ${m[1]} πρέπει να είναι auto ή διεύθυνση http://, όπως ${m[2]}'),
  (RegExp(r'^(.*) must be a date "YYYY-MM-DD" or null$'), (m) => 'το ${m[1]} πρέπει να είναι ημερομηνία "ΕΕΕΕ-ΜΜ-ΗΗ" ή null'),
  (RegExp(r'^(.*) is not known; this app knows (.*)$'), (m) => 'το ${m[1]} δεν είναι γνωστό· αυτό το πρόγραμμα ξέρει το ${m[2]}'),
  (RegExp(r'^missing \(letters, digits, _ and -, up to 40\)$'), (m) => 'λείπει (γράμματα, ψηφία, _ και -, έως 40)'),
  (RegExp(r'^(".*") must be 1-40 letters, digits, _ or -$'), (m) => 'το ${m[1]} πρέπει να είναι 1-40 γράμματα, ψηφία, _ ή -'),
  (RegExp(r'^the name must be 1-40 letters, digits, _ or -$'), (m) => 'το όνομα πρέπει να είναι 1-40 γράμματα, ψηφία, _ ή -'),
  (RegExp(r'^missing \(the film file\)$'), (m) => 'λείπει (το αρχείο της ταινίας)'),
  (RegExp(r'^(.*) must be after in_s (.*)$'), (m) => 'το ${m[1]} πρέπει να είναι μετά το in_s ${m[2]}'),
  (RegExp(r'^(.*) must be a time "HH:MM" or "HH:MM:SS" \(24 h\)$'),
      (m) => 'το ${m[1]} πρέπει να είναι ώρα "ΩΩ:ΛΛ" ή "ΩΩ:ΛΛ:ΔΔ" (24ωρη)'),
  (RegExp(r'^(.*) must be 1\.\.240$'), (m) => 'το ${m[1]} πρέπει να είναι 1..240'),
  (RegExp(r'^(.*) must be the size of the film in bytes$'), (m) => 'το ${m[1]} πρέπει να είναι το μέγεθος της ταινίας σε byte'),
  (RegExp(r'^must be 64 hexadecimal digits \(the SHA-256 of the film\)$'),
      (m) => 'πρέπει να είναι 64 δεκαεξαδικά ψηφία (το SHA-256 της ταινίας)'),
  (RegExp(r'^(.*) must be the number of a file in subtitles \((there is none|0\.\.\d+)\) or null$'),
      (m) => 'το ${m[1]} πρέπει να είναι ο αριθμός ενός αρχείου του subtitles '
          '(${m[2] == 'there is none' ? 'δεν υπάρχει κανένα' : m[2]}) ή null'),
  // P10: a track of the film itself
  (RegExp(r'^a file or a track of the film, not both$'), (m) => 'ή αρχείο ή κομμάτι της ταινίας, όχι και τα δύο'),
  (RegExp(r'^"none" \(no subtitles\) with a file: choose one of them$'),
      (m) => '"none" (χωρίς υποτίτλους) μαζί με αρχείο: διαλέξτε ένα από τα δύο'),
  (RegExp(r'^(.*) must be a track of the film \{"index", "lang", "title", \.\.\.\}, "none" or null$'),
      (m) => 'το ${m[1]} πρέπει να είναι κομμάτι της ταινίας {"index", "lang", "title", ...}, "none" ή null'),
  (RegExp(r"^(.*) must be the place of the track among the film's subtitle tracks, 0\.\.99$"),
      (m) => 'το ${m[1]} πρέπει να είναι η θέση του κομματιού ανάμεσα στα κομμάτια υποτίτλων της ταινίας, 0..99'),
  (RegExp(r'^the same film track as sub_bottom \(#(\d+)\); mpv shows a track once$'),
      (m) => 'το ίδιο κομμάτι της ταινίας με το sub_bottom (#${m[1]})· το mpv δείχνει ένα κομμάτι μία φορά'),
  (RegExp(r'^(.*) must be a number of seconds, -600\.\.600$'), (m) => 'το ${m[1]} πρέπει να είναι δευτερόλεπτα, -600..600'),
  (RegExp(r'^(.*) must be a number of seconds, 0 or more, or null$'),
      (m) => 'το ${m[1]} πρέπει να είναι δευτερόλεπτα, 0 ή περισσότερα, ή null'),
  (RegExp(r'^(.*) must be a number (-?\d+)\.\.(-?\d+)$'), (m) => 'το ${m[1]} πρέπει να είναι αριθμός ${m[2]}..${m[3]}'),
  (RegExp(r'^(".*") must be a colour "#RRGGBB"$'), (m) => 'το ${m[1]} πρέπει να είναι χρώμα "#RRGGBB"'),
  (RegExp(r'^(.*) must be text( or null)?$'), (m) => 'το ${m[1]} πρέπει να είναι κείμενο${m[2] == null ? '' : ' ή null'}'),
  (RegExp(r'^must be text$'), (m) => 'πρέπει να είναι κείμενο'),
  (RegExp(r"^(.*) must be text or null \(null = (?:the kit's|Inclusia's)\)$"), (m) => 'το ${m[1]} πρέπει να είναι κείμενο ή null (null = του Inclusia)'),
  (RegExp(r'^must not be empty( \(use null for none\))?$'),
      (m) => 'δεν πρέπει να είναι κενό${m[1] == null ? '' : ' (null για κανένα)'}'),
  (RegExp(r'^(.*) must be true or false$'), (m) => 'το ${m[1]} πρέπει να είναι true ή false'),
  (RegExp(r'^(.*) must be a whole number (-?\d+)\.\.(-?\d+)( or null)?$'),
      (m) => 'το ${m[1]} πρέπει να είναι ακέραιος ${m[2]}..${m[3]}${m[4] == null ? '' : ' ή null'}'),
  (RegExp(r'^(.*) must be a whole number (-?\d+)\.\.(-?\d+) \(pixels\)$'),
      (m) => 'το ${m[1]} πρέπει να είναι ακέραιος ${m[2]}..${m[3]} (pixel)'),
  (RegExp(r'^must be (".*") \(is this a show file\?\)$'), (m) => 'πρέπει να είναι ${m[1]} (είναι αρχείο προβολής;)'),
  (RegExp(r'^must be a whole number, 1 for this app$'), (m) => 'πρέπει να είναι ακέραιος, 1 για αυτό το πρόγραμμα'),
  (RegExp(r'^(\d+) was made by a newer Show Player \(this one reads (\d+)\)$'),
      (m) => 'το ${m[1]} φτιάχτηκε από νεότερο Show Player (αυτό διαβάζει το ${m[2]})'),
  (RegExp(r'^no item (".*") \(was the file changed\?\)$'), (m) => 'δεν υπάρχει στοιχείο ${m[1]} (άλλαξε το αρχείο;)'),
  (RegExp(r'^longer than (\d+) bytes$'), (m) => 'μεγαλύτερο από ${m[1]} byte'),
  (RegExp(r'^(".*") must start with http:// or https://$'), (m) => 'το ${m[1]} πρέπει να αρχίζει με http:// ή https://'),
  (RegExp(r'^(.*) must be an IP address or a host name, e\.g\. (".*")$'),
      (m) => 'το ${m[1]} πρέπει να είναι διεύθυνση IP ή όνομα υπολογιστή, π.χ. ${m[2]}'),
  (RegExp(r'^(.*) must be a UDP port 1\.\.65535$'), (m) => 'το ${m[1]} πρέπει να είναι θύρα UDP 1..65535'),
  (RegExp(r'^(.*) must be start, end, start\+S, end-S or start-S \(S: seconds, M:SS or H:MM:SS\)$'),
      (m) => 'το ${m[1]} πρέπει να είναι start, end, start+S, end-S ή start-S (S: δευτερόλεπτα, Λ:ΔΔ ή Ω:ΛΛ:ΔΔ)'),
  (RegExp(r'''^(".*") counts back from the item's start time: give the item a start_at$'''),
      (m) => 'το ${m[1]} μετρά πίσω από την ώρα έναρξης του στοιχείου: δώστε στο στοιχείο ένα start_at'),
  (RegExp(r'^must be the text the operator reads, e\.g\. (".*")$'),
      (m) => 'πρέπει να είναι το κείμενο που διαβάζει ο χειριστής, π.χ. ${m[1]}'),
  (RegExp(r'^one action per cue: "osc" or "prompt" \(make two cues\)$'),
      (m) => 'μία ενέργεια ανά cue: "osc" ή "prompt" (φτιάξτε δύο cue)'),
  (RegExp(r'^needs "osc" \(a message to send\) or "prompt" \(a reminder\)$'),
      (m) => 'χρειάζεται "osc" (μήνυμα για αποστολή) ή "prompt" (υπενθύμιση)'),
  (RegExp(r'^(.*) is not in cue_targets \((there are none|.*)\)$'),
      (m) => 'το ${m[1]} δεν είναι στο cue_targets (${m[2] == 'there are none' ? 'δεν υπάρχει κανένα' : m[2]})'),
  (RegExp(r'^(.*) must be an OSC address such as (".*") \(no spaces, no #\)$'),
      (m) => 'το ${m[1]} πρέπει να είναι διεύθυνση OSC όπως ${m[2]} (χωρίς κενά, χωρίς #)'),
  (RegExp(r'^must be a list of numbers, texts or true/false$'), (m) => 'πρέπει να είναι λίστα από αριθμούς, κείμενα ή true/false'),
  (RegExp(r'^(.*) does not fit an OSC integer \(32 bits\)$'), (m) => 'το ${m[1]} δεν χωράει σε ακέραιο OSC (32 bit)'),
  (RegExp(r'^(.*) must be a number, a text or true/false$'), (m) => 'το ${m[1]} πρέπει να είναι αριθμός, κείμενο ή true/false'),
];

/// One problem of a show file in Greek ("items[2].fps: 300 must be 1..240" -> "items[2].fps: το 300
/// πρέπει να είναι 1..240"); a problem not known here as it is.
String elShowProblem(String p) {
  if (p == 'the file is not a JSON object') return 'το αρχείο δεν είναι αντικείμενο JSON';
  if (p == 'the file on the disk has problems; nothing was changed') {
    return 'το αρχείο στον δίσκο έχει προβλήματα· τίποτα δεν άλλαξε';
  }
  var m = RegExp(r'^cannot read the file: (.*)$').firstMatch(p);
  if (m != null) return 'το αρχείο δεν διαβάζεται: ${m[1]}';
  m = RegExp(r'^not JSON: (.*?)( at character (\d+))?$').firstMatch(p);
  if (m != null) return 'δεν είναι JSON: ${m[1]}${m[3] == null ? '' : ' στον χαρακτήρα ${m[3]}'}';
  // "<key>: <rule>": the key is the first part without a space before ": "
  final k = RegExp(r'^([^\s:]+): (.*)$').firstMatch(p);
  if (k == null) return p;
  final rule = k[2]!;
  for (final (re, el) in _rules) {
    final r = re.firstMatch(rule);
    if (r != null) return '${k[1]}: ${el(r)}';
  }
  return p;
}
