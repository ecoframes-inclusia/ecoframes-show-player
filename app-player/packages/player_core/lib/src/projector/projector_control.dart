// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The projector over the network (PJLink class 1, P6; the design notes of the player "Projector"): its state
/// asked for every few seconds (faster while it warms up or cools down), the operator's commands
/// with their answers, the safety rule for commands while a film is loaded, and the pre-roll rule
/// of a timed start (the projector on and not muted, or a banner).
library;

import 'dart:async';

import '../msg.dart';
import '../show/show.dart';
import 'pjlink.dart';

/// One command the operator sent (or that was held back) and what the projector answered.
class ProjectorExchange {
  const ProjectorExchange({
    required this.at,
    required this.command,
    this.answer,
    this.problem,
    this.ms = 0,
    this.sent = true,
  });

  final DateTime at;

  /// As sent (`%1POWR 1`), never with the password's digest.
  final String command;

  /// What came back after `=` (`OK`, `ERR3`); null when nothing came back.
  final String? answer;

  /// What went wrong in words (ERR3, a timeout, the film's confirmation); null = done.
  final Msg? problem;
  final int ms;

  /// False: held back (a film is loaded and the operator has not confirmed).
  final bool sent;

  bool get ok => problem == null;

  /// For the show log: language-neutral, never the password.
  Map<String, Object?> toLog() => {
        'command': command,
        'answer': ?answer,
        if (problem != null) 'code': problem!.code,
        'ms': ms,
        if (!sent) 'sent': false,
      };
}

/// What the Projector panel shows.
class ProjectorView {
  const ProjectorView({
    this.configured = false,
    this.host,
    this.port = PjlinkConfig.defaultPort,
    this.online = false,
    this.connecting = false,
    this.power,
    this.avMute,
    this.input,
    this.inputs = const [],
    this.lamps,
    this.errors,
    this.name,
    this.maker,
    this.model,
    this.projectorClass,
    this.inputNames = const {},
    this.lastProblem,
    this.busy = false,
    this.exchanges = const [],
    this.lastPoll,
    this.offlineSince,
    this.powerOnAtArm = false,
  });

  /// No `projector.pjlink` in the show file.
  static const notConfigured = ProjectorView();

  final bool configured;
  final String? host;
  final int port;

  /// The last poll was answered.
  final bool online;

  /// Not asked yet (just started).
  final bool connecting;

  /// Null = not known (never answered, or ERR).
  final ProjectorPower? power;
  final AvMute? avMute;

  /// Null = not known (many projectors answer ERR3 in standby).
  final PjlinkInput? input;
  final List<PjlinkInput> inputs;

  /// Null = not known; empty = the projector has no lamp hours to report (ERR1: a laser).
  final List<PjlinkLamp>? lamps;
  final PjlinkErrors? errors;
  final String? name;
  final String? maker;
  final String? model;
  final String? projectorClass;

  /// 0.49.0 (P15): class 2 projectors' own input names (`INNM`): code -> name (`32` -> `HDMI1`).
  final Map<String, String> inputNames;

  /// The last thing that went wrong (a poll or a command); null after a good poll.
  final Msg? lastProblem;

  /// A command is on its way.
  final bool busy;

  /// The operator's last commands with their answers, newest last.
  final List<ProjectorExchange> exchanges;
  final DateTime? lastPoll;
  final DateTime? offlineSince;

  /// The show file lets the player turn it on at a timed start's arming.
  final bool powerOnAtArm;

  bool get warmingOrCooling => power == ProjectorPower.warming || power == ProjectorPower.cooling;

  ProjectorView copyWith({
    bool? online,
    bool? connecting,
    ProjectorPower? power,
    bool clearPower = false,
    AvMute? avMute,
    bool clearAvMute = false,
    PjlinkInput? input,
    bool clearInput = false,
    List<PjlinkInput>? inputs,
    List<PjlinkLamp>? lamps,
    bool clearLamps = false,
    PjlinkErrors? errors,
    String? name,
    String? maker,
    String? model,
    String? projectorClass,
    Map<String, String>? inputNames,
    Msg? lastProblem,
    bool clearProblem = false,
    bool? busy,
    List<ProjectorExchange>? exchanges,
    DateTime? lastPoll,
    DateTime? offlineSince,
    bool clearOffline = false,
  }) =>
      ProjectorView(
        configured: configured,
        host: host,
        port: port,
        online: online ?? this.online,
        connecting: connecting ?? this.connecting,
        power: clearPower ? null : power ?? this.power,
        avMute: clearAvMute ? null : avMute ?? this.avMute,
        input: clearInput ? null : input ?? this.input,
        inputs: inputs ?? this.inputs,
        lamps: clearLamps ? null : lamps ?? this.lamps,
        errors: errors ?? this.errors,
        name: name ?? this.name,
        maker: maker ?? this.maker,
        model: model ?? this.model,
        projectorClass: projectorClass ?? this.projectorClass,
        inputNames: inputNames ?? this.inputNames,
        lastProblem: clearProblem ? null : lastProblem ?? this.lastProblem,
        busy: busy ?? this.busy,
        exchanges: exchanges ?? this.exchanges,
        lastPoll: lastPoll ?? this.lastPoll,
        offlineSince: clearOffline ? null : offlineSince ?? this.offlineSince,
        powerOnAtArm: powerOnAtArm,
      );
}

/// Asks the projector for its state and sends the operator's commands, one connection at a time
/// (many projectors take only one).
class ProjectorControl {
  ProjectorControl(
    this.client, {
    this.pollInterval = const Duration(seconds: 10),
    this.fastInterval = const Duration(seconds: 2),
    bool Function()? filmLoaded,
    this.log,
    DateTime Function()? clock,
    this.maxExchanges = 20,
    bool powerOnAtArm = false,
  })  : _filmLoaded = filmLoaded, // ignore: prefer_initializing_formals
        _clock = clock ?? DateTime.now,
        _view = ProjectorView(configured: true, host: client.host, port: client.port, connecting: true, powerOnAtArm: powerOnAtArm);

  /// For the show file's `projector.pjlink`.
  factory ProjectorControl.forConfig(
    PjlinkConfig c, {
    bool Function()? filmLoaded,
    void Function(String type, Map<String, Object?> data)? log,
    DateTime Function()? clock,
  }) =>
      ProjectorControl(
        PjlinkClient(c.host, port: c.port, password: c.password, timeout: c.timeout),
        pollInterval: c.pollInterval,
        filmLoaded: filmLoaded,
        log: log,
        clock: clock,
        powerOnAtArm: c.powerOnAtArm,
      );

  final PjlinkClient client;
  final Duration pollInterval;

  /// While the projector warms up or cools down, and right after a power command.
  final Duration fastInterval;
  final bool Function()? _filmLoaded;

  /// Into the show log (type `projector`): commands and their answers, the projector going
  /// offline and back, its power and AV mute changing. Never the password.
  final void Function(String type, Map<String, Object?> data)? log;
  final DateTime Function() _clock;
  final int maxExchanges;

  final _views = StreamController<ProjectorView>.broadcast(sync: true);
  ProjectorView _view;
  Timer? _timer;
  var _stopped = false;
  var _started = false;
  var _needInfo = true;
  var _fastUntil = DateTime.fromMillisecondsSinceEpoch(0);
  Future<void> _queue = Future.value();
  Future<void>? _polling;

  Stream<ProjectorView> get views => _views.stream;
  ProjectorView get view => _view;

  void _emit(ProjectorView v) {
    _view = v;
    if (!_views.isClosed) _views.add(v);
  }

  /// Asks at once, then every [pollInterval].
  void start() {
    if (_started) return;
    _started = true;
    _emit(_view);
    unawaited(poll());
  }

  Future<void> stop() async {
    _stopped = true;
    _timer?.cancel();
    await _polling;
    await _views.close();
  }

  /// One connection at a time.
  Future<T> _serial<T>(Future<T> Function() f) {
    final r = _queue.then((_) => f());
    _queue = r.then((_) {}, onError: (_) {});
    return r;
  }

  /// Asks for the state now (a poll already on its way counts).
  Future<void> poll() {
    if (_stopped) return Future.value();
    return _polling ??= _serial(_pollOnce).whenComplete(() {
      _polling = null;
      _schedule();
    });
  }

  void _schedule() {
    _timer?.cancel();
    if (_stopped) return;
    final fast = _view.warmingOrCooling || _clock().isBefore(_fastUntil);
    _timer = Timer(fast ? fastInterval : pollInterval, () => unawaited(poll()));
  }

  Future<void> _pollOnce() async {
    if (_stopped) return;
    final info = _needInfo;
    final queries = [
      PjlinkCommand.power,
      PjlinkCommand.avMute,
      PjlinkCommand.input,
      PjlinkCommand.errors,
      PjlinkCommand.lamp,
      if (info) ...[
        PjlinkCommand.projectorName,
        PjlinkCommand.maker,
        PjlinkCommand.model,
        PjlinkCommand.inputs,
        PjlinkCommand.projectorClass,
      ],
    ];
    final now = _clock();
    final List<PjlinkReply> replies;
    try {
      replies = await client.run(queries);
    } on PjlinkException catch (e) {
      if (_stopped) return;
      final was = _view.online || _view.connecting;
      _needInfo = true;
      _emit(_view.copyWith(online: false, connecting: false, lastProblem: e.msg, lastPoll: now, offlineSince: _view.offlineSince ?? now));
      if (was) log?.call('projector', {'online': false, 'code': e.msg.code, 'host': client.host});
      return;
    }
    if (_stopped) return;
    var v = _view.copyWith(online: true, connecting: false, lastPoll: now, clearOffline: true, clearProblem: true);
    Msg? problem;
    for (final r in replies) {
      final value = r.value;
      if (r.error == 4) problem ??= r.problem;
      // The answer in its type; null for an ERR, and an answer not understood is a problem too.
      T? read<T>(T? Function(String) parse) {
        if (value == null) return null;
        final x = parse(value);
        if (x == null) {
          problem ??= Msg('projector.bad_answer', "The projector's answer to ${r.command.text} is not understood: \"$value\"",
              {'host': client.host, 'command': r.command.text, 'answer': value});
        }
        return x;
      }

      switch (r.command.name) {
        case 'POWR':
          final p = read(ProjectorPower.fromCode);
          v = p == null ? v.copyWith(clearPower: true) : v.copyWith(power: p);
        case 'AVMT':
          final m = read(AvMute.parse);
          v = m == null ? v.copyWith(clearAvMute: true) : v.copyWith(avMute: m);
        case 'INPT':
          final i = read(PjlinkInput.parse);
          v = i == null ? v.copyWith(clearInput: true) : v.copyWith(input: i);
        case 'ERST':
          final e = read(PjlinkErrors.parse);
          if (e != null) v = v.copyWith(errors: e);
        case 'LAMP':
          // ERR1: no lamp hours to report (a laser).
          final l = r.error == 1 ? const <PjlinkLamp>[] : read(PjlinkLamp.parseList);
          v = l == null ? v.copyWith(clearLamps: true) : v.copyWith(lamps: l);
        case 'NAME':
          if (value != null) v = v.copyWith(name: value.trim());
        case 'INF1':
          if (value != null) v = v.copyWith(maker: value.trim());
        case 'INF2':
          if (value != null) v = v.copyWith(model: value.trim());
        case 'INST':
          if (value != null) v = v.copyWith(inputs: PjlinkInput.parseList(value));
        case 'CLSS':
          if (value != null) v = v.copyWith(projectorClass: value.trim());
      }
    }
    if (info) _needInfo = false;
    // 0.49.0 (P15): a class 2 projector names its inputs itself (INNM): asked once, with the other information.
    if (info && v.projectorClass == '2' && v.inputs.isNotEmpty) {
      try {
        final names = await client.run([for (final i in v.inputs) PjlinkCommand.inputName(i.code)]);
        v = v.copyWith(inputNames: {
          for (final r in names)
            if (r.ok && (r.value ?? '').trim().isNotEmpty) r.command.param.substring(1): r.value!.trim(),
        });
      } on PjlinkException {
        // the names stay the class 1 words
      }
    }
    if (problem != null) v = v.copyWith(lastProblem: problem);
    final before = _view;
    _emit(v);
    if (!before.online && !before.connecting) log?.call('projector', {'online': true, 'host': client.host});
    if (before.power != v.power && v.power != null) log?.call('projector', {'power': v.power!.name});
    if (before.avMute != v.avMute && v.avMute != null && before.avMute != null) {
      log?.call('projector', {'av_mute_video': v.avMute!.video, 'av_mute_audio': v.avMute!.audio});
    }
  }

  // ---- the operator's commands ------------------------------------------------------------------

  Future<ProjectorExchange> powerOn({bool confirmed = false}) => command(PjlinkCommand.powerSet(true), confirmed: confirmed);
  Future<ProjectorExchange> powerOff({bool confirmed = false}) =>
      command(PjlinkCommand.powerSet(false), confirmed: confirmed);

  /// AV mute on (`AVMT 31`: picture and sound) or off (`AVMT 30`).
  Future<ProjectorExchange> avMute(bool on, {bool confirmed = false}) =>
      command(PjlinkCommand.avMuteSet(on), confirmed: confirmed);

  /// [code]: two digits as `INST ?` lists them (`31`).
  Future<ProjectorExchange> setInput(String code, {bool confirmed = false}) {
    if (!PjlinkInput.valid(code)) throw ArgumentError.value(code, 'code', 'not a PJLink input');
    return command(PjlinkCommand.inputSet(code), confirmed: confirmed);
  }

  /// Sends [c]. While a film is loaded a command that changes the projector is held back (answered
  /// `projector.film_confirm`, nothing sent) unless the operator [confirmed] it. A query always goes.
  Future<ProjectorExchange> command(PjlinkCommand c, {bool confirmed = false}) async {
    if (!c.isQuery && !confirmed && (_filmLoaded?.call() ?? false)) {
      final held = ProjectorExchange(
        at: _clock(),
        command: c.text,
        problem: Msg('projector.film_confirm', 'A film is loaded: ${c.text} is sent only after the operator confirms it',
            {'command': c.text}),
        sent: false,
      );
      log?.call('projector', held.toLog());
      return held;
    }
    _emit(_view.copyWith(busy: true));
    final ex = await _serial(() async {
      final at = _clock();
      final sw = Stopwatch()..start();
      try {
        final r = await client.send(c);
        return ProjectorExchange(at: at, command: c.text, answer: r.answer, problem: r.problem, ms: r.ms);
      } on PjlinkException catch (e) {
        return ProjectorExchange(at: at, command: c.text, problem: e.msg, ms: sw.elapsedMilliseconds);
      }
    });
    final list = [..._view.exchanges, ex];
    if (list.length > maxExchanges) list.removeRange(0, list.length - maxExchanges);
    _emit(_view.copyWith(busy: false, exchanges: list, lastProblem: ex.problem));
    log?.call('projector', ex.toLog());
    if (c.name == 'POWR' && ex.ok) _fastUntil = _clock().add(fastInterval * 5);
    if (!_stopped && _started) unawaited(poll());
    return ex;
  }
}

/// What the pre-roll rule asks the app to do: banners to show, and whether to turn the projector on.
class PrerollAdvice {
  const PrerollAdvice({this.banners = const [], this.powerOn = false, this.input});

  static const none = PrerollAdvice();

  final List<Msg> banners;

  /// Send `POWR 1` now (the show file allows it, the projector is off, not yet for this start).
  final bool powerOn;

  /// 0.45.0 (P12n): send `INPT <input>` now (the venue's `projector.input`: the projector is on and shows another
  /// input; once per armed start or cued film); null = nothing to send.
  final String? input;
}

/// The pre-roll of a timed start (from its arming to GO): the projector must be on and not muted.
/// The player only shows banners, except that it turns a projector that reports OFF on when the show
/// file says `power_on_at_arm` (once per armed start; never while it cools down; never AV mute).
class ProjectorPreroll {
  String? _poweredFor;
  String? _inputFor;

  /// [armedStart]: the id of the armed timed start (null = none armed: nothing to say); [title]
  /// names it in the banners. 0.45.0 (P12n): [wantInput], the venue's input (two digits); it is sent at a timed
  /// start's arming, or for a film the operator cued ([cued]: its id, null = none), once each, when the projector
  /// is on and shows another input; never when the projector does not list it (`INST ?`): a banner then.
  PrerollAdvice check(ProjectorView v, {required String? armedStart, String? title, String? wantInput, String? cued}) {
    final inputBanners = <Msg>[];
    String? input;
    final inputFor = armedStart ?? cued;
    if (inputFor == null) {
      _inputFor = null;
    } else if (wantInput != null && v.configured && v.online && v.power == ProjectorPower.on && v.input?.code != wantInput) {
      final want = PjlinkInput(wantInput);
      if (v.inputs.isNotEmpty && !v.inputs.contains(want)) {
        inputBanners.add(Msg('projector.input_missing',
            "The venue's projector input ${want.label} ($wantInput) is not one of this projector's (${v.inputs.map((i) => i.code).join(', ')}): "
                'choose it by hand, and correct the venue',
            {'input': wantInput, 'label': want.label, 'inputs': [for (final i in v.inputs) i.code]}));
      } else if (_inputFor != inputFor) {
        _inputFor = inputFor;
        input = wantInput;
        inputBanners.add(Msg('projector.input_switch',
            "The projector showed ${v.input?.label ?? 'another input'}: the player switches it to ${want.label} (the venue's input)",
            {'from': v.input?.code, 'input': wantInput, 'label': want.label}));
      }
    }
    if (armedStart == null) {
      _poweredFor = null;
      return PrerollAdvice(banners: inputBanners, input: input);
    }
    if (_poweredFor != null && _poweredFor != armedStart) _poweredFor = null;
    if (!v.configured) return PrerollAdvice.none;
    final t = {'title': ?title, 'host': v.host};
    if (!v.online) {
      if (v.connecting) return PrerollAdvice.none;
      return PrerollAdvice(banners: [
        Msg('projector.preroll_offline',
            'A timed start is armed and the projector at ${v.host} does not answer: check it by hand', {...t}),
      ]);
    }
    final banners = <Msg>[];
    var powerOn = false;
    switch (v.power) {
      case ProjectorPower.off:
        if (v.powerOnAtArm && _poweredFor == null) {
          _poweredFor = armedStart;
          powerOn = true;
          banners.add(Msg('projector.preroll_powering',
              'The projector was off: the player turns it on (power_on_at_arm in the show file); it needs its warm-up',
              {...t}));
        } else {
          banners.add(Msg('projector.preroll_off',
              'A timed start is armed and the projector is OFF: turn it on now (Projector panel); it needs its warm-up',
              {...t}));
        }
      case ProjectorPower.cooling:
        banners.add(Msg('projector.preroll_cooling',
            'A timed start is armed and the projector is cooling down: it can be turned on only when it has cooled down',
            {...t}));
      case ProjectorPower.warming:
        banners.add(Msg('projector.preroll_warming', 'The projector is warming up: the picture comes in a moment', {...t}));
      case ProjectorPower.on:
        final m = v.avMute;
        if (m != null && m.any) {
          banners.add(Msg(
              'projector.preroll_muted',
              m.video
                  ? 'A timed start is armed and the projector\'s AV mute is on: the audience would see nothing. '
                      'Lift it (Projector panel)'
                  : 'A timed start is armed and the projector\'s sound is muted (AV mute). Lift it (Projector panel)',
              {...t, 'video': m.video, 'audio': m.audio}));
        }
      case null:
        break;
    }
    final errs = v.errors?.errors ?? const [];
    if (errs.isNotEmpty) {
      banners.add(Msg('projector.preroll_error',
          'The projector reports an error: ${errs.map((p) => p.name).join(', ')}', {...t, 'parts': [for (final p in errs) p.name]}));
    }
    return PrerollAdvice(banners: [...banners, ...inputBanners], powerOn: powerOn, input: input);
  }
}
