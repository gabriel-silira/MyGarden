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

typedef AutomaticProfile = ({
  double minimum,
  double target,
  int pulseMs,
  int restMinutes,
});

String formatMoisture(double percent) => percent == percent.roundToDouble()
    ? percent.toInt().toString()
    : percent.toString().replaceAll('.', ',');

String formatPulse(int ms) => (ms / 1000)
    .toStringAsFixed(3)
    .replaceFirst(RegExp(r'\.?0+$'), '')
    .replaceAll('.', ',');

typedef IrrigationIntervals = ({
  AutomaticProfile? automatic,
  int automaticMinutes,
  int manualCooldownSeconds,
});

IrrigationIntervals? parseIntervals(Object? data) {
  if (data is! Map<String, dynamic>) return null;
  final minutes = data['automaticMinutes'];
  final seconds = data['manualCooldownSeconds'];
  if (minutes is! int ||
      minutes < 1 ||
      minutes > 1440 ||
      seconds is! int ||
      seconds < 5 ||
      seconds > 300 ||
      seconds % 5 != 0) {
    return null;
  }
  AutomaticProfile? profile;
  if ([
    'minimumMoisture',
    'targetMoisture',
    'automaticPulseMs',
    'automaticRestMinutes',
  ].any(data.containsKey)) {
    final minimum = data['minimumMoisture'];
    final target = data['targetMoisture'];
    final pulse = data['automaticPulseMs'];
    final rest = data['automaticRestMinutes'];
    if (minimum is! num ||
        target is! num ||
        !minimum.isFinite ||
        !target.isFinite ||
        minimum < 0 ||
        minimum >= target ||
        target > 100 ||
        pulse is! int ||
        pulse < 100 ||
        pulse > 30000 ||
        rest is! int ||
        rest < 1 ||
        rest > 1440) {
      return null;
    }
    profile = (
      minimum: minimum.toDouble(),
      target: target.toDouble(),
      pulseMs: pulse,
      restMinutes: rest,
    );
  }
  return (
    automaticMinutes: minutes,
    manualCooldownSeconds: seconds,
    automatic: profile,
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
    this.intervals,
    this.manualAvailable = false,
    this.remainingMs = 0,
    this.maxManualSeconds = 5,
    this.lastManualSeconds = 5,
    this.budgetRemainingMs,
  });
  final IrrigationIntervals? intervals;
  final bool manualAvailable;
  final int remainingMs, maxManualSeconds, lastManualSeconds;
  final int? budgetRemainingMs;
  bool canWater(int seconds) =>
      manualAvailable &&
      !running &&
      sampleValid &&
      calibrated &&
      moisture != null &&
      cooldownMs == 0 &&
      seconds >= 1 &&
      seconds <= maxManualSeconds &&
      (budgetRemainingMs == null || budgetRemainingMs! >= seconds * 1000);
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
      intervals: parseIntervals(json['irrigationSettings']),
      lastManualSeconds:
          ((json['irrigationSettings']?['lastManualSeconds'] as int?) ?? 5)
              .clamp(1, 10),
      manualAvailable:
          pump['state'] == 'idle' &&
          pump['hardwareEnabled'] != false &&
          (pump['manualAvailable'] == true ||
              (!pump.containsKey('manualAvailable') &&
                  !json.containsKey('irrigationSettings'))),
      remainingMs:
          (pump['remainingMs'] as int?) ??
          (((json['command']?['requestedDurationMs'] as int?) ?? 0) -
                  ((json['command']?['actualDurationMs'] as int?) ?? 0))
              .clamp(0, 30000),
      maxManualSeconds: (((pump['maxManualPulseMs'] as int?) ?? 5000) ~/ 1000)
          .clamp(1, 10),
      budgetRemainingMs:
          pump['budgetLimitMs'] is int && pump['budgetUsedMs'] is int
          ? (pump['budgetLimitMs'] as int) - (pump['budgetUsedMs'] as int)
          : null,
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
  bool _stopping = false;
  bool get canStop =>
      snapshot != null && !_stopping && (!controlling || snapshot!.running);
  Timer? _timer;
  int _revision = 0;
  bool _disposed = false;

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
          'automatic_profile_busy' =>
            'Aguarde o fim do pulso para alterar a rega automática.',
          'automatic_rest_locked' => 'Aguarde o fim do descanso automático atual para reduzir sua duração.',
          'invalid_automatic_profile' =>
            'Confira os limites de umidade e os tempos da rega automática.',
          'cooldown_locked' =>
            'Aguarde o descanso atual terminar para reduzir a espera.',
          'settings_save_failed' || 'settings_storage_unavailable' =>
            'O ESP32 não confirmou a gravação na memória.',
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
    if (controlling) {
      throw const GardenException('busy', 'Aguarde a operação em andamento.');
    }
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
    ++_revision;
    controlling = true;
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
    } finally {
      controlling = false;
      loading = false;
      _startPolling();
      notifyListeners();
    }
  }

  Future<void> disconnect() async {
    if (controlling) {
      throw const GardenException('busy', 'Aguarde o comando em andamento.');
    }
    ++_revision;
    loading = false;
    _timer?.cancel();
    await _preferences.remove(_storageKey);
    link = null;
    snapshot = null;
    error = null;
    notifyListeners();
  }

  void _startPolling() {
    _timer?.cancel();
    if (_disposed || link == null) return;
    final active = snapshot?.running == true || (snapshot?.cooldownMs ?? 0) > 0;
    _timer = Timer(
      active ? const Duration(milliseconds: 500) : const Duration(seconds: 5),
      () => unawaited(refresh()),
    );
  }

  Future<void> refresh() async {
    final target = link;
    if (target == null || loading || controlling || _disposed) return;
    final revision = _revision;
    loading = true;
    try {
      final current = await _fetch(target);
      if (revision == _revision && link == target) {
        snapshot = current;
        error = null;
      }
    } catch (e) {
      if (revision == _revision && link == target) {
        snapshot = null;
        error = e is GardenException ? e.message : 'Falha ao ler o ESP32.';
      }
    } finally {
      if (!_disposed && revision == _revision) {
        loading = false;
        _startPolling();
        notifyListeners();
      }
    }
  }

  // Only reads resume on reconnect. A failed write is never queued or replayed.
  Future<void> _command(
    Future<void> Function(DeviceLink, DeviceSnapshot) send, {
    bool stopRunning = false,
  }) async {
    final device = link;
    final state = snapshot;
    if (device == null ||
        state == null ||
        (controlling && !(stopRunning && state.running)) ||
        _disposed) {
      throw const GardenException('unavailable', 'O ESP32 está indisponível.');
    }
    final revision = ++_revision;
    loading = false;
    _timer?.cancel();
    controlling = true;
    error = null;
    notifyListeners();
    try {
      await send(device, state);
      final current = await _fetch(device);
      if (current.bootId != state.bootId) {
        throw const GardenException(
          'boot_changed',
          'O ESP32 reiniciou durante o comando.',
        );
      }
      if (revision == _revision) snapshot = current;
    } catch (e) {
      if (revision == _revision) {
        snapshot = null;
        error = e is GardenException
            ? e.message
            : 'O ESP32 não confirmou a operação.';
      }
      rethrow;
    } finally {
      if (!_disposed && revision == _revision) {
        controlling = false;
        _startPolling();
        notifyListeners();
      }
    }
  }

  Map<String, String> _identity(DeviceSnapshot state) => {
    'bootId': state.bootId,
    'plantId': state.plantId,
  };

  Future<void> water({required int seconds, required double target}) =>
      _command((device, state) async {
        if (!state.canWater(seconds)) {
          throw const GardenException(
            'not_ready',
            'Aguarde a liberação da rega pelo ESP32.',
          );
        }
        final before = await _fetch(device);
        if (before.bootId != state.bootId ||
            !before.canWater(seconds) ||
            before.lastSequence >= 0xffffffff) {
          throw const GardenException(
            'not_ready',
            'Atualize o estado antes de regar.',
          );
        }
        final identity = _identity(before);
        await _send(device, 'POST', 'arm', body: identity);
        final sequence = before.lastSequence + 1;
        final ack = await _send(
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
        if (ack['bootId'] != before.bootId ||
            ack['deviceId'] != device.deviceId ||
            ack['plantId'] != device.plantId ||
            ack['command']?['sequence'] != sequence ||
            ack['command']?['requestedDurationMs'] != seconds * 1000) {
          throw const GardenException(
            'unknown',
            'Acionamento não confirmado pelo ESP32.',
          );
        }
      });

  Future<void> stop() async {
    if (!canStop) return;
    _stopping = true;
    try {
      await _command((device, state) async {
        await _send(device, 'POST', 'irrigation/stop', body: _identity(state));
      }, stopRunning: true);
    } on Exception {
      // The device panel displays the communication error and polls status.
    } finally {
      _stopping = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> saveIntervals(IrrigationIntervals values) =>
      _command((device, state) async {
        final ack = await _send(
          device,
          'PUT',
          'irrigation/settings',
          body: {
            ..._identity(state),
            if (values.automatic case final profile?) ...{
              'minimumMoisture': profile.minimum,
              'targetMoisture': profile.target,
              'automaticPulseMs': profile.pulseMs,
              'automaticRestMinutes': profile.restMinutes,
            },
            'automaticMinutes': values.automaticMinutes,
            'manualCooldownSeconds': values.manualCooldownSeconds,
          },
        );
        if (ack['deviceId'] != device.deviceId ||
            ack['bootId'] != state.bootId ||
            ack['plantId'] != state.plantId ||
            parseIntervals(ack['irrigationSettings']) != values) {
          throw const GardenException(
            'unknown',
            'Gravação não confirmada pelo ESP32.',
          );
        }
      });

  Future<void> setAutonomy(bool enabled) async {
    try {
      await _command((device, state) async {
        await _send(
          device,
          'POST',
          'autonomy',
          body: {..._identity(state), 'enabled': enabled},
        );
      });
    } on Exception {
      // The device panel displays the error.
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _disposed = true;
    _client.close();
    super.dispose();
  }
}
