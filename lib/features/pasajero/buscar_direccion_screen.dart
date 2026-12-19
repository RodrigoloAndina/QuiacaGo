import 'package:lucide_icons/lucide_icons.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../../core/widgets/google_pilot_map.dart';
import '../../core/widgets/responsive_form_body.dart';
import '../../services/address_search_service.dart';

class DireccionElegida {
  const DireccionElegida(this.address, {this.point});

  final String address;
  final LatLng? point;
}

class BuscarDireccionScreen extends StatefulWidget {
  const BuscarDireccionScreen({
    super.key,
    required this.initialAddress,
    this.searchOnOpen = false,
    this.isPickup = false,
    this.pickupAddress,
    this.near = const LatLng(-22.105, -65.595),
  });

  final String initialAddress;
  final bool searchOnOpen;
  final bool isPickup;
  final String? pickupAddress;
  final LatLng near;

  @override
  State<BuscarDireccionScreen> createState() => _BuscarDireccionScreenState();
}

class _BuscarDireccionScreenState extends State<BuscarDireccionScreen> {
  late final _address = TextEditingController(text: widget.initialAddress);
  final _focus = FocusNode();
  List<PlaceSuggestion> _places = [];
  String? _searchedAddress;
  String? _message;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    if (_searchOnOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _search();
      });
    }
  }

  bool get _searchOnOpen =>
      widget.searchOnOpen && widget.initialAddress.trim().length >= 3;

  Future<void> _search({bool googleOnly = false}) async {
    final query = _address.text.trim();
    if (_loading || query.length < 3) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _message = null;
      _places = [];
      _searchedAddress = null;
    });
    try {
      var places = googleOnly
          ? <PlaceSuggestion>[]
          : await AddressSearchService.localSuggestions(query);
      if (!mounted ||
          _address.text.trim() != query ||
          ModalRoute.of(context)?.isCurrent != true) return;
      if (places.isEmpty) {
        places = await AddressSearchService.search(query,
            near: widget.near, autocomplete: true);
      }
      if (!mounted || _address.text.trim() != query) return;
      setState(() {
        _searchedAddress = query;
        _places = places;
        if (places.isEmpty) _message = 'No encontramos coincidencias.';
      });
    } catch (_) {
      if (!mounted || _address.text.trim() != query) return;
      setState(() => _message =
          'La búsqueda no está disponible. Podés seguir con tu dirección escrita.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _confirmPlace(PlaceSuggestion place) async {
    if (_loading || _searchedAddress == null) return;
    if (place.point != null) {
      Navigator.pop(
          context, DireccionElegida(place.address, point: place.point));
      return;
    }
    setState(() => _loading = true);
    final resolved = await AddressSearchService.resolvePlace(place.id);
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    if (_address.text.trim() != _searchedAddress) {
      setState(() => _loading = false);
      return;
    }
    if (resolved != null) {
      Navigator.pop(
          context,
          DireccionElegida(
            resolved.address ??
                (place.address.trim().isEmpty ? place.name : place.address),
            point: resolved.point,
          ));
      return;
    }
    setState(() => _loading = false);
    final result = await Navigator.of(context).push<DireccionElegida>(
      MaterialPageRoute(
        builder: (_) => ConfirmarPinScreen(
          placeId: place.id,
          title: place.name,
          isPickup: widget.isPickup,
        ),
      ),
    );
    if (mounted && result != null) Navigator.pop(context, result);
  }

  void _complete(PlaceSuggestion place) {
    final text = '${place.completion} ';
    _address.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _focus.requestFocus();
    setState(() {
      _places = [];
      _searchedAddress = null;
      _message = null;
    });
  }

  @override
  void dispose() {
    _address.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final valid = _address.text.trim().length >= 3;
    return Scaffold(
      appBar: AppBar(
          title: Text(
              widget.isPickup ? 'Buscar inicio de viaje' : 'Buscar destino')),
      body: ResponsiveFormBody(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (!widget.isPickup && widget.pickupAddress != null) ...[
              Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: ListTile(
                  dense: true,
                  leading: const Icon(LucideIcons.locateFixed),
                  title: const Text('Inicio de viaje'),
                  subtitle: Text(widget.pickupAddress!),
                ),
              ),
            ],
            TextField(
              controller: _address,
              focusNode: _focus,
              autofocus: !_searchOnOpen,
              maxLength: 140,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(
                labelText: 'Calle, altura o referencia',
                hintText: 'Ej. Terminal de Ómnibus',
                prefixIcon: Icon(LucideIcons.search),
                border: OutlineInputBorder(),
              ),
              onSubmitted: (_) => _search(),
              onChanged: (_) => setState(() {
                _places = [];
                _searchedAddress = null;
                _message = null;
              }),
            ),
            FilledButton.icon(
              onPressed: valid && !_loading ? _search : null,
              icon: const Icon(LucideIcons.search),
              label: const Text('Buscar dirección'),
            ),
            OutlinedButton.icon(
              onPressed: () => Navigator.pop(
                  context, DireccionElegida(_address.text.trim())),
              icon: const Icon(LucideIcons.mapPin),
              label: const Text('Marcar punto en el mapa'),
            ),
            if (_loading) const LinearProgressIndicator(),
            if (_message != null) Text(_message!),
            if (_places.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(
                  _places.first.point == null
                      ? 'Google Maps'
                      : 'Lugares y direcciones locales',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              for (final place in _places)
                ListTile(
                  title: Text(place.name),
                  subtitle: Text(place.address),
                  trailing: IconButton(
                    tooltip: 'Completar para seguir escribiendo',
                    onPressed: () => _complete(place),
                    icon: const Icon(LucideIcons.arrowUpLeft),
                  ),
                  onTap: () => _confirmPlace(place),
                ),
              if (_places.first.point != null)
                TextButton(
                  onPressed: _loading ? null : () => _search(googleOnly: true),
                  child: const Text('Buscar más en Google Maps'),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class ConfirmarPinScreen extends StatefulWidget {
  const ConfirmarPinScreen({
    super.key,
    required this.placeId,
    required this.title,
    required this.isPickup,
  });

  final String placeId;
  final String title;
  final bool isPickup;

  @override
  State<ConfirmarPinScreen> createState() => _ConfirmarPinScreenState();
}

class _ConfirmarPinScreenState extends State<ConfirmarPinScreen> {
  LatLng? _point;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: Column(children: [
          Expanded(
              child: GooglePilotMap(
            placeId: widget.placeId,
            onPointChanged: (point) => setState(() => _point = point),
          )),
          SafeArea(
            top: false,
            minimum: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                    'Tocá el mapa o arrastrá el pin para ajustar el punto.'),
                FilledButton(
                  onPressed: _point == null
                      ? null
                      : () => Navigator.pop(
                            context,
                            DireccionElegida(widget.title, point: _point),
                          ),
                  child: Text(widget.isPickup
                      ? 'Confirmar inicio de viaje'
                      : 'Confirmar destino'),
                ),
              ],
            ),
          ),
        ]),
      );
}
