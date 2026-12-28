import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../models/content_item.dart';
import '../models/health_status.dart';

class ApiException implements Exception {
  const ApiException(this.message);

  final String message;

  @override
  String toString() => message;
}

class ApiClient {
  ApiClient({
    http.Client? httpClient,
    String? baseUrl,
    String? apiKey,
    this.timeout = const Duration(seconds: 8),
    this.generateTimeout = const Duration(seconds: 150),
  }) : _httpClient = httpClient ?? http.Client(),
       _baseUrl = ApiConfig.resolve(baseUrl),
       _apiKey = ApiConfig.resolveApiKey(apiKey);

  final http.Client _httpClient;
  final String _baseUrl;
  final String _apiKey;
  final Duration timeout;
  final Duration generateTimeout;

  String get baseUrl => _baseUrl;
  String get apiKey => _apiKey;
  Map<String, String> get authHeaders => {'x-api-key': _apiKey};

  Future<HealthStatus> fetchHealth() async {
    final response = await _request(
      () =>
          _httpClient.get(Uri.parse('$_baseUrl/health'), headers: authHeaders),
    );
    _ensureSuccess(response, 'health check');
    return _parseHealth(response);
  }

  Future<List<ContentItem>> fetchContent({ContentType? type}) async {
    var uri = Uri.parse('$_baseUrl/v1/content');
    if (type != null) {
      uri = uri.replace(queryParameters: {'type': type.name});
    }
    final response = await _request(
      () => _httpClient.get(uri, headers: authHeaders),
    );
    _ensureSuccess(response, 'content list');
    return _parseContentList(response);
  }

  Future<ContentItem> generateContent({
    required ContentType type,
    String? topic,
    String? tone,
    String? prompt,
  }) async {
    final payload = <String, dynamic>{'type': type.name};
    void addField(String key, String? value) {
      final trimmed = value?.trim() ?? '';
      if (trimmed.isNotEmpty) {
        payload[key] = trimmed;
      }
    }

    addField('topic', topic);
    addField('tone', tone);
    addField('prompt', prompt);

    final response = await _request(
      () => _httpClient.post(
        Uri.parse('$_baseUrl/v1/content/generate'),
        headers: {...authHeaders, 'content-type': 'application/json'},
        body: jsonEncode(payload),
      ),
      timeoutOverride: generateTimeout,
    );
    _ensureSuccess(response, 'generation');
    return _parseContentItem(response);
  }

  String resolveResourceUrl(String path) {
    return Uri.parse(_baseUrl).resolve(path).toString();
  }

  void close() => _httpClient.close();

  Future<http.Response> _request(
    Future<http.Response> Function() send, {
    Duration? timeoutOverride,
  }) async {
    final effectiveTimeout = timeoutOverride ?? timeout;
    try {
      return await send().timeout(effectiveTimeout);
    } on TimeoutException {
      throw ApiException(
        'Request timed out after ${effectiveTimeout.inSeconds}s.',
      );
    } catch (_) {
      throw ApiException('Cannot reach $baseUrl. Check network and server.');
    }
  }

  void _ensureSuccess(http.Response response, String action) {
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return;
    }

    if (response.statusCode == 401) {
      throw const ApiException(
        'API key was rejected. Check API_KEY and server keys.',
      );
    }

    String? serverMessage;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        final message = decoded['message'];
        if (message is String && message.trim().isNotEmpty) {
          serverMessage = message.trim();
        }
      }
    } on FormatException {
      serverMessage = null;
    }

    throw ApiException(
      serverMessage ??
          'Server returned HTTP ${response.statusCode} while loading $action.',
    );
  }

  HealthStatus _parseHealth(http.Response response) {
    final decoded = _decodeJson(response, 'Health');
    if (decoded is! Map<String, dynamic>) {
      throw const ApiException('Health response is not valid JSON.');
    }

    try {
      return HealthStatus.fromJson(decoded);
    } on TypeError {
      throw const ApiException('Health response has unexpected fields.');
    }
  }

  List<ContentItem> _parseContentList(http.Response response) {
    final decoded = _decodeJson(response, 'Content');
    if (decoded is! List<dynamic>) {
      throw const ApiException('Content response is not a JSON list.');
    }

    try {
      return decoded
          .map((entry) {
            if (entry is! Map<String, dynamic>) {
              throw const FormatException(
                'Expected each item to be an object.',
              );
            }
            return ContentItem.fromJson(entry);
          })
          .toList(growable: false);
    } on FormatException catch (error) {
      throw ApiException('Content response is invalid: ${error.message}');
    } on TypeError {
      throw const ApiException('Content response has unexpected fields.');
    }
  }

  ContentItem _parseContentItem(http.Response response) {
    final decoded = _decodeJson(response, 'Generated content');
    if (decoded is! Map<String, dynamic>) {
      throw const ApiException('Generated content response is not valid JSON.');
    }

    try {
      return ContentItem.fromJson(decoded);
    } on FormatException catch (error) {
      throw ApiException(
        'Generated content response is invalid: ${error.message}',
      );
    } on TypeError {
      throw const ApiException(
        'Generated content response has unexpected fields.',
      );
    }
  }

  dynamic _decodeJson(http.Response response, String label) {
    try {
      return jsonDecode(response.body);
    } on FormatException {
      throw ApiException('$label response is not valid JSON.');
    }
  }
}
