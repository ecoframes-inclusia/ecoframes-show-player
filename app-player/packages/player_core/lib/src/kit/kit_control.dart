// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The kit's controls (P4, the design notes of the player "Kit controls"): start and stop the broadcasts, show
/// mode on and off, and the presentation time T, each through the hub's control API
/// (docs/control-api.md) with the hub's own rules: its `CONFIRM_REQUIRED` question shown as the hub
/// words it, its refusals (`SHOW_MODE`, `BUSY`, ...) shown as they come, and leaving show mode
/// waiting for a tap on the hub. The player adds one rule of its own: while a film is loaded every
/// kit change asks first. Every step goes into the show log.
library;

import 'dart:async';
import 'dart:convert';

import '../msg.dart';
import 'hub_status.dart';
import 'kit_client.dart';
import 'show_profile.dart' show parseProfile;

/// What the operator asks the kit to do.
enum KitCommand {
  /// `start`: the broadcasts on air.
  start('start', 'Start the broadcasts'),

  /// `stop`: every broadcast off (on air: the hub asks first).
  stop('stop', 'Stop the broadcasts'),

  /// `show_mode on=1`: the kit's settings locked for the screening.
  showModeOn('show_mode', 'Turn show mode on'),

  /// `show_mode on=0`: from the laptop it waits for a tap on the hub.
  showModeOff('show_mode', 'Leave show mode'),

  /// The live profile's `[show] presentation_ms`: read, changed, saved in the kit's profile library
  /// as [KitControl.profileName] and applied (`profile_apply`, impact `sync` on air).
  presentation('profile_apply', 'Change the presentation time T'),

  // ---- P9: the operator web app's actions (the design notes of the player "The kit inside the player") ----

  /// `routing_test on=1`: every broadcast plays its identification beeps (on air: the hub asks).
  routingTestOn('routing_test', 'Start the routing test'),
  routingTestOff('routing_test', 'End the routing test'),

  /// `monitor channel=` or `broadcast=`: the hub's own speaker (never a broadcast).
  monitor('monitor', 'Local listening'),

  /// `monitor_volume volume=`: allowed in show mode too.
  monitorVolume('monitor_volume', 'Speaker volume'),

  /// `route broadcast= ch= ch2=`: what one broadcast plays (on air: the hub asks).
  route('route', 'Change the source'),

  /// `route_reset broadcast=all`: back to the profile's routes.
  routeReset('route_reset', "Back to the profile's routes"),

  /// `suggestion_apply` / `suggestion_dismiss broadcast=`: the routing check's suggestion.
  suggestionApply('suggestion_apply', 'Use the suggested source'),
  suggestionDismiss('suggestion_dismiss', 'Dismiss the routing check'),

  /// `reload_profile`: profile.ini read again from the microSD card.
  reloadProfile('reload_profile', 'Reload the profile from the microSD card'),

  /// `profile_apply name=`, `profile_save name= text=`, `profile_delete name=`: the library.
  profileApply('profile_apply', 'Apply a profile'),
  profileSave('profile_save', 'Save a profile'),
  profileDelete('profile_delete', 'Delete a profile');

  const KitCommand(this.action, this.label);

  /// The control API's action name.
  final String action;

  /// For the operator and the log.
  final String label;

  /// While a film is loaded the player asks first (its own rule since P4) for every change the
  /// audience could hear; not for the hub's own speaker, a dismissed finding, the end of the routing
  /// test or a file saved or deleted on the card.
  bool get asksDuringFilm => switch (this) {
        monitor || monitorVolume || suggestionDismiss || profileSave || profileDelete || routingTestOff => false,
        _ => true,
      };
}

class KitRequest {
  const KitRequest(this.command, {this.presentationMs, this.args = const {}, this.text});

  /// P9: what one broadcast plays (`route`; [target] its name for the words).
  KitRequest.route(int broadcast, HubRoute r, {String target = ''})
      : this(KitCommand.route, args: {'broadcast': broadcast, 'ch': r.ch, 'ch2': r.ch < 0 ? -1 : r.ch2, 'target': target});

  /// P9: the routing check's suggestion used or dismissed for [broadcast].
  KitRequest.suggestion(int broadcast, {required bool apply, String target = '', HubRoute? suggest})
      : this(apply ? KitCommand.suggestionApply : KitCommand.suggestionDismiss,
            args: {'broadcast': broadcast, 'target': target, if (suggest != null) 'ch': suggest.ch, if (suggest != null) 'ch2': suggest.ch2});

  /// P9: the hub's speaker plays a USB [channel] (0-based), a [broadcast] (1..4) as it is sent, or
  /// nothing (neither).
  KitRequest.monitor({int? channel, int? broadcast, String target = ''})
      : this(KitCommand.monitor, args: {
          if (broadcast != null) 'broadcast': broadcast else 'channel': channel ?? -1,
          'target': target,
        });

  /// P9: the speaker's volume, 0..100.
  KitRequest.volume(int volume) : this(KitCommand.monitorVolume, args: {'volume': volume});

  /// P9: a library file applied, deleted or saved (with its INI [text]).
  KitRequest.profile(KitCommand command, String name, {String? text}) : this(command, args: {'name': name}, text: text);

  final KitCommand command;

  /// The new T for [KitCommand.presentation]: 0 (off) or 100..2000.
  final int? presentationMs;

  /// P9: the request's values (`broadcast`, `ch`, `ch2`, `channel`, `volume`, `name`; `target` is a
  /// broadcast's name for the words only, never sent).
  final Map<String, Object?> args;

  /// P9: a profile's INI text for `profile_save` (never logged: its size is).
  final String? text;

  /// The route a `route` (or a suggestion) request names.
  HubRoute? get routeArg => args['ch'] is int ? HubRoute(args['ch'] as int, args['ch2'] is int ? args['ch2'] as int : -1) : null;

  /// The broadcast's name for the words ("Broadcast 2" when it has none).
  String get target => args['target'] is String && (args['target'] as String).isNotEmpty
      ? args['target'] as String
      : (args['broadcast'] is int ? 'Broadcast ${args['broadcast']}' : '');

  String get label => switch (command) {
        KitCommand.presentation => 'Set the presentation time T to ${presentationMs == 0 ? 'off (0)' : '$presentationMs ms'}',
        KitCommand.route => '$target: play ${routeArg?.hubText ?? '?'}',
        KitCommand.suggestionApply => '$target: use the suggested source${routeArg == null ? '' : ' (${routeArg!.hubText})'}',
        KitCommand.suggestionDismiss => '$target: dismiss the routing check',
        KitCommand.monitor => args['broadcast'] is int && (args['broadcast'] as int) > 0
            ? 'Local listening: $target as it is sent'
            : (args['channel'] is int && (args['channel'] as int) >= 0 ? 'Local listening: USB ${(args['channel'] as int) + 1}' : 'Local listening off'),
        KitCommand.monitorVolume => 'Speaker volume ${args['volume']}',
        KitCommand.profileApply || KitCommand.profileSave || KitCommand.profileDelete => '${command.label}: ${args['name']}',
        _ => command.label,
      };

  /// The form fields of the request (without `confirm`).
  Map<String, String> get fields => switch (command) {
        KitCommand.showModeOn => {'on': '1'},
        KitCommand.showModeOff => {'on': '0'},
        KitCommand.presentation => {'name': KitControl.profileName},
        KitCommand.routingTestOn => {'on': '1'},
        KitCommand.routingTestOff => {'on': '0'},
        KitCommand.route => {'broadcast': '${args['broadcast']}', 'ch': '${args['ch']}', 'ch2': '${args['ch2']}'},
        KitCommand.routeReset => {'broadcast': 'all'},
        KitCommand.suggestionApply || KitCommand.suggestionDismiss => {'broadcast': '${args['broadcast']}'},
        KitCommand.monitor => args.containsKey('broadcast') ? {'broadcast': '${args['broadcast']}'} : {'channel': '${args['channel']}'},
        KitCommand.monitorVolume => {'volume': '${args['volume']}'},
        KitCommand.profileApply || KitCommand.profileDelete => {'name': '${args['name']}'},
        KitCommand.profileSave => {'name': '${args['name']}', 'text': text ?? ''},
        _ => const {},
      };

  Map<String, Object?> toLog() => {
        'action': command.action,
        'command': command.name,
        if (presentationMs != null) 'presentation_ms': presentationMs,
        for (final e in args.entries)
          if (e.key != 'target' || (e.value is String && (e.value as String).isNotEmpty)) e.key: e.value,
        if (text != null) 'bytes': utf8.encode(text!).length,
      };
}

/// A question for the operator before a kit change.
sealed class KitQuestion {
  const KitQuestion(this.request);

  final KitRequest request;

  /// Who asks: `player` (a film is loaded) or `hub` (the hub's `CONFIRM_REQUIRED`).
  String get by;

  /// The text the operator reads (English).
  String get text;

  /// [text] with its code (the hub's own words are a value: they stay as the hub wrote them).
  Msg get msg;
}

/// The player's own question: a film is loaded, so every kit change asks first.
class FilmLoadedQuestion extends KitQuestion {
  const FilmLoadedQuestion(super.request, {required this.film});

  /// The film on the projector.
  final String film;

  @override
  String get by => 'player';

  @override
  String get text => switch (request.command) {
        KitCommand.stop => '$film is on the projector. Stop the broadcasts now? Every listener loses the sound.',
        KitCommand.presentation => '$film is on the projector. Changing T now moves every listener\'s sound '
            'against the picture until the next film starts (the player sets the lead when a film loads).',
        KitCommand.showModeOff => '$film is on the projector. Leave show mode now? Inclusia\'s settings can then be '
            'changed during the film.',
        _ => '$film is on the projector. ${request.label} now?',
      };

  @override
  Msg get msg => Msg('kit.film_loaded_ask', text, {
        'film': film,
        'command': request.command.name,
        't': request.presentationMs,
        // P9: what the request names (a broadcast, a route, a file), for the words of another language.
        for (final e in request.args.entries) 'arg_${e.key}': e.value,
      });
}

/// The hub's question (`CONFIRM_REQUIRED`): [text] exactly as the hub words it.
class HubQuestion extends KitQuestion {
  const HubQuestion(super.request, {required this.confirmText, this.impact = const [], this.restarts = const [], this.phoneChanges = const []});

  /// The hub's `confirm_text`.
  final String confirmText;

  /// A profile change: what it touches (`live`, `audio`, `bcast`, `all`, `mcast`, `sync`, `phone`) and
  /// the broadcasts that restart (1..4).
  final List<String> impact;
  final List<int> restarts;

  /// The phone-only streams (1..12) the change re-announces, starts or stops (`phone_changes`, ADR-0019).
  final List<int> phoneChanges;

  @override
  String get by => 'hub';

  @override
  String get text => confirmText;

  @override
  Msg get msg => Msg('text', confirmText);
}

enum KitOutcomeKind {
  /// The hub did it.
  done,

  /// The hub waits for a tap on its touchscreen (leaving show mode): [KitOutcome.pendingId].
  pending,

  /// The operator said no (to the player's or the hub's question).
  declined,

  /// The hub refused (`SHOW_MODE`, `BUSY`, `NO_CARD`, ...): [KitOutcome.code], the hub's message.
  refused,

  /// No answer, or the player could not do it (no kit, an unreadable profile).
  failed,
}

class KitOutcome {
  const KitOutcome(this.kind, this.message, {this.code, this.pendingId, this.impact = const [], this.note, this.body = const {}});

  /// An outcome in the player's words: [message] is [note]'s English.
  KitOutcome.of(this.kind, Msg this.note, {this.code, this.pendingId, this.impact = const [], this.body = const {}}) : message = note.en;

  /// The hub's whole answer (P9: `line` of a refused profile, `bytes` of a saved one).
  final Map<String, Object?> body;

  final KitOutcomeKind kind;

  /// For the operator: what happened, the hub's words where it gave some.
  final String message;

  /// [message] with its code; null = the hub's own words ([message] as it is).
  final Msg? note;

  /// What the operator reads.
  Msg get msg => note ?? Msg('text', message);
  final String? code;
  final int? pendingId;

  /// A profile apply: what it changed (the hub's `impact`).
  final List<String> impact;

  bool get ok => kind == KitOutcomeKind.done || kind == KitOutcomeKind.pending;

  @override
  String toString() => '${kind.name}${code == null ? '' : ' $code'}: $message';
}

/// The kit's controls over [client]. [log] writes a show-log line (type, data).
class KitControl {
  KitControl(this.client, {required this.log});

  /// The library file the player writes the profile with a new T to (the design notes of the player "Kit
  /// controls": a fixed name, so the library gets one file of the player's and never loses one of
  /// the operator's).
  static const profileName = 'show-player.ini';

  final KitClient client;
  final void Function(String type, Map<String, Object?> data) log;

  /// The PIN the operator typed this session (never saved; only asked when the hub needs one).
  String? _pin;

  /// That PIN, for the now-playing reports (P9) to a hub that needs one; null = none given.
  String? get pin => _pin;

  /// 0.20.0 (Settings > Kit): the PIN forgotten; the next change that needs it asks again.
  void forgetPin() {
    if (_pin == null) return;
    _pin = null;
    log('kit_pin', {'given': false}); // never the PIN itself
  }

  /// The hub confirmations this player asked for and still waits for: id -> what.
  final _pending = <int, String>{};
  final _notices = StreamController<Msg>.broadcast(sync: true);

  /// What became of a hub confirmation the player asked for ("The hub: Leave show mode confirmed").
  Stream<Msg> get notices => _notices.stream;

  /// Runs [r]: the player's question while [filmLoaded] names a film, then the request; the hub's
  /// question when it asks; the PIN when the hub needs one ([askPin]; null = none can be given).
  Future<KitOutcome> run(
    KitRequest r, {
    String? filmLoaded,
    required Future<bool> Function(KitQuestion q) ask,
    Future<String?> Function(Msg reason)? askPin,
  }) async {
    log('kit_request', r.toLog());
    if (r.command == KitCommand.presentation) {
      final t = r.presentationMs;
      if (t == null || !(t == 0 || (t >= 100 && t <= 2000))) {
        return _result(r, KitOutcome.of(KitOutcomeKind.failed, const Msg('kit.t_range', 'T must be 0 (off) or 100..2000 ms.')));
      }
    }
    if (filmLoaded != null && r.command.asksDuringFilm && !await _ask(FilmLoadedQuestion(r, film: filmLoaded), ask)) {
      return _result(r, KitOutcome.of(KitOutcomeKind.declined, const Msg('kit.declined', 'Not sent: the operator said no.')));
    }
    try {
      if (r.command == KitCommand.presentation) {
        final prepared = await _prepareProfile(r, askPin);
        if (prepared != null) return _result(r, prepared);
      }
      var answer = await _post(r, confirm: false, askPin: askPin);
      if (answer.error == 'CONFIRM_REQUIRED') {
        final q = HubQuestion(
          r,
          confirmText: answer.body['confirm_text'] is String && (answer.body['confirm_text'] as String).isNotEmpty
              ? answer.body['confirm_text'] as String
              : answer.message,
          impact: [for (final x in answer.body['impact'] is List ? answer.body['impact'] as List : const []) if (x is String) x],
          restarts: [for (final x in answer.body['restarts'] is List ? answer.body['restarts'] as List : const []) if (x is int) x],
          phoneChanges: [
            for (final x in answer.body['phone_changes'] is List ? answer.body['phone_changes'] as List : const []) if (x is int) x,
          ],
        );
        if (!await _ask(q, ask)) {
          return _result(r,
              KitOutcome.of(KitOutcomeKind.declined, const Msg('kit.declined_hub', 'Not done: the operator said no to Inclusia\'s question.')));
        }
        answer = await _post(r, confirm: true, askPin: askPin);
      }
      return _result(r, _outcome(r, answer));
    } on KitException catch (e) {
      return _result(r,
          KitOutcome.of(KitOutcomeKind.failed, Msg('kit.no_answer', 'Inclusia did not answer: ${e.reason}', {'error': e.reason}), code: e.code));
    }
  }

  /// The hub's state: reports what became of the hub confirmations this player asked for.
  void onView(KitView v) {
    final res = v.pendingResult;
    if (res == null) return;
    final what = _pending.remove(res.id);
    if (what == null) return;
    log('kit_pending_result', {'id': res.id, 'what': what, 'result': res.result});
    _notices.add(Msg('kit.pending_result', 'Inclusia: "$what" ${res.result}', {'what': what, 'result': res.result}));
  }

  /// P9: a profile file's text (`GET /api/v1/profiles/<name>`: it may hold a broadcast code, so the
  /// hub may ask for the PIN), or why it could not be read.
  Future<({String? text, KitOutcome? error})> readProfile(String name, {Future<String?> Function(Msg reason)? askPin}) async {
    final r = await _withPin(askPin, () => client.profileText(name, pin: _pin));
    return (text: r.value, error: r.error);
  }

  /// The ids of the hub confirmations this player still waits for.
  Set<int> get waiting => {..._pending.keys};

  Future<bool> _ask(KitQuestion q, Future<bool> Function(KitQuestion q) ask) async {
    final yes = await ask(q);
    log('kit_asked', {
      ...q.request.toLog(),
      'by': q.by,
      'text': q.text,
      if (q is HubQuestion && q.impact.isNotEmpty) 'impact': q.impact,
      if (q is HubQuestion && q.restarts.isNotEmpty) 'restarts': q.restarts,
      if (q is HubQuestion && q.phoneChanges.isNotEmpty) 'phone_changes': q.phoneChanges,
      'answer': yes ? 'yes' : 'no',
    });
    return yes;
  }

  /// T: the live profile read, changed and saved as [profileName]; the apply follows. Null = ready;
  /// else the outcome that stops it.
  Future<KitOutcome?> _prepareProfile(KitRequest r, Future<String?> Function(Msg reason)? askPin) async {
    final text = await _withPin(askPin, () => client.profileText('profile.ini', pin: _pin));
    if (text.error != null) return text.error;
    final changed = setPresentationMs(text.value!, r.presentationMs!);
    final save = await _post(KitRequest(r.command), action: 'profile_save', fields: {'name': profileName, 'text': changed}, askPin: askPin);
    if (!save.ok) {
      return KitOutcome.of(KitOutcomeKind.refused,
          Msg('kit.save_failed', 'The profile with the new T could not be saved: ${save.message}', {'error': save.message}),
          code: save.error);
    }
    log('kit_profile_saved', {'name': profileName, 'bytes': save.body['bytes'], 'presentation_ms': r.presentationMs});
    return null;
  }

  Future<({T? value, KitOutcome? error})> _withPin<T>(Future<String?> Function(Msg reason)? askPin, Future<T> Function() f) async {
    for (var round = 0;; round++) {
      try {
        return (value: await f(), error: null);
      } on KitException catch (e) {
        final retry = await _pinRetry(e.code, e.reason, askPin, round);
        if (retry != null) return (value: null, error: retry);
      }
    }
  }

  /// After a PIN error: null = try again with the PIN the operator typed; else the outcome.
  Future<KitOutcome?> _pinRetry(String? code, String message, Future<String?> Function(Msg reason)? askPin, int round,
      {int? attemptsLeft}) async {
    if ((code != 'PIN_REQUIRED' && code != 'PIN_WRONG') || askPin == null || round >= 3) {
      return KitOutcome(code == null ? KitOutcomeKind.failed : KitOutcomeKind.refused, message, code: code);
    }
    final pin = await askPin(code == 'PIN_WRONG'
        ? (attemptsLeft != null
            ? Msg('kit.pin_wrong_left', 'Wrong PIN: $attemptsLeft more tries before Inclusia locks PIN checks.', {'left': attemptsLeft})
            : Msg('kit.pin_wrong', 'Wrong PIN: $message', {'error': message}))
        : const Msg('kit.pin_needed', 'Inclusia needs its PIN for changes from the laptop.'));
    if (pin == null || pin.isEmpty) {
      return KitOutcome.of(KitOutcomeKind.declined, const Msg('kit.no_pin', 'No PIN given: nothing was changed.'), code: code);
    }
    _pin = pin;
    log('kit_pin', {'given': true}); // never the PIN itself
    return null;
  }

  Future<KitAnswer> _post(KitRequest r,
      {bool confirm = false, String? action, Map<String, String>? fields, Future<String?> Function(Msg reason)? askPin}) async {
    for (var round = 0;; round++) {
      final a = await client.action(action ?? r.command.action, {...(fields ?? r.fields), if (confirm) 'confirm': '1'}, pin: _pin);
      if (a.error == 'PIN_REQUIRED' || a.error == 'PIN_WRONG') {
        final left = a.body['attempts_left'];
        final stop = await _pinRetry(a.error, a.message, askPin, round, attemptsLeft: left is int ? left : null);
        if (stop == null) continue;
      }
      return a;
    }
  }

  KitOutcome _outcome(KitRequest r, KitAnswer a) {
    if (a.status == 202 && a.body['pending'] is Map) {
      final p = a.body['pending'] as Map;
      final id = p['id'] is int ? p['id'] as int : null;
      final what = p['what'] is String ? p['what'] as String : r.label;
      final secs = p['expires_ms'] is int ? (p['expires_ms'] as int) ~/ 1000 : 60;
      if (id != null) _pending[id] = what;
      return KitOutcome.of(KitOutcomeKind.pending,
          Msg('kit.pending', 'Sent: Inclusia\'s touchscreen now asks to confirm "$what" (within $secs s).', {'what': what, 's': secs}),
          pendingId: id);
    }
    if (a.ok) {
      final impact = [for (final x in a.body['impact'] is List ? a.body['impact'] as List : const []) if (x is String) x];
      return KitOutcome.of(KitOutcomeKind.done, _doneText(r, impact), impact: impact, body: a.body);
    }
    return refusedOutcome(a);
  }

  /// A refusal in the hub's words, with what op-app adds (app.js `explain`): the wait of a lockout,
  /// the line of a refused profile.
  static KitOutcome refusedOutcome(KitAnswer a) {
    final m = a.message;
    if (a.error == 'LOCKED_OUT') {
      final s = ((a.body['retry_after_ms'] is int ? a.body['retry_after_ms'] as int : 0) / 1000).ceil();
      return KitOutcome.of(KitOutcomeKind.refused, Msg('kit.locked_out', '$m ($s s)', {'message': m, 's': s}), code: a.error, body: a.body);
    }
    if (a.error == 'INVALID' && a.body['line'] is int && (a.body['line'] as int) > 0) {
      final line = a.body['line'] as int;
      return KitOutcome.of(KitOutcomeKind.refused, Msg('kit.invalid_line', 'Line $line: $m', {'message': m, 'line': line}),
          code: a.error, body: a.body);
    }
    return KitOutcome(KitOutcomeKind.refused, m, code: a.error, body: a.body);
  }

  static Msg _doneText(KitRequest r, List<String> impact) => switch (r.command) {
        KitCommand.start => const Msg('kit.done_start', 'The broadcasts are on air.'),
        KitCommand.stop => const Msg('kit.done_stop', 'The broadcasts are stopped.'),
        KitCommand.showModeOn => const Msg('kit.done_show_on', 'Show mode is on: Inclusia\'s settings are locked.'),
        KitCommand.showModeOff => const Msg('kit.done_show_off', 'Show mode is off.'),
        KitCommand.presentation => Msg(
            'kit.done_t',
            'Inclusia now runs $profileName with T ${r.presentationMs == 0 ? 'off' : '${r.presentationMs} ms'}'
                '${impact.isEmpty ? ' (nothing heard changed)' : ' (${impact.join(', ')})'}; the next film gets the new lead.',
            {'profile': profileName, 't': r.presentationMs, 'impact': impact}),
        KitCommand.routingTestOn => const Msg('kit.done_rtest_on', 'The routing test runs: every broadcast plays its beeps.'),
        KitCommand.routingTestOff => const Msg('kit.done_rtest_off', 'The routing test is over: the broadcasts play their routes again.'),
        KitCommand.monitor => const Msg('kit.done_monitor', "Inclusia's speaker plays the new choice."),
        KitCommand.monitorVolume => Msg('kit.done_volume', 'Speaker volume ${r.args['volume']}.', {'volume': r.args['volume']}),
        KitCommand.route => Msg('kit.done_route', '${r.target} plays ${r.routeArg?.hubText ?? '?'}.',
            {'target': r.target, 'ch': r.args['ch'], 'ch2': r.args['ch2']}),
        KitCommand.routeReset => const Msg('kit.done_route_reset', "Every broadcast plays its profile's route again."),
        KitCommand.suggestionApply => Msg('kit.done_suggestion', '${r.target} plays the suggested source.', {'target': r.target}),
        KitCommand.suggestionDismiss =>
          Msg('kit.done_dismiss', 'Dismissed: ${r.target} shows the finding again when it changes.', {'target': r.target}),
        KitCommand.reloadProfile => Msg('kit.done_reload',
            'The profile was read again${impact.isEmpty ? ' (nothing heard changed)' : ' (${impact.join(', ')})'}.', {'impact': impact}),
        KitCommand.profileApply => Msg('kit.done_apply',
            '${r.args['name']} is live${impact.isEmpty ? ' (nothing heard changed)' : ' (${impact.join(', ')})'}.',
            {'name': r.args['name'], 'impact': impact}),
        KitCommand.profileSave => Msg('kit.done_save', 'Saved profiles/${r.args['name']} on the microSD card.', {'name': r.args['name']}),
        KitCommand.profileDelete => Msg('kit.done_delete', 'Deleted ${r.args['name']} from the microSD card.', {'name': r.args['name']}),
      };

  KitOutcome _result(KitRequest r, KitOutcome o) {
    log('kit_result', {
      ...r.toLog(),
      'result': o.kind.name,
      if (o.code != null) 'code': o.code,
      'message': o.message,
      if (o.pendingId != null) 'pending_id': o.pendingId,
      if (o.impact.isNotEmpty) 'impact': o.impact,
    });
    return o;
  }

  Future<void> dispose() => _notices.close();
}

/// 0.46.3 (P12t, our bench finding of 2026-10-25): T when a profile the player writes has none: the hub that
/// boots a profile without `[show] presentation_ms` runs "presentation time off" (no stream announces T, no Auracast
/// delay, the 20 ms sync rule off). The profile examples carry 500 (profile/presentation).
/// 0.54.2 (2026-11-12: "set todays values as default for now on"): 800, the T of that night's bench
/// for every output (500 before).
const defaultPresentationMs = 800;

/// The T a profile the player writes carries: the show's (`sync.presentation_ms`, 100..2000), else
/// [defaultPresentationMs].
int presentationToWrite(int showT) => showT >= 100 && showT <= 2000 ? showT : defaultPresentationMs;

/// 0.46.3 (P12t): [profile] (an INI text) as the player writes it to the kit: with `[show] presentation_ms` =
/// [presentationToWrite] of [showT] when it has none (0 or no key; [setPresentationMs], `extra_delay_ms` 0 then); a T it
/// has stays (the T in the Inclusia panel changes it). [added] = the T written, null when the profile had one (or does
/// not parse: the hub's parser says why).
({String text, int? added}) ensurePresentationMs(String profile, int showT) {
  final p = parseProfile(profile);
  if (!p.ok || p.profile.presentationMs != 0) return (text: profile, added: null);
  final t = presentationToWrite(showT);
  return (text: setPresentationMs(profile, t), added: t);
}

/// [profile] (an INI text, docs/show-profile.md) with `[show] presentation_ms` set to [ms]; with
/// a T, `extra_delay_ms` in `[show]` becomes 0 (the hub refuses both, show-profile.md). Every other
/// line stays as it is; without a `[show]` section one is added at the end.
String setPresentationMs(String profile, int ms) {
  final nl = profile.contains('\r\n') ? '\r\n' : '\n';
  final lines = profile.split(RegExp(r'\r?\n'));
  final header = RegExp(r'^\s*\[([^\]]*)\]\s*$');
  int? showAt, sectionEnd;
  var inShow = false;
  int? tLine;
  for (var i = 0; i < lines.length; i++) {
    final h = header.firstMatch(lines[i]);
    if (h != null) {
      if (inShow) sectionEnd ??= i;
      inShow = h[1]!.trim().toLowerCase() == 'show';
      if (inShow && showAt == null) showAt = i;
      continue;
    }
    if (!inShow) continue;
    final key = RegExp(r'^\s*([A-Za-z0-9_]+)\s*=').firstMatch(lines[i])?[1];
    if (key == 'presentation_ms') {
      tLine = i;
      lines[i] = 'presentation_ms = $ms';
    } else if (key == 'extra_delay_ms' && ms > 0) {
      lines[i] = 'extra_delay_ms = 0';
    }
  }
  if (inShow) sectionEnd ??= lines.length;
  if (tLine == null) {
    if (showAt == null) {
      while (lines.isNotEmpty && lines.last.trim().isEmpty) {
        lines.removeLast();
      }
      lines.addAll(['', '[show]', 'presentation_ms = $ms', '']);
    } else {
      // after the section's last line that is not empty
      var at = sectionEnd!;
      while (at > showAt + 1 && lines[at - 1].trim().isEmpty) {
        at--;
      }
      lines.insert(at, 'presentation_ms = $ms');
    }
  }
  return lines.join(nl);
}
