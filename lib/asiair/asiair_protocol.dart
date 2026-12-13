// Protocollo del servizio BLE della Raspberry (Nordic UART): righe di testo
// terminate da '\n'. Solo logica, nessun Bluetooth: si prova con i test.
//
//   ST {json}   istantanea di stato (chiavi corte, vedi AsiairStatus.fromJson)
//   EV testo    evento (file copiato col nome nuovo, errore, ASIAIR persa, rete cambiata, ...)
//   HI ora S|N nome   storico: file già copiati (ora = secondi unix; S = con Tamb, N = senza)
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
  });

  /// `null` = sconosciuto (la Pi non ha ancora letto l'ASIAIR da questo avvio).
  final bool? asiairOk;
  final double? tamb;
  final int? tambAgeS;
  final int copied; // file copiati nelle ultime 24 h
  final int notemp; // di questi, senza temperatura
  final String? lastFile;
  final String? lastTime; // "HH:MM", ora della Raspberry
  final int errors;
  final int deferred;
  final double? freeGb;
  final String? ssid; // rete Wi-Fi a cui è collegata la Raspberry
  final String? ip; // suo indirizzo IP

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

/// Risultato dell'interpretazione di una riga.
class AsiairLine {
  const AsiairLine.status(this.status)
      : event = null,
        history = null;
  const AsiairLine.event(this.event)
      : status = null,
        history = null;
  const AsiairLine.history(this.history)
      : status = null,
        event = null;

  final AsiairStatus? status;
  final String? event;
  final AsiairHistoryItem? history;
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
  return null;
}
