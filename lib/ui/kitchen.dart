import 'dart:async';

import 'package:flutter/material.dart';

import '../core/i18n.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../devices/receipt.dart';
import '../state/pos.dart';
import 'widgets.dart';

/// Orders being made, oldest first, and the numbers ready to be called.
/// On a second screen the kitchen touches «Prêt» when an order is done.
class KitchenScreen extends StatefulWidget {
  const KitchenScreen(this.pos, {super.key});
  final Pos pos;

  @override
  State<KitchenScreen> createState() => _KitchenScreenState();
}

class _KitchenScreenState extends State<KitchenScreen> {
  late final Timer _timer;
  Pos get pos => widget.pos;

  @override
  void initState() {
    super.initState();
    // Waiting times move on, and orders paid at the counter come in.
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: C.bg,
    body: ListenableBuilder(
      listenable: pos,
      builder: (context, _) {
        final cooking = pos.cooking;
        final ready = pos.ready;
        return Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(tr('المطبخ · ${cooking.length} قيد التحضير', 'Cuisine · ${cooking.length} en préparation')),
              const SizedBox(height: 12),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: cooking.isEmpty
                          ? Center(
                              child: Text(
                                tr('لا طلبات قيد التحضير', 'Aucune commande en préparation'),
                                style: ts(22, color: C.muted),
                              ),
                            )
                          : GridView.extent(
                              maxCrossAxisExtent: 330,
                              mainAxisSpacing: 12,
                              crossAxisSpacing: 12,
                              childAspectRatio: .78,
                              children: [for (final s in cooking) _Order(pos, s)],
                            ),
                    ),
                    const SizedBox(width: 14),
                    Container(
                      width: 250,
                      padding: const EdgeInsets.all(12),
                      decoration: cardBox(color: C.dock, radius: 22),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            tr('جاهز', 'Prêt'),
                            textAlign: TextAlign.center,
                            style: ts(26, w: FontWeight.w800, color: Colors.white),
                          ),
                          Text(
                            tr('المس رقماً لإرجاعه', 'Touchez un numéro pour l’annuler'),
                            textAlign: TextAlign.center,
                            style: ts(13, color: C.dockInk),
                          ),
                          const SizedBox(height: 8),
                          Expanded(
                            child: ListView(
                              children: [
                                for (final s in ready.take(12))
                                  Tap(
                                    key: ValueKey('ready ${s.id}'),
                                    onTap: () => pos.setReady(s, false),
                                    child: Container(
                                      margin: const EdgeInsets.only(bottom: 8),
                                      padding: const EdgeInsets.symmetric(vertical: 4),
                                      decoration: BoxDecoration(
                                        color: C.brand,
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                      child: Text(
                                        '${s.orderNo ?? s.number}',
                                        textAlign: TextAlign.center,
                                        style: ts(48, w: FontWeight.w800, color: Colors.white, height: 1.2),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

class _Order extends StatelessWidget {
  const _Order(this.pos, this.sale);
  final Pos pos;
  final Sale sale;

  @override
  Widget build(BuildContext context) {
    final minutes = pos.now().difference(sale.at).inMinutes;
    final late = minutes >= 15;
    final lines = [
      for (final l in pos.db.saleLines(sale.id))
        if (!l.isDelivery && pos.placeOf(l) != 'none') l,
    ];
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: cardBox(raised: true, radius: 20).copyWith(
        border: Border.all(color: late ? C.red : C.line, width: late ? 3 : 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('#${sale.orderNo ?? sale.number}', style: ts(38, w: FontWeight.w800, height: 1.1)),
              const Spacer(),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    tr('$minutes د', '$minutes min'),
                    style: ts(18, w: FontWeight.w800, color: late ? C.red : C.muted),
                  ),
                  Text(
                    [
                      orderTypes[sale.orderType] ?? '',
                      if (sale.table.isNotEmpty) tr('طاولة ${sale.table}', 'Table ${sale.table}'),
                    ].join(' · '),
                    style: ts(14, color: C.brand),
                  ),
                ],
              ),
            ],
          ),
          const Divider(height: 14),
          Expanded(
            child: ListView(
              children: [
                for (final l in lines) ...[
                  Text('${qtyText(l.qty, l.byWeight)} × ${l.name}', style: ts(18, w: FontWeight.w800)),
                  if (l.options.isNotEmpty)
                    Text(
                      l.options,
                      style: ts(14, w: FontWeight.w600, color: C.muted),
                    ),
                  if (l.note.isNotEmpty) Text('※ ${l.note}', style: ts(15, color: C.red)),
                  const SizedBox(height: 6),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          Btn(
            key: ValueKey('done ${sale.id}'),
            label: tr('جاهز', 'Prêt'),
            icon: Icons.check,
            height: 60,
            color: C.brand,
            border: C.brand,
            fg: Colors.white,
            onTap: () => pos.setReady(sale, true),
          ),
        ],
      ),
    );
  }
}
