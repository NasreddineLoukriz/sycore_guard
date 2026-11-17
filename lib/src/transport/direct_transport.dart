import 'guard_transport.dart';

/// A sender supplied by the host.
typedef TransportSender = Future<TransportResponse> Function(
  TransportRequest request,
);

/// The in-process transport: the host's own HTTP client does the sending.
///
/// The guard does not depend on `dart:io` or `package:http`, so the same code
/// runs on mobile, desktop, server and in tests. The host adapts its client to
/// [TransportSender]:
///
/// ```dart
/// final client = guard.wrap(DirectTransport((request) async {
///   final response = await myOpenAiClient.send(request.text);
///   return TransportResponse(text: response.text);
/// }));
/// ```
class DirectTransport implements GuardTransport {
  const DirectTransport(this._sender);

  final TransportSender _sender;

  @override
  Future<TransportResponse> send(TransportRequest request) => _sender(request);
}
