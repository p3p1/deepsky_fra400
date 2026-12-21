// Protocollo BLE della Raspberry: righe, istantanee ed eventi.

import 'dart:convert';

import 'package:deepsky_fra400/asiair/asiair_protocol.dart';
import 'package:deepsky_fra400/ble_scan.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('le righe si ricompongono da pacchetti da 20 byte', () {
    final LineAssembler a = LineAssembler();
    final List<int> all = utf8.encode('EV Copiato: Dark 180.0s #0002 12.4°C\nEV Errori: 1 (+1)\n');
    final List<String> out = <String>[];
    for (int i = 0; i < all.length; i += 20) {
      out.addAll(a.add(all.sublist(i, i + 20 > all.length ? all.length : i + 20)));
    }
    expect(out, <String>['EV Copiato: Dark 180.0s #0002 12.4°C', 'EV Errori: 1 (+1)']);
  });

  test('un carattere UTF-8 spezzato tra due pacchetti non si rovina', () {
    final LineAssembler a = LineAssembler();
    final List<int> b = utf8.encode('EV 12.4°C\n'); // ° = 2 byte
    final int cut = b.indexOf(0xC2) + 1; // spezza in mezzo al °
    expect(a.add(b.sublist(0, cut)), isEmpty);
    expect(a.add(b.sublist(cut)), <String>['EV 12.4°C']);
  });

  test('istantanea di stato', () {
    const String line =
        'ST {"v":1,"a":1,"t":21.85,"ta":12,"c":3,"n":1,"lf":"Dark 180.0s #0007 12.3°C","lt":"03:12","e":0,"d":2,"f":123.4}';
    final AsiairLine? m = parseLine(line);
    expect(m, isNotNull);
    final AsiairStatus s = m!.status!;
    expect(s.asiairOk, isTrue);
    expect(s.tamb, 21.85);
    expect(s.tambAgeS, 12);
    expect(s.tambStale, isFalse);
    expect((s.copied, s.notemp, s.deferred, s.errors), (3, 1, 2, 0));
    expect(s.lastFile, 'Dark 180.0s #0007 12.3°C');
    expect(s.freeGb, 123.4);
  });

  test('valori sconosciuti restano sconosciuti, non diventano zero', () {
    final AsiairStatus s = parseLine('ST {"v":1,"a":null,"t":null,"ta":null,"c":0,"n":0,"lf":null,"lt":null,"e":0,"d":0,"f":null}')!.status!;
    expect(s.asiairOk, isNull);
    expect(s.tamb, isNull);
    expect(s.tambAgeS, isNull);
    expect(s.lastFile, isNull);
    expect(s.freeGb, isNull);
  });

  test('sensore fermo oltre 5 minuti', () {
    final AsiairStatus s = parseLine('ST {"v":1,"a":1,"t":20.0,"ta":301,"c":0,"n":0,"e":0,"d":0}')!.status!;
    expect(s.tambStale, isTrue);
  });

  test('rete della Raspberry nello stato (nome Wi-Fi e IP)', () {
    final AsiairStatus s =
        parseLine('ST {"v":1,"a":1,"t":20.0,"ta":5,"c":0,"n":0,"e":0,"d":0,"w":"ASIAIR_ab12","ip":"10.0.0.7"}')!.status!;
    expect(s.ssid, 'ASIAIR_ab12');
    expect(s.ip, '10.0.0.7');
    final AsiairStatus old = parseLine('ST {"v":1,"a":1,"t":20.0,"ta":5,"c":0,"n":0,"e":0,"d":0}')!.status!;
    expect(old.ssid, isNull); // Raspberry con software più vecchio: nessuna rete, nessun errore
    expect(old.ip, isNull);
  });

  test('storico dei file già copiati', () {
    final AsiairLine? m = parseLine('HI 1797170000 S Dark_1.0ms_Bin1_2600MC_0001_Tamb21.8C.fit');
    expect(m!.history, isNotNull);
    expect(m.history!.noTemp, isFalse);
    expect(m.history!.name, 'Dark_1.0ms_Bin1_2600MC_0001_Tamb21.8C.fit');
    expect(m.history!.at.millisecondsSinceEpoch, 1797170000 * 1000);
    expect(m.history!.text, 'Copiato: Dark_1.0ms_Bin1_2600MC_0001_Tamb21.8C.fit');
    final AsiairHistoryItem n = parseLine('HI 1797170001 N Bias_x_0001.fit')!.history!;
    expect(n.text, 'Copiato senza Tamb: Bias_x_0001.fit');
    expect(parseLine('HI abc S x.fit'), isNull);
    expect(parseLine('HI 12 X x.fit'), isNull);
    expect(parseLine('HI 12 S'), isNull);
  });

  test('ogni file copiato è un avviso, con il nome nuovo', () {
    final AsiairEvent e = AsiairEvent(parseLine('EV Copiato: Dark_1.0ms_0001_Tamb21.8C.fit')!.event!, DateTime(2026));
    expect(e.isFile, isTrue);
    expect(e.important, isFalse);
    expect(AsiairEvent(parseLine('EV Rete: ASIAIR_ab12 10.0.0.7')!.event!, DateTime(2026)).isFile, isFalse);
  });

  test('risposte di navigazione: elenco, errori, richiesta accettata', () {
    final AsiairBrowseMsg b = parseLine('LB Autorun/Light/NGC 281 0 2 20')!.browse!;
    expect(b.kind, AsiairBrowseKind.begin);
    expect(b.path, 'Autorun/Light/NGC 281'); // il percorso può avere spazi
    expect((b.page, b.pages, b.total), (0, 2, 20));
    expect(parseLine('LB / 0 1 2')!.browse!.path, '/');

    final AsiairEntry f = parseLine('LI 7 f 52188480 1797174920 Light_NGC 281_1.0ms_0009.fit')!.browse!.entry!;
    expect(f.index, 7);
    expect(f.kind, 'f');
    expect(f.isDir, isFalse);
    expect(f.copied, isFalse);
    expect(f.size, 52188480);
    expect(f.name, 'Light_NGC 281_1.0ms_0009.fit'); // anche col nome con spazi
    expect(f.time.millisecondsSinceEpoch, 1797174920 * 1000);
    expect(parseLine('LI 0 d 0 1797169920 NGC 281')!.browse!.entry!.isDir, isTrue);
    expect(parseLine('LI 3 c 5 1797169920 x.fit')!.browse!.entry!.copied, isTrue);

    expect(parseLine('LE')!.browse!.kind, AsiairBrowseKind.end);
    final AsiairBrowseMsg x = parseLine('LX ASIAIR non raggiungibile: timeout')!.browse!;
    expect((x.kind, x.text), (AsiairBrowseKind.error, 'ASIAIR non raggiungibile: timeout'));
    final AsiairBrowseMsg q = parseLine('GQ 3 1')!.browse!;
    expect((q.kind, q.queued, q.already), (AsiairBrowseKind.queued, 3, 1));
  });

  test('righe di navigazione malformate si ignorano', () {
    expect(parseLine('LB x'), isNull);
    expect(parseLine('LB / a b c'), isNull);
    expect(parseLine('LI 1 x 5 1797169920 n.fit'), isNull); // tipo sconosciuto
    expect(parseLine('LI a f 5 1797169920 n.fit'), isNull);
    expect(parseLine('LI 1 f 5 1797169920'), isNull); // senza nome
    expect(parseLine('GQ 3'), isNull);
  });

  test('lotto di copia e inizio della connessione nello stato', () {
    final AsiairStatus s = parseLine(
            'ST {"v":1,"a":1,"t":20.0,"ta":5,"c":31,"n":0,"e":0,"d":0,"pt":100,"pd":31,"ss":"21:40"}')!
        .status!;
    expect((s.batchTotal, s.batchDone, s.sessionStart), (100, 31, '21:40'));
    expect(s.hasBatch, isTrue);
    expect(s.batchRunning, isTrue);
    final AsiairStatus done = parseLine('ST {"v":1,"a":1,"c":100,"n":0,"e":0,"d":0,"pt":100,"pd":100}')!.status!;
    expect(done.batchRunning, isFalse);
    expect(done.hasBatch, isTrue);
    final AsiairStatus old = parseLine('ST {"v":1,"a":1,"c":3,"n":0,"e":0,"d":0}')!.status!; // Raspberry vecchia
    expect((old.hasBatch, old.batchTotal, old.sessionStart), (false, 0, null));
  });

  test('righe da ignorare: versione ignota, JSON troncato, risposte di testo', () {
    expect(parseLine('ST {"v":2,"a":1}'), isNull);
    expect(parseLine('ST {"v":1,"a":1,"t":2'), isNull);
    expect(parseLine('ASIAIR: collegata'), isNull);
    expect(parseLine('EV '), isNull);
  });

  test('eventi: solo i file copiati sono silenziosi', () {
    expect(AsiairEvent(parseLine('EV Copiato: Bias 32.0us #0001 12.4°C')!.event!, DateTime(2026)).important, isFalse);
    expect(AsiairEvent(parseLine('EV Errori: 1 (+1)')!.event!, DateTime(2026)).important, isTrue);
    expect(AsiairEvent(parseLine('EV ASIAIR non raggiungibile')!.event!, DateTime(2026)).important, isTrue);
  });

  test('lo scan condiviso lo prende uno alla volta e scade da solo', () {
    BleScanLock.release();
    expect(BleScanLock.tryAcquire(const Duration(seconds: 10)), isTrue);
    expect(BleScanLock.tryAcquire(const Duration(seconds: 10)), isFalse);
    BleScanLock.release();
    expect(BleScanLock.tryAcquire(const Duration(milliseconds: 1)), isTrue);
    return Future<void>.delayed(const Duration(milliseconds: 20), () {
      expect(BleScanLock.tryAcquire(const Duration(seconds: 1)), isTrue); // scaduta: libera
      BleScanLock.release();
    });
  });

  test('termometro SwitchBot: riga SB (stessa uscita del servizio Python) e sorgente nello stato', () {
    const String line = 'SB {"m":"AA:BB:CC:DD:EE:01","s":"S","sm":"AA:BB:CC:DD:EE:01","sb":15,'
        '"l":[{"m":"AA:BB:CC:DD:EE:01","mo":"Outdoor Meter","t":-4.2,"h":88,"b":15,"r":-55,"a":0}],'
        '"x":"salvato: AA:BB:CC:DD:EE:01"}';
    final AsiairSwitchbot sb = parseLine(line)!.switchbot!;
    expect((sb.mode, sb.isAuto, sb.source, sb.sourceBatt, sb.note), ('AA:BB:CC:DD:EE:01', false, 'S', 15, 'salvato: AA:BB:CC:DD:EE:01'));
    expect(sb.devices.single.mac, 'AA:BB:CC:DD:EE:01');
    expect((sb.devices.single.temp, sb.devices.single.hum, sb.devices.single.rssi), (-4.2, 88, -55));
    expect(parseLine('SB {"m":"off","s":null,"l":[]}')!.switchbot!.isOff, isTrue);
    expect(parseLine('SB {"l":[]}'), isNull);
    expect(parseLine('SB {"m":"auto"'), isNull);
    final AsiairStatus st = parseLine('ST {"v":1,"a":1,"c":0,"n":0,"e":0,"d":0,"ts":"B"}')!.status!;
    expect((st.tambSource, st.sensorBatt), ('B', null));
    final AsiairStatus st2 = parseLine('ST {"v":1,"a":1,"c":0,"n":0,"e":0,"d":0,"ts":"S","tb":61}')!.status!;
    expect((st2.tambSource, st2.sensorBatt), ('S', 61));
  });
}
