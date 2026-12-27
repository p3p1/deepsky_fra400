// Striscia in basso con la posizione rilevata e la stima del cielo; toccandola
// si apre il pannello con i dettagli.

import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../models.dart';
import '../settings.dart';
import '../sky_estimate.dart';
import '../theme.dart';

String fmtLatLon(double lat, double lon, [int decimals = 2]) =>
    '${fmt(lat.abs(), decimals)}° ${lat >= 0 ? 'N' : 'S'} · ${fmt(lon.abs(), decimals)}° ${lon >= 0 ? 'E' : 'O'}';

Color bortleColor(int b) => const <Color>[
      Color(0xFF0B2A2E),
      Color(0xFF0F3A3A),
      Color(0xFF1F4A35),
      Color(0xFF3A5A26),
      Color(0xFF6A6A1E),
      Color(0xFF8A5A1A),
      Color(0xFFB0702A),
      Color(0xFFA04A3A),
      Color(0xFFB0607A),
    ][(b - 1).clamp(0, 8)];

class PositionBar extends StatelessWidget {
  const PositionBar({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    final AppState st = state;
    final bool forced = st.settings.forceHome;
    if (!forced && !st.settings.locateAtStart && st.fixLat == null) return const SizedBox.shrink();
    final double? pLat = forced ? st.settings.homeLat : st.fixLat;
    final double? pLon = forced ? st.settings.homeLon : st.fixLon;
    final SkyEstimate? e = forced ? st.homeEstimate : st.fixEstimate;
    final String? place = forced ? '${st.settings.homeName} · impostata' : e?.place;
    final String line1 = pLat != null
        ? (place ?? fmtLatLon(pLat, pLon!))
        : st.locating
            ? 'Cerco la posizione…'
            : 'Posizione non rilevata';
    final String? coords = pLat != null && place != null ? fmtLatLon(pLat, pLon!) : null;
    final String line2 = pLat != null
        ? (e != null ? 'Stima: ${e.label} · Bortle ${e.bortle} circa' : 'Stima del cielo non disponibile')
        : (st.fixError != null ? '${st.fixError}: tocca per riprovare' : 'Tocca per riprovare');
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => pLat == null ? st.locateNow() : showPositionSheet(context, st),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: <Widget>[
                Container(
                  width: 36,
                  height: 36,
                  decoration: const BoxDecoration(color: AppColors.chip, shape: BoxShape.circle),
                  child: st.locating && !forced
                      ? const Padding(padding: EdgeInsets.all(9), child: CircularProgressIndicator(strokeWidth: 2))
                      : Icon(forced ? Icons.location_city : Icons.place_outlined, size: 20, color: AppColors.chipInk),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        line1,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: place != null ? const TextStyle(fontSize: 14, fontWeight: FontWeight.w500) : kMono.copyWith(fontSize: 13),
                      ),
                      if (coords != null)
                        Text(
                          '$coords${!forced && st.fixAccuracy != null ? '  ±${st.fixAccuracy!.round()} m' : ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: kMono.copyWith(fontSize: 11.5, color: AppColors.muted),
                        ),
                      Text(
                        line2,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, color: e != null && e.urban ? AppColors.amber : AppColors.muted),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: AppColors.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showPositionSheet(BuildContext context, AppState st) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (BuildContext context) => ListenableBuilder(
      listenable: st,
      builder: (BuildContext context, Widget? _) {
        final bool forced = st.settings.forceHome;
        final double? pLat = forced ? st.settings.homeLat : st.fixLat;
        final double? pLon = forced ? st.settings.homeLon : st.fixLon;
        final SkyEstimate? e = forced ? st.homeEstimate : st.fixEstimate;
        Widget tile(String title, List<String> lines) => Expanded(
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: AppColors.surfaceHigh, borderRadius: BorderRadius.circular(12)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(title, style: const TextStyle(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.w500)),
                    for (final String l in lines) Text(l, style: const TextStyle(fontSize: 14)),
                  ],
                ),
              ),
            );
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(forced ? 'Posizione impostata' : 'Posizione rilevata', style: const TextStyle(fontSize: 22)),
                if (forced || e?.place != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(forced ? '${st.settings.homeName} · al posto del GPS' : e!.place!,
                        style: const TextStyle(fontSize: 16, color: AppColors.accentSoft)),
                  ),
                const SizedBox(height: 12),
                if (pLat != null && pLon != null)
                  Row(
                    children: <Widget>[
                      tile('Coordinate', <String>['${fmt(pLat.abs(), 4)}° ${pLat >= 0 ? 'N' : 'S'}', '${fmt(pLon.abs(), 4)}° ${pLon >= 0 ? 'E' : 'O'}']),
                      const SizedBox(width: 8),
                      if (forced)
                        tile('Fonte', <String>['città scelta', 'nelle Impostazioni'])
                      else
                      tile('GPS', <String>[
                        if (st.fixAccuracy != null) 'precisione ±${st.fixAccuracy!.round()} m',
                        '${st.fixAltitude != null ? 'altitudine ${st.fixAltitude!.round()} m · ' : ''}${st.fixTime != null ? fmtTime(st.fixTime!.toLocal()) : ''}',
                      ]),
                    ],
                  ),
                const SizedBox(height: 16),
                if (e != null) ...<Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text.rich(TextSpan(children: <InlineSpan>[
                          const TextSpan(text: 'Stima del cielo: ', style: TextStyle(fontSize: 16)),
                          TextSpan(text: e.label, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: e.urban ? AppColors.amber : AppColors.q5)),
                        ])),
                      ),
                      Text('≈ ${fmt(e.sqm, 1)} mag/″²', style: kMono.copyWith(fontSize: 13, color: AppColors.muted)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: <Widget>[
                      for (int b = 1; b <= 9; b++)
                        Expanded(
                          child: Container(
                            height: 14,
                            margin: const EdgeInsets.symmetric(horizontal: 1.5),
                            decoration: BoxDecoration(
                              color: b == e.bortle ? AppColors.amber : bortleColor(b),
                              borderRadius: BorderRadius.circular(3),
                              border: b == e.bortle ? Border.all(color: AppColors.ink, width: 2) : null,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: <Widget>[
                      for (int b = 1; b <= 9; b++)
                        Expanded(
                          child: Text('$b',
                              textAlign: TextAlign.center,
                              style: kMono.copyWith(fontSize: 11, color: b == e.bortle ? AppColors.amber : AppColors.muted)),
                        ),
                    ],
                  ),
                  const Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: <Widget>[
                      Text('Rurale · cielo buio', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                      Text('Urbano · centro città', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text('Bortle ${e.bortle}: ${e.description}', style: const TextStyle(fontSize: 13.5, height: 1.4)),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: AppColors.surfaceHigh, borderRadius: BorderRadius.circular(12)),
                    child: const Text(
                      'Il nome della località viene dallo stesso elenco GeoNames dentro l\'app, senza servizi in rete. '
                      'Come è stimato il cielo: l\'app somma la luce delle località vicine in base a popolazione e distanza '
                      '(legge di Walker), usando l\'elenco GeoNames salvato dentro l\'app, anche senza rete. '
                      'È una stima: non vede zone industriali illuminate, colline che fanno schermo o la qualità dell\'aria.',
                      style: TextStyle(fontSize: 12.5, color: AppColors.muted, height: 1.4),
                    ),
                  ),
                ] else if (pLat != null)
                  const Text('La stima del cielo non è disponibile in questa versione dell\'app.', style: TextStyle(color: AppColors.muted)),
                const SizedBox(height: 16),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: st.locating ? null : (forced ? st.releaseForcedHome : st.locateNow),
                        child: Text(st.locating ? 'Cerco…' : (forced ? 'Torna al GPS' : 'Aggiorna posizione')),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton(
                        onPressed: st.fixLat == null || forced
                            ? null
                            : () {
                                st.changeSettings((AppSettings s) {
                                  s.homeLat = st.fixLat!;
                                  s.homeLon = st.fixLon!;
                                  s.homeUrban = e?.urban ?? s.homeUrban;
                                  s.mode = SiteMode.home;
                                });
                                Navigator.of(context).pop();
                                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Posizione salvata come sito urbano')));
                              },
                        child: const Text('Usa come sito urbano'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
