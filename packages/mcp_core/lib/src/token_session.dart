/// The result of an authentication: a token plus its optional expiry.
class AuthResult {
  /// Creates an [AuthResult] for [token] expiring at [expiresAt] (or never, if
  /// null).
  AuthResult(this.token, {this.expiresAt});

  /// Builds an [AuthResult] whose [expiresAt] is [ttl] after [now]
  /// (default: [DateTime.now]).
  factory AuthResult.withTtl(String token, Duration ttl, {DateTime? now}) {
    return AuthResult(token, expiresAt: (now ?? DateTime.now()).add(ttl));
  }

  /// The bearer token.
  final String token;

  /// When the token expires, or null if it does not expire.
  final DateTime? expiresAt;
}

/// Performs an authentication and returns an [AuthResult].
typedef Authenticator = Future<AuthResult> Function();

/// Caches an auth token and refreshes it before expiry or on demand.
///
/// Concurrent [token] calls share a single in-flight authentication. The token
/// and credentials are never logged.
class TokenSession {
  /// Creates a session backed by [authenticate].
  ///
  /// A token is treated as expiring once the current time is within
  /// [refreshWindow] of its expiry. [now] is injectable for testing.
  TokenSession(
    this._authenticate, {
    this.refreshWindow = const Duration(seconds: 30),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final Authenticator _authenticate;

  /// How long before expiry a cached token is considered stale.
  final Duration refreshWindow;

  final DateTime Function() _now;

  AuthResult? _current;
  Future<AuthResult>? _inFlight;

  /// Whether a non-expiring or not-yet-expiring token is currently cached.
  bool get hasValidToken {
    final current = _current;
    return current != null && !_isExpiring(current);
  }

  bool _isExpiring(AuthResult result) {
    final expiresAt = result.expiresAt;
    if (expiresAt == null) return false;
    return !_now().isBefore(expiresAt.subtract(refreshWindow));
  }

  /// Returns a valid token, authenticating or refreshing as needed.
  ///
  /// When [forceRefresh] is true, any cached token is discarded first.
  Future<String> token({bool forceRefresh = false}) async {
    if (forceRefresh) _current = null;

    final cached = _current;
    if (cached != null && !_isExpiring(cached)) return cached.token;

    // Share a single authentication between concurrent callers.
    final existing = _inFlight;
    if (existing != null) return (await existing).token;

    final future = _authenticate();
    _inFlight = future;
    try {
      final result = await future;
      _current = result;
      return result.token;
    } finally {
      _inFlight = null;
    }
  }

  /// Discards any cached token, forcing re-authentication on the next [token].
  void invalidate() => _current = null;
}
