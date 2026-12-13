// Un solo scan Bluetooth alla volta, condiviso tra il flat panel e la Raspberry.
//
// flutter_blue_plus ha un unico scan per tutta l'app: se due sezioni lo
// avviano insieme, la prima che trova il suo dispositivo chiama stopScan() e
// ferma anche la ricerca dell'altra. Il blocco dura quanto la ricerca (una
// "concessione" con scadenza), quindi anche se qualcuno si dimentica di
// rilasciarlo non resta mai bloccato.

class BleScanLock {
  BleScanLock._();

  static DateTime? _until;

  /// Prova a prenotare lo scan per [lease]. `false` = lo sta usando un altro.
  static bool tryAcquire(Duration lease) {
    final DateTime now = DateTime.now();
    final DateTime? until = _until;
    if (until != null && now.isBefore(until)) return false;
    _until = now.add(lease);
    return true;
  }

  /// Da chiamare quando la ricerca è finita (trovato o scaduto il tempo).
  static void release() => _until = null;
}
