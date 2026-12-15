import 'package:lucide_icons/lucide_icons.dart';
import 'package:flutter/material.dart';
import '../../services/auth_service.dart';
import '../../services/supabase_service.dart';

class AdminResenasScreen extends StatefulWidget {
  const AdminResenasScreen({super.key});
  @override
  State<AdminResenasScreen> createState() => _AdminResenasScreenState();
}

class _AdminResenasScreenState extends State<AdminResenasScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _reports = [];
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
      final profile = await AuthService().currentProfile();
      if (profile?['role'] != 'admin')
        throw StateError('Acceso administrativo requerido.');
      final rows =
          await SupabaseService().client.rpc('admin_list_trip_rating_reports');
      if (mounted)
        setState(() => _reports = List<Map<String, dynamic>>.from(rows));
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _review(Map<String, dynamic> report, String action) async {
    try {
      await SupabaseService()
          .client
          .rpc('admin_review_trip_rating_report', params: {
        'p_report_id': report['id'],
        'p_action': action,
      });
      await _load();
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('No se pudo actualizar: $e')));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Revisión de reseñas'), actions: [
          IconButton(onPressed: _load, icon: const Icon(LucideIcons.refreshCw))
        ]),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(child: Text(_error!))
                : _reports.isEmpty
                    ? const Center(child: Text('No hay reseñas reportadas.'))
                    : ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: _reports.length,
                        itemBuilder: (context, index) {
                          final row = _reports[index];
                          return Card(
                              child: Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                            'Motivo: ${row['reason']} · ${row['status']}',
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold)),
                                        const SizedBox(height: 6),
                                        Text(
                                            'Chofer: ${row['driver_id']} · ${row['rating']}/5'),
                                        if ((row['comment']?.toString() ?? '')
                                            .isNotEmpty)
                                          Padding(
                                              padding:
                                                  const EdgeInsets.only(top: 8),
                                              child:
                                                  Text('“${row['comment']}”')),
                                        if ((row['details']?.toString() ?? '')
                                            .isNotEmpty)
                                          Text(row['details'].toString()),
                                        if (row['status'] == 'open')
                                          Wrap(children: [
                                            TextButton(
                                                onPressed: () =>
                                                    _review(row, 'hide'),
                                                child: const Text(
                                                    'Ocultar comentario')),
                                            TextButton(
                                                onPressed: () =>
                                                    _review(row, 'dismiss'),
                                                child: const Text(
                                                    'Descartar reporte')),
                                          ]),
                                      ])));
                        }),
      );
}
