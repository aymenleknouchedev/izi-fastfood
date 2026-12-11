import '../core/i18n.dart';

class Supplier {
  const Supplier({this.id, required this.name, this.phone = ''});
  final int? id;
  final String name;
  final String phone;
}

class Product {
  const Product({
    this.id,
    required this.name,
    this.barcode,
    required this.price,
    this.cost,
    this.stock,
    this.art = 'box',
    this.byWeight = false,
    this.pinned = false,
    this.pinOrder = 0,
    this.demo = false,
    this.supplierId,
    this.expiry,
    this.categoryId,
    this.options = const [],
  });

  final int? id;
  final String name;
  final String? barcode;

  /// The menu section it is shown in; null for none.
  final int? categoryId;

  /// Sizes, sauces and extras the cashier chooses when it is sold.
  final List<OptionGroup> options;

  /// Selling price in whole dinars, per piece or per kilogram when [byWeight].
  final int price;

  /// Purchase price, same unit. Null when unknown.
  final int? cost;

  /// Pieces or kilograms left. Null when this product's quantity is not tracked.
  final double? stock;
  final String art;
  final bool byWeight;

  /// Shown on the home screen.
  final bool pinned;
  final int pinOrder;

  /// One of the example products created on first run.
  final bool demo;
  final int? supplierId;

  /// Best-before date of the oldest goods on the shelf, when known.
  final DateTime? expiry;

  /// Whole days until [expiry]: 0 on the day itself, negative once past.
  int? daysLeft(DateTime now) {
    if (expiry == null) return null;
    final today = DateTime(now.year, now.month, now.day);
    final end = DateTime(expiry!.year, expiry!.month, expiry!.day);
    return (end.difference(today).inHours / 24).round();
  }

  Product withExpiry(DateTime? date) => Product(
    id: id,
    name: name,
    barcode: barcode,
    price: price,
    cost: cost,
    stock: stock,
    art: art,
    byWeight: byWeight,
    pinned: pinned,
    pinOrder: pinOrder,
    demo: demo,
    supplierId: supplierId,
    expiry: date,
    categoryId: categoryId,
    options: options,
  );

  /// Only products on the home screen have a drawing; empty otherwise.
  String get icon => pinned ? art : '';

  Product copyWith({
    int? price,
    int? cost,
    double? stock,
    String? art,
    bool? pinned,
    int? pinOrder,
    int? supplierId,
    DateTime? expiry,
    int? categoryId,
    List<OptionGroup>? options,
  }) => Product(
    id: id,
    name: name,
    barcode: barcode,
    price: price ?? this.price,
    cost: cost ?? this.cost,
    stock: stock ?? this.stock,
    art: art ?? this.art,
    byWeight: byWeight,
    pinned: pinned ?? this.pinned,
    pinOrder: pinOrder ?? this.pinOrder,
    demo: demo,
    supplierId: supplierId ?? this.supplierId,
    expiry: expiry ?? this.expiry,
    categoryId: categoryId ?? this.categoryId,
    options: options ?? this.options,
  );
}

/// One thing to pick in a group, with what it adds to the price.
class OptionChoice {
  const OptionChoice(this.name, [this.price = 0]);
  factory OptionChoice.fromJson(Map<String, dynamic> j) => OptionChoice(j['name'] as String, j['price'] as int? ?? 0);
  final String name;
  final int price;
  Map<String, dynamic> toJson() => {'name': name, 'price': price};

  /// "جبن +50", or the name alone when it is free.
  String get label => price == 0 ? name : '$name ${price > 0 ? '+' : ''}$price';
}

/// A size to choose (one of), or sauces and extras (several of).
class OptionGroup {
  const OptionGroup({required this.name, this.multi = false, this.required = false, this.choices = const []});

  factory OptionGroup.fromJson(Map<String, dynamic> j) => OptionGroup(
    name: j['name'] as String,
    multi: j['multi'] as bool? ?? false,
    required: j['required'] as bool? ?? false,
    choices: [for (final c in j['choices'] as List? ?? []) OptionChoice.fromJson(c as Map<String, dynamic>)],
  );

  final String name;

  /// Several choices may be taken; otherwise one at most.
  final bool multi;

  /// One choice must be taken (single groups only): the first is preselected.
  final bool required;
  final List<OptionChoice> choices;

  OptionGroup copyWith({String? name, bool? multi, bool? required, List<OptionChoice>? choices}) => OptionGroup(
    name: name ?? this.name,
    multi: multi ?? this.multi,
    required: required ?? this.required,
    choices: choices ?? this.choices,
  );

  Map<String, dynamic> toJson() => {
    'name': name,
    'multi': multi,
    'required': required,
    'choices': [for (final c in choices) c.toJson()],
  };
}

/// A section of the menu: sandwiches, pizzas, drinks...
class MenuSection {
  const MenuSection({this.id, required this.name, this.art = 'plate', this.order = 0, this.printer = 'kitchen'});
  final int? id;
  final String name;
  final String art;
  final int order;

  /// Where its items are printed for making: one of [ticketPlaces].
  final String printer;

  MenuSection copyWith({String? name, String? art, String? printer}) => MenuSection(
    id: id,
    name: name ?? this.name,
    art: art ?? this.art,
    order: order,
    printer: printer ?? this.printer,
  );
}

/// Where the items of a section are printed for making.
Map<String, String> get ticketPlaces => {
  'kitchen': tr('المطبخ', 'Cuisine'),
  'counter': tr('الكاونتر', 'Comptoir'),
  'none': tr('لا تذكرة', 'Pas de ticket'),
};

/// Who the delivery goes to; remembered by phone number.
class Client {
  const Client({required this.phone, this.name = '', this.address = '', this.orders = 0});
  final String phone;
  final String name;
  final String address;
  final int orders;
}

/// How the order leaves the counter.
Map<String, String> get orderTypes => {
  'here': tr('على الطاولة', 'Sur place'),
  'take': tr('سفري', 'À emporter'),
  'delivery': tr('توصيل', 'Livraison'),
};

/// True when saving [next] over [old] needs the owner: workers may add stock but
/// never lower it, and may not change what an existing product costs or sells for, extras included.
bool needsOwner(Product old, Product next) =>
    (old.stock != null && (next.stock == null || next.stock! < old.stock!)) ||
    next.price != old.price ||
    (old.cost != null && next.cost != old.cost) ||
    (old.barcode != null && next.barcode != old.barcode) ||
    next.byWeight != old.byWeight ||
    // Extras change what the customer pays, like the price itself.
    '${[for (final g in old.options) g.toJson()]}' != '${[for (final g in next.options) g.toJson()]}';

class CartLine {
  CartLine({
    this.productId,
    required this.name,
    required this.price,
    required this.qty,
    this.byWeight = false,
    this.art = 'box',
    this.options = '',
    this.note = '',
  });

  factory CartLine.of(Product p, double qty) =>
      CartLine(productId: p.id, name: p.name, price: p.price, qty: qty, byWeight: p.byWeight, art: p.icon);

  factory CartLine.fromJson(Map<String, dynamic> j) => CartLine(
    productId: j['productId'] as int?,
    name: j['name'] as String,
    price: j['price'] as int,
    qty: (j['qty'] as num).toDouble(),
    byWeight: j['byWeight'] as bool,
    art: j['art'] as String,
    options: j['options'] as String? ?? '',
    note: j['note'] as String? ?? '',
  );

  final int? productId;
  final String name;

  /// Price of one, with the options chosen.
  int price;
  double qty;
  final bool byWeight;
  final String art;

  /// The choices taken, as printed: "كبيرة · جبن · مايونيز".
  final String options;

  /// What the kitchen must know: "بدون بصل".
  String note;

  /// Same item made the same way: one more of it adds to the line.
  bool sameAs(CartLine o) =>
      productId != null && productId == o.productId && price == o.price && options == o.options && note == o.note;

  int get total => (price * qty).round();

  /// The delivery fee: paid with the order, never cooked.
  bool get isDelivery => art == deliveryArt;
  static const deliveryArt = 'delivery';

  Map<String, dynamic> toJson() => {
    'productId': productId,
    'name': name,
    'price': price,
    'qty': qty,
    'byWeight': byWeight,
    'art': art,
    'options': options,
    'note': note,
  };
}

int sumOf(Iterable<CartLine> lines) => lines.fold(0, (s, l) => s + l.total);

/// The bill of one customer. Several can be open at once.
class Bill {
  Bill(this.number, [List<CartLine>? lines, this.type = 'here']) : lines = lines ?? [] {
    selected = this.lines.length - 1;
  }

  factory Bill.fromJson(Map<String, dynamic> j) =>
      Bill(j['n'] as int, [
          for (final l in j['lines'] as List) CartLine.fromJson(l as Map<String, dynamic>),
        ], j['t'] as String? ?? 'here')
        ..table = j['table'] as String? ?? ''
        ..phone = j['phone'] as String? ?? ''
        ..client = j['client'] as String? ?? ''
        ..address = j['address'] as String? ?? '';

  final int number;
  List<CartLine> lines;
  late int selected;

  /// One of [orderTypes].
  String type;

  /// Dine-in: the table it goes to.
  String table = '';

  /// Delivery: who and where.
  String phone = '';
  String client = '';
  String address = '';

  /// Forgets the table and the delivery details, for the next order.
  void clearInfo() {
    table = '';
    phone = '';
    client = '';
    address = '';
  }

  int get total => sumOf(lines);

  Map<String, dynamic> toJson() => {
    'n': number,
    't': type,
    'table': table,
    'phone': phone,
    'client': client,
    'address': address,
    'lines': [for (final l in lines) l.toJson()],
  };
}

class Sale {
  const Sale({
    required this.id,
    required this.total,
    required this.at,
    this.voided = false,
    this.customerId,
    this.orderNo,
    this.orderType,
    this.table = '',
    this.phone = '',
    this.client = '',
    this.address = '',
    this.readyAt,
  });
  final int id;
  final String table;
  final String phone;
  final String client;
  final String address;

  /// When the kitchen said it was ready; null while it is being made.
  final DateTime? readyAt;
  final int total;
  final DateTime at;
  final bool voided;

  /// The number called out at the counter; starts again at 1 every day.
  final int? orderNo;

  /// One of [orderTypes].
  final String? orderType;

  /// Set when the sale was made on credit.
  final int? customerId;
  int get number => 1000 + id;
}

/// Money of one calendar day.
class DayTotals {
  DayTotals(this.day);
  final DateTime day;
  int count = 0;

  /// Everything sold, on credit or not.
  int sales = 0;

  /// The part of [sales] sold on credit: not in the drawer.
  int credit = 0;

  /// Old debts paid back this day.
  int debtPaid = 0;
  int profit = 0;

  /// Money from lines with no purchase price, which [profit] leaves out.
  int uncosted = 0;

  /// Cash put in the drawer in the morning.
  int morning = 0;

  /// Money taken out of the drawer, by reason.
  int expenses = 0;
  int suppliers = 0;
  int withdrawals = 0;

  /// Cash that came in: sales paid now and debts paid back.
  int get received => sales - credit + debtPaid;
  int get paidOut => expenses + suppliers + withdrawals;
  int get inDrawer => morning + received - paidOut;

  /// Profit once running costs (not supplier payments or withdrawals) are taken off.
  int get netProfit => profit - expenses;
}

/// Someone who buys on credit.
class Customer {
  const Customer({this.id, required this.name, this.phone = '', this.balance = 0});
  final int? id;
  final String name;
  final String phone;

  /// What they still owe.
  final int balance;
}

/// Money going in or out of the drawer outside of a sale.
class CashMove {
  const CashMove({
    this.id,
    required this.at,
    required this.kind,
    required this.amount,
    this.note = '',
    this.customerId,
  });
  final int? id;
  final DateTime at;

  /// One of [moveKinds].
  final String kind;
  final int amount;
  final String note;
  final int? customerId;

  bool get comesIn => kind == 'debt';
}

Map<String, String> get moveKinds => {
  'expense': tr('مصروف', 'Dépense'),
  'supplier': tr('دفع لمورّد', 'Paiement fournisseur'),
  'withdraw': tr('سحب من الصندوق', 'Retrait de caisse'),
  'debt': tr('تسديد دين', 'Paiement de dette'),
};

/// One line of the owner's log, to the second, to compare with the cameras.
class AuditEntry {
  const AuditEntry({required this.at, required this.kind, required this.text, this.amount});
  final DateTime at;

  /// One of [auditKinds].
  final String kind;
  final String text;
  final int? amount;
}

Map<String, String> get auditKinds => {
  'bill': tr('فاتورة مفتوحة', 'Ticket ouvert'),
  'sale': tr('بيع', 'Vente'),
  'cash': tr('الصندوق', 'Caisse'),
  'credit': tr('الدين', 'Crédit'),
  'stock': tr('القائمة', 'Menu'),
  'owner': tr('المالك', 'Propriétaire'),
  'app': tr('البرنامج', 'Programme'),
};

/// One product checked during a stock count.
class CountItem {
  const CountItem({
    required this.productId,
    required this.name,
    required this.expected,
    required this.actual,
    required this.price,
    this.cost,
    this.byWeight = false,
  });

  factory CountItem.fromJson(Map<String, dynamic> j) => CountItem(
    productId: j['id'] as int,
    name: j['name'] as String,
    expected: (j['expected'] as num?)?.toDouble(),
    actual: (j['actual'] as num).toDouble(),
    price: j['price'] as int,
    cost: j['cost'] as int?,
    byWeight: j['byWeight'] as bool,
  );

  final int productId;
  final String name;

  /// What the program said was there; null when the quantity was not tracked.
  final double? expected;
  final double actual;
  final int price;
  final int? cost;
  final bool byWeight;

  /// Negative when goods are missing.
  double get difference => expected == null ? 0 : actual - expected!;
  bool get missing => difference < -0.0005;
  bool get extra => difference > 0.0005;
  int get value => (difference * price).round();
  int get costValue => (difference * (cost ?? 0)).round();

  Map<String, dynamic> toJson() => {
    'id': productId,
    'name': name,
    'expected': expected,
    'actual': actual,
    'price': price,
    'cost': cost,
    'byWeight': byWeight,
  };
}

class StockCount {
  const StockCount(this.at, this.items);
  final DateTime at;
  final List<CountItem> items;

  List<CountItem> get missing => [
    for (final i in items)
      if (i.missing) i,
  ];
  List<CountItem> get extra => [
    for (final i in items)
      if (i.extra) i,
  ];

  /// Selling value of what is missing, as a positive number.
  int get lostValue => -missing.fold(0, (s, i) => s + i.value);
  int get lostCost => -missing.fold(0, (s, i) => s + i.costValue);
  int get extraValue => extra.fold(0, (s, i) => s + i.value);
}

String dateText(DateTime? d) => d == null ? '—' : '${d.day}/${d.month}/${d.year}';

String clockText(DateTime t, {bool seconds = false}) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(t.hour)}:${two(t.minute)}${seconds ? ':${two(t.second)}' : ''}';
}
