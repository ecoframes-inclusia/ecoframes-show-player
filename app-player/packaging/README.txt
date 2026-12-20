EcoFrames Show Player {{VERSION}} - festival build for Windows 10 and 11
(commit {{COMMIT}}, made {{DATE}})

ΕΛΛΗΝΙΚΑ (English below)
========================

Το Show Player παίζει τις ταινίες του φεστιβάλ στον προβολέα και στέλνει τον ήχο στο hub του κιτ.
Αυτός ο φάκελος είναι όλο το πρόγραμμα: ούτε Flutter, ούτε Visual Studio, ούτε το αποθετήριο. Το mpv
0.40.0 (η έκδοση των προβολών) είναι μέσα, στο app\mpv· για την κάρτα 16 καναλιών του Inclusia το
πρόγραμμα ξεκινά μόνο του το mpv 16 καναλιών, στο app\mpv16. Η βιβλιοθήκη Microsoft Visual C++ που
χρειάζεται είναι κι αυτή μέσα (app\vcruntime140.dll κ.λπ.). Μόνο η Εκπαίδευση, οι εκφωνούμενοι
υπότιτλοι και η μετατροπή DCP θέλουν και Python 3 στον φορητό.

Εγκατάσταση σε άλλον φορητό (προτείνεται): διπλό κλικ στο EcoFrames-Show-Player-{{VERSION}}-setup.exe.
Δεν έχει ψηφιακή υπογραφή, οπότε τα Windows (SmartScreen) προειδοποιούν: "Περισσότερες πληροφορίες" >
"Εκτέλεση οπωσδήποτε". Διαλέξτε "Εγκατάσταση μόνο για εμένα" (χωρίς διαχειριστή, στο
%LOCALAPPDATA%\Programs\EcoFrames Show Player) ή "Εγκατάσταση για όλους τους χρήστες" (διαχειριστής,
Program Files). Βάζει στο μενού Έναρξη το EcoFrames Show Player, το Laptop Check, την Εκπαίδευση και τον
οδηγό, και στο τέλος ανοίγει το Laptop Check. Νεότερο setup: τρέξτε το, αναβαθμίζει στη θέση του.
Αφαίρεση: Ρυθμίσεις > Εφαρμογές > EcoFrames Show Player > Κατάργηση εγκατάστασης. Οι ρυθμίσεις και οι
προβολές σας (%LOCALAPPDATA%\EcoFramesShowPlayer) μένουν πάντα. Χωρίς εγκατάσταση: όπως παρακάτω.

1. Αντιγράψτε όλον τον φάκελο στον δίσκο του φορητού της προβολής, π.χ. C:\ShowPlayer
   (όχι σε στικ USB που μπορεί να βγει, όχι σε φάκελο του OneDrive).
2. Ξεκινήστε το με διπλό κλικ στο "Start Show Player". Τα Windows μπορεί να ρωτήσουν την πρώτη φορά
   ("Τα Windows προστάτευσαν τον υπολογιστή σας"): "Περισσότερες πληροφορίες" > "Εκτέλεση οπωσδήποτε".
   Ένα αρχείο προβολής (.show.json) που το αφήνετε πάνω στο "Start Show Player" ανοίγει αμέσως.
3. Πατήστε C για τους ελέγχους πριν από την προβολή και διορθώστε ό,τι λένε (ο έλεγχος "Το mpv του
   προγράμματος" πρέπει να λέει mpv v0.40.0, δίπλα στην εφαρμογή). F1 δείχνει όλα τα πλήκτρα.
4. Ο οδηγός του χειριστή (operator-guide.pdf, ελληνικά και αγγλικά) λέει πώς πάει μια μέρα
   προβολών και τι κάνετε όταν κάτι στραβώσει: B = BLACKOUT, H = εικόνα αναμονής.

Γλώσσα: Ctrl+, > ΓΛΩΣΣΑ > Ελληνικά. Λειτουργία παράστασης (στις ίδιες ρυθμίσεις): όσο είναι
ενεργή (και πάντα όσο μια ταινία είναι φορτωμένη) το κλείσιμο του παραθύρου ρωτά πρώτα και το
παράθυρο δεν αλλάζει μέγεθος κατά λάθος. F11: το παράθυρο σε πλήρη οθόνη στην οθόνη του φορητού.

Πού κρατά τα δικά του αρχεία: %LOCALAPPDATA%\EcoFramesShowPlayer (το ημερολόγιο της προβολής, οι
αναφορές, οι ρυθμίσεις, και στο music\ η λίστα και οι φάκελοι του πάνελ Ραδιόφωνο / Μουσική).

Μουσική πριν από το πρόγραμμα και στο διάλειμμα (Ctrl+Shift+R): κανένας δωρεάν διαδικτυακός σταθμός δεν
επιτρέπει να παίξει σε κοινό, οπότε η λίστα έχει τοπικούς φακέλους μουσικής με άδεια CC BY 4.0. Τα
αρχεία δεν είναι μέσα: κατεβάστε τα μία φορά από την πηγή κάθε εγγραφής (Άνοιγμα φακέλου, μετά Δοκιμή)
και γράψτε την αναφορά στο πρόγραμμα της προβολής (οδηγός χειριστή, ενότητα 14).

Ανακοινώσεις με την ηχογραφημένη φωνή του φεστιβάλ (Ctrl+Shift+V): κάθε μετάδοση ακούει τη φράση
στη γλώσσα της, με λεζάντες στον προβολέα, ποτέ πάνω από ταινία· οι αυτόματες (πριν από μια
προγραμματισμένη έναρξη, στο διάλειμμα, στο τέλος) ανοίγουν στις Ρυθμίσεις (οδηγός χειριστή, ενότητα
16). Τα αγγλικά έρχονται σε επόμενη έκδοση. Αντιγραμμένο χωρίς το setup, για να το βγάλετε από τον φορητό: σβήστε αυτόν τον φάκελο (και, αν θέλετε,
εκείνον). Τίποτα άλλο δεν αλλάζει στα Windows.

Έλεγχος ότι το αντίγραφο είναι σωστό: το SHA256SUMS έχει το SHA-256 κάθε αρχείου. Στο PowerShell,
μέσα σε αυτόν τον φάκελο:  Get-FileHash .\app\ecoframes_show_player.exe
και συγκρίνετε με τη γραμμή του στο SHA256SUMS.

Άδειες: το mpv είναι ελεύθερο λογισμικό με την άδεια GNU GPL 2 ή νεότερη· τα κείμενα των αδειών και
πού βρίσκεται ο πηγαίος κώδικας είναι στο licences\mpv (SOURCE-OFFER.txt)· το mpv 16 καναλιών με την
GNU GPL 3: licences\mpv16 (SOURCE-OFFER.txt). Η γραμματοσειρά Noto Sans:
SIL Open Font License (licences\NotoSans-OFL.txt). Οι άδειες του Flutter και των πακέτων του:
licences\flutter-and-packages.txt.


ENGLISH
=======

The Show Player plays the festival's films on the projector and sends their sound to the kit's hub.
This folder is the whole program: no Flutter, Visual Studio or the repository needed. mpv 0.40.0
(the show build) is inside, in app\mpv; for Inclusia's 16-channel card the player starts the
16-channel mpv in app\mpv16 by itself. The Microsoft Visual C++ runtime it needs is inside too
(app\vcruntime140.dll and the others). Only Training, spoken subtitles and the DCP conversion also
need Python 3 on the laptop.

Installing on another laptop (recommended): double-click EcoFrames-Show-Player-{{VERSION}}-setup.exe.
It is not signed, so Windows SmartScreen warns: "More info" > "Run anyway". Choose "Install for me
only" (no administrator, into %LOCALAPPDATA%\Programs\EcoFrames Show Player) or "Install for all
users" (administrator, Program Files). It puts EcoFrames Show Player, the Laptop Check, Training and
the guide in the Start menu and opens the Laptop Check at the end. A newer setup: run it, it upgrades
in place. To remove it: Settings > Apps > EcoFrames Show Player > Uninstall. Your settings and shows
(%LOCALAPPDATA%\EcoFramesShowPlayer) always stay. Without installing: as below.

1. Copy the whole folder to the show laptop's own disk, e.g. C:\ShowPlayer (not a USB stick that
   may come out, not a OneDrive folder).
2. Start it with a double click on "Start Show Player". Windows may ask the first time ("Windows
   protected your PC"): "More info" > "Run anyway". A show file (.show.json) dropped on
   "Start Show Player" opens at once.
3. Press C for the pre-show checks and fix what they say (the check "The player's mpv" must say
   mpv v0.40.0, next to the app). F1 shows every key.
4. The operator guide (operator-guide.pdf, Greek and English) walks through a show day and what to
   do when something goes wrong: B = BLACKOUT, H = the holding picture.

Language: Ctrl+, > LANGUAGE. Show mode (in the same settings): while it is on (and always while a
film is loaded) closing the window asks first and the window cannot be resized by accident. F11:
the window full screen on the laptop's own display.

Where it keeps its own files: %LOCALAPPDATA%\EcoFramesShowPlayer (the show log, the reports, the
settings, and in music\ the Radio / Music panel's list and folders).

Music before the programme and in the intermission (Ctrl+Shift+R): no free internet radio station
allows playing it to an audience, so the list holds local folders of CC BY 4.0 music. The files are
not inside: download them once from each entry's source (Open folder, then Test) and print the credit
in the programme (the operator guide, section 14).

Announcements with the festival's recorded voice (Ctrl+Shift+V): every broadcast hears the line in
its own language, with captions on the projector, never over a film; the automatic ones (before a
timed start, in the intermission, at the end) are turned on in Settings (the operator guide, section
16). English comes with a later version. Copied without the setup, to remove it from the laptop: delete this folder (and that one, if you wish). Nothing
else in Windows changes.

To check that the copy is right: SHA256SUMS has the SHA-256 of every file. In PowerShell, in this
folder:  Get-FileHash .\app\ecoframes_show_player.exe
and compare with its line in SHA256SUMS.

Licences: mpv is free software under the GNU GPL version 2 or later; the licence texts and where
its source is are in licences\mpv (SOURCE-OFFER.txt); the 16-channel mpv under the GNU GPL version 3:
licences\mpv16 (SOURCE-OFFER.txt). The Noto Sans font: SIL Open Font License
(licences\NotoSans-OFL.txt). Flutter's and its packages' licences: licences\flutter-and-packages.txt.

Command line (for the technician): app\ecoframes_show_player.exe [--show FILE] [--rehearsal]
[--mpv PATH] [--report LOG] [--fill-checksums SHOW] [--smoke]. The mpv used: --mpv, else the one in
app\mpv, else the show file's "mpv", else C:\tools\mpv-0.40.0 or C:\mpv-0.40.0.
