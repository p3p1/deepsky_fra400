// Stima della luminosità del cielo (inquinamento luminoso) da una posizione,
// interamente sul telefono: nessun dato viene inviato.
//
// Si usa l'elenco delle località con almeno 1000 abitanti (GeoNames,
// assets/cities.bin) e la legge di Walker: la luce che una città diffonde
// nel cielo cresce con la popolazione e cala con la distanza alla potenza
// 2,5. Il risultato è una stima della brillanza del fondo cielo allo zenit
// in mag/arcsec² e la classe di Bortle corrispondente.

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;

class SkyEstimate {
  const SkyEstimate({
    required this.sqm,
    required this.bortle,
    required this.nearest,
    required this.nearestKm,
    this.nearestName,
    this.country,
    this.bigName,
    this.bigKm,
  });

  /// Brillanza del fondo cielo stimata, magnitudini per arcosecondo quadrato.
  final double sqm;

  /// Classe di Bortle, da 1 (cielo perfetto) a 9 (centro città).
  final int bortle;

  /// Popolazione della località più vicina e sua distanza.
  final int nearest;
  final double nearestKm;

  /// Nome della località più vicina e codice del paese (GeoNames).
  final String? nearestName;
  final String? country;

  /// Città più vicina con almeno 50.000 abitanti (entro 60 km), se diversa.
  final String? bigName;
  final double? bigKm;

  /// Località leggibile, es. "Cortona · 25 km da Arezzo" oppure "4 km da Ostia".
  String? get place {
    final String? n = nearestName;
    if (n == null || n.isEmpty) return null;
    final String head = nearestKm < 1 ? n : '${nearestKm.round()} km da $n';
    final String tail = bigName != null && bigName != n && bigKm != null ? ' · ${bigKm!.round()} km da $bigName' : '';
    final String cc = country != null && country!.isNotEmpty && country != 'IT' ? ' ($country)' : '';
    return '$head$cc$tail';
  }

  bool get urban => bortle >= 6;
  String get label => urban ? 'urbano' : 'rurale';

  /// Descrizione della classe di Bortle.
  String get description => kBortleDescriptions[bortle - 1];
}

const List<String> kBortleDescriptions = <String>[
  'Cielo perfettamente buio: la Via Lattea proietta ombre, si vede la luce zodiacale.',
  'Cielo buio tipico di montagna: Via Lattea ricca di dettagli, nessuna luce all\'orizzonte.',
  'Cielo rurale: Via Lattea ben visibile, qualche bagliore all\'orizzonte.',
  'Campagna vicino a paesi: Via Lattea visibile ma poco contrastata, cupole di luce all\'orizzonte.',
  'Periferia di paese o piccola città: Via Lattea debole, cielo chiaro verso l\'orizzonte.',
  'Periferia luminosa: Via Lattea visibile solo allo zenit con fatica, cielo grigiastro.',
  'Periferia di città: Via Lattea invisibile, cielo grigio-arancio.',
  'Città: si vedono solo le costellazioni principali.',
  'Centro città: cielo molto chiaro, solo stelle brillanti, Luna e pianeti.',
];

/// Limiti di brillanza (mag/arcsec²) delle classi di Bortle, dalla 1 alla 8.
const List<double> _bortleSqm = <double>[21.75, 21.5, 21.25, 20.5, 19.5, 18.94, 18.38, 17.8];

int bortleFromSqm(double sqm) {
  for (int i = 0; i < _bortleSqm.length; i++) {
    if (sqm >= _bortleSqm[i]) return i + 1;
  }
  return 9;
}

/// Nomi italiani delle città che GeoNames scrive con l'esonimo inglese.
const Map<String, String> kItalianNames = <String, String>{
  'Rome': 'Roma',
  'Milan': 'Milano',
  'Naples': 'Napoli',
  'Florence': 'Firenze',
  'Turin': 'Torino',
  'Venice': 'Venezia',
  'Genoa': 'Genova',
  'Padua': 'Padova',
  'Syracuse': 'Siracusa',
  'Leghorn': 'Livorno',
  'Mantua': 'Mantova',
};

class SkyEstimator {
  Float32List? _lat;
  Float32List? _lon;
  Uint32List? _pop;
  List<String>? _names; // "nome\tPAESE" per ogni località, stesso ordine

  bool get available => (_pop?.length ?? 0) > 0;

  Future<void> load() async {
    try {
      final ByteData b = await rootBundle.load('assets/cities.bin');
      final int n = b.lengthInBytes ~/ 12;
      final Float32List lat = Float32List(n), lon = Float32List(n);
      final Uint32List pop = Uint32List(n);
      for (int i = 0; i < n; i++) {
        lat[i] = b.getFloat32(i * 12, Endian.little);
        lon[i] = b.getFloat32(i * 12 + 4, Endian.little);
        pop[i] = b.getUint32(i * 12 + 8, Endian.little);
      }
      _lat = lat;
      _lon = lon;
      _pop = pop;
      try {
        final List<String> names = (await rootBundle.loadString('assets/cities_names.txt')).split('\n');
        _names = names.length >= n ? names : null;
      } catch (_) {
        _names = null;
      }
    } catch (_) {
      _pop = null;
    }
  }

  /// Brillanza naturale del cielo allo zenit, senza luce artificiale.
  static const double naturalSqm = 21.9;

  /// Fattore della legge di Walker: una città di P abitanti a d km aumenta
  /// il fondo cielo di k·P·d^-2,5 volte la brillanza naturale.
  static const double walkerK = 0.004; // tarato su località note (Roma, Milano, Appennino, Val d'Orcia)

  SkyEstimate? estimate(double latDeg, double lonDeg) {
    final Float32List? la = _lat, lo = _lon;
    final Uint32List? po = _pop;
    if (la == null || lo == null || po == null || po.isEmpty) return null;
    const double maxKm = 300;
    final double dLat = maxKm / 111.0;
    final double cosLat = math.cos(latDeg * math.pi / 180).abs().clamp(0.05, 1.0);
    final double dLon = maxKm / (111.0 * cosLat);
    // Il file è ordinato per latitudine: si cerca l'inizio della fascia utile.
    int lo0 = 0, hi0 = la.length;
    while (lo0 < hi0) {
      final int mid = (lo0 + hi0) >> 1;
      if (la[mid] < latDeg - dLat) {
        lo0 = mid + 1;
      } else {
        hi0 = mid;
      }
    }
    double sum = 0;
    int nearestPop = 0;
    double nearestKm = double.infinity;
    int bigIdx = -1, townIdx = -1, quarterIdx = -1;
    double bigKm = double.infinity, townKm = double.infinity, quarterKm = double.infinity;
    final List<String>? names = _names;
    bool isQuarter(int i) => names != null && i < names.length && names[i].endsWith('\tPPLX');
    for (int i = lo0; i < la.length && la[i] <= latDeg + dLat; i++) {
      double dl = (lo[i] - lonDeg).abs();
      if (dl > 180) dl = 360 - dl;
      if (dl > dLon) continue;
      final double x = dl * 111.0 * cosLat;
      final double y = (la[i] - latDeg) * 111.0;
      final double d = math.sqrt(x * x + y * y);
      if (d > maxKm) continue;
      final double p = po[i].toDouble();
      if (d < nearestKm) {
        nearestKm = d;
        nearestPop = po[i];
      }
      if (isQuarter(i)) {
        if (d < quarterKm) {
          quarterKm = d;
          quarterIdx = i;
        }
      } else {
        // Una città "contiene" i punti entro il suo raggio tipico: dentro Roma
        // si è a Roma anche a 8 km dal centro.
        final double r = math.sqrt(p / (math.pi * 3000));
        final double eff = math.max(0, d - math.max(2.0, r));
        if (eff < townKm) {
          townKm = eff;
          townIdx = i;
        }
      }
      if (p >= 50000 && d < bigKm && d <= 60) {
        bigKm = d;
        bigIdx = i;
      }
      // Raggio tipico dell'abitato (densità ~3000 ab/km²): dentro la città la
      // distanza "efficace" non scende sotto il suo raggio; mai sotto 5 km,
      // perché la legge di Walker sovrastima i paesi molto vicini.
      final double r = math.sqrt(p / (math.pi * 3000));
      final double dEff = math.max(5.0, math.sqrt(d * d + r * r));
      sum += p * math.pow(dEff, -2.5);
    }
    final double ratio = walkerK * sum; // luce artificiale / luce naturale
    final double sqm = naturalSqm - 2.5 * math.log(1 + ratio) / math.ln10;
    List<String>? entry(int i) => names != null && i >= 0 && i < names.length ? names[i].split('\t') : null;
    String? nameOf(List<String>? e) {
      if (e == null || e.isEmpty) return null;
      final bool it = e.length > 1 && e[1] == 'IT';
      return it ? (kItalianNames[e[0]] ?? e[0]) : e[0];
    }

    final List<String>? town = entry(townIdx);
    final List<String>? quarter = quarterKm <= 2 ? entry(quarterIdx) : null;
    final List<String>? big = entry(bigIdx);
    String? name = nameOf(town);
    if (name != null && quarter != null && townKm == 0) name = '${nameOf(quarter)}, $name';
    final String? bigName = nameOf(big);
    return SkyEstimate(
      sqm: sqm,
      bortle: bortleFromSqm(sqm),
      nearest: nearestPop,
      nearestKm: town == null ? nearestKm : townKm,
      nearestName: name,
      country: town != null && town.length > 1 ? town[1] : null,
      bigName: bigName != null && name != null && name.endsWith(bigName) ? null : bigName,
      bigKm: big == null ? null : bigKm,
    );
  }
}
