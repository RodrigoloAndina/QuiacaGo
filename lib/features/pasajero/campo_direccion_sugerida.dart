import '../../core/theme/tokens.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../../services/address_search_service.dart';

class CampoDireccionSugerida extends StatefulWidget {
  static const suggestionDelay = Duration(milliseconds: 1200);

  const CampoDireccionSugerida({
    super.key,
    required this.controller,
    required this.decoration,
    required this.enabled,
    required this.near,
    required this.onChanged,
    required this.onSearch,
    required this.onSelected,
    this.loadSuggestions,
  });

  final TextEditingController controller;
  final InputDecoration decoration;
  final bool enabled;
  final LatLng near;
  final ValueChanged<String> onChanged;
  final VoidCallback onSearch;
  final ValueChanged<PlaceSuggestion> onSelected;
  final Future<List<PlaceSuggestion>> Function(String query, LatLng near)?
      loadSuggestions;

  @override
  State<CampoDireccionSugerida> createState() => _CampoDireccionSugeridaState();
}

class _CampoDireccionSugeridaState extends State<CampoDireccionSugerida> {
  final _focus = FocusNode();
  Timer? _delay;
  int _revision = 0;
  bool _loading = false;
  String? _message;
  List<PlaceSuggestion> _results = [];

  @override
  void initState() {
    super.initState();
    _focus.addListener(_focusChanged);
  }

  void _focusChanged() {
    if (!_focus.hasFocus) _clear();
  }

  void _clear() {
    _delay?.cancel();
    _revision++;
    if (mounted) {
      setState(() {
        _loading = false;
        _message = null;
        _results = [];
      });
    }
  }

  void _changed(String value) {
    widget.onChanged(value);
    _clear();
    final query = value.trim();
    if (query.length < 5) return;
    final revision = _revision;
    _delay = Timer(CampoDireccionSugerida.suggestionDelay,
        () => _suggest(query, revision));
  }

  Future<void> _suggest(String query, int revision) async {
    bool current() =>
        mounted &&
        revision == _revision &&
        _focus.hasFocus &&
        widget.controller.text.trim() == query;
    if (!current()) return;
    setState(() => _loading = true);
    try {
      final matches = await (widget.loadSuggestions?.call(query, widget.near) ??
          AddressSearchService.localSuggestions(query));
      if (!current()) return;
      setState(() {
        _results = matches;
        _message = matches.isEmpty
            ? 'Sin coincidencias locales. Tocá la flecha para buscar o elegí el punto en el mapa.'
            : null;
      });
    } catch (_) {
      if (current()) {
        setState(() =>
            _message = 'Sugerencias no disponibles. Podés seguir con el mapa.');
      }
    } finally {
      if (current()) setState(() => _loading = false);
    }
  }

  void _select(PlaceSuggestion option) {
    _focus.unfocus();
    widget.onSelected(option);
  }

  void _complete(PlaceSuggestion option) {
    final text = '${option.completion} ';
    widget.controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _focus.requestFocus();
    widget.onChanged(text);
    _clear();
  }

  @override
  void dispose() {
    _delay?.cancel();
    _focus.removeListener(_focusChanged);
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: widget.controller,
            focusNode: _focus,
            enabled: widget.enabled,
            maxLength: 140,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.search,
            onChanged: _changed,
            onSubmitted: (_) {
              _focus.unfocus();
              widget.onSearch();
            },
            decoration: widget.decoration,
          ),
          if (_loading) const LinearProgressIndicator(),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child:
                  Text(_message!, style: Theme.of(context).textTheme.bodySmall),
            ),
          if (_results.isNotEmpty)
            Card(
              margin: const EdgeInsets.only(top: 4),
              child: Column(children: [
                for (final result in _results.take(4))
                  ListTile(
                    dense: true,
                    leading: const Icon(LucideIcons.mapPin),
                    title: Text(result.name),
                    subtitle:
                        result.address.isEmpty ? null : Text(result.address),
                    trailing: IconButton(
                      tooltip: 'Completar para seguir escribiendo',
                      onPressed: () => _complete(result),
                      icon: const Icon(LucideIcons.arrowUpLeft),
                    ),
                    onTap: () => _select(result),
                  ),
                const Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Padding(
                    padding: EdgeInsetsDirectional.fromSTEB(10, 6, 12, 8),
                    child: Text('Guardados y viajes recientes',
                        style: TextStyle(
                            fontSize: 12, color: BrandColors.inkSoft)),
                  ),
                ),
              ]),
            ),
        ],
      );
}
