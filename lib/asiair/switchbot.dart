// "Sensore Tamb": sceglie il termometro SwitchBot che la Raspberry usa per la temperatura ambiente.
// La Raspberry ascolta i termometri SwitchBot via Bluetooth una volta al minuto; se quello scelto
// non si sente usa il BMP280 del case. Qui si vede l'elenco dei termometri visti e si sceglie:
// uno preciso (per MAC), "automatico" (il più vicino) oppure "spento" (solo BMP280).

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import 'asiair_ble.dart';
import 'asiair_protocol.dart';

class AsiairSwitchbotPage extends StatefulWidget {
  const AsiairSwitchbotPage({super.key, required this.ble});

  final AsiairBle ble;

  @override
  State<AsiairSwitchbotPage> createState() => _AsiairSwitchbotPageState();
}

class _AsiairSwitchbotPageState extends State<AsiairSwitchbotPage> {
  Timer? _poll;
  String? _pending; // valore inviato, in attesa della conferma della Raspberry

  AsiairBle get ble => widget.ble;

  @override
  void initState() {
    super.initState();
    ble.switchbot.addListener(_onSb);
    if (ble.connected.value) ble.sbRefresh();
    // La Raspberry aggiorna l'elenco a ogni campione (circa un minuto): lo rileggo ogni 10 s.
    _poll = Timer.periodic(const Duration(seconds: 10), (_) {
      if (ble.connected.value) ble.sbRefresh();
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    ble.switchbot.removeListener(_onSb);
    super.dispose();
  }

  void _onSb() {
    final AsiairSwitchbot? sb = ble.switchbot.value;
    if (sb == null || !mounted) return;
    final String? note = sb.note;
    if (_pending != null && note != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(note)));
      _pending = null;
    }
    setState(() {});
  }

  Future<void> _set(String value) async {
    if (!ble.connected.value) return;
    setState(() => _pending = value);
    await ble.sbSet(value);
  }

  Future<void> _scan() async {
    if (!ble.connected.value) return;
    await ble.sbScan();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('La Raspberry cerca i termometri entro un minuto')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final AsiairSwitchbot? sb = ble.switchbot.value;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Sensore della Tamb'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Cerca termometri',
            onPressed: ble.connected.value ? _scan : null,
            icon: const Icon(Icons.bluetooth_searching),
          ),
        ],
      ),
      body: SafeArea(
        child: ValueListenableBuilder<bool>(
          valueListenable: ble.connected,
          builder: (BuildContext context, bool on, Widget? _) {
            if (!on) {
              return const Center(
                child: Text('Collega la Raspberry per scegliere il sensore.', style: TextStyle(color: AppColors.muted)),
              );
            }
            if (sb == null) {
              return const Center(child: CircularProgressIndicator());
            }
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: <Widget>[
                _current(sb),
                const SizedBox(height: 16),
                const Text('Scelta', style: TextStyle(color: AppColors.muted, fontSize: 13)),
                const SizedBox(height: 4),
                _choice(
                  sb,
                  value: 'auto',
                  title: 'Automatico',
                  subtitle: 'Il termometro SwitchBot con il segnale più forte',
                ),
                _choice(
                  sb,
                  value: 'off',
                  title: 'Solo BMP280',
                  subtitle: 'Niente Bluetooth: usa il sensore nel case',
                ),
                const SizedBox(height: 16),
                Row(
                  children: <Widget>[
                    const Expanded(
                      child: Text('Termometri visti', style: TextStyle(color: AppColors.muted, fontSize: 13)),
                    ),
                    TextButton.icon(
                      onPressed: _scan,
                      icon: const Icon(Icons.refresh, size: 16),
                      label: const Text('Cerca'),
                    ),
                  ],
                ),
                if (sb.devices.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      sb.isOff
                          ? 'Con "Solo BMP280" la Raspberry non ascolta il Bluetooth: tocca Cerca per una scansione.'
                          : 'Nessun termometro SwitchBot sentito negli ultimi 10 minuti. '
                              "Avvicinalo alla Raspberry e aspetta un minuto.",
                      style: const TextStyle(color: AppColors.muted),
                    ),
                  ),
                for (final AsiairSbDevice d in sb.devices) _device(sb, d),
                const SizedBox(height: 16),
                const Text(
                  'Scegli un termometro preciso se ce ne sono altri nei paraggi: in automatico la Raspberry '
                  'prende quello col segnale più forte. Se il termometro scelto non si sente, per quel minuto '
                  'la Tamb arriva dal BMP280.',
                  style: TextStyle(color: AppColors.muted, fontSize: 12.5),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _current(AsiairSwitchbot sb) {
    final (String text, Color color) = switch (sb.source) {
      'S' => (
          'Ora: SwitchBot ${sb.sourceMac ?? ''}${sb.sourceBatt != null ? ' · batteria ${sb.sourceBatt}%' : ''}',
          AppColors.q5
        ),
      'B' => ('Ora: BMP280 (ripiego)', AppColors.amber),
      _ => ('Ora: nessun campione da questo avvio', AppColors.muted),
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Text(text, style: TextStyle(color: color, fontSize: 15)),
      ),
    );
  }

  bool _selected(AsiairSwitchbot sb, String value) => (_pending ?? sb.mode) == value;

  Widget _choice(AsiairSwitchbot sb, {required String value, required String title, required String subtitle}) {
    final bool sel = _selected(sb, value);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(sel ? Icons.radio_button_checked : Icons.radio_button_unchecked,
          color: sel ? AppColors.accent : AppColors.muted),
      title: Text(title),
      subtitle: Text(subtitle, style: const TextStyle(color: AppColors.muted)),
      onTap: sel ? null : () => _set(value),
    );
  }

  Widget _device(AsiairSwitchbot sb, AsiairSbDevice d) {
    final bool sel = _selected(sb, d.mac);
    final List<String> info = <String>[
      if (d.temp != null) '${d.temp!.toStringAsFixed(1)} °C',
      if (d.hum != null) '${d.hum}%',
      if (d.batt != null) 'batteria ${d.batt}%',
      if (d.rssi != null) '${d.rssi} dBm',
      if (d.ageS != null) d.ageS! < 90 ? 'adesso' : '${(d.ageS! / 60).round()} min fa',
    ];
    return Card(
      child: ListTile(
        leading: Icon(sel ? Icons.radio_button_checked : Icons.radio_button_unchecked,
            color: sel ? AppColors.accent : AppColors.muted),
        title: Text('${d.model ?? 'SwitchBot'}  ·  ${d.mac}', style: kMono.copyWith(fontSize: 14)),
        subtitle: Text(info.join('  ·  '), style: const TextStyle(color: AppColors.muted)),
        trailing: (d.batt != null && d.batt! < 20) ? const Icon(Icons.battery_alert, color: AppColors.amber) : null,
        onTap: sel ? null : () => _set(d.mac),
      ),
    );
  }
}
