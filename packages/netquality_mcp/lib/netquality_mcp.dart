/// MCP server that measures internet connectivity quality and stability.
///
/// See `docs/netquality-mcp-design.md` for the operation catalogue, endpoint
/// mapping and the stability session model.
library;

export 'src/config.dart' show NetQualityConfig;
export 'src/probes/probe.dart';
export 'src/server.dart'
    show
        buildNetQualityRouter,
        createNetQualityServer,
        disruptiveOperations,
        netQualityOperations;
