import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fynora_mobile/app.dart';
import 'package:fynora_mobile/services/api_client.dart';
import 'package:fynora_mobile/services/share_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _baseUrl = 'http://example.test/fynora-api';
const _apiKey = 'test-key';

Map<String, dynamic> _healthJson() => {
  'status': 'ok',
  'service': 'fynora-api',
  'version': '0.1.0',
};

Map<String, dynamic> _textItemJson({
  String id = 'text-1',
  String text = 'Fresh coffee thoughts',
}) {
  return {
    'id': id,
    'type': 'text',
    'text': text,
    'prompt': 'Write about coffee',
    'model': 'gpt-4o-mini',
    'created_at': '2026-01-02T03:04:05Z',
  };
}

Map<String, dynamic> _imageItemJson({
  String id = 'image-1',
  String prompt = 'A red fox in snow',
}) {
  return {
    'id': id,
    'type': 'image',
    'image_url': '/fynora-api/v1/content/$id/image',
    'prompt': prompt,
    'model': 'gpt-image-1',
    'created_at': '2026-01-03T04:05:06Z',
  };
}

class FakeShareService extends ShareService {
  FakeShareService() : super(isAndroid: true);

  final List<String> calls = [];

  @override
  Future<void> shareTextToX(String text) async {
    calls.add('text-x:$text');
  }

  @override
  Future<void> shareTextToInstagram(String text) async {
    calls.add('text-instagram:$text');
  }

  @override
  Future<void> shareImageToX({
    required String imageUrl,
    required String caption,
    required String apiKey,
  }) async {
    calls.add('image-x:$imageUrl|$caption|$apiKey');
  }

  @override
  Future<void> shareImageToInstagram({
    required String imageUrl,
    required String caption,
    required String apiKey,
  }) async {
    calls.add('image-instagram:$imageUrl|$caption|$apiKey');
  }
}

Widget _buildApp(MockClient mock, {FakeShareService? shareService}) {
  final client = ApiClient(
    httpClient: mock,
    baseUrl: _baseUrl,
    apiKey: _apiKey,
  );
  return FynoraApp(
    apiClient: client,
    shareService: shareService ?? FakeShareService(),
  );
}

void main() {
  testWidgets('loads health and content list on startup', (tester) async {
    final requestedPaths = <String>[];
    final mock = MockClient((request) async {
      requestedPaths.add(request.url.path);
      expect(request.headers['x-api-key'], _apiKey);
      if (request.url.path == '/fynora-api/health') {
        return http.Response(jsonEncode(_healthJson()), 200);
      }
      if (request.url.path == '/fynora-api/v1/content') {
        return http.Response(
          jsonEncode([_textItemJson(), _imageItemJson()]),
          200,
        );
      }
      return http.Response('not found', 404);
    });

    await tester.pumpWidget(_buildApp(mock));
    expect(find.text('Loading content...'), findsOneWidget);

    await tester.pumpAndSettle();

    expect(find.textContaining('Connected'), findsOneWidget);
    expect(find.text('Fresh coffee thoughts'), findsOneWidget);
    expect(find.text('A red fox in snow'), findsOneWidget);
    expect(find.text('TEXT'), findsOneWidget);
    expect(find.text('IMAGE'), findsOneWidget);
    expect(find.byKey(const ValueKey('generate-fab')), findsOneWidget);
    expect(requestedPaths, ['/fynora-api/health', '/fynora-api/v1/content']);
  });

  testWidgets('shows an error and recovers after retry', (tester) async {
    var healthCalls = 0;
    final mock = MockClient((request) async {
      if (request.url.path == '/fynora-api/health') {
        healthCalls++;
        if (healthCalls == 1) {
          return http.Response('unavailable', 503);
        }
        return http.Response(jsonEncode(_healthJson()), 200);
      }
      if (request.url.path == '/fynora-api/v1/content') {
        return http.Response(jsonEncode([_textItemJson()]), 200);
      }
      return http.Response('not found', 404);
    });

    await tester.pumpWidget(_buildApp(mock));
    await tester.pumpAndSettle();

    expect(find.text('Could not load content'), findsOneWidget);
    expect(find.textContaining('HTTP 503'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(find.text('Loading content...'), findsOneWidget);

    await tester.pumpAndSettle();
    expect(find.textContaining('Connected'), findsOneWidget);
    expect(find.text('Fresh coffee thoughts'), findsOneWidget);
    expect(healthCalls, 2);
  });

  testWidgets('filters content by type', (tester) async {
    final requestedTypes = <String?>[];
    final mock = MockClient((request) async {
      if (request.url.path == '/fynora-api/health') {
        return http.Response(jsonEncode(_healthJson()), 200);
      }
      if (request.url.path == '/fynora-api/v1/content') {
        final type = request.url.queryParameters['type'];
        requestedTypes.add(type);
        if (type == 'image') {
          return http.Response(jsonEncode([_imageItemJson()]), 200);
        }
        return http.Response(
          jsonEncode([_textItemJson(), _imageItemJson()]),
          200,
        );
      }
      return http.Response('not found', 404);
    });

    await tester.pumpWidget(_buildApp(mock));
    await tester.pumpAndSettle();
    expect(find.text('Fresh coffee thoughts'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('filter-image')));
    await tester.pumpAndSettle();

    expect(requestedTypes, [null, 'image']);
    expect(find.text('Fresh coffee thoughts'), findsNothing);
    expect(find.text('A red fox in snow'), findsOneWidget);
  });

  testWidgets('generates text content and reloads the feed', (tester) async {
    var items = <Map<String, dynamic>>[];
    Map<String, dynamic>? generateBody;
    final mock = MockClient((request) async {
      if (request.url.path == '/fynora-api/health') {
        return http.Response(jsonEncode(_healthJson()), 200);
      }
      if (request.url.path == '/fynora-api/v1/content' &&
          request.method == 'GET') {
        return http.Response(jsonEncode(items), 200);
      }
      if (request.url.path == '/fynora-api/v1/content/generate' &&
          request.method == 'POST') {
        generateBody = jsonDecode(request.body) as Map<String, dynamic>;
        final created = _textItemJson(id: 'text-2', text: 'Generated post');
        items = [created];
        return http.Response(jsonEncode(created), 201);
      }
      return http.Response('not found', 404);
    });

    await tester.pumpWidget(_buildApp(mock));
    await tester.pumpAndSettle();
    expect(find.text('No content yet'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('generate-fab')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('generate-topic')),
      'morning coffee',
    );
    await tester.enterText(
      find.byKey(const ValueKey('generate-tone')),
      'friendly',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('generate-submit')));
    await tester.tap(find.byKey(const ValueKey('generate-submit')));
    await tester.pumpAndSettle();

    expect(generateBody, {
      'type': 'text',
      'topic': 'morning coffee',
      'tone': 'friendly',
    });
    expect(find.text('Generated post'), findsOneWidget);
    expect(find.byKey(const ValueKey('generate-submit')), findsNothing);
  });

  testWidgets('shows a generation error in the sheet', (tester) async {
    final mock = MockClient((request) async {
      if (request.url.path == '/fynora-api/health') {
        return http.Response(jsonEncode(_healthJson()), 200);
      }
      if (request.url.path == '/fynora-api/v1/content') {
        return http.Response(jsonEncode([]), 200);
      }
      if (request.url.path == '/fynora-api/v1/content/generate') {
        return http.Response(
          jsonEncode({
            'error': 'openai_not_configured',
            'message': 'OPENAI_API_KEY is not set on the server.',
          }),
          503,
        );
      }
      return http.Response('not found', 404);
    });

    await tester.pumpWidget(_buildApp(mock));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('generate-fab')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('generate-topic')),
      'coffee',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('generate-submit')));
    await tester.tap(find.byKey(const ValueKey('generate-submit')));
    await tester.pumpAndSettle();

    expect(
      find.text('OPENAI_API_KEY is not set on the server.'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('generate-submit')), findsOneWidget);
  });

  testWidgets('opens text detail and shares to X and Instagram', (
    tester,
  ) async {
    final share = FakeShareService();
    final mock = MockClient((request) async {
      if (request.url.path == '/fynora-api/health') {
        return http.Response(jsonEncode(_healthJson()), 200);
      }
      if (request.url.path == '/fynora-api/v1/content') {
        return http.Response(jsonEncode([_textItemJson()]), 200);
      }
      return http.Response('not found', 404);
    });

    await tester.pumpWidget(_buildApp(mock, shareService: share));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Fresh coffee thoughts'));
    await tester.pumpAndSettle();
    expect(find.text('Text post'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('share-x')));
    await tester.pumpAndSettle();
    expect(share.calls, ['text-x:Fresh coffee thoughts']);

    await tester.ensureVisible(find.byKey(const ValueKey('share-instagram')));
    await tester.tap(find.byKey(const ValueKey('share-instagram')));
    await tester.pumpAndSettle();
    expect(share.calls, [
      'text-x:Fresh coffee thoughts',
      'text-instagram:Fresh coffee thoughts',
    ]);
  });

  testWidgets('shares image content with resolved URL and API key', (
    tester,
  ) async {
    final share = FakeShareService();
    final mock = MockClient((request) async {
      if (request.url.path == '/fynora-api/health') {
        return http.Response(jsonEncode(_healthJson()), 200);
      }
      if (request.url.path == '/fynora-api/v1/content') {
        return http.Response(jsonEncode([_imageItemJson()]), 200);
      }
      return http.Response('not found', 404);
    });

    await tester.pumpWidget(_buildApp(mock, shareService: share));
    await tester.pumpAndSettle();

    await tester.tap(find.text('A red fox in snow'));
    await tester.pumpAndSettle();
    expect(find.text('Image post'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const ValueKey('share-x')));
    await tester.tap(find.byKey(const ValueKey('share-x')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const ValueKey('share-instagram')));
    await tester.tap(find.byKey(const ValueKey('share-instagram')));
    await tester.pumpAndSettle();

    expect(share.calls, [
      'image-x:$_baseUrl/v1/content/image-1/image|A red fox in snow|$_apiKey',
      'image-instagram:$_baseUrl/v1/content/image-1/image|A red fox in snow|$_apiKey',
    ]);
  });
}
