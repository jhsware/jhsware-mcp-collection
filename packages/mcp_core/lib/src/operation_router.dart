import 'dart:convert';

import 'package:mcp_dart/mcp_dart.dart';

import 'tool_results.dart';

/// Handles a single dispatched operation.
///
/// [args] is the full tool argument map (including `operation` and `confirm`).
typedef OperationHandler =
    Future<CallToolResult> Function(Map<String, dynamic> args);

/// A single operation exposed by an [OperationRouter].
class Operation {
  /// Creates an operation.
  Operation({
    required this.name,
    required this.description,
    required this.handler,
    this.schema = const {},
    this.disruptive = false,
    this.dryRunExempt = false,
  });

  /// The operation name — the value supplied for the `operation` argument.
  final String name;

  /// A short human-readable description, surfaced in the tool's input schema.
  final String description;

  /// JSON-schema fragment contributing this operation's parameters to the
  /// merged tool input schema. Keys are parameter names.
  ///
  /// A parameter name shared with another operation (e.g. `path`, used by both
  /// `save-state` and `restore-state`) MUST be declared identically by every
  /// operation that reads it; [OperationRouter.register] rejects a divergent
  /// re-declaration of the same parameter name.
  final Map<String, JsonSchema> schema;

  /// Whether this operation disrupts the live system and therefore requires
  /// `confirm: true` before it will execute.
  final bool disruptive;

  /// Whether a `dry_run: true` invocation is exempt from the [disruptive]
  /// `confirm` gate.
  ///
  /// Only meaningful when [disruptive] is `true`. When set, the operation still
  /// appears in [OperationRouter.disruptiveOperations] and the generated
  /// `confirm` description, and a real (non-dry-run) call is still gated behind
  /// `confirm: true` — but a `dry_run: true` preview is allowed to proceed
  /// without it.
  final bool dryRunExempt;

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
///
/// Two operations may declare the same parameter name only when their
/// [JsonSchema] fragments are identical; [register] throws [ArgumentError] on a
/// divergent re-declaration so schema collisions surface at startup instead of
/// silently keeping whichever definition was registered first.
///
/// Any exception a handler fails to catch is converted into an [actionableError]
/// by [dispatch] — an operation handler can never propagate a raw exception to
/// the MCP host.
class OperationRouter {
  /// Creates a router for a tool named [toolName] described by
  /// [toolDescription].
  OperationRouter({required this.toolName, required this.toolDescription});

  /// The MCP tool name to register.
  final String toolName;

  /// The MCP tool description.
  final String toolDescription;

  final Map<String, Operation> _operations = <String, Operation>{};

  /// Fingerprint of every declared parameter, keyed by parameter name, used to
  /// detect divergent re-declarations across operations.
  final Map<String, ({String operation, String fingerprint})> _paramSchemas =
      <String, ({String operation, String fingerprint})>{};

  /// Registers [operation].
  ///
  /// Throws [ArgumentError] on a duplicate operation name, or when [operation]
  /// declares a parameter already declared by a previously registered
  /// operation with a different [JsonSchema] definition.
  void register(Operation operation) {
    if (_operations.containsKey(operation.name)) {
      throw ArgumentError.value(
        operation.name,
        'operation',
        'duplicate operation name',
      );
    }
    for (final entry in operation.schema.entries) {
      final fingerprint = _schemaFingerprint(entry.value);
      final existing = _paramSchemas[entry.key];
      if (existing != null && existing.fingerprint != fingerprint) {
        throw ArgumentError(
          'Schema collision on parameter "${entry.key}": operations '
          '"${existing.operation}" and "${operation.name}" declare it with '
          'different definitions. Parameters shared across operations must be '
          'declared identically.',
        );
      }
      _paramSchemas[entry.key] ??= (
        operation: operation.name,
        fingerprint: fingerprint,
      );
    }
    _operations[operation.name] = operation;
  }

  /// Registers every operation in [operations], in order.
  void registerAll(Iterable<Operation> operations) =>
      operations.forEach(register);

  /// The registered operation names, in registration order.
  List<String> get operationNames => _operations.keys.toList(growable: false);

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
    // Safe: register() guarantees any shared parameter name carries an
    // identical definition across operations, so first-wins is lossless.
    for (final op in _operations.values) {
      for (final entry in op.schema.entries) {
        properties.putIfAbsent(entry.key, () => entry.value);
      }
    }
    final dryRunExemptOps = _operations.values
        .where((op) => op.disruptive && op.dryRunExempt)
        .map((op) => op.name)
        .toList(growable: false);
    final confirmDescription = StringBuffer(
      'Required (true) to execute operations that disrupt the live system: '
      '${disruptiveOperations.join(", ")}.',
    );
    if (dryRunExemptOps.isNotEmpty) {
      confirmDescription.write(
        ' These operations also accept dry_run: true to preview their effect '
        'without confirm: ${dryRunExemptOps.join(", ")}.',
      );
    }
    properties.putIfAbsent(
      'confirm',
      () => JsonSchema.boolean(description: confirmDescription.toString()),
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
  /// Returns an [actionableError] when `operation` is missing or unknown, when a
  /// disruptive operation is invoked without `confirm: true` (unless it is
  /// [Operation.dryRunExempt] and `dry_run: true`), or when the handler throws.
  /// A handler exception is always converted into an [actionableError] and
  /// never propagated to the MCP host.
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
    if (op.disruptive &&
        args['confirm'] != true &&
        !(op.dryRunExempt && args['dry_run'] == true)) {
      return actionableError(
        'The "$operation" operation disrupts the live system and was not '
        'executed.',
        suggestion: 'Re-run the same call with confirm: true to proceed.',
      );
    }
    try {
      return await op.handler(args);
    } catch (e) {
      return actionableError(
        'The "$operation" operation failed unexpectedly: $e',
        suggestion:
            'This may be a bug in the server; check the arguments and retry.',
      );
    }
  }
}

/// A stable JSON fingerprint of a [JsonSchema] fragment, used to compare two
/// declarations of the same parameter name for equality.
String _schemaFingerprint(JsonSchema schema) => jsonEncode(
  schema,
  toEncodable: (Object? o) => o is JsonSchema ? o.toJson() : o,
);
