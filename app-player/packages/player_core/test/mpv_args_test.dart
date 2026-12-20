// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
import 'package:player_core/player_core.dart';
import 'package:test/test.dart';

void main() {
  test('show.ps1\'s audio settings, bit for bit', () {
    final a = buildMpvArgs(const MpvLaunchConfig(ipcPath: r'\\.\pipe\p', audio: AudioConfig(channels: 8, device: 'wasapi/{x}')));
    expect(a.first, '--no-config');
    expect(a, containsAll([
      '--audio-exclusive=yes', '--audio-channels=7.1', '--audio-format=s16', '--audio-samplerate=48000',
      '--volume=100', '--volume-max=100', '--mute=no', '--replaygain=no', '--af=', '--speed=1',
      '--audio-pitch-correction=no', '--video-sync=audio', '--audio-fallback-to-null=no', '--aid=1',
      '--ao=wasapi', '--audio-device=wasapi/{x}', r'--input-ipc-server=\\.\pipe\p',
    ]));
    expect(a.where((x) => x.startsWith('--af')), ['--af=']);
    expect(a.any((x) => x.contains('display-resample')), isFalse, reason: 'it resamples the audio');
  });

  test("0.57.7: Inclusia's USB keeps streaming silence while paused and waits on a new output; nowhere else", () {
    final a = buildMpvArgs(const MpvLaunchConfig(ipcPath: 'p', audio: AudioConfig(channels: 16, device: 'wasapi/{x}')));
    expect(a, containsAll(['--audio-stream-silence=yes', '--audio-wait-open=1.0', '--gapless-audio=yes', '--keep-open=always']));
    bool hasIt(List<String> x) => x.any((s) => s.startsWith('--audio-stream-silence') || s.startsWith('--audio-wait-open'));
    expect(hasIt(buildMpvArgs(const MpvLaunchConfig(ipcPath: 'p', audio: AudioConfig(output: AudioOutput.none)))), isFalse,
        reason: 'no output (rehearsals, tests): no wait at a start');
    expect(hasIt(buildMpvArgs(const MpvLaunchConfig(ipcPath: 'p', audio: AudioConfig(output: AudioOutput.laptop, device: 'wasapi/{hp}')))),
        isFalse);
    expect(hasIt(buildMpvArgs(const MpvLaunchConfig(ipcPath: 'p', audio: AudioConfig(output: AudioOutput.hall, device: 'wasapi/{h}')))),
        isFalse);
  });

  test("0.42.1: a laptop output (rehearsals): shared, stereo, the first USB channel on both sides; none found: nowhere", () {
    final a = buildMpvArgs(const MpvLaunchConfig(
        ipcPath: 'p', audio: AudioConfig(output: AudioOutput.laptop, device: 'wasapi/{hp}', channels: 16), pcmTap: 'tap'));
    expect(a, containsAll(['--audio-exclusive=no', '--audio-channels=stereo', '--ao=wasapi', '--audio-device=wasapi/{hp}']));
    expect(a.where((x) => x.startsWith('--af')), ['--af=@laptop:lavfi=[pan=stereo|c0=c0|c1=c0]']);
    expect(a.where((x) => x.startsWith('--audio-format') || x.startsWith('--audio-samplerate') || x.contains('pcm-tap')), isEmpty,
        reason: "the card's format and the tap are the kit's");
    expect(a, isNot(contains('--audio-exclusive=yes')));
    // Never Windows' default output (it may be Inclusia's card): no device found, no sound.
    final none = buildMpvArgs(const MpvLaunchConfig(ipcPath: 'p', audio: AudioConfig(output: AudioOutput.laptop)));
    expect(none, contains('--ao=null'));
    expect(none.where((x) => x.startsWith('--audio-device') || x == '--ao=wasapi'), isEmpty);
  });

  test('P11r: the 16-channel 24-bit card: its sixteen named positions (mask 0xFFFF), 32-bit samples', () {
    const audio = AudioConfig(channels: 16, device: 'wasapi/{x}');
    expect(audio.layout, 'fl-fr-fc-lfe-bl-br-flc-frc-bc-sl-sr-tc-tfl-tfc-tfr-tbl');
    expect(audio.layout.split('-'), hasLength(16));
    expect(audio.format, 's32');
    final a = buildMpvArgs(const MpvLaunchConfig(ipcPath: 'p', audio: audio));
    expect(a, containsAll(['--audio-exclusive=yes', '--audio-channels=$layout16', '--audio-format=s32', '--audio-samplerate=48000', '--af=']));
    expect(a.where((x) => x.startsWith('--audio-format')), ['--audio-format=s32']);
    // The 4- and 8-channel cards keep 16 bits.
    expect(const AudioConfig(channels: 4).format, 's16');
    expect(const AudioConfig(channels: 8).format, 's16');
  });

  test('0.39.0: an SDR projector tone-maps HDR films (bt.2390, the peak measured); an HDR one gets them as they are; deinterlace auto', () {
    final sdr = buildMpvArgs(const MpvLaunchConfig(ipcPath: 'p'));
    expect(sdr, containsAll(['--deinterlace=auto', '--target-trc=bt.1886', '--target-prim=bt.709', '--tone-mapping=bt.2390', '--hdr-compute-peak=yes']));
    expect(sdr, isNot(contains('--target-colorspace-hint=yes')));
    final hdr = buildMpvArgs(const MpvLaunchConfig(ipcPath: 'p', projector: ProjectorConfig(extra: {'hdr': true})));
    expect(hdr, containsAll(['--deinterlace=auto', '--target-colorspace-hint=yes']));
    expect(hdr.where((x) => x.startsWith('--tone-mapping') || x.startsWith('--target-trc')), isEmpty);
    expect(const ProjectorConfig(extra: {'hdr': true}), isNot(const ProjectorConfig()), reason: 'a change restarts mpv');
  });

  test('a black, idle, key-less projector window', () {
    final a = buildMpvArgs(const MpvLaunchConfig(ipcPath: 'p', projector: ProjectorConfig(screen: 1)));
    expect(a, containsAll([
      '--idle=yes', '--force-window=yes', '--background=color', '--background-color=#000000',
      '--keep-open=always', '--image-display-duration=inf', '--osc=no', '--osd-level=0',
      '--input-default-bindings=no', '--input-vo-keyboard=no', '--input-cursor=no', '--stop-screensaver=always',
      '--fullscreen', '--screen=1', '--fs-screen=1', '--pause', '--gapless-audio=yes',
    ]));
  });

  test('rehearsal: null output, a window, test arguments last', () {
    final a = buildMpvArgs(const MpvLaunchConfig(
        ipcPath: 'p',
        audio: AudioConfig(output: AudioOutput.none),
        projector: ProjectorConfig(fullscreen: false),
        extraArgs: ['--vo=null']));
    expect(a, contains('--ao=null'));
    expect(a, isNot(contains('--fullscreen')));
    expect(a, isNot(contains('--ontop')));
    expect(a.last, '--vo=null');
    expect(a.where((x) => x.startsWith('--screen')), isEmpty);
  });
}
