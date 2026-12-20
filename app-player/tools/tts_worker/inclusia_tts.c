/*
 * SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
 * SPDX-License-Identifier: MIT
 */
/*
 * inclusia_tts: the Show Player's offline voice for spoken subtitles (0.56.0, the design notes of the player
 * "Version 0.56.0"): Supertonic 3 through sherpa-onnx's C API, one long-lived process per preparation.
 *
 *   inclusia_tts.exe --model <dir> [--threads N]
 *
 * It loads the model once, puts itself at below-normal priority and prints "ready <rate> <speakers>".
 * Then one request per stdin line (UTF-8, fields split by tabs, the text last):
 *
 *   <sid>\t<speed>\t<steps>\t<lang>\t<out.wav>\t<text>
 *
 * and one answer per line: "ok <samples> <rate> <ms>" (a 16-bit mono WAV written to <out.wav>, the time it took) or
 * "err <why>".
 * An empty line or the end of stdin ends it. The player kills it whenever a film plays.
 *
 * Build (w64devkit): app-player\tools\tts_worker\build.ps1.
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <windows.h>

#include "sherpa-onnx/c-api/c-api.h"

static char line[1 << 16];

static wchar_t *widen(const char *s) {
  int n = MultiByteToWideChar(CP_UTF8, 0, s, -1, NULL, 0);
  wchar_t *w = (wchar_t *)malloc(sizeof(wchar_t) * (n > 0 ? n : 1));
  if (n <= 0 || !MultiByteToWideChar(CP_UTF8, 0, s, -1, w, n)) w[0] = 0;
  return w;
}

static void put32(FILE *f, uint32_t v) {
  unsigned char b[4] = {v & 255, (v >> 8) & 255, (v >> 16) & 255, (v >> 24) & 255};
  fwrite(b, 1, 4, f);
}

static void put16(FILE *f, uint16_t v) {
  unsigned char b[2] = {v & 255, (v >> 8) & 255};
  fwrite(b, 1, 2, f);
}

/* A 16-bit mono WAV through a wide path (a user folder may have Greek letters). */
static int write_wav(const char *path, const float *x, int32_t n, int32_t rate) {
  wchar_t *w = widen(path);
  FILE *f = _wfopen(w, L"wb");
  free(w);
  if (!f) return 0;
  fwrite("RIFF", 1, 4, f);
  put32(f, 36 + (uint32_t)n * 2);
  fwrite("WAVEfmt ", 1, 8, f);
  put32(f, 16);
  put16(f, 1);
  put16(f, 1);
  put32(f, (uint32_t)rate);
  put32(f, (uint32_t)rate * 2);
  put16(f, 2);
  put16(f, 16);
  fwrite("data", 1, 4, f);
  put32(f, (uint32_t)n * 2);
  for (int32_t i = 0; i < n; i++) {
    float v = x[i] * 32767.0f;
    if (v > 32767.0f) v = 32767.0f;
    if (v < -32768.0f) v = -32768.0f;
    put16(f, (uint16_t)(int16_t)(v < 0 ? v - 0.5f : v + 0.5f));
  }
  int ok = ferror(f) == 0;
  return fclose(f) == 0 && ok;
}

static char *field(char **p) {
  char *s = *p;
  char *t = s ? strchr(s, '\t') : NULL;
  if (!t) return NULL;
  *t = 0;
  *p = t + 1;
  return s;
}

int main(int argc, char **argv) {
  const char *model = NULL;
  int threads = 2;
  for (int i = 1; i + 1 < argc; i += 2) {
    if (!strcmp(argv[i], "--model")) model = argv[i + 1];
    else if (!strcmp(argv[i], "--threads")) threads = atoi(argv[i + 1]);
  }
  if (!model) {
    printf("err usage: inclusia_tts --model <dir> [--threads N]\n");
    return 2;
  }
  SetPriorityClass(GetCurrentProcess(), BELOW_NORMAL_PRIORITY_CLASS);
  setvbuf(stdout, NULL, _IONBF, 0);

  char p[7][1024];
  const char *names[7] = {"duration_predictor.int8.onnx", "text_encoder.int8.onnx", "vector_estimator.int8.onnx",
                          "vocoder.int8.onnx", "tts.json", "unicode_indexer.bin", "voice.bin"};
  for (int i = 0; i < 7; i++) snprintf(p[i], sizeof p[i], "%s\\%s", model, names[i]);
  SherpaOnnxOfflineTtsConfig c;
  memset(&c, 0, sizeof c);
  c.model.supertonic.duration_predictor = p[0];
  c.model.supertonic.text_encoder = p[1];
  c.model.supertonic.vector_estimator = p[2];
  c.model.supertonic.vocoder = p[3];
  c.model.supertonic.tts_json = p[4];
  c.model.supertonic.unicode_indexer = p[5];
  c.model.supertonic.voice_style = p[6];
  c.model.num_threads = threads > 0 ? threads : 2;
  c.model.provider = "cpu";
  c.max_num_sentences = 10;
  const SherpaOnnxOfflineTts *tts = SherpaOnnxCreateOfflineTts(&c);
  if (!tts) {
    printf("err the model did not load (%s)\n", model);
    return 1;
  }
  printf("ready %d %d\n", SherpaOnnxOfflineTtsSampleRate(tts), SherpaOnnxOfflineTtsNumSpeakers(tts));

  while (fgets(line, sizeof line, stdin)) {
    size_t n = strlen(line);
    while (n && (line[n - 1] == '\n' || line[n - 1] == '\r')) line[--n] = 0;
    if (!n) break;
    char *rest = line;
    char *sid = field(&rest), *speed = field(&rest), *steps = field(&rest), *lang = field(&rest), *out = field(&rest);
    if (!out || !*rest) {
      printf("err bad request\n");
      continue;
    }
    char extra[64];
    snprintf(extra, sizeof extra, "{\"lang\":\"%.8s\"}", lang);
    SherpaOnnxGenerationConfig g;
    memset(&g, 0, sizeof g);
    g.sid = atoi(sid);
    g.speed = (float)atof(speed);
    if (g.speed <= 0) g.speed = 1.0f;
    g.num_steps = atoi(steps);
    g.silence_scale = 0.2f;
    g.extra = extra;
    ULONGLONG t0 = GetTickCount64();
    const SherpaOnnxGeneratedAudio *a = SherpaOnnxOfflineTtsGenerateWithConfig(tts, rest, &g, NULL, NULL);
    unsigned ms = (unsigned)(GetTickCount64() - t0);
    if (!a || a->n <= 0) {
      printf("err no audio\n");
    } else if (!write_wav(out, a->samples, a->n, a->sample_rate)) {
      printf("err cannot write %s\n", out);
    } else {
      printf("ok %d %d %u\n", a->n, a->sample_rate, ms);
    }
    if (a) SherpaOnnxDestroyOfflineTtsGeneratedAudio(a);
  }
  SherpaOnnxDestroyOfflineTts(tts);
  return 0;
}
