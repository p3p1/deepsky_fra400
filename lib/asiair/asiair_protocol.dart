// Protocollo del servizio BLE della Raspberry (Nordic UART): righe di testo
// terminate da '\n'. Solo logica, nessun Bluetooth: si prova con i test.
//
//   ST {json}   istantanea di stato (chiavi corte, vedi AsiairStatus.fromJson)
//   EV testo    evento (file copiato col nome nuovo, errore, ASIAIR persa, rete cambiata, ...)
//   HI ora S|N nome   storico: file già copiati (ora = secondi unix; S = con Tamb, N = senza)
//   SB {json}   termometro SwitchBot: modo scelto, sorgente della Tamb e termometri visti (vedi AsiairSwitchbot)
//   altro       risposta ai comandi di testo (status, log, last, temp): ignorata qui

import 'dart:convert';

/// Ricompone le righe a partire dai pacchetti BLE da 20 byte, senza spezzare
/// i caratteri UTF-8 (un "°" può arrivare a cavallo di due pacchetti).
class LineAssembler {
  final List<int> _buf = <int>[];

  /// Aggiunge un pacchetto e ritorna le righe complete (senza '\n').
  List<String> add(List<int> bytes) {
    final List<String> out = <String>[];
    for (final int b in bytes) {
      if (b == 10) {
        final String line = utf8.decode(_buf, allowMalformed: true).replaceAll('\r', '').trim();
        _buf.clear();
        if (line.isNotEmpty) out.add(line);
      } else {
        _buf.add(b);
        // Difesa: una riga senza fine non deve crescere senza limite.
        if (_buf.length > 4096) _buf.clear();
      }
    }
    return out;
  }

  void reset() => _buf.clear();
}

class AsiairStatus {
  const AsiairStatus({
    required this.asiairOk,
    required this.tamb,
    required this.tambAgeS,
    required this.copied,
    required this.notemp,
    required this.lastFile,
    required this.lastTime,
    required this.errors,
    required this.deferred,
    required this.freeGb,
    this.ssid,
    this.ip,
    this.batchTotal = 0,
    this.batchDone = 0,
    this.sessionStart,
    this.tambSource,
    this.sensorBatt,
  });

  /// `null` = sconosciuto (la Pi non ha ancora letto l'ASIAIR da questo avvio).
  final bool? asiairOk;
  final double? tamb;
  final int? tambAgeS;
  final int copied; // file copiati dalla connessione (sessione) della Raspberry all'ASIAIR
  final int notemp; // di questi, senza temperatura
  final String? lastFile;
  final String? lastTime; // "HH:MM", ora della Raspberry
  final int errors;
  final int deferred;
  final double? freeGb;
  final String? ssid; // rete Wi-Fi a cui è collegata la Raspberry
  final String? ip; // suo indirizzo IP
  final int batchTotal; // file identificati da copiare nel lotto in corso
  final int batchDone; // di cui già copiati
  final String? sessionStart; // "HH:MM": inizio della connessione corrente all'ASIAIR
  final String? tambSource; // 'S' = termometro SwitchBot, 'B' = BMP280 (ripiego), null = non noto
  final int? sensorBatt; // batteria % dello SwitchBot (solo con tambSource 'S')

  /// C'è un lotto di copia (in corso o appena finito).
  bool get hasBatch => batchTotal > 0;
  bool get batchRunning => batchTotal > 0 && batchDone < batchTotal;

  /// Campione di temperatura più vecchio di 5 minuti: il logger scrive ogni minuto.
  bool get tambStale => tambAgeS != null && tambAgeS! > 300;

  static AsiairStatus? fromJson(Map<String, dynamic> j) {
    if (j['v'] != 1) return null; // versione del protocollo che non conosco
    int asInt(Object? v) => v is num ? v.toInt() : 0;
    double? asDouble(Object? v) => v is num ? v.toDouble() : null;
    final Object? a = j['a'];
    return AsiairStatus(
      asiairOk: a is num ? a != 0 : null,
      tamb: asDouble(j['t']),
      tambAgeS: j['ta'] is num ? (j['ta'] as num).toInt() : null,
      copied: asInt(j['c']),
      notemp: asInt(j['n']),
      lastFile: j['lf'] is String ? j['lf'] as String : null,
      lastTime: j['lt'] is String ? j['lt'] as String : null,
      errors: asInt(j['e']),
      deferred: asInt(j['d']),
      freeGb: asDouble(j['f']),
      ssid: j['w'] is String ? j['w'] as String : null,
      ip: j['ip'] is String ? j['ip'] as String : null,
      batchTotal: asInt(j['pt']),
      batchDone: asInt(j['pd']),
      sessionStart: j['ss'] is String ? j['ss'] as String : null,
      tambSource: j['ts'] == 'S' || j['ts'] == 'B' ? j['ts'] as String : null,
      sensorBatt: j['tb'] is num ? (j['tb'] as num).toInt() : null,
    );
  }
}

class AsiairEvent {
  AsiairEvent(this.text, this.at);

  final String text;
  final DateTime at;

  bool get isFile => text.startsWith('Copiato');

  /// I file copiati sono la routine della notte: vanno in elenco ma non
  /// disturbano. Tutto il resto (errori, ASIAIR persa, spazio, sensore) sì.
  bool get important => !text.startsWith('Copiato');
}

/// Un file già copiato, dallo storico della Raspberry.
class AsiairHistoryItem {
  const AsiairHistoryItem(this.at, this.noTemp, this.name);

  final DateTime at;
  final bool noTemp; // copiato senza temperatura
  final String name; // nome nuovo (con _Tamb..C se la temperatura c'era)

  /// Stessa frase che la Raspberry manda in diretta per un file nuovo.
  String get text => noTemp ? 'Copiato senza Tamb: $name' : 'Copiato: $name';
}

/// Una voce dell'elenco dell'ASIAIR (cartella o file) nella schermata "Sfoglia".
class AsiairEntry {
  const AsiairEntry(this.index, this.kind, this.size, this.time, this.name);

  final int index; // numero nell'elenco della Raspberry: è quello che si manda con cd/get
  final String kind; // d = cartella, f = file, c = file già copiato
  final int size;
  final DateTime time;
  final String name;

  bool get isDir => kind == 'd';
  bool get copied => kind == 'c';
}

/// Risposte della Raspberry ai comandi ls / cd / get.
enum AsiairBrowseKind { begin, item, end, error, queued }

class AsiairBrowseMsg {
  const AsiairBrowseMsg.begin(this.path, this.page, this.pages, this.total)
      : kind = AsiairBrowseKind.begin,
        entry = null,
        text = null,
        queued = 0,
        already = 0;
  const AsiairBrowseMsg.item(this.entry)
      : kind = AsiairBrowseKind.item,
        path = null,
        page = 0,
        pages = 0,
        total = 0,
        text = null,
        queued = 0,
        already = 0;
  const AsiairBrowseMsg.end()
      : kind = AsiairBrowseKind.end,
        path = null,
        page = 0,
        pages = 0,
        total = 0,
        entry = null,
        text = null,
        queued = 0,
        already = 0;
  const AsiairBrowseMsg.error(this.text)
      : kind = AsiairBrowseKind.error,
        path = null,
        page = 0,
        pages = 0,
        total = 0,
        entry = null,
        queued = 0,
        already = 0;
  const AsiairBrowseMsg.queued(this.queued, this.already)
      : kind = AsiairBrowseKind.queued,
        path = null,
        page = 0,
        pages = 0,
        total = 0,
        entry = null,
        text = null;

  final AsiairBrowseKind kind;
  final String? path; // begin: cartella corrente ("/" = radice)
  final int page;
  final int pages;
  final int total;
  final AsiairEntry? entry;
  final String? text; // error
  final int queued; // queued: file messi in coda
  final int already; // queued: file già copiati, saltati
}

/// Un termometro SwitchBot visto dalla Raspberry nell'ultima scansione Bluetooth.
class AsiairSbDevice {
  const AsiairSbDevice({required this.mac, this.model, this.temp, this.hum, this.batt, this.rssi, this.ageS});

  final String mac;
  final String? model;
  final double? temp;
  final int? hum;
  final int? batt;
  final int? rssi;
  final int? ageS;
}

/// Risposta 'SB {json}': quale termometro usa la Raspberry per la Tamb.
class AsiairSwitchbot {
  const AsiairSwitchbot({required this.mode, required this.devices, this.source, this.sourceMac, this.sourceBatt, this.note});

  /// 'auto' (il più vicino), 'off' (solo BMP280) oppure il MAC scelto.
  final String mode;
  final List<AsiairSbDevice> devices;
  final String? source; // 'S' | 'B' | null
  final String? sourceMac;
  final int? sourceBatt;
  final String? note; // esito dell'ultimo comando (salvato, valore non valido, ...)

  bool get isAuto => mode == 'auto';
  bool get isOff => mode == 'off';

  static AsiairSwitchbot? fromJson(Map<String, dynamic> j) {
    final Object? m = j['m'];
    if (m is! String) return null;
    int? asInt(Object? v) => v is num ? v.toInt() : null;
    final List<AsiairSbDevice> devs = <AsiairSbDevice>[];
    final Object? l = j['l'];
    if (l is List) {
      for (final Object? d in l) {
        if (d is Map<String, dynamic> && d['m'] is String) {
          devs.add(AsiairSbDevice(
            mac: d['m'] as String,
            model: d['mo'] is String ? d['mo'] as String : null,
            temp: d['t'] is num ? (d['t'] as num).toDouble() : null,
            hum: asInt(d['h']),
            batt: asInt(d['b']),
            rssi: asInt(d['r']),
            ageS: asInt(d['a']),
          ));
        }
      }
    }
    return AsiairSwitchbot(
      mode: m,
      devices: devs,
      source: j['s'] == 'S' || j['s'] == 'B' ? j['s'] as String : null,
      sourceMac: j['sm'] is String ? j['sm'] as String : null,
      sourceBatt: asInt(j['sb']),
      note: j['x'] is String ? j['x'] as String : null,
    );
  }
}

/// Risultato dell'interpretazione di una riga.
class AsiairLine {
  const AsiairLine.status(this.status)
      : event = null,
        history = null,
        browse = null,
        switchbot = null;
  const AsiairLine.event(this.event)
      : status = null,
        history = null,
        browse = null,
        switchbot = null;
  const AsiairLine.history(this.history)
      : status = null,
        event = null,
        browse = null,
        switchbot = null;
  const AsiairLine.browse(this.browse)
      : status = null,
        event = null,
        history = null,
        switchbot = null;
  const AsiairLine.switchbot(this.switchbot)
      : status = null,
        event = null,
        history = null,
        browse = null;

  final AsiairSwitchbot? switchbot;
  final AsiairStatus? status;
  final String? event;
  final AsiairHistoryItem? history;
  final AsiairBrowseMsg? browse;
}

AsiairBrowseMsg? _parseBrowse(String line) {
  if (line.startsWith('LB ')) {
    // LB <percorso, può avere spazi> <pagina> <pagine> <totale>: i tre numeri sono in fondo
    final List<String> p = line.substring(3).trim().split(' ');
    if (p.length < 4) return null;
    final int? page = int.tryParse(p[p.length - 3]);
    final int? pages = int.tryParse(p[p.length - 2]);
    final int? total = int.tryParse(p[p.length - 1]);
    if (page == null || pages == null || total == null) return null;
    return AsiairBrowseMsg.begin(p.sublist(0, p.length - 3).join(' '), page, pages, total);
  }
  if (line.startsWith('LI ')) {
    // LI <n> <d|f|c> <dimensione> <ora_unix> <nome, può avere spazi>
    final List<String> p = line.substring(3).split(' ');
    if (p.length < 5) return null;
    final int? n = int.tryParse(p[0]);
    final int? size = int.tryParse(p[2]);
    final int? sec = int.tryParse(p[3]);
    if (n == null || size == null || sec == null || p[1].length != 1 || !'dfc'.contains(p[1])) return null;
    final String name = p.sublist(4).join(' ');
    if (name.isEmpty) return null;
    return AsiairBrowseMsg.item(AsiairEntry(n, p[1], size, DateTime.fromMillisecondsSinceEpoch(sec * 1000), name));
  }
  if (line == 'LE') return const AsiairBrowseMsg.end();
  if (line.startsWith('LX ')) return AsiairBrowseMsg.error(line.substring(3).trim());
  if (line.startsWith('GQ ')) {
    final List<String> p = line.substring(3).trim().split(' ');
    if (p.length != 2) return null;
    final int? q = int.tryParse(p[0]);
    final int? a = int.tryParse(p[1]);
    return q == null || a == null ? null : AsiairBrowseMsg.queued(q, a);
  }
  return null;
}

/// Interpreta una riga; `null` per le righe che l'app non usa (risposte di
/// testo ai comandi) o malformate.
AsiairLine? parseLine(String line) {
  if (line.startsWith('ST ')) {
    try {
      final Object? j = jsonDecode(line.substring(3));
      if (j is Map<String, dynamic>) {
        final AsiairStatus? s = AsiairStatus.fromJson(j);
        if (s != null) return AsiairLine.status(s);
      }
    } on FormatException {
      // riga troncata: la prossima istantanea arriva entro 15 s
    }
    return null;
  }
  if (line.startsWith('SB ')) {
    try {
      final Object? j = jsonDecode(line.substring(3));
      if (j is Map<String, dynamic>) {
        final AsiairSwitchbot? sb = AsiairSwitchbot.fromJson(j);
        if (sb != null) return AsiairLine.switchbot(sb);
      }
    } on FormatException {
      // riga troncata: basta richiederla
    }
    return null;
  }
  if (line.startsWith('EV ')) {
    final String t = line.substring(3).trim();
    return t.isEmpty ? null : AsiairLine.event(t);
  }
  if (line.startsWith('HI ')) {
    final List<String> p = line.substring(3).trim().split(' ');
    if (p.length < 3) return null;
    final int? sec = int.tryParse(p[0]);
    if (sec == null || (p[1] != 'S' && p[1] != 'N')) return null;
    final String name = p.sublist(2).join(' ');
    if (name.isEmpty) return null;
    return AsiairLine.history(AsiairHistoryItem(DateTime.fromMillisecondsSinceEpoch(sec * 1000), p[1] == 'N', name));
  }
  final AsiairBrowseMsg? b = _parseBrowse(line);
  return b == null ? null : AsiairLine.browse(b);
}
