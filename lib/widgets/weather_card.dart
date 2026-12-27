// Meteo astronomico della notte, in stile Clear Outside: una griglia ora per
// ora con giudizio, buio astronomico, nuvole (totali, basse, medie, alte),
// umidità, punto di rugiada, temperatura, vento e altezza della Luna.

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_state.dart';
import '../astro.dart';
import '../models.dart';
import '../theme.dart';
import '../weather.dart';

const Color kGood = Color(0xFF2F8F5B);
const Color kFair = Color(0xFFB8862E);
const Color kPoor = Color(0xFF9A3B3B);

class WeatherCard extends StatelessWidget {
  const WeatherCard({super.key, required this.state, required this.day});

  final AppState state;
  final DateTime day; // la notte che inizia la sera di questo giorno

  @override
  Widget build(BuildContext context) {
    final AppState st = state;
    if (!st.settings.weatherEnabled) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: st.weather,
      builder: (BuildContext context, Widget? _) {
        final WeatherService w = st.weather;
        final WeatherForecast? f = w.forecast;
        final List<WeatherHour> hours = f?.night(day) ?? const <WeatherHour>[];
        final double lat = st.weatherLat;
        final double lon = st.weatherLon;
        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          const Text('Meteo astronomico', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
                          Text(
                            st.settings.forceHome
                                ? 'per ${st.settings.homeName} (città impostata)'
                                : st.fixEstimate?.place != null
                                    ? 'per ${st.fixEstimate!.place} (GPS)'
                                    : 'per ${st.settings.siteName}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
                          ),
                        ],
                      ),
                    ),
                    if (w.busy)
                      const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    else
                      IconButton(
                        tooltip: 'Aggiorna le previsioni',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.refresh, size: 20),
                        onPressed: () => w.refresh(lat, lon),
                      ),
                  ],
                ),
                if (hours.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      w.busy
                          ? 'Scarico le previsioni…'
                          : f == null
                              ? (w.error ?? 'Nessuna previsione ancora scaricata: serve la rete.')
                              : 'Le previsioni arrivano a 7 giorni: per questa notte non ci sono dati.',
                      style: const TextStyle(color: AppColors.muted, fontSize: 13),
                    ),
                  )
                else ...<Widget>[
                  _Summary(hours: hours),
                  const SizedBox(height: 8),
                  _Grid(hours: hours, lat: lat, lon: lon),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    children: <Widget>[
                      for (final (Color c, String t) in <(Color, String)>[(kGood, 'buono'), (kFair, 'discreto'), (kPoor, 'scarso')])
                        Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
                          Container(width: 10, height: 10, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2))),
                          const SizedBox(width: 4),
                          Text(t, style: const TextStyle(fontSize: 11.5, color: AppColors.muted)),
                        ]),
                      const Text('nuvole: più chiaro = più coperto', style: TextStyle(fontSize: 11.5, color: AppColors.muted)),
                    ],
                  ),
                ],
                const SizedBox(height: 6),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        f == null
                            ? 'Fonte: Open-Meteo'
                            : 'Open-Meteo · zona ${fmt(f.lat, 1)}°, ${fmt(f.lon, 1)}° · aggiornato ${fmtTime(f.fetched)}'
                                '${w.error != null ? ' · ${w.error}' : ''}',
                        style: const TextStyle(fontSize: 11, color: AppColors.muted),
                      ),
                    ),
                    TextButton(
                      onPressed: () => launchUrl(
                        Uri.parse('https://clearoutside.com/forecast/${roundCoord(lat).toStringAsFixed(1)}/${roundCoord(lon).toStringAsFixed(1)}'),
                        mode: LaunchMode.externalApplication,
                      ),
                      child: const Text('Clear Outside'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.hours});

  final List<WeatherHour> hours;

  @override
  Widget build(BuildContext context) {
    // Il tratto più lungo di ore "buone" della notte.
    int bestStart = -1, bestLen = 0, curStart = -1, curLen = 0;
    for (int i = 0; i < hours.length; i++) {
      if (hours[i].rating == 2) {
        if (curLen == 0) curStart = i;
        curLen++;
        if (curLen > bestLen) {
          bestLen = curLen;
          bestStart = curStart;
        }
      } else {
        curLen = 0;
      }
    }
    final int good = hours.where((WeatherHour h) => h.rating == 2).length;
    final String text = bestLen == 0
        ? 'Notte nuvolosa: nessuna ora con cielo sereno'
        : 'Sereno dalle ${fmtTime(hours[bestStart].time)} alle ${fmtTime(hours[bestStart].time.add(Duration(hours: bestLen)))}';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bestLen == 0 ? AppColors.surfaceHigh : AppColors.accentContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        '$text · $good ${good == 1 ? 'ora buona' : 'ore buone'}',
        style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, color: bestLen == 0 ? AppColors.ink : AppColors.accentSoft),
      ),
    );
  }
}

class _Grid extends StatelessWidget {
  const _Grid({required this.hours, required this.lat, required this.lon});

  final List<WeatherHour> hours;
  final double lat, lon;

  static Color _cloudBg(int p) {
    final double t = (p / 100).clamp(0.0, 1.0);
    return Color.lerp(const Color(0xFF0A2426), const Color(0xFFC8C8C8), t)!;
  }

  @override
  Widget build(BuildContext context) {
    const double labelW = 76, cellW = 30, gap = 2;
    final List<bool> dark = <bool>[];
    final List<double> moon = <double>[];
    for (final WeatherHour h in hours) {
      final double jd = julianDate(h.time.add(const Duration(minutes: 30)));
      dark.add(sunAltitude(jd, lat, lon) < -18);
      moon.add(moonAltAz(jd, lat, lon).alt);
    }

    Widget label(String t) => SizedBox(width: labelW, child: Text(t, style: const TextStyle(fontSize: 11, color: AppColors.muted)));
    Widget cell(Widget child, {Color? bg, double h = 22}) => Container(
          width: cellW,
          height: h,
          margin: const EdgeInsets.only(right: gap),
          alignment: Alignment.center,
          decoration: bg == null ? null : BoxDecoration(color: bg, borderRadius: BorderRadius.circular(4)),
          child: child,
        );
    Text val(String v, Color c) => Text(v, style: kMono.copyWith(fontSize: 10, color: c));

    Widget cloudRow(String name, int Function(WeatherHour) get) => Row(children: <Widget>[
          label(name),
          for (final WeatherHour h in hours)
            cell(val('${get(h)}', get(h) > 45 ? const Color(0xFF111111) : AppColors.ink), bg: _cloudBg(get(h))),
        ]);
    Widget plainRow(String name, List<(String, Color)> vals) => Row(children: <Widget>[
          label(name),
          for (final (String v, Color c) in vals) cell(val(v, c), h: 18),
        ]);

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(children: <Widget>[
            label('Ora'),
            for (int i = 0; i < hours.length; i++)
              cell(val(hours[i].time.hour.toString().padLeft(2, '0'), dark[i] ? AppColors.ink : AppColors.outline), h: 16),
          ]),
          Row(children: <Widget>[
            label('Buio astr.'),
            for (int i = 0; i < hours.length; i++)
              cell(Container(height: 6, decoration: BoxDecoration(color: dark[i] ? AppColors.accent : AppColors.line, borderRadius: BorderRadius.circular(3))), h: 12),
          ]),
          const SizedBox(height: 2),
          Row(children: <Widget>[
            label('Giudizio'),
            for (final WeatherHour h in hours) cell(const SizedBox.shrink(), bg: h.rating == 2 ? kGood : h.rating == 1 ? kFair : kPoor, h: 20),
          ]),
          const SizedBox(height: 3),
          cloudRow('Nuvole', (WeatherHour h) => h.cloud),
          const SizedBox(height: 2),
          cloudRow('· basse', (WeatherHour h) => h.low),
          const SizedBox(height: 2),
          cloudRow('· medie', (WeatherHour h) => h.mid),
          const SizedBox(height: 2),
          cloudRow('· alte', (WeatherHour h) => h.high),
          const SizedBox(height: 4),
          plainRow('Umidità %', <(String, Color)>[
            for (final WeatherHour h in hours) ('${h.humidity}', h.humidity >= 85 ? AppColors.amber : AppColors.ink),
          ]),
          plainRow('Rugiada °C', <(String, Color)>[
            for (final WeatherHour h in hours) (h.dewPoint.round().toString(), h.temp - h.dewPoint <= 2 ? AppColors.amber : AppColors.muted),
          ]),
          plainRow('Temp. °C', <(String, Color)>[
            for (final WeatherHour h in hours) (h.temp.round().toString(), AppColors.ink),
          ]),
          plainRow('Vento km/h', <(String, Color)>[
            for (final WeatherHour h in hours) (h.wind.round().toString(), h.wind >= 20 ? AppColors.q2 : AppColors.ink),
          ]),
          plainRow('Luna alt. °', <(String, Color)>[
            for (final double m in moon) (m < 0 ? '–' : m.round().toString(), m < 0 ? AppColors.outline : AppColors.amber),
          ]),
        ],
      ),
    );
  }
}
