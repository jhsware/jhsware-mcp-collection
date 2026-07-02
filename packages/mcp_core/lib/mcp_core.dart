/// Reusable building blocks for MCP servers in this workspace.
///
/// Import the public API with:
///
/// ```dart
/// import 'package:mcp_core/mcp_core.dart';
/// ```
///
/// Test-only helpers (an in-memory fake HTTP client and a deterministic
/// `FakeClock`) are exported separately from `package:mcp_core/testing.dart`
/// so they never reach production code.
library;

export 'src/clock.dart';
export 'src/filter_safety.dart';
export 'src/flag_args.dart';
export 'src/json_http_client.dart';
export 'src/logging.dart';
export 'src/operation_router.dart';
export 'src/pagination.dart';
export 'src/secret_codec.dart';
export 'src/server_config.dart';
export 'src/stats.dart';
export 'src/stdio_bootstrap.dart';
export 'src/token_session.dart';
export 'src/tool_results.dart';
export 'src/yaml_io.dart';
