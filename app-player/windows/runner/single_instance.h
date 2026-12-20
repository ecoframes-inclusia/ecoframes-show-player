/*
 * SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
 * SPDX-License-Identifier: MIT
 */
#ifndef RUNNER_SINGLE_INSTANCE_H_
#define RUNNER_SINGLE_INSTANCE_H_

#include <windows.h>

#include <string>
#include <vector>

// One Show Player per Windows user (P11k, our request of 2026-10-04, the design notes of the player
// "Version 0.22.0 (P11k)"): a second start hands over to the running app (its window comes to the
// front) instead of starting beside it on the same engine pipe (\\.\pipe\ecoframes-show-player-<user>).
// `--quit` asks the running app to quit as Ctrl+Q / Alt+F4 would (its question when a film plays).
// The tool runs (--smoke, --report, --fill-checksums) start no engine and stay outside this.
class SingleInstance {
 public:
  enum class Outcome {
    kRunHere,       // the first: start the app (then Publish the window)
    kHandedOver,    // another app runs: its window is in front now; exit 0
    kQuitDone,      // --quit: the running app ended; exit 0
    kQuitNothing,   // --quit: no Show Player runs; exit 1
    kQuitStillOn,   // --quit: it asked the operator (or is busy) and still runs after 15 s; exit 2
    kNotAnswering,  // another app holds the name but shows no window within 20 s; exit 4
  };

  SingleInstance();
  ~SingleInstance();

  Outcome Claim(const std::vector<std::string>& args);

  // The first app's main window, for the next start to find.
  void Publish(HWND window);

  // The message the running window gets from a second start: wparam 1 = come to the front.
  static UINT ActivateMessage();

 private:
  struct Shared {
    unsigned long long window;
    DWORD pid;
  };

  HANDLE mutex_ = nullptr;
  HANDLE mapping_ = nullptr;
  Shared* shared_ = nullptr;
  std::wstring user_;
};

#endif  // RUNNER_SINGLE_INSTANCE_H_
