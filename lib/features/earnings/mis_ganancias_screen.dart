import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/brand.dart';
import '../../services/supabase_service.dart';
import '../../services/tariff_service.dart';

class MisGananciasScreen extends StatefulWidget {
  const MisGananciasScreen({super.key});

  @override
  State<MisGananciasScreen> createState() => _MisGananciasScreenState();
}

class _MisGananciasScreenState extends State<MisGananciasScreen> {
  late Future<List<_Earning>> _earnings = _load();
  int _period = 1;

  Future<List<_Earning>> _load() async {
    final client = SupabaseService().client;
    final id = client.auth.currentUser?.id;
    if (id == null) throw StateError('Sesión vencida');
    final items = <_Earning>[];
    const pageSize = 500;
    for (var offset = 0;; offset += pageSize) {
      final rows = await client
          .from('trips')
          .select('id,destination_address,fare_amount,finished_at,created_at')
          .eq('driver_id', id)
          .eq('status', 'completed')
          .eq('payment_status', 'paid')
          .order('created_at', ascending: false)
          .order('id')
          .range(offset, offset + pageSize - 1);
      for (final row in rows) {
        final date = DateTime.tryParse(
            (row['finished_at'] ?? row['created_at']).toString());
        if (date == null) continue;
        items.add(_Earning(
            date.toLocal(),
            row['destination_address']?.toString() ?? 'Viaje',
            (row['fare_amount'] as num?)?.toDouble() ?? 0));
      }
      if (rows.length < pageSize) break;
    }
    return items..sort((a, b) => b.date.compareTo(a.date));
  }

  Future<void> _refresh() async {
    setState(() => _earnings = _load());
    try {
      await _earnings;
    } catch (_) {/* The builder shows the error. */}
  }

  @override
  Widget build(BuildContext context) => BrandScreen(
        header: const BrandHeader(title: 'Ganancias'),
        child: FutureBuilder<List<_Earning>>(
            future: _earnings,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done)
                return const Center(child: CircularProgressIndicator());
              if (snapshot.hasError)
                return Center(
                    child: TextButton(
                        onPressed: _refresh,
                        child: const Text('Reintentar carga')));
              final now = DateTime.now();
              final today = DateUtils.dateOnly(now);
              final first = DateTime(today.year, today.month, today.day - 6);
              final all = snapshot.data ?? [];
              final selected = all
                  .where((item) => switch (_period) {
                        0 => DateUtils.isSameDay(item.date, today),
                        1 => !item.date.isBefore(first),
                        _ => true,
                      })
                  .toList();
              final total =
                  selected.fold<double>(0, (sum, item) => sum + item.amount);
              final days = List.generate(7,
                  (i) => DateTime(today.year, today.month, today.day - 6 + i));
              final amounts = days
                  .map((day) => all
                      .where((item) => DateUtils.isSameDay(item.date, day))
                      .fold<double>(0, (sum, item) => sum + item.amount))
                  .toList();
              final maxAmount = amounts.fold<double>(1, math.max);
              final dates = MaterialLocalizations.of(context);
              return RefreshIndicator(
                  onRefresh: _refresh,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      const SizedBox(height: BrandSpace.md),
                      SegmentedButton<int>(
                          segments: const [
                            ButtonSegment(value: 0, label: Text('Hoy')),
                            ButtonSegment(value: 1, label: Text('7 días')),
                            ButtonSegment(value: 2, label: Text('Total')),
                          ],
                          selected: {
                            _period
                          },
                          showSelectedIcon: false,
                          onSelectionChanged: (value) =>
                              setState(() => _period = value.single)),
                      const SizedBox(height: BrandSpace.section),
                      BrandCard(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Text('Total cobrado', style: BrandType.heading(16)),
                            const SizedBox(height: BrandSpace.sm),
                            Text(TariffService.formatearMonto(total),
                                style: BrandType.heading(32)),
                            Text('${selected.length} viajes cobrados'),
                          ])),
                      const SizedBox(height: BrandSpace.section),
                      BrandCard(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Text('Últimos 7 días',
                                style: BrandType.heading(16)),
                            const SizedBox(height: BrandSpace.md),
                            Row(children: [
                              for (var i = 0; i < days.length; i++)
                                Expanded(
                                    child: Semantics(
                                  label:
                                      '${dates.formatCompactDate(days[i])}: ${TariffService.formatearMonto(amounts[i])}',
                                  child: ExcludeSemantics(
                                      child: Column(children: [
                                    SizedBox(
                                        height: 96,
                                        child: Align(
                                            alignment: Alignment.bottomCenter,
                                            child: Container(
                                              height:
                                                  96 * amounts[i] / maxAmount,
                                              width: 16,
                                              decoration: BoxDecoration(
                                                color: i == 6
                                                    ? BrandColors.accent
                                                    : BrandColors.secondary,
                                                borderRadius:
                                                    const BorderRadius.vertical(
                                                        top: Radius.circular(
                                                            BrandRadius.sm)),
                                              ),
                                            ))),
                                    const SizedBox(height: BrandSpace.sm),
                                    Text('${days[i].day}',
                                        style: BrandType.body(12)),
                                  ])),
                                )),
                            ]),
                          ])),
                      const SizedBox(height: BrandSpace.section),
                      Text('Viajes cobrados', style: BrandType.heading(20)),
                      const SizedBox(height: BrandSpace.md),
                      if (selected.isEmpty)
                        const BrandCard(
                            child: Row(children: [
                          CardonLogo(color: BrandColors.inkMuted),
                          SizedBox(width: BrandSpace.md),
                          Expanded(
                              child: Text(
                                  'No hay viajes cobrados en este período.')),
                        ])),
                      for (final item in selected.take(50)) ...[
                        BrandCard(
                            child: Row(children: [
                          Expanded(
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                Text(item.destination),
                                Text(DateFormat('dd/MM/yyyy').format(item.date),
                                    style: BrandType.body(12)),
                              ])),
                          const SizedBox(width: BrandSpace.sm),
                          Text(TariffService.formatearMonto(item.amount),
                              style:
                                  BrandType.body(16, weight: FontWeight.w600)),
                        ])),
                        const SizedBox(height: BrandSpace.sm),
                      ],
                    ],
                  ));
            }),
      );
}

class _Earning {
  const _Earning(this.date, this.destination, this.amount);
  final DateTime date;
  final String destination;
  final double amount;
}
