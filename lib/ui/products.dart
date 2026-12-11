import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../data/models.dart';
import '../state/pos.dart';
import 'dialogs.dart';
import 'forms.dart';
import 'sections.dart';
import 'widgets.dart';
import '../core/i18n.dart';

Future<void> openProducts(BuildContext context, Pos pos) =>
    Navigator.push<void>(context, MaterialPageRoute(builder: (_) => ProductsScreen(pos)));

/// A name search box opened over a list page.
Future<void> typeQuery(BuildContext context, TextEditingController query, VoidCallback changed) => showModal<void>(
  context,
  width: 1000,
  height: 520,
  child: Column(
    children: [
      Builder(
        builder: (context) => Row(
          children: [
            Expanded(
              child: TextBox(controller: query, hint: tr('اسم المنتج', 'Nom du produit'), onChanged: changed),
            ),
            const SizedBox(width: 12),
            Btn(
              label: tr('تم', 'OK'),
              width: 120,
              color: C.brand,
              border: C.brand,
              fg: Colors.white,
              onTap: () => Navigator.pop(context),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      Expanded(
        child: ArabicKeyboard(controller: query, onChanged: changed),
      ),
    ],
  ),
);

class Choice extends StatelessWidget {
  const Choice(this.label, this.on, this.onTap, {super.key, this.width = 170});
  final String label;
  final bool on;
  final VoidCallback onTap;
  final double width;

  @override
  Widget build(BuildContext context) => Btn(
    label: label,
    width: width,
    height: 58,
    size: 17,
    color: on ? C.brand : C.card,
    fg: on ? Colors.white : C.ink,
    onTap: onTap,
  );
}

class ProductsScreen extends StatefulWidget {
  const ProductsScreen(this.pos, {super.key});
  final Pos pos;

  @override
  State<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends State<ProductsScreen> {
  final query = TextEditingController();

  /// The section shown: -1 for all, 0 for the items in none.
  int section = -1;

  Pos get pos => widget.pos;

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  List<Product> get _shown {
    final q = query.text.trim();
    return [
      for (final p in pos.products)
        if (matchesQuery(p, q) &&
            (section == -1 || (section == 0 ? pos.category(p.categoryId) == null : p.categoryId == section)))
          p,
    ]..sort((a, b) {
      // Same order as on the till: by section, then as placed there.
      int at(Product p) => pos.categories.indexWhere((c) => c.id == p.categoryId);
      final s = at(a).compareTo(at(b));
      if (s != 0) return s;
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      return a.pinOrder.compareTo(b.pinOrder);
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: C.bg,
    body: ListenableBuilder(
      listenable: pos,
      builder: (context, _) {
        final q = query.text.trim();
        final list = _shown;
        return Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                tr('القائمة (${pos.products.length} منتج)', 'Menu (${pos.products.length} produits)'),
                actions: [
                  Btn(
                    label: q.isEmpty ? tr('بحث بالاسم', 'Rechercher par nom') : q,
                    icon: Icons.search,
                    width: 240,
                    onTap: () => typeQuery(context, query, () => setState(() {})),
                  ),
                  if (q.isNotEmpty) Btn(icon: Icons.close, width: 64, onTap: () => setState(query.clear)),
                  Btn(
                    label: tr('الأقسام', 'Catégories'),
                    icon: Icons.tune,
                    width: 170,
                    onTap: () => editSections(context, pos),
                  ),
                  Btn(
                    label: tr('منتج جديد', 'Nouveau produit'),
                    icon: Icons.add,
                    width: 190,
                    color: C.brand,
                    border: C.brand,
                    fg: Colors.white,
                    onTap: () => editProduct(context, pos, section: section > 0 ? section : null),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 58,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final (id, label) in [
                      (-1, tr('الكل', 'Tout')),
                      for (final c in pos.categories) (c.id!, c.name),
                      if (pos.products.any((p) => pos.category(p.categoryId) == null))
                        (0, tr('بلا قسم', 'Sans catégorie')),
                    ])
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 8),
                        child: Choice(label, section == id, () => setState(() => section = id), width: 150),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: list.isEmpty
                    ? Center(
                        child: Text(tr('لا توجد منتجات هنا', 'Aucun produit ici'), style: ts(20, color: C.muted)),
                      )
                    : ListView.builder(
                        itemExtent: 84,
                        itemCount: list.length,
                        itemBuilder: (context, i) => _row(list[i]),
                      ),
              ),
            ],
          ),
        );
      },
    ),
  );

  Widget _row(Product p) {
    final c = pos.category(p.categoryId);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Tap(
        onTap: () => editProduct(context, pos, product: p),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: cardBox(radius: 18, color: p.pinned ? C.card : C.bg),
          child: Row(
            children: [
              if (c != null) ArtBox(c.art, size: 58) else const SizedBox(width: 58),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      p.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ts(19, color: p.pinned ? C.ink : C.muted),
                    ),
                    Text(
                      [
                        c?.name ?? tr('بلا قسم', 'Sans catégorie'),
                        if (p.options.isNotEmpty) p.options.map((g) => g.name).join(tr('، ', ', ')),
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ts(13.5, w: FontWeight.w500, color: C.muted),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: 140,
                child: Text(tr('${money(p.price)} دج', '${money(p.price)} DA'), style: ts(21, w: FontWeight.w800)),
              ),
              if (p.pinned) ...[
                Btn(icon: Icons.arrow_upward, width: 60, height: 60, onTap: () => pos.movePin(p, -1)),
                const SizedBox(width: 6),
                Btn(icon: Icons.arrow_downward, width: 60, height: 60, onTap: () => pos.movePin(p, 1)),
                const SizedBox(width: 8),
              ],
              Btn(
                key: ValueKey('visible ${p.id}'),
                label: p.pinned ? tr('ظاهر', 'Visible') : tr('مخفي', 'Masqué'),
                icon: p.pinned ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                width: 140,
                height: 60,
                color: p.pinned ? C.selected : C.card,
                onTap: () => pos.saveProduct(p.copyWith(pinned: !p.pinned, pinOrder: p.pinned ? 0 : pos.nextPinOrder)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
