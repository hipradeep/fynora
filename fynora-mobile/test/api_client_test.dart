import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:fynora_mobile/models/content_item.dart';
import 'package:fynora_mobile/services/api_client.dart';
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

Map<String, dynamic> _imageItemJson({String id = 'image-1'}) {
  return {
    'id': id,
    'type': 'image',
    'image_url': '/fynora-api/v1/content/$id/image',
    'prompt': 'A red fox in snow',
    'model': 'gpt-image-1',
    'created_at': '2026-01-03T04:05:06Z',
  };
}

void main() {
  group('ApiClient.fetchHealth', () {
    test('parses a healthy response and sends the API key header', () async {
      final mock = MockClient((request) async {
        expect(request.url.path, '/fynora-api/health');
        expect(request.headers['x-api-key'], _apiKey);
        return http.Response(jsonEncode(_healthJson()), 200);
      });
      final client = ApiClient(
        httpClient: mock,
        baseUrl: '$_baseUrl/',
        apiKey: _apiKey,
      );

      final health = await client.fetchHealth();

      expect(client.baseUrl, _baseUrl);
      expect(health.isHealthy, isTrue);
      expect(health.service, 'fynora-api');
      expect(health.version, '0.1.0');
    });

    test('reports non-200 responses', () async {
      final mock = MockClient((_) async => http.Response('unavailable', 503));
      final client = ApiClient(
        httpClient: mock,
        baseUrl: _baseUrl,
        apiKey: _apiKey,
      );

      await expectLater(
        client.fetchHealth(),
        throwsA(
          isA<ApiException>().having(
            (error) => error.message,
            'message',
            contains('HTTP 503'),
          ),
        ),
      );
    });

    test('reports rejected API keys', () async {
      final mock = MockClient((_) async => http.Response('denied', 401));
      final client = ApiClient(
        httpClient: mock,
        baseUrl: _baseUrl,
        apiKey: _apiKey,
      );

      await expectLater(
        client.fetchHealth(),
        throwsA(
          isA<ApiException>().having(
            (error) => error.message,
            'message',
            contains('API key was rejected'),
          ),
        ),
      );
    });

    test('reports invalid JSON', () async {
      final mock = MockClient((_) async => http.Response('not json', 200));
      final client = ApiClient(
        httpClient: mock,
        baseUrl: _baseUrl,
        apiKey: _apiKey,
      );

      await expectLater(
        client.fetchHealth(),
        throwsA(
          isA<ApiException>().having(
            (error) => error.message,
            'message',
            contains('not valid JSON'),
          ),
        ),
      );
    });

    test('reports unreachable servers', () async {
      final mock = MockClient((_) async {
        throw http.ClientException('connection refused');
      });
      final client = ApiClient(
        httpClient: mock,
        baseUrl: _baseUrl,
        apiKey: _apiKey,
      );

      await expectLater(
        client.fetchHealth(),
        throwsA(
          isA<ApiException>().having(
            (error) => error.message,
            'message',
            contains('Cannot reach'),
          ),
        ),
      );
    });
  });

  group('ApiClient.fetchContent', () {
    test('parses text and image items and resolves image URLs', () async {
      var call = 0;
      final mock = MockClient((request) async {
        call++;
        expect(request.url.path, '/fynora-api/v1/content');
        expect(request.headers['x-api-key'], _apiKey);
        if (call == 1) {
          expect(request.url.queryParameters, isEmpty);
          return http.Response(
            jsonEncode([_textItemJson(), _imageItemJson()]),
            200,
          );
        }
        expect(request.url.queryParameters['type'], 'image');
        return http.Response(jsonEncode([_imageItemJson()]), 200);
      });
      final client = ApiClient(
        httpClient: mock,
        baseUrl: _baseUrl,
        apiKey: _apiKey,
      );

      final everything = await client.fetchContent();
      expect(everything, hasLength(2));
      expect(everything[0].type, ContentType.text);
      expect(everything[0].text, 'Fresh coffee thoughts');
      expect(everything[0].imageUrl, isNull);
      expect(everything[0].createdAt, isNotNull);
      expect(everything[1].type, ContentType.image);
      expect(everything[1].text, isNull);
      expect(everything[1].imageUrl, '/fynora-api/v1/content/image-1/image');
      expect(
        client.resolveResourceUrl(everything[1].imageUrl!),
        '$_baseUrl/v1/content/image-1/image',
      );

      final onlyImages = await client.fetchContent(type: ContentType.image);
      expect(onlyImages, hasLength(1));
      expect(onlyImages.single.type, ContentType.image);
    });

    test('rejects malformed list responses', () async {
      final mock = MockClient(
        (_) async => http.Response(jsonEncode({'not': 'a list'}), 200),
      );
      final client = ApiClient(
        httpClient: mock,
        baseUrl: _baseUrl,
        apiKey: _apiKey,
      );

      await expectLater(
        client.fetchContent(),
        throwsA(
          isA<ApiException>().having(
            (error) => error.message,
            'message',
            contains('not a JSON list'),
          ),
        ),
      );
    });
  });

  group('ApiClient.generateContent', () {
    test('posts text fields and parses the created item', () async {
      final mock = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/fynora-api/v1/content/generate');
        expect(request.headers['x-api-key'], _apiKey);
        expect(request.headers['content-type'], contains('application/json'));
        expect(jsonDecode(request.body), {
          'type': 'text',
          'topic': 'coffee',
          'tone': 'friendly',
        });
        return http.Response(jsonEncode(_textItemJson()), 201);
      });
      final client = ApiClient(
        httpClient: mock,
        baseUrl: _baseUrl,
        apiKey: _apiKey,
      );

      final item = await client.generateContent(
        type: ContentType.text,
        topic: '  coffee  ',
        tone: 'friendly',
        prompt: '   ',
      );

      expect(item.type, ContentType.text);
      expect(item.text, 'Fresh coffee thoughts');
    });

    test('posts image prompts and parses the image item', () async {
      final mock = MockClient((request) async {
        expect(jsonDecode(request.body), {
          'type': 'image',
          'prompt': 'A red fox in snow',
        });
        return http.Response(jsonEncode(_imageItemJson()), 201);
      });
      final client = ApiClient(
        httpClient: mock,
        baseUrl: _baseUrl,
        apiKey: _apiKey,
      );

      final item = await client.generateContent(
        type: ContentType.image,
        prompt: 'A red fox in snow',
      );

      expect(item.type, ContentType.image);
      expect(item.imageUrl, '/fynora-api/v1/content/image-1/image');
    });

    test('surfaces the server error message', () async {
      final mock = MockClient(
        (_) async => http.Response(
          jsonEncode({
            'error': 'openai_not_configured',
            'message': 'OPENAI_API_KEY is not set on the server.',
          }),
          503,
        ),
      );
      final client = ApiClient(
        httpClient: mock,
        baseUrl: _baseUrl,
        apiKey: _apiKey,
      );

      await expectLater(
        client.generateContent(type: ContentType.text, topic: 'coffee'),
        throwsA(
          isA<ApiException>().having(
            (error) => error.message,
            'message',
            'OPENAI_API_KEY is not set on the server.',
          ),
        ),
      );
    });
  });
}
