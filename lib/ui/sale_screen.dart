import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';
import '../data/models.dart';
import '../state/pos.dart';
import '../update/update_gate.dart';
import '../update/updater.dart';
import '../devices/receipt.dart';
import 'analytics.dart';
import 'dialogs.dart';
import 'cash.dart';
import 'forms.dart';
import 'kitchen.dart';
import 'options.dart';
import 'order_info.dart';
import 'pin.dart';
import 'paper_view.dart';
import 'products.dart';
import 'sections.dart';
import 'settings.dart';
import 'widgets.dart';
import '../core/i18n.dart';

class SaleScreen extends StatefulWidget {
  const SaleScreen(this.pos, {super.key, this.updater});
  final Pos pos;
  final Updater? updater;

  @override
  State<SaleScreen> createState() => _SaleScreenState();
}

class _SaleScreenState extends State<SaleScreen> {
  /// Four columns by four rows, one cell kept for "more".
  static const _pageSize = 15;
  int page = 0;

  /// The menu section on screen; 0 is the items in none.
  int section = -1;
  final _selectedKey = GlobalKey();

  Pos get pos => widget.pos;

  @override
  void initState() {
    super.initState();
    pos.addListener(_onChange);
    _onChange();
  }

  @override
  void dispose() {
    pos.removeListener(_onChange);
    super.dispose();
  }

  bool _showingPaper = false;

  void _onChange() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    final problem = pos.printError;
    if (problem != null) {
      pos.printError = null;
      toast(context, problem, error: true);
    }
    if (pos.onScreen.isNotEmpty && !_showingPaper) {
      _showingPaper = true;
      showPapers(context, pos).whenComplete(() => _showingPaper = false);
    }
    final c = _selectedKey.currentContext;
    if (c != null) {
      Scrollable.ensureVisible(
        c,
        duration: const Duration(milliseconds: 150),
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    }
  });

  /// Puts an item in the order, asking first for its size and extras when it has some.
  Future<void> _pick(Product product) async {
    if (product.options.isNotEmpty) {
      if (!mounted) return;
      final line = await pickOptions(context, product);
      if (line == null) return;
      pos.add(line);
    } else if (product.byWeight) {
      final kg = await askWeight(context, CartLine.of(product, 0));
      if (kg == null) return;
      pos.add(CartLine.of(product, kg));
    } else {
      pos.add(CartLine.of(product, 1));
    }
    pos.sounds.scanned();
  }

  Future<void> _scanned(String code) async {
    if (updateBlocks(pos, widget.updater)) return;
    final p = pos.byBarcode(code);
    if (p != null) return _pick(p);
    // A code no item carries: nothing to add.
    pos.sounds.error();
  }

  /// Keyboard: Enter pays (and prints), + and - change the quantity, Delete
  /// removes the line, arrows choose it, Tab changes customer, F1 to F4 below.
  void _press(PhysicalKeyboardKey key) {
    if (updateBlocks(pos, widget.updater)) return;
    final line = pos.current;
    if (key == PhysicalKeyboardKey.f1) {
      _search();
    } else if (key == PhysicalKeyboardKey.f2) {
      pos.newCustomer();
    } else if (key == PhysicalKeyboardKey.f3) {
      _freePrice();
    } else if (key == PhysicalKeyboardKey.tab) {
      if (pos.bills.length > 1) pos.switchTo((pos.active + 1) % pos.bills.length);
    } else if (line == null) {
      return;
    } else if (key == PhysicalKeyboardKey.f4 || key == PhysicalKeyboardKey.numpadMultiply) {
      _editQty();
    } else if (key == PhysicalKeyboardKey.delete || key == PhysicalKeyboardKey.backspace) {
      pos.removeSelected();
    } else if (key == PhysicalKeyboardKey.arrowUp) {
      if (pos.selected > 0) pos.select(pos.selected - 1);
    } else if (key == PhysicalKeyboardKey.arrowDown) {
      if (pos.selected < pos.cart.length - 1) pos.select(pos.selected + 1);
    } else if (!line.byWeight && (key == PhysicalKeyboardKey.numpadAdd || key == PhysicalKeyboardKey.equal)) {
      pos.setQty(line.qty + 1);
    } else if (!line.byWeight && (key == PhysicalKeyboardKey.numpadSubtract || key == PhysicalKeyboardKey.minus)) {
      pos.setQty(line.qty - 1);
    }
  }

  Future<void> _search() async {
    final p = await searchProduct(context, pos);
    if (p != null && mounted) await _pick(p);
  }

  Future<void> _freePrice() async {
    final price = await askNumber(
      context,
      title: tr('سعر حر', 'Prix libre'),
      label: tr('الثمن (دج)', 'Prix (DA)'),
      action: tr('أضف إلى الفاتورة', 'Ajouter au ticket'),
    );
    if (price != null) pos.add(CartLine(name: tr('سلعة بسعر حر', 'Article à prix libre'), price: price, qty: 1));
  }

  Future<void> _editQty() async {
    final line = pos.current!;
    if (line.byWeight) {
      final kg = await askWeight(context, line, initial: line.qty);
      if (kg != null) pos.setQty(kg);
      return;
    }
    final n = await askNumber(
      context,
      title: line.name,
      label: tr('الكمية', 'Quantité'),
      action: tr('تأكيد الكمية', 'Valider la quantité'),
      unitPrice: line.price,
      leading: ArtBox(line.art),
    );
    if (n != null) pos.setQty(n.toDouble());
  }

  Future<void> _note() async {
    final line = pos.current;
    if (line == null) return;
    final text = await askText(
      context,
      tr('ملاحظة للمطبخ (مثلاً: بدون بصل)', 'Note pour la cuisine (ex. : sans oignon)'),
      line.note,
    );
    if (text != null) pos.setNote(text);
  }

  Future<void> _ownerPage(String reason, Widget Function() page) async {
    if (!await requireOwner(context, pos, reason) || !mounted) return;
    await Navigator.push<void>(context, MaterialPageRoute(builder: (_) => page()));
  }

  Future<void> _page(Widget page) => Navigator.push<void>(context, MaterialPageRoute(builder: (_) => page));

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: C.bg,
    body: Stack(
      fit: StackFit.expand,
      children: [
        BarcodeListener(
          home: true,
          onCode: _scanned,
          onEnter: () {
            if (!updateBlocks(pos, widget.updater)) pos.pay();
          },
          onPress: _press,
          child: ListenableBuilder(
            listenable: pos,
            builder: (context, _) => Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _dock(),
                Expanded(child: _main()),
                _receipt(),
              ],
            ),
          ),
        ),
        if (widget.updater != null) UpdateGate(pos, widget.updater!),
      ],
    ),
  );

  Widget _dock() {
    Widget item(String label, IconData icon, VoidCallback onTap, {bool on = false, int badge = 0}) => Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Tap(
        onTap: onTap,
        child: Stack(
          children: [
            Container(
              height: 53,
              width: double.infinity,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: on ? C.bg : null, borderRadius: BorderRadius.circular(16)),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  children: [
                    Icon(icon, size: 24, color: on ? C.ink : C.dockInk),
                    Text(label, style: ts(12.5, color: on ? C.ink : C.dockInk, height: 1.3)),
                  ],
                ),
              ),
            ),
            if (badge > 0)
              PositionedDirectional(
                end: 8,
                top: 4,
                child: Container(
                  constraints: const BoxConstraints(minWidth: 24),
                  height: 24,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: C.accent, borderRadius: BorderRadius.circular(12)),
                  child: Text('$badge', style: ts(13, color: C.accentInk, height: 1)),
                ),
              ),
          ],
        ),
      ),
    );
    return Container(
      width: 100,
      color: C.dock,
      padding: const EdgeInsetsDirectional.fromSTEB(8, 8, 8, 6),
      child: Column(
        children: [
          item(tr('البيع', 'Vente'), Icons.restaurant_menu, () => setState(() => page = 0), on: true),
          item(tr('بحث', 'Rechercher'), Icons.search, _search),
          item(tr('سعر حر', 'Prix libre'), Icons.sell_outlined, _freePrice),
          item(tr('القائمة', 'Menu'), Icons.menu_book_outlined, () => openProducts(context, pos)),
          item(
            tr('المطبخ', 'Cuisine'),
            Icons.soup_kitchen_outlined,
            () => _page(KitchenScreen(pos)),
            badge: pos.cooking.length,
          ),
          item(tr('الصندوق', 'Caisse'), Icons.point_of_sale_outlined, () => _page(CashScreen(pos))),
          item(
            tr('التحليلات', 'Statistiques'),
            Icons.lock_outline,
            () => _ownerPage(
              tr('التحليلات للمالك فقط', 'Statistiques : propriétaire seulement'),
              () => AnalyticsScreen(pos),
            ),
          ),
          item(
            tr('الإعدادات', 'Réglages'),
            Icons.settings_outlined,
            () => _ownerPage(
              tr('الإعدادات للمالك فقط', 'Réglages : propriétaire seulement'),
              () => SettingsScreen(pos, updater: widget.updater),
            ),
          ),
          item(tr('المزيد', 'Plus'), Icons.menu, () => showMore(context, pos, widget.updater)),
          const Spacer(),
          _Clock(pos.now),
        ],
      ),
    );
  }

  /// The sections on the bar: id, name and drawing; 0 gathers the items in none.
  List<(int, String, String)> get _sections => [
    for (final c in pos.categories) (c.id!, c.name, c.art),
    if (pos.menu(null).isNotEmpty) (0, tr('أخرى', 'Autres'), 'plate'),
  ];

  int get _section {
    final list = _sections;
    if (list.any((t) => t.$1 == section)) return section;
    return list.isEmpty ? 0 : list.first.$1;
  }

  Widget _main() {
    final current = _section;
    final list = pos.menu(current == 0 ? null : current);
    final pages = list.isEmpty ? 1 : (list.length / _pageSize).ceil();
    final shownPage = page % pages;
    final shown = list.skip(shownPage * _pageSize).take(_pageSize).toList();
    final cells = <Widget>[
      for (final p in shown) _tile(p),
      if (pages > 1)
        _extraCell(
          Icons.chevron_left,
          tr('التالي ${shownPage + 1}/$pages', 'Suivant ${shownPage + 1}/$pages'),
          () => setState(() => page = shownPage + 1),
        )
      else
        _extraCell(
          Icons.add,
          tr('منتج جديد', 'Nouveau produit'),
          () => editProduct(context, pos, section: current == 0 ? null : current),
        ),
    ];
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: 128, child: _sectionBar(current)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              children: [
                for (var r = 0; r < 4; r++) ...[
                  if (r > 0) const SizedBox(height: 8),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var c = 0; c < 4; c++) ...[
                          if (c > 0) const SizedBox(width: 10),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: r * 4 + c < cells.length ? cells[r * 4 + c] : const SizedBox(),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// The menu sections, one under the other, on the side of the items.
  Widget _sectionBar(int current) {
    Widget chip(int id, String name, String art) {
      final on = id == current;
      return Tap(
        key: ValueKey('section $id'),
        onTap: () => setState(() {
          section = id;
          page = 0;
        }),
        child: Container(
          height: 104,
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: on ? C.dock : C.card,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: on ? C.dock : C.line, width: 1.5),
            boxShadow: [BoxShadow(color: on ? const Color(0xFF042222) : C.line, offset: const Offset(0, 3))],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ArtBox(art, size: 54),
              const SizedBox(height: 4),
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: ts(15.5, color: on ? Colors.white : C.ink, height: 1.2),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [for (final (id, name, art) in _sections) chip(id, name, art)],
            ),
          ),
        ),
        const SizedBox(height: 4),
        Tap(
          onTap: () => editSections(context, pos),
          child: Container(
            height: 56,
            decoration: cardBox(radius: 18),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.tune, size: 24, color: C.muted),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    tr('الأقسام', 'Catégories'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ts(14, color: C.muted),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _extraCell(IconData icon, String label, VoidCallback onTap) => Tap(
    onTap: onTap,
    child: CustomPaint(
      painter: _DashedBorder(),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 34, color: C.muted),
            Text(label, style: ts(15, color: C.muted)),
          ],
        ),
      ),
    ),
  );

  /// A long press marks an item finished for today, or brings it back.
  Future<void> _toggleOut(Product p) async {
    final out = pos.isOutToday(p);
    if (await confirm(
      context,
      out
          ? tr('${p.name} متوفر من جديد؟', '${p.name} de nouveau disponible ?')
          : tr('${p.name} نفد اليوم؟', '${p.name} épuisé aujourd’hui ?'),
      out
          ? tr('يعود إلى القائمة.', 'Il revient dans le menu.')
          : tr('لا يُباع حتى الغد، أو حتى ضغطة طويلة أخرى.', 'Plus vendu jusqu’à demain, ou un autre appui long.'),
      out ? tr('متوفر', 'Disponible') : tr('نفد', 'Épuisé'),
    )) {
      pos.toggleOutToday(p);
    }
  }

  Widget _tile(Product p) {
    var inCart = 0.0;
    for (final l in pos.cart) {
      if (l.productId == p.id) inCart += l.qty;
    }
    final out = pos.isOutToday(p);
    return Tap(
      onTap: out
          ? () {
              pos.sounds.error();
              toast(
                context,
                tr('${p.name} نفد اليوم. ضغطة طويلة لإرجاعه.', '${p.name} est épuisé. Appui long pour le remettre.'),
                error: true,
              );
            }
          : () => _pick(p),
      onLongPress: () => _toggleOut(p),
      child: Stack(
        clipBehavior: Clip.none,
        fit: StackFit.expand,
        children: [
          // Name in full and price: no picture, so long names are never cut.
          Container(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            decoration: cardBox(raised: true, color: inCart > 0 ? C.selected : C.card),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Center(
                    child: Text(
                      p.name,
                      textAlign: TextAlign.center,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: ts(19, w: FontWeight.w800, height: 1.25),
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  decoration: BoxDecoration(color: C.tag, borderRadius: BorderRadius.circular(12)),
                  child: Text(
                    p.byWeight
                        ? tr('${money(p.price)} دج / كغ', '${money(p.price)} DA / kg')
                        : tr('${money(p.price)} دج', '${money(p.price)} DA'),
                    textAlign: TextAlign.center,
                    style: ts(20, w: FontWeight.w800, color: C.accentInk),
                  ),
                ),
              ],
            ),
          ),
          if (out)
            Positioned.fill(
              child: Container(
                decoration: BoxDecoration(color: C.bg.withValues(alpha: .78), borderRadius: BorderRadius.circular(20)),
                alignment: Alignment.center,
                child: Transform.rotate(
                  angle: -.2,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                    decoration: BoxDecoration(color: C.red, borderRadius: BorderRadius.circular(8)),
                    child: Text(tr('نفد اليوم', 'Épuisé'), style: ts(17, color: Colors.white)),
                  ),
                ),
              ),
            ),
          if (p.stock != null && p.stock! <= 5)
            PositionedDirectional(
              start: 10,
              top: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(color: C.red, borderRadius: BorderRadius.circular(8)),
                child: Text(
                  p.stock! <= 0
                      ? tr('نفد', 'Épuisé')
                      : tr('بقي ${qtyText(p.stock!, p.byWeight)}', 'Reste ${qtyText(p.stock!, p.byWeight)}'),
                  style: ts(11, color: Colors.white),
                ),
              ),
            ),
          if (inCart > 0)
            PositionedDirectional(
              start: -5,
              top: -6,
              child: Container(
                constraints: const BoxConstraints(minWidth: 30),
                height: 30,
                padding: const EdgeInsets.symmetric(horizontal: 5),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: C.brand,
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(color: C.bg, width: 3),
                ),
                child: p.byWeight
                    ? const Icon(Icons.check, size: 15, color: Colors.white)
                    : Text(money(inCart), style: ts(13, color: Colors.white, height: 1)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _receipt() {
    final paid = pos.paid;
    final empty = pos.cart.isEmpty;
    return SizedBox(
      width: 440,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(0, 12, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _customers(),
            _orderType(),
            Expanded(
              child: Container(
                clipBehavior: Clip.antiAlias,
                decoration: const BoxDecoration(
                  color: C.paper,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
                  boxShadow: [BoxShadow(color: Color(0x14000000), blurRadius: 6, offset: Offset(0, 2))],
                ),
                child: Material(
                  type: MaterialType.transparency,
                  child: paid != null && empty
                      ? _paidSlip(paid)
                      : empty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.restaurant, size: 64, color: C.line),
                              Text(
                                tr('الطلب فارغ\nاختر من القائمة', 'La commande est vide\nChoisissez dans le menu'),
                                textAlign: TextAlign.center,
                                style: ts(17, color: C.muted, height: 1.8),
                              ),
                            ],
                          ),
                        )
                      : SingleChildScrollView(
                          child: Column(children: [for (var i = 0; i < pos.cart.length; i++) _line(i)]),
                        ),
                ),
              ),
            ),
            const CustomPaint(size: Size(double.infinity, 10), painter: _TornEdge()),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Btn(
                    label: tr('طلب آخر', 'Commande'),
                    icon: Icons.person_add_alt_1,
                    height: 62,
                    size: 17,
                    color: C.brand,
                    border: C.brand,
                    fg: Colors.white,
                    onTap: !empty && pos.bills.length < Pos.maxBills ? pos.newCustomer : null,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Btn(
                    label: tr('إلغاء', 'Annuler'),
                    icon: Icons.delete_outline,
                    fg: C.red,
                    height: 62,
                    size: 17,
                    onTap: empty && pos.bills.length == 1
                        ? null
                        : () async {
                            if (empty ||
                                await confirm(
                                  context,
                                  tr('إلغاء الطلب؟', 'Annuler la commande ?'),
                                  tr('ستُمسح كل المنتجات منه.', 'Tous ses produits seront effacés.'),
                                  tr('إلغاء الطلب', 'Annuler la commande'),
                                )) {
                              pos.clear();
                            }
                          },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _payButton(),
          ],
        ),
      ),
    );
  }

  /// One tab per waiting customer, shown once there is more than one.
  Widget _customers() {
    if (pos.bills.length == 1) return const SizedBox.shrink();
    return Container(
      height: 62,
      margin: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, b) in pos.bills.indexed) ...[
            if (i > 0) const SizedBox(width: 6),
            Expanded(
              child: Tap(
                onTap: () => pos.switchTo(i),
                child: Container(
                  key: ValueKey('customer ${b.number}'),
                  decoration: cardBox(color: i == pos.active ? C.dock : C.card, radius: 14),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            tr('طلب ${b.number}', 'Cde ${b.number}'),
                            style: ts(14, color: i == pos.active ? C.dockInk : C.muted),
                          ),
                          Text(
                            money(b.total),
                            style: ts(18, w: FontWeight.w800, color: i == pos.active ? Colors.white : C.ink),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Dine-in, takeaway or delivery for the order on screen.
  Widget _orderType() => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _orderTypeRow(),
        if (pos.bill.type == 'here' && !_slip) ...[
          const SizedBox(height: 6),
          Btn(
            key: const ValueKey('table'),
            label: pos.bill.table.isEmpty
                ? tr('رقم الطاولة (اختياري)', 'N° de table (facultatif)')
                : tr('طاولة ${pos.bill.table}', 'Table ${pos.bill.table}'),
            icon: Icons.table_restaurant_outlined,
            height: 52,
            size: 15,
            radius: 14,
            color: pos.bill.table.isEmpty ? C.card : C.selected,
            onTap: _table,
          ),
        ],
        if (pos.bill.type == 'delivery' && !_slip) ...[
          const SizedBox(height: 6),
          Btn(
            key: const ValueKey('delivery client'),
            label: pos.bill.phone.isEmpty && pos.bill.client.isEmpty
                ? tr('الزبون: الهاتف والعنوان', 'Client : téléphone et adresse')
                : [pos.bill.client, pos.bill.phone].where((x) => x.isNotEmpty).join(' · '),
            icon: Icons.person_pin_circle_outlined,
            height: 52,
            size: 15,
            radius: 14,
            color: pos.bill.phone.isEmpty ? C.card : C.selected,
            onTap: () => askDeliveryInfo(context, pos),
          ),
          const SizedBox(height: 6),
          Btn(
            key: const ValueKey('delivery fee'),
            label: pos.deliveryFee > 0
                ? tr('سعر التوصيل: ${money(pos.deliveryFee)} دج', 'Frais de livraison : ${money(pos.deliveryFee)} DA')
                : tr('سعر التوصيل (اختياري)', 'Frais de livraison (facultatif)'),
            icon: Icons.delivery_dining,
            height: 52,
            size: 15,
            radius: 14,
            color: pos.deliveryFee > 0 ? C.selected : C.card,
            onTap: _deliveryFee,
          ),
        ],
      ],
    ),
  );

  /// The paid order's slip is on screen: it needs the room more than the next order's details.
  bool get _slip => pos.paid != null && pos.cart.isEmpty;

  Future<void> _table() async {
    final n = await askNumber(
      context,
      title: tr('رقم الطاولة', 'Numéro de table'),
      label: tr('الطاولة، 0 = بلا طاولة', 'Table, 0 = aucune'),
      action: tr('تأكيد', 'Valider'),
      allowZero: true,
    );
    if (n != null) pos.setTable(n == 0 ? '' : '$n');
  }

  Future<void> _deliveryFee() async {
    final fee = await askNumber(
      context,
      title: tr('سعر التوصيل', 'Frais de livraison'),
      label: tr('المبلغ (دج)، 0 = مجاني', 'Montant (DA), 0 = gratuit'),
      action: tr('تأكيد', 'Valider'),
      allowZero: true,
    );
    if (fee != null) pos.setDeliveryFee(fee);
  }

  Widget _orderTypeRow() => Padding(
    padding: EdgeInsets.zero,
    child: Row(
      children: [
        for (final (i, e) in orderTypes.entries.indexed) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) => Btn(
                key: ValueKey('type ${e.key}'),
                label: e.value,
                // Narrow panels keep the words and drop the pictures.
                icon: box.maxWidth < 130
                    ? null
                    : switch (e.key) {
                        'here' => Icons.restaurant,
                        'take' => Icons.shopping_bag_outlined,
                        _ => Icons.delivery_dining,
                      },
                height: 54,
                size: 15,
                radius: 14,
                color: pos.bill.type == e.key ? C.dock : C.card,
                border: pos.bill.type == e.key ? C.dock : C.line,
                fg: pos.bill.type == e.key ? Colors.white : C.ink,
                onTap: () => pos.setType(e.key),
              ),
            ),
          ),
        ],
      ],
    ),
  );

  Widget _paidSlip(Sale sale) => Padding(
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Spacer(),
        if (sale.orderNo != null) ...[
          Text(
            tr('رقم الطلب', 'Commande n°'),
            textAlign: TextAlign.center,
            style: ts(20, color: C.muted),
          ),
          Text(
            '${sale.orderNo}',
            key: const ValueKey('order number'),
            textAlign: TextAlign.center,
            style: ts(96, w: FontWeight.w800, color: C.brand, height: 1.1),
          ),
          if (orderTypes[sale.orderType] != null)
            Text(
              [
                orderTypes[sale.orderType]!,
                if (sale.table.isNotEmpty) tr('طاولة ${sale.table}', 'Table ${sale.table}'),
              ].join(' · '),
              textAlign: TextAlign.center,
              style: ts(20),
            ),
          const SizedBox(height: 6),
        ] else
          const Icon(Icons.check_circle, size: 84, color: C.brand),
        Text(
          sale.customerId == null
              ? tr('تم البيع · فاتورة ${sale.number}', 'Vendu · ticket ${sale.number}')
              : tr(
                  'بالدين على ${pos.customer(sale.customerId)?.name ?? ''} · فاتورة ${sale.number}',
                  'À crédit pour ${pos.customer(sale.customerId)?.name ?? ''} · ticket ${sale.number}',
                ),
          textAlign: TextAlign.center,
          maxLines: 2,
          style: ts(20, color: sale.customerId == null ? C.ink : C.red),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(color: C.tag, borderRadius: BorderRadius.circular(22)),
          child: Column(
            children: [
              Text(tr('المجموع', 'Total'), style: ts(18, color: C.accentInk)),
              FittedBox(
                child: Text(
                  tr('${money(sale.total)} دج', '${money(sale.total)} DA'),
                  style: ts(66, w: FontWeight.w800, color: C.accentInk),
                ),
              ),
            ],
          ),
        ),
        const Spacer(),
        Row(
          children: [
            Expanded(
              child: Btn(
                label: tr('طباعة', 'Imprimer'),
                icon: Icons.print_outlined,
                height: 68,
                onTap: () async {
                  final ok = await pos.printDoc(pos.receiptFor(sale, pos.db.saleLines(sale.id)));
                  if (!ok && mounted) {
                    toast(context, pos.printError ?? tr('تعذّرت الطباعة', 'Impression impossible'), error: true);
                  }
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Btn(
                label: tr('تراجع', 'Annuler la vente'),
                icon: Icons.undo,
                height: 68,
                onTap: () async {
                  if (await requireOwner(
                    context,
                    pos,
                    tr('التراجع عن البيع للمالك فقط', 'Annuler une vente : propriétaire seulement'),
                  )) {
                    pos.undoPay();
                  }
                },
              ),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _line(int i) {
    final l = pos.cart[i];
    final on = i == pos.selected;
    return Container(
      key: on ? _selectedKey : null,
      decoration: BoxDecoration(
        color: on ? C.selected : null,
        border: const Border(bottom: BorderSide(color: C.paperLine)),
      ),
      child: Column(
        children: [
          Tap(
            onTap: () => pos.select(i),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: on ? C.brand : C.paperLine,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: l.byWeight
                        ? Icon(Icons.scale_outlined, size: 24, color: on ? Colors.white : C.ink)
                        : FittedBox(
                            child: Text(
                              money(l.qty),
                              style: ts(19, w: FontWeight.w800, color: on ? Colors.white : C.ink),
                            ),
                          ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(l.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(17)),
                        if (l.options.isNotEmpty)
                          Text(
                            l.options,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: ts(13.5, w: FontWeight.w600, color: C.brand),
                          ),
                        if (l.note.isNotEmpty)
                          Text(
                            '※ ${l.note}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: ts(13.5, color: C.red),
                          ),
                        Text(
                          tr(
                            '${l.byWeight ? '${kilos(l.qty)} كغ' : money(l.qty)} × ${money(l.price)} دج',
                            '${l.byWeight ? '${kilos(l.qty)} kg' : money(l.qty)} × ${money(l.price)} DA',
                          ),
                          style: ts(13, w: FontWeight.w500, color: C.muted),
                        ),
                      ],
                    ),
                  ),
                  Text(money(l.total), style: ts(21, w: FontWeight.w800)),
                ],
              ),
            ),
          ),
          if (on)
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(14, 0, 14, 10),
              child: Row(
                children: [
                  if (l.byWeight)
                    Expanded(
                      child: _edit(label: tr('تغيير الوزن', 'Changer le poids'), onTap: _editQty),
                    )
                  else ...[
                    _edit(icon: Icons.add, width: 62, onTap: () => pos.setQty(l.qty + 1)),
                    const SizedBox(width: 6),
                    _edit(icon: Icons.remove, width: 62, onTap: () => pos.setQty(l.qty - 1)),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _edit(label: tr('الكمية', 'Qté'), onTap: _editQty),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _edit(label: tr('ملاحظة', 'Note'), onTap: _note),
                    ),
                  ],
                  const SizedBox(width: 6),
                  _edit(icon: Icons.delete_outline, width: 66, color: C.red, onTap: pos.removeSelected),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _edit({
    String? label,
    IconData? icon,
    double? width,
    Color color = const Color(0xFF20211D),
    required VoidCallback onTap,
  }) => Tap(
    onTap: onTap,
    child: Container(
      width: width,
      height: 56,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color, width: 2),
        boxShadow: [BoxShadow(color: color, offset: const Offset(0, 3))],
      ),
      child: icon != null ? Icon(icon, size: 30, color: color) : Text(label!, style: ts(17, color: color)),
    ),
  );

  Widget _payButton() {
    final on = pos.cart.isNotEmpty;
    return Tap(
      onTap: on ? pos.pay : null,
      child: Container(
        key: const ValueKey('pay'),
        height: 108,
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsetsDirectional.only(start: 12, end: 22),
        decoration: BoxDecoration(
          color: on ? C.accent : C.line,
          borderRadius: BorderRadius.circular(24),
          boxShadow: [BoxShadow(color: on ? C.accentShade : const Color(0xFFCBC5B4), offset: const Offset(0, 6))],
        ),
        child: Row(
          children: [
            Container(
              height: 84,
              padding: const EdgeInsets.symmetric(horizontal: 28),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: const Color(0x22000000), borderRadius: BorderRadius.circular(18)),
              child: Text(
                tr('الدفع', 'Payer'),
                style: ts(30, w: FontWeight.w800, color: C.accentInk),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerEnd,
                child: Text(
                  tr('${money(pos.total)} دج', '${money(pos.total)} DA'),
                  style: ts(46, w: FontWeight.w800, color: C.accentInk),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Clock extends StatefulWidget {
  const _Clock(this.now);
  final DateTime Function() now;

  @override
  State<_Clock> createState() => _ClockState();
}

class _ClockState extends State<_Clock> {
  static List<String> get _days => [
    tr('الإثنين', 'Lundi'),
    tr('الثلاثاء', 'Mardi'),
    tr('الأربعاء', 'Mercredi'),
    tr('الخميس', 'Jeudi'),
    tr('الجمعة', 'Vendredi'),
    tr('السبت', 'Samedi'),
    tr('الأحد', 'Dimanche'),
  ];
  static List<String> get _months => [
    tr('جانفي', 'janvier'),
    tr('فيفري', 'février'),
    tr('مارس', 'mars'),
    tr('أفريل', 'avril'),
    tr('ماي', 'mai'),
    tr('جوان', 'juin'),
    tr('جويلية', 'juillet'),
    tr('أوت', 'août'),
    tr('سبتمبر', 'septembre'),
    tr('أكتوبر', 'octobre'),
    tr('نوفمبر', 'novembre'),
    tr('ديسمبر', 'décembre'), //
  ];
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 10), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.now();
    return Column(
      children: [
        Text(
          clockText(t),
          style: ts(20, w: FontWeight.w800, color: Colors.white),
        ),
        Text(
          '${_days[t.weekday - 1]}\n${t.day} ${_months[t.month - 1]}',
          textAlign: TextAlign.center,
          style: ts(12, w: FontWeight.w500, color: C.dockInk),
        ),
      ],
    );
  }
}

class _TornEdge extends CustomPainter {
  const _TornEdge();

  @override
  void paint(Canvas canvas, Size size) {
    const n = 31;
    final w = size.width / n;
    final path = Path()..moveTo(0, 0);
    for (var i = 0; i < n; i++) {
      path
        ..lineTo(i * w + w / 2, size.height)
        ..lineTo((i + 1) * w, 0);
    }
    canvas.drawPath(path..close(), Paint()..color = C.paper);
  }

  @override
  bool shouldRepaint(_TornEdge old) => false;
}

class _DashedBorder extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFFCFC9B8)
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke;
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius((Offset.zero & size).deflate(1.5), const Radius.circular(20)));
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 15) {
        canvas.drawPath(m.extractPath(d, d + 8), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) => false;
}
