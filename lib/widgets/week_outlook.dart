// Prossime 7 notti: per ogni notte meteo astronomico (ore serene col buio),
// Luna (fase, illuminazione, sorgere e tramonto) e ore di buio senza Luna.
// Toccando una notte la si apre in «Stanotte».

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../astro.dart';
import '../models.dart';
import '../theme.dart';
import '../weather.dart';
import 'weather_card.dart' show kFair, kGood, kPoor;

/// Calcoli astronomici di una notte (dalle 12 del giorno alle 12 del giorno dopo).
class NightSky {
  const NightSky({
    required this.day,
    required this.illumination,
    required this.waxing,
    required this.moonRise,
    required this.moonSet,
    required this.darkHours,
    required this.moonlessDarkHours,
    required this.darkStart,
    required this.darkEnd,
  });

  final DateTime day;
  final double illumination; // a mezzanotte, 0..1
  final bool waxing; // crescente
  final DateTime? moonRise, moonSet;
  final double darkHours; // buio astronomico (Sole sotto −18°)
  final double moonlessDarkHours; // buio astronomico con la Luna sotto l'orizzonte
  final DateTime? darkStart, darkEnd;

  static final Map<String, NightSky> _cache = <String, NightSky>{};

  static NightSky of(DateTime day, double lat, double lon) {
    final String key = '${day.year}-${day.month}-${day.day}|${lat.toStringAsFixed(2)}|${lon.toStringAsFixed(2)}';
    return _cache[key] ??= _compute(day, lat, lon);
  }

  static NightSky _compute(DateTime day, double lat, double lon) {
    const int step = 10; // minuti
    final DateTime from = DateTime(day.year, day.month, day.day, 12);
    double dark = 0, moonless = 0;
    DateTime? rise, set, dStart, dEnd;
    double? prevMoon;
    for (int m = 0; m <= 24 * 60; m += step) {
      final DateTime t = from.add(Duration(minutes: m));
      final double jd = julianDate(t);
      final double moonAlt = moonAltAz(jd, lat, lon).alt;
      // −0,3°: bordo superiore della Luna con la rifrazione.
      if (prevMoon != null) {
        if (prevMoon < -0.3 && moonAlt >= -0.3) rise ??= t;
        if (prevMoon >= -0.3 && moonAlt < -0.3) set ??= t;
      }
      prevMoon = moonAlt;
      if (sunAltitude(jd, lat, lon) < -18) {
        dark += step / 60;
        dStart ??= t;
        dEnd = t;
        if (moonAlt < 0) moonless += step / 60;
      }
    }
    final DateTime midnight = DateTime(day.year, day.month, day.day).add(const Duration(days: 1));
    final double jdm = julianDate(midnight);
    final MoonState ms = moonState(jdm);
    final SunState ss = sunState(jdm);
    final bool waxing = norm360(ms.eq.ra - ss.eq.ra) < 180;
    return NightSky(
      day: day,
      illumination: ms.illumination,
      waxing: waxing,
      moonRise: rise,
      moonSet: set,
      darkHours: dark,
      moonlessDarkHours: moonless,
      darkStart: dStart,
      darkEnd: dEnd,
    );
  }
}

class WeekOutlook extends StatefulWidget {
  const WeekOutlook({super.key, required this.state, required this.selected, required this.onPick});

  final AppState state;
  final DateTime selected;
  final ValueChanged<DateTime> onPick;

  @override
  State<WeekOutlook> createState() => _WeekOutlookState();
}

class _WeekOutlookState extends State<WeekOutlook> {
  bool _open = true;

  @override
  Widget build(BuildContext context) {
    final AppState st = widget.state;
    return ListenableBuilder(
      listenable: st.weather,
      builder: (BuildContext context, Widget? _) {
        final double lat = st.weatherLat, lon = st.weatherLon;
        final DateTime first = tonightDateOf(st.now());
        final WeatherForecast? f = st.settings.weatherEnabled ? st.weather.forecast : null;
        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 6, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const Expanded(child: Text('Prossime 7 notti', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500))),
                    IconButton(
                      tooltip: _open ? 'Riduci' : 'Mostra',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => setState(() => _open = !_open),
                      icon: Icon(_open ? Icons.expand_less : Icons.expand_more),
                    ),
                  ],
                ),
                if (_open) ...<Widget>[
                  for (int i = 0; i < 7; i++) _row(first.add(Duration(days: i)), lat, lon, f),
                  const Padding(
                    padding: EdgeInsets.only(top: 4, right: 6),
                    child: Text(
                      'Barre: meteo ora per ora dalle 18 alle 06 (verde buono, giallo discreto, rosso scarso, grigio senza dati). '
                      '«Buio senza Luna»: ore con il Sole sotto −18° e la Luna sotto l\'orizzonte. Tocca una notte per aprirla.',
                      style: TextStyle(fontSize: 11, color: AppColors.muted),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _row(DateTime day, double lat, double lon, WeatherForecast? f) {
    final NightSky n = NightSky.of(day, lat, lon);
    final List<WeatherHour> hours = f?.night(day) ?? const <WeatherHour>[];
    // Ore serene con buio astronomico.
    int goodDark = 0;
    for (final WeatherHour h in hours) {
      final double jd = julianDate(h.time.add(const Duration(minutes: 30)));
      if (h.rating == 2 && sunAltitude(jd, lat, lon) < -18) goodDark++;
    }
    final bool sel = day.year == widget.selected.year && day.month == widget.selected.month && day.day == widget.selected.day;
    final String moonTimes = <String>[
      if (n.moonRise != null) 'sorge ${fmtTime(n.moonRise!)}',
      if (n.moonSet != null) 'tramonta ${fmtTime(n.moonSet!)}',
    ].join(' · ');
    return Material(
      color: sel ? AppColors.chip : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => widget.onPick(day),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          child: Row(
            children: <Widget>[
              SizedBox(
                width: 52,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(kWeekdaysShort[day.weekday - 1], style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                    Text('${day.day} ${kMonthsShort[day.month - 1]}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                  ],
                ),
              ),
              CustomPaint(size: const Size(26, 26), painter: MoonPhasePainter(n.illumination, n.waxing)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Luna ${(n.illumination * 100).round()}% ${n.waxing ? 'crescente' : 'calante'}${moonTimes.isEmpty ? '' : ' · $moonTimes'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5),
                    ),
                    const SizedBox(height: 3),
                    _bar(hours, day),
                    const SizedBox(height: 2),
                    Text(
                      'Buio senza Luna ${fmt(n.moonlessDarkHours)} h su ${fmt(n.darkHours)} h'
                      '${hours.isEmpty ? '' : ' · $goodDark ${goodDark == 1 ? 'ora serena' : 'ore serene'} col buio'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11.5, color: AppColors.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              _verdict(n, hours.isEmpty ? null : goodDark),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bar(List<WeatherHour> hours, DateTime day) {
    final DateTime from = DateTime(day.year, day.month, day.day, 18);
    return Row(
      children: <Widget>[
        for (int i = 0; i < 12; i++)
          Expanded(
            child: Container(
              height: 7,
              margin: const EdgeInsets.only(right: 1.5),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(2),
                color: () {
                  final DateTime t = from.add(Duration(hours: i));
                  for (final WeatherHour h in hours) {
                    if (h.time.isAtSameMomentAs(t)) return h.rating == 2 ? kGood : h.rating == 1 ? kFair : kPoor;
                  }
                  return AppColors.line;
                }(),
              ),
            ),
          ),
      ],
    );
  }

  /// Giudizio sintetico: ore utili = ore serene col buio (se c'è la previsione),
  /// limitate dalle ore senza Luna quando la Luna è molto illuminata.
  Widget _verdict(NightSky n, int? goodDark) {
    final double moonFree = n.illumination < 0.25 ? n.darkHours : n.moonlessDarkHours;
    final double useful = goodDark == null ? moonFree : math.min(goodDark.toDouble(), moonFree);
    final Color c = useful >= 4 ? kGood : useful >= 2 ? kFair : kPoor;
    return Container(
      width: 46,
      padding: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.25), borderRadius: BorderRadius.circular(8)),
      child: Column(
        children: <Widget>[
          Text(fmt(useful), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c == kPoor ? AppColors.q2 : AppColors.ink)),
          Text(goodDark == null ? 'h buie' : 'h utili', style: const TextStyle(fontSize: 10, color: AppColors.muted)),
        ],
      ),
    );
  }
}

/// La notte a cui appartiene un istante: prima di mezzogiorno è la notte iniziata il giorno prima.
DateTime tonightDateOf(DateTime t) {
  final DateTime d = t.hour < 12 ? t.subtract(const Duration(days: 1)) : t;
  return DateTime(d.year, d.month, d.day);
}

const List<String> kWeekdaysShort = <String>['lun', 'mar', 'mer', 'gio', 'ven', 'sab', 'dom'];

/// Disegno della fase lunare: parte illuminata a destra se crescente (emisfero nord).
class MoonPhasePainter extends CustomPainter {
  MoonPhasePainter(this.illumination, this.waxing);

  final double illumination;
  final bool waxing;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset c = size.center(Offset.zero);
    final double r = size.shortestSide / 2 - 1;
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFF2A2A2A));
    // Terminatore: ellisse con semiasse x = r·|1 − 2k|.
    final double k = illumination.clamp(0.0, 1.0);
    final double ex = r * (1 - 2 * k).abs();
    final Path lit = Path();
    final Rect circle = Rect.fromCircle(center: c, radius: r);
    final bool right = waxing;
    // Metà illuminata.
    lit.addArc(circle, right ? -math.pi / 2 : math.pi / 2, math.pi);
    final Path half = Path()..addPath(lit, Offset.zero);
    final Rect ell = Rect.fromCenter(center: c, width: ex * 2, height: r * 2);
    final Paint light = Paint()..color = const Color(0xFFF2EBD3);
    if (k >= 0.5) {
      // Gibbosa: metà illuminata + ellisse dalla parte opposta.
      canvas.drawPath(half, light);
      canvas.drawOval(ell, light);
    } else {
      // Falce: metà illuminata meno l'ellisse.
      canvas.drawPath(Path.combine(PathOperation.difference, half, Path()..addOval(ell)), light);
    }
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..color = AppColors.outline
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8);
  }

  @override
  bool shouldRepaint(MoonPhasePainter old) => old.illumination != illumination || old.waxing != waxing;
}
