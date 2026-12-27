// Impostazioni: le due posizioni, i limiti del cielo visibile, la taratura
// della vista AR e le fonti dei dati.

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../astro.dart';
import '../models.dart';
import '../settings.dart';
import '../sky_estimate.dart';
import '../theme.dart';
import '../image_pack.dart';
import '../updater.dart';
import 'catalog_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.state});

  final AppState state;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _name = TextEditingController(text: widget.state.settings.homeName);
  late final TextEditingController _lat = TextEditingController(text: fmt(widget.state.settings.homeLat, 4));
  late final TextEditingController _lon = TextEditingController(text: fmt(widget.state.settings.homeLon, 4));
  String? _homeError;
  final TextEditingController _citySearch = TextEditingController();
  List<CityHit> _cityHits = const <CityHit>[];
  String? _gpsMessage;
  bool _gpsBusy = false;

  @override
  void dispose() {
    _name.dispose();
    _citySearch.dispose();
    _lat.dispose();
    _lon.dispose();
    super.dispose();
  }

  double? _parse(String s) => double.tryParse(s.trim().replaceAll(',', '.'));

  Future<void> _saveHome() async {
    final double? lat = _parse(_lat.text), lon = _parse(_lon.text);
    if (lat == null || lon == null || lat < -90 || lat > 90 || lon < -180 || lon > 180) {
      setState(() => _homeError = 'Scrivi latitudine tra −90 e 90 e longitudine tra −180 e 180, in gradi decimali.');
      return;
    }
    setState(() => _homeError = null);
    await widget.state.changeSettings((AppSettings s) {
      s.homeName = _name.text.trim().isEmpty ? 'Sito urbano' : _name.text.trim();
      s.homeLat = lat;
      s.homeLon = lon;
    });
    if (widget.state.settings.forceHome && widget.state.settings.weatherEnabled) {
      unawaited(widget.state.weather.refresh(widget.state.weatherLat, widget.state.weatherLon));
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Posizione del sito urbano salvata')));
    }
  }

  Future<void> _pickCity(CityHit c) async {
    _name.text = c.name;
    _lat.text = fmt(c.lat, 4);
    _lon.text = fmt(c.lon, 4);
    _citySearch.clear();
    setState(() => _cityHits = const <CityHit>[]);
    FocusScope.of(context).unfocus();
    await widget.state.setHomeCity(c.name, c.lat, c.lon, force: true);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Sito urbano: ${c.name}. Meteo e stima del cielo usano questa città al posto del GPS.')));
    }
  }

  Future<void> _resetHome() async {
    _name.text = kDefaultHomeName;
    _lat.text = fmt(kDefaultHomeLat, 4);
    _lon.text = fmt(kDefaultHomeLon, 4);
    await _saveHome();
  }

  Future<void> _gps() async {
    setState(() {
      _gpsBusy = true;
      _gpsMessage = null;
    });
    final String? err = await widget.state.refreshGps();
    if (!mounted) return;
    setState(() {
      _gpsBusy = false;
      _gpsMessage = err ?? 'Posizione aggiornata.';
    });
  }

  Widget _title(String s) => Padding(
        padding: const EdgeInsets.only(top: 22, bottom: 8),
        child: Text(s, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
      );

  Widget _direction(String label, double value, void Function(double v) onChanged) {
    return DropdownButtonFormField<int>(
      key: ValueKey<String>('$label-${cardinalIndex(value)}'),
      initialValue: cardinalIndex(value),
      decoration: InputDecoration(labelText: label, isDense: true),
      items: <DropdownMenuItem<int>>[
        for (int i = 0; i < 16; i++) DropdownMenuItem<int>(value: i, child: Text('${kCardinal16[i]} · ${(i * 22.5).round()}°')),
      ],
      onChanged: (int? i) {
        if (i != null) onChanged(i * 22.5);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.state,
      builder: (BuildContext context, Widget? _) {
        final AppState st = widget.state;
        final AppSettings s = st.settings;
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: <Widget>[
            const Text('Impostazioni', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
            _title('Sito attivo'),
            Align(alignment: Alignment.centerLeft, child: SiteSwitch(state: st)),
            const SizedBox(height: 6),
            Text(
              'Punteggi, mesi utili e traiettorie sono calcolati per ${s.siteName} '
              '(${fmt(s.lat, 4)}° N, ${fmt(s.lon, 4)}° E).',
              style: const TextStyle(color: AppColors.muted, fontSize: 13),
            ),

            _title('Sito urbano'),
            TextField(
              controller: _citySearch,
              decoration: const InputDecoration(
                labelText: 'Cerca una città',
                hintText: 'es. Roma, Cortona, Campo Imperatore…',
                prefixIcon: Icon(Icons.search),
                isDense: true,
              ),
              onChanged: (String q) => setState(() => _cityHits = st.sky.search(q)),
            ),
            if (_cityHits.isNotEmpty)
              Card(
                margin: const EdgeInsets.only(top: 6),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: <Widget>[
                    for (final CityHit c in _cityHits)
                      ListTile(
                        dense: true,
                        leading: const Icon(Icons.location_city),
                        title: Text(c.country.isEmpty || c.country == 'IT' ? c.name : '${c.name} (${c.country})'),
                        subtitle: Text('${fmt(c.lat, 2)}° · ${fmt(c.lon, 2)}° · ${fmtThousands(c.population)} abitanti'),
                        onTap: () => _pickCity(c),
                      ),
                  ],
                ),
              )
            else if (_citySearch.text.trim().length >= 2)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text('Nessuna località trovata (l\'elenco comprende i centri con almeno 1000 abitanti).',
                    style: TextStyle(color: AppColors.muted, fontSize: 12.5)),
              ),
            const Padding(
              padding: EdgeInsets.only(top: 4, bottom: 6),
              child: Text('La ricerca usa l\'elenco GeoNames dentro l\'app: non serve la rete e non viene inviato nulla.',
                  style: TextStyle(color: AppColors.muted, fontSize: 12)),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Usa il sito urbano al posto del GPS'),
              subtitle: const Text('Meteo astronomico, stima del cielo e striscia in basso usano questa località.'),
              value: s.forceHome,
              onChanged: (bool v) async {
                if (v) {
                  await st.setHomeCity(s.homeName, s.homeLat, s.homeLon, force: true);
                } else {
                  await st.releaseForcedHome();
                }
                if (mounted) setState(() {});
              },
            ),
            TextField(controller: _name, decoration: const InputDecoration(labelText: 'Nome', isDense: true)),
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    controller: _lat,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                    decoration: const InputDecoration(labelText: 'Latitudine (° N)', isDense: true),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _lon,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                    decoration: const InputDecoration(labelText: 'Longitudine (° E)', isDense: true),
                  ),
                ),
              ],
            ),
            if (_homeError != null)
              Padding(padding: const EdgeInsets.only(top: 6), child: Text(_homeError!, style: const TextStyle(color: AppColors.q2, fontSize: 13))),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: <Widget>[
                FilledButton(onPressed: _saveHome, child: const Text('Salva posizione')),
                OutlinedButton(onPressed: _resetHome, child: const Text('Ripristina $kDefaultHomeName')),
              ],
            ),
            const SizedBox(height: 14),
            Text('Altezza utile: da ${s.homeAltMin.round()}° a ${s.homeAltMax.round()}°', style: const TextStyle(fontSize: 13.5)),
            RangeSlider(
              values: RangeValues(s.homeAltMin, s.homeAltMax),
              min: 0,
              max: 90,
              divisions: 18,
              labels: RangeLabels('${s.homeAltMin.round()}°', '${s.homeAltMax.round()}°'),
              onChanged: (RangeValues v) => setState(() {
                s.homeAltMin = v.start;
                s.homeAltMax = v.end;
              }),
              onChangeEnd: (_) => st.changeSettings((AppSettings a) {}),
            ),
            const Text('Settore di cielo visibile, girando in senso orario sulla bussola:', style: TextStyle(fontSize: 13.5)),
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                Expanded(child: _direction('Da', s.homeAzFrom, (double v) => st.changeSettings((AppSettings a) => a.homeAzFrom = v))),
                const SizedBox(width: 10),
                Expanded(child: _direction('A', s.homeAzTo, (double v) => st.changeSettings((AppSettings a) => a.homeAzTo = v == 0 ? 360 : v))),
              ],
            ),
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text('Se "Da" e "A" coincidono vale tutto l\'orizzonte.', style: TextStyle(color: AppColors.muted, fontSize: 12)),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Cielo urbano'),
              subtitle: const Text('Penalizza galassie, nebulose a riflessione e oscure'),
              value: s.homeUrban,
              onChanged: (bool v) => st.changeSettings((AppSettings a) => a.homeUrban = v),
            ),

            _title('Sito rurale'),
            Text(
              s.hasTravelFix
                  ? 'Ultima posizione GPS: ${fmt(s.travelLat!, 4)}° N, ${fmt(s.travelLon!, 4)}° E'
                      '${s.travelFix == null ? '' : ', letta il ${fmtDate(s.travelFix!)} alle ${fmtTime(s.travelFix!)}'}.'
                  : 'Nessuna posizione GPS ancora letta: finché manca, il sito rurale usa le coordinate del sito urbano.',
              style: const TextStyle(fontSize: 13.5),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                onPressed: _gpsBusy ? null : _gps,
                icon: const Icon(Icons.my_location),
                label: Text(_gpsBusy ? 'Leggo il GPS…' : 'Leggi la posizione dal GPS'),
              ),
            ),
            if (_gpsMessage != null)
              Padding(padding: const EdgeInsets.only(top: 6), child: Text(_gpsMessage!, style: const TextStyle(color: AppColors.muted, fontSize: 13))),
            const SizedBox(height: 10),
            Text('Altezza minima: ${s.travelAltMin.round()}°', style: const TextStyle(fontSize: 13.5)),
            Slider(
              value: s.travelAltMin,
              min: 0,
              max: 45,
              divisions: 9,
              label: '${s.travelAltMin.round()}°',
              onChanged: (double v) => setState(() => s.travelAltMin = v),
              onChangeEnd: (_) => st.changeSettings((AppSettings a) {}),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Cielo urbano'),
              subtitle: const Text('Lascialo spento per un sito buio'),
              value: s.travelUrban,
              onChanged: (bool v) => st.changeSettings((AppSettings a) => a.travelUrban = v),
            ),

            _title('Vista AR'),
            for (final bool open in <bool>[false, true]) ...<Widget>[
              Text(
                'Correzione bussola, telefono ${open ? 'aperto' : 'chiuso'}: ${fmt(s.compassOffsetFor(open: open))}°',
                style: const TextStyle(fontSize: 13.5),
              ),
              Slider(
                value: s.compassOffsetFor(open: open).clamp(-30.0, 30.0),
                min: -30,
                max: 30,
                divisions: 120,
                label: '${fmt(s.compassOffsetFor(open: open))}°',
                onChanged: (double v) => setState(() => s.setCompassOffset(v, open: open)),
                onChangeEnd: (_) => st.changeSettings((AppSettings a) {}, rescore: false),
              ),
            ],
            const Text(
              'Si somma alla lettura della bussola del telefono. Comprende la declinazione magnetica '
              '(a Roma circa 4° verso est, valore indicativo) e l\'errore del sensore. Sui pieghevoli i magneti della cerniera '
              'cambiano la lettura tra telefono chiuso e aperto, per questo le correzioni sono due. Tarale dalla vista AR puntando un astro che riconosci.',
              style: TextStyle(color: AppColors.muted, fontSize: 12),
            ),
            const SizedBox(height: 10),
            Text('Campo della fotocamera, telefono chiuso (lato lungo): ${s.cameraFov.round()}° · aperto: si regola nella vista AR', style: const TextStyle(fontSize: 13.5)),
            Slider(
              value: s.cameraFov.clamp(35.0, 100.0),
              min: 35,
              max: 100,
              divisions: 65,
              label: '${s.cameraFov.round()}°',
              onChanged: (double v) => setState(() => s.cameraFov = v),
              onChangeEnd: (_) => st.changeSettings((AppSettings a) {}, rescore: false),
            ),

            _title('Immagini di repertorio'),
            ImagePackPanel(pack: st.images),

            _title('Aggiornamenti'),
            UpdatePanel(updater: st.updater),

            _title('Posizione e privacy'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Rileva la posizione all\'avvio'),
              subtitle: const Text('Per stimare il cielo (urbano o rurale) e mostrarla in basso.'),
              value: st.settings.locateAtStart,
              onChanged: (bool v) => st.changeSettings((AppSettings a) => a.locateAtStart = v, rescore: false),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Scegli il sito in automatico'),
              subtitle: const Text('Entro 2 km dal sito urbano usa quello, altrimenti il GPS con la stima del cielo.'),
              value: st.settings.autoSite,
              onChanged: (bool v) => st.changeSettings((AppSettings a) => a.autoSite = v, rescore: false),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Previsioni meteo (Open-Meteo)'),
              subtitle: const Text('Scarica nuvole, umidità e vento per la zona, nella scheda «Stanotte».'),
              value: st.settings.weatherEnabled,
              onChanged: (bool v) {
                st.changeSettings((AppSettings a) => a.weatherEnabled = v, rescore: false);
                if (v) st.weather.refresh(st.weatherLat, st.weatherLon);
              },
            ),
            const Text(
              'La posizione GPS resta solo sul telefono: la stima del cielo è calcolata qui, senza rete, '
              'e la posizione non viene salvata altrove né inviata a nessuno. Le previsioni meteo, se attive, '
              'chiedono a Open-Meteo i dati di una zona: viene inviata solo la posizione arrotondata a circa 10 km. '
              'Elenco delle località: GeoNames (CC BY 4.0). Previsioni: Open-Meteo (CC BY 4.0).',
              style: TextStyle(color: AppColors.muted, fontSize: 13),
            ),

            _title('Uso senza rete'),
            const Text(
              'Senza internet funzionano: catalogo, punteggi, «Stanotte», traiettorie e cupola, vista AR, '
              'posizione GPS nel sito rurale, dettagli degli oggetti, liste personali e, una volta scaricate, '
              'immagini di repertorio e comete (con gli ultimi elementi orbitali salvati). '
              'La rete serve solo per scaricare immagini, comete aggiornate, previsioni meteo e nuove versioni dell\'app.',
              style: TextStyle(color: AppColors.muted, fontSize: 13),
            ),

            _title('Dati e fonti'),
            Text(
              '${fmtThousands(st.objects.length)} oggetti dal catalogo DSO di Stellarium 3.23 e da OpenNGC (licenza CC BY-SA 4.0). '
              'Sole, Luna e traiettorie sono calcolati sul telefono, senza internet. '
              'Gli elementi orbitali delle comete vengono dal Minor Planet Center e si aggiornano da soli quando c\'è rete. '
              'Distanze e classificazioni da Wikidata (CC0), descrizioni da Wikipedia in italiano (CC BY-SA 4.0): '
              '${fmtThousands(st.details.count)} oggetti con dettagli.',
              style: const TextStyle(color: AppColors.muted, fontSize: 13),
            ),
            const SizedBox(height: 6),
            const Text(
              'Strumento: Askar FRA400 con ASI2600MC Pro. Campo 3,36° × 2,25° a 400 mm; 4,80° × 3,21° con il riduttore 0,7×.',
              style: TextStyle(color: AppColors.muted, fontSize: 13),
            ),
          ],
        );
      },
    );
  }
}

/// Versione installata, controllo e installazione degli aggiornamenti.
class UpdatePanel extends StatelessWidget {
  const UpdatePanel({super.key, required this.updater});

  final UpdateService updater;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: updater,
      builder: (BuildContext context, Widget? _) {
        final UpdateService u = updater;
        final Release? rel = u.latest;
        final String installed = u.installedBuild > 0 ? 'Versione installata: ${u.installedVersion} (build ${u.installedBuild})' : 'Versione installata: non ancora letta';
        String state;
        switch (u.status) {
          case UpdateStatus.checking:
            state = 'Controllo in corso…';
          case UpdateStatus.downloading:
            state = 'Scarico l\'aggiornamento… ${(u.progress * 100).round()}%';
          case UpdateStatus.installing:
            state = 'Apro l\'installazione di Android…';
          case UpdateStatus.available:
            state = 'Disponibile: ${rel?.name ?? ''} (build ${rel?.build ?? ''})';
          case UpdateStatus.upToDate:
            state = rel == null ? 'Nessuna versione pubblicata.' : 'L\'app è aggiornata.';
          case UpdateStatus.error:
          case UpdateStatus.idle:
            state = '';
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(installed, style: const TextStyle(fontSize: 13.5)),
            if (state.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(state, style: const TextStyle(color: AppColors.muted, fontSize: 13))),
            if (u.status == UpdateStatus.downloading)
              Padding(padding: const EdgeInsets.only(top: 6), child: LinearProgressIndicator(value: u.progress > 0 ? u.progress : null)),
            if (u.message != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(u.message!, style: TextStyle(color: u.status == UpdateStatus.error ? AppColors.q2 : AppColors.muted, fontSize: 13)),
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                OutlinedButton.icon(
                  onPressed: u.busy ? null : () => u.check(),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Controlla aggiornamenti'),
                ),
                if (u.updateAvailable)
                  FilledButton.icon(
                    onPressed: u.busy ? null : u.downloadAndInstall,
                    icon: const Icon(Icons.system_update),
                    label: const Text('Scarica e installa'),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              'Le versioni nuove vengono pubblicate sul repository GitHub a ogni modifica e si installano sopra quella '
              'presente, senza perdere impostazioni e collegamenti. L\'app controlla da sola all\'avvio quando c\'è internet.',
              style: TextStyle(color: AppColors.muted, fontSize: 12),
            ),
          ],
        );
      },
    );
  }
}

/// Scaricamento, aggiornamento ed eliminazione del pacchetto immagini.
class ImagePackPanel extends StatelessWidget {
  const ImagePackPanel({super.key, required this.pack});

  final ImagePack pack;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: pack,
      builder: (BuildContext context, Widget? _) {
        final ImagePack p = pack;
        final bool downloading = p.status == PackStatus.downloading;
        final String size = p.available != null && p.available!.binSize > 0 ? ' (${fmtMegabytes(p.available!.binSize)})' : '';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              p.installed
                  ? 'Sul telefono: ${fmtCount(p.count)} immagini, ${fmtMegabytes(p.installedBytes)}'
                      '${p.installedDate != null ? ', create il ${p.installedDate!.day} ${kMonthsShort[p.installedDate!.month - 1]} ${p.installedDate!.year}' : ''}.'
                  : 'Le immagini non sono ancora sul telefono.',
              style: const TextStyle(fontSize: 13.5),
            ),
            if (p.installed && !p.complete && !p.updateAvailable)
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text('Pacchetto parziale: GitHub sta ancora scaricando le altre immagini. Premi «Controlla» più tardi.',
                    style: TextStyle(color: AppColors.muted, fontSize: 13)),
              ),
            if (p.installed && p.updateAvailable)
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text('È disponibile un pacchetto più recente.', style: TextStyle(color: AppColors.accent, fontSize: 13)),
              ),
            if (downloading) ...<Widget>[
              const SizedBox(height: 6),
              LinearProgressIndicator(value: p.progress > 0 ? p.progress : null),
              const SizedBox(height: 2),
              Text('Scarico… ${(p.progress * 100).round()}%', style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
            ],
            if (p.message != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(p.message!, style: TextStyle(color: p.status == PackStatus.error ? AppColors.q2 : AppColors.muted, fontSize: 13)),
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                if (!p.installed || p.updateAvailable)
                  FilledButton.icon(
                    onPressed: p.busy ? null : p.download,
                    icon: const Icon(Icons.download),
                    label: Text(p.installed ? 'Aggiorna le immagini$size' : 'Scarica le immagini$size'),
                  ),
                OutlinedButton.icon(
                  onPressed: p.busy ? null : () => p.check(),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Controlla'),
                ),
                if (p.installed)
                  TextButton.icon(
                    onPressed: p.busy ? null : p.delete,
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Elimina'),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              'Un\'immagine per ogni oggetto del catalogo, presa dalle survey fotografiche del cielo (Digitized Sky Survey, '
              'Pan-STARRS, Mellinger) tramite il CDS di Strasburgo. Si scarica una volta, meglio in WiFi, e poi funziona anche senza rete.',
              style: TextStyle(color: AppColors.muted, fontSize: 12),
            ),
          ],
        );
      },
    );
  }
}
