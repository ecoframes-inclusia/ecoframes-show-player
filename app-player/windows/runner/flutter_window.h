/*
 * SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
 * SPDX-License-Identifier: MIT
 */
#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>

#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Show mode (P7, the design notes of the player "Show mode"): the channel "ecoframes/window" from
  // lib/src/features/showmode/show_mode.dart. Locked: no resize border, no maximise, and the
  // system menu's Size, Maximise and Restore do nothing. Full screen: borderless over the whole
  // main display (the laptop's own screen).
  void ApplyWindowMode(bool locked, bool full_screen);
  void EnterFullScreen(HWND hwnd);
  void LeaveFullScreen(HWND hwnd);
  void FitToMainDisplay(HWND hwnd);
  LONG_PTR WithLock(LONG_PTR style) const;
  flutter::EncodableMap WindowReport();
  // 0.45.2 (P12p): the method "front": this window to the front (a question must never open unseen).
  static bool BringToFront(HWND hwnd);

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> window_channel_;

  // The source viewer (P11b, the design notes of the player "Version 0.13.0 (P11b)"): the channel
  // "ecoframes/source" from lib/src/features/source/source_surface.dart. A child window of this
  // window, over the Flutter view where the Source panel's picture is, that the source viewer's
  // mpv draws into (--wid). Disabled: a click on it goes to this window and never gives mpv the
  // keyboard, so every key (BLACKOUT first) stays with the operator screen.
  void HandleSourceCall(const flutter::MethodCall<flutter::EncodableValue>& call,
                        std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> source_channel_;
  HWND source_view_ = nullptr;
  bool locked_ = false;
  bool full_screen_ = false;
  LONG_PTR saved_style_ = 0;
  LONG_PTR saved_ex_style_ = 0;
  WINDOWPLACEMENT saved_placement_ = {sizeof(WINDOWPLACEMENT)};
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
