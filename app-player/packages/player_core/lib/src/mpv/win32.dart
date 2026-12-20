// SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
// SPDX-License-Identifier: MIT
/// The few kernel32 and ntdll calls the Show Player needs on Windows (dart:ffi, no win32 package).
///
/// Calls that return at once are `isLeaf` (cheaper). Calls that can wait (`WaitForSingleObject`,
/// the test server's blocking pipe calls) are never leaf calls: a waiting leaf call would hold up
/// the garbage collector of every isolate. Nothing here relies on `GetLastError` (see ntdll below).
library;

import 'dart:ffi';

const int genericRead = 0x80000000;
const int genericWrite = 0x40000000;
const int openExisting = 3;
const int fileFlagOverlapped = 0x40000000;
const int invalidHandleValue = -1;


const int processQueryLimitedInformation = 0x1000;
const int stillActive = 259;

/// OVERLAPPED (32 bytes on 64-bit Windows).
final class Overlapped extends Struct {
  @IntPtr()
  external int internal;
  @IntPtr()
  external int internalHigh;
  @Uint32()
  external int offset;
  @Uint32()
  external int offsetHigh;
  @IntPtr()
  external int hEvent;
}

final DynamicLibrary _k32 = DynamicLibrary.open('kernel32.dll');

final int Function(Pointer<Uint16>, int, int, Pointer<Void>, int, int, int) createFile = _k32.lookupFunction<
    IntPtr Function(Pointer<Uint16>, Uint32, Uint32, Pointer<Void>, Uint32, Uint32, IntPtr),
    int Function(Pointer<Uint16>, int, int, Pointer<Void>, int, int, int)>('CreateFileW', isLeaf: true);




final int Function(Pointer<Void>, int, int, Pointer<Uint16>) createEvent = _k32.lookupFunction<
    IntPtr Function(Pointer<Void>, Int32, Int32, Pointer<Uint16>),
    int Function(Pointer<Void>, int, int, Pointer<Uint16>)>('CreateEventW', isLeaf: true);

final int Function(int) closeHandle =
    _k32.lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle', isLeaf: true);

final int Function(int, Pointer<Overlapped>) cancelIoEx = _k32.lookupFunction<
    Int32 Function(IntPtr, Pointer<Overlapped>), int Function(int, Pointer<Overlapped>)>('CancelIoEx', isLeaf: true);


final int Function(int, int, int) openProcess = _k32.lookupFunction<IntPtr Function(Uint32, Int32, Uint32),
    int Function(int, int, int)>('OpenProcess', isLeaf: true);

final int Function(int, Pointer<Uint32>) getExitCodeProcess = _k32.lookupFunction<
    Int32 Function(IntPtr, Pointer<Uint32>), int Function(int, Pointer<Uint32>)>('GetExitCodeProcess', isLeaf: true);

// ---- a pipe server, for tests only (the transport test makes its own mpv-like server) ----------

final int Function(Pointer<Uint16>, int, int, int, int, int, int, Pointer<Void>) createNamedPipe = _k32.lookupFunction<
    IntPtr Function(Pointer<Uint16>, Uint32, Uint32, Uint32, Uint32, Uint32, Uint32, Pointer<Void>),
    int Function(Pointer<Uint16>, int, int, int, int, int, int, Pointer<Void>)>('CreateNamedPipeW', isLeaf: true);

/// Blocks until a client connects (synchronous handle): never a leaf call.
final int Function(int, Pointer<Overlapped>) connectNamedPipe = _k32.lookupFunction<
    Int32 Function(IntPtr, Pointer<Overlapped>), int Function(int, Pointer<Overlapped>)>('ConnectNamedPipe');

/// Blocking ReadFile / WriteFile on a synchronous handle (the test server): not leaf calls.
final int Function(int, Pointer<Uint8>, int, Pointer<Uint32>, Pointer<Overlapped>) readFileBlocking =
    _k32.lookupFunction<Int32 Function(IntPtr, Pointer<Uint8>, Uint32, Pointer<Uint32>, Pointer<Overlapped>),
        int Function(int, Pointer<Uint8>, int, Pointer<Uint32>, Pointer<Overlapped>)>('ReadFile');
final int Function(int, Pointer<Uint8>, int, Pointer<Uint32>, Pointer<Overlapped>) writeFileBlocking =
    _k32.lookupFunction<Int32 Function(IntPtr, Pointer<Uint8>, Uint32, Pointer<Uint32>, Pointer<Overlapped>),
        int Function(int, Pointer<Uint8>, int, Pointer<Uint32>, Pointer<Overlapped>)>('WriteFile');

const int pipeAccessDuplex = 3;
const int pipeTypeByte = 0;
const int pipeWait = 0;

// ---- ntdll: the pipe's reads and writes ------------------------------------------------------------
//
// dart:ffi cannot read GetLastError reliably on Windows: the VM's own calls between the FFI call
// and GetLastError reset it (seen here: CreateFileW failed and GetLastError said 0). NtReadFile and
// NtWriteFile return their NTSTATUS directly, and the final status of a pending operation is in the
// IO_STATUS_BLOCK (laid out as OVERLAPPED's Internal = Status, InternalHigh = Information).

final DynamicLibrary _nt = DynamicLibrary.open('ntdll.dll');

typedef NtIoNative = Int32 Function(
    IntPtr, IntPtr, Pointer<Void>, Pointer<Void>, Pointer<Overlapped>, Pointer<Uint8>, Uint32, Pointer<Int64>, Pointer<Uint32>);
typedef NtIo = int Function(
    int, int, Pointer<Void>, Pointer<Void>, Pointer<Overlapped>, Pointer<Uint8>, int, Pointer<Int64>, Pointer<Uint32>);

/// Starts a read on an overlapped handle; returns at once (STATUS_PENDING or the final status).
final NtIo ntReadFile = _nt.lookupFunction<NtIoNative, NtIo>('NtReadFile', isLeaf: true);
final NtIo ntWriteFile = _nt.lookupFunction<NtIoNative, NtIo>('NtWriteFile', isLeaf: true);

/// Waits for an event: never a leaf call.
final int Function(int, int) waitForSingleObject =
    _k32.lookupFunction<Uint32 Function(IntPtr, Uint32), int Function(int, int)>('WaitForSingleObject');

const int infinite = 0xFFFFFFFF;
const int statusPending = 0x103;
final int statusBufferOverflow = 0x80000005.toSigned(32);
final int statusPipeBroken = 0xC000014B.toSigned(32);
final int statusPipeDisconnected = 0xC00000B0.toSigned(32);
final int statusPipeClosing = 0xC00000B1.toSigned(32);
final int statusEndOfFile = 0xC0000011.toSigned(32);
final int statusCancelled = 0xC0000120.toSigned(32);

/// Runs one NtReadFile or NtWriteFile to its end; returns (status, bytes).
(int, int) ntIo(NtIo op, int handle, int event, Pointer<Overlapped> iosb, Pointer<Uint8> buf, int len,
    Pointer<Int64> offset) {
  var st = op(handle, event, nullptr, nullptr, iosb, buf, len, offset, nullptr);
  if (st == statusPending) {
    waitForSingleObject(event, infinite);
    st = iosb.ref.internal.toSigned(32);
  }
  return (st, iosb.ref.internalHigh);
}

// ---- 0.47.0 (P13): a job object that ends the probe mpvs with the app (probe_reaper.dart) -------------------------

const int processSetQuota = 0x0100;
const int processTerminate = 0x0001;

/// JobObjectExtendedLimitInformation, and its LimitFlags bit that ends every process of the job when the last handle
/// to the job closes (the app quits or is killed).
const int jobObjectExtendedLimitInformation = 9;
const int jobObjectLimitKillOnJobClose = 0x2000;

/// JOBOBJECT_EXTENDED_LIMIT_INFORMATION on 64-bit Windows: 144 bytes, BasicLimitInformation.LimitFlags at offset 16.
const int jobExtendedLimitSize = 144;
const int jobLimitFlagsOffset = 16;

final int Function(Pointer<Void>, Pointer<Uint16>) createJobObject = _k32.lookupFunction<
    IntPtr Function(Pointer<Void>, Pointer<Uint16>), int Function(Pointer<Void>, Pointer<Uint16>)>('CreateJobObjectW', isLeaf: true);

final int Function(int, int, Pointer<Uint8>, int) setInformationJobObject = _k32.lookupFunction<
    Int32 Function(IntPtr, Int32, Pointer<Uint8>, Uint32), int Function(int, int, Pointer<Uint8>, int)>('SetInformationJobObject', isLeaf: true);

final int Function(int, int) assignProcessToJobObject =
    _k32.lookupFunction<Int32 Function(IntPtr, IntPtr), int Function(int, int)>('AssignProcessToJobObject', isLeaf: true);
