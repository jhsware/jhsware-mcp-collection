import 'dart:convert';

import 'package:mcp_core/mcp_core.dart';
import 'package:mcp_dart/mcp_dart.dart';
import 'package:test/test.dart';

String _text(CallToolResult result) =>
    (result.content.first as TextContent).text;

OperationRouter _router() {
  return OperationRouter(toolName: 'demo', toolDescription: 'demo tool')
    ..register(
      Operation(
        name: 'read',
        description: 'read a value',
        schema: {'id': JsonSchema.string(description: 'the id')},
        handler: (args) async => textResult('read:${args['id']}'),
      ),
    )
    ..register(
      Operation(
        name: 'reboot',
        description: 'reboot the device',
        disruptive: true,
        handler: (args) async => textResult('rebooted'),
      ),
    );
}

void main() {
  group('OperationRouter', () {
    test('exposes operation and disruptive names in registration order', () {
      final router = _router();
      expect(router.operationNames, ['read', 'reboot']);
      expect(router.disruptiveOperations, ['reboot']);
    });

    test('buildInputSchema requires only operation but exposes all params', () {
      final schema = _router().buildInputSchema();
      expect(schema.required, ['operation']);
      expect(
        schema.properties!.keys,
        containsAll(<String>['operation', 'id', 'confirm']),
      );
    });

    test('register rejects duplicate operation names', () {
      final router = _router();
      expect(
        () => router.register(
          Operation(
            name: 'read',
            description: 'dupe',
            handler: (_) async => textResult('x'),
          ),
        ),
        throwsArgumentError,
      );
    });

    test(
      'dispatch returns an actionable error when operation is missing',
      () async {
        final result = await _router().dispatch(<String, dynamic>{});
        expect(_text(result), contains('operation parameter is required'));
      },
    );

    test(
      'dispatch returns an actionable error for an unknown operation',
      () async {
        final result = await _router().dispatch({'operation': 'nope'});
        expect(_text(result), contains('Unknown operation "nope"'));
      },
    );

    test('dispatch routes to the matching handler', () async {
      final result = await _router().dispatch({
        'operation': 'read',
        'id': '42',
      });
      expect(_text(result), 'read:42');
    });

    test('disruptive operation without confirm is gated', () async {
      final result = await _router().dispatch({'operation': 'reboot'});
      expect(_text(result), contains('disrupts the live system'));
    });

    test('disruptive operation with confirm executes', () async {
      final result = await _router().dispatch({
        'operation': 'reboot',
        'confirm': true,
      });
      expect(_text(result), 'rebooted');
    });

    test('registerOn registers the tool without error', () {
      final server = McpServer(Implementation(name: 'demo', version: '0.1.0'));
      expect(() => _router().registerOn(server), returnsNormally);
    });

    test(
      'dispatch converts a thrown handler exception into an actionable error',
      () async {
        final router =
            OperationRouter(toolName: 'demo', toolDescription: 'demo tool')
              ..register(
                Operation(
                  name: 'boom',
                  description: 'always throws',
                  handler: (_) async => throw StateError('kaboom'),
                ),
              );
        final result = await router.dispatch({'operation': 'boom'});
        expect(_text(result), contains('operation failed unexpectedly'));
        expect(_text(result), contains('boom'));
      },
    );

    test('register rejects a divergent re-declaration of a shared param', () {
      final router =
          OperationRouter(toolName: 'demo', toolDescription: 'demo tool')
            ..register(
              Operation(
                name: 'save',
                description: 'save',
                schema: {'path': JsonSchema.string(description: 'save path')},
                handler: (_) async => textResult('saved'),
              ),
            );
      expect(
        () => router.register(
          Operation(
            name: 'restore',
            description: 'restore',
            schema: {
              'path': JsonSchema.string(description: 'a different doc'),
            },
            handler: (_) async => textResult('restored'),
          ),
        ),
        throwsArgumentError,
      );
    });

    test('register allows an identical re-declaration of a shared param', () {
      JsonSchema pathParam() => JsonSchema.string(description: 'the path');
      final router =
          OperationRouter(toolName: 'demo', toolDescription: 'demo tool')
            ..register(
              Operation(
                name: 'save',
                description: 'save',
                schema: {'path': pathParam()},
                handler: (_) async => textResult('saved'),
              ),
            );
      expect(
        () => router.register(
          Operation(
            name: 'restore',
            description: 'restore',
            schema: {'path': pathParam()},
            handler: (_) async => textResult('restored'),
          ),
        ),
        returnsNormally,
      );
    });

    group('dry-run-exempt disruptive operation', () {
      OperationRouter dryRunRouter() =>
          OperationRouter(toolName: 'demo', toolDescription: 'demo tool')
            ..register(
              Operation(
                name: 'restore-state',
                description: 'restore config',
                disruptive: true,
                dryRunExempt: true,
                schema: {
                  'dry_run': JsonSchema.boolean(description: 'preview only'),
                },
                handler: (args) async =>
                    textResult('restore:dry_run=${args['dry_run']}'),
              ),
            );

      test('still appears in disruptiveOperations', () {
        expect(dryRunRouter().disruptiveOperations, ['restore-state']);
      });

      test('dispatches a dry-run preview without confirm', () async {
        final result = await dryRunRouter().dispatch({
          'operation': 'restore-state',
          'dry_run': true,
        });
        expect(_text(result), 'restore:dry_run=true');
      });

      test('is still gated without confirm when it is not a dry run', () async {
        final result = await dryRunRouter().dispatch({
          'operation': 'restore-state',
        });
        expect(_text(result), contains('disrupts the live system'));
      });

      test('executes a real run with confirm', () async {
        final result = await dryRunRouter().dispatch({
          'operation': 'restore-state',
          'confirm': true,
        });
        expect(_text(result), 'restore:dry_run=null');
      });

      test('confirm description mentions dry-run-exempt operations', () {
        final schema = dryRunRouter().buildInputSchema();
        final confirmJson = jsonEncode(schema.properties!['confirm']);
        expect(confirmJson, contains('dry_run: true'));
        expect(confirmJson, contains('restore-state'));
      });
    });
  });
}
