import 'dart:math';

import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../data/models.dart';
import '../devices/receipt.dart';
import '../state/pos.dart';
import 'audit.dart';
import 'widgets.dart';
import '../core/i18n.dart';

List<String> get weekdays => [
  tr('الإثنين', 'Lundi'),
  tr('الثلاثاء', 'Mardi'),
  tr('الأربعاء', 'Mercredi'),
  tr('الخميس', 'Jeudi'),
  tr('الجمعة', 'Vendredi'),
  tr('السبت', 'Samedi'),
  tr('الأحد', 'Dimanche'),
];

/// Money received, profit and the drawer, day by day. Behind the owner's PIN.
class AnalyticsScreen extends StatefulWidget {
  const AnalyticsScreen(this.pos, {super.key});
  final Pos pos;

  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> {
  int selected = 0;

  Pos get pos => widget.pos;

  String _name(DayTotals d, int i) => i == 0
      ? tr('اليوم', 'Aujourd’hui')
      : (i == 1 ? tr('أمس', 'Hier') : '${weekdays[d.day.weekday - 1]} ${d.day.day}/${d.day.month}');

  Widget _card(String label, String value, {Color color = C.card, Color fg = C.ink, String? note, Color? noteColor}) =>
      Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: cardBox(color: color, radius: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ts(15, color: fg),
              ),
              FittedBox(
                child: Text(
                  value,
                  style: ts(34, w: FontWeight.w800, color: fg),
                ),
              ),
              if (note != null)
                Text(
                  note,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ts(13, color: noteColor ?? fg),
                ),
            ],
          ),
        ),
      );

  /// "+120 دج (+8%) عن اليوم السابق"
  (String, Color) _versus(int now, int before) {
    final diff = now - before;
    final percent = before == 0 ? '' : ' (${diff >= 0 ? '+' : ''}${(diff * 100 / before).round()}%)';
    return (
      tr(
        '${diff >= 0 ? '+' : ''}${money(diff)} دج$percent عن اليوم السابق',
        '${diff >= 0 ? '+' : ''}${money(diff)} DA$percent par rapport à la veille',
      ),
      diff >= 0 ? C.brand : C.red,
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: C.bg,
    body: ListenableBuilder(
      listenable: pos,
      builder: (context, _) {
        // One extra day so the oldest shown one has something to compare with.
        final days = pos.db.days(pos.now(), 31);
        final d = days[selected];
        final before = days[selected + 1];
        final top = max(1, days.map((x) => x.sales).reduce(max));
        final sales = _versus(d.sales, before.sales);
        final profit = _versus(d.profit, before.profit);
        return Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                tr('التحليلات · ${_name(d, selected)}', 'Statistiques · ${_name(d, selected)}'),
                actions: [
                  Btn(
                    label: tr('سجل المراقبة', 'Journal de contrôle'),
                    icon: Icons.manage_search,
                    width: 220,
                    onTap: () => Navigator.push<void>(context, MaterialPageRoute(builder: (_) => AuditScreen(pos))),
                  ),
                  Btn(
                    label: tr('طباعة الحصيلة', 'Imprimer le bilan'),
                    icon: Icons.print,
                    width: 220,
                    onTap: () async {
                      final ok = await pos.printDoc(dayReceipt(pos.shop, d));
                      if (!ok && context.mounted) {
                        toast(context, pos.printError ?? tr('تعذّرت الطباعة', 'Impression impossible'), error: true);
                      }
                    },
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 132,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _card(
                      tr(
                        'المبيعات${d.credit > 0 ? ' (منها بالدين ${money(d.credit)})' : ''}',
                        'Ventes${d.credit > 0 ? ' (dont à crédit ${money(d.credit)})' : ''}',
                      ),
                      tr('${money(d.sales)} دج', '${money(d.sales)} DA'),
                      note: sales.$1,
                      noteColor: sales.$2,
                    ),
                    const SizedBox(width: 10),
                    _card(
                      tr(
                        'الربح${d.expenses > 0 ? ' (بعد المصاريف ${money(d.netProfit)})' : ''}',
                        'Bénéfice${d.expenses > 0 ? ' (après dépenses ${money(d.netProfit)})' : ''}',
                      ),
                      tr('${money(d.profit)} دج', '${money(d.profit)} DA'),
                      note: profit.$1,
                      noteColor: profit.$2,
                    ),
                    const SizedBox(width: 10),
                    _card(
                      tr('عدد الطلبات', 'Nombre de commandes'),
                      '${d.count}',
                      note: tr('اليوم السابق: ${before.count}', 'Veille : ${before.count}'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 120,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _card(
                      tr('صندوق الصباح', 'Caisse du matin'),
                      tr('${money(d.morning)} دج', '${money(d.morning)} DA'),
                    ),
                    const SizedBox(width: 10),
                    _card(
                      tr('+ دخل نقداً', '+ Entré en espèces'),
                      tr('${money(d.received)} دج', '${money(d.received)} DA'),
                      note: d.debtPaid > 0
                          ? tr('منها تسديد ديون ${money(d.debtPaid)}', 'Dont dettes payées ${money(d.debtPaid)}')
                          : null,
                    ),
                    const SizedBox(width: 10),
                    _card(
                      tr('− خرج', '− Sorti'),
                      tr('${money(d.paidOut)} دج', '${money(d.paidOut)} DA'),
                      note: d.paidOut == 0
                          ? null
                          : tr(
                              'مصاريف ${money(d.expenses)} · موردون ${money(d.suppliers)} · سحب ${money(d.withdrawals)}',
                              'Dépenses ${money(d.expenses)} · Fournisseurs ${money(d.suppliers)} · Retraits ${money(d.withdrawals)}',
                            ),
                    ),
                    const SizedBox(width: 10),
                    _card(
                      tr('= المنتظر في الصندوق', '= Attendu en caisse'),
                      tr('${money(d.inDrawer)} دج', '${money(d.inDrawer)} DA'),
                      color: C.dock,
                      fg: Colors.white,
                    ),
                  ],
                ),
              ),
              if (d.uncosted > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    tr(
                      'الربح لا يشمل ${money(d.uncosted)} دج من مبيعات بلا سعر شراء مسجّل.',
                      'Le bénéfice exclut ${money(d.uncosted)} DA de ventes sans prix d’achat enregistré.',
                    ),
                    style: ts(14, color: C.red),
                  ),
                ),
              const SizedBox(height: 10),
              _types(d),
              const SizedBox(height: 10),
              Expanded(
                child: ListView.builder(
                  itemExtent: 62,
                  itemCount: 30,
                  itemBuilder: (context, i) {
                    final x = days[i];
                    final on = i == selected;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Tap(
                        onTap: () => setState(() => selected = i),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          decoration: cardBox(color: on ? C.selected : C.card, radius: 14),
                          child: Row(
                            children: [
                              SizedBox(width: 190, child: Text(_name(x, i), style: ts(17))),
                              SizedBox(
                                width: 110,
                                child: Text(tr('${x.count} طلب', '${x.count} cdes'), style: ts(14, color: C.muted)),
                              ),
                              Expanded(
                                child: Align(
                                  alignment: AlignmentDirectional.centerStart,
                                  child: FractionallySizedBox(
                                    widthFactor: max(x.sales / top, .004),
                                    child: Container(
                                      height: 18,
                                      decoration: BoxDecoration(color: C.brand, borderRadius: BorderRadius.circular(6)),
                                    ),
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 180,
                                child: Text(
                                  tr('${money(x.sales)} دج', '${money(x.sales)} DA'),
                                  textAlign: TextAlign.end,
                                  style: ts(18, w: FontWeight.w800),
                                ),
                              ),
                              SizedBox(
                                width: 190,
                                child: Text(
                                  tr('ربح ${money(x.profit)}', 'Bénéfice ${money(x.profit)}'),
                                  textAlign: TextAlign.end,
                                  style: ts(16, color: C.brand),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    ),
  );

  /// The chosen day by order type, and a way to see it hour by hour.
  Widget _types(DayTotals d) {
    final types = pos.db.byType(d.day);
    return SizedBox(
      height: 64,
      child: Row(
        children: [
          for (final e in orderTypes.entries) ...[
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: cardBox(radius: 14),
                child: Row(
                  children: [
                    Icon(switch (e.key) {
                      'here' => Icons.restaurant,
                      'take' => Icons.shopping_bag_outlined,
                      _ => Icons.delivery_dining,
                    }, color: C.brand),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr('${e.value} · ${types[e.key]?.$1 ?? 0}', '${e.value} · ${types[e.key]?.$1 ?? 0}'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ts(14, color: C.muted),
                          ),
                          Text(
                            tr('${money(types[e.key]?.$2 ?? 0)} دج', '${money(types[e.key]?.$2 ?? 0)} DA'),
                            style: ts(18, w: FontWeight.w800),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Btn(
            key: const ValueKey('by hour'),
            label: tr('حسب الساعة', 'Par heure'),
            icon: Icons.schedule,
            width: 190,
            height: 64,
            onTap: () => _hours(d),
          ),
        ],
      ),
    );
  }

  Future<void> _hours(DayTotals d) {
    final hours = pos.db.byHour(d.day);
    final most = hours.fold(1, (m, h) => max(m, h.sales));
    return showModal<void>(
      context,
      width: 900,
      height: 700,
      child: Builder(
        builder: (context) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ModalHeader(
              tr('ساعة بساعة · ${_name(d, selected)}', 'Heure par heure · ${_name(d, selected)}'),
              subtitle: tr('الطلبات، المبيعات، والأكثر طلباً', 'Commandes, ventes et le plus demandé'),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: hours.isEmpty
                  ? Center(
                      child: Text(
                        tr('لا مبيعات في هذا اليوم', 'Aucune vente ce jour-là'),
                        style: ts(20, color: C.muted),
                      ),
                    )
                  : ListView(
                      children: [
                        for (final h in hours)
                          Container(
                            height: 58,
                            margin: const EdgeInsets.only(bottom: 6),
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            decoration: cardBox(radius: 14),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 120,
                                  child: Text(
                                    '${h.hour.toString().padLeft(2, '0')}:00',
                                    style: ts(19, w: FontWeight.w800),
                                  ),
                                ),
                                SizedBox(
                                  width: 90,
                                  child: Text(tr('${h.orders} طلب', '${h.orders} cdes'), style: ts(14, color: C.muted)),
                                ),
                                Expanded(
                                  child: Align(
                                    alignment: AlignmentDirectional.centerStart,
                                    child: FractionallySizedBox(
                                      widthFactor: max(h.sales / most, .02),
                                      child: Container(
                                        height: 14,
                                        decoration: BoxDecoration(
                                          color: C.brand,
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                SizedBox(
                                  width: 130,
                                  child: Text(
                                    tr('${money(h.sales)} دج', '${money(h.sales)} DA'),
                                    textAlign: TextAlign.end,
                                    style: ts(17, w: FontWeight.w800),
                                  ),
                                ),
                                SizedBox(
                                  width: 200,
                                  child: Text(
                                    h.top,
                                    textAlign: TextAlign.end,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: ts(15, color: C.brand),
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
    );
  }
}
