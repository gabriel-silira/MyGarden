import 'package:flutter/material.dart';

import '../state/garden_controller.dart';
import '../data/esp32_device.dart';
import 'garden_widgets.dart';

class DevicePanel extends StatelessWidget {
  const DevicePanel({
    super.key,
    required this.controller,
    this.controls = false,
  });
  final GardenController controller;
  final bool controls;

  @override
  Widget build(BuildContext context) {
    final device = controller.device;
    final state = device.snapshot;
    final connected = state != null;
    final profile = state?.intervals?.automatic;
    final seconds = controller.selectedManualSeconds;
    final durationLabel = '$seconds ${seconds == 1 ? 'segundo' : 'segundos'}';
    final durationMs = state?.command?['requestedDurationMs'] as int? ?? 0;
    final remainingMs = state?.remainingMs ?? 0;
    final sliderEnabled = connected && !state.running && !device.controlling;
    return Surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.sensors, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'ESP32 • ${connected ? 'conectado' : 'sem conexão'}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                tooltip: 'Atualizar ESP32',
                onPressed: device.loading ? null : device.refresh,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          if (device.error != null) ...[
            const SizedBox(height: 10),
            Notice(device.error!, error: true),
          ],
          const SizedBox(height: 12),
          Text(
            state?.moisture == null || !connected
                ? 'Umidade: indisponível'
                : 'Umidade real: ${state.moisture!.round()}%',
          ),
          const SizedBox(height: 5),
          Text(
            !connected
                ? 'Estado da bomba: não confirmado'
                : state.running
                ? 'Bomba: ligada'
                : 'Bomba: parada',
          ),
          const SizedBox(height: 5),
          Text(
            !connected
                ? 'Rega automática: estado não confirmado.'
                : state.autonomous
                ? profile == null
                      ? 'Rega automática do ESP32 ativa.'
                      : 'Rega automática: abaixo de ${formatMoisture(profile.minimum)}% por 30 s, até ${formatMoisture(profile.target)}%. '
                            'Pulso de até ${formatPulse(profile.pulseMs)} s e descanso de ${profile.restMinutes} min.'
                : 'Rega automática do ESP32 desativada.',
          ),
          if (controls && state?.autonomyConfigurable == true) ...[
            const SizedBox(height: 8),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('Rega automática'),
              subtitle: const Text(
                'O ESP32 guarda esta escolha e continua '
                'regando mesmo com o app fechado.',
              ),
              value: state!.autonomous,
              onChanged: device.controlling ? null : device.setAutonomy,
            ),
          ],
          if (state?.command != null) ...[
            const SizedBox(height: 8),
            Text(
              'Último comando: ${state!.command!['mode'] == 'automatic' ? 'automático' : 'manual'} '
              '• ${state.command!['state'] == 'running' ? 'em andamento' : 'finalizado'} '
              '• ${state.command!['actualDurationMs'] ?? 0} ms',
            ),
          ],
          if (controls) ...[
            const SizedBox(height: 16),
            Text(
              'Duração manual: $durationLabel',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Slider(
              value: seconds.toDouble(),
              min: 1,
              max: (state?.maxManualSeconds ?? 10).toDouble(),
              divisions: ((state?.maxManualSeconds ?? 10) - 1).clamp(1, 9),
              label: durationLabel,
              onChanged: sliderEnabled
                  ? (value) => controller.selectManualSeconds(value.round())
                  : null,
              onChangeEnd: sliderEnabled
                  ? (_) => controller.saveManualDuration()
                  : null,
            ),
            if (state?.running == true && durationMs > 0) ...[
              Text('Tempo restante: ${(remainingMs / 1000).ceil()} s'),
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: (1 - remainingMs / durationMs).clamp(0.0, 1.0),
                semanticsLabel: 'Progresso da irrigação',
              ),
              const SizedBox(height: 16),
            ],
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: controller.canIrrigate
                      ? () async {
                          final confirm = await showDialog<bool>(
                            context: context,
                            builder: (context) => AlertDialog(
                              title: const Text('Regar agora?'),
                              content: Text(
                                'A bomba real pode ligar por até $durationLabel.',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () =>
                                      Navigator.pop(context, false),
                                  child: const Text('Cancelar'),
                                ),
                                FilledButton(
                                  onPressed: () => Navigator.pop(context, true),
                                  child: const Text('Regar'),
                                ),
                              ],
                            ),
                          );
                          if (confirm != true ||
                              !context.mounted ||
                              controller.device.snapshot?.bootId !=
                                  state?.bootId ||
                              controller.device.snapshot?.deviceId !=
                                  state?.deviceId ||
                              controller.selectedManualSeconds != seconds) {
                            return;
                          }
                          final ok = await controller.waterDevice();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  ok
                                      ? 'Comando de rega confirmado pelo ESP32.'
                                      : controller.error ?? 'Não foi possível confirmar a rega.',
                                ),
                              ),
                            );
                          }
                        }
                      : null,
                  icon: const Icon(Icons.water_drop_outlined),
                  label: Text('Regar por $durationLabel'),
                ),
                OutlinedButton.icon(
                  onPressed: device.canStop ? device.stop : null,
                  icon: const Icon(Icons.stop_circle_outlined),
                  label: const Text('Parar irrigação'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (connected && state.cooldownMs > 0)
              Text(
                'Aguarde ${(state.cooldownMs / 1000).ceil()} s para regar novamente.',
              ),
            if (controller.storageWarning != null)
              Notice(controller.storageWarning!, error: true),
          ],
        ],
      ),
    );
  }
}
