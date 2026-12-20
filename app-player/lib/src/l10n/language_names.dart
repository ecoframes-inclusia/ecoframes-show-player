// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.47.0 (P13, our item 16 of 2026-10-26): the languages' names in the operator's language, by ISO 639-3
/// code (the hub's `lang`; ISO 639-1 and 639-2/B are read through `profileLang`). Part of the shared word list
/// (the design notes of the player "Shared words and icons"): the operator web page and the admin app follow the same table.
/// A language not here shows its audience-facing name (the broadcast's), never a code at the Operator level.
library;

/// code -> (English, Greek).
const languageNames = <String, (String, String)>{
  'ell': ('Greek', 'Ελληνικά'),
  'eng': ('English', 'Αγγλικά'),
  'fra': ('French', 'Γαλλικά'),
  'ita': ('Italian', 'Ιταλικά'),
  'jpn': ('Japanese', 'Ιαπωνικά'),
  'ara': ('Arabic', 'Αραβικά'),
  'zho': ('Chinese', 'Κινεζικά'),
  'cmn': ('Chinese', 'Κινεζικά'),
  'yue': ('Cantonese', 'Καντονέζικα'),
  'hin': ('Hindi', 'Χίντι'),
  'spa': ('Spanish', 'Ισπανικά'),
  'por': ('Portuguese', 'Πορτογαλικά'),
  'rus': ('Russian', 'Ρωσικά'),
  'deu': ('German', 'Γερμανικά'),
  'tur': ('Turkish', 'Τουρκικά'),
  'kor': ('Korean', 'Κορεατικά'),
  'nld': ('Dutch', 'Ολλανδικά'),
  'swe': ('Swedish', 'Σουηδικά'),
  'nor': ('Norwegian', 'Νορβηγικά'),
  'nob': ('Norwegian', 'Νορβηγικά'),
  'dan': ('Danish', 'Δανικά'),
  'fin': ('Finnish', 'Φινλανδικά'),
  'isl': ('Icelandic', 'Ισλανδικά'),
  'pol': ('Polish', 'Πολωνικά'),
  'ces': ('Czech', 'Τσεχικά'),
  'slk': ('Slovak', 'Σλοβακικά'),
  'slv': ('Slovenian', 'Σλοβενικά'),
  'hrv': ('Croatian', 'Κροατικά'),
  'srp': ('Serbian', 'Σερβικά'),
  'bos': ('Bosnian', 'Βοσνιακά'),
  'bul': ('Bulgarian', 'Βουλγαρικά'),
  'ron': ('Romanian', 'Ρουμανικά'),
  'hun': ('Hungarian', 'Ουγγρικά'),
  'ukr': ('Ukrainian', 'Ουκρανικά'),
  'bel': ('Belarusian', 'Λευκορωσικά'),
  'lit': ('Lithuanian', 'Λιθουανικά'),
  'lav': ('Latvian', 'Λετονικά'),
  'est': ('Estonian', 'Εσθονικά'),
  'sqi': ('Albanian', 'Αλβανικά'),
  'cat': ('Catalan', 'Καταλανικά'),
  'eus': ('Basque', 'Βασκικά'),
  'glg': ('Galician', 'Γαλικιανά'),
  'gle': ('Irish', 'Ιρλανδικά'),
  'cym': ('Welsh', 'Ουαλικά'),
  'heb': ('Hebrew', 'Εβραϊκά'),
  'fas': ('Persian', 'Περσικά'),
  'kat': ('Georgian', 'Γεωργιανά'),
  'hye': ('Armenian', 'Αρμενικά'),
  'aze': ('Azerbaijani', 'Αζερικά'),
  'kaz': ('Kazakh', 'Καζακικά'),
  'urd': ('Urdu', 'Ουρντού'),
  'ben': ('Bengali', 'Βεγγαλικά'),
  'tam': ('Tamil', 'Ταμιλικά'),
  'tha': ('Thai', 'Ταϊλανδικά'),
  'vie': ('Vietnamese', 'Βιετναμικά'),
  'ind': ('Indonesian', 'Ινδονησιακά'),
  'msa': ('Malay', 'Μαλαισιανά'),
  'fil': ('Filipino', 'Φιλιππινέζικα'),
  'tgl': ('Tagalog', 'Ταγκάλογκ'),
  'swa': ('Swahili', 'Σουαχίλι'),
  'amh': ('Amharic', 'Αμχαρικά'),
  'lat': ('Latin', 'Λατινικά'),
  'epo': ('Esperanto', 'Εσπεράντο'),
  'sgn': ('Sign language', 'Νοηματική'),
  'gsg': ('Greek Sign Language', 'Ελληνική Νοηματική'),
  'zxx': ('No dialogue', 'Χωρίς διάλογο'),
};

/// The name of language [code] (any ISO 639 form already folded to 639-3) in English ([el] false) or Greek; null
/// when the table does not have it.
String? languageName(String code, {required bool el}) {
  final n = languageNames[code.toLowerCase()];
  return n == null ? null : (el ? n.$2 : n.$1);
}
