import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:izi_food/data/db.dart';
import 'package:izi_food/data/models.dart';
import 'package:izi_food/devices/printer.dart';
import 'package:izi_food/devices/receipt.dart';
import 'package:izi_food/devices/sounds.dart';
import 'package:izi_food/state/pos.dart';
import 'package:izi_food/ui/dialogs.dart';
import 'package:izi_food/ui/low_stock.dart';

class FakePrinter implements Printer {
  final jobs = <Uint8List>[];

  @override
  List<String> list() => ['XP-80'];

  @override
  Future<void> send(String printer, Uint8List data) async => jobs.add(data);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  var now = DateTime(2026, 12, 5, 10);
  late Pos pos;
  setUp(() {
    now = DateTime(2026, 12, 5, 10);
    pos = Pos(Db.memory(), clock: () => now);
  });
  tearDown(() => pos.db.close());

  Product named(String n) => pos.products.firstWhere((p) => p.name == n);
  Product juice({double? stock = 10}) =>
      pos.saveProduct(Product(name: 'Jus', price: 90, cost: 60, stock: stock, barcode: '6130001'))!;

  test('totals pieces and merges repeats, but not lines with other options or notes', () {
    pos.add(CartLine.of(named('Café'), 1));
    pos.add(CartLine.of(named('Café'), 1));
    pos.add(CartLine.of(named('Jus'), 1));
    expect(pos.cart.length, 2);
    expect(pos.total, 160 + 150);
    final burger = named('Burger classique');
    CartLine cheese() => CartLine(productId: burger.id, name: burger.name, price: 450, qty: 1, options: 'جبن');
    pos.add(cheese());
    pos.add(cheese());
    pos.add(CartLine.of(burger, 1));
    expect(pos.cart.length, 4);
    pos.setNote('بدون بصل');
    expect(pos.current!.note, 'بدون بصل');
  });

  test('selling takes from stock; undoing puts it back once', () {
    pos.add(CartLine.of(juice(), 3));
    pos.pay();
    expect(pos.cart, isEmpty);
    expect(pos.paid!.total, 270);
    expect(pos.byBarcode('6130001')!.stock, 7);
    final sale = pos.paid!;
    pos.undoPay();
    expect(pos.total, 270);
    expect(pos.byBarcode('6130001')!.stock, 10);
    pos.voidSale(sale);
    expect(pos.byBarcode('6130001')!.stock, 10);
  });

  test('another customer is served while the first bill waits', () {
    pos.add(CartLine.of(named('Café'), 2));
    pos.newCustomer();
    pos.add(CartLine.of(named('Jus'), 1));
    expect(pos.bills.length, 2);
    pos.pay();
    expect(pos.paid!.total, 150);
    pos.switchTo(0);
    expect(pos.total, 160);
    expect(pos.bills.length, 1);
  });

  test('open bills survive a restart', () {
    pos.add(CartLine.of(named('Café'), 1));
    pos.newCustomer();
    pos.setType('delivery');
    pos.add(CartLine.of(named('Jus'), 1));
    final again = Pos(pos.db);
    expect(again.total, 150);
    expect(again.bill.type, 'delivery');
    again.switchTo(0);
    expect(again.total, 80);
  });

  test('a shop on version 1.0.1 keeps its products, sales and open bills', () {
    final raw = sqlite3.openInMemory();
    for (final sql in Db.schemaV1) {
      raw.execute(sql);
    }
    raw.execute("INSERT INTO products(name,price,category,art,pinned) VALUES('خبز',15,'bread','bread',1)");
    raw.execute('INSERT INTO sales(total, at) VALUES(30, ?)', [now.millisecondsSinceEpoch]);
    const line = '[{"productId":1,"name":"خبز","price":15,"qty":2,"byWeight":false,"art":"bread","category":"x"}]';
    raw.execute("INSERT INTO kv VALUES('cart', ?)", [line]);
    raw.execute('INSERT INTO held(at, lines) VALUES(0, ?)', [line]);
    raw.userVersion = 1;
    final old = Pos(Db(raw), clock: () => now);
    final bread = old.products.firstWhere((p) => p.name == 'خبز');
    expect(bread.stock, isNull);
    expect(bread.options, isEmpty);
    expect(old.categories, isNotEmpty);
    expect(old.bills.map((b) => b.total), [30, 30]);
    expect(old.db.days(now).first.received, 30);
    old.db.close();
  });

  test('barcodes are optional, unique when given, and freed by deletion', () {
    expect(pos.saveProduct(const Product(name: 'بيض بلدي', price: 25, pinned: true)), isNotNull);
    expect(pos.saveProduct(const Product(name: 'بيض كبير', price: 30, pinned: true)), isNotNull);
    expect(pos.saveProduct(const Product(name: 'أ', price: 10, barcode: '613')), isNotNull);
    expect(pos.saveProduct(const Product(name: 'ب', price: 10, barcode: '613')), isNull);
    pos.deleteProduct(pos.byBarcode('613')!.id!);
    expect(pos.saveProduct(const Product(name: 'ب', price: 10, barcode: '613')), isNotNull);
  });

  test('only home screen products carry an icon', () {
    const hidden = Product(name: 'أ', price: 1, art: 'egg');
    expect(CartLine.of(hidden, 1).art, '');
    expect(CartLine.of(hidden.copyWith(pinned: true), 1).art, 'egg');
  });

  test('workers may raise a quantity; the rest needs the owner', () {
    final p = juice();
    expect(needsOwner(p, p.copyWith(stock: 20)), isFalse);
    expect(needsOwner(p, p.copyWith(stock: 5)), isTrue);
    expect(needsOwner(p, p.copyWith(price: 100)), isTrue);
    expect(needsOwner(p, p.copyWith(pinned: true, art: 'juice')), isFalse);
  });

  test('new goods add up, average the cost and reprice waiting bills', () {
    final p = juice();
    pos.add(CartLine.of(p, 1));
    final after = pos.restock(p, 10, cost: 80, price: 110);
    expect(after.stock, 20);
    expect(after.cost, 70);
    expect(pos.total, 110);
  });

  test('days show money received, profit and the morning cash', () {
    pos.db.setMorningCash(now, 2000);
    pos.add(CartLine.of(juice(), 2));
    pos.add(CartLine(name: 'سعر حر', price: 50, qty: 1));
    pos.pay();
    final today = pos.db.days(now).first;
    expect(today.received, 230);
    expect(today.profit, 60);
    expect(today.uncosted, 50);
    expect(today.inDrawer, 2230);
    now = now.add(const Duration(days: 1));
    final days = pos.db.days(now);
    expect(days[0].received, 0);
    expect(days[1].received, 230);
  });

  test('a stock count finds what is missing and corrects the quantity', () {
    final p = juice();
    pos.check(p, 7);
    expect(Pos(pos.db).countDraft.length, 1);
    // A sale after the check stays deducted.
    pos.add(CartLine.of(p, 1));
    pos.pay();
    final result = pos.finishCount();
    expect(result.lostValue, 270);
    expect(result.lostCost, 180);
    expect(pos.byBarcode('6130001')!.stock, 6);
    expect(pos.countDraft, isEmpty);
    expect(countReceipt(pos.shop, pos.db.counts().single).text, contains('270'));
  });

  test('the owner PIN and its recovery code', () {
    final recovery = pos.setPin('12345');
    expect(recovery, hasLength(8));
    expect(pos.checkPin('12345'), isTrue);
    expect(pos.checkPin('54321'), isFalse);
    expect(pos.checkRecovery(recovery), isTrue);
    expect(pos.db.setting('pin'), isNot(contains('12345')));
  });

  test('the low stock paper and file name the supplier to call', () {
    final s = pos.saveSupplier(const Supplier(name: 'مؤسسة النور', phone: '0550123456'));
    pos.saveProduct(Product(name: 'Jus', price: 90, stock: 3, supplierId: s));
    juice(stock: 40);
    final low = pos.lowStock(10);
    expect(low.single.name, 'Jus');
    final paper = lowStockReceipt(pos.shop, 10, low, pos.supplier, now).text;
    expect(paper, allOf(contains('مؤسسة النور'), contains('0550123456'), contains('Jus')));
    expect(lowStockCsv(low, pos.supplier), contains('"0550123456"'));
  });

  test('paying prints the ticket on the chosen printer', () async {
    final printer = FakePrinter();
    final shop = Pos(Db.memory(), printer: printer)..set('printer', 'XP-80');
    shop.add(CartLine.of(shop.products.first, 1));
    shop.pay();
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(printer.jobs.length, 2, reason: 'the receipt, then the kitchen ticket');
    final job = printer.jobs.first;
    expect(job.sublist(0, 2), [0x1B, 0x40]);
    expect(job.sublist(2, 6), [0x1D, 0x76, 0x30, 0]);
    expect(job.sublist(job.length - 4), [0x1D, 0x56, 66, 0]);
    shop.db.close();
  });

  test('pictures become printer dots', () {
    // One black pixel followed by seven white ones.
    final rgba = Uint8List(32)..fillRange(0, 32, 255);
    rgba.fillRange(0, 3, 0);
    final out = encodeRaster(rgba, 8, 1);
    expect(out.sublist(2, 11), [0x1D, 0x76, 0x30, 0, 1, 0, 1, 0, 0x80]);
  });

  test('sounds are valid WAV files', () {
    final data = wav([(440, 100)]);
    expect(String.fromCharCodes(data.sublist(0, 4)), 'RIFF');
    expect(data.length, 44 + 2205 * 2);
  });

  test('search ignores Arabic spelling variants', () {
    expect(matchesQuery(const Product(name: 'قهوة', price: 1), 'قهوه'), isTrue);
    expect(matchesQuery(const Product(name: 'أرز', price: 1), 'ارز'), isTrue);
  });

  test('one backup a day: a full copy and spreadsheets, old days dropped', () async {
    final dir = await Directory.systemTemp.createTemp('pos-backup');
    addTearDown(() => dir.delete(recursive: true));
    var day = DateTime(2026, 12, 5, 9);
    final shop = Pos(Db.memory(), clock: () => day, backupFolder: dir);
    expect(shop.backup(), isTrue);
    shop.add(CartLine.of(shop.products.first, 2));
    shop.pay();
    final first = '${dir.path}/2026-12-05';
    expect(File('$first/sales.csv').readAsStringSync(), isNot(contains(shop.products.first.name)));
    // The next morning completes yesterday's sheet.
    day = DateTime(2026, 12, 6, 8);
    expect(shop.backup(), isTrue);
    expect(File('$first/sales.csv').readAsStringSync(), contains(shop.products.first.name));
    expect(File('${dir.path}/2026-12-06/products.csv').readAsStringSync(), contains(shop.products.first.name));
    final copy = Db.open('${dir.path}/2026-12-06/pos.db');
    expect(copy.recentSales().single.total, shop.db.recentSales().single.total);
    copy.close();
    for (var i = 0; i < 40; i++) {
      day = day.add(const Duration(days: 1));
      shop.backup();
    }
    expect(dir.listSync().length, 30);
    expect(Directory(first).existsSync(), isFalse);
    shop.db.close();
  });

  test('credit: the bill goes on the customer, not in the drawer, until paid back', () {
    final ali = pos.customer(pos.saveCustomer(const Customer(name: 'علي', phone: '0661')))!;
    pos.add(CartLine.of(juice(), 2));
    pos.pay(on: ali);
    expect(pos.customer(ali.id)!.balance, 180);
    expect(pos.receiptFor(pos.paid!, pos.db.saleLines(pos.paid!.id)).text, contains('علي'));
    var today = pos.db.days(now).first;
    expect((today.sales, today.credit, today.received), (180, 180, 0));
    now = now.add(const Duration(minutes: 5));
    pos.payDebt(pos.customer(ali.id)!, 100);
    expect(pos.customer(ali.id)!.balance, 80);
    expect(pos.totalDebt, 80);
    today = pos.db.days(now).first;
    expect(today.received, 100);
    expect(pos.db.customerHistory(ali.id!).map((h) => h.amount), [180, -100]);
    expect(
      statementReceipt(pos.shop, pos.customer(ali.id)!, pos.db.customerHistory(ali.id!), now).text,
      contains('80'),
    );
  });

  test('money taken out of the drawer lowers what should be in it', () {
    pos.setMorningCash(1000);
    pos.add(CartLine.of(juice(), 1));
    pos.pay();
    pos.addMove('expense', 200, 'كهرباء');
    pos.addMove('supplier', 300, 'مؤسسة النور');
    pos.addMove('withdraw', 50, 'المالك');
    final d = pos.db.days(now).first;
    expect((d.paidOut, d.inDrawer, d.netProfit), (550, 1000 + 90 - 550, 30 - 200));
    pos.deleteMove(pos.db.moves(now).firstWhere((m) => m.kind == 'withdraw'));
    expect(pos.db.days(now).first.inDrawer, 1000 + 90 - 500);
    expect(dayReceipt(pos.shop, pos.db.days(now).first).text, contains('مصاريف'));
  });

  test('the owner log keeps every risky action to the second', () {
    pos.add(CartLine.of(juice(), 3));
    now = DateTime(2026, 12, 5, 10, 15, 42);
    pos.setQty(1);
    pos.removeSelected();
    pos.add(CartLine.of(named('Café'), 2));
    pos.clear();
    pos.checkPin('00000');
    final log = pos.db.audit(now);
    expect(log.map((e) => e.kind).toSet(), {'stock', 'bill', 'owner'});
    final cut = log.firstWhere((e) => e.text.startsWith('إنقاص'));
    expect((cut.at.minute, cut.at.second, cut.amount), (15, 42, 180));
    expect(log.any((e) => e.text.startsWith('إلغاء فاتورة')), isTrue);
    expect(clockText(cut.at, seconds: true), '10:15:42');
    expect(pos.db.auditRows(now).length, log.length + 1);
  });

  test('best-before dates: earliest kept, past ones listed first', () {
    final p = pos.saveProduct(Product(name: 'ياغورت', price: 40, cost: 30, stock: 5, expiry: DateTime(2026, 12, 7)))!;
    pos.saveProduct(Product(name: 'حليب', price: 25, stock: 5, expiry: DateTime(2026, 12, 1)));
    pos.saveProduct(Product(name: 'عسل', price: 900, stock: 5, expiry: DateTime(2027, 6, 1)));
    expect(pos.expiring(7).map((x) => x.name), ['حليب', 'ياغورت']);
    expect(pos.expiring(7).first.daysLeft(now), -4);
    expect(pos.restock(p, 10, cost: 30, price: 40, expiry: DateTime(2027, 1, 1)).expiry, DateTime(2026, 12, 7));
    final empty = pos.saveProduct(pos.byId(p.id)!.copyWith(stock: 0))!;
    expect(pos.restock(empty, 10, cost: 30, price: 40, expiry: DateTime(2027, 1, 1)).expiry, DateTime(2027, 1, 1));
    pos.setExpiry(pos.byId(p.id)!, null);
    expect(pos.byId(p.id)!.expiry, isNull);
    expect(expiryReceipt(pos.shop, pos.expiring(7), now).text, contains('منتهية'));
  });

  test('orders are numbered from 1 each day and keep their type', () {
    pos.add(CartLine.of(named('Café'), 1));
    pos.setType('take');
    pos.pay();
    expect((pos.paid!.orderNo, pos.paid!.orderType), (1, 'take'));
    expect(pos.bill.type, 'here');
    pos.add(CartLine.of(named('Jus'), 1));
    pos.pay();
    expect(pos.paid!.orderNo, 2);
    now = DateTime(2026, 12, 6, 9);
    pos.add(CartLine.of(named('Jus'), 1));
    pos.pay();
    expect(pos.paid!.orderNo, 1);
  });

  test('the kitchen ticket lists options and notes without prices', () {
    final b = named('Burger classique');
    final line = CartLine(productId: b.id, name: b.name, price: 500, qty: 2, options: 'جبن · بطاطا')..note = 'بدون بصل';
    pos.add(line);
    pos.pay();
    final text = kitchenTicket(pos.paid!, pos.db.saleLines(pos.paid!.id)).text;
    expect(text, allOf(contains('#1'), contains('جبن · بطاطا'), contains('بدون بصل')));
    expect(text, isNot(contains('دج')));
  });

  test('delivery may carry a fee: the usual one, changed, or none', () {
    pos.add(CartLine.of(named('Café'), 1));
    pos.setType('delivery');
    expect(pos.deliveryFee, 0, reason: 'no usual fee set');
    pos.setDeliveryFee(150);
    pos.add(CartLine.of(named('Jus'), 1));
    expect(pos.cart.last.isDelivery, isTrue, reason: 'the fee stays last');
    expect(pos.total, 80 + 150 + 150);
    pos.setType('take');
    expect(pos.total, 80 + 150);

    pos.set('deliveryFee', 200);
    pos.setType('delivery');
    expect(pos.deliveryFee, 200);
    pos.pay();
    final lines = pos.db.saleLines(pos.paid!.id);
    expect(lines.where((l) => l.isDelivery).single.total, 200);
    expect(kitchenTicket(pos.paid!, lines).text, isNot(contains('× توصيل')));
    expect(pos.receiptFor(pos.paid!, lines).text, contains('توصيل'));
  });

  test('a dine-in order keeps its table; tickets print it', () {
    pos.add(CartLine.of(named('Café'), 1));
    pos.setTable('7');
    pos.pay();
    expect(pos.paid!.table, '7');
    expect(pos.bill.table, '', reason: 'the next order starts without a table');
    final lines = pos.db.saleLines(pos.paid!.id);
    expect(pos.receiptFor(pos.paid!, lines).text, contains('طاولة 7'));
    pos.undoPay();
    expect(pos.bill.table, '7');
  });

  test('delivery customers are remembered by phone', () {
    pos.add(CartLine.of(named('Jus'), 1));
    pos.setType('delivery');
    pos.setDeliveryInfo(phone: '0550 11 22 33', client: 'Karim', address: 'Cité 200 logements, bloc B');
    pos.pay();
    expect((pos.paid!.phone, pos.paid!.client), ('0550 11 22 33', 'Karim'));
    final text = pos.receiptFor(pos.paid!, pos.db.saleLines(pos.paid!.id)).text;
    expect(text, allOf(contains('0550 11 22 33'), contains('bloc B')));
    final known = pos.clientByPhone('0550 11 22 33')!;
    expect((known.name, known.address, known.orders), ('Karim', 'Cité 200 logements, bloc B', 1));
    expect(pos.bill.phone, '');
  });

  test('the kitchen screen: orders being made, then ready', () {
    pos.add(CartLine.of(named('Café'), 1));
    pos.pay();
    pos.add(CartLine.of(named('Jus'), 1));
    pos.pay();
    expect(pos.cooking.map((s) => s.orderNo), [1, 2]);
    pos.setReady(pos.cooking.first, true);
    expect(pos.cooking.map((s) => s.orderNo), [2]);
    expect(pos.ready.single.orderNo, 1);
    pos.setReady(pos.ready.single, false);
    expect(pos.cooking, hasLength(2));
  });

  test('an item sold out today comes back tomorrow', () {
    final burger = named('Cheeseburger');
    pos.toggleOutToday(burger);
    expect(pos.isOutToday(burger), isTrue);
    now = DateTime(2026, 12, 6, 9);
    expect(pos.isOutToday(burger), isFalse);
  });

  test('each section sends its items to its own ticket', () async {
    final printer = FakePrinter();
    final shop = Pos(Db.memory(), printer: printer, clock: () => now)
      ..set('printer', 'XP-80')
      ..set('autoPrint', false);
    Product item(String n) => shop.products.firstWhere((p) => p.name == n);
    shop.add(CartLine.of(item('Café'), 1));
    shop.add(CartLine.of(item('Frites'), 1));
    expect(shop.placeOf(shop.cart.first), 'counter', reason: 'drinks are made at the counter');
    shop.pay();
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(printer.jobs, hasLength(2), reason: 'one ticket for the kitchen, one for the counter');

    final drinks = shop.categories.firstWhere((c) => c.name == 'Boissons');
    shop.saveCategory(drinks.copyWith(printer: 'none'));
    shop.add(CartLine.of(item('Café'), 1));
    shop.pay();
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(printer.jobs, hasLength(2), reason: 'no ticket for drinks any more');
    shop.db.close();
  });

  test('a day by order type and by hour', () {
    pos.add(CartLine.of(named('Café'), 2));
    pos.pay();
    now = DateTime(2026, 12, 5, 13, 5);
    pos.add(CartLine.of(named('Jus'), 1));
    pos.setType('take');
    pos.pay();
    expect(pos.db.byType(now), {'here': (1, 160), 'take': (1, 150)});
    final hours = pos.db.byHour(now);
    expect(hours.map((h) => (h.hour, h.orders, h.top)), [(10, 1, 'Café'), (13, 1, 'Jus')]);
  });
}
