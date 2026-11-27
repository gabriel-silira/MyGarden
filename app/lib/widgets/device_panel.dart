import 'package:flutter/material.dart';

import '../state/garden_controller.dart';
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
    final connected = device.error == null && state != null;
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
            state?.autonomous == true
                ? 'Rega automática do ESP32 ativa: abaixo de 35% por 30 s; '
                      'pulso de até 30 s, com descanso de 15 min.'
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
              onChanged: device.error != null ? null : device.setAutonomy,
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
                              content: const Text(
                                'A bomba real pode ligar por até 5 segundos.',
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
                          if (confirm != true) return;
                          final ok = await controller.waterDevice();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  ok
                                      ? 'Comando finalizado. Confira a água no vaso.'
                                      : controller.error ?? 'Não foi possível confirmar a rega.',
                                ),
                              ),
                            );
                          }
                        }
                      : null,
                  icon: const Icon(Icons.water_drop_outlined),
                  label: const Text('Regar por até 5 s'),
                ),
                OutlinedButton.icon(
                  onPressed: device.link == null ? null : device.stop,
                  icon: const Icon(Icons.stop_circle_outlined),
                  label: const Text('Parar bomba'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              state != null && state.cooldownMs > 0
                  ? 'Aguarde ${(state.cooldownMs / 1000).ceil()} s para regar novamente.'
                  : 'A pausa de 15 min vale só para a rega automática. '
                        'Parar interrompe o pulso atual.',
            ),
          ],
        ],
      ),
    );
  }
}
