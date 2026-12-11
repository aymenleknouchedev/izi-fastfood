import 'package:flutter/material.dart';

import '../core/i18n.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../state/pos.dart';
import 'dialogs.dart';
import 'gallery.dart';
import 'widgets.dart';

/// Add, rename, reorder and delete the sections of the menu.
Future<void> editSections(BuildContext context, Pos pos) =>
    showModal<void>(context, width: 900, height: 760, child: _Sections(pos));

class _Sections extends StatelessWidget {
  const _Sections(this.pos);
  final Pos pos;

  Future<void> _add(BuildContext context) async {
    final name = await askText(context, tr('اسم القسم (مثلاً: بيتزا)', 'Nom de la catégorie (ex. : pizzas)'), '');
    if (name == null || name.isEmpty || !context.mounted) return;
    final art = await pickIcon(context, 'plate');
    pos.saveCategory(MenuSection(name: name, art: art ?? 'plate'));
  }

  Future<void> _delete(BuildContext context, MenuSection s) async {
    final count = pos.products.where((p) => p.categoryId == s.id).length;
    if (await confirm(
      context,
      tr('حذف القسم ${s.name}؟', 'Supprimer la catégorie ${s.name} ?'),
      count == 0
          ? tr('القسم فارغ.', 'La catégorie est vide.')
          : tr('منتجاته ($count) تبقى، في «بلا قسم».', 'Ses produits ($count) restent, dans « Sans catégorie ».'),
      tr('حذف', 'Supprimer'),
    )) {
      pos.deleteCategory(s);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: pos,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ModalHeader(
          tr('أقسام القائمة', 'Catégories du menu'),
          subtitle: tr('بترتيب ظهورها في شاشة البيع', 'Dans l’ordre de l’écran de vente'),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: ListView(
            children: [
              for (final (i, s) in pos.categories.indexed)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(8),
                  decoration: cardBox(radius: 16),
                  child: Row(
                    children: [
                      Tap(
                        onTap: () async {
                          final art = await pickIcon(context, s.art);
                          if (art != null) pos.saveCategory(s.copyWith(art: art));
                        },
                        child: ArtBox(s.art, size: 58),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(s.name, style: ts(19)),
                            Text(
                              tr(
                                '${pos.products.where((p) => p.categoryId == s.id).length} منتج',
                                '${pos.products.where((p) => p.categoryId == s.id).length} produits',
                              ),
                              style: ts(14, w: FontWeight.w500, color: C.muted),
                            ),
                          ],
                        ),
                      ),
                      Btn(
                        key: ValueKey('printer ${s.id}'),
                        label: ticketPlaces[s.printer],
                        icon: switch (s.printer) {
                          'counter' => Icons.local_cafe_outlined,
                          'none' => Icons.print_disabled_outlined,
                          _ => Icons.soup_kitchen_outlined,
                        },
                        width: 160,
                        height: 58,
                        size: 15,
                        onTap: () {
                          // Kitchen, then counter, then no ticket, and round again.
                          const order = ['kitchen', 'counter', 'none'];
                          pos.saveCategory(s.copyWith(printer: order[(order.indexOf(s.printer) + 1) % order.length]));
                        },
                      ),
                      const SizedBox(width: 6),
                      Btn(
                        icon: Icons.edit_outlined,
                        width: 58,
                        height: 58,
                        onTap: () async {
                          final name = await askText(context, tr('اسم القسم', 'Nom de la catégorie'), s.name);
                          if (name != null && name.isNotEmpty) pos.saveCategory(s.copyWith(name: name));
                        },
                      ),
                      const SizedBox(width: 6),
                      Btn(
                        icon: Icons.arrow_upward,
                        width: 58,
                        height: 58,
                        onTap: i > 0 ? () => pos.moveCategory(s, -1) : null,
                      ),
                      const SizedBox(width: 6),
                      Btn(
                        icon: Icons.arrow_downward,
                        width: 58,
                        height: 58,
                        onTap: i < pos.categories.length - 1 ? () => pos.moveCategory(s, 1) : null,
                      ),
                      const SizedBox(width: 6),
                      Btn(
                        icon: Icons.delete_outline,
                        width: 58,
                        height: 58,
                        fg: C.red,
                        onTap: () => _delete(context, s),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Btn(
          label: tr('قسم جديد', 'Nouvelle catégorie'),
          icon: Icons.add,
          height: 68,
          color: C.brand,
          border: C.brand,
          fg: Colors.white,
          onTap: () => _add(context),
        ),
      ],
    ),
  );
}

/// Returns the chosen section's id, 0 for none, or null when closed.
Future<int?> pickSection(BuildContext context, Pos pos, int? current) => showModal<int>(
  context,
  width: 760,
  height: 700,
  child: Builder(
    builder: (context) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ModalHeader(tr('القسم', 'Catégorie')),
        const SizedBox(height: 12),
        Expanded(
          child: GridView.count(
            crossAxisCount: 3,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 1.6,
            children: [
              for (final s in pos.categories)
                _SectionTile(s.name, s.art, s.id == current, () => Navigator.pop(context, s.id)),
              _SectionTile(tr('بلا قسم', 'Sans catégorie'), '', current == null, () => Navigator.pop(context, 0)),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Btn(
          label: tr('تعديل الأقسام', 'Modifier les catégories'),
          icon: Icons.edit_outlined,
          height: 60,
          onTap: () async {
            await editSections(context, pos);
            if (context.mounted) Navigator.pop(context);
          },
        ),
      ],
    ),
  ),
);

class _SectionTile extends StatelessWidget {
  const _SectionTile(this.name, this.art, this.on, this.onTap);
  final String name;
  final String art;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tap(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.all(8),
      decoration: cardBox(color: on ? C.selected : C.card, radius: 16).copyWith(
        border: Border.all(color: on ? C.brand : C.line, width: on ? 3 : 1),
      ),
      child: Row(
        children: [
          if (art.isNotEmpty) ArtBox(art, size: 52) else const Icon(Icons.block, size: 40, color: C.muted),
          const SizedBox(width: 10),
          Expanded(child: Text(name, maxLines: 2, style: ts(17))),
        ],
      ),
    ),
  );
}
