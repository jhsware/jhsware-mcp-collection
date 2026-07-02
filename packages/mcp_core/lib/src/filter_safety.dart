/// Outcome of validating a user-supplied filter/grep expression.
///
/// [isAllowed] is `true` when the input is safe to forward to a downstream
/// read-only command; otherwise [reason] explains why it was rejected.
class FilterValidation {
  final bool isAllowed;
  final String? reason;

  const FilterValidation.allowed() : isAllowed = true, reason = null;

  const FilterValidation.denied(this.reason) : isAllowed = false;

  @override
  String toString() => isAllowed
      ? 'FilterValidation(allowed)'
      : 'FilterValidation(denied: $reason)';
}

/// Validates a user-supplied filter/grep string for read-only safety.
///
/// A transport-agnostic port of the read-only checks in nix-infra's
/// `JournalctlCommandParser`. It rejects, in order:
/// - command chaining: `;`, `|`, `&&`, `||`
/// - shell expansion: `$`, `` ` ``, `$(`, `((`
/// - path traversal: `..`
///
/// The chaining and expansion checks are quote-aware: characters inside single
/// quotes are treated literally (mirroring POSIX shell semantics), so a grep
/// term like `'$foo'` is allowed while a bare `$foo` is not. Empty or
/// whitespace-only input is allowed (it imposes no filter).
///
/// This is deliberately conservative: it is a safety gate for strings that will
/// be handed to an external command, not a general-purpose regex validator.
FilterValidation validateFilter(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty) return const FilterValidation.allowed();

  if (_containsCommandChaining(trimmed)) {
    return const FilterValidation.denied(
      'Command chaining (;, &&, ||, |) is not allowed for security reasons',
    );
  }

  if (_containsShellExpansion(trimmed)) {
    return const FilterValidation.denied(
      'Shell expansion (\$, `, subshells) is not allowed for security reasons',
    );
  }

  if (trimmed.contains('..')) {
    return const FilterValidation.denied(
      'Path traversal ("..") is not allowed for security reasons',
    );
  }

  return const FilterValidation.allowed();
}

/// Detects command-chaining operators (`;`, `|`, `&&`, `||`) outside quotes.
bool _containsCommandChaining(String input) {
  var inSingleQuote = false;
  var inDoubleQuote = false;
  var escaped = false;

  for (var i = 0; i < input.length; i++) {
    final char = input[i];
    final next = i + 1 < input.length ? input[i + 1] : null;

    if (escaped) {
      escaped = false;
      continue;
    }

    if (char == r'\' && !inSingleQuote) {
      escaped = true;
      continue;
    }

    if (char == "'" && !inDoubleQuote) {
      inSingleQuote = !inSingleQuote;
      continue;
    }

    if (char == '"' && !inSingleQuote) {
      inDoubleQuote = !inDoubleQuote;
      continue;
    }

    if (!inSingleQuote && !inDoubleQuote) {
      if (char == ';' || char == '|') return true;
      if (char == '&' && next == '&') return true;
      if (char == '|' && next == '|') return true;
    }
  }

  return false;
}

/// Detects shell-expansion constructs (`$`, `` ` ``, `((`) outside single
/// quotes.
bool _containsShellExpansion(String input) {
  var inSingleQuote = false;
  var inDoubleQuote = false;
  var escaped = false;

  for (var i = 0; i < input.length; i++) {
    final char = input[i];
    final next = i + 1 < input.length ? input[i + 1] : null;

    if (escaped) {
      escaped = false;
      continue;
    }

    if (char == r'\' && !inSingleQuote) {
      escaped = true;
      continue;
    }

    if (char == "'" && !inDoubleQuote) {
      inSingleQuote = !inSingleQuote;
      continue;
    }

    if (char == '"' && !inSingleQuote) {
      inDoubleQuote = !inDoubleQuote;
      continue;
    }

    // No expansion occurs inside single quotes.
    if (inSingleQuote) continue;

    if (char == r'$') return true;
    if (char == '`') return true;
    if (char == '(' && next == '(') return true;
  }

  return false;
}
