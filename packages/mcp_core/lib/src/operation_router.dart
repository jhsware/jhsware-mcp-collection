import 'package:mcp_dart/mcp_dart.dart';

import 'tool_results.dart';

/// Handles a single dispatched operation.
///
/// [args] is the full tool argument map (including `operation` and `confirm`).
typedef OperationHandler = Future<CallToolResult> Function(
  Map<String, dynamic> args,
);

/// A single operation exposed by an [OperationRouter].
class Operation {
  /// Creates an operation.
  Operation({
    required this.name,
    required this.description,
    required this.handler,
    this.schema = const {},
    this.disruptive = false,
  });

  /// The operation name — the value supplied for the `operation` argument.
  final String name;

  /// A short human-readable description, surfaced in the tool's input schema.
  final String description;

  /// JSON-schema fragment contributing this operation's parameters to the
  /// merged tool input schema. Keys are parameter names.
  final Map<String, JsonSchema> schema;

  /// Whether this operation disrupts the live system and therefore requires
  /// `confirm: true` before it will execute.
  final bool disruptive;

  /// The handler invoked when this operation is dispatched.
  final OperationHandler handler;
}

/// Routes a single MCP tool, whose `operation` enum selects per-operation
/// handlers.
///
/// The router merges every operation's [Operation.schema] fragment into one
/// [ToolInputSchema] (only `operation` is required), registers the tool on an
/// [McpServer], dispatches on `args['operation']`, returns an [actionableError]
/// for a missing or unknown operation, and gates [Operation.disruptive]
/// operations behind `confirm: true`.
class OperationRouter {
  /// Creates a router for a tool named [toolName] described by
  /// [toolDescription].
  OperationRouter({
    required this.toolName,
    required this.toolDescription,
  });

  /// The MCP tool name to register.
  final String toolName;

  /// The MCP tool description.
  final String toolDescription;

  final Map<String, Operation> _operations = <String, Operation>{};

  /// Registers [operation]. Throws [ArgumentError] on a duplicate name.
  void register(Operation operation) {
    if (_operations.containsKey(operation.name)) {
      throw ArgumentError.value(
        operation.name,
        'operation',
        'duplicate operation name',
      );
    }
    _operations[operation.name] = operation;
  }

  /// Registers every operation in [operations], in order.
  void registerAll(Iterable<Operation> operations) => operations.forEach(register);

  /// The registered operation names, in registration order.
  List<String> get operationNames =>
      _operations.keys.toList(growable: false);

  /// The names of the registered operations flagged [Operation.disruptive].
  List<String> get disruptiveOperations => _operations.values
      .where((op) => op.disruptive)
      .map((op) => op.name)
      .toList(growable: false);

  /// Builds the merged tool input schema. Only `operation` is required.
  ToolInputSchema buildInputSchema() {
    final operationDoc = _operations.values
        .map((op) => '- ${op.name}: ${op.description}')
        .join('\n');
    final properties = <String, JsonSchema>{
      'operation': JsonSchema.string(
        description: 'The operation to perform. One of:\n$operationDoc',
        enumValues: operationNames,
      ),
    };
    for (final op in _operations.values) {
      for (final entry in op.schema.entries) {
        properties.putIfAbsent(entry.key, () => entry.value);
      }
    }
    properties.putIfAbsent(
      'confirm',
      () => JsonSchema.boolean(
        description:
            'Required (true) to execute operations that disrupt the live '
            'system: ${disruptiveOperations.join(", ")}.',
      ),
    );
    return ToolInputSchema(
      properties: properties,
      required: const ['operation'],
    );
  }

  /// Registers the single routed tool on [server].
  void registerOn(McpServer server) {
    server.registerTool(
      toolName,
      description: toolDescription,
      inputSchema: buildInputSchema(),
      callback: (args, extra) => dispatch(args),
    );
  }

  /// Dispatches [args] to the matching operation handler.
  ///
  /// Returns an [actionableError] when `operation` is missing or unknown, or
  /// when a disruptive operation is invoked without `confirm: true`.
  Future<CallToolResult> dispatch(Map<String, dynamic> args) async {
    final operation = args['operation'] as String?;
    if (operation == null) {
      return actionableError(
        'operation parameter is required.',
        suggestion: 'Provide one of: ${operationNames.join(", ")}',
      );
    }
    final op = _operations[operation];
    if (op == null) {
      return actionableError(
        'Unknown operation "$operation".',
        suggestion: 'Valid operations: ${operationNames.join(", ")}',
      );
    }
    if (op.disruptive && args['confirm'] != true) {
      return actionableError(
        'The "$operation" operation disrupts the live system and was not '
        'executed.',
        suggestion: 'Re-run the same call with confirm: true to proceed.',
      );
    }
    return op.handler(args);
  }
}
