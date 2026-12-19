import '../../core/widgets/brand.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../core/theme/app_colors.dart';
import '../../services/account_service.dart';
import '../../services/address_search_service.dart';
import '../../services/auth_service.dart';
import '../../services/supabase_service.dart';
import '../../services/trip_service.dart';

class CuentaPasajeroScreen extends StatefulWidget {
  const CuentaPasajeroScreen({super.key});
  @override
  State<CuentaPasajeroScreen> createState() => _CuentaPasajeroScreenState();
}

class _CuentaPasajeroScreenState extends State<CuentaPasajeroScreen> {
  bool _loading = true, _saving = false, _deleting = false;
  List<TripModel> _trips = [];
  List<Map<String, dynamic>> _places = [];
  final _name = TextEditingController(), _phone = TextEditingController();
  bool _sharePhone = true, _whatsapp = false;
  String _email = '', _dni = '', _birthDate = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final client = SupabaseService().client;
      final profile = await AuthService().currentProfile();
      if (profile == null) throw StateError('No se encontró el perfil.');
      final trips = await client
          .from('trips')
          .select()
          .eq('passenger_id', client.auth.currentUser!.id)
          .order('created_at', ascending: false)
          .limit(50);
      final places = await client
          .from('passenger_saved_places')
          .select()
          .order('created_at', ascending: false);
      final privateData = await client
          .from('passenger_private_data')
          .select('dni,birth_date')
          .eq('passenger_id', client.auth.currentUser!.id)
          .maybeSingle();
      if (!mounted) return;
      setState(() {
        _name.text = profile['full_name']?.toString() ?? '';
        _phone.text = profile['phone']?.toString() ?? '';
        _email = profile['email']?.toString() ?? '';
        _dni = privateData?['dni']?.toString() ?? '';
        _birthDate = privateData?['birth_date']?.toString() ?? '';
        _sharePhone = profile['share_phone_with_trip_partner'] != false;
        _whatsapp = profile['whatsapp_contact_enabled'] == true;
        _trips = trips.map((r) => TripModel.fromMap(r)).toList();
        _places = places.map((r) => Map<String, dynamic>.from(r)).toList();
      });
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('No pudimos cargar tus datos: $e')));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    if (_name.text.trim().length < 3 || _phone.text.trim().length < 8) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Revisá el nombre y el teléfono.')));
      return;
    }
    setState(() => _saving = true);
    try {
      await SupabaseService()
          .client
          .rpc('update_my_passenger_profile', params: {
        'p_full_name': _name.text.trim(),
        'p_phone': _phone.text.trim(),
        'p_share_phone': _sharePhone,
        'p_whatsapp_enabled': _whatsapp,
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Perfil actualizado.')));
    } catch (e) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('No se pudo guardar: $e')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _savePlace(TripModel trip) async {
    final label = TextEditingController(text: 'Destino frecuente');
    final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
              title: const Text('Guardar lugar'),
              content: TextField(
                  controller: label,
                  maxLength: 40,
                  decoration: const InputDecoration(
                      labelText: 'Nombre (Casa, Trabajo…)')),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Cancelar')),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Guardar'))
              ],
            ));
    if (ok != true || label.text.trim().isEmpty) {
      label.dispose();
      return;
    }
    try {
      await SupabaseService().client.from('passenger_saved_places').insert({
        'passenger_id': SupabaseService().client.auth.currentUser!.id,
        'label': label.text.trim(),
        'address': trip.destinationAddress,
        'latitude': trip.destinationLat,
        'longitude': trip.destinationLng,
      });
      AddressSearchService.invalidateLocalCatalog();
      label.dispose();
      await _load();
    } catch (e) {
      label.dispose();
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('No se pudo guardar: $e')));
    }
  }

  Future<void> _deletePlace(String id) async {
    await SupabaseService()
        .client
        .from('passenger_saved_places')
        .delete()
        .eq('id', id);
    AddressSearchService.invalidateLocalCatalog();
    if (mounted) setState(() => _places.removeWhere((p) => p['id'] == id));
  }

  Future<void> _deleteAccount() async {
    final first = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
                title: const Text('Eliminar cuenta'),
                content: const Text(
                    'Esta acción elimina definitivamente tu cuenta y tus datos personales. No se puede deshacer.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Cancelar')),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Continuar'))
                ]));
    if (first != true || !mounted) return;
    final controller = TextEditingController();
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
                title: const Text('Confirmación final'),
                content: TextField(
                    controller: controller,
                    autofocus: true,
                    decoration:
                        const InputDecoration(labelText: 'Escribí ELIMINAR')),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Volver')),
                  FilledButton(
                      onPressed: () => Navigator.pop(context,
                          controller.text.trim().toUpperCase() == 'ELIMINAR'),
                      child: const Text('Eliminar cuenta'))
                ]));
    controller.dispose();
    if (confirmed != true || !mounted) return;
    setState(() => _deleting = true);
    try {
      await AccountService().deleteMyAccount(isDriver: false);
      if (mounted) context.go('/login-pasajero');
    } catch (e) {
      if (mounted) {
        setState(() => _deleting = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: const BrandHeader(title: 'Mi perfil y mis viajes'),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(padding: const EdgeInsets.all(18), children: [
                  const Text('Mis datos',
                      style:
                          TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 12),
                  if (_email.isNotEmpty)
                    ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(LucideIcons.mail),
                        title: const Text('Correo electrónico'),
                        subtitle: Text(_email)),
                  if (_dni.isNotEmpty)
                    ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(LucideIcons.contact),
                        title: const Text('DNI'),
                        subtitle: Text(_dni)),
                  if (_birthDate.isNotEmpty)
                    ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(LucideIcons.cake),
                        title: const Text('Fecha de nacimiento'),
                        subtitle: Text(_birthDate)),
                  TextField(
                      controller: _name,
                      textCapitalization: TextCapitalization.words,
                      decoration:
                          const InputDecoration(labelText: 'Nombre completo')),
                  const SizedBox(height: 10),
                  TextField(
                      controller: _phone,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(labelText: 'Teléfono')),
                  const SizedBox(height: 8),
                  ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Compartir mi teléfono'),
                      subtitle: const Text(
                          'El chofer lo verá cuando acepte el viaje.'),
                      trailing: Switch(
                          value: _sharePhone,
                          onChanged: (v) => setState(() => _sharePhone = v))),
                  ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Permitir contacto por WhatsApp'),
                      subtitle: const Text(
                          'Se mostrará WhatsApp durante un viaje aceptado.'),
                      trailing: Switch(
                          value: _whatsapp,
                          onChanged: (v) => setState(() => _whatsapp = v))),
                  FilledButton.icon(
                      onPressed: _saving ? null : _save,
                      icon: const Icon(LucideIcons.save),
                      label: Text(_saving ? 'GUARDANDO…' : 'Guardar perfil')),
                  const SizedBox(height: 26),
                  const Text('Lugares guardados',
                      style:
                          TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                  if (_places.isEmpty)
                    const Padding(
                        padding: EdgeInsets.all(12),
                        child: Text(
                            'Guardá destinos desde el historial de viajes.')),
                  for (final place in _places)
                    ListTile(
                        leading: const Icon(LucideIcons.mapPin),
                        title: Text(place['label'].toString()),
                        subtitle: Text(place['address'].toString(),
                            maxLines: 2, overflow: TextOverflow.ellipsis),
                        trailing:
                            Row(mainAxisSize: MainAxisSize.min, children: [
                          IconButton(
                              tooltip: 'Usar este destino',
                              icon: const Icon(LucideIcons.navigation),
                              onPressed: () =>
                                  context.push('/pasajero-home', extra: place)),
                          IconButton(
                              tooltip: 'Eliminar lugar',
                              icon: const Icon(LucideIcons.trash2),
                              onPressed: () =>
                                  _deletePlace(place['id'].toString()))
                        ])),
                  const SizedBox(height: 18),
                  const Text('Historial de viajes',
                      style:
                          TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                  if (_trips.isEmpty)
                    const Padding(
                        padding: EdgeInsets.all(12),
                        child: Text('Todavía no tenés viajes.')),
                  for (final trip in _trips)
                    Card(
                        child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                      '${trip.pickupAddress} → ${trip.destinationAddress}',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w700)),
                                  const SizedBox(height: 4),
                                  Text(
                                      'Estado: ${trip.status} · \$${trip.fareAmount.toStringAsFixed(0)}'),
                                  Wrap(spacing: 8, children: [
                                    TextButton.icon(
                                        onPressed: () => _savePlace(trip),
                                        icon: const Icon(
                                            LucideIcons.bookmarkPlus),
                                        label: const Text('Guardar destino')),
                                    if (trip.status == 'completed' ||
                                        trip.status == 'cancelled')
                                      TextButton.icon(
                                          onPressed: () => context.push(
                                              '/pasajero-home',
                                              extra: trip),
                                          icon: const Icon(LucideIcons.repeat),
                                          label: const Text('Repetir viaje')),
                                    TextButton.icon(
                                        onPressed: () => context.push(
                                            '/soporte-pasajero',
                                            extra: trip.id),
                                        icon:
                                            const Icon(LucideIcons.helpCircle),
                                        label:
                                            const Text('Ayuda con este viaje'))
                                  ]),
                                ]))),
                  const Divider(height: 32),
                  ListTile(
                      leading: const Icon(LucideIcons.headphones,
                          color: AppColors.primary),
                      title: const Text('Ayuda y emergencia'),
                      onTap: () => context.push('/soporte-pasajero')),
                  ListTile(
                      leading: const Icon(LucideIcons.logOut),
                      title: const Text('Cerrar sesión'),
                      onTap: () async {
                        await AuthService().logout();
                        if (context.mounted) context.go('/login-pasajero');
                      }),
                  const SizedBox(height: 18),
                  OutlinedButton.icon(
                      onPressed: _deleting ? null : _deleteAccount,
                      style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.statusCancelled),
                      icon: _deleting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(LucideIcons.trash2),
                      label: const Text('Eliminar mi cuenta')),
                ])),
      );
}
