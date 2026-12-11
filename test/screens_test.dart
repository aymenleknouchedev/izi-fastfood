import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:izi_food/app.dart';
import 'package:izi_food/core/i18n.dart';
import 'package:izi_food/data/db.dart';
import 'package:izi_food/data/models.dart';
import 'package:izi_food/state/pos.dart';

Future<void> loadFonts() async {
  final cairo = FontLoader('Cairo');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    cairo.addFont(rootBundle.load('assets/fonts/Cairo-$w.ttf'));
  }
  await cairo.load();
}

const _digitKeys = [
  LogicalKeyboardKey.digit0, LogicalKeyboardKey.digit1, LogicalKeyboardKey.digit2, LogicalKeyboardKey.digit3, //
  LogicalKeyboardKey.digit4, LogicalKeyboardKey.digit5, LogicalKeyboardKey.digit6, LogicalKeyboardKey.digit7,
  LogicalKeyboardKey.digit8, LogicalKeyboardKey.digit9,
];

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await loadFonts();
  });
  late Pos pos;
  setUp(() => pos = Pos(Db.memory()));
  tearDown(() => pos.db.close());

  Product named(String n) => pos.products.firstWhere((p) => p.name == n);

  Future<void> start(WidgetTester tester, [Size size = const Size(1366, 768)]) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(PosApp(pos));
    await tester.pumpAndSettle();
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String digits) async {
    for (final ch in digits.split('')) {
      await tester.sendKeyEvent(_digitKeys[int.parse(ch)]);
    }
    await tester.pumpAndSettle();
  }

  /// A scanner is a keyboard that types very fast and ends with Enter.
  Future<void> scan(WidgetTester tester, String code) async {
    await type(tester, code);
    await press(tester, LogicalKeyboardKey.enter);
  }

  Future<void> touch(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> section(WidgetTester tester, String name) async {
    final key = find.byKey(ValueKey('section ${pos.categories.firstWhere((c) => c.name == name).id}'));
    await tester.ensureVisible(key);
    await tester.pumpAndSettle();
    await touch(tester, key);
  }

  testWidgets('a scan never pays; Enter pressed by the cashier does', (tester) async {
    pos.saveProduct(const Product(name: 'Jus', price: 90, barcode: '6130001'));
    await start(tester);
    await scan(tester, '6130001');
    await scan(tester, '6130001');
    expect(pos.total, 180);
    expect(pos.paid, isNull);
    await press(tester, LogicalKeyboardKey.enter);
    expect(pos.paid!.total, 180);
    expect(find.text('تراجع'), findsOneWidget);
  });

  testWidgets('a worker records an expense', (tester) async {
    await start(tester);
    await touch(tester, find.text('الصندوق'));
    await touch(tester, find.byKey(const ValueKey('move expense')));
    await type(tester, '500');
    await touch(tester, find.text('التالي'));
    await tester.enterText(find.byType(TextField), 'نقل');
    await touch(tester, find.text('حفظ'));
    final m = pos.db.moves(pos.now()).single;
    expect((m.kind, m.amount), ('expense', 500));
  });

  testWidgets('the owner adds a menu item with a price, a section and extras', (tester) async {
    await start(tester);
    await touch(tester, find.text('القائمة'));
    await touch(tester, find.text('Burgers'));
    await touch(tester, find.text('منتج جديد').last);
    await tester.enterText(find.byType(TextField), 'Burger maison');
    await touch(tester, find.text('السعر (دج)'));
    await type(tester, '550');
    await touch(tester, find.byKey(const ValueKey('options')));
    await touch(tester, find.text('نسخ من منتج آخر'));
    await touch(tester, find.text('Sandwich poulet').last);
    await touch(tester, find.text('حفظ').last);
    await touch(tester, find.text('حفظ'));
    final p = named('Burger maison');
    expect((p.price, p.pinned, p.barcode, p.stock), (550, true, null, null));
    expect(pos.category(p.categoryId)!.name, 'Burgers');
    expect(p.options.map((g) => g.name), containsAll(['Sauces', 'Suppléments']));
    await touch(tester, find.byKey(ValueKey('visible ${p.id}')));
    expect(named('Burger maison').pinned, isFalse);
  });

  testWidgets('an item with options asks for the size and extras', (tester) async {
    await start(tester);
    await section(tester, 'Pizzas');
    await touch(tester, find.text('Pizza margherita'));
    expect(find.text('أضف إلى الطلب'), findsOneWidget);
    await touch(tester, find.text('Grande'));
    await touch(tester, find.byKey(const ValueKey('add options')));
    expect(pos.total, 900);
    expect(pos.current!.options, contains('Grande'));
    await touch(tester, find.text('ملاحظة'));
    await tester.enterText(find.byType(TextField), 'بدون زيتون');
    await touch(tester, find.text('حفظ'));
    expect(pos.current!.note, 'بدون زيتون');
    await touch(tester, find.byKey(const ValueKey('type take')));
    expect(pos.bill.type, 'take');
    await touch(tester, find.text('الدفع'));
    expect(find.byKey(const ValueKey('order number')), findsOneWidget);
    expect(pos.paid!.orderType, 'take');
    // No printer: the ticket and the kitchen's copy show on the screen until closed.
    expect(find.text('لا توجد طابعة'), findsOneWidget);
    expect(pos.onScreen, hasLength(2));
    await touch(tester, find.byKey(const ValueKey('close papers')));
    expect(find.text('لا توجد طابعة'), findsNothing);
    expect(pos.onScreen, isEmpty);
  });

  testWidgets('the kitchen marks an order ready', (tester) async {
    pos.add(CartLine.of(named('Café'), 1));
    pos.pay();
    pos.closeScreenPapers();
    await start(tester);
    await touch(tester, find.text('المطبخ'));
    expect(find.text('#1'), findsOneWidget);
    await touch(tester, find.byKey(ValueKey('done ${pos.paid!.id}')));
    expect(pos.ready.single.orderNo, 1);
    expect(find.byKey(ValueKey('ready ${pos.paid!.id}')), findsOneWidget);
  });

  testWidgets('a long press marks an item sold out for today', (tester) async {
    await start(tester);
    await tester.longPress(find.text('Chawarma'));
    await tester.pumpAndSettle();
    await touch(tester, find.text('نفد'));
    expect(pos.isOutToday(named('Chawarma')), isTrue);
    await touch(tester, find.text('Chawarma'));
    expect(pos.total, 0);
  });

  testWidgets('a delivery customer fills in from their phone', (tester) async {
    pos.add(CartLine.of(named('Jus'), 1));
    pos.setType('delivery');
    pos.setDeliveryInfo(phone: '0661', client: 'Samir', address: 'Rue 5');
    pos.pay();
    pos.closeScreenPapers();
    await start(tester);
    await section(tester, 'Boissons');
    await touch(tester, find.text('Jus'));
    await touch(tester, find.byKey(const ValueKey('type delivery')));
    await touch(tester, find.byKey(const ValueKey('delivery client')));
    await type(tester, '0661');
    expect(find.text('Samir'), findsOneWidget);
    await touch(tester, find.byKey(const ValueKey('save delivery')));
    expect((pos.bill.phone, pos.bill.client, pos.bill.address), ('0661', 'Samir', 'Rue 5'));
  });

  testWidgets('another customer from the screen', (tester) async {
    await start(tester);
    await section(tester, 'Boissons');
    await touch(tester, find.text('Café'));
    await touch(tester, find.text('طلب آخر'));
    await touch(tester, find.text('Jus'));
    expect(pos.total, 150);
    await touch(tester, find.byKey(const ValueKey('customer 1')));
    expect(pos.total, 80);
  });

  testWidgets('the owner pages ask for the PIN', (tester) async {
    pos.setPin('12345');
    await start(tester);
    await touch(tester, find.text('التحليلات'));
    await type(tester, '00000');
    expect(find.text('الرمز غير صحيح'), findsOneWidget);
    await type(tester, '12345');
    expect(find.text('طباعة الحصيلة'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.escape);
    expect(find.text('طباعة الحصيلة'), findsNothing);
  });

  testWidgets('the owner switches to French in the settings and back', (tester) async {
    pos.setPin('12345');
    await start(tester);
    await touch(tester, find.text('الإعدادات'));
    await type(tester, '12345');
    await touch(tester, find.text('Français'));
    // The settings stay open, now in French and read left to right.
    expect(find.text('Réglages'), findsOneWidget);
    expect(Directionality.of(tester.element(find.text('Réglages'))), TextDirection.ltr);
    expect(pos.text('lang'), 'fr');
    await press(tester, LogicalKeyboardKey.escape);
    expect(find.text('Payer'), findsOneWidget);
    expect(find.text('Statistiques'), findsOneWidget);

    await touch(tester, find.text('Réglages'));
    await type(tester, '12345');
    await touch(tester, find.text('العربية'));
    expect(find.text('الإعدادات'), findsWidgets);
    expect(Directionality.of(tester.element(find.text('الإعدادات').first)), TextDirection.rtl);
  });

  test('a French receipt reads left to right with French words', () async {
    pos.set('lang', 'fr');
    pos.add(CartLine.of(named('Café'), 2));
    pos.pay();
    final sale = pos.paid!;
    final doc = pos.receiptFor(sale, pos.db.saleLines(sale.id));
    expect(doc.text, contains('Merci de votre visite'));
    expect(doc.text, contains('DA'));
  });

  // Layout overflows fail the test, so just opening each screen checks it fits.
  for (final language in ['ar', 'fr']) {
    for (final size in const [Size(1024, 768), Size(1366, 768), Size(1920, 1080)]) {
      testWidgets('every screen fits $size in $language', (tester) async {
        pos.set('lang', language);
        pos.setPin('12345');
        final s = pos.saveSupplier(const Supplier(name: 'مؤسسة النور للمواد الغذائية', phone: '0550123456'));
        pos.saveProduct(
          Product(
            name: 'عصير برتقال طبيعي 1 لتر',
            price: 190,
            cost: 150,
            stock: 2,
            supplierId: s,
            expiry: pos.now().add(const Duration(days: 2)),
          ),
        );
        final ali = pos.customer(pos.saveCustomer(const Customer(name: 'علي', phone: '0661223344')))!;
        pos.addMove('expense', 300, 'كهرباء');
        for (final n in [
          'Sandwich viande hachée',
          'Café',
          'Tacos mixte',
          'Jus',
          'Pizza viande',
          'Double burger',
          'Thé',
        ]) {
          pos.add(CartLine.of(named(n), 3));
        }
        pos.pay(on: ali);
        for (var i = 0; i < Pos.maxBills; i++) {
          pos.add(CartLine.of(named('Café'), 12));
          pos.newCustomer();
        }
        final pizza = named('Pizza viande');
        pos.add(
          CartLine(
            productId: pizza.id,
            name: pizza.name,
            price: 1250,
            qty: 3,
            options: 'كبيرة · جبن · بطاطا · مايونيز · هريسة',
          )..note = 'بدون زيتون، مقطعة إلى ثمانية، مع صلصة إضافية',
        );
        pos.closeScreenPapers();
        await start(tester, size);

        Future<void> close() => touch(tester, find.byIcon(Icons.close).last);
        for (final label in [
          tr('بحث', 'Rechercher'),
          tr('سعر حر', 'Prix libre'),
          tr('المزيد', 'Plus'),
          tr('الكمية', 'Qté'),
          tr('ملاحظة', 'Note'),
          tr('الأقسام', 'Catégories'),
        ]) {
          await touch(tester, find.text(label));
          await close();
        }
        await section(tester, 'Pizzas');
        await touch(tester, find.text('Pizza viande').first);
        await close();
        await touch(tester, find.text(tr('القائمة', 'Menu')));
        await touch(tester, find.text(tr('منتج جديد', 'Nouveau produit')).last);
        await touch(tester, find.text(tr('السعر (دج)', 'Prix (DA)')));
        await touch(tester, find.byKey(const ValueKey('options')));
        await touch(tester, find.text(tr('مجموعة خيارات جديدة', 'Nouveau groupe')));
        await close();
        await close();
        await close();
        await touch(tester, find.text('Pizzas').last);
        await touch(tester, find.text('Pizza viande').last);
        await close();
        await press(tester, LogicalKeyboardKey.escape);

        await touch(tester, find.text(tr('الصندوق', 'Caisse')));
        await press(tester, LogicalKeyboardKey.escape);
        await touch(tester, find.text(tr('المطبخ', 'Cuisine')));
        await press(tester, LogicalKeyboardKey.escape);

        for (final label in [tr('التحليلات', 'Statistiques'), tr('الإعدادات', 'Réglages')]) {
          await touch(tester, find.text(label));
          await type(tester, '12345');
          if (label == tr('التحليلات', 'Statistiques')) {
            await touch(tester, find.byKey(const ValueKey('by hour')));
            await close();
            await touch(tester, find.text(tr('سجل المراقبة', 'Journal de contrôle')));
            await touch(tester, find.text(tr('كل شيء', 'Tout')));
            await press(tester, LogicalKeyboardKey.escape);
          }
          if (label == tr('الإعدادات', 'Réglages')) {
            await tester.ensureVisible(find.byKey(const ValueKey('default delivery fee')));
            await tester.pumpAndSettle();
            await touch(tester, find.byKey(const ValueKey('default delivery fee')));
            await close();
          }
          await press(tester, LogicalKeyboardKey.escape);
        }
      });
    }
  }
}
