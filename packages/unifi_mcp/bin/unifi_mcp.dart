import 'package:mcp_core/mcp_core.dart';
import 'package:unifi_mcp/unifi_mcp.dart';

Future<void> main(List<String> arguments) async {
  final server = createUnifiServer();
  await runStdioServer(
    server,
    startupMessage: 'UniFi MCP server (placeholder) running on stdio',
  );
}
