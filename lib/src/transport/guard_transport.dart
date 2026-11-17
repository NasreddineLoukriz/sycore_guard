/// One request to a model provider.
class TransportRequest {
  const TransportRequest({
    required this.text,
    this.headers = const <String, String>{},
    this.metadata = const <String, Object?>{},
  });

  /// The egress-transformed text: tokens, never the raw personal values.
  final String text;
  final Map<String, String> headers;
  final Map<String, Object?> metadata;
}

/// One reply from a model provider.
class TransportResponse {
  const TransportResponse({
    required this.text,
    this.statusCode = 200,
    this.metadata = const <String, Object?>{},
  });

  final String text;
  final int statusCode;
  final Map<String, Object?> metadata;

  bool get isSuccess => statusCode >= 200 && statusCode < 300;
}

/// The seam between the guard and the network.
///
/// Today the only implementation is [DirectTransport]: the host sends the
/// request itself and the guard is advisory (D23). Because everything goes
/// through this interface, a future `RelayTransport` — pointing at a service
/// that enforces the same policy for a whole organisation — can be added
/// **without changing a line in the application**.
///
/// Keeping the seam here also documents the honest limit: a client-side guard
/// can be bypassed by code that talks to the provider directly (D27). The
/// relay is what turns the same policy engine into an enforceable boundary.
abstract interface class GuardTransport {
  Future<TransportResponse> send(TransportRequest request);
}
