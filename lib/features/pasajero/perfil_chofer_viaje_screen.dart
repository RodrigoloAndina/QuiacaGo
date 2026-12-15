import '../../core/widgets/brand.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:flutter/material.dart';

import '../../core/widgets/responsive_form_body.dart';
import '../../services/supabase_service.dart';

class PerfilChoferViajeScreen extends StatefulWidget {
  const PerfilChoferViajeScreen({super.key, required this.tripId});

  final String tripId;

  @override
  State<PerfilChoferViajeScreen> createState() =>
      _PerfilChoferViajeScreenState();
}

class _PerfilChoferViajeScreenState extends State<PerfilChoferViajeScreen> {
  late Future<Map<String, dynamic>?> _profile = _load();

  Future<Map<String, dynamic>?> _load() async {
    final response = await SupabaseService().client.rpc(
      'get_trip_driver_profile',
      params: {'p_trip_id': widget.tripId},
    ).timeout(const Duration(seconds: 12));
    if (response == null) return null;
    final profile = Map<String, dynamic>.from(response as Map);
    final path = profile['vehicle_photo_path']?.toString();
    if (path != null && path.isNotEmpty) {
      try {
        profile['vehicle_photo_url'] = await SupabaseService()
            .client
            .storage
            .from('driver-vehicle-photos')
            .createSignedUrl(path, 1800);
      } catch (_) {}
    }
    return profile;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: const BrandHeader(title: 'Perfil del chofer'),
        body: ResponsiveFormBody(
          child: FutureBuilder<Map<String, dynamic>?>(
            future: _profile,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return Center(
                    child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('No pudimos cargar el perfil del chofer.'),
                    TextButton(
                      onPressed: () => setState(() => _profile = _load()),
                      child: const Text('Reintentar'),
                    ),
                  ],
                ));
              }
              final profile = snapshot.data;
              if (profile == null) {
                return const Center(
                    child: Text('Este perfil no está disponible.'));
              }
              return _DriverProfileDetails(profile: profile);
            },
          ),
        ),
      );
}

class _DriverProfileDetails extends StatelessWidget {
  const _DriverProfileDetails({required this.profile});

  final Map<String, dynamic> profile;

  @override
  Widget build(BuildContext context) {
    final name = profile['name'] as String? ?? 'Chofer';
    final vehicle = profile['vehicle'] as String?;
    final plate = profile['plate'] as String?;
    final taxiNumber = profile['taxi_number'] as String?;
    final average = profile['average_rating'] as num?;
    final count = profile['rating_count'] as int? ?? 0;
    final comments = (profile['comments'] as List).cast<Map<String, dynamic>>();
    final photoUrl = profile['vehicle_photo_url']?.toString();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const BrandAvatar(verified: true),
                const SizedBox(height: 8),
                const BrandBadge(label: 'Chofer habilitado'),
                const SizedBox(height: 8),
                if (photoUrl != null && photoUrl.isNotEmpty)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: Image.network(photoUrl,
                        height: 190,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                  ),
                Text(name, style: Theme.of(context).textTheme.headlineSmall),
                if ((profile['vehicle_make']?.toString().isNotEmpty ?? false) ||
                    (profile['vehicle_model']?.toString().isNotEmpty ?? false))
                  Text(
                      '${profile['vehicle_make'] ?? ''} ${profile['vehicle_model'] ?? ''}${profile['vehicle_color'] == null ? '' : ' · ${profile['vehicle_color']}'}${profile['vehicle_year'] == null ? '' : ' · ${profile['vehicle_year']}'}'),
                if ((profile['vehicle_make']?.toString().isNotEmpty ?? false) ==
                        false &&
                    vehicle != null &&
                    vehicle.isNotEmpty)
                  Text(vehicle),
                if (plate != null) Text('Patente $plate'),
                if (taxiNumber != null) Text('Móvil $taxiNumber'),
                const Divider(),
                Row(children: [
                  if (average != null) RatingStars(value: average),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(average == null
                        ? 'Todavía sin valoraciones'
                        : '${average.toStringAsFixed(1).replaceAll('.', ',')} de 5 · '
                            '$count ${count == 1 ? 'valoración' : 'valoraciones'}'),
                  ),
                ]),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text('Comentarios recientes',
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        if (comments.isEmpty)
          const Text('Todavía no hay comentarios para mostrar.'),
        for (final entry in comments)
          Card(
            child: ListTile(
              leading: const Icon(LucideIcons.quote),
              title: Text(entry['comment'] as String),
              subtitle: Text('${entry['rating']} de 5 estrellas'),
              trailing: IconButton(
                tooltip: 'Reportar comentario',
                icon: const Icon(LucideIcons.flag),
                onPressed: () => _report(context, entry['id'].toString()),
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _report(BuildContext context, String ratingId) async {
    final reason = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
              title: const Text('Reportar comentario'),
              content: const Text(
                  'Elegí el motivo para que soporte revise la reseña.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, 'personal_data'),
                    child: const Text('Incluye datos personales')),
                TextButton(
                    onPressed: () => Navigator.pop(context, 'abuse'),
                    child: const Text('Es ofensivo')),
                TextButton(
                    onPressed: () => Navigator.pop(context, 'spam'),
                    child: const Text('Spam')),
                TextButton(
                    onPressed: () => Navigator.pop(context, 'other'),
                    child: const Text('Otro motivo')),
              ],
            ));
    if (reason == null || !context.mounted) return;
    try {
      await SupabaseService().client.rpc('report_trip_rating_comment', params: {
        'p_rating_id': ratingId,
        'p_reason': reason,
        'p_details': null,
      });
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Reporte enviado para revisión.')));
    } catch (_) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo enviar el reporte.')));
    }
  }
}
