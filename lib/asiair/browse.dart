// "Sfoglia ASIAIR": naviga le cartelle dell'ASIAIR dal telefono e sceglie i file da copiare.
// La Raspberry fa solo `ls` (sola lettura) e, per i file scelti, li copia lei sulla sua microSD
// con la temperatura nel nome. L'ASIAIR non viene mai modificato.

import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import 'asiair_ble.dart';
import 'asiair_protocol.dart';

class AsiairBrowsePage extends StatefulWidget {
  const AsiairBrowsePage({super.key, required this.ble});

  final AsiairBle ble;

  @override
  State<AsiairBrowsePage> createState() => _AsiairBrowsePageState();
}

class _AsiairBrowsePageState extends State<AsiairBrowsePage> {
  final Set<int> _selected = <int>{}; // numeri nell'elenco della Raspberry, solo della pagina mostrata
  String? _selFor; // cartella e pagina a cui si riferisce la selezione

  AsiairBle get ble => widget.ble;

  @override
  void initState() {
    super.initState();
    ble.listing.addListener(_onListing);
    if (ble.connected.value) ble.browseLs();
  }

  @override
  void dispose() {
    ble.listing.removeListener(_onListing);
    super.dispose();
  }

  void _onListing() {
    final AsiairListing? l = ble.listing.value;
    final String key = l == null ? '' : '${l.path}#${l.page}';
    if (key != _selFor) {
      _selected.clear();
      _selFor = key;
    }
    if (mounted) setState(() {});
  }

  static String _size(int b) {
    if (b >= 1 << 20) return '${(b / (1 << 20)).toStringAsFixed(1)} MB';
    if (b >= 1 << 10) return '${(b / (1 << 10)).toStringAsFixed(0)} kB';
    return '$b B';
  }

  static String _when(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(t.day)}/${two(t.month)} ${two(t.hour)}:${two(t.minute)}';
  }

  Future<void> _copySelected(AsiairListing l) async {
    if (_selected.isEmpty) return;
    final int n = _selected.length;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text('Copiare $n file?', style: const TextStyle(color: AppColors.ink)),
        content: Text(
          'La Raspberry li copia dalla cartella "${l.path}" sulla sua microSD, con la temperatura nel nome. '
          'Sull\'ASIAIR non cambia nulla. Un file scattato da meno di 15 minuti aspetta il log della temperatura.',
          style: const TextStyle(color: AppColors.muted),
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Copia')),
        ],
      ),
    );
    if (ok != true) return;
    final List<int> idx = _selected.toList();
    _selected.clear();
    setState(() {});
    await ble.browseGet(idx);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Sfoglia ASIAIR'),
        backgroundColor: AppColors.bg,
        actions: <Widget>[
          IconButton(
            tooltip: 'Aggiorna',
            icon: const Icon(Icons.refresh),
            onPressed: () => ble.browseLs(),
          ),
        ],
      ),
      body: SafeArea(
        child: AnimatedBuilder(
          animation: Listenable.merge(<Listenable>[ble.listing, ble.browseBusy, ble.browseNote, ble.connected]),
          builder: (BuildContext context, Widget? _) {
            final AsiairListing? l = ble.listing.value;
            if (!ble.connected.value && l == null) {
              return const Center(
                child: Text('Collega prima la Raspberry.', style: TextStyle(color: AppColors.muted)),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _pathBar(l),
                if (ble.browseBusy.value) const LinearProgressIndicator(minHeight: 2),
                if (ble.browseNote.value != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Text(ble.browseNote.value!, style: const TextStyle(color: AppColors.amber, fontSize: 13.5)),
                  ),
                Expanded(child: l == null ? _empty() : _list(l)),
                if (l != null) _bottomBar(l),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _empty() => Center(
        child: Text(
          ble.browseBusy.value ? 'Leggo l\'ASIAIR…' : 'Tocca ↻ per leggere l\'ASIAIR.',
          style: const TextStyle(color: AppColors.muted),
        ),
      );

  Widget _pathBar(AsiairListing? l) {
    final bool root = l == null || l.path == '/';
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 16, 4),
      child: Row(
        children: <Widget>[
          IconButton(
            tooltip: 'Cartella superiore',
            icon: const Icon(Icons.arrow_upward, size: 20),
            onPressed: root || ble.browseBusy.value ? null : ble.browseUp,
          ),
          IconButton(
            tooltip: 'Radice',
            icon: const Icon(Icons.home_outlined, size: 20),
            onPressed: root || ble.browseBusy.value ? null : ble.browseRoot,
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              l == null ? '' : (l.path == '/' ? 'eMMC' : 'eMMC/${l.path}'),
              style: kMono.copyWith(color: AppColors.ink, fontSize: 13),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Widget _list(AsiairListing l) {
    if (l.items.isEmpty) {
      return const Center(child: Text('Cartella vuota (o senza file .fit).', style: TextStyle(color: AppColors.muted)));
    }
    return ListView.separated(
      itemCount: l.items.length,
      separatorBuilder: (BuildContext _, int __) => const Divider(height: 1, color: AppColors.line),
      itemBuilder: (BuildContext context, int i) {
        final AsiairEntry e = l.items[i];
        if (e.isDir) {
          return ListTile(
            leading: const Icon(Icons.folder_outlined, color: AppColors.accent),
            title: Text(e.name, style: const TextStyle(color: AppColors.ink)),
            trailing: const Icon(Icons.chevron_right, color: AppColors.outline),
            onTap: ble.browseBusy.value ? null : () => ble.browseCd(e.index),
          );
        }
        final bool sel = _selected.contains(e.index);
        return CheckboxListTile(
          value: e.copied ? true : sel,
          onChanged: e.copied
              ? null
              : (bool? v) => setState(() {
                    if (v == true) {
                      _selected.add(e.index);
                    } else {
                      _selected.remove(e.index);
                    }
                  }),
          controlAffinity: ListTileControlAffinity.leading,
          dense: true,
          title: Text(e.name, style: kMono.copyWith(color: AppColors.ink, fontSize: 12.5)),
          subtitle: Text(
            '${_when(e.time)} · ${_size(e.size)}${e.copied ? ' · già copiato' : ''}',
            style: TextStyle(color: e.copied ? AppColors.q5 : AppColors.muted, fontSize: 12),
          ),
        );
      },
    );
  }

  Widget _bottomBar(AsiairListing l) {
    final bool busy = ble.browseBusy.value;
    final List<AsiairEntry> files = l.items.where((AsiairEntry e) => !e.isDir && !e.copied).toList();
    return Container(
      color: AppColors.surface,
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (l.pages > 1)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                IconButton(
                  onPressed: busy || l.page == 0 ? null : () => ble.browseLs(l.page - 1),
                  icon: const Icon(Icons.chevron_left),
                ),
                Text('pagina ${l.page + 1} di ${l.pages} · ${l.total} voci',
                    style: const TextStyle(color: AppColors.muted, fontSize: 13)),
                IconButton(
                  onPressed: busy || l.page + 1 >= l.pages ? null : () => ble.browseLs(l.page + 1),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
          Row(
            children: <Widget>[
              TextButton(
                onPressed: files.isEmpty
                    ? null
                    : () => setState(() {
                          if (_selected.length == files.length) {
                            _selected.clear();
                          } else {
                            _selected
                              ..clear()
                              ..addAll(files.map((AsiairEntry e) => e.index));
                          }
                        }),
                child: Text(_selected.length == files.length && files.isNotEmpty ? 'Deseleziona' : 'Seleziona pagina'),
              ),
              const Spacer(),
              FilledButton.icon(
                onPressed: busy || _selected.isEmpty ? null : () => _copySelected(l),
                icon: const Icon(Icons.download_outlined, size: 18),
                label: Text(_selected.isEmpty ? 'Copia' : 'Copia ${_selected.length}'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
