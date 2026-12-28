import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fynora_mobile/services/share_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.fynora.mobile/share_test');
  late List<MethodCall> calls;

  setUp(() {
    calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('sends text shares over the method channel', () async {
    final service = ShareService(channel: channel, isAndroid: true);

    await service.shareTextToX('hello');
    await service.shareTextToInstagram('caption');

    expect(calls.map((call) => call.method).toList(), [
      'shareTextToX',
      'shareTextToInstagram',
    ]);
    expect(calls[0].arguments, {'text': 'hello'});
    expect(calls[1].arguments, {'text': 'caption'});
  });

  test('sends image shares with URL, caption, and API key', () async {
    final service = ShareService(channel: channel, isAndroid: true);

    await service.shareImageToX(
      imageUrl: 'http://example.test/image.png',
      caption: 'cap',
      apiKey: 'key',
    );
    await service.shareImageToInstagram(
      imageUrl: 'http://example.test/image.png',
      caption: 'cap',
      apiKey: 'key',
    );

    expect(calls[0].method, 'shareImageToX');
    expect(calls[0].arguments, {
      'imageUrl': 'http://example.test/image.png',
      'text': 'cap',
      'apiKey': 'key',
    });
    expect(calls[1].method, 'shareImageToInstagram');
    expect(calls[1].arguments, {
      'imageUrl': 'http://example.test/image.png',
      'caption': 'cap',
      'apiKey': 'key',
    });
  });

  test('translates platform errors into ShareException', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          throw PlatformException(
            code: 'APP_NOT_FOUND',
            message: 'X is not installed.',
          );
        });
    final service = ShareService(channel: channel, isAndroid: true);

    await expectLater(
      service.shareTextToX('hello'),
      throwsA(
        isA<ShareException>().having(
          (error) => error.message,
          'message',
          'X is not installed.',
        ),
      ),
    );
  });

  test('rejects sharing on non-Android platforms', () async {
    final service = ShareService(channel: channel, isAndroid: false);

    await expectLater(
      service.shareTextToX('hello'),
      throwsA(
        isA<ShareException>().having(
          (error) => error.message,
          'message',
          contains('Android'),
        ),
      ),
    );
  });
}
