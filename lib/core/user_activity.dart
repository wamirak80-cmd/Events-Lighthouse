import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

final class _LastInputInfo extends Struct {
  @Uint32()
  external int cbSize;
  @Uint32()
  external int dwTime;
}

/// When someone last used the keyboard or mouse on this PC (Windows GetLastInputInfo).
class UserActivity {
  /// UTC time of the last keyboard or mouse input, or null when it cannot be read.
  static DateTime? lastInput() {
    if (!Platform.isWindows) return null;
    try {
      final user32 = DynamicLibrary.open('user32.dll');
      final kernel32 = DynamicLibrary.open('kernel32.dll');
      final getLastInputInfo = user32.lookupFunction<Int32 Function(Pointer<_LastInputInfo>),
          int Function(Pointer<_LastInputInfo>)>('GetLastInputInfo');
      final getTickCount = kernel32.lookupFunction<Uint32 Function(), int Function()>('GetTickCount');
      final p = calloc<_LastInputInfo>();
      try {
        p.ref.cbSize = sizeOf<_LastInputInfo>();
        if (getLastInputInfo(p) == 0) return null;
        // Both counters are 32-bit milliseconds since boot; the mask handles the wrap.
        final idleMs = (getTickCount() - p.ref.dwTime) & 0xFFFFFFFF;
        return DateTime.now().toUtc().subtract(Duration(milliseconds: idleMs));
      } finally {
        calloc.free(p);
      }
    } catch (_) {
      return null;
    }
  }
}
