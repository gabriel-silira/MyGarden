import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/models.dart';

class DeviceLink {
  const DeviceLink({
    required this.host,
    required this.token,
    required this.plantId,
    required this.deviceId,
  });
  final String host, token, plantId, deviceId;
  Map<String, String> toJson() => {
    'host': host,
    'token': token,
    'plantId': plantId,
    'deviceId': deviceId,
  };
  factory DeviceLink.fromJson(Map<String, dynamic> json) => DeviceLink(
    host: json['host'] as String,
    token: json['token'] as String,
    plantId: json['plantId'] as String,
    deviceId: json['deviceId'] as String,
  );
}

class DeviceSnapshot {
  const DeviceSnapshot({
    required this.bootId,
    required this.deviceId,
    required this.plantId,
    required this.moisture,
    required this.sampleValid,
    required this.calibrated,
    required this.sampledAt,
    required this.running,
    required this.armed,
    required this.autonomous,
    required this.autonomyConfigurable,
    required this.lastSequence,
    required this.cooldownMs,
    required this.command,
    required this.event,
  });
  final String bootId, deviceId, plantId;
  final double? moisture;
  final bool sampleValid,
      calibrated,
      running,
      armed,
      autonomous,
      autonomyConfigurable;
  final DateTime? sampledAt;
  final int lastSequence, cooldownMs;
  final Map<String, dynamic>? command, event;

  factory DeviceSnapshot.fromJson(Map<String, dynamic> json) {
    final sample = json['sample'] as Map<String, dynamic>? ?? {};
    final reading = json['reading'] as Map<String, dynamic>?;
    final pump = json['pump'] as Map<String, dynamic>? ?? {};
    final capabilities = json['capabilities'] as Map<String, dynamic>? ?? {};
    return DeviceSnapshot(
      bootId: json['bootId'] as String,
      deviceId: json['deviceId'] as String,
      plantId: json['plantId'] as String,
      moisture: (reading?['moisture'] as num?)?.toDouble(),
      sampleValid: sample['valid'] == true,
      calibrated: sample['calibrated'] == true,
      sampledAt: DateTime.tryParse(reading?['timestamp'] as String? ?? ''),
      running: pump['state'] == 'running',
      armed: pump['armed'] == true,
      autonomous: capabilities['autonomousIrrigation'] == true,
      autonomyConfigurable: capabilities['autonomyConfigurable'] == true,
      lastSequence: (json['lastAcceptedSequence'] as num?)?.toInt() ?? 0,
      cooldownMs: (pump['cooldownRemainingMs'] as num?)?.toInt() ?? 0,
      command: json['command'] as Map<String, dynamic>?,
      event: json['event'] as Map<String, dynamic>?,
    );
  }

  SensorReading? readingFor(String plantId) {
    final value = moisture;
    final time = sampledAt;
    if (this.plantId != plantId ||
        value == null ||
        time == null ||
        !sampleValid ||
        !calibrated) {
      return null;
    }
    return SensorReading(
      plantId: plantId,
      deviceId: deviceId,
      moisture: value,
      timestamp: time.toLocal(),
      source: DataSource.device,
    );
  }

  IrrigationEvent? get finishedEvent {
    final data = event;
    if (data == null || command?['state'] != 'finished') return null;
    final timestamp = DateTime.tryParse(data['timestamp'] as String? ?? '');
    final duration = (data['durationMicroseconds'] as num?)?.toInt();
    if (timestamp == null || duration == null || duration < 0) return null;
    return IrrigationEvent(
      id: data['id'] as String,
      plantId: data['plantId'] as String,
      timestamp: timestamp.toLocal(),
      mode: data['mode'] == 'automatic'
          ? IrrigationMode.automatic
          : IrrigationMode.manual,
      duration: Duration(microseconds: duration),
      source: DataSource.device,
    );
  }
}

class Esp32Device extends ChangeNotifier {
  Esp32Device({http.Client? client}) : _client = client ?? http.Client();
  static const _storageKey = 'mygarden.esp32.v1';
  final http.Client _client;
  late final SharedPreferencesAsync _preferences = SharedPreferencesAsync();
  DeviceLink? link;
  DeviceSnapshot? snapshot;
  String? error;
  bool loading = false;
  bool controlling = false;
  Timer? _timer;

  bool isBoundTo(String? plantId) => link != null && link!.plantId == plantId;
  Uri _uri(DeviceLink target, String path, [Map<String, String>? query]) =>
      Uri.http(target.host, '/api/v1/$path', query);

  Future<Map<String, dynamic>> _send(
    DeviceLink target,
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
  }) async {
    final request = http.Request(method, _uri(target, path, query));
    request.headers['Authorization'] = 'Bearer ${target.token}';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    try {
      final stream = await _client
          .send(request)
          .timeout(const Duration(seconds: 5));
      final response = await http.Response.fromStream(stream)
          .timeout(const Duration(seconds: 5));
      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final detail = decoded['error'] as Map<String, dynamic>?;
        final code = detail?['code'] as String? ?? 'http_error';
        throw GardenException(code, switch (code) {
          'unauthorized' => 'Token incorreto. Confira o valor no firmware.',
          'plant_mismatch' =>
            'Esta planta não corresponde à configurada no ESP32.',
          'boot_changed' =>
            'O ESP32 reiniciou. Atualize o estado e tente novamente.',
          'cooldown' => 'A bomba está no período de descanso.',
          'budget_exceeded' => 'Limite de funcionamento por hora atingido.',
          'sensor_invalid' || 'sensor_stale' || 'not_calibrated' =>
            'Leitura do sensor indisponível. Confira a sonda.',
          'target_reached' => 'A umidade já atingiu o alvo.',
          _ => 'O ESP32 recusou a operação ($code).',
        });
      }
      return decoded;
    } on TimeoutException {
      throw const GardenException(
        'timeout',
        'Sem resposta do ESP32. Confira o estado antes de tentar novamente.',
      );
    } on FormatException {
      throw const GardenException(
        'invalid_response',
        'Resposta inválida do ESP32.',
      );
    } on http.ClientException {
      throw const GardenException(
        'offline',
        'Não foi possível alcançar o ESP32. Confira o Wi-Fi e o endereço.',
      );
    }
  }

  Future<DeviceSnapshot> _fetch(DeviceLink target) async {
    final result = DeviceSnapshot.fromJson(
      await _send(target, 'GET', 'status'),
    );
    if (result.plantId != target.plantId ||
        (target.deviceId.isNotEmpty && result.deviceId != target.deviceId)) {
      throw const GardenException(
        'identity_changed',
        'O endereço respondeu com outro dispositivo ou outra planta.',
      );
    }
    return result;
  }

  Future<void> restore() async {
    try {
      final saved = await _preferences.getString(_storageKey);
      if (saved == null) return;
      link = DeviceLink.fromJson(jsonDecode(saved) as Map<String, dynamic>);
      await refresh();
      _startPolling();
    } catch (_) {
      error = 'Conexão salva indisponível. Confira o ESP32 em Configurações.';
      notifyListeners();
    }
  }

  Future<void> connect({
    required String host,
    required String token,
    required String plantId,
  }) async {
    final cleanHost = host.trim();
    final cleanToken = token.trim();
    final parsed = Uri.tryParse('http://$cleanHost');
    if (parsed == null ||
        cleanHost.contains('/') ||
        cleanHost.contains('@') ||
        parsed.host.isEmpty ||
        parsed.port != 80 ||
        cleanToken.length < 32) {
      throw const GardenException(
        'invalid_connection',
        'Informe o IP do ESP32 e o token configurado no firmware.',
      );
    }
    loading = true;
    notifyListeners();
    try {
      final candidate = DeviceLink(
        host: cleanHost,
        token: cleanToken,
        plantId: plantId,
        deviceId: '',
      );
      final first = await _fetch(candidate);
      if (first.deviceId.isEmpty) {
        throw const FormatException('deviceId');
      }
      final confirmed = DeviceLink(
        host: cleanHost,
        token: cleanToken,
        plantId: plantId,
        deviceId: first.deviceId,
      );
      await _preferences.setString(_storageKey, jsonEncode(confirmed.toJson()));
      link = confirmed;
      snapshot = first;
      error = null;
      _startPolling();
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> disconnect() async {
    _timer?.cancel();
    await _preferences.remove(_storageKey);
    link = null;
    snapshot = null;
    error = null;
    notifyListeners();
  }

  void _startPolling() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!controlling) unawaited(refresh());
    });
  }

  Future<void> refresh() async {
    final target = link;
    if (target == null || loading || controlling) return;
    loading = true;
    try {
      snapshot = await _fetch(target);
      error = null;
    } catch (e) {
      error = e is GardenException ? e.message : 'Falha ao ler o ESP32.';
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> water({required int seconds, required double target}) async {
    final device = link;
    if (device == null || controlling || seconds < 1 || seconds > 5) return;
    controlling = true;
    error = null;
    notifyListeners();
    try {
      final before = await _fetch(device);
      if (before.moisture == null ||
          !before.sampleValid ||
          !before.calibrated ||
          before.running ||
          before.lastSequence >= 0xffffffff) {
        throw const GardenException(
          'not_ready',
          'Bomba ou leitura do sensor indisponível. Atualize e confira o estado.',
        );
      }
      final identity = {'bootId': before.bootId, 'plantId': device.plantId};
      await _send(device, 'POST', 'arm', body: identity);
      final sequence = before.lastSequence + 1;
      await _send(
        device,
        'POST',
        'irrigation',
        body: {
          ...identity,
          'sequence': sequence,
          'mode': 'manual',
          'durationMs': seconds * 1000,
          'minimum': 35,
          'target': target,
        },
      );
      for (var i = 0; i < 16; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        final current = await _fetch(device);
        snapshot = current;
        notifyListeners();
        if (current.command?['sequence'] == sequence &&
            current.command?['state'] == 'finished') {
          return;
        }
      }
      throw const GardenException(
        'result_unknown',
        'O resultado não foi confirmado. Confira o estado antes de tentar novamente.',
      );
    } catch (e) {
      error = e is GardenException
          ? e.message
          : 'Não foi possível controlar o ESP32.';
      rethrow;
    } finally {
      controlling = false;
      notifyListeners();
      await refresh();
    }
  }

  Future<void> stop() async {
    final device = link;
    if (device == null) return;
    try {
      final current = await _fetch(device);
      await _send(
        device,
        'POST',
        'irrigation/stop',
        body: {'bootId': current.bootId, 'plantId': device.plantId},
      );
      snapshot = await _fetch(device);
      error = null;
    } catch (e) {
      error = e is GardenException ? e.message : 'Parada não confirmada.';
    }
    notifyListeners();
  }

  Future<void> setAutonomy(bool enabled) async {
    final device = link;
    if (device == null) return;
    try {
      final current = await _fetch(device);
      await _send(
        device,
        'POST',
        'autonomy',
        body: {
          'bootId': current.bootId,
          'plantId': device.plantId,
          'enabled': enabled,
        },
      );
      snapshot = await _fetch(device);
      error = null;
    } catch (e) {
      error = e is GardenException
          ? e.message
          : 'Não foi possível mudar a rega automática.';
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _client.close();
    super.dispose();
  }
}
