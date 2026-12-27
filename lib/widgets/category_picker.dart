import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../logic/categorize.dart';
import '../models/models.dart';
import '../theme.dart';

/// Botão com a categoria escolhida (bolinha de cor e nome) que abre a lista de categorias.
/// Sem categoria, avisa em laranja que falta escolher.
class CategoryPicker extends StatelessWidget {
  final Category? value;
  final ValueChanged<Category?> onChanged;

  /// O que está sendo categorizado, para o leitor de tela.
  final String what;
  const CategoryPicker({super.key, required this.value, required this.onChanged, required this.what});

  @override
  Widget build(BuildContext context) {
    final cats = pickableCategories(context.watch<AppState>().data);
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final v = value;
    return MenuAnchor(
      style: const MenuStyle(maximumSize: WidgetStatePropertyAll(Size(320, 360))),
      menuChildren: [
        for (final g in [ExpenseGroup.variable, ExpenseGroup.fixed])
          if (cats.any((c) => c.group == g)) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
              child: Text(g.label, style: t.labelMedium?.copyWith(color: scheme.onSurfaceVariant)),
            ),
            for (final c in cats.where((c) => c.group == g))
              MenuItemButton(
                leadingIcon: Icon(Icons.circle, size: 12, color: Color(c.color)),
                onPressed: () => onChanged(c),
                child: Text(c.name),
              ),
          ],
        const Divider(height: 8),
        MenuItemButton(
          leadingIcon: const Icon(Icons.help_outline, size: 14),
          onPressed: () => onChanged(null),
          child: const Text('Sem categoria'),
        ),
      ],
      builder: (context, menu, _) => Semantics(
        button: true,
        label: 'Categoria de $what',
        child: OutlinedButton(
          onPressed: () => menu.isOpen ? menu.close() : menu.open(),
          style: OutlinedButton.styleFrom(
            foregroundColor: scheme.onSurface,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            side: v == null ? BorderSide(color: debtColor.ink(context)) : null,
          ),
          child: Row(children: [
            if (v == null)
              Icon(Icons.help_outline, size: 14, color: debtColor.ink(context))
            else
              Icon(Icons.circle, size: 10, color: Color(v.color)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                v?.name ?? 'Sem categoria',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w500, color: v == null ? debtColor.ink(context) : null),
              ),
            ),
            const Icon(Icons.expand_more, size: 18),
          ]),
        ),
      ),
    );
  }
}

/// Diálogo com as categorias (variáveis primeiro). Devolve a escolhida, ou null se cancelar.
/// [footer] aparece embaixo da lista, para uma opção extra.
Future<Category?> pickCategory(BuildContext context, {required String title, String? selectedId, WidgetBuilder? footer}) {
  final cats = pickableCategories(context.read<AppState>().data);
  return showDialog<Category>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Flexible(
            child: ListView(shrinkWrap: true, children: [
              for (final g in [ExpenseGroup.variable, ExpenseGroup.fixed])
                if (cats.any((x) => x.group == g)) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
                    child: Text(g.label, style: Theme.of(c).textTheme.labelLarge),
                  ),
                  for (final cat in cats.where((x) => x.group == g))
                    ListTile(
                      dense: true,
                      leading: Icon(Icons.circle, size: 14, color: Color(cat.color)),
                      title: Text(cat.name),
                      selected: cat.id == selectedId,
                      onTap: () => Navigator.pop(c, cat),
                    ),
                ],
            ]),
          ),
          if (footer != null) footer(c),
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar'))],
    ),
  );
}
