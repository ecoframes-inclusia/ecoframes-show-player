// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The words of the kit panels of P9 (the design notes of the player "The kit inside the player"): Broadcasts,
/// Routing, Transmitters, Kit tools, Profiles and Kit log. English here, Greek in [KitTextEl]
/// (kit_strings_el.dart: every member overridden; test/kit_panels_test.dart checks it). The words are
/// op-app's (app-operator/src) and the touchscreen's where they exist; the hub's own sentences (its
/// questions and refusals, a finding's text) stay as the hub writes them in English, and Greek phrases
/// a finding from its fields (control-api.md: "front ends may phrase their own").
library;

import 'package:player_core/player_core.dart';

class KitText {
  const KitText();

  // ---- shared -----------------------------------------------------------------------------------------

  String get cancel => 'Cancel';

  /// What the operator asks the kit for, in the questions ("Cinema EL: play USB 3+4 (mono mix)").
  String requestLabel(KitRequest r) => r.label;

  /// The button that repeats a request with `confirm=1` after the hub's question (op-app's CONFIRM).
  String confirmLabel(KitCommand c) => switch (c) {
        KitCommand.stop => 'Stop broadcasts',
        KitCommand.routingTestOn => 'Start routing test',
        KitCommand.route || KitCommand.suggestionApply => 'Change on air',
        KitCommand.routeReset => 'Restore on air',
        KitCommand.reloadProfile => 'Reload on air',
        KitCommand.profileApply || KitCommand.presentation => 'Apply on air',
        _ => 'Confirm',
      };
  String get waitingFirstStatus => "Waiting for Inclusia's first status...";
  String offlineLast(String time, String reason) => 'INCLUSIA OFFLINE since $time ($reason): what you see is the last status.';
  String get cardReadOnly => 'The microSD card cannot be written (faulty card?): profiles cannot be saved, deleted or '
      'applied and Inclusia keeps no log file. Replace the card.';
  String get clip => 'CLIP';
  String get silentChip => 'SILENT';
  String get routeQ => 'ROUTE?';
  String get routeQSemantics => 'Routing check: open the Routing panel';
  String get simConfirm => 'Tap Confirm (simulated)';
  String get simDecline => 'Tap Decline (simulated)';

  /// A profile push to the S31s (op-app's apply bar).
  String applyLine(HubApply a) => '${a.finished ? 'Applied' : 'Applying'}: ${a.what}  ·  ${[
        for (final b in a.boards) 'Transmitter module ${b.board == 'B' ? 2 : 1}: ${_applyState(b.state)}',
      ].join('  ·  ')}';
  String _applyState(String st) => switch (st) {
        'sending' => 'sending...',
        'done' => 'done',
        'waiting' => 'no link: sent when it reconnects',
        'rejected' => 'refused a setting',
        _ => st,
      };

  String broadcastName(HubBroadcast b) => b.name.isEmpty ? 'Broadcast ${b.index}' : b.name;

  /// A broadcast's air state as a chip (view.js `airBadge`).
  String air(HubBroadcast b) => !b.enabled
      ? 'DISABLED'
      : switch (b.air) {
          'on_air' => 'ON AIR',
          'starting' => 'STARTING',
          'error' => 'ERROR',
          'no_link' => 'NO LINK',
          _ => 'OFF',
        };

  /// "board A L".
  String boardSide(HubBroadcast b) => b.side.isEmpty ? 'board ${b.board} slot ${b.slot}' : 'board ${b.board} ${b.side}';

  /// "USB 1", "USB 3+4 (mono mix)", "silence": the hub's words.
  String routeText(HubRoute r) => r.hubText;
  String profileRoute(HubRoute r) => 'profile: ${routeText(r)}';
  String phonesListening(int n) => n == 1 ? '1 phone listening' : '$n phones listening';

  // P11q: the phone-only streams (ADR-0019; op-app's view.js phoneStreams/phoneAirBadge/phoneAirHint)
  String get phoneStreamsHeading => 'Phones only (not on Auracast)';

  /// 0.30.0 (P11v): a phone stream that should come from the laptop and is silent (the chip).
  String get quietShort => 'QUIET';

  // 0.27.0 (P11s, our test of 0.26.0): the loaded film's planned names and their state.
  String plannedHeading(String title) => 'Names of the loaded film, $title';
  String plannedState(PlannedState s) => switch (s) {
        PlannedState.applied => 'applied',
        PlannedState.waiting => 'waiting',
        PlannedState.notConfirmed => 'not confirmed',
        PlannedState.conflict => 'conflict',
        PlannedState.notApplied => 'not applied',
      };

  /// "Film: Cinema PT-BR · waiting (Inclusia hears sound on USB 1)". 0.52.1 (P19): an empty place of the film says
  /// "Film: not used, off" (or, in show mode, that Inclusia keeps it on air).
  String plannedLine(PlannedName p, String why) => p.profileOff
      ? "Film: ${slotWord(p.slot)} stays off: this broadcast is switched off in Inclusia's profile (Profiles, to switch it on)"
      : 'Film: ${p.off ? 'not used, off' : p.planned}'
      '${p.keptOnAir ? ' (not used in this film; Inclusia keeps it on air in show mode)' : ''} · ${plannedState(p.state)}${why.isEmpty ? '' : ' ($why)'}';
  String plannedNone(String why) => 'The loaded film brings no names: $why';
  String plannedUnplaced(List<String> slots) => 'No broadcast plays ${slots.map(slotWord).join(', ')} (its USB channel is not routed)';
  // P11w (ADR-0025): the plan the hub took (its own words), the loaded film's plan, the versions not sent
  String hubPlanLine(String text) => 'Inclusia: $text';
  /// 0.46.3 (P12t): the editor added the presentation time to a profile that had none.
  String presentationAdded(int ms) => "[show] presentation_ms = $ms added (the show's T; without it Inclusia runs without the presentation time).";
  String filmPlanLine(PlanChange p) => p.en;
  String planNotSent(List<String> slots) => 'Not sent to the phones: ${slots.map(slotWord).join(', ')} (without the laptop encoder Inclusia sends at most '
      '$hubEncodeMost phone streams; Settings > Inclusia)';
  String phoneStreamName(HubPhoneStream p) => p.name.isEmpty ? 'Phone-only stream ${p.index}' : p.name;
  String phoneAir(HubPhoneStream p) => !p.enabled
      ? 'OFF'
      : switch (p.air) {
          'on_air' => 'ON AIR',
          'waiting' => 'WAITING',
          _ => 'OFF',
        };
  String phoneAirHint(HubPhoneStream p, HubStatus h) {
    if (!p.enabled || p.air != 'waiting') return '';
    final m = h.multicast;
    if (m != null && !m.enabled) return 'Not sent: the phone streams are off in this profile (multicast).';
    if (m != null && m.enabled && !m.ethUp) return 'Not sent: Ethernet is down.';
    return "Not sent to the phones yet: the phone streams are starting, or this Inclusia's firmware does not send phone-only streams yet.";
  }
  String phoneStreamLine(HubPhoneStream p) => '${p.lang.isEmpty ? '---' : p.lang.toUpperCase()}  |  ${routeText(p.route)}  |  stream ${p.stream}';
  String phonesCount(int n) => n == 1 ? '1 phone' : '$n phones';
  String phonesShort(int n) => n == 1 ? '1 PHONE' : '$n PHONES';
  String onAirCount(HubStatus h) => '${h.broadcasts.where((b) => b.enabled && b.air == 'on_air').length} ON AIR';

  /// status.direct in the hub's own words (`hub_api_direct_text()`).
  String directTotal(HubDirect d) => !d.on
      ? 'Phone copies are off.'
      : (d.full
          ? 'Phones listening: ${d.copies} of ${d.cap}: full; more phones play the shared stream.'
          : 'Phones listening: ${d.copies} (most ${d.peak}, room for ${d.cap}).');
  String directFull(HubDirect d) => 'Inclusia is full: ${d.copies} of ${d.cap} phones have their own copy. More phones play '
      'the shared stream, which stops on many phones when the screen locks. To allow more, raise max_copies in '
      'control.ini ([direct]) and restart Inclusia.';
  String directRefused(HubDirect d) => !d.on || d.refusedFull == 0
      ? ''
      : (d.full
          ? 'Refused so far: ${d.refusedFull}.'
          : '${phonesCount(d.refusedFull)} ${d.refusedFull == 1 ? 'was' : 'were'} refused while Inclusia was full (room for ${d.cap}).');

  /// The level under a meter (view.js `levelText`).
  String levelText(MeterView m) {
    final rms = m.rmsDbfs ?? -120, peak = m.peakDbfs ?? -120;
    if (rms <= -120) return 'no signal';
    if (rms <= -60) return 'below -60 dBFS';
    return 'RMS ${rms.toStringAsFixed(1)} dBFS   peak ${peak.toStringAsFixed(1)}';
  }

  String levelSemantics(String name, MeterView m) =>
      '$name: level ${levelText(m)}${m.clipping ? ', clipping' : ''}${m.silent ? ', silent' : ''}';

  // ---- Routing ----------------------------------------------------------------------------------------

  String get routesLocked => 'Show mode is on: the routes are locked.';
  String routingCheckLine(HubStatus h) => h.routingCheckRunning
      ? 'Routing check: comparing the routes with the audio (evidence: ${h.routingCheckWindows} of 64 one-second windows).'
      : 'Routing check: waits for audio from the laptop.';
  String get liveNotSaved => "Live changes are not saved: a reload or a restart brings back the profile's routes.";
  String get backToProfile => "Back to the profile's routes";
  String sourceOf(String name) => '$name: source';
  String get disabledInProfile => 'Disabled in the profile: it has no output.';
  String get plays => 'Plays';
  String changedProfile(HubRoute r) => 'changed · profile: ${routeText(r)}';

  /// The routing check's finding: the hub's own sentence (English).
  String findingText(HubFinding f, String name, [String? other]) => f.text;
  String useRoute(HubRoute r) => 'Use ${routeText(r)}';
  String get dismiss => 'Dismiss';
  String chooseSource(String name) => '$name: choose a source';

  /// The source picker's buttons, as the touchscreen's (route.js `routeChoices`).
  String choiceLabel(HubRoute r) => r.silent ? 'Off' : (r.mix ? '${r.usbLabel} mono' : r.usbLabel);
  String choiceSemantics(String name, HubRoute r) => '$name: play ${routeText(r)}';
  String get otherMix => 'Other mix:';
  String firstChannel(String name) => '$name: first channel';
  String secondChannel(String name) => '$name: second channel';
  String get mix => 'Mix';
  String fromLaptop(HubUsb u) => 'From the laptop (${u.card ?? '${u.channels}-channel USB card'})';
  String inputSemantics(MeterView m) =>
      'USB ${m.ch + 1}: level ${levelText(m)}${m.clipping ? ', clipping' : ''}${m.silent ? ', silent' : ''}';
  String playedBy(List<String> names) => names.isEmpty ? 'not played' : names.join(', ');
  String findingsCount(int n) => n == 1 ? '1 FINDING' : '$n FINDINGS';
  String get liveRoutesChip => 'LIVE ROUTES';

  // ---- Transmitters -------------------------------------------------------------------------------------

  String get multicastHeading => 'Multicast (Wi-Fi phones)';
  String get phonesHeading => 'Phones listening';
  String txTitle(HubTransmitter t) => 'Transmitter module ${t.number} (board ${t.board}) - ${t.state}';
  String get linkUp => 'LINK UP';
  String get noLink => 'NO LINK';
  String get link => 'Link';
  String linkLine(HubTransmitter t) =>
      '${t.linkUp ? 'up' : 'down'}, downs ${t.linkDowns}, retransmits ${t.retransmits}, rejected ${t.rejected}';
  String get firmware => 'Firmware';
  String firmwareLine(HubTransmitter t) => '${t.fw ?? '-'}, role ${t.role ?? '-'}, chip ${t.chip ?? '-'}';
  String get firmwareMismatch => "firmware does not match Inclusia's link protocol: update this transmitter module";
  String get btAddress => 'BT address';
  String get waitingHello => "waiting for the transmitter module's HELLO";
  String get input => 'Input';
  String inputLine(HubTransmitter t) => '${t.input}, ring ${_f(t.ringMs, 1)} ms, drift '
      '${(t.driftPpm ?? 0) >= 0 ? '+' : ''}${_f(t.driftPpm, 3)} ppm';
  String get driftFix => 'Drift fix';
  String driftFixLine(double? slips, double? inserts, int resets) =>
      'slips/min ${_f(slips, 1)}, inserts/min ${_f(inserts, 1)}, resets $resets';
  String get cpu => 'CPU';
  String cpuLine(HubTransmitter t) => 'enc ${t.cpuEncPct ?? '-'} %, other ${t.cpuOtherPct ?? '-'} %, heap ${t.heapFree ?? '-'}';
  String get txPower => 'Power';
  String slot(int i) => 'Slot $i';
  String slotLine(HubSlot s) => '${_slot(s.state)}, sent ${s.sent}, late ${s.late}';

  /// 0.46.0 (P12q, contract/hub-api-chain): what the S31 receives on a slot.
  String slotReceives(int i) => 'Slot $i receives';
  String healthOk(HubTxHealth h) =>
      'ok${h.rmsDbfs == null ? '' : ', ${h.rmsDbfs!.toStringAsFixed(1)} dBFS'}${h.broadcast == null ? '' : ' (broadcast ${h.broadcast})'}';
  String _slot(String st) => switch (st) {
        'on_air' => 'ON AIR',
        'starting' => 'starting',
        'error' => 'ERROR',
        'off' => 'off',
        _ => st,
      };
  String statusAge(int ms) => 'last status ${(ms / 1000).round()} s ago';
  String get statusLabel => 'Status';
  String get noStatus => 'no status yet';
  String get lastEvent => 'Last event';
  String get noMulticast => 'This Inclusia sends no phone streams.';
  String get multicastOff => 'Off in this profile.';
  String multicastLine(HubMulticast m) =>
      '${m.ethUp ? 'Ethernet up' : 'Ethernet down'}, ${m.running ? 'sending' : 'not sending'}, dropped blocks ${m.droppedBlocks}';
  String streamLine(int i, double? pktPerS, int errors) => '#${i + 1} ${_f(pktPerS, 0)} pkt/s, errors $errors';
  String get phonesCounted =>
      'Counted: phones with their own copy of the sound (not the phones on the shared stream, not the Auracast listeners).';
  String get copiesStarted => 'Copies started';
  String copiesStartedValue(int n) => '$n since Inclusia started (a phone that comes back counts again)';
  String get refused => 'Refused';
  String refusedValue(int r, int full) => '$r, of them $full because Inclusia was full';
  String get expired => 'Ended without goodbye';
  String expiredValue(int n) => '$n (phones that left the Wi-Fi; many at once points to the Wi-Fi)';
  String get sendErrors => 'Send errors';
  String get udpPort => 'UDP port';
  String txAllReady(int n) => n == 2 ? 'BOTH READY' : 'READY';
  String txNotReady(List<HubTransmitter> bad) => bad
      .map((t) => 'Transmitter module ${t.number}: '
          '${!t.linkUp ? 'no link' : (t.state == 'ready' && t.versionMismatch ? 'firmware mismatch' : t.state)}')
      .join(', ');

  static String _f(num? v, int d) => v == null ? '-' : v.toStringAsFixed(d);

  // ---- Kit tools -----------------------------------------------------------------------------------------

  String get toolsLocked =>
      'Show mode is on: settings are locked. Only STOP, the speaker\'s volume and "Leave show mode" work.';
  String get routingTestLabel => 'Routing test (each broadcast plays its identification beeps)';
  String get routingTestOn => 'On: end the routing test';
  String get routingTestOff => 'Start the routing test';
  String get localListening => "Local listening (Inclusia's speaker)";
  String get noSpeaker => 'This Inclusia has no local monitor output.';
  String get speakerNotReady => 'The speaker is not ready.';
  String get nothingPlays => 'Nothing plays on this source.';
  String get speakerVolume => 'Speaker volume';
  String get volumeDown => 'Speaker volume down by 5';
  String get volumeUp => 'Speaker volume up by 5';
  String get laptopUsb => 'Laptop USB';

  /// The laptop's card as the touchscreen's "Laptop USB" card says it (view.js `usbCardText`).
  String usbCardText(HubUsb u) => u.waitingForLaptop
      ? 'Waiting for a laptop: USB-A port 1 (8 ch) or H2 (4 ch)'
      : '${u.channels} ch${u.port == null ? '' : ' on ${u.port}'}${u.card == null ? '' : ' · sound card "${u.card}"'}';
  String get usbWaitingHint => 'The first laptop to connect keeps its card until RESET.';
  String get screeningProfile => 'Screening profile';

  /// The live profile in one line, with its presentation time when the hub reports it (ADR-0015):
  /// with T set the extra delay (always 0 then) is left out.
  String profileLine(HubProfileLine p) {
    final t = p.t;
    final delay = t != null && t > 0 ? '' : '+${p.extraDelayMs} ms delay, ';
    final time = t == null ? '' : 'presentation time ${t == 0 ? 'off' : '$t ms'}, ';
    return '"${p.name}" ($delay${time}from ${p.source.isEmpty ? '-' : p.source})';
  }

  String tNote(HubProfileLine p) {
    final t = p.t;
    if (p.tDiffers) {
      return 'Inclusia holds ${p.appliedMs == 0 ? 'off' : '${p.appliedMs} ms'} now: the profile\'s time takes effect at the next '
          'start, or Inclusia could not apply it (see Logs, the Inclusia tab)';
    }
    if (t != null && t > 0 && (p.announcedMs ?? 0) > 0) return 'announced to the phones as ${p.announcedMs} ms';
    return '';
  }

  String get reload => 'Reload from microSD';
  String reloadNotFound(bool library) => library
      ? 'Apply a profile in Inclusia setup, Profiles tab: that writes profile.ini on the microSD card.'
      : 'Copy a profile to the microSD card as profile.ini (Inclusia setup, Profiles tab: Download .ini), then reload.';
  String get showModeRow => 'Show mode (locks all settings)';
  String get enterShow => 'Enter show mode';
  String get leaveShow => 'Leave show mode';
  String get enterShowTitle => 'Enter show mode?';
  String get enterShowBody => 'This locks START, the routing test, local listening, the routes and every profile change. STOP '
      "and the speaker's volume still work. Leaving show mode needs a tap on Inclusia's touchscreen.";
  String get listenOff => 'Off';
  String listenBroadcast(HubBroadcast b) => '${broadcastName(b)} (as sent: ${routeText(b.route)})';
  String listenChannel(int c, List<String> players) => 'USB ${c + 1}${players.isEmpty ? '' : ' - ${players.join(', ')}'}';
  String get settingsHeading => 'Inclusia settings (read-only)';
  String get settingsIntro => 'What the audience is told and how Inclusia serves phones, read from control.ini on the microSD '
      'card when Inclusia starts. To change them, edit that file on a PC and restart Inclusia.';
  String settingLabel(String key) => switch (key) {
        'venue.wifi_name' => 'Audience Wi-Fi',
        'venue.name' => 'Venue name',
        'venue.url' => 'Venue web page',
        'direct.on' => 'Phone copies (a copy of the sound for each phone)',
        'direct.max_copies' => 'Most phones at once',
        'direct.frames' => 'Sound frames per packet',
        'lan_open' => 'Control over the Wi-Fi',
        _ => key,
      };
  String settingValue(KitSettingRow r) => switch (r.key) {
        'direct.on' => r.value == 'on' ? 'on' : 'off',
        'lan_open' => switch (r.value) {
            'open' => 'open, no PIN',
            'pin' => "with Inclusia's PIN",
            _ => 'read-only (no PIN set)',
          },
        _ => r.value,
      };
  String settingNote(KitSettingRow r) {
    if (r.key == 'lan_open') return r.value == 'open' ? 'anyone on the Wi-Fi can control Inclusia (show build, ADR-0013)' : '';
    final fallback = r.key.startsWith('venue.') ? 'default' : "build's default";
    return switch (r.source) {
      'control.ini' => 'control.ini line ${r.line}',
      'invalid' => '$fallback (the value in control.ini was refused)',
      _ => '$fallback (not set in control.ini)',
    };
  }

  String settingRefused(KitSettingRow r) {
    final what = switch (r.key) {
      'venue.wifi_name' => 'the Wi-Fi name',
      'venue.name' => 'the venue name',
      'venue.url' => 'the web page',
      _ => r.key.split('.').last,
    };
    return 'control.ini${r.line > 0 ? ' line ${r.line}' : ''}: $what was refused; '
        '${r.key.startsWith('venue.') ? 'the default' : "the build's default"} is used.';
  }

  String settingNow(bool notSent) => notSent ? 'not sent now: the phone streams do not run' : "sent now (the build's default runs)";
  String get pendingChip => 'WAITING FOR INCLUSIA';
  String get routingTestChip => 'ROUTING TEST';
  String get speakerChip => 'SPEAKER ON';

  // ---- Profiles ----------------------------------------------------------------------------------------

  /// The live profile in one line (op-app's "Live now").
  String liveNow(HubProfileLine p) {
    final t = p.t;
    return 'Live now: "${p.name}"${p.source.isEmpty ? '' : ' (from ${p.source})'}'
        '${t == null ? '' : ' · presentation time ${t == 0 ? 'off' : '$t ms'}'}';
  }

  String get onTheCard => 'On the microSD card';
  String get refresh => 'Refresh';
  String get loadingProfiles => 'Reading the profiles on the card...';
  String listFailed(String reason) => 'Inclusia could not be read: $reason';
  String get emptyLibrary => 'No profiles on the card yet.';
  String openFile(String name) => 'Open $name in the editor';
  String get liveChip => 'LIVE';
  String bytes(int n) => '$n B';
  String get applyFile => 'Apply';
  String applyFileSemantics(String name) => 'Apply $name';
  String get deleteYes => 'Delete';
  String deleteTitle(String name) => 'Delete $name?';
  String get deleteBody => 'The file is removed from the microSD card. The live profile does not change.';
  String get noLibrary => 'This connection cannot reach the profile files on Inclusia\'s microSD card (the laptop cable does not '
      'carry them yet). Edit a copy of the live profile or a new one here, download it, copy it to the card as profile.ini, '
      'then use "Reload from microSD" in Inclusia setup, Tools tab.';
  String get editCopy => 'Edit a copy of the live profile';
  String newProfile(int n) => "New profile (default for this Inclusia's $n-channel card)";
  String usbautoNote(int n) => 'No laptop has connected yet: until one does, Inclusia runs as the $n-channel card; a laptop on '
      'H2 makes it the 4-channel card. A profile that works on both cards fits either.';
  String get profilesLocked => 'Show mode is on: you can edit, but saving and applying wait until you leave show mode.';

  // ---- the profile editor -----------------------------------------------------------------------------------

  String get editorTitle => 'Profile';
  String get fileLabel => 'File';
  String get formMode => 'Form';
  String get iniMode => 'INI text';
  String notValid(String problem) => 'Not valid: $problem';
  String get validUnsaved => 'Valid, not saved yet.';
  String get valid => 'Valid.';
  String cardRefused(String cardErr) => '${_cap(cardErr)}: this Inclusia refuses it when it is applied.';
  String moveToCard(int n) => 'Move it to the $n-channel card';
  String get makeBoth => 'Make it work on both cards';
  String viaRoutes(int n) => 'This Inclusia has the $n-channel card: it plays the routes for that card.';
  String moveFailed(int n, String why) => 'Cannot move the profile to the $n-channel card: $why.';
  String movedToCard(int n) => "Now for the $n-channel card: check each broadcast's USB channel.";
  String addedOtherCard(int n) => "Added the default routes for the $n-channel card: check them against the laptop's layout.";
  String saveOtherCardTitle(int n) => 'Save a profile for the $n-channel card?';
  String saveOtherCardBody(String cardErr, String? over) =>
      '${_cap(cardErr)}. The file is saved${over == null ? '' : ' over $over'}, but this Inclusia refuses it when it is applied.';
  String get saveAnyway => 'Save anyway';
  String overwriteTitle(String name) => 'Overwrite $name?';
  String get overwriteBody => 'The file on the microSD card is replaced.';
  String get overwrite => 'Overwrite';
  String savedTo(String path) => 'Saved to $path.';
  String get closeUnsavedTitle => 'Close without saving?';
  String get closeUnsavedBody => 'The changes made here are lost.';
  String get closeAnyway => 'Close';
  String get editorKeys => 'Esc closes, Ctrl+S saves to the card; B is BLACKOUT outside the text fields';
  String get closeEditor => 'Close';
  String get downloadIni => 'Download .ini';
  String get saveToCard => 'Save to card';
  String get saveAndApply => 'Save and apply';
  String get cannotApplyOther => 'This Inclusia refuses a profile for the other USB card.';
  String get showSection => 'Show';
  String get showName => "Show name (Inclusia's screen and logs)";
  String get presentationLabel => 'Presentation time (ms), 0 = off';
  String get presentationHelp => '100..2000: the whole path from the laptop to the listener\'s ear; start about 800, measured per hall';
  String get extraDelay => 'Extra delay (ms)';
  String get extraDelayWithT => '0 while a presentation time is set';
  String get txPowerLabel => 'Transmit power (dBm)';
  String get usbCardLabel => 'USB card (the routes move with it)';
  String cardChoice(int n, bool thisHub) => '${switch (n) {
        4 => '4 channels (four versions)',
        8 => '8 channels (four stereo pairs)',
        16 => '16 channels (sixteen mono versions)',
        _ => '$n channels',
      }}${thisHub ? ' - this Inclusia' : ''}';
  String worksOnBoth(int n) => 'Works on both cards: routes for the $n-channel card too';
  String get worksOnBothHelp => 'One file for either USB port (the usbauto build): Inclusia plays the routes of the card it has. '
      'Names, languages and everything else are shared.';
  String get multicastLegend => 'Multicast to phones over Wi-Fi';
  String group(int i) => 'Group for broadcast $i';
  // P11q: the phone-only streams [phone.N] (ADR-0019) and the mono 8-channel layout
  String get phonesLegend => 'Phones only (not on Auracast)';
  String get phonesHelp => 'Up to four more versions sent to the phones only (Wi-Fi multicast and copies), never to headsets or hearing '
      'aids. They need a USB channel no broadcast reads: the Mono 8 layout puts the broadcasts on USB 1..4 and these on USB 5..8. '
      'The Show Player names and switches them for each film between films.';
  String phoneLegend(int i) => 'Phone-only stream $i';
  String get phoneKeptOff => 'Off, kept in the file with its name.';
  String get phoneRemove => 'Remove it from the file';
  String phoneGroup(int i) => 'Group for phone-only stream $i';
  String get mono8Button => 'Mono 8 layout';
  String get mono8Tip => 'Eight mono versions on the 8-channel card: broadcast N on USB N, phone-only stream N on USB 4+N '
      "(the show's USB layout \"eight mono versions\"); names and settings stay";
  String get mono8Done => 'Mono 8 layout: the broadcasts on USB 1..4, the phone-only streams on USB 5..8. Check and save.';
  String get mono8Already => 'This profile routes eight mono versions (Mono 8 layout).';
  // P11w: the 16-channel card (ADR-0020), the film plan's keys (ADR-0025) and the touchscreen's language
  String get phonesHelp16 => 'Up to twelve more versions sent to the phones only (Wi-Fi multicast and copies), never to headsets or '
      'hearing aids: sixteen versions in all on the 16-channel card. The Mono 16 layout puts the broadcasts on USB 1..4 and these on '
      'USB 5..16. The Show Player switches on, for each film between films, only the ones the film has.';
  String get mono16Button => 'Mono 16 layout';
  String get mono16Tip => 'Sixteen mono versions on the 16-channel card: broadcast N on USB N, phone-only stream N on USB 4+N; '
      'names and settings stay';
  String get mono16Done => 'Mono 16 layout: the broadcasts on USB 1..4, the phone-only streams on USB 5..16. Check and save.';
  // 0.54.0 (P24): the 16-channel layouts with the hall's own stereo pair (USB 1+2, the film's Original)
  String get hallSharedButton => 'Hall pair, shared';
  String get hallSharedTip => "The hall's own stereo pair on USB 1+2 (the Original), shared: broadcast 1 reads the pair as its mono "
      'mix (its phone stream in stereo), broadcasts 2..4 on USB 3..5, phone-only streams 1..11 on USB 6..16, the line out on '
      'USB 1+2. Before show mode: show mode keeps the routes.';
  String get hallSharedDone => "Hall pair, shared: the line out and broadcast 1 on USB 1+2, broadcasts 2..4 on USB 3..5, the phone-only "
      'streams on USB 6..16. Check and save.';
  String get hallCopyButton => 'Hall pair with a copy';
  String get hallCopyTip => "The hall's own stereo pair on USB 1+2 (the Original) and its mono copy on USB 3 for broadcast 1; "
      'broadcasts 2..4 on USB 4..6, phone-only streams 1..10 on USB 7..16, the line out on USB 1+2. Before show mode: show mode '
      'keeps the routes.';
  String get hallCopyDone => 'Hall pair with a copy: the line out on USB 1+2, broadcasts 1..4 on USB 3..6, the phone-only streams on '
      'USB 7..16. Check and save.';
  String layoutAlready(String layout) => switch (layout) {
        'hall16' => "This profile routes the hall's pair, shared.",
        'hall16c' => "This profile routes the hall's pair with a copy.",
        _ => 'This profile routes sixteen mono versions (Mono 16 layout).',
      };
  String get mono16Already => 'This profile routes sixteen mono versions (Mono 16 layout).';
  String get planLegend => 'Phone sound and the touchscreen';
  String get hubEncodeMaxLabel => 'Phone streams Inclusia encodes itself';
  String get hubEncodeMaxDefault => "Inclusia's default";
  String get qualityLabel => 'Phone sound quality';
  String qualityChoice(int kbps) => kbps == 0 ? 'Auto (128, 96 or 64 kbit/s by the number of streams)' : '$kbps kbit/s, every stream';
  String get uiLangLabel => 'Touchscreen language';
  String get uiLangHelp => "e.g. ell, eng, pt-BR; empty = Inclusia's own";
  String get planHelp => 'Inclusia encodes the first phone streams sent itself and the Show Player\'s laptop encoder the rest. '
      'Auto: 128 kbit/s up to 4 streams, 96 up to 6, 64 above (the laptop always 128). The Show Player writes its festival '
      'language as the touchscreen language.';
  String get sap => 'Announce with SAP';
  String get doubleSend => 'Send each packet twice';
  String broadcastLegend(int i) => 'Broadcast $i';
  String get bcName => "Broadcast name (shown in the phone's list)";
  String get bcNameHint => 'Latin letters read best on receivers';
  String get language => 'Language (ISO 639-3)';
  String langHelp(String code) => code.length == 3 ? (_langs[code] ?? code) : 'e.g. eng, ell';
  static const _langs = {
    'eng': 'English', 'ell': 'Greek', 'fra': 'French', 'deu': 'German', 'ita': 'Italian', 'spa': 'Spanish', //
    'tur': 'Turkish', 'bul': 'Bulgarian', 'rus': 'Russian', 'ukr': 'Ukrainian', 'ron': 'Romanian', 'srp': 'Serbian',
    'sqi': 'Albanian', 'alb': 'Albanian', 'ara': 'Arabic', 'zho': 'Chinese', 'jpn': 'Japanese', 'por': 'Portuguese',
    'nld': 'Dutch', 'pol': 'Polish', 'heb': 'Hebrew', 'fas': 'Persian', 'urd': 'Urdu', 'hin': 'Hindi',
  };
  String get programInfo => 'Program info';
  String get preset => 'Quality preset';
  String get rtn => 'Retransmissions (0 = preset)';
  String get board => 'Board';
  String get boardA => 'A (transmitter module 1)';
  String get boardB => 'B (transmitter module 2)';
  String get slotField => 'Slot';
  String get slotL => '0 (L)';
  String get slotR => '1 (R)';

  /// 0.46.0 (P12q): slots 2..3 (Option A, Inclusia's TDM builds only).
  String slotTdm(int n) => '$n (TDM)';

  /// 0.46.0 (P12q): a profile's language codes the hub rewrites to ISO 639-3 (show_parse_result_t.notes).
  String langsRewritten(String notes) => "Languages written as ISO 639-3 (Auracast's code): $notes. Saving writes them so.";
  String usbChannelField(int card) => 'USB channel${card == 0 ? '' : ' ($card-channel card)'}';
  String mixedWith(int card) => 'Mixed to mono with${card == 0 ? '' : ' ($card-channel card)'}';
  String get mixNone => 'none (mono)';
  String get broadcastId => 'Broadcast ID';
  String get broadcastIdHelp => '0 = automatic (from the transmitter module\'s address)';
  String get broadcastIdBad => 'a number, or hexadecimal as 0x1A2B3C';
  String get encrypted => 'Encrypted (public screenings stay open)';
  String get code => 'Broadcast code';
  String bytesOf(int n, int max) => '$n/$max bytes';
  String get wholeNumber => 'a whole number';

  static String _cap(String t) => t.isEmpty ? t : '${t[0].toUpperCase()}${t.substring(1)}';

  // ---- Kit log ------------------------------------------------------------------------------------------

  /// "00:01:14", days added after 24 h (op-app's uptimeText).
  String uptime(int ms) {
    final s = ms ~/ 1000;
    final d = s ~/ 86400;
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d > 0 ? '${d}d ' : ''}${two((s % 86400) ~/ 3600)}:${two((s % 3600) ~/ 60)}:${two(s % 60)}';
  }

  String logDownloadFailed(String reason) => 'The log could not be downloaded: $reason';
  String get logNotAvailable => "Inclusia's log is not available through this connection (the laptop cable does not carry it yet).";
  String get warningsOnly => 'Warnings and errors only';
  String get downloadLog => 'Download log';
  String get logPaused => 'A film is loaded: the log is read when you press Refresh (nothing extra goes to Inclusia during a film).';
  String logLive(int s) => 'Read every $s s while this panel is open.';
  String get logSemantics => 'Inclusia log, newest first';
  String get logEmpty => 'Nothing yet.';
  String get loadingLog => 'Reading Inclusia\'s log...';
  String get noLogChip => 'NO LOG HERE';
}
