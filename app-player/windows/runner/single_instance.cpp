// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
#include "single_instance.h"

#include <algorithm>

namespace {

// The same user name as player_core's places.dart (the engine pipe's name).
std::wstring CleanUser() {
  wchar_t buf[256] = {0};
  DWORD n = ::GetEnvironmentVariableW(L"USERNAME", buf, 256);
  std::wstring u = (n > 0 && n < 256) ? std::wstring(buf, n) : L"user";
  for (auto& c : u) {
    const bool ok = (c >= L'A' && c <= L'Z') || (c >= L'a' && c <= L'z') || (c >= L'0' && c <= L'9') ||
                    c == L'_' || c == L'-';
    if (!ok) c = L'_';
  }
  return u.empty() ? L"user" : u;
}

bool Has(const std::vector<std::string>& args, const char* option) {
  return std::find(args.begin(), args.end(), std::string(option)) != args.end();
}

}  // namespace

SingleInstance::SingleInstance() : user_(CleanUser()) {}

SingleInstance::~SingleInstance() {
  if (shared_ != nullptr) {
    // A later start must not find this window once the app has gone.
    if (shared_->pid == ::GetCurrentProcessId()) shared_->window = 0;
    ::UnmapViewOfFile(shared_);
  }
  if (mapping_ != nullptr) ::CloseHandle(mapping_);
  if (mutex_ != nullptr) ::CloseHandle(mutex_);
}

UINT SingleInstance::ActivateMessage() {
  static const UINT message = ::RegisterWindowMessageW(L"EcoFramesShowPlayer.Instance");
  return message;
}

SingleInstance::Outcome SingleInstance::Claim(const std::vector<std::string>& args) {
  if (Has(args, "--smoke") || Has(args, "--report") || Has(args, "--fill-checksums")) {
    return Outcome::kRunHere;
  }
  const bool quit = Has(args, "--quit");
  const std::wstring base = L"Local\\EcoFramesShowPlayer-" + user_;
  mutex_ = ::CreateMutexW(nullptr, FALSE, base.c_str());
  const bool other = mutex_ != nullptr && ::GetLastError() == ERROR_ALREADY_EXISTS;
  mapping_ = ::CreateFileMappingW(INVALID_HANDLE_VALUE, nullptr, PAGE_READWRITE, 0, sizeof(Shared),
                                  (base + L"-window").c_str());
  if (mapping_ != nullptr) {
    shared_ = static_cast<Shared*>(::MapViewOfFile(mapping_, FILE_MAP_ALL_ACCESS, 0, 0, sizeof(Shared)));
  }
  if (!other) {
    if (quit) return Outcome::kQuitNothing;
    return Outcome::kRunHere;
  }

  // Another Show Player of this user runs: find its window (it may still be starting).
  HWND window = nullptr;
  DWORD pid = 0;
  for (int i = 0; i < 200 && shared_ != nullptr; i++) {
    window = reinterpret_cast<HWND>(static_cast<ULONG_PTR>(shared_->window));
    pid = shared_->pid;
    if (window != nullptr && ::IsWindow(window)) break;
    window = nullptr;
    ::Sleep(100);
  }
  if (window == nullptr) {
    if (quit) return Outcome::kQuitStillOn;
    ::MessageBoxW(nullptr,
                  L"The EcoFrames Show Player is already starting or running, but its window does not "
                  L"answer yet. Wait for it, or end it in Task Manager; this second start does nothing.",
                  L"EcoFrames Show Player", MB_OK | MB_ICONINFORMATION);
    return Outcome::kNotAnswering;
  }

  // This process was started by the user, so it may hand the foreground on.
  ::AllowSetForegroundWindow(pid);
  ::PostMessageW(window, ActivateMessage(), 1, 0);
  if (::IsIconic(window)) ::ShowWindow(window, SW_RESTORE);
  ::SetForegroundWindow(window);
  if (!quit) return Outcome::kHandedOver;

  // --quit: the same as the window's close button (the app asks while a film plays).
  ::PostMessageW(window, WM_CLOSE, 0, 0);
  HANDLE process = ::OpenProcess(SYNCHRONIZE, FALSE, pid);
  if (process == nullptr) return Outcome::kQuitDone;
  const DWORD waited = ::WaitForSingleObject(process, 15000);
  ::CloseHandle(process);
  return waited == WAIT_OBJECT_0 ? Outcome::kQuitDone : Outcome::kQuitStillOn;
}

void SingleInstance::Publish(HWND window) {
  if (shared_ == nullptr) return;
  shared_->pid = ::GetCurrentProcessId();
  shared_->window = static_cast<unsigned long long>(reinterpret_cast<ULONG_PTR>(window));
}
