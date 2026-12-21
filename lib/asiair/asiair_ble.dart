// Collegamento Bluetooth alla Raspberry dell'ASIAIR (servizio Nordic UART).
// Solo lettura: l'app chiede lo stato e riceve gli avvisi, non comanda nulla.
//
// Convive con il flat panel: i due collegamenti sono indipendenti (Android ne
// regge più d'uno), si collegano uno alla volta e si dividono lo scan tramite
// BleScanLock. Dopo il primo abbinamento la riconnessione è diretta per ID,
// senza scansione.

import 'dart:async';
import 'dart:convert';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ble_scan.dart';
import 'asiair_protocol.dart';

const String kPiDeviceName = 'ASIAIR-Pi';
const String kNusService = '6e400001-b5a9-f393-e0a9-e50e24dcca9e';
const String kNusRx = '6e400002-b5a9-f393-e0a9-e50e24dcca9e'; // il telefono scrive qui
const String kNusTx = '6e400003-b5a9-f393-e0a9-e50e24dcca9e'; // la Pi notifica da qui
const String kPrefPiId = 'asiair_pi_device_id';
const int kMaxEvents = 500;
const int kHistoryCount = 60; // file già copiati da mostrare appena ci si collega

class AsiairBle {
  final ValueNotifier<bool> connected = ValueNotifier<bool>(false);
  final ValueNotifier<bool> searching = ValueNotifier<bool>(false);
  final ValueNotifier<String> status = ValueNotifier<String>('Non collegata');
  final ValueNotifier<AsiairStatus?> snapshot = ValueNotifier<AsiairStatus?>(null);
  final ValueNotifier<DateTime?> updatedAt = ValueNotifier<DateTime?>(null);
  final ValueNotifier<List<AsiairEvent>> events = ValueNotifier<List<AsiairEvent>>(<AsiairEvent>[]);
  final ValueNotifier<int> unread = ValueNotifier<int>(0);

  // Sfoglia l'ASIAIR (la Raspberry fa `ls` in sola lettura; la copia dei file scelti la fa lei).
  final ValueNotifier<AsiairListing?> listing = ValueNotifier<AsiairListing?>(null);
  final ValueNotifier<bool> browseBusy = ValueNotifier<bool>(false);
  final ValueNotifier<String?> browseNote = ValueNotifier<String?>(null);
  /// Termometro SwitchBot: scelta e sensori visti (risposta a 'sb').
  final ValueNotifier<AsiairSwitchbot?> switchbot = ValueNotifier<AsiairSwitchbot?>(null);
  String? _bPath;
  int _bPage = 0;
  int _bPages = 1;
  int _bTotal = 0;
  List<AsiairEntry>? _bItems;

  /// Chiamata per ogni evento nuovo: la schermata principale mostra l'avviso
  /// quando la sezione Raspberry non è quella aperta.
  void Function(AsiairEvent)? onEvent;

  /// La sezione Raspberry è visibile: gli eventi non contano come "non letti".
  bool visible = false;

  BluetoothDevice? _device;
  BluetoothCharacteristic? _rx;
  StreamSubscription<List<int>>? _notifSub;
  StreamSubscription<BluetoothConnectionState>? _connSub;
  StreamSubscription<List<ScanResult>>? _scanSub;
  Timer? _reconnectTimer;
  Timer? _poll;
  final LineAssembler _lines = LineAssembler();
  String? _knownId;
  bool _userDisconnected = false;
  bool _connecting = false;
  bool _disposed = false;

  Future<void> init() async {
    final SharedPreferences p = await SharedPreferences.getInstance();
    _knownId = p.getString(kPrefPiId);
    if (_knownId != null) {
      status.value = 'Connessione automatica…';
      _reconnectNow();
    }
  }

  bool get hasKnownDevice => _knownId != null;

  Future<void> _perms() async {
    await <Permission>[Permission.bluetoothScan, Permission.bluetoothConnect, Permission.locationWhenInUse].request();
  }

  /// Riconnessione diretta al dispositivo già abbinato (nessuna scansione).
  Future<void> _reconnectNow() async {
    if (_disposed || connected.value || _connecting || _userDisconnected || _knownId == null) return;
    await _perms();
    await _connect(BluetoothDevice.fromId(_knownId!), auto: true);
  }

  void _scheduleReconnect() {
    _reconnectTimer?.cancel();
    if (_disposed || _userDisconnected || _knownId == null) return;
    _reconnectTimer = Timer(const Duration(seconds: 15), _reconnectNow);
  }

  /// Ritorno in primo piano: se non è collegata riprova subito (a meno che
  /// l'utente non abbia premuto "Disconnetti").
  void resume() {
    if (!connected.value && !_connecting) _reconnectNow();
  }

  /// Pulsante "Collega": come resume(), ma vale anche dopo "Disconnetti".
  void connectNow() {
    _userDisconnected = false;
    resume();
  }

  /// Primo abbinamento (o dispositivo dimenticato): cerca "ASIAIR-Pi".
  Future<void> search() async {
    if (_connecting || connected.value) return;
    _userDisconnected = false;
    await _perms();
    if (!BleScanLock.tryAcquire(const Duration(seconds: 11))) {
      status.value = 'Ricerca Bluetooth occupata, riprova tra qualche secondo';
      return;
    }
    status.value = 'Ricerca in corso…';
    searching.value = true;
    _scanSub?.cancel();
    _scanSub = FlutterBluePlus.scanResults.listen((List<ScanResult> results) {
      for (final ScanResult r in results) {
        if (r.device.platformName == kPiDeviceName || r.advertisementData.advName == kPiDeviceName) {
          _scanSub?.cancel();
          FlutterBluePlus.stopScan();
          BleScanLock.release();
          searching.value = false;
          _connect(r.device, auto: false);
          return;
        }
      }
    });
    try {
      await FlutterBluePlus.startScan(timeout: const Duration(seconds: 10));
    } catch (e) {
      BleScanLock.release();
      searching.value = false;
      status.value = 'Errore ricerca: $e';
      return;
    }
    Future<void>.delayed(const Duration(seconds: 11), () {
      if (_disposed || connected.value || _connecting) return;
      _scanSub?.cancel();
      BleScanLock.release();
      if (searching.value) {
        searching.value = false;
        status.value = 'Raspberry non trovata. Controlla che sia accesa e vicina.';
      }
    });
  }

  Future<void> _connect(BluetoothDevice dev, {required bool auto}) async {
    if (_connecting || _disposed) return;
    _connecting = true;
    status.value = auto ? 'Riconnessione…' : 'Connessione…';
    try {
      // Uso personale: licenza gratuita "nonprofit" di flutter_blue_plus (come il flat panel).
      await dev.connect(license: License.nonprofit, timeout: const Duration(seconds: 10));
      _device = dev;
      BluetoothCharacteristic? tx;
      BluetoothCharacteristic? rx;
      for (final BluetoothService s in await dev.discoverServices()) {
        if (s.uuid.toString().toLowerCase() != kNusService) continue;
        for (final BluetoothCharacteristic c in s.characteristics) {
          final String u = c.uuid.toString().toLowerCase();
          if (u == kNusTx) tx = c;
          if (u == kNusRx) rx = c;
        }
      }
      if (tx == null || rx == null) {
        await dev.disconnect();
        status.value = 'Il dispositivo non ha il servizio UART: non è la Raspberry dell\'ASIAIR';
        _connecting = false;
        return;
      }
      _rx = rx;
      _lines.reset();
      await _notifSub?.cancel();
      _notifSub = tx.onValueReceived.listen(_onData);
      await tx.setNotifyValue(true);

      final SharedPreferences p = await SharedPreferences.getInstance();
      await p.setString(kPrefPiId, dev.remoteId.str);
      _knownId = dev.remoteId.str;

      await _connSub?.cancel();
      _connSub = dev.connectionState.listen((BluetoothConnectionState st) {
        if (st == BluetoothConnectionState.disconnected) _onLost();
      });
      connected.value = true;
      status.value = auto ? 'Riconnessa ✓' : 'Collegata ✓';
      _connecting = false;
      // Stato subito, senza aspettare l'istantanea periodica della Pi (15 s).
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await requestStatus();
      await _send('hist $kHistoryCount\n');
      _poll?.cancel();
      _poll = Timer.periodic(const Duration(seconds: 30), (_) {
        if (connected.value) requestStatus();
      });
    } catch (e) {
      _connecting = false;
      status.value = 'Errore: $e';
      if (!_userDisconnected) _scheduleReconnect();
    }
  }

  void _onLost() {
    _poll?.cancel();
    connected.value = false;
    _rx = null;
    if (_userDisconnected || _disposed) {
      status.value = 'Non collegata';
    } else {
      status.value = 'Collegamento perso — riprovo…';
      _scheduleReconnect();
    }
  }

  void _onData(List<int> bytes) {
    for (final String line in _lines.add(bytes)) {
      final AsiairLine? m = parseLine(line);
      if (m == null) continue;
      final AsiairStatus? s = m.status;
      if (s != null) {
        snapshot.value = s;
        updatedAt.value = DateTime.now();
      }
      final String? ev = m.event;
      if (ev != null) _addEvent(AsiairEvent(ev, DateTime.now()));
      final AsiairHistoryItem? h = m.history;
      if (h != null) _history.add(h);
      final AsiairBrowseMsg? b = m.browse;
      if (b != null) _onBrowse(b);
      final AsiairSwitchbot? sb = m.switchbot;
      if (sb != null) switchbot.value = sb;
    }
    // Lo storico arriva a righe: lo unisco all'elenco alla fine del pacchetto, in un colpo solo.
    if (_history.isNotEmpty) {
      _mergeHistory(_history);
      _history.clear();
    }
  }

  final List<AsiairHistoryItem> _history = <AsiairHistoryItem>[];

  void _onBrowse(AsiairBrowseMsg b) {
    switch (b.kind) {
      case AsiairBrowseKind.begin:
        _bPath = b.path;
        _bPage = b.page;
        _bPages = b.pages;
        _bTotal = b.total;
        _bItems = <AsiairEntry>[];
      case AsiairBrowseKind.item:
        _bItems?.add(b.entry!);
      case AsiairBrowseKind.end:
        final List<AsiairEntry>? items = _bItems;
        if (items != null) {
          listing.value = AsiairListing(_bPath ?? '/', _bPage, _bPages, _bTotal, items);
        }
        _bItems = null;
        browseBusy.value = false;
      case AsiairBrowseKind.error:
        browseNote.value = b.text;
        browseBusy.value = false;
      case AsiairBrowseKind.queued:
        browseBusy.value = false;
        browseNote.value = b.queued == 0
            ? 'Già copiati: ${b.already} file'
            : 'In copia: ${b.queued} file${b.already > 0 ? ' (${b.already} già copiati saltati)' : ''}. '
                'Li trovi tra gli avvisi man mano che arrivano.';
    }
  }

  /// Comando di navigazione: la risposta arriva come notifica. Se la Raspberry non risponde entro 25 s si sblocca.
  Future<void> _browseCmd(String cmd) async {
    if (!connected.value) {
      browseNote.value = 'Raspberry non collegata';
      return;
    }
    browseBusy.value = true;
    browseNote.value = null;
    await _send('$cmd\n');
    Future<void>.delayed(const Duration(seconds: 25), () {
      if (browseBusy.value) {
        browseBusy.value = false;
        browseNote.value = 'Nessuna risposta dalla Raspberry';
      }
    });
  }

  /// Rilegge la cartella corrente dall'ASIAIR (pagina 0) o mostra un'altra pagina dall'elenco già letto.
  Future<void> browseLs([int page = 0]) => _browseCmd(page == 0 ? 'ls' : 'ls $page');

  Future<void> browseCd(int index) => _browseCmd('cd $index');

  /// Riavvia ('reboot') o spegne ('shutdown') la Raspberry. Il "ok" è la conferma richiesta dal servizio.
  Future<void> power(String action) {
    assert(action == 'reboot' || action == 'shutdown');
    return _send('$action ok');
  }

  Future<void> browseUp() => _browseCmd('cd ..');

  Future<void> browseRoot() => _browseCmd('cd /');

  /// Chiede la copia dei file con questi numeri (quelli dell'elenco della Raspberry) o di tutti.
  Future<void> browseGet(List<int> indexes, {bool all = false}) {
    if (all) return _browseCmd('get all');
    final List<int> sorted = List<int>.of(indexes)..sort();
    return _browseCmd('get ${sorted.join(',')}');
  }

  /// Aggiunge allo storico gli avvisi dei file che nell'elenco non ci sono ancora (senza contarli come non letti).
  void _mergeHistory(List<AsiairHistoryItem> items) {
    final Set<String> have = events.value.map((AsiairEvent e) => e.text).toSet();
    final List<AsiairEvent> add = <AsiairEvent>[];
    for (final AsiairHistoryItem h in items) {
      if (have.add(h.text)) add.add(AsiairEvent(h.text, h.at));
    }
    if (add.isEmpty) return;
    final List<AsiairEvent> all = <AsiairEvent>[...events.value, ...add];
    all.sort((AsiairEvent a, AsiairEvent b) => b.at.compareTo(a.at));
    if (all.length > kMaxEvents) all.removeRange(kMaxEvents, all.length);
    events.value = all;
  }

  void _addEvent(AsiairEvent e) {
    // Un file già arrivato con lo storico non si ripete.
    if (e.isFile && events.value.any((AsiairEvent x) => x.text == e.text)) return;
    final List<AsiairEvent> list = <AsiairEvent>[e, ...events.value];
    if (list.length > kMaxEvents) list.removeRange(kMaxEvents, list.length);
    events.value = list;
    if (!visible) unread.value = unread.value + 1;
    onEvent?.call(e);
  }

  void clearEvents() {
    events.value = <AsiairEvent>[];
    unread.value = 0;
  }

  void markRead() => unread.value = 0;

  /// Chiede l'istantanea di stato (la risposta arriva come notifica).
  Future<void> requestStatus() => _send('json\n');

  /// Termometro SwitchBot: stato ed elenco dei sensori visti dalla Raspberry.
  Future<void> sbRefresh() => _send('sb\n');

  /// Sceglie il termometro: un MAC, 'auto' (il più vicino) oppure 'off' (solo BMP280).
  Future<void> sbSet(String value) => _send('sb set $value\n');

  /// Chiede alla Raspberry una scansione Bluetooth entro un minuto (serve anche col modo 'off').
  Future<void> sbScan() => _send('sb scan\n');

  /// Manda un comando di sola lettura alla Raspberry (la risposta arriva come notifica).
  Future<void> _send(String cmd) async {
    final BluetoothCharacteristic? rx = _rx;
    if (rx == null || !connected.value) return;
    try {
      final bool noResp = rx.properties.writeWithoutResponse && !rx.properties.write;
      await rx.write(utf8.encode(cmd), withoutResponse: noResp);
    } catch (e) {
      status.value = 'Errore invio: $e';
    }
  }

  void disconnect() {
    _userDisconnected = true;
    _reconnectTimer?.cancel();
    _poll?.cancel();
    _scanSub?.cancel();
    _device?.disconnect();
    connected.value = false;
    searching.value = false;
    status.value = 'Non collegata';
  }

  Future<void> forget() async {
    disconnect();
    _knownId = null;
    snapshot.value = null;
    updatedAt.value = null;
    final SharedPreferences p = await SharedPreferences.getInstance();
    await p.remove(kPrefPiId);
  }

  void dispose() {
    _disposed = true;
    _reconnectTimer?.cancel();
    _poll?.cancel();
    _scanSub?.cancel();
    _notifSub?.cancel();
    _connSub?.cancel();
  }
}

/// Una pagina dell'elenco della cartella dell'ASIAIR che si sta guardando.
class AsiairListing {
  const AsiairListing(this.path, this.page, this.pages, this.total, this.items);

  final String path; // "/" = radice
  final int page;
  final int pages;
  final int total;
  final List<AsiairEntry> items;
}
