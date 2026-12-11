import 'package:flutter/material.dart';

import '../core/i18n.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../state/pos.dart';
import 'dialogs.dart';
import 'sections.dart';
import 'widgets.dart';

/// The cashier chooses size, sauces and extras of an item. Returns the line to add.
Future<CartLine?> pickOptions(BuildContext context, Product product) =>
    showModal<CartLine>(context, width: 1180, height: 760, child: _Pick(product));

class _Pick extends StatefulWidget {
  const _Pick(this.product);
  final Product product;

  @override
  State<_Pick> createState() => _PickState();
}

class _PickState extends State<_Pick> {
  Product get p => widget.product;
  late final picked = [
    for (final g in p.options) <int>{if (!g.multi && g.required && g.choices.isNotEmpty) 0},
  ];
  int qty = 1;

  int get price {
    var v = p.price;
    for (final (i, g) in p.options.indexed) {
      for (final c in picked[i]) {
        v += g.choices[c].price;
      }
    }
    return v;
  }

  void _tap(int g, int c) => setState(() {
    final group = p.options[g];
    final set = picked[g];
    if (group.multi) {
      set.contains(c) ? set.remove(c) : set.add(c);
    } else if (set.contains(c) && !group.required) {
      set.clear();
    } else {
      set
        ..clear()
        ..add(c);
    }
  });

  void _add() {
    final chosen = [
      for (final (i, g) in p.options.indexed)
        for (final c in (picked[i].toList()..sort())) g.choices[c].name,
    ];
    Navigator.pop(
      context,
      CartLine(
        productId: p.id,
        name: p.name,
        price: price,
        qty: qty.toDouble(),
        art: p.icon,
        options: chosen.join(' · '),
      ),
    );
  }

  Widget _choice(OptionGroup g, int gi, int ci) {
    final c = g.choices[ci];
    final on = picked[gi].contains(ci);
    return Tap(
      key: ValueKey('choice $gi $ci'),
      onTap: () => _tap(gi, ci),
      child: Container(
        width: 200,
        height: 76,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: on ? C.brand : C.card,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: on ? C.brand : C.line, width: 2),
          boxShadow: [BoxShadow(color: on ? C.brandShade : C.line, offset: const Offset(0, 3))],
        ),
        child: Row(
          children: [
            Icon(
              g.multi
                  ? (on ? Icons.check_box : Icons.check_box_outline_blank)
                  : (on ? Icons.radio_button_checked : Icons.radio_button_off),
              size: 26,
              color: on ? Colors.white : C.muted,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    c.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ts(18, color: on ? Colors.white : C.ink),
                  ),
                  if (c.price != 0)
                    Text(
                      tr('+${money(c.price)} دج', '+${money(c.price)} DA'),
                      style: ts(14, w: FontWeight.w600, color: on ? Colors.white70 : C.muted),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => BarcodeListener(
    onEnter: _add,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ModalHeader(
          p.name,
          subtitle: tr('السعر الأساسي ${money(p.price)} دج', 'Prix de base ${money(p.price)} DA'),
          leading: ArtBox(p.icon, size: 64),
        ),
        const SizedBox(height: 14),
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (gi, g) in p.options.indexed) ...[
                  Row(
                    children: [
                      Text(g.name, style: ts(20, w: FontWeight.w800)),
                      const SizedBox(width: 10),
                      Text(
                        g.multi
                            ? tr('اختر ما تشاء', 'Plusieurs choix')
                            : g.required
                            ? tr('اختر واحداً', 'Un choix obligatoire')
                            : tr('اختياري', 'Facultatif'),
                        style: ts(15, w: FontWeight.w600, color: C.muted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [for (var ci = 0; ci < g.choices.length; ci++) _choice(g, gi, ci)],
                  ),
                  const SizedBox(height: 18),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Btn(icon: Icons.remove, width: 84, height: 84, onTap: qty > 1 ? () => setState(() => qty--) : null),
            SizedBox(
              width: 90,
              child: Text(
                '$qty',
                textAlign: TextAlign.center,
                style: ts(40, w: FontWeight.w800),
              ),
            ),
            Btn(icon: Icons.add, width: 84, height: 84, onTap: () => setState(() => qty++)),
            const SizedBox(width: 16),
            Expanded(
              child: Tap(
                key: const ValueKey('add options'),
                onTap: _add,
                child: Container(
                  height: 84,
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  decoration: BoxDecoration(
                    color: C.accent,
                    borderRadius: BorderRadius.circular(22),
                    boxShadow: const [BoxShadow(color: C.accentShade, offset: Offset(0, 5))],
                  ),
                  child: Row(
                    children: [
                      Text(
                        tr('أضف إلى الطلب', 'Ajouter'),
                        style: ts(26, w: FontWeight.w800, color: C.accentInk),
                      ),
                      const Spacer(),
                      Text(
                        tr('${money(price * qty)} دج', '${money(price * qty)} DA'),
                        style: ts(34, w: FontWeight.w800, color: C.accentInk),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

/// The owner sets the groups of choices of one item. Returns them, or null when nothing changed.
Future<List<OptionGroup>?> editOptions(BuildContext context, Pos pos, String name, List<OptionGroup> groups) =>
    showModal<List<OptionGroup>>(context, width: 1240, height: 760, child: _Edit(pos, name, groups));

class _Edit extends StatefulWidget {
  const _Edit(this.pos, this.name, this.groups);
  final Pos pos;
  final String name;
  final List<OptionGroup> groups;

  @override
  State<_Edit> createState() => _EditState();
}

class _EditState extends State<_Edit> {
  late var groups = [...widget.groups];

  void _set(int i, OptionGroup g) => setState(() => groups[i] = g);

  Future<OptionChoice?> _askChoice([OptionChoice? old]) async {
    final name = await askText(
      context,
      tr('اسم الخيار (مثلاً: كبيرة، جبن)', 'Nom du choix (ex. : grande, fromage)'),
      old?.name ?? '',
    );
    if (name == null || name.isEmpty || !mounted) return null;
    final price = await askNumber(
      context,
      title: name,
      label: tr('يضيف إلى السعر (دج)، 0 إن كان مجانياً', 'Ajoute au prix (DA), 0 si gratuit'),
      action: tr('تأكيد', 'Valider'),
      allowZero: true,
    );
    if (price == null) return null;
    return OptionChoice(name, price);
  }

  Future<void> _addGroup() async {
    final name = await askText(
      context,
      tr('اسم المجموعة (مثلاً: الحجم، الصلصة)', 'Nom du groupe (ex. : taille, sauce)'),
      '',
    );
    if (name == null || name.isEmpty || !mounted) return;
    setState(() => groups.add(OptionGroup(name: name)));
  }

  /// For a menu (combo): one required choice among the items of a section, e.g. the drink.
  Future<void> _fromSection() async {
    final id = await pickSection(context, widget.pos, null);
    if (id == null || id == 0 || !mounted) return;
    final section = widget.pos.category(id)!;
    final items = [
      for (final p in widget.pos.products)
        if (p.categoryId == id) OptionChoice(p.name),
    ];
    if (items.isEmpty) return;
    setState(() => groups.add(OptionGroup(name: section.name, required: true, choices: items)));
  }

  Future<void> _copy() async {
    final others = [
      for (final p in widget.pos.products)
        if (p.options.isNotEmpty) p,
    ];
    final from = await showModal<Product>(
      context,
      width: 760,
      height: 700,
      child: Builder(
        builder: (context) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ModalHeader(tr('نسخ الخيارات من', 'Copier les options de')),
            const SizedBox(height: 12),
            Expanded(
              child: others.isEmpty
                  ? Center(
                      child: Text(
                        tr('لا منتج له خيارات بعد', 'Aucun produit n’a d’options'),
                        style: ts(18, color: C.muted),
                      ),
                    )
                  : ListView(
                      children: [
                        for (final p in others)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Tap(
                              onTap: () => Navigator.pop(context, p),
                              child: Container(
                                padding: const EdgeInsets.all(10),
                                decoration: cardBox(radius: 16),
                                child: Row(
                                  children: [
                                    ArtBox(p.art, size: 52),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(p.name, style: ts(18)),
                                          Text(
                                            p.options.map((g) => g.name).join(' · '),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: ts(14, w: FontWeight.w500, color: C.muted),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
    if (from != null && mounted) setState(() => groups = [...groups, ...from.options]);
  }

  Widget _group(int i) {
    final g = groups[i];
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: cardBox(radius: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Btn(
                  label: g.name,
                  icon: Icons.edit_outlined,
                  height: 58,
                  onTap: () async {
                    final name = await askText(context, tr('اسم المجموعة', 'Nom du groupe'), g.name);
                    if (name != null && name.isNotEmpty && mounted) _set(i, g.copyWith(name: name));
                  },
                ),
              ),
              const SizedBox(width: 8),
              _toggle(tr('خيار واحد', 'Un seul'), !g.multi, () => _set(i, g.copyWith(multi: false))),
              const SizedBox(width: 6),
              _toggle(tr('عدة خيارات', 'Plusieurs'), g.multi, () => _set(i, g.copyWith(multi: true, required: false))),
              const SizedBox(width: 8),
              if (!g.multi)
                SizedBox(
                  width: 170,
                  child: CheckRow(
                    tr('إجباري', 'Obligatoire'),
                    g.required,
                    height: 58,
                    onTap: () => _set(i, g.copyWith(required: !g.required)),
                  ),
                ),
              const SizedBox(width: 8),
              Btn(
                icon: Icons.arrow_upward,
                width: 58,
                height: 58,
                onTap: i > 0 ? () => setState(() => groups.insert(i - 1, groups.removeAt(i))) : null,
              ),
              const SizedBox(width: 6),
              Btn(
                icon: Icons.delete_outline,
                width: 58,
                height: 58,
                fg: C.red,
                onTap: () => setState(() => groups.removeAt(i)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (ci, c) in g.choices.indexed)
                Container(
                  height: 56,
                  padding: const EdgeInsetsDirectional.only(start: 4),
                  decoration: BoxDecoration(
                    color: C.selected,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: C.line),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Tap(
                        onTap: () async {
                          final next = await _askChoice(c);
                          if (next != null && mounted) _set(i, g.copyWith(choices: [...g.choices]..[ci] = next));
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Text(c.label, style: ts(17)),
                        ),
                      ),
                      Tap(
                        onTap: () => _set(i, g.copyWith(choices: [...g.choices]..removeAt(ci))),
                        child: const Padding(
                          padding: EdgeInsets.all(12),
                          child: Icon(Icons.close, size: 22, color: C.red),
                        ),
                      ),
                    ],
                  ),
                ),
              Btn(
                label: tr('خيار', 'Choix'),
                icon: Icons.add,
                height: 56,
                size: 16,
                onTap: () async {
                  final c = await _askChoice();
                  if (c != null && mounted) _set(i, g.copyWith(choices: [...g.choices, c]));
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _toggle(String label, bool on, VoidCallback onTap) => Btn(
    label: label,
    height: 58,
    size: 16,
    color: on ? C.brand : C.card,
    border: on ? C.brand : C.line,
    fg: on ? Colors.white : C.ink,
    onTap: onTap,
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              tr('خيارات: ${widget.name}', 'Options : ${widget.name}'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ts(24, w: FontWeight.w800),
            ),
          ),
          Btn(
            label: tr('حفظ', 'Enregistrer'),
            icon: Icons.check,
            width: 180,
            height: 60,
            color: C.brand,
            border: C.brand,
            fg: Colors.white,
            onTap: () => Navigator.pop(context, [
              for (final g in groups)
                if (g.choices.isNotEmpty) g,
            ]),
          ),
          const SizedBox(width: 10),
          Btn(icon: Icons.close, width: 64, height: 60, onTap: () => Navigator.pop(context)),
        ],
      ),
      Text(
        tr(
          'مثلاً «الحجم» خيار واحد إجباري (صغيرة، متوسطة +200…)، و«إضافات» عدة خيارات (جبن +50…). المجموعة الفارغة لا تُحفظ.',
          'Ex. « Taille » : un seul choix obligatoire (petite, moyenne +200…) ; « Suppléments » : plusieurs (fromage +50…). Un groupe vide n’est pas gardé.',
        ),
        style: ts(14, w: FontWeight.w500, color: C.muted),
      ),
      const SizedBox(height: 10),
      Expanded(
        child: groups.isEmpty
            ? Center(
                child: Text(
                  tr('لا خيارات: يُضاف المنتج مباشرة عند لمسه.', 'Aucune option : le produit s’ajoute d’un toucher.'),
                  style: ts(18, color: C.muted),
                ),
              )
            : ListView(children: [for (var i = 0; i < groups.length; i++) _group(i)]),
      ),
      const SizedBox(height: 10),
      Row(
        children: [
          Expanded(
            child: Btn(
              label: tr('مجموعة خيارات جديدة', 'Nouveau groupe'),
              icon: Icons.add,
              height: 64,
              onTap: _addGroup,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Btn(
              key: const ValueKey('from section'),
              label: tr('اختيار من قسم (للمنيو)', 'Choix dans une catégorie (menu)'),
              icon: Icons.fastfood_outlined,
              height: 64,
              onTap: _fromSection,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Btn(
              label: tr('نسخ من منتج آخر', 'Copier d’un autre produit'),
              icon: Icons.copy,
              height: 64,
              onTap: _copy,
            ),
          ),
        ],
      ),
    ],
  );
}
