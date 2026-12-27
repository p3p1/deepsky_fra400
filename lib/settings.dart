// Impostazioni dell'app: le due posizioni (casa e trasferta), i limiti del
// cielo visibile e le correzioni per la vista AR. Salvate sul dispositivo.

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'astro.dart';

enum SiteMode { home, travel }

/// Valori predefiniti della posizione "Casa". Si cambiano dall'app
/// (Impostazioni) senza toccare il codice.
const String kDefaultHomeName = 'Roma';
const double kDefaultHomeLat = 41.9028;
const double kDefaultHomeLon = 12.4964;

class AppSettings {
  AppSettings();

  SiteMode mode = SiteMode.home;

  // Sito urbano: posizione fissa con i limiti di cielo visibile.
  String homeName = kDefaultHomeName;
  double homeLat = kDefaultHomeLat;
  double homeLon = kDefaultHomeLon;
  double homeAltMin = 15;
  double homeAltMax = 45;
  double homeAzFrom = 180; // da sud...
  double homeAzTo = 360; // ...a nord, passando per ovest
  bool homeUrban = true;

  // Sito rurale: posizione presa dal GPS, cielo libero.
  double? travelLat;
  double? travelLon;
  DateTime? travelFix;
  double travelAltMin = 15;
  bool travelUrban = false;

  // Vista AR. La correzione della bussola è separata per telefono chiuso e
  // aperto: sui pieghevoli i magneti della cerniera spostano la lettura.
  double compassOffset = 4.0; // gradi da sommare alla bussola, telefono chiuso
  double compassOffsetOpen = 4.0; // gradi da sommare alla bussola, telefono aperto
  bool locateAtStart = true; // legge il GPS all'avvio (la posizione resta sul telefono)
  bool autoSite = true; // sceglie da solo il sito urbano/rurale
  bool weatherEnabled = true; // previsioni Open-Meteo con posizione arrotondata
  bool forceHome = false; // usa il sito urbano (città scelta) al posto del GPS
  double cameraFov = 62.0; // campo della fotocamera sul lato lungo dell'immagine, gradi (chiuso)
  double cameraFovOpen = 62.0; // idem, telefono aperto
  double altOffset = 0; // gradi da sommare all'elevazione misurata, telefono chiuso
  double altOffsetOpen = 0; // idem, telefono aperto

  double compassOffsetFor({required bool open}) => open ? compassOffsetOpen : compassOffset;
  double altOffsetFor({required bool open}) => open ? altOffsetOpen : altOffset;
  double fovFor({required bool open}) => open ? cameraFovOpen : cameraFov;

  void setAltOffset(double v, {required bool open}) {
    if (open) {
      altOffsetOpen = v;
    } else {
      altOffset = v;
    }
  }

  void setFov(double v, {required bool open}) {
    if (open) {
      cameraFovOpen = v;
    } else {
      cameraFov = v;
    }
  }

  void setCompassOffset(double v, {required bool open}) {
    if (open) {
      compassOffsetOpen = v;
    } else {
      compassOffset = v;
    }
  }

  bool get hasTravelFix => travelLat != null && travelLon != null;
  bool get isHome => mode == SiteMode.home;

  /// Se la trasferta non ha ancora una posizione GPS si usano le coordinate di casa.
  double get lat => isHome || !hasTravelFix ? homeLat : travelLat!;
  double get lon => isHome || !hasTravelFix ? homeLon : travelLon!;
  bool get urban => isHome ? homeUrban : travelUrban;
  String get siteName => isHome ? '$homeName (urbano)' : 'sito rurale (GPS)';

  SkyWindow get window => isHome
      ? SkyWindow(altMin: homeAltMin, altMax: homeAltMax, azFrom: homeAzFrom, azTo: homeAzTo)
      : SkyWindow(altMin: travelAltMin, altMax: 90, azFrom: 0, azTo: 360);

  /// Ore minime per notte perché un mese conti come "utile".
  double get monthThreshold => isHome ? 1.5 : 2.0;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'mode': mode.name,
        'homeName': homeName,
        'homeLat': homeLat,
        'homeLon': homeLon,
        'homeAltMin': homeAltMin,
        'homeAltMax': homeAltMax,
        'homeAzFrom': homeAzFrom,
        'homeAzTo': homeAzTo,
        'homeUrban': homeUrban,
        'travelLat': travelLat,
        'travelLon': travelLon,
        'travelFix': travelFix?.toIso8601String(),
        'travelAltMin': travelAltMin,
        'travelUrban': travelUrban,
        'compassOffset': compassOffset,
        'compassOffsetOpen': compassOffsetOpen,
        'cameraFov': cameraFov,
        'cameraFovOpen': cameraFovOpen,
        'altOffset': altOffset,
        'altOffsetOpen': altOffsetOpen,
        'locateAtStart': locateAtStart,
        'autoSite': autoSite,
        'weatherEnabled': weatherEnabled,
        'forceHome': forceHome,
      };

  void applyJson(Map<String, dynamic> j) {
    double d(String k, double fallback) => j[k] is num ? (j[k] as num).toDouble() : fallback;
    mode = j['mode'] == 'travel' ? SiteMode.travel : SiteMode.home;
    homeName = j['homeName'] is String ? j['homeName'] as String : homeName;
    homeLat = d('homeLat', homeLat);
    homeLon = d('homeLon', homeLon);
    homeAltMin = d('homeAltMin', homeAltMin);
    homeAltMax = d('homeAltMax', homeAltMax);
    homeAzFrom = d('homeAzFrom', homeAzFrom);
    homeAzTo = d('homeAzTo', homeAzTo);
    homeUrban = j['homeUrban'] is bool ? j['homeUrban'] as bool : homeUrban;
    travelLat = j['travelLat'] is num ? (j['travelLat'] as num).toDouble() : null;
    travelLon = j['travelLon'] is num ? (j['travelLon'] as num).toDouble() : null;
    travelFix = j['travelFix'] is String ? DateTime.tryParse(j['travelFix'] as String) : null;
    travelAltMin = d('travelAltMin', travelAltMin);
    travelUrban = j['travelUrban'] is bool ? j['travelUrban'] as bool : travelUrban;
    compassOffset = d('compassOffset', compassOffset);
    // Chi aggiorna dalla versione precedente parte dalla stessa taratura anche da aperto.
    compassOffsetOpen = d('compassOffsetOpen', compassOffset);
    cameraFov = d('cameraFov', cameraFov);
    cameraFovOpen = d('cameraFovOpen', cameraFov);
    altOffset = d('altOffset', altOffset);
    altOffsetOpen = d('altOffsetOpen', altOffsetOpen);
    bool b(String k, bool fallback) => j[k] is bool ? j[k] as bool : fallback;
    locateAtStart = b('locateAtStart', locateAtStart);
    autoSite = b('autoSite', autoSite);
    weatherEnabled = b('weatherEnabled', weatherEnabled);
    forceHome = b('forceHome', forceHome);
  }

  static const String _key = 'settings_v1';

  static Future<AppSettings> load() async {
    final AppSettings s = AppSettings();
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString(_key);
      if (raw != null) {
        final Object? j = jsonDecode(raw);
        if (j is Map<String, dynamic>) s.applyJson(j);
      }
    } catch (_) {
      // Impostazioni illeggibili: si riparte dai valori predefiniti.
    }
    return s;
  }

  Future<void> save() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode(toJson()));
    } catch (_) {
      // Il salvataggio è una comodità: l'app funziona anche senza.
    }
  }
}
