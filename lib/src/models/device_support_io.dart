import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Returns whether this process looks like a supported physical device for
/// LiteRT-LM.
///
/// The check is intentionally conservative on Android: LiteRT-LM ships
/// `arm64-v8a` only there, so 32-bit and x86 devices are refused before a
/// ~585 MiB download starts. Emulator detection is best effort (`getprop` is
/// the same source `adb` uses). A host with a different qualified target can
/// inject its own check into `GuardModelInstaller`.
Future<bool> isSupportedGuardDevice() async {
  if (kIsWeb) return false;
  if (Platform.isAndroid) return _isSupportedAndroid();
  if (Platform.isIOS) return _isPhysicalIos();
  if (Platform.isMacOS || Platform.isLinux || Platform.isWindows) {
    // flutter_edge_ai documents LiteRT-LM desktop builds for these platforms.
    // Their architecture constraints are enforced by the engine at load time.
    return true;
  }
  return false;
}

Future<bool> _isSupportedAndroid() async {
  final abi = await _getprop('ro.product.cpu.abi');
  // LiteRT-LM's Android artifacts are arm64-only. Reject x86_64 emulators and
  // 32-bit devices before the host spends storage and bandwidth.
  if (abi != 'arm64-v8a') return false;

  final qemu = await _getprop('ro.kernel.qemu');
  final bootQemu = await _getprop('ro.boot.qemu');
  if (qemu == '1' || bootQemu == '1') return false;

  final hardware = await _getprop('ro.hardware');
  if (hardware == 'goldfish' || hardware == 'ranchu') return false;

  final characteristics = await _getprop('ro.build.characteristics');
  if (characteristics != null &&
      characteristics
          .split(',')
          .map((value) => value.trim())
          .contains('emulator')) {
    return false;
  }
  return true;
}

bool _isPhysicalIos() {
  // The simulator exports these into the app's environment. This is best
  // effort; a host that needs a hard guarantee can inject its own check.
  final environment = Platform.environment;
  return !environment.containsKey('SIMULATOR_DEVICE_NAME') &&
      !environment.containsKey('SIMULATOR_UDID') &&
      !environment.containsKey('SIMULATOR_ROOT');
}

Future<String?> _getprop(String key) async {
  try {
    final result = await Process.run('getprop', [key], stdoutEncoding: utf8);
    if (result.exitCode != 0) return null;
    final value = (result.stdout as String).trim();
    return value.isEmpty ? null : value;
  } catch (_) {
    // A missing shell or a denied process call must not crash the host. The
    // caller treats "unknown" as unsupported.
    return null;
  }
}
