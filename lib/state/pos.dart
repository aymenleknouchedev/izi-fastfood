import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../data/backup.dart';
import '../data/db.dart';
import '../data/models.dart';
import '../devices/printer.dart';
import '../devices/receipt.dart';
import '../devices/sounds.dart';
import '../core/i18n.dart';

class Pos extends ChangeNotifier {
  Pos(this.db, {DateTime Function()? clock, Printer? printer, Sounds? sounds, Directory? backupFolder})
    : backups = backupFolder == null ? null : Backups(db, backupFolder),
      now = clock ?? DateTime.now,
      printer = printer ?? NoPrinter(),
      sounds = sounds ?? Sounds() {
    this.sounds.enabled = flag('sounds', true);
    language.value = text('lang', 'ar');
    products = db.products();
    categories = db.categories();
    suppliers = db.suppliers();
    customers = db.customers();
    final open = db.loadBills();
    bills = open.$1;
    active = open.$2;
    for (final b in bills) {
      if (b.lines.isEmpty) b.type = defaultType;
    }
  }

  static const maxBills = 6;

  final Db db;
  final DateTime Function() now;
  final Printer printer;
  final Sounds sounds;

  /// Null where nothing is backed up (tests).
  final Backups? backups;

  late List<Product> products;
  late List<MenuSection> categories;
  late List<Supplier> suppliers;
  late List<Customer> customers;
  late List<Bill> bills;
  late int active;

  /// The sale just paid; its total stays on screen until the next action.
  Sale? paid;
  List<CartLine> _paidLines = [];

  /// Last printing or backup problem, shown to the cashier once.
  String? printError;

  /// Papers that found no printer: the screen shows them instead, until closed.
  List<ReceiptDoc> onScreen = [];

  void _toScreen(ReceiptDoc doc) {
    onScreen = [...onScreen, doc];
    notifyListeners();
  }

  void closeScreenPapers() {
    onScreen = [];
    notifyListeners();
  }

  Bill get bill => bills[active];
  List<CartLine> get cart => bill.lines;
  int get selected => bill.selected;
  int get total => bill.total;
  bool get hasOpenBills => bills.any((b) => b.lines.isNotEmpty);

  CartLine? get current => selected >= 0 && selected < cart.length ? cart[selected] : null;

  List<Product> get pinned => [
    for (final p in products)
      if (p.pinned) p,
  ];

  /// What the menu shows under a section; null shows the items in no section.
  List<Product> menu(int? categoryId) => [
    for (final p in pinned)
      if (p.categoryId == categoryId || (categoryId == null && category(p.categoryId) == null)) p,
  ];

  MenuSection? category(int? id) {
    for (final c in categories) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// Dine-in, takeaway or delivery for a new order, as chosen in the settings.
  String get defaultType => orderTypes.containsKey(text('orderType')) ? text('orderType') : 'here';

  Product? byId(int? id) {
    for (final p in products) {
      if (p.id == id) return p;
    }
    return null;
  }

  Product? byBarcode(String code) {
    for (final p in products) {
      if (p.barcode == code) return p;
    }
    return null;
  }

  Supplier? supplier(int? id) {
    for (final s in suppliers) {
      if (s.id == id) return s;
    }
    return null;
  }

  /// Quantity of a product already sitting in the open bills.
  double reserved(int id) =>
      bills.fold(0, (s, b) => s + b.lines.where((l) => l.productId == id).fold(0.0, (t, l) => t + l.qty));

  bool soldOut(Product p) => p.stock != null && p.stock! - reserved(p.id!) <= 0.0005;

  /// Writes a line of the owner's log, stamped to the second.
  void log(String kind, String text, [int? amount]) => db.addAudit(now(), kind, text, amount);

  static String _qty(double q, bool byWeight) => byWeight
      ? tr('${q.toStringAsFixed(3)} كغ', '${q.toStringAsFixed(3)} kg')
      : (q == q.roundToDouble() ? '${q.round()}' : q.toStringAsFixed(3));

  void _changed() {
    db.saveBills(bills, active);
    notifyListeners();
  }

  // Customers.

  void newCustomer() {
    paid = null;
    if (cart.isNotEmpty && bills.length < maxBills) {
      var n = 1;
      while (bills.any((b) => b.number == n)) {
        n++;
      }
      bills.add(Bill(n, null, defaultType));
      active = bills.length - 1;
    }
    _changed();
  }

  void switchTo(int index) {
    if (index == active) return;
    final target = bills[index];
    if (cart.isEmpty) bills.removeAt(active);
    active = bills.indexOf(target);
    paid = null;
    _changed();
  }

  void add(CartLine line) {
    paid = null;
    // A delivery order starts with the usual fee, when the owner set one.
    if (cart.isEmpty && bill.type == 'delivery' && defaultDeliveryFee > 0) {
      cart.add(_deliveryLine(defaultDeliveryFee));
    }
    final i = cart.indexWhere(line.sameAs);
    if (i < 0) {
      // Food goes above the delivery fee, which stays last.
      final at = cart.isNotEmpty && cart.last.isDelivery ? cart.length - 1 : cart.length;
      cart.insert(at, line);
      bill.selected = at;
    } else {
      cart[i].qty += line.qty;
      bill.selected = i;
    }
    _changed();
  }

  void setType(String type) {
    if (bill.type == type) return;
    bill.type = type;
    paid = null;
    if (type == 'delivery') {
      if (cart.isNotEmpty && deliveryFee == 0 && defaultDeliveryFee > 0) cart.add(_deliveryLine(defaultDeliveryFee));
    } else {
      cart.removeWhere((l) => l.isDelivery);
    }
    bill.selected = cart.length - 1;
    _changed();
  }

  /// The usual delivery fee from the settings; 0 when there is none.
  int get defaultDeliveryFee => number('deliveryFee', 0);

  /// The delivery fee of the order on screen; 0 when there is none.
  int get deliveryFee => cart.where((l) => l.isDelivery).fold(0, (s, l) => s + l.total);

  CartLine _deliveryLine(int fee) =>
      CartLine(name: tr('توصيل', 'Livraison'), price: fee, qty: 1, art: CartLine.deliveryArt);

  /// Sets what this delivery costs; 0 takes the fee away.
  void setDeliveryFee(int fee) {
    paid = null;
    cart.removeWhere((l) => l.isDelivery);
    if (fee > 0) cart.add(_deliveryLine(fee));
    bill.selected = cart.length - 1;
    _changed();
  }

  /// What the kitchen must know about the chosen line.
  void setNote(String note) {
    final line = current;
    if (line == null) return;
    line.note = note.trim();
    // Two lines made the same way become one.
    final twin = cart.indexWhere((l) => !identical(l, line) && l.sameAs(line));
    if (twin >= 0) {
      final keep = cart[twin]..qty += line.qty;
      cart.remove(line);
      bill.selected = cart.indexOf(keep);
    }
    _changed();
  }

  void select(int i) {
    bill.selected = i;
    notifyListeners();
  }

  void setQty(double qty) {
    final line = current;
    if (line == null) return;
    if (qty <= 0) return removeSelected();
    if (qty < line.qty) {
      log(
        'bill',
        tr(
          'إنقاص كمية في فاتورة زبون ${bill.number}: ${line.name} من ${_qty(line.qty, line.byWeight)} '
              'إلى ${_qty(qty, line.byWeight)}',
          'Quantité baissée sur le ticket client ${bill.number} : ${line.name} de ${_qty(line.qty, line.byWeight)} '
              'à ${_qty(qty, line.byWeight)}',
        ),
        ((line.qty - qty) * line.price).round(),
      );
    }
    line.qty = qty;
    _changed();
  }

  void removeSelected() {
    final line = current;
    if (line == null) return;
    log(
      'bill',
      tr(
        'حذف من فاتورة زبون ${bill.number}: ${line.name} × ${_qty(line.qty, line.byWeight)}',
        'Retiré du ticket client ${bill.number} : ${line.name} × ${_qty(line.qty, line.byWeight)}',
      ),
      line.total,
    );
    cart.removeAt(selected);
    bill.selected = cart.length - 1;
    _changed();
  }

  /// Throws the active bill away.
  void clear() {
    if (cart.isNotEmpty) {
      log(
        'bill',
        tr(
          'إلغاء فاتورة زبون ${bill.number} قبل الدفع: ${cart.map((l) => '${l.name} × ${_qty(l.qty, l.byWeight)}').join('، ')}',
          'Ticket client ${bill.number} annulé avant paiement : ${cart.map((l) => '${l.name} × ${_qty(l.qty, l.byWeight)}').join(', ')}',
        ),
        total,
      );
    }
    if (bills.length > 1) {
      bills.removeAt(active);
      active = bills.length - 1;
    } else {
      cart.clear();
      bill.selected = -1;
      bill.type = defaultType;
    }
    _changed();
  }

  // Selling.

  Customer? customer(int? id) {
    for (final c in customers) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// One touch: the cashier works out the change themselves. With [on], the
  /// bill is added to that customer's debt and no money comes in.
  void pay({Customer? on}) {
    if (cart.isEmpty) return;
    paid = db.addSale(cart, now(), customerId: on?.id, type: bill.type, info: bill);
    if (on == null) {
      log('sale', tr('بيع فاتورة ${paid!.number}', 'Vente ticket ${paid!.number}'), paid!.total);
    } else {
      customers = db.customers();
      log(
        'credit',
        tr('بيع بالدين فاتورة ${paid!.number} لـ ${on.name}', 'Vente à crédit ticket ${paid!.number} pour ${on.name}'),
        paid!.total,
      );
    }
    _paidLines = cart;
    bill.lines = [];
    bill.selected = -1;
    bill.type = defaultType;
    bill.clearInfo();
    products = db.products();
    sounds.sold();
    _changed();
    if (flag('autoPrint', true)) printSale(paid!, _paidLines, openDrawer: flag('drawer', false));
    if (flag('kitchen', true)) printKitchen(paid!, _paidLines);
  }

  void undoPay() {
    final sale = paid;
    if (sale == null || cart.isNotEmpty) return;
    db.voidSale(sale.id);
    log(
      'sale',
      tr(
        'تراجع عن بيع فاتورة ${sale.number} وإعادتها إلى الشاشة',
        'Vente du ticket ${sale.number} annulée et remise à l’écran',
      ),
      sale.total,
    );
    customers = db.customers();
    bill.lines = _paidLines;
    bill.selected = cart.length - 1;
    bill.type = sale.orderType ?? defaultType;
    bill
      ..table = sale.table
      ..phone = sale.phone
      ..client = sale.client
      ..address = sale.address;
    products = db.products();
    paid = null;
    _changed();
  }

  void voidSale(Sale sale) {
    final id = sale.id;
    if (sale.voided) return;
    db.voidSale(id);
    log('sale', tr('إلغاء فاتورة مدفوعة ${sale.number}', 'Ticket payé ${sale.number} annulé'), sale.total);
    if (paid?.id == id) paid = null;
    reload();
  }

  // Printing.

  String text(String key, [String fallback = '']) => db.setting(key) ?? fallback;
  bool flag(String key, bool fallback) => (db.setting(key) ?? (fallback ? '1' : '0')) == '1';
  int number(String key, int fallback) => int.tryParse(db.setting(key) ?? '') ?? fallback;

  void set(String key, Object? value) {
    db.setSetting(key, value is bool ? (value ? '1' : '0') : value?.toString());
    if (key == 'sounds') sounds.enabled = value == true;
    if (key == 'lang') language.value = '$value';
    notifyListeners();
  }

  ShopInfo get shop => ShopInfo(name: text('shopName'), phone: text('shopPhone'), address: text('shopAddress'));

  /// Sends a document to the receipt printer chosen in the settings, or to [to].
  Future<bool> printDoc(ReceiptDoc doc, {bool openDrawer = false, String? to}) async {
    final name = to ?? text('printer');
    try {
      if (name.isEmpty) {
        throw PrinterException(tr('لم تُختر طابعة في الإعدادات', 'Aucune imprimante choisie dans les réglages'));
      }
      await printer.send(name, await doc.escPos(openDrawer: openDrawer));
      return true;
    } on Exception catch (e) {
      printError = e is PrinterException ? e.message : tr('تعذّرت الطباعة', 'Impression impossible');
      _toScreen(doc);
      return false;
    }
  }

  Future<bool> printSale(Sale sale, List<CartLine> lines, {bool openDrawer = false}) {
    // No printer set up: no complaint, the ticket shows on the screen.
    if (text('printer').isEmpty) {
      _toScreen(receiptFor(sale, lines));
      return Future.value(false);
    }
    return printDoc(receiptFor(sale, lines), openDrawer: openDrawer);
  }

  /// The kitchen's copy goes to its own printer when one is chosen, else to the counter's.
  String get kitchenPrinter => text('kitchenPrinter').isEmpty ? text('printer') : text('kitchenPrinter');

  /// Where a line is made: its section says kitchen, counter or no ticket.
  String placeOf(CartLine l) {
    if (l.productId == null) return 'kitchen';
    return category(byId(l.productId!)?.categoryId)?.printer ?? 'kitchen';
  }

  /// One making ticket per place: the kitchen's to its printer, the counter's to the receipt printer.
  Future<bool> printKitchen(Sale sale, List<CartLine> lines) async {
    var ok = true;
    for (final place in ['kitchen', 'counter']) {
      final mine = [
        for (final l in lines)
          if (!l.isDelivery && placeOf(l) == place) l,
      ];
      if (mine.isEmpty) continue;
      final doc = kitchenTicket(sale, mine, place: place);
      final to = place == 'kitchen' ? kitchenPrinter : text('printer');
      if (to.isEmpty) {
        _toScreen(doc);
        ok = false;
      } else {
        ok = await printDoc(doc, to: to) && ok;
      }
    }
    return ok;
  }

  // Orders: tables, delivery customers, the kitchen screen, items sold out today.

  void setTable(String table) {
    bill.table = table.trim();
    _changed();
  }

  void setDeliveryInfo({required String phone, required String client, required String address}) {
    bill
      ..phone = phone.trim()
      ..client = client.trim()
      ..address = address.trim();
    _changed();
  }

  /// A delivery customer met before, found by phone number.
  Client? clientByPhone(String phone) => phone.trim().isEmpty ? null : db.client(phone.trim());

  /// Today's orders still being made, oldest first.
  List<Sale> get cooking => [
    for (final s in db.kitchenOrders(now()))
      if (s.readyAt == null) s,
  ];

  /// Today's ready orders, last ready first.
  List<Sale> get ready => [
    for (final s in db.kitchenOrders(now()))
      if (s.readyAt != null) s,
  ]..sort((a, b) => b.readyAt!.compareTo(a.readyAt!));

  void setReady(Sale sale, bool ready) {
    db.setReady(sale.id, ready ? now() : null);
    if (ready) sounds.sold();
    notifyListeners();
  }

  /// Items the owner marked as finished for today; they come back tomorrow.
  Set<int> get outToday {
    final v = text('outToday');
    final day = dayKey(now());
    if (!v.startsWith('$day:')) return {};
    return {for (final x in v.substring(day.length + 1).split(',')) ?int.tryParse(x)};
  }

  bool isOutToday(Product p) => outToday.contains(p.id);

  void toggleOutToday(Product p) {
    final ids = outToday;
    ids.contains(p.id) ? ids.remove(p.id) : ids.add(p.id!);
    set('outToday', '${dayKey(now())}:${ids.join(',')}');
    log(
      'stock',
      ids.contains(p.id)
          ? tr('${p.name}: نفد اليوم', '${p.name} : épuisé aujourd’hui')
          : tr('${p.name}: متوفر من جديد', '${p.name} : de nouveau disponible'),
    );
  }

  /// A credit sale's ticket also says who owes it and how much in all.
  ReceiptDoc receiptFor(Sale sale, List<CartLine> lines) {
    final c = customer(sale.customerId);
    return saleReceipt(shop, sale, lines, customer: c);
  }

  // The daily backup.

  /// Writes today's copy if there is none yet; [force] writes it again.
  bool backup({bool force = false}) {
    final b = backups;
    if (b == null) return false;
    try {
      if (!force && b.doneFor(now())) return true;
      b.write(now());
      db.setSetting('backupAt', '${now().millisecondsSinceEpoch}');
      db.setSetting('backupError', null);
      notifyListeners();
      return true;
    } on Exception catch (e) {
      debugPrint('backup failed: $e');
      db.setSetting('backupError', '1');
      printError = tr('تعذّر حفظ النسخة الاحتياطية', 'Impossible d’enregistrer la sauvegarde');
      notifyListeners();
      return false;
    }
  }

  // Products and suppliers.

  void reload() {
    products = db.products();
    categories = db.categories();
    suppliers = db.suppliers();
    customers = db.customers();
    notifyListeners();
  }

  /// A new price applies at once, also to goods waiting in open bills.
  void _reprice(int id, int price) {
    for (final b in bills) {
      for (final l in b.lines) {
        if (l.productId == id) l.price = price;
      }
    }
    db.saveBills(bills, active);
  }

  /// Returns the saved product, or null when another one already uses the barcode.
  Product? saveProduct(Product p, {bool quiet = false}) {
    if (p.barcode != null && products.any((o) => o.barcode == p.barcode && o.id != p.id)) return null;
    if (!quiet) _logChanges(byId(p.id), p);
    final id = db.saveProduct(p);
    _reprice(id, p.price);
    reload();
    return byId(id);
  }

  void _logChanges(Product? old, Product p) {
    String q(double? v) => v == null ? tr('غير مسجّلة', 'non enregistrée') : _qty(v, p.byWeight);
    if (old == null) {
      log(
        'stock',
        tr(
          'منتج جديد: ${p.name} · الكمية ${q(p.stock)} · سعر البيع ${p.price}',
          'Nouveau produit : ${p.name} · quantité ${q(p.stock)} · prix de vente ${p.price}',
        ),
        p.price,
      );
      return;
    }
    final changes = [
      if (old.name != p.name) tr('الاسم: ${old.name} ← ${p.name}', 'Nom : ${old.name} → ${p.name}'),
      if (old.stock != p.stock)
        tr('الكمية: ${q(old.stock)} ← ${q(p.stock)}', 'Quantité : ${q(old.stock)} → ${q(p.stock)}'),
      if (old.price != p.price) tr('سعر البيع: ${old.price} ← ${p.price}', 'Prix de vente : ${old.price} → ${p.price}'),
      if (old.cost != p.cost)
        tr('سعر الشراء: ${old.cost ?? '—'} ← ${p.cost ?? '—'}', 'Prix d’achat : ${old.cost ?? '—'} → ${p.cost ?? '—'}'),
      if (old.barcode != p.barcode)
        tr(
          'الباركود: ${old.barcode ?? '—'} ← ${p.barcode ?? '—'}',
          'Code-barres : ${old.barcode ?? '—'} → ${p.barcode ?? '—'}',
        ),
      if (old.expiry != p.expiry)
        tr(
          'الصلاحية: ${dateText(old.expiry)} ← ${dateText(p.expiry)}',
          'Péremption : ${dateText(old.expiry)} → ${dateText(p.expiry)}',
        ),
    ];
    if (changes.isNotEmpty) {
      log('stock', tr('تعديل ${old.name}: ${changes.join(' · ')}', 'Modifié ${old.name} : ${changes.join(' · ')}'));
    }
  }

  /// New goods arriving: adds to the stock and takes the new prices.
  Product restock(
    Product p,
    double quantity, {
    required int cost,
    required int price,
    bool? pinned,
    String? art,
    int? supplierId,
    DateTime? expiry,
  }) {
    final fresh = byId(p.id)!;
    final left = max(fresh.stock ?? 0, 0).toDouble();
    // Old and new goods share the shelf: average what they cost.
    final average = left > 0 && fresh.cost != null
        ? ((left * fresh.cost! + quantity * cost) / (left + quantity)).round()
        : cost;
    final pin = pinned ?? fresh.pinned;
    // Older goods still on the shelf go first, so the earlier date counts.
    final DateTime? date;
    if (left <= 0) {
      date = expiry;
    } else if (expiry == null || fresh.expiry == null) {
      date = expiry ?? fresh.expiry;
    } else {
      date = expiry.isBefore(fresh.expiry!) ? expiry : fresh.expiry;
    }
    log(
      'stock',
      tr(
        'كمية جديدة: ${fresh.name} +${_qty(quantity, fresh.byWeight)} (من ${_qty(left, fresh.byWeight)} '
            'إلى ${_qty(left + quantity, fresh.byWeight)}) · شراء $cost · بيع $price',
        'Nouvelle quantité : ${fresh.name} +${_qty(quantity, fresh.byWeight)} (de ${_qty(left, fresh.byWeight)} '
            'à ${_qty(left + quantity, fresh.byWeight)}) · achat $cost · vente $price',
      ),
      (quantity * cost).round(),
    );
    final saved = saveProduct(
      fresh.copyWith(
        price: price,
        cost: average,
        stock: left + quantity,
        pinned: pin,
        art: art,
        pinOrder: pin && !fresh.pinned ? nextPinOrder : fresh.pinOrder,
        supplierId: supplierId,
      ),
      quiet: true,
    )!;
    // copyWith keeps a date it is not given, so set it apart.
    return date == saved.expiry ? saved : saveProduct(saved.withExpiry(date), quiet: true)!;
  }

  /// Products expiring within [days] days, or already past, soonest first.
  List<Product> expiring(int days) {
    final n = now();
    return [
      for (final p in products)
        if (p.expiry != null && p.daysLeft(n)! <= days) p,
    ]..sort((a, b) => a.expiry!.compareTo(b.expiry!));
  }

  void setExpiry(Product p, DateTime? date) => saveProduct(byId(p.id)!.withExpiry(date));

  void deleteProduct(int id) {
    final p = byId(id);
    if (p != null) log('stock', tr('حذف المنتج ${p.name}', 'Produit supprimé ${p.name}'));
    db.deleteProduct(id);
    reload();
  }

  void deleteDemoProducts() {
    db.deleteDemoMenu();
    reload();
  }

  // Menu sections.

  int saveCategory(MenuSection c) {
    final id = db.saveCategory(c);
    log(
      'stock',
      c.id == null
          ? tr('قسم جديد: ${c.name}', 'Nouvelle catégorie : ${c.name}')
          : tr('تعديل القسم ${c.name}', 'Catégorie modifiée ${c.name}'),
    );
    reload();
    return id;
  }

  void deleteCategory(MenuSection c) {
    db.deleteCategory(c.id!);
    log('stock', tr('حذف القسم ${c.name}', 'Catégorie supprimée ${c.name}'));
    reload();
  }

  void moveCategory(MenuSection c, int delta) {
    final ids = [for (final x in categories) x.id!];
    final i = ids.indexOf(c.id!);
    final j = i + delta;
    if (i < 0 || j < 0 || j >= ids.length) return;
    ids.insert(j, ids.removeAt(i));
    db.setCategoryOrder(ids);
    reload();
  }

  void movePin(Product p, int delta) {
    final ids = [for (final x in pinned) x.id!];
    final i = ids.indexOf(p.id!);
    final j = i + delta;
    if (i < 0 || j < 0 || j >= ids.length) return;
    ids.insert(j, ids.removeAt(i));
    db.setPinOrder(ids);
    reload();
  }

  int get nextPinOrder => pinned.fold(0, (m, p) => p.pinOrder >= m ? p.pinOrder + 1 : m);

  int saveSupplier(Supplier s) {
    final id = db.saveSupplier(s);
    reload();
    return id;
  }

  void deleteSupplier(int id) {
    db.deleteSupplier(id);
    reload();
  }

  /// Tracked products with less than [limit] left, the emptiest first.
  List<Product> lowStock(int limit) => [
    for (final p in products)
      if (p.stock != null && p.stock! < limit) p,
  ]..sort((a, b) => a.stock!.compareTo(b.stock!));

  // The owner's stock count. The draft is saved as it goes, to survive a power cut.

  Map<int, CountItem> get countDraft {
    final text = db.setting('count');
    return text == null ? {} : {for (final i in Db.decodeCount(text)) i.productId: i};
  }

  void _saveDraft(Map<int, CountItem> draft) {
    db.setSetting('count', draft.isEmpty ? null : jsonEncode([for (final i in draft.values) i.toJson()]));
    notifyListeners();
  }

  /// [actual] null means "the quantity shown is right".
  void check(Product p, [double? actual]) {
    final expected = p.stock;
    _saveDraft(
      countDraft
        ..[p.id!] = CountItem(
          productId: p.id!,
          name: p.name,
          expected: expected,
          actual: actual ?? expected ?? 0,
          price: p.price,
          cost: p.cost,
          byWeight: p.byWeight,
        ),
    );
  }

  void uncheck(int id) => _saveDraft(countDraft..remove(id));
  void discardCount() => _saveDraft({});

  StockCount finishCount() {
    final result = StockCount(now(), countDraft.values.toList());
    db.applyCount(result.items, result.at);
    log(
      'stock',
      tr(
        'إنهاء الجرد: فُحص ${result.items.length} · نقص ${result.missing.length} منتجاً · '
            'زيادة ${result.extra.length}',
        'Fin d’inventaire : vérifiés ${result.items.length} · manque ${result.missing.length} produits · '
            'surplus ${result.extra.length}',
      ),
      result.lostValue,
    );
    reload();
    return result;
  }

  // The owner's PIN.

  bool get hasPin => db.setting('pin') != null;

  static String _hash(String salt, String value) => sha256.convert(utf8.encode('$salt:$value')).toString();

  static String _digits(int n) {
    final r = Random.secure();
    return List.generate(n, (_) => r.nextInt(10)).join();
  }

  /// Stores a new 5-digit PIN and returns the recovery code that replaces it if forgotten.
  String setPin(String pin) {
    final salt = _digits(16);
    final recovery = _digits(8);
    db.setSetting('salt', salt);
    db.setSetting('pin', _hash(salt, pin));
    db.setSetting('recovery', _hash(salt, recovery));
    log('owner', tr('إنشاء رمز مالك جديد', 'Nouveau code propriétaire créé'));
    notifyListeners();
    return recovery;
  }

  bool checkPin(String pin) {
    final ok = db.setting('pin') == _hash(text('salt'), pin);
    if (!ok) log('owner', tr('رمز مالك خاطئ', 'Code propriétaire incorrect'));
    return ok;
  }

  bool checkRecovery(String code) {
    final ok = db.setting('recovery') == _hash(text('salt'), code);
    log(
      'owner',
      ok ? tr('استعمال رمز الاسترجاع', 'Code de secours utilisé') : tr('رمز استرجاع خاطئ', 'Code de secours incorrect'),
    );
    return ok;
  }

  // The drawer.

  void setMorningCash(int amount) {
    final before = db.morningCash(now());
    db.setMorningCash(now(), amount);
    log('cash', tr('صندوق الصباح: $before ← $amount', 'Caisse du matin : $before → $amount'), amount);
    notifyListeners();
  }

  /// Money leaving the drawer for [kind]: expense, supplier or withdraw.
  void addMove(String kind, int amount, String note) {
    db.addMove(CashMove(at: now(), kind: kind, amount: amount, note: note));
    log('cash', '${moveKinds[kind]}${note.isEmpty ? '' : ': $note'}', amount);
    notifyListeners();
  }

  void deleteMove(CashMove m) {
    db.deleteMove(m.id!);
    log(
      m.comesIn ? 'credit' : 'cash',
      tr(
        'حذف ${moveKinds[m.kind]} مسجّل على ${clockText(m.at)}${m.note.isEmpty ? '' : ': ${m.note}'}',
        'Supprimé : ${moveKinds[m.kind]} enregistré à ${clockText(m.at)}${m.note.isEmpty ? '' : ' : ${m.note}'}',
      ),
      m.amount,
    );
    reload();
  }

  // Credit.

  int saveCustomer(Customer c) {
    final id = db.saveCustomer(c);
    log(
      'credit',
      c.id == null
          ? tr('زبون دين جديد: ${c.name} ${c.phone}', 'Nouveau client à crédit : ${c.name} ${c.phone}')
          : tr('تعديل الزبون ${c.name} ${c.phone}', 'Client modifié ${c.name} ${c.phone}'),
    );
    reload();
    return id;
  }

  void deleteCustomer(Customer c) {
    db.deleteCustomer(c.id!);
    log('credit', tr('حذف الزبون ${c.name}', 'Client supprimé ${c.name}'), c.balance);
    reload();
  }

  int get totalDebt => customers.fold(0, (s, c) => s + c.balance);

  /// The customer pays back [amount]; prints a slip when a printer is set.
  void payDebt(Customer c, int amount) {
    db.addMove(CashMove(at: now(), kind: 'debt', amount: amount, customerId: c.id, note: c.name));
    log('credit', tr('تسديد دين من ${c.name}', 'Dette payée par ${c.name}'), amount);
    reload();
    final after = customer(c.id)!;
    if (text('printer').isNotEmpty && flag('autoPrint', true)) {
      printDoc(debtReceipt(shop, after, amount, now()));
    }
  }
}
