// Stato condiviso dell'app: catalogo, impostazioni, punteggi e comete.

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:geolocator/geolocator.dart';

import 'comets.dart';
import 'details.dart';
import 'lists.dart';
import 'models.dart';
import 'scoring.dart';
import 'image_pack.dart';
import 'settings.dart';
import 'sky_estimate.dart';
import 'weather.dart';
import 'updater.dart';

class AppState extends ChangeNotifier {
  AppSettings settings = AppSettings();
  List<DsObject> objects = const <DsObject>[];
  bool ready = false;
  String? loadError;

  /// Ore utili per notte, n × 12 (un valore per mese).
  Float32List? _monthly;
  List<double> _scores = const <double>[];
  List<double> _bestHours = const <double>[];
  bool computing = false;
  int _generation = 0;

  Float64List _ra = Float64List(0);
  Float64List _dec = Float64List(0);
  Float64List get raList => _ra;
  Float64List get decList => _dec;

  /// Aggiornamenti dell'app pubblicati su GitHub.
  final UpdateService updater = UpdateService();

  /// Pacchetto offline delle immagini di repertorio.
  final ImagePack images = ImagePack();

  /// Stima dell'inquinamento luminoso, calcolata sul telefono.
  final SkyEstimator sky = SkyEstimator();

  /// Previsioni meteo (Open-Meteo, posizione arrotondata).
  final WeatherService weather = WeatherService();

  // Posizione rilevata all'avvio: resta solo sul telefono.
  double? fixLat, fixLon, fixAccuracy, fixAltitude;
  DateTime? fixTime;
  SkyEstimate? fixEstimate;
  bool locating = false;
  String? fixError;

  /// Vero se il sito urbano/rurale è stato scelto in automatico dalla posizione.
  bool siteAutoChosen = false;

  /// Dettagli scientifici (Wikidata/Wikipedia), dentro l'app.
  final DetailsStore details = DetailsStore();

  /// Liste personali: preferiti, da fotografare, fotografati.
  final ObjectLists lists = ObjectLists();

  Map<String, DsObject> _byId = const <String, DsObject>{};
  DsObject? objectById(String id) => _byId[id];

  // ---------------------------------------------------------------- orologio
  // L'ora usata da traiettorie, "Stanotte", comete e vista AR. Di norma è
  // quella reale; si può simulare un'altra data e ora, e l'orologio continua
  // a scorrere da lì. Non viene salvata: alla riapertura si torna all'ora reale.
  Duration _clockOffset = Duration.zero;

  // Tempo accelerato: mentre è attivo, l'ora simulata scorre [timeSpeed]
  // volte più veloce di quella reale (1×, 60×, 600×, 3600×).
  bool timePlaying = false;
  double timeSpeed = 600;
  DateTime _playRealStart = DateTime.now();
  DateTime _playSimStart = DateTime.now();
  Timer? _playTimer;

  /// Scatta circa 15 volte al secondo mentre il tempo accelerato è attivo:
  /// traiettoria e vista AR lo ascoltano per muovere il punto dell'oggetto.
  final ValueNotifier<int> clockTick = ValueNotifier<int>(0);

  bool get simulatingTime => timePlaying || _clockOffset != Duration.zero;

  /// Cambia ogni volta che si imposta o si toglie un'ora simulata.
  int clockVersion = 0;

  DateTime now() {
    if (timePlaying) {
      final int realMs = DateTime.now().difference(_playRealStart).inMilliseconds;
      return _playSimStart.add(Duration(milliseconds: (realMs * timeSpeed).round()));
    }
    return DateTime.now().add(_clockOffset);
  }

  void simulateTime(DateTime t) {
    if (timePlaying) {
      _playSimStart = t;
      _playRealStart = DateTime.now();
    } else {
      _clockOffset = t.difference(DateTime.now());
    }
    clockVersion++;
    notifyListeners();
  }

  /// Sposta l'ora simulata senza cambiare notte (cursore del lettore).
  void seekTime(DateTime t) {
    if (timePlaying) {
      _playSimStart = t;
      _playRealStart = DateTime.now();
    } else {
      _clockOffset = t.difference(DateTime.now());
    }
    clockTick.value++;
    notifyListeners();
  }

  void playTime({double? speed}) {
    final DateTime cur = now();
    if (speed != null) timeSpeed = speed;
    _playSimStart = cur;
    _playRealStart = DateTime.now();
    timePlaying = true;
    _playTimer?.cancel();
    _playTimer = Timer.periodic(const Duration(milliseconds: 66), (_) => clockTick.value++);
    notifyListeners();
  }

  void pauseTime() {
    if (!timePlaying) return;
    final DateTime cur = now();
    timePlaying = false;
    _playTimer?.cancel();
    _playTimer = null;
    _clockOffset = cur.difference(DateTime.now());
    clockTick.value++;
    notifyListeners();
  }

  void setTimeSpeed(double speed) {
    if (timePlaying) {
      playTime(speed: speed);
    } else {
      timeSpeed = speed;
      notifyListeners();
    }
  }

  void useRealTime() {
    if (!simulatingTime) return;
    timePlaying = false;
    _playTimer?.cancel();
    _playTimer = null;
    _clockOffset = Duration.zero;
    clockVersion++;
    clockTick.value++;
    notifyListeners();
  }

  List<Comet> comets = const <Comet>[];
  DateTime? cometsUpdated;
  bool cometsBusy = false;
  String? cometsError;

  Future<void> init() async {
    try {
      settings = await AppSettings.load();
      final String raw = await rootBundle.loadString('assets/catalog.json');
      final Map<String, dynamic> j = jsonDecode(raw) as Map<String, dynamic>;
      final List<dynamic> list = j['objs'] as List<dynamic>;
      final List<DsObject> parsed = <DsObject>[];
      for (int i = 0; i < list.length; i++) {
        parsed.add(DsObject.fromJson(i, list[i] as Map<String, dynamic>));
      }
      objects = parsed;
      _byId = <String, DsObject>{for (final DsObject o in parsed) o.id: o};
      await details.load();
      await lists.load();
      _ra = Float64List.fromList(parsed.map((DsObject o) => o.ra).toList());
      _dec = Float64List.fromList(parsed.map((DsObject o) => o.dec).toList());
      ready = true;
      notifyListeners();
      await recompute();
      unawaited(_initComets());
      unawaited(updater.check(silent: true));
      unawaited(images.load().then((_) => images.check(silent: true)));
      unawaited(_startLocation());
    } catch (e) {
      loadError = 'Non riesco a leggere il catalogo: $e';
      notifyListeners();
    }
  }

  SiteParams get siteParams {
    final AppSettings s = settings;
    final w = s.window;
    return SiteParams(lat: s.lat, lon: s.lon, altMin: w.altMin, altMax: w.altMax, azFrom: w.azFrom, azTo: w.azTo);
  }

  /// Ricalcola ore utili e punteggi per il sito attivo.
  Future<void> recompute() async {
    final int gen = ++_generation;
    computing = true;
    notifyListeners();
    final Float32List res = await compute(computeMonthlyHours, MonthlyRequest(_ra, _dec, siteParams, now().year));
    if (gen != _generation) return; // nel frattempo sono cambiate le impostazioni
    _monthly = res;
    final int n = objects.length;
    final List<double> scores = List<double>.filled(n, 0);
    final List<double> best = List<double>.filled(n, 0);
    for (int i = 0; i < n; i++) {
      double hmax = 0;
      for (int m = 0; m < 12; m++) {
        final double h = res[i * 12 + m];
        if (h > hmax) hmax = h;
      }
      best[i] = hmax;
      final DsObject o = objects[i];
      double site;
      if (settings.isHome) {
        site = windowFactor(hmax);
      } else {
        site = hmax < 0.5 ? 0.0 : altitudeFactor(altMaxOf(o), settings.travelAltMin);
      }
      if (settings.urban) site *= o.info.urbanFactor;
      scores[i] = (10.0 * o.scaleFactor * o.fBright * site * 10.0).round() / 10.0;
    }
    _scores = scores;
    _bestHours = best;
    computing = false;
    notifyListeners();
  }

  bool get hasScores => _scores.length == objects.length && objects.isNotEmpty;
  double scoreOf(DsObject o) => hasScores ? _scores[o.index] : 0;
  double bestHoursOf(DsObject o) => hasScores ? _bestHours[o.index] : 0;
  double altMaxOf(DsObject o) => 90.0 - (settings.lat - o.dec).abs();

  List<double> monthsOf(DsObject o) {
    final Float32List? m = _monthly;
    if (m == null || m.length < (o.index + 1) * 12) return List<double>.filled(12, 0);
    return <double>[for (int k = 0; k < 12; k++) m[o.index * 12 + k]];
  }

  /// Fattori usati per il punteggio dell'oggetto nel sito attivo.
  List<MapEntry<String, double>> factorsOf(DsObject o) {
    final double h = bestHoursOf(o);
    return <MapEntry<String, double>>[
      MapEntry<String, double>('inquadratura', o.scaleFactor),
      MapEntry<String, double>('luminosità', o.fBright),
      if (settings.isHome)
        MapEntry<String, double>('finestra', windowFactor(h))
      else
        MapEntry<String, double>('altezza', h < 0.5 ? 0.0 : altitudeFactor(altMaxOf(o), settings.travelAltMin)),
      if (settings.urban) MapEntry<String, double>('cielo urbano', o.info.urbanFactor),
    ];
  }

  Future<void> changeSettings(void Function(AppSettings s) change, {bool rescore = true}) async {
    change(settings);
    notifyListeners();
    await settings.save();
    if (rescore) await recompute();
  }

  /// Legge la posizione dal GPS per la trasferta. Restituisce null se è
  /// andata bene, altrimenti il motivo dell'errore.
  Future<String?> refreshGps() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return 'La posizione del telefono è disattivata: attivala e riprova.';
      }
      LocationPermission p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
      if (p == LocationPermission.denied || p == LocationPermission.deniedForever) {
        return 'Permesso di posizione negato: concedilo nelle impostazioni di Android.';
      }
      final Position pos = await Geolocator.getCurrentPosition().timeout(const Duration(seconds: 40));
      await changeSettings((AppSettings s) {
        s.travelLat = pos.latitude;
        s.travelLon = pos.longitude;
        s.travelFix = DateTime.now();
      }, rescore: !settings.isHome);
      return null;
    } on TimeoutException {
      return 'Il GPS non ha trovato la posizione in tempo: riprova all\'aperto.';
    } catch (e) {
      return 'Posizione non disponibile: $e';
    }
  }

  /// Posizione da usare per meteo e stima del cielo: il sito urbano se è
  /// impostato a mano (città scelta), altrimenti il GPS, altrimenti il sito attivo.
  double get weatherLat => settings.forceHome ? settings.homeLat : (fixLat ?? settings.lat);
  double get weatherLon => settings.forceHome ? settings.homeLon : (fixLon ?? settings.lon);

  /// Stima del cielo per il sito urbano impostato a mano.
  SkyEstimate? get homeEstimate => sky.estimate(settings.homeLat, settings.homeLon);

  /// Imposta il sito urbano su una città e (se [force]) lo usa al posto del GPS.
  Future<void> setHomeCity(String name, double lat, double lon, {bool force = true}) async {
    final SkyEstimate? e = sky.estimate(lat, lon);
    await changeSettings((AppSettings s) {
      s.homeName = name;
      s.homeLat = lat;
      s.homeLon = lon;
      if (e != null) s.homeUrban = e.urban;
      if (force) {
        s.forceHome = true;
        s.mode = SiteMode.home;
      }
    });
    siteAutoChosen = false;
    if (settings.weatherEnabled) unawaited(weather.refresh(weatherLat, weatherLon));
  }

  /// Torna a usare la posizione del GPS.
  Future<void> releaseForcedHome() async {
    await changeSettings((AppSettings s) => s.forceHome = false, rescore: false);
    await locateNow();
  }

  Future<void> _startLocation() async {
    await sky.load();
    await weather.loadCached();
    if (settings.forceHome) {
      if (settings.weatherEnabled) unawaited(weather.refresh(weatherLat, weatherLon, silent: true));
      return;
    }
    if (settings.locateAtStart) {
      await locateNow();
    } else if (settings.weatherEnabled) {
      unawaited(weather.refresh(settings.lat, settings.lon, silent: true));
    }
  }

  /// Distanza in km tra due punti (formula dell'emisenoverso).
  static double distanceKm(double lat1, double lon1, double lat2, double lon2) {
    const double r = 6371;
    final double p1 = lat1 * math.pi / 180, p2 = lat2 * math.pi / 180;
    final double dp = p2 - p1, dl = (lon2 - lon1) * math.pi / 180;
    final double a = math.sin(dp / 2) * math.sin(dp / 2) + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) * math.sin(dl / 2);
    return 2 * r * math.asin(math.sqrt(a));
  }

  /// Legge la posizione dal GPS, stima il cielo e (se attivo) sceglie il sito.
  /// La posizione non viene inviata a nessuno; solo le previsioni meteo usano
  /// una posizione arrotondata a circa 10 km.
  Future<void> locateNow() async {
    if (locating) return;
    locating = true;
    fixError = null;
    notifyListeners();
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw const _FixError('posizione del telefono disattivata');
      }
      LocationPermission p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
      if (p == LocationPermission.denied || p == LocationPermission.deniedForever) {
        throw const _FixError('permesso di posizione negato');
      }
      Position? pos = await Geolocator.getLastKnownPosition();
      if (pos != null) _applyFix(pos);
      pos = await Geolocator.getCurrentPosition().timeout(const Duration(seconds: 40));
      _applyFix(pos);
      if (settings.autoSite && !settings.forceHome && fixLat != null) {
        final bool nearHome = distanceKm(fixLat!, fixLon!, settings.homeLat, settings.homeLon) <= 2.0;
        await changeSettings((AppSettings s) {
          if (nearHome) {
            s.mode = SiteMode.home;
          } else {
            s.mode = SiteMode.travel;
            s.travelLat = fixLat;
            s.travelLon = fixLon;
            s.travelFix = fixTime;
            if (fixEstimate != null) s.travelUrban = fixEstimate!.urban;
          }
        });
        siteAutoChosen = true;
      }
    } on _FixError catch (e) {
      fixError = e.message;
    } on TimeoutException {
      fixError = fixLat == null ? 'il GPS non ha trovato la posizione in tempo' : null;
    } catch (e) {
      fixError = 'posizione non disponibile';
    }
    locating = false;
    notifyListeners();
    if (settings.weatherEnabled) {
      unawaited(weather.refresh(weatherLat, weatherLon, silent: true));
    }
  }

  void _applyFix(Position pos) {
    fixLat = pos.latitude;
    fixLon = pos.longitude;
    fixAccuracy = pos.accuracy;
    fixAltitude = pos.altitude;
    fixTime = pos.timestamp;
    fixEstimate = sky.estimate(pos.latitude, pos.longitude);
    notifyListeners();
  }

  Future<void> _initComets() async {
    try {
      comets = await CometStore.loadCached();
      cometsUpdated = await CometStore.lastUpdate();
      notifyListeners();
    } catch (_) {
      // Nessun dato salvato: l'elenco resta vuoto finché non si scarica.
    }
    final DateTime? last = cometsUpdated;
    if (last == null || DateTime.now().difference(last).inDays >= 7) {
      await updateComets(silent: true);
    }
  }

  /// Scarica gli elementi orbitali aggiornati. Con [silent] un errore di rete
  /// non viene mostrato (aggiornamento automatico all'avvio).
  Future<void> updateComets({bool silent = false}) async {
    if (cometsBusy) return;
    cometsBusy = true;
    cometsError = null;
    notifyListeners();
    try {
      comets = await CometStore.download();
      cometsUpdated = DateTime.now();
    } catch (e) {
      if (!silent) cometsError = 'Aggiornamento non riuscito: controlla la connessione ($e).';
    }
    cometsBusy = false;
    notifyListeners();
  }
}

class _FixError implements Exception {
  const _FixError(this.message);
  final String message;
}
