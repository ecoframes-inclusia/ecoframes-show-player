# SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
# SPDX-License-Identifier: MIT

"""Chatterbox Multilingual text-to-speech for spoken_subs.py (media part, ADR-0026 point 3), optional and offline.

Runs in a Python of its own, never in the shared tool venvs: Chatterbox needs PyTorch (about
3 GB with its models). Install once, on a drive with room (here E:), in a normal PowerShell window (not admin):

    py -3.11 -m venv C:\\venvs\\chatterbox
    $env:PIP_CONFIG_FILE = 'nul'                       # this PC's pip.ini points at a removed certificate
    C:\\venvs\\chatterbox\\Scripts\\python.exe -m pip install chatterbox-tts
    [Environment]::SetEnvironmentVariable('AURACAST_CHATTERBOX_PYTHON', 'C:\\venvs\\chatterbox\\Scripts\\python.exe', 'User')

(an NVIDIA GPU with CUDA makes it about 10x quicker; on the CPU a feature film's subtitles take hours). The first
run downloads the model (about 2 GB) into the user's Hugging Face cache. Then:

    python spoken_subs.py render FILM --subs FILM.ell.srt --voice chatterbox                 # its default voice
    python spoken_subs.py render FILM --subs FILM.ell.srt --voice chatterbox/D:\\voices\\narrator.wav
                                                         # a 10 s reference recording: Chatterbox speaks like it
                                                         # (only with the speaker's written consent)

Called by spoken_subs.py as: <that python> tts_chatterbox.py JOB.json, where the job is
{"language": "el", "reference": null | "ref.wav", "items": [{"id", "text", "rate", "out"}]}; prints "OK <id>" per
WAV written. The rate is not used (Chatterbox has none): spoken_subs.py speeds lines up by time stretch.
Chatterbox Multilingual: Resemble AI, MIT licence, 23 languages including Greek (el).
"""
import json
import sys
import wave


def main(job_path):
    try:
        import torch
        from chatterbox.mtl_tts import ChatterboxMultilingualTTS
    except ImportError as e:
        print('ERROR Chatterbox is not installed in this Python (%s): see the top of tts_chatterbox.py' % e)
        return 3
    with open(job_path, encoding='utf-8') as f:
        job = json.load(f)
    device = 'cuda' if torch.cuda.is_available() else 'cpu'
    model = ChatterboxMultilingualTTS.from_pretrained(device=device)
    for it in job['items']:
        kw = {'language_id': job['language']}
        if job.get('reference'):
            kw['audio_prompt_path'] = job['reference']
        wav = model.generate(it['text'], **kw)
        pcm = (wav.squeeze().clamp(-1, 1) * 32767).to(torch.int16).cpu().numpy().tobytes()
        w = wave.open(it['out'], 'wb')
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(int(model.sr))
        w.writeframes(pcm)
        w.close()
        print('OK %s' % it['id'], flush=True)
    return 0


if __name__ == '__main__':
    if len(sys.argv) != 2:
        print(__doc__)
        sys.exit(2)
    sys.exit(main(sys.argv[1]))
