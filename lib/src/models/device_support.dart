import 'device_support_stub.dart'
    if (dart.library.io) 'device_support_io.dart'
    as platform_probe;

/// Best-effort check that the current device can run a local `.litertlm`
/// model through `flutter_edge_ai`.
///
/// Hosts that qualify a different target can inject their own check into
/// `GuardModelInstaller` instead of relying on this default.
Future<bool> defaultGuardDeviceSupport() =>
    platform_probe.isSupportedGuardDevice();
