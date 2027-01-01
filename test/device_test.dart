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
  test(
    'validates failure pairs and maps legacy and malformed replies',
    () async {
      Future<LocateResult> reply(Object? value) {
        messenger.setMockMethodCallHandler(
          DeviceService.channel,
          (_) async => value,
        );
        return device.locate(1);
      }

      const invalid = (
        fix: null,
        status: 'unavailable',
        reason: LocateFailureReason.invalidResponse,
      );
      for (final reason in LocateFailureReason.values) {
        final status = reason.code.startsWith('timeout_')
            ? 'timeout'
            : 'unavailable';
        expect(await reply({'status': status, 'reason': reason.code}), (
          fix: null,
          status: status,
          reason: reason,
        ));
        expect(
          await reply({
            'status': status == 'timeout' ? 'unavailable' : 'timeout',
            'reason': reason.code,
          }),
          invalid,
        );
      }
      for (final status in ['denied', 'coarse', 'cancelled', 'off']) {
        expect(await reply(status), (fix: null, status: status, reason: null));
      }
      expect(await reply('timeout'), (
        fix: null,
        status: 'timeout',
        reason: LocateFailureReason.timeoutNoFix,
      ));
      const valid = {
        'lat': 35.0,
        'lon': 139.0,
        'accuracyM': 1.0,
        'elapsedRealtimeNanos': 1,
      };
      for (final value in <Object?>[
        'unavailable',
        'unknown',
        null,
        1,
        {'status': 'timeout'},
        {'reason': 'no_provider'},
        {'status': 'timeout', 'reason': 'unknown'},
        {...valid, 'status': 'timeout'},
        {...valid, 'lat': 91.0},
        {...valid, 'lon': -181.0},
        {...valid, 'accuracyM': 0.0},
        {...valid, 'accuracyM': 20.1},
        {...valid, 'elapsedRealtimeNanos': 1.0},
        for (final key in ['lat', 'lon', 'accuracyM'])
          for (final n in [
            double.nan,
            double.infinity,
            double.negativeInfinity,
            1,
          ])
            {...valid, key: n},
      ]) {
        expect(await reply(value), invalid);
      }
      messenger.setMockMethodCallHandler(
        DeviceService.channel,
        (_) async => throw PlatformException(code: 'secret'),
      );
      expect(await device.locate(1), invalid);
      messenger.setMockMethodCallHandler(DeviceService.channel, null);
      expect(await device.locate(1), invalid);
    },
  );
}
