import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:mygardenapp/data/esp32_device.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('vincula identidade, envia um único pulso e usa sequência do boot', () async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    const token = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    var accepted = false;
    var irrigationPosts = 0;
    final client = MockClient((request) async {
      expect(request.headers['authorization'], 'Bearer $token');
      final path = request.url.path;
      if (path == '/api/v1/status') {
        return http.Response(jsonEncode({
          'deviceId': 'esp-test', 'plantId': 'mint', 'bootId': 'boot-test',
          'lastAcceptedSequence': accepted ? 8 : 7,
          'sample': {'valid': true, 'calibrated': true},
          'reading': {'moisture': 100, 'timestamp': '2026-11-27T20:00:00Z'},
          'pump': {'state': 'idle', 'cooldownRemainingMs': 0},
          'capabilities': {'autonomousIrrigation': true,
            'autonomyConfigurable': true},
          'command': accepted ? {'sequence': 8, 'state': 'finished',
            'mode': 'manual', 'actualDurationMs': 5000} : null,
          'event': accepted ? {'id': 'esp-test/boot-test/8',
            'plantId': 'mint', 'mode': 'manual',
            'timestamp': '2026-11-27T20:00:05Z',
            'durationMicroseconds': 5000000} : null,
        }), 200);
      }
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['bootId'], 'boot-test');
      expect(body['plantId'], 'mint');
      if (path == '/api/v1/arm') return http.Response('{}', 200);
      if (path == '/api/v1/irrigation') {
        irrigationPosts++;
        expect(body['sequence'], 8);
        expect(body['mode'], 'manual');
        expect(body['durationMs'], 5000);
        expect(body['target'], 65);
        accepted = true;
        return http.Response(jsonEncode({'deviceId': 'esp-test', 'plantId': 'mint', 'bootId': 'boot-test',
          'command': {'sequence': 8, 'requestedDurationMs': 5000}}), 202);
      }
      fail('Rota inesperada: $path');
    });
    final device = Esp32Device(client: client);
    addTearDown(device.dispose);
    await device.connect(host: '192.168.1.7', token: token, plantId: 'mint');
    expect(device.link?.deviceId, 'esp-test');
    expect(device.snapshot?.readingFor('mint')?.moisture, 100);
    expect(device.snapshot?.readingFor('other'), isNull);
    await device.water(seconds: 5, target: 65);
    expect(irrigationPosts, 1);
    expect(device.snapshot?.finishedEvent?.duration.inSeconds, 5);
  });
}
