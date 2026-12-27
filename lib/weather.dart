// Previsioni meteo per l'astronomia da Open-Meteo (gratuito, senza account).
//
// Al servizio si invia solo la posizione ARROTONDATA a 0,1° (circa 10 km):
// la posizione GPS precisa resta sul telefono. L'ultima previsione scaricata
// resta salvata e si mostra anche senza rete, con l'ora dell'aggiornamento.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Arrotondamento a 0,1° (circa 11 km in latitudine, 8 km in longitudine da noi).
double roundCoord(double v) => (v * 10).round() / 10;

class WeatherHour {
  const WeatherHour({
    required this.time,
    required this.cloud,
    required this.low,
    required this.mid,
    required this.high,
    required this.humidity,
    required this.dewPoint,
    required this.temp,
    required this.wind,
  });

  final DateTime time; // ora locale del luogo
  final int cloud, low, mid, high, humidity;
  final double dewPoint, temp, wind;

  /// 2 buono, 1 discreto, 0 scarso.
  int get rating {
    if (cloud <= 20 && humidity < 90) return 2;
    if (cloud <= 50) return 1;
    return 0;
  }
}

class WeatherForecast {
  const WeatherForecast(this.lat, this.lon, this.fetched, this.hours);

  final double lat, lon; // posizione arrotondata usata per la richiesta
  final DateTime fetched;
  final List<WeatherHour> hours;

  /// Ore dalla sera di [day] (18:00) alla mattina dopo (06:00 escluse).
  List<WeatherHour> night(DateTime day) {
    final DateTime from = DateTime(day.year, day.month, day.day, 18);
    final DateTime to = from.add(const Duration(hours: 12));
    return hours.where((WeatherHour h) => !h.time.isBefore(from) && h.time.isBefore(to)).toList();
  }

  static WeatherForecast? parse(Map<String, dynamic> j, double lat, double lon, DateTime fetched) {
    final Map<String, dynamic>? h = j['hourly'] as Map<String, dynamic>?;
    if (h == null) return null;
    List<num?> col(String k) => ((h[k] as List<dynamic>?) ?? const <dynamic>[]).map((dynamic v) => v as num?).toList();
    final List<dynamic> t = (h['time'] as List<dynamic>?) ?? const <dynamic>[];
    final List<num?> cc = col('cloud_cover'), lo = col('cloud_cover_low'), mi = col('cloud_cover_mid'), hi = col('cloud_cover_high');
    final List<num?> rh = col('relative_humidity_2m'), dp = col('dew_point_2m'), tt = col('temperature_2m'), ws = col('wind_speed_10m');
    final List<WeatherHour> out = <WeatherHour>[];
    for (int i = 0; i < t.length; i++) {
      final DateTime? time = DateTime.tryParse(t[i] as String);
      if (time == null || i >= cc.length) continue;
      int g(List<num?> l) => i < l.length ? (l[i] ?? 0).round() : 0;
      double f(List<num?> l) => i < l.length ? (l[i] ?? 0).toDouble() : 0;
      out.add(WeatherHour(
        time: time,
        cloud: g(cc),
        low: g(lo),
        mid: g(mi),
        high: g(hi),
        humidity: g(rh),
        dewPoint: f(dp),
        temp: f(tt),
        wind: f(ws),
      ));
    }
    return out.isEmpty ? null : WeatherForecast(lat, lon, fetched, out);
  }
}

class WeatherService extends ChangeNotifier {
  WeatherForecast? forecast;
  bool busy = false;
  String? error;

  static const String _key = 'weather_v1';

  Future<void> loadCached() async {
    try {
      final SharedPreferences p = await SharedPreferences.getInstance();
      final String? raw = p.getString(_key);
      if (raw == null) return;
      final Map<String, dynamic> j = jsonDecode(raw) as Map<String, dynamic>;
      forecast = WeatherForecast.parse(
        j['data'] as Map<String, dynamic>,
        (j['lat'] as num).toDouble(),
        (j['lon'] as num).toDouble(),
        DateTime.parse(j['fetched'] as String),
      );
      notifyListeners();
    } catch (_) {}
  }

  /// Scarica la previsione per la zona di [lat], [lon] (arrotondate qui).
  Future<void> refresh(double lat, double lon, {bool silent = false}) async {
    if (busy) return;
    final double rl = roundCoord(lat), ro = roundCoord(lon);
    final WeatherForecast? f = forecast;
    // Stessa zona e aggiornata da meno di un'ora: non serve riscaricare.
    if (f != null &&
        f.lat == rl &&
        f.lon == ro &&
        DateTime.now().difference(f.fetched).inMinutes < 60 &&
        f.hours.last.time.difference(f.fetched).inDays >= 6) {
      return;
    }
    busy = true;
    error = null;
    notifyListeners();
    try {
      final Uri u = Uri.https('api.open-meteo.com', '/v1/forecast', <String, String>{
        'latitude': rl.toStringAsFixed(1),
        'longitude': ro.toStringAsFixed(1),
        'hourly': 'cloud_cover,cloud_cover_low,cloud_cover_mid,cloud_cover_high,relative_humidity_2m,dew_point_2m,temperature_2m,wind_speed_10m',
        'forecast_days': '8',
        'timezone': 'auto',
      });
      final http.Response r = await http.get(u).timeout(const Duration(seconds: 25));
      if (r.statusCode != 200) throw Exception('Open-Meteo ha risposto ${r.statusCode}');
      final Map<String, dynamic> j = jsonDecode(r.body) as Map<String, dynamic>;
      final DateTime now = DateTime.now();
      final WeatherForecast? parsed = WeatherForecast.parse(j, rl, ro, now);
      if (parsed == null) throw const FormatException('previsione vuota');
      forecast = parsed;
      try {
        final SharedPreferences p = await SharedPreferences.getInstance();
        await p.setString(_key, jsonEncode(<String, dynamic>{'lat': rl, 'lon': ro, 'fetched': now.toIso8601String(), 'data': j}));
      } catch (_) {}
    } catch (e) {
      if (!silent) error = 'Previsioni non aggiornate: ${e is TimeoutException ? 'nessuna risposta' : e}';
    }
    busy = false;
    notifyListeners();
  }
}
