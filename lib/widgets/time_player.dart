// Lettore del tempo accelerato: play/pausa, ora simulata, cursore sulla
// notte e velocità (1×, 60×, 600×, 3600×). Usato nella traiettoria e nella
// vista AR; il tempo è quello dell'app, quindi è lo stesso nelle due viste.

import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../models.dart';
import '../theme.dart';

const List<double> kTimeSpeeds = <double>[1, 60, 600, 3600];

String speedLabel(double s) => '${s.round()}×';

String speedPace(double s) {
  if (s <= 1) return 'tempo reale';
  final double secPerHour = 3600 / s;
  if (secPerHour >= 60) return '1 ora ogni ${(secPerHour / 60).round()} minuti';
  if (secPerHour > 1.5) return '1 ora ogni ${secPerHour.round()} secondi';
  return '1 ora al secondo';
}

class TimePlayer extends StatelessWidget {
  const TimePlayer({super.key, required this.state, required this.from, required this.to, this.translucent = false});

  final AppState state;

  /// Inizio e fine della notte mostrata: limiti del cursore.
  final DateTime from, to;

  /// Sfondo semitrasparente, per stare sopra la fotocamera.
  final bool translucent;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[state, state.clockTick]),
      builder: (BuildContext context, Widget? _) {
        final DateTime t = state.now();
        final bool sim = state.simulatingTime;
        final double total = to.difference(from).inMinutes.toDouble();
        final double pos = t.difference(from).inMinutes.clamp(0, total).toDouble();
        return Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            color: translucent ? AppColors.surface.withValues(alpha: 0.92) : AppColors.surface,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                children: <Widget>[
                  IconButton.filledTonal(
                    tooltip: state.timePlaying ? 'Pausa' : 'Avvia il tempo accelerato',
                    style: IconButton.styleFrom(
                      backgroundColor: AppColors.accentContainer,
                      foregroundColor: AppColors.accentSoft,
                      fixedSize: const Size(48, 48),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                    onPressed: () {
                      if (state.timePlaying) {
                        state.pauseTime();
                      } else {
                        // Se l'ora è fuori dalla notte mostrata si riparte dall'inizio.
                        if (t.isBefore(from) || !t.isBefore(to)) state.seekTime(from);
                        state.playTime();
                      }
                    },
                    icon: Icon(state.timePlaying ? Icons.pause : Icons.play_arrow),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(fmtTime(t), style: kMono.copyWith(fontSize: 20, color: sim ? AppColors.amber : AppColors.ink)),
                        Text(
                          sim
                              ? '${t.day} ${kMonthsShort[t.month - 1]} · ${state.timePlaying ? speedPace(state.timeSpeed) : 'in pausa'}'
                              : 'ora reale',
                          style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
                        ),
                      ],
                    ),
                  ),
                  if (sim) OutlinedButton(onPressed: state.useRealTime, child: const Text('Ora reale')),
                ],
              ),
              Slider(
                value: pos,
                max: total <= 0 ? 1 : total,
                label: fmtTime(t),
                onChanged: (double v) => state.seekTime(from.add(Duration(minutes: v.round()))),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Text(fmtTime(from), style: kMono.copyWith(fontSize: 11, color: AppColors.muted)),
                    Text(fmtTime(to), style: kMono.copyWith(fontSize: 11, color: AppColors.muted)),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              SegmentedButton<double>(
                showSelectedIcon: false,
                segments: <ButtonSegment<double>>[
                  for (final double s in kTimeSpeeds) ButtonSegment<double>(value: s, label: Text(speedLabel(s))),
                ],
                selected: <double>{state.timeSpeed},
                onSelectionChanged: (Set<double> s) => state.setTimeSpeed(s.first),
              ),
            ],
          ),
        );
      },
    );
  }
}
