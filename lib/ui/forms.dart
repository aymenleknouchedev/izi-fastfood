import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../data/models.dart';
import '../state/pos.dart';
import 'dates.dart';
import 'dialogs.dart';
import 'gallery.dart';
import 'options.dart';
import 'pin.dart';
import 'sections.dart';
import 'widgets.dart';
import '../core/i18n.dart';

/// The product window, for a new product or an existing one.
/// Returns the saved product, or null when nothing was saved.
Future<Product?> editProduct(BuildContext context, Pos pos, {Product? product, String? barcode, int? section}) =>
    showModal<Product>(context, width: 1240, height: 744, child: _Editor(pos, product, barcode, section));

/// New goods of a known product, typically when its quantity reached zero.
Future<Product?> restockProduct(BuildContext context, Pos pos, Product product) =>
    showModal<Product>(context, width: 940, height: 720, child: _Restock(pos, product));

enum _Field { name, price, cost, stock, barcode }

String _quantity(double? v) => v == null ? '' : (v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(3));

class _Editor extends StatefulWidget {
  const _Editor(this.pos, this.product, this.barcode, this.section);
  final Pos pos;
  final Product? product;
  final String? barcode;
  final int? section;

  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late final p = widget.product;
  late final name = TextEditingController(text: p?.name ?? '');
  late String price = p == null ? '' : '${p!.price}';
  late String cost = p?.cost == null ? '' : '${p!.cost}';
  late String stock = _quantity(p?.stock);
  late String barcode = p?.barcode ?? widget.barcode ?? '';
  late String art = p?.art ?? 'box';
  late bool byWeight = p?.byWeight ?? false;
  late int? supplierId = p?.supplierId;
  late bool pinned = p?.pinned ?? widget.barcode == null;
  late DateTime? expiry = p?.expiry;
  late int? categoryId = p == null ? widget.section : p!.categoryId;
  late List<OptionGroup> options = p?.options ?? const [];
  _Field field = _Field.name;

  /// A number box is replaced by the first key after it is selected.
  bool fresh = true;
  String? error;

  /// A product first met at the scanner needs its quantity and both prices.
  bool get scannedNew => p == null && widget.barcode != null;

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  /// The number boxes as they were before the latest burst of typing.
  late (String, String, String, String) _before = (price, cost, stock, barcode);
  DateTime _typed = DateTime(0);

  void _scanned(String code) {
    price = _before.$1;
    cost = _before.$2;
    stock = _before.$3;
    barcode = _before.$4;
    // The scanner also types into a focused name box; take those characters back.
    final typed = name.text;
    if (typed.toUpperCase().endsWith(code)) name.text = typed.substring(0, typed.length - code.length);
    setState(() {
      barcode = code;
      error = null;
    });
  }

  void _select(_Field f) {
    if (f != _Field.name) FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      field = f;
      fresh = true;
    });
  }

  void _key(String k) {
    final now = DateTime.now();
    if (now.difference(_typed) > const Duration(milliseconds: 80)) _before = (price, cost, stock, barcode);
    _typed = now;
    String edit(String v, {int max = 7, bool decimals = false}) {
      if (k == 'C') return '';
      if (k == '⌫') return v.isEmpty ? '' : v.substring(0, v.length - 1);
      final base = fresh ? '' : v;
      if (k == '.') return !decimals || base.contains('.') ? v : '${base.isEmpty ? '0' : base}.';
      return (base + k).length > max ? v : base + k;
    }

    setState(() {
      error = null;
      switch (field) {
        case _Field.price:
          price = edit(price);
        case _Field.cost:
          cost = edit(cost);
        case _Field.stock:
          stock = edit(stock, decimals: byWeight);
        case _Field.barcode:
          // Typed barcodes may start with zero, so they are never replaced.
          fresh = false;
          barcode = edit(barcode, max: 20);
        case _Field.name:
          break;
      }
      fresh = false;
    });
  }

  void _togglePinned() => setState(() => pinned = !pinned);

  Future<void> _save() async {
    final sell = int.tryParse(price) ?? 0;
    final buy = int.tryParse(cost);
    final quantity = double.tryParse(stock);
    if (name.text.trim().isEmpty || sell <= 0) {
      return setState(() => error = tr('اكتب اسم المنتج وسعره', 'Écrivez le nom et le prix du produit'));
    }
    if (scannedNew && (quantity == null || buy == null)) {
      return setState(() => error = tr('اكتب الكمية وسعر الشراء', 'Écrivez la quantité et le prix d’achat'));
    }
    final wasPinned = p?.pinned ?? false;
    final next = Product(
      id: p?.id,
      name: name.text.trim(),
      barcode: barcode.isEmpty ? null : barcode,
      price: sell,
      cost: buy,
      stock: quantity,
      art: art,
      byWeight: byWeight,
      pinned: pinned,
      pinOrder: !pinned ? 0 : (wasPinned ? p!.pinOrder : widget.pos.nextPinOrder),
      demo: p?.demo ?? false,
      supplierId: supplierId,
      expiry: expiry,
      categoryId: categoryId,
      options: options,
    );
    if (p != null && needsOwner(p!, next)) {
      if (!await requireOwner(
        context,
        widget.pos,
        tr('تغيير السعر أو الخيارات للمالك فقط', 'Changer le prix ou les options : propriétaire seulement'),
      )) {
        return;
      }
      if (!mounted) return;
    }
    final saved = widget.pos.saveProduct(next);
    if (saved == null) {
      return setState(() => error = tr('هذا الباركود مسجّل لمنتج آخر', 'Ce code-barres appartient à un autre produit'));
    }
    Navigator.pop(context, saved);
  }

  Future<void> _delete() async {
    if (!await requireOwner(
          context,
          widget.pos,
          tr('حذف المنتج للمالك فقط', 'Supprimer un produit : propriétaire seulement'),
        ) ||
        !mounted) {
      return;
    }
    if (!await confirm(
      context,
      tr('حذف المنتج؟', 'Supprimer le produit ?'),
      tr('المبيعات السابقة تبقى محفوظة.', 'Les ventes passées restent enregistrées.'),
      tr('حذف', 'Supprimer'),
    )) {
      return;
    }
    widget.pos.deleteProduct(p!.id!);
    if (mounted) Navigator.pop(context);
  }

  Widget _box(_Field f, String label, String value) => ValueBox(label, value, on: field == f, onTap: () => _select(f));

  @override
  Widget build(BuildContext context) => BarcodeListener(
    onCode: _scanned,
    onEnter: _save,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              p == null
                  ? (scannedNew
                        ? tr('منتج غير مسجّل، أضفه', 'Produit inconnu, ajoutez-le')
                        : tr('منتج جديد', 'Nouveau produit'))
                  : tr('تعديل المنتج', 'Modifier le produit'),
              style: ts(24, w: FontWeight.w800),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(error ?? '', maxLines: 1, style: ts(16, color: C.red)),
            ),
            if (p != null) ...[
              Btn(
                label: tr('حذف', 'Supprimer'),
                icon: Icons.delete_outline,
                fg: C.red,
                width: 120,
                height: 60,
                onTap: _delete,
              ),
              const SizedBox(width: 10),
            ],
            Btn(
              label: tr('حفظ', 'Enregistrer'),
              icon: Icons.check,
              width: 180,
              height: 60,
              color: C.brand,
              border: C.brand,
              fg: Colors.white,
              onTap: _save,
            ),
            const SizedBox(width: 10),
            Btn(icon: Icons.close, width: 64, height: 60, onTap: () => Navigator.pop(context)),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              flex: 3,
              child: TextBox(
                controller: name,
                hint: tr('اسم المنتج (مثلاً: Pizza thon)', 'Nom du produit (ex. : Pizza thon)'),
                onTap: () => _select(_Field.name),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: ValueBox(
                tr('القسم', 'Catégorie'),
                widget.pos.category(categoryId)?.name ?? tr('بلا قسم', 'Sans catégorie'),
                onTap: () async {
                  final id = await pickSection(context, widget.pos, categoryId);
                  if (id != null && mounted) setState(() => categoryId = id == 0 ? null : id);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(flex: 2, child: _box(_Field.price, tr('السعر (دج)', 'Prix (DA)'), price)),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: _box(_Field.cost, tr('التكلفة (اختياري، للربح)', 'Coût (facultatif, pour le bénéfice)'), cost),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: CheckRow(tr('ظاهر في القائمة', 'Visible dans le menu'), pinned, onTap: _togglePinned),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Btn(
          key: const ValueKey('options'),
          label: options.isEmpty
              ? tr(
                  'الخيارات والإضافات: لا شيء (الحجم، الصلصة، الإضافات…)',
                  'Options et suppléments : aucun (taille, sauce, suppléments…)',
                )
              : tr(
                  'الخيارات والإضافات: ${options.map((g) => g.name).join('، ')}',
                  'Options et suppléments : ${options.map((g) => g.name).join(', ')}',
                ),
          icon: Icons.tune,
          height: 60,
          size: 17,
          color: options.isEmpty ? C.card : C.selected,
          onTap: () async {
            final next = await editOptions(context, widget.pos, name.text.trim(), options);
            if (next != null && mounted) setState(() => options = next);
          },
        ),
        const SizedBox(height: 10),
        Expanded(
          child: field == _Field.name
              ? ArabicKeyboard(controller: name)
              : Center(
                  child: SizedBox(
                    width: 520,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: NumPad(doubleZero: field != _Field.barcode && !byWeight, decimal: true, onKey: _key),
                        ),
                        if (field == _Field.stock && byWeight) ...[
                          const SizedBox(width: 10),
                          Btn(label: '.', width: 80, height: double.infinity, size: 34, onTap: () => _key('.')),
                        ],
                      ],
                    ),
                  ),
                ),
        ),
      ],
    ),
  );
}

class _Restock extends StatefulWidget {
  const _Restock(this.pos, this.product);
  final Pos pos;
  final Product product;

  @override
  State<_Restock> createState() => _RestockState();
}

class _RestockState extends State<_Restock> {
  late final p = widget.product;
  late final values = <_Field, String>{
    _Field.stock: '',
    _Field.cost: p.cost == null ? '' : '${p.cost}',
    _Field.price: '${p.price}',
  };
  late bool pinned = p.pinned;
  late String art = p.art;
  late int? supplierId = p.supplierId;
  DateTime? expiry;
  _Field field = _Field.stock;
  bool fresh = true;
  String? error;

  void _key(String k) => setState(() {
    error = null;
    var v = values[field]!;
    if (k == 'C') {
      v = '';
    } else if (k == '⌫') {
      if (v.isNotEmpty) v = v.substring(0, v.length - 1);
    } else {
      final base = fresh ? '' : v;
      if (k == '.') {
        if (!base.contains('.')) v = '${base.isEmpty ? '0' : base}.';
      } else if ((base + k).length <= 7) {
        v = base + k;
      }
    }
    values[field] = v;
    fresh = false;
  });

  void _save() {
    final quantity = double.tryParse(values[_Field.stock]!) ?? 0;
    final cost = int.tryParse(values[_Field.cost]!);
    final price = int.tryParse(values[_Field.price]!) ?? 0;
    if (quantity <= 0 || cost == null || price <= 0) {
      return setState(
        () => error = tr(
          'اكتب الكمية وسعر الشراء وسعر البيع',
          'Écrivez la quantité, le prix d’achat et le prix de vente',
        ),
      );
    }
    Navigator.pop(
      context,
      widget.pos.restock(
        p,
        quantity,
        cost: cost,
        price: price,
        pinned: pinned,
        art: art,
        supplierId: supplierId,
        expiry: expiry,
      ),
    );
  }

  Future<void> _chooseIcon() async {
    final chosen = await pickIcon(context, art);
    if (chosen != null && mounted) setState(() => art = chosen);
  }

  Widget _box(_Field f, String label) => ValueBox(
    label,
    values[f]!,
    on: field == f,
    onTap: () => setState(() {
      field = f;
      fresh = true;
    }),
  );

  @override
  Widget build(BuildContext context) => BarcodeListener(onEnter: _save, child: _view(context));

  Widget _view(BuildContext context) {
    final left = p.stock == null || p.stock! < 0 ? 0.0 : p.stock!;
    return Column(
      children: [
        ModalHeader(
          tr('كمية جديدة: ${p.name}', 'Nouvelle quantité : ${p.name}'),
          subtitle: tr(
            'الباقي الآن: ${_quantity(left)} · السعر الحالي: ${money(p.price)} دج',
            'Reste : ${_quantity(left)} · Prix actuel : ${money(p.price)} DA',
          ),
          leading: ArtBox(p.icon),
        ),
        const SizedBox(height: 14),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _box(
                      _Field.stock,
                      p.byWeight
                          ? tr('الكمية الجديدة (كغ)', 'Nouvelle quantité (kg)')
                          : tr('الكمية الجديدة', 'Nouvelle quantité'),
                    ),
                    const SizedBox(height: 10),
                    _box(_Field.cost, tr('سعر الشراء', 'Prix d’achat')),
                    const SizedBox(height: 10),
                    _box(_Field.price, tr('سعر البيع', 'Prix de vente')),
                    const SizedBox(height: 10),
                    ValueBox(
                      tr('صلاحية السلعة الجديدة (اختياري)', 'Péremption du nouvel arrivage (facultatif)'),
                      expiry == null ? '' : dateLabel(expiry!),
                      onTap: () async {
                        final d = await askDate(
                          context,
                          tr('صلاحية السلعة الجديدة', 'Péremption du nouvel arrivage'),
                          widget.pos.now(),
                        );
                        if (d != null && mounted) setState(() => expiry = d == noDate ? null : d);
                      },
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: CheckRow(
                            tr('عرض في الشاشة الرئيسية', 'Afficher sur l’écran principal'),
                            pinned,
                            onTap: () {
                              setState(() => pinned = !pinned);
                              if (pinned) _chooseIcon();
                            },
                          ),
                        ),
                        if (pinned) ...[
                          const SizedBox(width: 10),
                          SizedBox(width: 150, child: IconChoice(art, onTap: _chooseIcon)),
                        ],
                      ],
                    ),
                    const SizedBox(height: 10),
                    Btn(
                      label: widget.pos.supplier(supplierId)?.name ?? tr('اختر المورّد', 'Choisir le fournisseur'),
                      icon: Icons.local_shipping_outlined,
                      height: 60,
                      onTap: () async {
                        final choice = await pickSupplier(context, widget.pos, supplierId);
                        if (choice != null && mounted) setState(() => supplierId = choice == 0 ? null : choice);
                      },
                    ),
                    const Spacer(),
                    Text(
                      error ?? '',
                      textAlign: TextAlign.center,
                      style: ts(15, color: C.red),
                    ),
                    const SizedBox(height: 6),
                    Btn(
                      label: tr('أضف الكمية', 'Ajouter la quantité'),
                      icon: Icons.add,
                      height: 82,
                      size: 24,
                      color: C.brand,
                      border: C.brand,
                      fg: Colors.white,
                      onTap: _save,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              SizedBox(
                width: 380,
                child: Column(
                  children: [
                    Expanded(
                      child: NumPad(
                        doubleZero: !(p.byWeight && field == _Field.stock),
                        decimal: p.byWeight && field == _Field.stock,
                        onKey: _key,
                      ),
                    ),
                    if (p.byWeight && field == _Field.stock) ...[
                      const SizedBox(height: 10),
                      Btn(
                        label: tr('فاصلة عشرية  .', 'Virgule décimale  .'),
                        width: double.infinity,
                        height: 60,
                        onTap: () => _key('.'),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Returns a supplier id, 0 for "none", or null when closed.
Future<int?> pickSupplier(BuildContext context, Pos pos, int? current) => showModal<int>(
  context,
  width: 640,
  height: 640,
  child: ListenableBuilder(
    listenable: pos,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ModalHeader(tr('المورّد', 'Fournisseur')),
        const SizedBox(height: 12),
        Expanded(
          child: pos.suppliers.isEmpty
              ? Center(
                  child: Text(
                    tr('لا يوجد موردون بعد', 'Aucun fournisseur pour le moment'),
                    style: ts(19, color: C.muted),
                  ),
                )
              : ListView(
                  children: [
                    for (final s in pos.suppliers)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Btn(
                          label: '${s.name}   ${s.phone}',
                          height: 68,
                          color: s.id == current ? C.tag : C.card,
                          onTap: () => Navigator.pop(context, s.id),
                        ),
                      ),
                  ],
                ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Btn(
                label: tr('بدون مورّد', 'Sans fournisseur'),
                height: 70,
                onTap: () => Navigator.pop(context, 0),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Btn(
                label: tr('مورّد جديد', 'Nouveau fournisseur'),
                icon: Icons.add,
                height: 70,
                color: C.brand,
                border: C.brand,
                fg: Colors.white,
                onTap: () async {
                  final id = await editSupplier(context, pos);
                  if (id != null && context.mounted) Navigator.pop(context, id);
                },
              ),
            ),
          ],
        ),
      ],
    ),
  ),
);

Future<int?> editSupplier(BuildContext context, Pos pos, [Supplier? supplier]) =>
    showModal<int>(context, width: 1100, height: 700, child: _SupplierForm(pos, supplier));

class _SupplierForm extends StatefulWidget {
  const _SupplierForm(this.pos, this.supplier);
  final Pos pos;
  final Supplier? supplier;

  @override
  State<_SupplierForm> createState() => _SupplierFormState();
}

class _SupplierFormState extends State<_SupplierForm> {
  late final name = TextEditingController(text: widget.supplier?.name ?? '');
  late String phone = widget.supplier?.phone ?? '';
  bool onPhone = false;
  String? error;

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  void _save() {
    if (name.text.trim().isEmpty || phone.isEmpty) {
      return setState(() => error = tr('اكتب اسم المورّد ورقمه', 'Écrivez le nom et le numéro du fournisseur'));
    }
    Navigator.pop(
      context,
      widget.pos.saveSupplier(Supplier(id: widget.supplier?.id, name: name.text.trim(), phone: phone)),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ModalHeader(
        widget.supplier == null
            ? tr('مورّد جديد', 'Nouveau fournisseur')
            : tr('تعديل المورّد', 'Modifier le fournisseur'),
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: TextBox(
              controller: name,
              hint: tr('اسم المورّد', 'Nom du fournisseur'),
              onTap: () => setState(() => onPhone = false),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: ValueBox(
              tr('رقم الهاتف', 'Numéro de téléphone'),
              phone,
              on: onPhone,
              onTap: () {
                FocusManager.instance.primaryFocus?.unfocus();
                setState(() => onPhone = true);
              },
            ),
          ),
          const SizedBox(width: 10),
          Btn(
            label: tr('حفظ', 'Enregistrer'),
            width: 150,
            height: 64,
            color: C.brand,
            border: C.brand,
            fg: Colors.white,
            onTap: _save,
          ),
        ],
      ),
      SizedBox(
        height: 30,
        child: Center(
          child: Text(error ?? '', style: ts(15, color: C.red)),
        ),
      ),
      Expanded(
        child: onPhone
            ? Center(
                child: SizedBox(
                  width: 460,
                  child: NumPad(
                    doubleZero: false,
                    onKey: (k) => setState(() {
                      if (k == 'C') {
                        phone = '';
                      } else if (k == '⌫') {
                        if (phone.isNotEmpty) phone = phone.substring(0, phone.length - 1);
                      } else if (phone.length < 15) {
                        phone += k;
                      }
                    }),
                  ),
                ),
              )
            : ArabicKeyboard(controller: name),
      ),
    ],
  );
}
