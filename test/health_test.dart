import 'dart:async';

import 'package:control_client/features/health/data/health_service.dart';
import 'package:control_client/features/health/presentation/pages/health_page.dart';
import 'package:flutter/material.dart';
import 'package:control_client/shared/widgets/mosaic_loader.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('requests health and reads its message', () async {
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.toString(), 'http://localhost:8090/api/health');
      return http.Response('{"message":"API is healthy.","data":{}}', 200);
    });
    expect(
      await HealthService(client, 'http://localhost:8090').getHealth(),
      'API is healthy.',
    );
  });

  test('accepts health data with canBackup', () async {
    final client = MockClient(
      (_) async => http.Response(
        '{"message":"API is healthy.","data":{"canBackup":true}}',
        200,
      ),
    );
    expect(
      await HealthService(client, 'http://localhost:8090').getHealth(),
      'API is healthy.',
    );
  });

  test('rejects unsuccessful and invalid responses', () async {
    for (final response in [
      http.Response('{"message":"ok","data":{}}', 500),
      http.Response('not json', 200),
      http.Response('{"message":"ok","data":[]}', 200),
    ]) {
      final service = HealthService(
        MockClient((_) async => response),
        'http://localhost:8090',
      );
      await expectLater(service.getHealth(), throwsException);
    }
  });

  testWidgets('shows loading then result', (tester) async {
    final response = Completer<http.Response>();
    final service = HealthService(
      MockClient((_) => response.future),
      'http://localhost:8090',
    );
    await tester.pumpWidget(MaterialApp(home: HealthPage(service: service)));
    expect(find.byType(MosaicLoader), findsOneWidget);
    response.complete(
      http.Response('{"message":"API internal details","data":{}}', 200),
    );
    await tester.pumpAndSettle();
    expect(find.text('Servidor disponible.'), findsOneWidget);
    expect(find.textContaining('API'), findsNothing);
  });

  testWidgets('shows an error when the request fails', (tester) async {
    final service = HealthService(
      MockClient((_) async => http.Response('error', 500)),
      'http://localhost:8090',
    );
    await tester.pumpWidget(MaterialApp(home: HealthPage(service: service)));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'No se pudo consultar el estado del servidor. Comprueba la conexión.',
      ),
      findsOneWidget,
    );
  });
}
