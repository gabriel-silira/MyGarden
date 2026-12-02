import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mygardenapp/data/esp32_device.dart';
import 'package:mygardenapp/data/preferences_store.dart';
import 'package:mygardenapp/data/simulated_garden_repository.dart';
import 'package:mygardenapp/state/garden_controller.dart';
import 'package:mygardenapp/widgets/device_panel.dart';
import 'package:mygardenapp/widgets/irrigation_settings.dart';

class Board {
  bool online = true, running = false, available = true, badAck = false;
  String bootId = 'boot1';
  int remaining = 0, cooldown = 0, starts = 0, stops = 0, writes = 0;
  int autoMinutes = 1, manualSeconds = 60, duration = 0;
  double minimum = 35, target = 65;
  int pulseMs = 30000, restMinutes = 15;
  bool extended = true;
  Completer<void>? saveGate;

  Map<String, dynamic> get identity => {
    'bootId': bootId,
    'deviceId': 'board',
    'plantId': 'mint',
  };
  Map<String, dynamic> get intervals => {
    'automaticMinutes': autoMinutes,
    'manualCooldownSeconds': manualSeconds,
    if (extended) ...{
      'minimumMoisture': minimum,
      'targetMoisture': target,
      'automaticPulseMs': pulseMs,
      'automaticRestMinutes': restMinutes,
    },
  };
  Map<String, dynamic> get status => {
    ...identity,
    'irrigationSettings': intervals,
    'lastAcceptedSequence': starts,
    'sample': {'valid': true, 'calibrated': true},
    'reading': {'moisture': 38, 'timestamp': '2026-12-01T12:00:00Z'},
    'pump': {
      'state': running ? 'running' : 'idle',
      'manualAvailable': available,
      'remainingMs': remaining,
      'cooldownRemainingMs': cooldown,
      'maxManualPulseMs': 10000,
    },
    if (starts > 0)
      'command': {
        'sequence': starts,
        'mode': 'manual',
        'requestedDurationMs': duration,
        'state': running ? 'running' : 'finished',
      },
  };

  Future<http.Response> respond(http.Request request) async {
    if (!online) throw http.ClientException('offline');
    final path = request.url.path;
    if (path.endsWith('/status')) return http.Response(jsonEncode(status), 200);
    final body = jsonDecode(request.body);
    expect(body['bootId'], bootId);
    if (path.endsWith('/settings')) {
      writes++;
      await saveGate?.future;
      autoMinutes = body['automaticMinutes'] as int;
      manualSeconds = body['manualCooldownSeconds'] as int;
      if (body.containsKey('minimumMoisture')) {
        minimum = (body['minimumMoisture'] as num).toDouble();
        target = (body['targetMoisture'] as num).toDouble();
        pulseMs = body['automaticPulseMs'] as int;
        restMinutes = body['automaticRestMinutes'] as int;
      }
      return http.Response(
        jsonEncode({...identity, if (!badAck) 'irrigationSettings': intervals}),
        200,
      );
    }
    if (path.endsWith('/arm')) return http.Response('{}', 200);
    if (path.endsWith('/irrigation')) {
      starts++;
      running = true;
      available = false;
      duration = remaining = body['durationMs'] as int;
      return http.Response(jsonEncode(status), 202);
    }
    if (path.endsWith('/stop')) {
      stops++;
      running = false;
      remaining = 0;
      cooldown = manualSeconds * 1000;
      return http.Response(
        jsonEncode({...identity, 'pumpRunning': false}),
        200,
      );
    }
    throw StateError('Unexpected request $path');
  }

  Esp32Device device() => Esp32Device(client: MockClient(respond))
    ..link = const DeviceLink(
      host: 'board.local',
      token: 'test',
      deviceId: 'board',
      plantId: 'mint',
    )
    ..snapshot = DeviceSnapshot.fromJson(status);
}

void main() {
  test('primeiro acesso recupera a duração manual persistida na placa', () {
    final board = Board();
    final device = board.device();
    device.snapshot = DeviceSnapshot.fromJson({
      ...board.status,
      'irrigationSettings': {...board.intervals, 'lastManualSeconds': 7},
    });
    final garden = GardenController(
      device: device,
      preferencesStore: MemoryPreferencesStore(),
      repository: SimulatedGardenRepository(latency: Duration.zero),
    );
    addTearDown(garden.dispose);
    expect(garden.selectedManualSeconds, 7);
    garden.selectManualSeconds(3);
    expect(garden.selectedManualSeconds, 3);
    expect(board.writes + board.starts, 0);
  });
  test('status anterior mantém intervalos e ausência explícita de perfil', () {
    final board = Board()..extended = false;
    final legacy = DeviceSnapshot.fromJson(board.status);
    expect(legacy.intervals?.automaticMinutes, 1);
    expect(legacy.intervals?.automatic, isNull);
    expect(parseIntervals({...board.intervals, 'minimumMoisture': 42}), isNull);
  });
  for (final width in [360.0, 1280.0]) {
    testWidgets('manual confirmado, espera e reconexão em largura $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final board = Board();
      final device = board.device();
      final prefs = MemoryPreferencesStore();
      final garden = GardenController(
        device: device,
        preferencesStore: prefs,
        repository: SimulatedGardenRepository(latency: Duration.zero),
      )..initialized = true;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ListenableBuilder(
                listenable: garden,
                builder: (_, _) =>
                    DevicePanel(controller: garden, controls: true),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Regar por 5 segundos'), findsOneWidget);
      final track = tester.getRect(find.byType(Slider));
      await tester.tapAt(Offset(track.right - 24, track.center.dy));
      await tester.pumpAndSettle();
      expect(find.text('Regar por 10 segundos'), findsOneWidget);
      expect(jsonDecode(prefs.value!)['manualSeconds'], 10);
      expect(board.starts, 0);
      await tester.tap(find.text('Regar por 10 segundos'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Regar'));
      await tester.pumpAndSettle();
      expect(board.starts, 1);
      expect(board.duration, 10000);
      expect(find.text('Bomba: ligada'), findsOneWidget);
      expect(tester.widget<Slider>(find.byType(Slider)).onChanged, isNull);
      board.remaining = 6200;
      await tester.pump(const Duration(milliseconds: 550));
      await tester.pump();
      expect(find.text('Tempo restante: 7 s'), findsOneWidget);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        closeTo(0.38, 0.001),
      );
      await tester.tap(find.text('Parar irrigação'));
      await tester.pumpAndSettle();
      expect(board.stops, 1);
      expect(find.textContaining('Aguarde 60 s'), findsOneWidget);
      expect(garden.canIrrigate, isFalse);
      board.online = false;
      await device.refresh();
      await tester.pump();
      expect(find.textContaining('sem conexão'), findsOneWidget);
      expect(garden.canIrrigate, isFalse);
      board.online = true;
      board.cooldown = 0;
      await device.refresh();
      expect(garden.canIrrigate, isFalse);
      board.available = true;
      await device.refresh();
      expect(garden.canIrrigate, isTrue);
      expect(board.starts, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      garden.dispose();
    });
  }
  testWidgets('edita horas e espera, só confirma após resposta do ESP32', (
    tester,
  ) async {
    final board = Board();
    final device = board.device();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ListenableBuilder(
              listenable: device,
              builder: (_, _) => IrrigationSettingsPanel(device: device),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(DropdownButton<int>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('2').last);
    await tester.pumpAndSettle();
    final humidity = tester.widget<RangeSlider>(find.byType(RangeSlider));
    humidity.onChanged!(const RangeValues(28, 72));
    await tester.pump();
    final pulseField = find.byType(DropdownButtonFormField<int>);
    await tester.ensureVisible(pulseField);
    await tester.tap(pulseField);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('28 s').last);
    await tester.tap(find.text('28 s').last);
    await tester.pumpAndSettle();
    final rest = tester
        .widgetList<DropdownButton<int>>(find.byType(DropdownButton<int>))
        .last;
    rest.onChanged!(22);
    await tester.pump();
    await tester.ensureVisible(find.byType(Slider));
    final track = tester.getRect(find.byType(Slider));
    await tester.tapAt(Offset(track.right - 24, track.center.dy));
    await tester.pumpAndSettle();
    expect(board.writes, 0);
    board.saveGate = Completer<void>();
    await tester.ensureVisible(find.text('Salvar configurações'));
    await tester.tap(find.text('Salvar configurações'));
    await tester.pump();
    expect(find.text('Configurações salvas no ESP32.'), findsNothing);
    board.saveGate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Configurações salvas no ESP32.'), findsOneWidget);
    expect(board.writes, 1);
    expect(board.minimum, 28);
    expect(board.target, 72);
    expect(board.pulseMs, 28000);
    expect(board.restMinutes, 22);
    expect(board.autoMinutes, 121);
    expect(board.manualSeconds, 300);
    expect(board.starts, 0);
    board.bootId = 'boot2';
    board.autoMinutes = 60;
    await device.refresh();
    await tester.pump();
    expect(
      tester
          .widget<DropdownButton<int>>(find.byType(DropdownButton<int>).first)
          .value,
      1,
    );
    expect(find.text('Configurações salvas no ESP32.'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    device.dispose();
  });

  test(
    'resposta incompleta, reboot e comando concorrente não são repetidos',
    () async {
      final board = Board();
      final device = board.device();
      addTearDown(device.dispose);
      board.badAck = true;
      await expectLater(
        device.saveIntervals((
          automaticMinutes: 30,
          manualCooldownSeconds: 60,
          automatic: device.snapshot!.intervals!.automatic,
        )),
        throwsException,
      );
      expect(device.error, contains('não confirmada'));
      await device.refresh();
      final first = device.water(seconds: 1, target: 65);
      await expectLater(device.water(seconds: 5, target: 65), throwsException);
      await first;
      expect(board.starts, 1);
      board.bootId = 'new';
      await expectLater(device.water(seconds: 5, target: 65), throwsException);
      await device.refresh();
      expect(board.starts, 1);
      expect(board.writes, 1);
    },
  );
}
