import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../core/theme.dart';
import '../data/models.dart';
import '../core/i18n.dart';

/// Printable width of an 80 mm thermal printer: 72 mm at 203 dpi.
const paperDots = 576;

class ShopInfo {
  const ShopInfo({this.name = '', this.phone = '', this.address = ''});
  final String name;
  final String phone;
  final String address;
}

/// A receipt as rows of text. It is drawn as a picture, so Arabic prints
/// correctly on any ESC/POS printer whatever fonts it has. French prints left to right.
class ReceiptDoc {
  final _rows = <({String right, String? left, double size, bool bold, bool center, bool rule, double gap})>[];

  /// Plain text of the document, for tests.
  String get text => [for (final r in _rows) '${r.right} ${r.left ?? ''}'].join('\n');

  void _add(
    String right, {
    String? left,
    double size = 24,
    bool bold = false,
    bool center = false,
    bool rule = false,
    double gap = 0,
  }) => _rows.add((right: right, left: left, size: size, bold: bold, center: center, rule: rule, gap: gap));

  void title(String t, {double size = 34}) => _add(t, size: size, bold: true, center: true);
  void center(String t, {double size = 22}) => _add(t, size: size, center: true);
  void line(String t, {double size = 24, bool bold = false}) => _add(t, size: size, bold: bold);

  /// [right] at the reading start, [left] (numbers) at the far end.
  void pair(String right, String left, {double size = 24, bool bold = false}) =>
      _add(right, left: left, size: size, bold: bold);

  void rule() => _add('', rule: true);
  void gap([double h = 14]) => _add('', gap: h);

  Future<ui.Image> render() async {
    const width = paperDots * 1.0;
    const margin = 4.0;
    TextPainter painter(String t, double size, bool bold, {TextAlign align = TextAlign.start, TextDirection? dir}) =>
        TextPainter(
          text: TextSpan(
            text: t,
            style: ts(size, w: bold ? FontWeight.w800 : FontWeight.w600, color: const Color(0xFF000000), height: 1.4),
          ),
          textDirection: dir ?? textDir,
          textAlign: align,
        );

    final draw = <void Function(Canvas)>[];
    var y = 8.0;
    for (final r in _rows) {
      final top = y;
      if (r.rule) {
        draw.add((c) {
          final p = Paint()..color = const Color(0xFF000000);
          for (var x = margin; x < width - margin; x += 14) {
            c.drawRect(Rect.fromLTWH(x, top + 7, 9, 2), p);
          }
        });
        y += 16;
      } else if (r.right.isEmpty && r.left == null) {
        y += r.gap;
      } else {
        TextPainter? number;
        if (r.left != null) {
          // Plain figures read left to right; anything with Arabic words does not.
          final arabic = RegExp('[\u0600-\u06FF]').hasMatch(r.left!);
          number = painter(r.left!, r.size, r.bold, dir: arabic ? TextDirection.rtl : TextDirection.ltr)..layout();
        }
        final room = width - margin * 2 - (number == null ? 0 : number.width + 16);
        final words = painter(r.right, r.size, r.bold, align: r.center ? TextAlign.center : TextAlign.start)
          ..layout(minWidth: room, maxWidth: room);
        final x = isRtl ? width - margin - room : margin;
        final nx = isRtl ? margin : width - margin - (number?.width ?? 0);
        draw.add((c) {
          words.paint(c, Offset(x, top));
          number?.paint(c, Offset(nx, top));
        });
        y += words.height;
      }
    }
    final height = (y + 12).ceil();
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..drawRect(Rect.fromLTWH(0, 0, width, height.toDouble()), Paint()..color = const Color(0xFFFFFFFF));
    for (final d in draw) {
      d(canvas);
    }
    return recorder.endRecording().toImage(paperDots, height);
  }

  Future<Uint8List> escPos({bool openDrawer = false}) async {
    final image = await render();
    final rgba = await image.toByteData();
    final data = encodeRaster(rgba!.buffer.asUint8List(), image.width, image.height, openDrawer: openDrawer);
    image.dispose();
    return data;
  }
}

/// ESC/POS bytes that print an RGBA picture, feed and cut.
Uint8List encodeRaster(Uint8List rgba, int width, int height, {bool openDrawer = false}) {
  final out = BytesBuilder();
  out.add([0x1B, 0x40]); // reset
  if (openDrawer) out.add([0x1B, 0x70, 0, 25, 250]);
  final rowBytes = (width + 7) ~/ 8;
  const band = 128; // small bands suit printers with little memory
  for (var top = 0; top < height; top += band) {
    final rows = top + band > height ? height - top : band;
    out.add([0x1D, 0x76, 0x30, 0, rowBytes & 0xFF, rowBytes >> 8, rows & 0xFF, rows >> 8]);
    final bits = Uint8List(rowBytes * rows);
    for (var y = 0; y < rows; y++) {
      for (var x = 0; x < width; x++) {
        final i = ((top + y) * width + x) * 4;
        final luma = (rgba[i] * 299 + rgba[i + 1] * 587 + rgba[i + 2] * 114) ~/ 1000;
        if (luma < 150) bits[y * rowBytes + (x >> 3)] |= 0x80 >> (x & 7);
      }
    }
    out.add(bits);
  }
  out.add([0x1B, 0x64, 4]); // feed past the cutter
  out.add([0x1D, 0x56, 66, 0]); // partial cut
  return out.toBytes();
}

String stampText(DateTime t) =>
    '${t.day}/${t.month}/${t.year}  ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

String qtyText(double qty, bool byWeight) =>
    byWeight ? tr('${kilos(qty)} كغ', '${kilos(qty)} kg') : (qty == qty.roundToDouble() ? money(qty) : kilos(qty));

void _header(ReceiptDoc d, ShopInfo shop) {
  if (shop.name.isNotEmpty) d.title(shop.name);
  if (shop.address.isNotEmpty) d.center(shop.address);
  if (shop.phone.isNotEmpty) d.center(shop.phone);
}

ReceiptDoc saleReceipt(ShopInfo shop, Sale sale, List<CartLine> lines, {Customer? customer}) {
  final d = ReceiptDoc();
  _header(d, shop);
  if (sale.orderNo != null) {
    d.gap(6);
    d.title(tr('طلب رقم ${sale.orderNo}', 'Commande n° ${sale.orderNo}'), size: 44);
    if (orderTypes[sale.orderType] != null) d.center(orderTypes[sale.orderType]!, size: 26);
    if (sale.table.isNotEmpty) d.center(tr('طاولة ${sale.table}', 'Table ${sale.table}'), size: 30);
  }
  _deliveryTo(d, sale);
  d.pair(tr('فاتورة ${sale.number}', 'Ticket ${sale.number}'), stampText(sale.at), size: 22);
  d.rule();
  for (final l in lines) {
    d.line(l.name, bold: true);
    if (l.options.isNotEmpty) d.line(l.options, size: 20);
    if (l.note.isNotEmpty) d.line('※ ${l.note}', size: 20);
    d.pair('${qtyText(l.qty, l.byWeight)} × ${money(l.price)}', money(l.total), size: 22);
  }
  d.rule();
  d.pair(tr('المجموع', 'Total'), tr('${money(sale.total)} دج', '${money(sale.total)} DA'), size: 36, bold: true);
  if (customer != null) {
    d.rule();
    d.line(tr('بالدين على: ${customer.name}', 'À crédit pour : ${customer.name}'), size: 28, bold: true);
    d.pair(
      tr('مجموع ما عليه الآن', 'Total dû maintenant'),
      tr('${money(customer.balance)} دج', '${money(customer.balance)} DA'),
      bold: true,
    );
    d.gap(30);
    d.center(tr('الإمضاء: ....................', 'Signature : ....................'));
  }
  d.gap();
  d.center(tr('شكراً لزيارتكم', 'Merci de votre visite'));
  return d;
}

/// Who the delivery goes to, when known.
void _deliveryTo(ReceiptDoc d, Sale sale) {
  if (sale.phone.isEmpty && sale.address.isEmpty && sale.client.isEmpty) return;
  d.rule();
  if (sale.client.isNotEmpty) d.line(sale.client, size: 26, bold: true);
  if (sale.phone.isNotEmpty) d.line(tr('الهاتف: ${sale.phone}', 'Tél : ${sale.phone}'), size: 26, bold: true);
  if (sale.address.isNotEmpty) d.line(sale.address, size: 24);
}

/// The kitchen's copy: big order number, what to make and how, no prices.
ReceiptDoc kitchenTicket(Sale sale, List<CartLine> all, {String place = 'kitchen'}) {
  final lines = [
    for (final l in all)
      if (!l.isDelivery) l,
  ];
  final d = ReceiptDoc();
  d.title(place == 'counter' ? tr('كاونتر', 'Comptoir') : tr('مطبخ', 'Cuisine'), size: 26);
  d.title('#${sale.orderNo ?? sale.number}', size: 72);
  if (orderTypes[sale.orderType] != null) d.title(orderTypes[sale.orderType]!, size: 34);
  if (sale.table.isNotEmpty) d.title(tr('طاولة ${sale.table}', 'Table ${sale.table}'), size: 40);
  d.center(stampText(sale.at));
  _deliveryTo(d, sale);
  d.rule();
  for (final l in lines) {
    d.line('${qtyText(l.qty, l.byWeight)} × ${l.name}', size: 32, bold: true);
    if (l.options.isNotEmpty) d.line(l.options, size: 26);
    if (l.note.isNotEmpty) d.line('※ ${l.note}', size: 28, bold: true);
    d.gap(8);
  }
  d.rule();
  final pieces = lines.fold(0.0, (s, l) => s + l.qty);
  d.center(tr('${money(pieces)} قطعة', '${money(pieces)} articles'), size: 24);
  return d;
}

/// Given to a customer who pays back part of a debt.
ReceiptDoc debtReceipt(ShopInfo shop, Customer c, int amount, DateTime at) {
  final d = ReceiptDoc();
  _header(d, shop);
  d.title(tr('وصل تسديد', 'Reçu de paiement'), size: 30);
  d.center(stampText(at));
  d.rule();
  d.line(c.name, size: 28, bold: true);
  d.pair(tr('المبلغ المدفوع', 'Montant payé'), tr('${money(amount)} دج', '${money(amount)} DA'), size: 30, bold: true);
  d.pair(tr('الباقي عليه', 'Reste dû'), tr('${money(c.balance)} دج', '${money(c.balance)} DA'), bold: true);
  return d;
}

/// Everything a customer bought on credit and paid back.
ReceiptDoc statementReceipt(
  ShopInfo shop,
  Customer c,
  List<({DateTime at, int amount, int? sale})> history,
  DateTime at,
) {
  final d = ReceiptDoc();
  _header(d, shop);
  d.title(tr('كشف حساب', 'Relevé de compte'), size: 30);
  d.line(c.name, size: 28, bold: true);
  if (c.phone.isNotEmpty) d.pair(tr('الهاتف', 'Téléphone'), c.phone);
  d.center(stampText(at));
  d.rule();
  for (final h in history) {
    d.pair(
      tr(
        '${h.at.day}/${h.at.month}  ${h.amount > 0 ? 'شراء فاتورة ${1000 + h.sale!}' : 'تسديد'}',
        '${h.at.day}/${h.at.month}  ${h.amount > 0 ? 'Achat ticket ${1000 + h.sale!}' : 'Paiement'}',
      ),
      '${h.amount > 0 ? '+' : '−'}${money(h.amount.abs())}',
      size: 22,
    );
  }
  d.rule();
  d.pair(tr('الباقي عليه', 'Reste dû'), tr('${money(c.balance)} دج', '${money(c.balance)} DA'), size: 32, bold: true);
  return d;
}

/// Products to take off the shelf or sell first.
ReceiptDoc expiryReceipt(ShopInfo shop, List<Product> list, DateTime at) {
  final d = ReceiptDoc();
  _header(d, shop);
  d.title(tr('الصلاحية', 'Péremption'), size: 30);
  d.center(stampText(at));
  d.rule();
  for (final p in list) {
    final left = p.daysLeft(at)!;
    d.line(p.name, bold: true);
    d.pair(
      dateText(p.expiry),
      left < 0
          ? tr('منتهية', 'Périmé')
          : (left == 0 ? tr('تنتهي اليوم', 'Expire aujourd’hui') : tr('بعد $left يوم', 'Dans $left jours')),
      size: 22,
    );
  }
  d.rule();
  return d;
}

/// Products running out, grouped under the supplier to call.
ReceiptDoc lowStockReceipt(
  ShopInfo shop,
  int limit,
  List<Product> low,
  Supplier? Function(int?) supplier,
  DateTime at,
) {
  final d = ReceiptDoc();
  _header(d, shop);
  d.title(tr('النواقص (أقل من $limit)', 'Manquants (moins de $limit)'), size: 30);
  d.center(stampText(at));
  final groups = <int?, List<Product>>{};
  for (final p in low) {
    groups.putIfAbsent(supplier(p.supplierId)?.id, () => []).add(p);
  }
  for (final entry in groups.entries) {
    final s = supplier(entry.key);
    d.rule();
    d.line(
      s == null ? tr('بدون مورّد', 'Sans fournisseur') : tr('المورّد: ${s.name}', 'Fournisseur : ${s.name}'),
      size: 28,
      bold: true,
    );
    if (s != null && s.phone.isNotEmpty) d.pair(tr('الهاتف', 'Téléphone'), s.phone, size: 30, bold: true);
    for (final p in entry.value) {
      d.pair(
        p.name,
        tr(
          'بقي ${qtyText(p.stock! < 0 ? 0 : p.stock!, p.byWeight)}',
          'Reste ${qtyText(p.stock! < 0 ? 0 : p.stock!, p.byWeight)}',
        ),
      );
    }
  }
  d.rule();
  return d;
}

ReceiptDoc dayReceipt(ShopInfo shop, DayTotals t) {
  final d = ReceiptDoc();
  _header(d, shop);
  d.title(
    tr('حصيلة ${t.day.day}/${t.day.month}/${t.day.year}', 'Bilan ${t.day.day}/${t.day.month}/${t.day.year}'),
    size: 30,
  );
  d.rule();
  d.pair(tr('عدد الفواتير', 'Nombre de tickets'), '${t.count}');
  d.pair(tr('المبيعات', 'Ventes'), tr('${money(t.sales)} دج', '${money(t.sales)} DA'));
  if (t.credit > 0) {
    d.pair(tr('منها بالدين', 'Dont à crédit'), tr('${money(t.credit)} دج', '${money(t.credit)} DA'), size: 22);
  }
  d.pair(tr('الربح', 'Bénéfice'), tr('${money(t.profit)} دج', '${money(t.profit)} DA'));
  if (t.expenses > 0) {
    d.pair(
      tr('الربح بعد المصاريف', 'Bénéfice après dépenses'),
      tr('${money(t.netProfit)} دج', '${money(t.netProfit)} DA'),
    );
  }
  if (t.uncosted > 0) {
    d.pair(
      tr('مبيعات بلا سعر شراء', 'Ventes sans prix d’achat'),
      tr('${money(t.uncosted)} دج', '${money(t.uncosted)} DA'),
      size: 20,
    );
  }
  d.rule();
  d.pair(tr('صندوق الصباح', 'Caisse du matin'), tr('${money(t.morning)} دج', '${money(t.morning)} DA'));
  d.pair(
    tr('+ مبيعات نقداً', '+ Ventes en espèces'),
    tr('${money(t.sales - t.credit)} دج', '${money(t.sales - t.credit)} DA'),
  );
  if (t.debtPaid > 0) {
    d.pair(tr('+ تسديد ديون', '+ Dettes payées'), tr('${money(t.debtPaid)} دج', '${money(t.debtPaid)} DA'));
  }
  if (t.expenses > 0) d.pair(tr('− مصاريف', '− Dépenses'), tr('${money(t.expenses)} دج', '${money(t.expenses)} DA'));
  if (t.suppliers > 0) {
    d.pair(
      tr('− دفع للموردين', '− Paiements fournisseurs'),
      tr('${money(t.suppliers)} دج', '${money(t.suppliers)} DA'),
    );
  }
  if (t.withdrawals > 0) {
    d.pair(tr('− سحب', '− Retraits'), tr('${money(t.withdrawals)} دج', '${money(t.withdrawals)} DA'));
  }
  d.pair(
    tr('المنتظر في الصندوق', 'Attendu en caisse'),
    tr('${money(t.inDrawer)} دج', '${money(t.inDrawer)} DA'),
    size: 30,
    bold: true,
  );
  return d;
}

ReceiptDoc countReceipt(ShopInfo shop, StockCount count) {
  final d = ReceiptDoc();
  _header(d, shop);
  d.title(tr('نتيجة الجرد', 'Résultat de l’inventaire'), size: 30);
  d.center(stampText(count.at));
  d.pair(tr('منتجات تم فحصها', 'Produits vérifiés'), '${count.items.length}');
  d.rule();
  if (count.missing.isEmpty) d.line(tr('لا يوجد نقص', 'Aucun manque'), bold: true);
  if (count.missing.isNotEmpty) d.line(tr('النقص', 'Manque'), size: 28, bold: true);
  for (final i in count.missing) {
    d.line(i.name, bold: true);
    d.pair(
      tr(
        'المسجّل ${qtyText(i.expected!, i.byWeight)} · الموجود ${qtyText(i.actual, i.byWeight)}',
        'Enregistré ${qtyText(i.expected!, i.byWeight)} · Trouvé ${qtyText(i.actual, i.byWeight)}',
      ),
      tr('${money(-i.value)} دج', '${money(-i.value)} DA'),
      size: 20,
    );
  }
  if (count.extra.isNotEmpty) {
    d.rule();
    d.line(tr('الزيادة', 'Surplus'), size: 28, bold: true);
    for (final i in count.extra) {
      d.pair(i.name, '+${qtyText(i.difference, i.byWeight)}', size: 22);
    }
  }
  d.rule();
  d.pair(
    tr('قيمة النقص بسعر البيع', 'Valeur du manque au prix de vente'),
    tr('${money(count.lostValue)} دج', '${money(count.lostValue)} DA'),
    bold: true,
  );
  d.pair(
    tr('قيمة النقص بسعر الشراء', 'Valeur du manque au prix d’achat'),
    tr('${money(count.lostCost)} دج', '${money(count.lostCost)} DA'),
  );
  return d;
}

ReceiptDoc testReceipt(ShopInfo shop) {
  final d = ReceiptDoc();
  _header(d, shop);
  d.title(tr('تجربة الطابعة', 'Test de l’imprimante'));
  d.rule();
  d.pair(tr('خبز ٢ × 15', 'Pain 2 × 15'), '30');
  d.pair(tr('المجموع', 'Total'), tr('30 دج', '30 DA'), size: 36, bold: true);
  return d;
}
