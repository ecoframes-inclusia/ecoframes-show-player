// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "single_instance.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  // One Show Player per user (P11k): a second start hands over to the running one.
  SingleInstance single_instance;
  switch (single_instance.Claim(command_line_arguments)) {
    case SingleInstance::Outcome::kRunHere:
      break;
    case SingleInstance::Outcome::kHandedOver:
    case SingleInstance::Outcome::kQuitDone:
      ::CoUninitialize();
      return EXIT_SUCCESS;
    case SingleInstance::Outcome::kQuitNothing:
      ::CoUninitialize();
      return 1;
    case SingleInstance::Outcome::kQuitStillOn:
      ::CoUninitialize();
      return 2;
    case SingleInstance::Outcome::kNotAnswering:
      ::CoUninitialize();
      return 4;
  }

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1440, 900);
  if (!window.Create(L"EcoFrames Show Player", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);
  single_instance.Publish(window.GetHandle());

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
