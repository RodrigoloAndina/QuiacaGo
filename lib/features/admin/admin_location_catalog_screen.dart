import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../core/constants/app_constants.dart';
import '../../services/google_maps_link_parser.dart';
import '../../services/map_tile_service.dart';
import '../../services/supabase_service.dart';

class AdminLocationCatalogScreen extends StatefulWidget {
  const AdminLocationCatalogScreen({super.key});

  @override
  State<AdminLocationCatalogScreen> createState() =>
      _AdminLocationCatalogScreenState();
}

class _AdminLocationCatalogScreenState
    extends State<AdminLocationCatalogScreen> {
  final _link = TextEditingController();
  final _name = TextEditingController();
  final _address = TextEditingController();
  final _aliases = TextEditingController();
  final _latitude = TextEditingController();
  final _longitude = TextEditingController();
  final _mapController = MapController();
  var _category = 'public_place';
  var _loading = false;
  String? _error;
  List<Map<String, dynamic>> _locations = [];
  LatLng? _selectedPoint;

  static const _categories = {
    'public_place': 'Punto público',
    'health': 'Salud',
    'education': 'Educación',
    'transport': 'Transporte',
    'commerce': 'Comercio',
    'neighborhood': 'Barrio',
    'tourism': 'Turismo',
    'government': 'Organismo público',
    'other': 'Otro',
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await SupabaseService()
          .client
          .from('public_location_catalog')
          .select()
          .order('priority', ascending: false)
          .order('name');
      if (mounted) {
        setState(() => _locations = List<Map<String, dynamic>>.from(data));
        WidgetsBinding.instance.addPostFrameCallback((_) => _fitCatalog());
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'El catálogo todavía no está instalado. Ejecutá supabase/public_location_catalog.sql.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  LatLng? _catalogPoint(Map<String, dynamic> location) {
    final lat = double.tryParse(location['latitude']?.toString() ?? '');
    final lng = double.tryParse(location['longitude']?.toString() ?? '');
    return lat == null || lng == null ? null : LatLng(lat, lng);
  }

  void _fitCatalog() {
    if (!mounted) return;
    final points = _locations.map(_catalogPoint).whereType<LatLng>().toList();
    if (points.isEmpty) return;
    if (points.length == 1) {
      _mapController.move(points.first, 16);
      return;
    }
    _mapController.fitCamera(CameraFit.bounds(
      bounds: LatLngBounds.fromPoints(points),
      padding: const EdgeInsets.all(48),
      maxZoom: 16,
    ));
  }

  void _extract() {
    final point = GoogleMapsLinkParser.parse(_link.text);
    if (point == null) {
      _message(
          'No encontré coordenadas. Abrí el lugar en Google Maps y copiá el enlace completo.');
      return;
    }
    if (!GoogleMapsLinkParser.isInOperatingRegion(point)) {
      _message('El punto está fuera de la región operativa permitida.');
      return;
    }
    setState(() {
      _latitude.text = point.latitude.toStringAsFixed(7);
      _longitude.text = point.longitude.toStringAsFixed(7);
      _selectedPoint = point;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _mapController.move(point, 16);
    });
    _message('Coordenadas extraídas correctamente.', success: true);
  }

  void _selectPoint(LatLng point) {
    if (!GoogleMapsLinkParser.isInOperatingRegion(point)) {
      _message('El punto está fuera de la región operativa permitida.');
      return;
    }
    setState(() {
      _selectedPoint = point;
      _latitude.text = point.latitude.toStringAsFixed(7);
      _longitude.text = point.longitude.toStringAsFixed(7);
    });
  }

  void _syncPointFromFields() {
    final lat = double.tryParse(_latitude.text.trim());
    final lng = double.tryParse(_longitude.text.trim());
    if (lat == null || lng == null) return;
    final point = LatLng(lat, lng);
    if (!GoogleMapsLinkParser.isInOperatingRegion(point)) return;
    setState(() => _selectedPoint = point);
    _mapController.move(point, 16);
  }

  Future<void> _save() async {
    final lat = double.tryParse(_latitude.text.trim());
    final lng = double.tryParse(_longitude.text.trim());
    if (_name.text.trim().length < 2 ||
        _address.text.trim().length < 3 ||
        lat == null ||
        lng == null) {
      _message('Completá nombre, dirección y coordenadas válidas.');
      return;
    }
    final point =
        GoogleMapsLinkParser.parse('https://maps.google.com/?q=$lat,$lng');
    if (point == null || !GoogleMapsLinkParser.isInOperatingRegion(point)) {
      _message('Las coordenadas están fuera de la región operativa.');
      return;
    }
    setState(() => _loading = true);
    try {
      await SupabaseService().client.from('public_location_catalog').insert({
        'name': _name.text.trim(),
        'address': _address.text.trim(),
        'aliases': _aliases.text
            .split(',')
            .map((value) => value.trim())
            .where((value) => value.isNotEmpty)
            .toList(),
        'category': _category,
        'latitude': lat,
        'longitude': lng,
        'priority': 100,
      });
      for (final controller in [
        _link,
        _name,
        _address,
        _aliases,
        _latitude,
        _longitude
      ]) {
        controller.clear();
      }
      await _load();
      if (mounted) setState(() => _selectedPoint = null);
      _message('Punto público guardado.', success: true);
    } catch (_) {
      _message('No se pudo guardar. Revisá permisos o datos duplicados.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _toggle(Map<String, dynamic> location) async {
    await SupabaseService().client.from('public_location_catalog').update(
        {'enabled': location['enabled'] != true}).eq('id', location['id']);
    await _load();
  }

  void _message(String message, {bool success = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: success ? Colors.green.shade700 : null,
    ));
  }

  @override
  void dispose() {
    for (final controller in [
      _link,
      _name,
      _address,
      _aliases,
      _latitude,
      _longitude
    ]) {
      controller.dispose();
    }
    _mapController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Catálogo regional'),
          actions: [
            IconButton(
                tooltip: 'Actualizar',
                onPressed: _loading ? null : _load,
                icon: const Icon(LucideIcons.refreshCw)),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Pegá el enlace completo de un lugar público. Las coordenadas se extraen en el dispositivo sin consumir la API de Google.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _link,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Enlace de Google Maps',
                prefixIcon: Icon(LucideIcons.externalLink),
              ),
            ),
            FilledButton.icon(
              onPressed: _extract,
              icon: const Icon(LucideIcons.mapPin),
              label: const Text('Extraer coordenadas'),
            ),
            const SizedBox(height: 12),
            TextField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Nombre público')),
            TextField(
                controller: _address,
                decoration:
                    const InputDecoration(labelText: 'Dirección visible')),
            TextField(
                controller: _aliases,
                decoration: const InputDecoration(
                    labelText: 'Alias separados por coma')),
            DropdownButtonFormField<String>(
              initialValue: _category,
              decoration: const InputDecoration(labelText: 'Categoría'),
              items: _categories.entries
                  .map((entry) => DropdownMenuItem(
                      value: entry.key, child: Text(entry.value)))
                  .toList(),
              onChanged: (value) {
                if (value != null) setState(() => _category = value);
              },
            ),
            Row(children: [
              Expanded(
                  child: TextField(
                      controller: _latitude,
                      onChanged: (_) => _syncPointFromFields(),
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Latitud'))),
              const SizedBox(width: 12),
              Expanded(
                  child: TextField(
                      controller: _longitude,
                      onChanged: (_) => _syncPointFromFields(),
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration:
                          const InputDecoration(labelText: 'Longitud'))),
            ]),
            const SizedBox(height: 12),
            Text('Ubicación en OpenStreetMap',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            const Text(
                'Los pines azules son destinos guardados. El pin rojo es el punto nuevo; también podés tocar el mapa para ajustarlo.'),
            const SizedBox(height: 8),
            SizedBox(
              height: 320,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: FlutterMap(
                  mapController: _mapController,
                  options: MapOptions(
                    initialCenter: const LatLng(
                        AppConstants.laQuiacaLat, AppConstants.laQuiacaLng),
                    initialZoom: 14,
                    onTap: (_, point) => _selectPoint(point),
                  ),
                  children: [
                    TileLayer(
                      urlTemplate: MapTileService.urlTemplate,
                      userAgentPackageName: 'com.quiacago.admin',
                    ),
                    MarkerLayer(
                      markers: _locations
                          .map((location) {
                            final point = _catalogPoint(location);
                            if (point == null) return null;
                            final enabled = location['enabled'] == true;
                            return Marker(
                              point: point,
                              width: 44,
                              height: 44,
                              alignment: Alignment.topCenter,
                              child: Tooltip(
                                message:
                                    location['name']?.toString() ?? 'Destino',
                                child: Icon(Icons.location_pin,
                                    size: 44,
                                    color: enabled ? Colors.blue : Colors.grey),
                              ),
                            );
                          })
                          .whereType<Marker>()
                          .toList(),
                    ),
                    if (_selectedPoint != null)
                      MarkerLayer(markers: [
                        Marker(
                          point: _selectedPoint!,
                          width: 52,
                          height: 52,
                          alignment: Alignment.topCenter,
                          child: const Icon(Icons.location_pin,
                              size: 52, color: Colors.red),
                        ),
                      ]),
                    const RichAttributionWidget(attributions: [
                      TextSourceAttribution(MapTileService.attribution),
                    ]),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _loading ? null : _save,
              icon: const Icon(LucideIcons.save),
              label: const Text('Guardar punto público'),
            ),
            if (_loading) const LinearProgressIndicator(),
            if (_error != null)
              Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(_error!)),
            const Divider(height: 32),
            Text('Puntos cargados (${_locations.length})',
                style: Theme.of(context).textTheme.titleMedium),
            for (final location in _locations)
              Card(
                  child: SwitchListTile(
                value: location['enabled'] == true,
                onChanged: (_) => _toggle(location),
                title: Text(location['name']?.toString() ?? ''),
                subtitle: Text('${location['address']}\n'
                    '${location['latitude']}, ${location['longitude']}'),
                isThreeLine: true,
              )),
          ],
        ),
      );
}
