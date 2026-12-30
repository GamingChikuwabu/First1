import 'package:first1/features/store/data/device_repository.dart';
import 'package:first1/features/store/data/device_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final device = DeviceRepository();
  tearDown(
    () => messenger.setMockMethodCallHandler(DeviceService.channel, null),
  );
  test(
    'channel calls use the documented arguments and preserve the native fix',
    () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(DeviceService.channel, (call) async {
        calls.add(call);
        return switch (call.method) {
          'permission' || 'requestPermission' => 'fine',
          'serviceEnabled' || 'openSettings' => true,
          'cancel' => null,
          'openUrl' => 'noHandler',
          'locate' => {
            'lat': 35.0,
            'lon': 139.0,
            'accuracyM': 20.0,
            'elapsedRealtimeNanos': 123,
          },
          _ => throw MissingPluginException(),
        };
      });
      expect(await device.permission(), 'fine');
      await device.permission(request: true);
      expect(await device.enabled(), isTrue);
      final fix = await device.locate(2);
      expect(fix.fix, (lat: 35.0, lon: 139.0, accuracy: 20.0));
      expect(calls.last.arguments, {'generation': 2});
      await device.cancel(2);
      expect(calls.last.arguments, {'generation': 2});
      await device.settings('location');
      expect(calls.last.arguments, {'target': 'location'});
      expect(
        await device.open('https://www.instagram.com/p/example/'),
        'noHandler',
      );
      expect(calls.last.arguments, {
        'url': 'https://www.instagram.com/p/example/',
      });
    },
  );
  test('missing channel and malformed coordinates fail closed', () async {
    expect(await device.permission(), 'denied');
    messenger.setMockMethodCallHandler(
      DeviceService.channel,
      (_) async => {
        'lat': double.nan,
        'lon': 1.0,
        'accuracyM': 1.0,
        'elapsedRealtimeNanos': 1,
      },
    );
    expect((await device.locate(1)).status, 'unavailable');
  });
}
