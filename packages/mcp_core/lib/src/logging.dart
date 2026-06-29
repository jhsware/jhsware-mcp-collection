import 'dart:io';

/// Severity levels for [Logger], ordered from least to most severe.
enum LogLevel { debug, info, warn, error }

/// A minimal logging interface for MCP servers.
abstract interface class Logger {
  /// Logs [message] at [level].
  void log(LogLevel level, String message);

  /// Logs [message] at [LogLevel.debug].
  void debug(String message);

  /// Logs [message] at [LogLevel.info].
  void info(String message);

  /// Logs [message] at [LogLevel.warn].
  void warn(String message);

  /// Logs [message] at [LogLevel.error].
  void error(String message);
}

/// The placeholder substituted for secret values by [redact].
const String redactionPlaceholder = '***';

/// Returns a copy of [value] that is safe to log.
///
/// A null or empty value yields an empty string (there is no secret to hide).
/// Any other value becomes [redactionPlaceholder] so that neither the secret
/// nor its length leaks into logs.
String redact(String? value) {
  if (value == null || value.isEmpty) return '';
  return redactionPlaceholder;
}

/// A [Logger] that writes to stderr.
///
/// stdout is reserved for the MCP stdio transport, so all log output goes to
/// stderr to avoid corrupting the protocol stream.
class StderrLogger implements Logger {
  /// Creates a logger that suppresses messages below [minLevel] and, when
  /// [name] is provided, prefixes each line with it.
  StderrLogger({this.minLevel = LogLevel.info, this.name});

  /// The lowest level that will be emitted.
  final LogLevel minLevel;

  /// An optional name prefixed to each log line.
  final String? name;

  @override
  void log(LogLevel level, String message) {
    if (level.index < minLevel.index) return;
    final label = level.name.toUpperCase();
    final prefix = name == null ? '' : '$name ';
    stderr.writeln('[$prefix$label] $message');
  }

  @override
  void debug(String message) => log(LogLevel.debug, message);

  @override
  void info(String message) => log(LogLevel.info, message);

  @override
  void warn(String message) => log(LogLevel.warn, message);

  @override
  void error(String message) => log(LogLevel.error, message);
}
