import 'package:flutter/material.dart';

import '../domain/models.dart';
import '../state/garden_controller.dart';
import 'device_panel.dart';
import 'garden_widgets.dart';

class DeviceSetup extends StatefulWidget {
  const DeviceSetup({super.key, required this.controller});
  final GardenController controller;
  @override
  State<DeviceSetup> createState() => _DeviceSetupState();
}

class _DeviceSetupState extends State<DeviceSetup> {
  late final _host = TextEditingController(
    text: widget.controller.device.link?.host ?? '192.168.1.7',
  );
  final _token = TextEditingController();
  String? _plantId;
  String? _error;
  bool _working = false;

  @override
  void initState() {
    super.initState();
    _plantId =
        widget.controller.device.link?.plantId ??
        widget.controller.selectedPlant?.id;
  }

  @override
  void dispose() {
    _host.dispose();
    _token.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final link = controller.device.link;
    final plants = controller.plants;
    final selected = plants.where((plant) => plant.id == _plantId).firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (link != null) ...[
          DevicePanel(controller: controller),
          const SizedBox(height: 16),
          Text('Vinculado: ${link.deviceId} • planta ${link.plantId}'),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: _working || controller.device.controlling
                ? null
                : () async {
                    setState(() => _working = true);
                    try {
                      await controller.disconnectDevice();
                    } finally {
                      if (mounted) setState(() => _working = false);
                    }
                  },
            child: const Text('Desvincular dispositivo'),
          ),
          const SizedBox(height: 20),
        ],
        const Notice(
          'Conecte o celular e o ESP32 à mesma rede Wi-Fi. '
          'O IP aparece no monitor do ESP32; o token é o de firmware/include/secrets.h.',
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _host,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            labelText: 'IP do ESP32',
            hintText: '192.168.1.7',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _token,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          decoration: const InputDecoration(labelText: 'Token do ESP32'),
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 280),
            child: PlantPicker(
              label: 'Planta ligada ao ESP32',
              plants: plants,
              selected: selected,
              enabled: !_working,
              onSelected: (id) => setState(() => _plantId = id),
            ),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Notice(_error!, error: true),
        ],
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _working || controller.device.controlling || selected == null
              ? null
              : () async {
                  setState(() {
                    _working = true;
                    _error = null;
                  });
                  try {
                    await controller.connectDevice(
                      host: _host.text,
                      token: _token.text,
                      plantId: selected.id,
                    );
                    _token.clear();
                  } catch (e) {
                    setState(
                      () => _error = e is GardenException
                          ? e.message
                          : 'Não foi possível conectar ao ESP32.',
                    );
                  } finally {
                    if (mounted) setState(() => _working = false);
                  }
                },
          icon: const Icon(Icons.link),
          label: Text(link == null ? 'Conectar ESP32' : 'Atualizar conexão'),
        ),
        const SizedBox(height: 12),
        const Text(
          'O token fica salvo nas preferências locais deste aparelho. '
          'Use apenas sua rede Wi-Fi de confiança.',
        ),
      ],
    );
  }
}
