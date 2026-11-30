/// Web stub for the platform probe.
///
/// LiteRT-LM `.litertlm` weights are not installed through the web build of
/// `flutter_edge_ai`, so the safe default is "unsupported".
Future<bool> isSupportedGuardDevice() async => false;
