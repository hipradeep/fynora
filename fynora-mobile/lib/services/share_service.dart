import 'dart:io' show Platform;

import 'package:flutter/services.dart';

class ShareException implements Exception {
  const ShareException(this.message);

  final String message;

  @override
  String toString() => message;
}

class ShareService {
  const ShareService({
    MethodChannel channel = const MethodChannel(_channelName),
    bool? isAndroid,
  }) : _channel = channel,
       _isAndroid = isAndroid;

  static const String _channelName = 'com.fynora.mobile/share';

  final MethodChannel _channel;
  final bool? _isAndroid;

  bool get isSupported => _isAndroid ?? Platform.isAndroid;

  Future<void> shareTextToX(String text) {
    return _invoke('shareTextToX', {'text': text});
  }

  Future<void> shareTextToInstagram(String text) {
    return _invoke('shareTextToInstagram', {'text': text});
  }

  Future<void> shareImageToX({
    required String imageUrl,
    required String caption,
    required String apiKey,
  }) {
    return _invoke('shareImageToX', {
      'imageUrl': imageUrl,
      'text': caption,
      'apiKey': apiKey,
    });
  }

  Future<void> shareImageToInstagram({
    required String imageUrl,
    required String caption,
    required String apiKey,
  }) {
    return _invoke('shareImageToInstagram', {
      'imageUrl': imageUrl,
      'caption': caption,
      'apiKey': apiKey,
    });
  }

  Future<void> openInstagram() {
    return _invoke('openInstagram');
  }

  Future<void> _invoke(String method, [Map<String, dynamic>? arguments]) async {
    if (!isSupported) {
      throw const ShareException('Sharing is only available on Android.');
    }

    try {
      await _channel.invokeMethod<void>(method, arguments);
    } on PlatformException catch (error) {
      throw ShareException(error.message ?? 'Could not share content.');
    } on MissingPluginException {
      throw const ShareException('Sharing is not available on this device.');
    }
  }
}
