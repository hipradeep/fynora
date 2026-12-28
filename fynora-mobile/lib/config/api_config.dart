class ApiConfig {
  const ApiConfig._();

  static const String fallbackBaseUrl =
      'http://140.245.228.144:8080/fynora-api';
  static const String fallbackApiKey = 'fynora0011';

  static const String _configuredBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: fallbackBaseUrl,
  );
  static const String _configuredApiKey = String.fromEnvironment(
    'API_KEY',
    defaultValue: fallbackApiKey,
  );

  static String get baseUrl {
    final value = normalizeBaseUrl(_configuredBaseUrl.trim());
    return value.isEmpty ? fallbackBaseUrl : value;
  }

  static String get apiKey {
    final value = _configuredApiKey.trim();
    return value.isEmpty ? fallbackApiKey : value;
  }

  static String resolve([String? override]) {
    final value = normalizeBaseUrl((override ?? baseUrl).trim());
    return value.isEmpty ? fallbackBaseUrl : value;
  }

  static String resolveApiKey([String? override]) {
    final value = (override ?? apiKey).trim();
    return value.isEmpty ? fallbackApiKey : value;
  }

  static String normalizeBaseUrl(String value) {
    return value.replaceAll(RegExp(r'/+$'), '');
  }
}
