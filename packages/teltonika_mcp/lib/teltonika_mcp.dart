/// MCP server for the Teltonika TCR100 LTE router (RutOS REST API).
///
/// See `docs/teltonika-mcp-design.md` for the design and the full operation
/// catalogue mapped to REST endpoints.
library;

export 'src/server.dart'
    show
        buildTeltonikaRouter,
        createTeltonikaServer,
        disruptiveOperations,
        teltonikaOperations;
