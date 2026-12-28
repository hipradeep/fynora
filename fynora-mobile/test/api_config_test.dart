import 'package:flutter_test/flutter_test.dart';
import 'package:fynora_mobile/config/api_config.dart';

void main() {
  test('falls back to the OCI API endpoint and default key', () {
    expect(ApiConfig.baseUrl, 'http://140.245.228.144:8080/fynora-api');
    expect(ApiConfig.apiKey, 'fynora0011');
  });

  test('normalizes trailing slashes', () {
    expect(
      ApiConfig.normalizeBaseUrl('http://example.test/fynora-api///'),
      'http://example.test/fynora-api',
    );
  });

  test('resolve uses the fallback for blank values', () {
    expect(ApiConfig.resolve('  '), ApiConfig.fallbackBaseUrl);
  });

  test('resolveApiKey uses the fallback for blank values', () {
    expect(ApiConfig.resolveApiKey('  '), ApiConfig.fallbackApiKey);
    expect(ApiConfig.resolveApiKey(' custom-key '), 'custom-key');
  });
}
