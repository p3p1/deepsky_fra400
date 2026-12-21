// Sezione "ASIAIR": stato della Raspberry che copia dark e bias, via Bluetooth.
// Stesso stile del resto dell'app; con lo schermo aperto del Galaxy Z Fold lo
// stato e gli avvisi stanno affiancati, con il telefono chiuso uno sotto l'altro.

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import '../widgets/app_icons.dart';
import 'asiair_ble.dart';
import 'asiair_protocol.dart';
import 'browse.dart';
import 'switchbot.dart';

/// Larghezza oltre la quale stato e avvisi stanno affiancati.
const double kAsiairTwoColumns = 600;

class AsiairPage extends StatefulWidget {
  const AsiairPage({super.key, required this.ble});

  final AsiairBle ble;

  @override
  State<AsiairPage> createState() => _AsiairPageState();
}

class _AsiairPageState extends State<AsiairPage> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // Aggiorna "N s fa" ogni secondo.
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  AsiairBle get ble => widget.ble;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: AnimatedBuilder(
          animation: Listenable.merge(<Listenable>[ble.connected, ble.searching, ble.status, ble.snapshot, ble.updatedAt, ble.events]),
          builder: (BuildContext context, Widget? _) {
            return LayoutBuilder(builder: (BuildContext context, BoxConstraints box) {
              final bool wide = box.maxWidth >= kAsiairTwoColumns;
              final Widget left = _StatusColumn(ble: ble);
              final Widget right = _EventsCard(ble: ble);
              if (wide) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(flex: 5, child: SingleChildScrollView(child: left)),
                      const SizedBox(width: 16),
                      Expanded(flex: 4, child: right),
                    ],
                  ),
                );
              }
              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[left, const SizedBox(height: 12), SizedBox(height: 360, child: right)],
                ),
              );
            });
          },
        ),
      ),
    );
  }
}

String _ago(int seconds) {
  if (seconds < 0) seconds = 0;
  if (seconds < 90) return '$seconds s fa';
  if (seconds < 5400) return '${(seconds / 60).round()} min fa';
  return '${(seconds / 3600).toStringAsFixed(1)} h fa';
}

String _hms(DateTime t) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
}

class _StatusColumn extends StatelessWidget {
  const _StatusColumn({required this.ble});

  final AsiairBle ble;

  @override
  Widget build(BuildContext context) {
    final AsiairStatus? s = ble.snapshot.value;
    final DateTime? upd = ble.updatedAt.value;
    final int age = upd == null ? 0 : DateTime.now().difference(upd).inSeconds;
    // La Pi manda lo stato ogni 15 s: oltre 60 s il dato non è più "vivo".
    final bool oldData = ble.connected.value && upd != null && age > 60;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _header(context),
        const SizedBox(height: 12),
        _connectionCard(context),
        const SizedBox(height: 12),
        if (s == null)
          _Card(
            child: Text(
              ble.connected.value ? 'Aspetto lo stato dalla Raspberry…' : 'Collega la Raspberry per vedere lo stato.',
              style: const TextStyle(color: AppColors.muted),
            ),
          )
        else ...<Widget>[
          if (oldData)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text('Ultimo aggiornamento ${_ago(age)}', style: const TextStyle(color: AppColors.amber, fontSize: 12.5)),
            ),
          _asiairCard(s),
          const SizedBox(height: 12),
          _netCard(s),
          const SizedBox(height: 12),
          _tambCard(context, s),
          const SizedBox(height: 12),
          _filesCard(s),
          const SizedBox(height: 12),
          _healthCard(s),
        ],
      ],
    );
  }

  Widget _header(BuildContext context) => Row(
        children: <Widget>[
          const AppIcon('asiair', size: 30, color: AppColors.accent),
          const SizedBox(width: 12),
          const Expanded(
            child: Text('ASIAIR · Raspberry',
                style: TextStyle(color: AppColors.ink, fontSize: 22, fontWeight: FontWeight.bold)),
          ),
          if (ble.hasKnownDevice)
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert, size: 20, color: AppColors.muted),
              color: AppColors.surface,
              onSelected: (String v) async {
                if (v != 'forget') return;
                final bool? ok = await showDialog<bool>(
                  context: context,
                  builder: (BuildContext ctx) => AlertDialog(
                    title: const Text('Dimentica dispositivo', style: TextStyle(color: AppColors.ink)),
                    content: const Text('La prossima volta dovrai cercarlo di nuovo.', style: TextStyle(color: AppColors.muted)),
                    actions: <Widget>[
                      TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Dimentica', style: TextStyle(color: AppColors.q2)),
                      ),
                    ],
                  ),
                );
                if (ok == true) await ble.forget();
              },
              itemBuilder: (BuildContext _) => <PopupMenuEntry<String>>[
                const PopupMenuItem<String>(
                  value: 'forget',
                  child: Text('Dimentica dispositivo', style: TextStyle(color: AppColors.muted)),
                ),
              ],
            ),
        ],
      );

  Widget _connectionCard(BuildContext context) {
    final bool on = ble.connected.value;
    return _Card(
      child: Column(children: <Widget>[
      Row(
        children: <Widget>[
          _Dot(color: on ? AppColors.q5 : (ble.searching.value ? AppColors.amber : AppColors.q0)),
          const SizedBox(width: 12),
          Expanded(child: Text(ble.status.value, style: const TextStyle(color: AppColors.ink, fontSize: 15))),
          const SizedBox(width: 8),
          if (on)
            TextButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (BuildContext _) => AsiairBrowsePage(ble: ble)),
              ),
              icon: const Icon(Icons.folder_open, size: 16),
              label: const Text('Sfoglia'),
            ),
          if (on)
            TextButton.icon(
              onPressed: ble.disconnect,
              icon: const Icon(Icons.bluetooth_disabled, size: 16),
              label: const Text('Disconnetti'),
              style: TextButton.styleFrom(foregroundColor: AppColors.outline),
            )
          else if (ble.searching.value)
            const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
          else
            FilledButton.icon(
              onPressed: ble.hasKnownDevice ? ble.connectNow : ble.search,
              icon: const Icon(Icons.bluetooth_searching, size: 18),
              label: Text(ble.hasKnownDevice ? 'Collega' : 'Cerca'),
            ),
        ],
      ),
      if (on) ...<Widget>[
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: <Widget>[
            TextButton.icon(
              onPressed: () => _confirmPower(context, 'reboot'),
              icon: const Icon(Icons.restart_alt, size: 16),
              label: const Text('Riavvia Raspberry'),
            ),
            TextButton.icon(
              onPressed: () => _confirmPower(context, 'shutdown'),
              icon: const Icon(Icons.power_settings_new, size: 16),
              label: const Text('Spegni'),
              style: TextButton.styleFrom(foregroundColor: AppColors.q2),
            ),
          ],
        ),
      ],
      ]),
    );
  }

  Future<void> _confirmPower(BuildContext context, String action) async {
    final bool reboot = action == 'reboot';
    final bool? yes = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(reboot ? 'Riavviare la Raspberry?' : 'Spegnere la Raspberry?'),
        content: Text(reboot
            ? 'Si riavvia in circa un minuto. La copia dei file riprende da sola; il Bluetooth si ricollega in automatico.'
            : "Si spegne e resta spenta finché non togli e ridai l'alimentazione. Nessuna copia né registrazione di Tamb finché è spenta."),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(reboot ? 'Riavvia' : 'Spegni')),
        ],
      ),
    );
    if (yes == true) await ble.power(action);
  }

  Widget _asiairCard(AsiairStatus s) {
    final (String text, Color color) = switch (s.asiairOk) {
      true => ('collegata', AppColors.q5),
      false => ('non raggiungibile', AppColors.q2),
      null => ('non ancora letta', AppColors.muted),
    };
    return _Card(
      child: Row(
        children: <Widget>[
          const Text('ASIAIR', style: TextStyle(color: AppColors.muted, fontSize: 13)),
          const Spacer(),
          _Dot(color: color),
          const SizedBox(width: 8),
          Text(text, style: TextStyle(color: color, fontSize: 16, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  /// Rete a cui è collegata la Raspberry e suo indirizzo (selezionabile, per copiarlo).
  Widget _netCard(AsiairStatus s) {
    return _Card(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(child: _Stat(label: 'Wi-Fi della Raspberry', value: s.ssid ?? 'n/d', color: AppColors.ink, size: 17)),
          Expanded(child: _Stat(label: 'Indirizzo IP', value: s.ip ?? 'n/d', color: AppColors.ink, size: 17, selectable: true)),
        ],
      ),
    );
  }

  Widget _tambCard(BuildContext context, AsiairStatus s) {
    final bool has = s.tamb != null;
    final Color c = !has ? AppColors.muted : (s.tambStale ? AppColors.amber : AppColors.ink);
    final String? src = switch (s.tambSource) {
      'S' => 'da SwitchBot${s.sensorBatt != null ? ' · batteria ${s.sensorBatt}%' : ''}',
      'B' => 'da BMP280 (ripiego)',
      _ => null,
    };
    final bool lowBatt = s.tambSource == 'S' && s.sensorBatt != null && s.sensorBatt! < 20;
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Text('Temperatura ambiente', style: TextStyle(color: AppColors.muted, fontSize: 13)),
                    const SizedBox(height: 4),
                    Text(has ? '${s.tamb!.toStringAsFixed(1)} °C' : 'n/d',
                        style: kMono.copyWith(color: c, fontSize: 34, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
              Text(
                s.tambAgeS == null ? 'nessun campione' : 'campione di ${_ago(s.tambAgeS!)}',
                style: TextStyle(color: s.tambStale ? AppColors.amber : AppColors.muted, fontSize: 12.5),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  src ?? 'sorgente non nota',
                  style: TextStyle(
                      color: lowBatt || s.tambSource == 'B' ? AppColors.amber : AppColors.muted, fontSize: 12.5),
                ),
              ),
              TextButton.icon(
                onPressed: ble.connected.value
                    ? () => Navigator.of(context).push(
                          MaterialPageRoute<void>(builder: (BuildContext _) => AsiairSwitchbotPage(ble: ble)),
                        )
                    : null,
                icon: const Icon(Icons.thermostat, size: 16),
                label: const Text('Sensore'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _filesCard(AsiairStatus s) {
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: _Stat(
                  label: s.sessionStart == null ? 'copiati (24 h)' : 'copiati dalle ${s.sessionStart}',
                  value: '${s.copied}',
                  color: AppColors.ink,
                ),
              ),
              Expanded(
                child: _Stat(label: 'senza Tamb', value: '${s.notemp}', color: s.notemp > 0 ? AppColors.amber : AppColors.ink),
              ),
            ],
          ),
          if (s.hasBatch) ...<Widget>[
            const Divider(height: 24),
            _batch(s),
          ],
          const Divider(height: 24),
          const Text('Ultimo file', style: TextStyle(color: AppColors.muted, fontSize: 13)),
          const SizedBox(height: 4),
          Text(
            s.lastFile == null ? 'nessuno' : '${s.lastTime ?? '--:--'}  ${s.lastFile}',
            style: kMono.copyWith(color: AppColors.ink, fontSize: 14),
          ),
        ],
      ),
    );
  }

  /// Avanzamento della copia: "identificati 100 · copiati 31", aggiornato a ogni file.
  Widget _batch(AsiairStatus s) {
    final bool running = s.batchRunning;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(child: _Stat(label: 'identificati da copiare', value: '${s.batchTotal}', color: AppColors.ink)),
            Expanded(
              child: _Stat(label: 'copiati', value: '${s.batchDone}', color: running ? AppColors.accent : AppColors.q5),
            ),
          ],
        ),
        const SizedBox(height: 10),
        LinearProgressIndicator(
          value: s.batchTotal == 0 ? 0 : (s.batchDone / s.batchTotal).clamp(0.0, 1.0),
          minHeight: 6,
          borderRadius: BorderRadius.circular(3),
        ),
        const SizedBox(height: 6),
        Text(
          running ? 'ne mancano ${s.batchTotal - s.batchDone}' : 'copia completata',
          style: TextStyle(color: running ? AppColors.muted : AppColors.q5, fontSize: 12.5),
        ),
      ],
    );
  }

  Widget _healthCard(AsiairStatus s) {
    final bool low = s.freeGb != null && s.freeGb! < 2;
    return _Card(
      child: Row(
        children: <Widget>[
          Expanded(child: _Stat(label: 'errori', value: '${s.errors}', color: s.errors > 0 ? AppColors.q2 : AppColors.ink)),
          Expanded(child: _Stat(label: 'rimandati', value: '${s.deferred}', color: AppColors.ink)),
          Expanded(
            child: _Stat(
              label: 'spazio libero',
              value: s.freeGb == null ? 'n/d' : '${s.freeGb!.toStringAsFixed(s.freeGb! < 10 ? 1 : 0)} GB',
              color: low ? AppColors.q2 : AppColors.ink,
            ),
          ),
        ],
      ),
    );
  }
}

class _EventsCard extends StatelessWidget {
  const _EventsCard({required this.ble});

  final AsiairBle ble;

  @override
  Widget build(BuildContext context) {
    final List<AsiairEvent> list = ble.events.value;
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Text('Avvisi', style: TextStyle(color: AppColors.ink, fontSize: 16, fontWeight: FontWeight.w600)),
              const Spacer(),
              if (list.isNotEmpty) TextButton(onPressed: ble.clearEvents, child: const Text('Svuota')),
            ],
          ),
          const Divider(height: 8),
          Expanded(
            child: list.isEmpty
                ? const Center(
                    child: Text(
                      'Nessun avviso da quando l\'app è aperta.\nI file copiati e gli errori compaiono qui.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppColors.muted, fontSize: 13),
                    ),
                  )
                : ListView.separated(
                    itemCount: list.length,
                    separatorBuilder: (BuildContext _, int __) => const Divider(height: 1),
                    itemBuilder: (BuildContext _, int i) {
                      final AsiairEvent e = list[i];
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(_hms(e.at), style: kMono.copyWith(color: AppColors.muted, fontSize: 12.5)),
                            const SizedBox(width: 10),
                            Expanded(
                              child: e.isFile
                                  ? Text(e.text, style: kMono.copyWith(color: AppColors.ink, fontSize: 12.5))
                                  : Text(e.text, style: TextStyle(color: e.important ? AppColors.amber : AppColors.ink, fontSize: 14)),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Card(child: Padding(padding: const EdgeInsets.all(16), child: child));
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, required this.color, this.size = 22, this.selectable = false});

  final String label;
  final String value;
  final Color color;
  final double size;
  final bool selectable;

  @override
  Widget build(BuildContext context) {
    final TextStyle st = kMono.copyWith(color: color, fontSize: size, fontWeight: FontWeight.w600);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(label, style: const TextStyle(color: AppColors.muted, fontSize: 13)),
        const SizedBox(height: 2),
        selectable ? SelectableText(value, style: st) : Text(value, style: st),
      ],
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) =>
      Container(width: 12, height: 12, decoration: BoxDecoration(color: color, shape: BoxShape.circle));
}
