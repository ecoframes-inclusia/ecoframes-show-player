// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// 0.52.0 (P18): THE WORDS THE HUB'S SCREEN COPIES (screen redesign plan, section 3.2; our review): the verdict,
/// the alarms and the problems with what to do, in English and Greek, in `usability_strings.dart` and
/// `usability_strings_el.dart`. The screen part keeps a copy in its language packs with file:line comments, because
/// Dart and the hub's C share no word file. This list makes a change visible.
///
/// If this test fails because you changed one of these words: tell we first, so the screen's copy follows. Do not
/// just update the expected text here.
library;

import 'package:ecoframes_show_player/src/l10n/usability_strings.dart';
import 'package:ecoframes_show_player/src/l10n/usability_strings_el.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:player_core/player_core.dart';

void main() {
  const en = UsText();
  const el = UsTextEl();

  const one = ['English'], two = ['English', 'Greek'];
  Trouble of(TroubleKind k, {List<String> names = one, List<String> fine = const [], List<String> waiting = const [], List<String> stopped = const [], int count = 0, int cap = 0, int seconds = 0, Msg? hub}) =>
      Trouble(k, key: k.name, names: names, fine: fine, board: 'B', seconds: seconds, count: count, cap: cap, waiting: waiting, stopped: stopped, hub: hub);

  test('the keys the screen uses: the verdict and the alarms line, EN', () {
    expect(en.allGood(13, 105), 'All good: 13 languages playing, 105 phones listening');
    expect(en.allGood(1, 1), 'All good: 1 language playing, 1 phone listening');
    expect(en.allGood(4, null), 'All good: 4 languages playing');
    expect(en.problems(1), '1 problem');
    expect(en.problems(3), '3 problems');
    expect(en.whatToDo, 'What to do');
    expect(en.recovered('board B', DateTime(2026, 11, 2, 20, 47)), 'recovered at 20:47: board B');
    expect(en.alarms(0), 'No alarms');
    expect(en.alarms(1), '1 alarm');
    expect(en.alarms(3), '3 alarms');
    expect(en.alarmsTip, 'Problems that lasted 3 s or more. Click for each one with what to do, and what recovered.');
  });

  test('the keys the screen uses: the verdict and the alarms line, EL', () {
    expect(el.allGood(13, 105), 'Όλα καλά: παίζουν 13 γλώσσες, ακούν 105 κινητά');
    expect(el.allGood(1, 1), 'Όλα καλά: παίζει 1 γλώσσα, ακούει 1 κινητό');
    expect(el.allGood(4, null), 'Όλα καλά: παίζουν 4 γλώσσες');
    expect(el.problems(1), '1 πρόβλημα');
    expect(el.problems(3), '3 προβλήματα');
    expect(el.whatToDo, 'Τι να κάνω');
    expect(el.recovered('πλακέτα B', DateTime(2026, 11, 2, 20, 47)), 'αποκαταστάθηκε στις 20:47: πλακέτα B');
    expect(el.alarms(0), 'Καμία ειδοποίηση');
    expect(el.alarms(1), '1 ειδοποίηση');
    expect(el.alarms(3), '3 ειδοποιήσεις');
    expect(el.alarmsTip, 'Προβλήματα που κράτησαν 3 s ή περισσότερο. Κλικ για το καθένα με το τι να κάνετε, και ό,τι αποκαταστάθηκε.');
  });

  // Every kind, so a new one is noticed here too.
  final what = <TroubleKind, (Trouble, String, String)>{
    TroubleKind.kitOffline: (
      of(TroubleKind.kitOffline),
      'No answer from Inclusia: what you see is the last view.',
      'Καμία απάντηση από το Inclusia: βλέπετε την τελευταία εικόνα.',
    ),
    TroubleKind.boardNoLink: (
      of(TroubleKind.boardNoLink),
      'English reaches no headphones: board B has no link.',
      'English: δεν φτάνει στα ακουστικά· η πλακέτα B δεν έχει σύνδεση.',
    ),
    TroubleKind.firmware: (
      of(TroubleKind.firmware),
      "Board B's firmware does not match Inclusia's.",
      'Το Firmware της πλακέτας B δεν ταιριάζει με του Inclusia.',
    ),
    TroubleKind.clip: (
      of(TroubleKind.clip),
      'English is too loud (CLIP): guests hear distortion.',
      'English: πολύ δυνατά (CLIP)· οι θεατές ακούν παραμόρφωση.',
    ),
    TroubleKind.silent: (
      of(TroubleKind.silent, seconds: 14),
      'English has had no sound for 14 s.',
      'English: κανένας ήχος εδώ και 14 s.',
    ),
    TroubleKind.phonesFull: (
      of(TroubleKind.phonesFull, count: 116, cap: 116),
      'The phones are full: 116 of 116; new phones cannot join.',
      'Τα κινητά γέμισαν: 116 από 116· νέα κινητά δεν μπαίνουν.',
    ),
    TroubleKind.airOver: (
      of(TroubleKind.airOver, count: 1180),
      'The Wi-Fi is too busy for the phone streams (airtime 118 %).',
      'Το Wi-Fi είναι πολύ φορτωμένο για τις ροές κινητών (χρόνος αέρα 118 %).',
    ),
    TroubleKind.encoderLost: (
      of(TroubleKind.encoderLost, stopped: one, waiting: const ['Greek']),
      'The encoder card is lost: English stopped on phones; Greek waits to come back.',
      'Χάθηκε η κάρτα κωδικοποιητή: English σταμάτησαν στα κινητά· Greek περιμένει να επιστρέψουν.',
    ),
    TroubleKind.wifiQuiet: (
      of(TroubleKind.wifiQuiet),
      'English on phones is silent: the laptop sends nothing.',
      'English: σιωπή στα κινητά· ο φορητός δεν στέλνει τίποτα.',
    ),
    TroubleKind.ethDown: (
      of(TroubleKind.ethDown),
      "The phone streams' network cable is out (Ethernet down).",
      'Το καλώδιο δικτύου των ροών κινητών είναι εκτός (Ethernet εκτός).',
    ),
    TroubleKind.usbIdle: (
      of(TroubleKind.usbIdle),
      'Inclusia hears no sound from the laptop.',
      'Το Inclusia δεν ακούει ήχο από τον φορητό.',
    ),
    TroubleKind.hubAlarm: (of(TroubleKind.hubAlarm), 'the hub says', 'the hub says'),
  };

  final todo = <TroubleKind, (Trouble, String, String)>{
    TroubleKind.kitOffline: (
      of(TroubleKind.kitOffline),
      "Check Inclusia's power and the network cable to this laptop. The film plays on.",
      'Ελέγξτε την τροφοδοσία του Inclusia και το καλώδιο δικτύου προς τον φορητό. Η ταινία συνεχίζει.',
    ),
    TroubleKind.boardNoLink: (
      of(TroubleKind.boardNoLink, fine: const ['Greek']),
      "Check board B's cable and power. Greek is fine. Phones still get every language.",
      'Ελέγξτε το καλώδιο και την τροφοδοσία της πλακέτας B. Greek: είναι εντάξει. Τα κινητά έχουν ακόμη όλες τις γλώσσες.',
    ),
    TroubleKind.firmware: (
      of(TroubleKind.firmware),
      "Technician, between films: update board B's firmware (Inclusia setup > Tools).",
      'Τεχνικός, μεταξύ ταινιών: ενημερώστε το Firmware της πλακέτας B (Ρύθμιση Inclusia > Εργαλεία).',
    ),
    TroubleKind.clip: (
      of(TroubleKind.clip),
      "Lower this language's level: the film's sound (Inspector > Sound) or the venue level.",
      'Χαμηλώστε τη στάθμη αυτής της γλώσσας: τον ήχο της ταινίας (Επιθεωρητής > Ήχος) ή τη στάθμη της αίθουσας.',
    ),
    TroubleKind.silent: (
      of(TroubleKind.silent),
      'Check that the film has this language here. If the film is quiet now, nothing to do.',
      'Ελέγξτε ότι η ταινία έχει αυτή τη γλώσσα εδώ. Αν η ταινία είναι ήσυχη τώρα, τίποτα.',
    ),
    TroubleKind.phonesFull: (
      of(TroubleKind.phonesFull),
      "Offer headphones to the next guests. Technician: Inclusia's limit is in control.ini.",
      'Δώστε ακουστικά στους επόμενους θεατές. Τεχνικός: το όριο του Inclusia είναι στο control.ini.',
    ),
    TroubleKind.airOver: (
      of(TroubleKind.airOver),
      "Set the access point's multicast rate higher (24 Mbit/s or more), or send fewer languages to phones.",
      'Ανεβάστε τον ρυθμό multicast του σημείου πρόσβασης (24 Mbit/s ή περισσότερο), ή στείλτε λιγότερες γλώσσες στα κινητά.',
    ),
    TroubleKind.encoderLost: (
      of(TroubleKind.encoderLost),
      "Check the encoder card's cable and power. Inclusia takes back a few phone streams, one at a time. Headphones are not affected.",
      'Ελέγξτε το καλώδιο και την τροφοδοσία της κάρτας κωδικοποιητή. Το Inclusia παίρνει πίσω λίγες ροές κινητών, μία-μία. Τα ακουστικά δεν επηρεάζονται.',
    ),
    TroubleKind.wifiQuiet: (
      of(TroubleKind.wifiQuiet),
      'Check the laptop encoder (Settings > Inclusia). Technician: the Inclusia log says why.',
      'Ελέγξτε τον κωδικοποιητή του φορητού (Ρυθμίσεις > Inclusia). Τεχνικός: το αρχείο του Inclusia λέει γιατί.',
    ),
    TroubleKind.ethDown: (
      of(TroubleKind.ethDown),
      'Check the network cable from Inclusia to the Wi-Fi access point.',
      'Ελέγξτε το καλώδιο δικτύου από το Inclusia προς το σημείο πρόσβασης Wi-Fi.',
    ),
    TroubleKind.usbIdle: (
      of(TroubleKind.usbIdle),
      'Check the USB cable to Inclusia and that the film plays to Inclusia (Settings > Sound).',
      'Ελέγξτε το καλώδιο USB προς το Inclusia και ότι η ταινία παίζει προς το Inclusia (Ρυθμίσεις > Ήχος).',
    ),
    TroubleKind.hubAlarm: (
      of(TroubleKind.hubAlarm),
      'Technician: see the Auracast panel and the Inclusia log.',
      'Τεχνικός: δείτε το πάνελ Auracast και το αρχείο του Inclusia.',
    ),
  };

  test('every problem has its words in the list', () {
    expect(what.keys.toSet(), TroubleKind.values.toSet());
    expect(todo.keys.toSet(), TroubleKind.values.toSet());
  });

  for (final k in TroubleKind.values) {
    test('the problem text and what to do: ${k.name}', () {
      final (t, wEn, wEl) = what[k]!;
      expect(en.troubleWhat(t, hub: 'the hub says'), wEn, reason: 'tell we: the screen copies this');
      expect(el.troubleWhat(t, hub: 'the hub says'), wEl, reason: 'tell we: the screen copies this');
      final (d, dEn, dEl) = todo[k]!;
      expect(en.troubleTodo(d), dEn, reason: 'tell we: the screen copies this');
      expect(el.troubleTodo(d), dEl, reason: 'tell we: the screen copies this');
    });
  }

  test('the plural forms the screen copies', () {
    final t = of(TroubleKind.boardNoLink, names: two);
    expect(en.troubleWhat(t), 'English and Greek reach no headphones: board B has no link.');
    expect(el.troubleWhat(t), 'English και Greek: δεν φτάνουν στα ακουστικά· η πλακέτα B δεν έχει σύνδεση.');
  });
}
