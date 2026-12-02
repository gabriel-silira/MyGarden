import 'package:flutter/material.dart';

import '../data/esp32_device.dart';
import 'garden_widgets.dart';

class IrrigationSettingsPanel extends StatefulWidget {
  const IrrigationSettingsPanel({super.key, required this.device});
  final Esp32Device device;

  @override
  State<IrrigationSettingsPanel> createState() =>
      _IrrigationSettingsPanelState();
}

class _IrrigationSettingsPanelState extends State<IrrigationSettingsPanel> {
  int? _minutes, _seconds;
  RangeValues? _humidity;
  int? _pulseMs, _restMinutes;
  String? _feedback;
  bool _failed = false;
  String? _session;

  void _clearDraft() {
    _minutes = _seconds = _pulseMs = _restMinutes = null;
    _humidity = null;
  }

  void _edit({
    int? minutes,
    int? seconds,
    RangeValues? humidity,
    int? pulseMs,
    int? restMinutes,
  }) {
    setState(() {
      if (minutes != null) _minutes = minutes;
      if (seconds != null) _seconds = seconds;
      if (humidity != null) _humidity = humidity;
      if (pulseMs != null) _pulseMs = pulseMs;
      if (restMinutes != null) _restMinutes = restMinutes;
      _feedback = null;
    });
  }

  Future<void> _save(IrrigationIntervals intervals) async {
    try {
      await widget.device.saveIntervals(intervals);
      if (!mounted) return;
      setState(() {
        _clearDraft();
        _failed = widget.device.snapshot?.intervals != intervals;
        _feedback = _failed
            ? 'As configurações mudaram no ESP32. Confira os valores atuais.'
            : 'Configurações salvas no ESP32.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _failed = true;
        _feedback = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final device = widget.device;
    final state = device.snapshot;
    final saved = state?.intervals;
    final session = state == null ? null : '${state.deviceId}/${state.bootId}';
    if (session != null && session != _session) {
      _session = session;
      _clearDraft();
      _feedback = null;
    }
    if (saved == null) {
      return Notice(
        _feedback ??
            device.error ??
            (state == null
                ? 'Conecte o ESP32 em Sensores e dispositivos para consultar os intervalos.'
                : 'Intervalos indisponíveis. Confira a versão do firmware e o armazenamento do ESP32.'),
        error: _failed || device.error != null,
      );
    }
    final minutes = _minutes ?? saved.automaticMinutes;
    final seconds = _seconds ?? saved.manualCooldownSeconds;
    final savedAuto = saved.automatic;
    final AutomaticProfile? profile = savedAuto == null
        ? null
        : (
            minimum: _humidity?.start ?? savedAuto.minimum,
            target: _humidity?.end ?? savedAuto.target,
            pulseMs: _pulseMs ?? savedAuto.pulseMs,
            restMinutes: _restMinutes ?? savedAuto.restMinutes,
          );
    final draft = (
      automaticMinutes: minutes,
      manualCooldownSeconds: seconds,
      automatic: profile,
    );
    final enabled = !device.controlling;
    return Surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Avaliação automática',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const Text(
            'Ao fim do intervalo, o ESP32 verifica se a umidade exige rega.',
          ),
          const SizedBox(height: 12),
          _DurationFields(
            minutes: minutes,
            onChanged: enabled ? (v) => _edit(minutes: v) : null,
          ),
          const SizedBox(height: 24),
          if (profile != null) ...[
            Text(
              'Rega automática',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (state!.autonomyConfigurable)
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Ativar rega automática'),
                value: state.autonomous,
                onChanged: enabled ? device.setAutonomy : null,
              ),
            Text(
              'Iniciar abaixo de ${formatMoisture(profile.minimum)}% • Parar ao atingir ${formatMoisture(profile.target)}%',
            ),
            RangeSlider(
              values: RangeValues(profile.minimum, profile.target),
              min: 0,
              max: 100,
              divisions: 100,
              labels: RangeLabels(
                '${formatMoisture(profile.minimum)}%',
                '${formatMoisture(profile.target)}%',
              ),
              semanticFormatterCallback: (v) => '${v.round()} por cento',
              onChanged: enabled
                  ? (v) {
                      if (v.start < v.end) _edit(humidity: v);
                    }
                  : null,
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<int>(
              key: ValueKey('$session/${savedAuto!.pulseMs}'),
              decoration: const InputDecoration(
                labelText: 'Duração máxima de cada pulso',
              ),
              initialValue: profile.pulseMs,
              items:
                  (<int>{
                        for (int ms = 100; ms < 1000; ms += 100) ms,
                        for (int s = 1; s <= 30; s++) s * 1000,
                        savedAuto.pulseMs,
                      }.toList()..sort())
                      .map(
                        (ms) => DropdownMenuItem(
                          value: ms,
                          child: Text('${formatPulse(ms)} s'),
                        ),
                      )
                      .toList(),
              onChanged: enabled ? (ms) => _edit(pulseMs: ms) : null,
            ),
            const SizedBox(height: 16),
            Text(
              'Descanso entre pulsos',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const Text(
              'Após a bomba parar, o ESP32 aguarda este tempo antes de poder regar novamente no automático.',
            ),
            const SizedBox(height: 12),
            _DurationFields(
              minutes: profile.restMinutes,
              onChanged: enabled ? (v) => _edit(restMinutes: v) : null,
            ),
          ] else
            const Notice(
              'Atualize o ESP32 para o firmware 0.4.0 para ajustar umidade, pulso e descanso.',
            ),
          const SizedBox(height: 24),
          Text(
            'Espera entre regas manuais',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text(
            'Após a bomba parar: ${seconds ~/ 60 > 0 ? "${seconds ~/ 60} min " : ""}${seconds % 60} s',
          ),
          Slider(
            min: 5,
            max: 300,
            divisions: 59,
            value: seconds.toDouble(),
            label: '$seconds s',
            onChanged: enabled ? (v) => _edit(seconds: v.round()) : null,
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: enabled && draft != saved ? () => _save(draft) : null,
            child: const Text('Salvar configurações'),
          ),
          if (_feedback != null) ...[
            const SizedBox(height: 12),
            Notice(_feedback!, error: _failed),
          ],
        ],
      ),
    );
  }
}

class _DurationFields extends StatelessWidget {
  const _DurationFields({required this.minutes, required this.onChanged});
  final int minutes;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) {
    final hours = minutes ~/ 60;
    final remainder = minutes % 60;
    return Wrap(
      spacing: 24,
      runSpacing: 8,
      children: [
        _TimeField(
          label: 'Horas',
          value: hours,
          start: 0,
          end: 24,
          onChanged: onChanged == null
              ? null
              : (v) => onChanged!((v * 60 + remainder).clamp(1, 1440)),
        ),
        _TimeField(
          label: 'Minutos',
          value: remainder,
          start: hours == 0 ? 1 : 0,
          end: hours == 24 ? 0 : 59,
          onChanged: onChanged == null || hours == 24
              ? null
              : (v) => onChanged!(hours * 60 + v),
        ),
      ],
    );
  }
}

class _TimeField extends StatelessWidget {
  const _TimeField({
    required this.label,
    required this.value,
    required this.start,
    required this.end,
    required this.onChanged,
  });
  final String label;
  final int value, start, end;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 110,
    child: InputDecorator(
      decoration: InputDecoration(labelText: label),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          isDense: true,
          isExpanded: true,
          value: value,
          items: [
            for (var n = start; n <= end; n++)
              DropdownMenuItem(value: n, child: Text('$n')),
          ],
          onChanged: onChanged == null
              ? null
              : (n) {
                  if (n != null) onChanged!(n);
                },
        ),
      ),
    ),
  );
}
