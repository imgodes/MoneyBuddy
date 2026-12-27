import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../logic/billing.dart';
import '../logic/categorize.dart';
import '../logic/finance.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/month.dart';
import '../widgets/category_picker.dart';
import '../widgets/common.dart';
import 'expense_form.dart';
import 'import_screen.dart';
import 'quick_entry.dart';
import 'tour.dart';

/// Título e subtítulo de Lançamentos no cabeçalho da janela larga.
(String, String) entriesHeader(YearMonth ym) =>
    ('Lançamentos', 'Tudo o que entrou e saiu em ${DateFormat('MMMM', 'pt_BR').format(ym.firstDay)}, por categoria.');

/// Mês sem nenhum gasto lançado (fixo ou variável).
bool _noExpenses(MonthSummary m) =>
    [m.fixed, m.variable].every((g) => g.orphans.isEmpty && g.lines.every((l) => l.occurrences.isEmpty));

String _monthName(YearMonth ym) {
  final s = DateFormat('MMMM', 'pt_BR').format(ym.firstDay);
  return s[0].toUpperCase() + s.substring(1);
}

Color _groupColor(ExpenseGroup g) => g == ExpenseGroup.fixed ? brandColor : variableColor;

/// Busca por descrição ou valor ("mercado", "89,90", "R$ 89").
bool _matches(String query, String description, double amount) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  return description.toLowerCase().contains(q) || brl(amount).toLowerCase().contains(q) || moneyInput(amount).contains(q);
}

class EntriesScreen extends StatefulWidget {
  const EntriesScreen({super.key});

  @override
  State<EntriesScreen> createState() => _EntriesScreenState();
}

class _EntriesScreenState extends State<EntriesScreen> {
  /// 0 = Receitas, 1 = Gastos fixos, 2 = Gastos variáveis.
  int _tab = 2;
  final _search = TextEditingController();

  /// Null = fora do modo de seleção.
  Set<String>? _selected;

  /// Categoria aberta ou fechada (o padrão depende de quantos lançamentos ela tem).
  final _open = <String, bool>{};
  final _keys = <String, GlobalKey>{};

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _setTab(int i) => setState(() {
    _tab = i;
    _selected = null;
  });

  void _add() {
    if (_tab == 0) {
      showFormSheet(context, const IncomeForm());
    } else {
      showFormSheet(context, ExpenseForm(initialGroup: _tab == 1 ? ExpenseGroup.fixed : ExpenseGroup.variable));
    }
  }

  void _select(Iterable<String> ids, bool on) => setState(() => on ? _selected!.addAll(ids) : _selected!.removeAll(ids));

  /// Abre a categoria e rola até ela (painel "Onde foi o dinheiro").
  void _goTo(String id) {
    setState(() => _open[id] = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _keys[id]?.currentContext;
      if (ctx != null) Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 300), alignment: 0.05);
    });
  }

  /// "Mudar categoria" da barra de seleção: vale para o gasto inteiro (todos os meses e parcelas).
  Future<void> _categorizeSelected(AppState s) async {
    final ids = _selected!;
    final list = s.data.expenses.where((e) => ids.contains(e.id)).toList();
    if (list.isEmpty) return;
    final n = list.length;
    final chosen = await pickCategory(context, title: n == 1 ? 'Nova categoria de "${list.single.description}"' : 'Nova categoria dos $n lançamentos');
    if (chosen == null || !mounted) return;
    final before = {for (final e in list) e: (e.categoryId, e.group)};
    s.categorize(list, chosen);
    setState(() => _selected = null);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('${n == 1 ? '1 lançamento foi' : '$n lançamentos foram'} para ${chosen.name}'),
          duration: const Duration(seconds: 8),
          persist: false,
          action: SnackBarAction(label: 'Desfazer', onPressed: () => s.restoreCategories(before)),
        ),
      );
  }

  Future<void> _deleteSelected(AppState s) async {
    final ids = _selected!;
    final expenses = s.data.expenses.where((e) => ids.contains(e.id)).toList();
    if (expenses.isEmpty) return;
    final recurring = expenses.where((e) => e.recurring).length;
    final installments = expenses.where((e) => !e.recurring && e.installments > 1).length;
    final plans = s.data.plans.where((p) => ids.contains(p.expenseId)).map((p) => p.name).toList();
    final notes = [
      if (installments > 0) '$installments parcelado(s): todas as parcelas saem, inclusive as futuras.',
      if (recurring > 0) '$recurring fixo(s) mensal(is): saem de todos os meses, inclusive os anteriores.',
      if (plans.isNotEmpty) 'Compra de plano (${plans.join(', ')}): o plano volta para "Planejando".',
    ];
    final n = expenses.length;
    final ok = await confirmDialog(
      context,
      n == 1 ? 'Excluir 1 lançamento?' : 'Excluir $n lançamentos?',
      [
        n == 1 ? '"${expenses.single.description}" sai de todos os meses.' : 'Eles saem de todos os meses.',
        ...notes.map((t) => '• $t'),
        'Dá para desfazer logo em seguida.',
      ].join('\n'),
    );
    if (!ok || !mounted) return;
    final undo = s.deleteExpenses(ids);
    setState(() => _selected = null);
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(n == 1 ? '1 lançamento excluído' : '$n lançamentos excluídos'),
        duration: const Duration(seconds: 8),
        persist: false,
        action: SnackBarAction(
          label: 'Desfazer',
          onPressed: () {
            if (!undo()) {
              messenger.showSnackBar(
                const SnackBar(content: Text('Não deu para desfazer: os dados mudaram depois da exclusão.')),
              );
            }
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final ym = s.selectedMonth;
    final m = s.calc.month(ym);
    final group = _tab == 1 ? m.fixed : m.variable;
    final query = _search.text;

    final all = [...group.orphans, for (final l in group.lines) ...l.occurrences];
    final allIds = all.map((o) => o.expense.id).toSet();
    // Lançamentos que saíram da tela (mês trocado, excluídos) deixam de contar.
    _selected?.retainAll(allIds);
    final sel = _tab == 0 || _selected == null ? null : _Selection(_selected!, _select);

    final toolbar = Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: WrapAlignment.spaceBetween,
      children: [
        SizedBox(
          width: 300,
          child: TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Buscar por descrição ou valor',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: query.isEmpty
                  ? null
                  : IconButton(tooltip: 'Limpar busca', icon: const Icon(Icons.close), onPressed: () => setState(_search.clear)),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(999)),
            ),
          ),
        ),
        Wrap(
          spacing: 8,
          children: [
            if (_tab != 0 && sel == null && all.isNotEmpty)
              TextButton.icon(
                onPressed: () => setState(() => _selected = {}),
                icon: const Icon(Icons.checklist, size: 18),
                label: const Text('Selecionar'),
              ),
            OutlinedButton.icon(
              onPressed: _add,
              icon: const Icon(Icons.add, size: 18),
              label: Text(switch (_tab) {
                0 => 'Receita',
                1 => 'Gasto fixo',
                _ => 'Gasto variável',
              }),
            ),
          ],
        ),
      ],
    );

    final content = _tab == 0
        ? _IncomesView(month: m, query: query)
        : _ExpensesView(
            group: group,
            month: ym,
            query: query,
            selection: sel,
            open: _open,
            keys: _keys,
            onToggle: (id, v) => setState(() => _open[id] = v),
            onGoTo: _goTo,
          );

    final list = ListView(
      padding: pagePadding(context),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1200),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                KeyedSubtree(key: TourKeys.entriesTabs, child: _TabCards(month: m, selected: _tab, onSelect: _setTab)),
                const SizedBox(height: 16),
                KeyedSubtree(key: TourKeys.entriesToolbar, child: toolbar),
                const SizedBox(height: 12),
                if (_tab != 0 && query.isEmpty && _noExpenses(m))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Card(
                      child: EmptyState(
                        icon: Icons.receipt_long_outlined,
                        tint: variableColor,
                        title: 'Nenhum gasto em ${ym.name}',
                        message: 'Registre os gastos do mês ou importe a fatura do cartão ou o extrato da conta. '
                            'Compra no cartão vai sozinha para a fatura certa, pelo dia de fechamento.',
                        action: FilledButton.icon(
                          onPressed: () => showFormSheet(context, const QuickEntryForm()),
                          icon: const Icon(Icons.add),
                          label: const Text('Registrar gasto'),
                        ),
                        secondary: OutlinedButton(onPressed: () => openImport(context), child: const Text('Importar dados')),
                      ),
                    ),
                  ),
                content,
              ],
            ),
          ),
        ),
      ],
    );
    if (sel == null) return list;

    final chosen = all.where((o) => sel.ids.contains(o.expense.id));
    final sum = chosen.fold(0.0, (a, o) => a + o.amount);
    final t = Theme.of(context).textTheme;
    return Column(
      children: [
        Material(
          color: Theme.of(context).colorScheme.secondaryContainer,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              children: [
                Checkbox(tristate: true, value: sel.stateOf(allIds), onChanged: (v) => _select(allIds, v == true)),
                Expanded(
                  child: Text(
                    sel.ids.isEmpty
                        ? 'Selecione os lançamentos'
                        : '${sel.ids.length} ${sel.ids.length == 1 ? 'selecionado' : 'selecionados'} · ${brl(sum)} em ${ym.name}',
                    style: t.titleSmall,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Flexible(
                  flex: 2,
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      FilledButton.icon(
                        onPressed: sel.ids.isEmpty ? null : () => _categorizeSelected(s),
                        icon: const Icon(Icons.sell_outlined, size: 18),
                        label: const Text('Mudar categoria'),
                      ),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(foregroundColor: expenseColor.ink(context)),
                        onPressed: sel.ids.isEmpty ? null : () => _deleteSelected(s),
                        icon: const Icon(Icons.delete_outline, size: 18),
                        label: const Text('Excluir'),
                      ),
                      TextButton(onPressed: () => setState(() => _selected = null), child: const Text('Cancelar')),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Expanded(child: list),
      ],
    );
  }
}

/// Seleção de vários lançamentos (ids dos gastos) para categorizar ou excluir de uma vez.
class _Selection {
  final Set<String> ids;
  final void Function(Iterable<String> ids, bool selected) set;
  const _Selection(this.ids, this.set);

  bool? stateOf(Iterable<String> group) {
    final list = group.toSet();
    if (list.isEmpty) return false;
    final n = list.where(ids.contains).length;
    return n == 0 ? false : (n == list.length ? true : null);
  }
}

/// As três abas (Receitas, Gastos fixos, Gastos variáveis) como cartões com o total de cada uma.
class _TabCards extends StatelessWidget {
  final MonthSummary month;
  final int selected;
  final ValueChanged<int> onSelect;
  const _TabCards({required this.month, required this.selected, required this.onSelect});

  String _budgetLine(GroupSummary g) {
    if (g.budget <= 0) return 'Sem orçamento';
    final left = g.budget - g.actual;
    return left >= 0 ? 'de ${brl(g.budget)} · restam ${brl(left)}' : 'de ${brl(g.budget)} · estourou ${brl(-left)}';
  }

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final ym = month.month;
    final incomes = s.data.incomes.where((i) => i.amountFor(ym) > 0).length;
    final cards = [
      (
        'Receitas',
        Icons.south_west,
        incomeColor,
        '+${brl(month.inflow)}',
        [
          incomes == 1 ? '1 receita' : '$incomes receitas',
          if (month.investWithdrawn > 0) '${brl(month.investWithdrawn)} de resgate',
        ].join(' + '),
      ),
      ('Gastos fixos', Icons.home_outlined, brandColor, brl(month.fixed.actual), _budgetLine(month.fixed)),
      ('Gastos variáveis', Icons.shopping_bag_outlined, variableColor, brl(month.variable.actual), _budgetLine(month.variable)),
    ];
    return LayoutBuilder(
      builder: (context, c) {
        final tiles = [
          for (var i = 0; i < cards.length; i++)
            _TabCard(
              label: cards[i].$1,
              icon: cards[i].$2,
              color: cards[i].$3,
              value: cards[i].$4,
              subtitle: cards[i].$5,
              selected: selected == i,
              onTap: () => onSelect(i),
            ),
        ];
        if (c.maxWidth < 560) {
          return Column(
            children: [for (final t in tiles) Padding(padding: const EdgeInsets.only(bottom: 8), child: t)],
          );
        }
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < tiles.length; i++) ...[if (i > 0) const SizedBox(width: 12), Expanded(child: tiles[i])],
            ],
          ),
        );
      },
    );
  }
}

class _TabCard extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final String value;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  const _TabCard({
    required this.label,
    required this.icon,
    required this.color,
    required this.value,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return Semantics(
      selected: selected,
      button: true,
      child: Card(
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(cardRadius),
          side: selected
              ? BorderSide(color: scheme.primary, width: 2)
              : BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
        ),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(icon, size: 16, color: color.ink(context)),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        label,
                        overflow: TextOverflow.ellipsis,
                        style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w500),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(value, style: t.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
                ),
                const SizedBox(height: 2),
                Text(subtitle, style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Gastos fixos e variáveis
// ---------------------------------------------------------------------------

class _ExpensesView extends StatelessWidget {
  final GroupSummary group;
  final YearMonth month;
  final String query;
  final _Selection? selection;
  final Map<String, bool> open;
  final Map<String, GlobalKey> keys;
  final void Function(String id, bool open) onToggle;
  final ValueChanged<String> onGoTo;

  const _ExpensesView({
    required this.group,
    required this.month,
    required this.query,
    required this.selection,
    required this.open,
    required this.keys,
    required this.onToggle,
    required this.onGoTo,
  });

  @override
  Widget build(BuildContext context) {
    final searching = query.trim().isNotEmpty;
    final orphans = group.orphans.where((o) => _matches(query, o.expense.description, o.amount)).toList();
    final withEntries = <(CategoryLine, List<Occurrence>)>[];
    final empty = <CategoryLine>[];
    for (final l in group.lines) {
      final occ = l.occurrences.where((o) => _matches(query, o.expense.description, o.amount)).toList();
      if (occ.isNotEmpty) {
        withEntries.add((l, occ));
      } else if (l.occurrences.isEmpty && !searching) {
        empty.add(l);
      }
    }

    final main = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!searching || orphans.isNotEmpty)
          _UncategorizedCard(
            key: ValueKey('sem-${group.group}-${month.key}'),
            orphans: orphans,
            group: group.group,
            selection: selection,
          ),
        for (final (line, occ) in withEntries)
          Padding(
            key: keys.putIfAbsent(line.category.id, GlobalKey.new),
            padding: const EdgeInsets.only(bottom: 12),
            child: _CategoryCard(
              line: line,
              occurrences: occ,
              month: month,
              selection: selection,
              open: searching || selection != null || (open[line.category.id] ?? line.occurrences.length <= 6),
              onToggle: (v) => onToggle(line.category.id, v),
            ),
          ),
        if (empty.isNotEmpty) _EmptyCategories(lines: empty, month: month),
        if (searching && orphans.isEmpty && withEntries.isEmpty)
          const EmptyState(icon: Icons.search_off, message: 'Nenhum lançamento encontrado.'),
        if (!searching && group.lines.isEmpty && group.orphans.isEmpty)
          const EmptyState(
            icon: Icons.category_outlined,
            message: 'Nenhuma categoria neste grupo.\nCrie categorias em Configurações.',
          ),
      ],
    );

    final aside = _WhereMoneyWent(group: group, onGoTo: onGoTo);
    return LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth >= 860) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: main),
              const SizedBox(width: 12),
              SizedBox(width: 300, child: aside),
            ],
          );
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [main, const SizedBox(height: 4), aside]);
      },
    );
  }
}

/// "Sem categoria" no topo: categorizar com um clique (com sugestão) e desfazer.
class _UncategorizedCard extends StatefulWidget {
  final List<Occurrence> orphans;
  final ExpenseGroup group;
  final _Selection? selection;
  const _UncategorizedCard({super.key, required this.orphans, required this.group, required this.selection});

  @override
  State<_UncategorizedCard> createState() => _UncategorizedCardState();
}

class _Done {
  final Expense expense;
  final Category category;
  final int similar;
  final Map<Expense, (String, ExpenseGroup)> before;
  const _Done(this.expense, this.category, this.similar, this.before);
}

class _UncategorizedCardState extends State<_UncategorizedCard> {
  /// Categorizados nesta visita, para mostrar "Em X" com "Desfazer".
  final _done = <_Done>[];

  /// Categoria de outro gasto com a mesma descrição, se houver.
  Category? _suggestion(AppState s, Expense e) => suggestCategory(s.data, e.description, exceptId: e.id);

  /// Categorias do grupo, das mais usadas para as menos usadas.
  List<Category> _ranked(AppState s) {
    final uses = <String, int>{};
    for (final e in s.data.expenses) {
      uses[e.categoryId] = (uses[e.categoryId] ?? 0) + 1;
    }
    return s.data.categories.where((c) => c.group == widget.group && c.id != PurchasePlan.categoryId).toList()..sort((a, b) {
      final d = (uses[b.id] ?? 0) - (uses[a.id] ?? 0);
      return d != 0 ? d : a.name.compareTo(b.name);
    });
  }

  void _pick(AppState s, Expense e, Category c) {
    final similar = s.data.expenses
        .where((x) => x.id != e.id && x.isUncategorized && descriptionKey(x.description) == descriptionKey(e.description))
        .toList();
    final list = [e, ...similar];
    final before = {for (final x in list) x: (x.categoryId, x.group)};
    s.categorize(list, c);
    setState(() => _done.add(_Done(e, c, similar.length, before)));
  }

  void _undo(AppState s, _Done d) {
    s.restoreCategories(d.before);
    setState(() => _done.remove(d));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final sel = widget.selection;
    final orphans = widget.orphans;
    if (orphans.isEmpty && _done.isEmpty) return const SizedBox.shrink();
    final sum = orphans.fold(0.0, (a, o) => a + o.amount);
    final ranked = _ranked(s);
    final noun = widget.group == ExpenseGroup.variable ? ('compra', 'compras') : ('conta', 'contas');
    final title = orphans.isEmpty
        ? 'Tudo categorizado'
        : '${orphans.length == 1 ? '1 ${noun.$1}' : '${orphans.length} ${noun.$2}'} sem categoria · ${brl(sum)}';

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(cardRadius),
          side: BorderSide(color: orphans.isEmpty ? scheme.outlineVariant.withValues(alpha: 0.5) : debtColor),
        ),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  if (sel != null && orphans.isNotEmpty)
                    Checkbox(
                      tristate: true,
                      value: sel.stateOf(orphans.map((o) => o.expense.id)),
                      onChanged: (v) => sel.set(orphans.map((o) => o.expense.id), v == true),
                    )
                  else
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: (orphans.isEmpty ? incomeColor : debtColor).withValues(alpha: 0.15),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        orphans.isEmpty ? Icons.check : Icons.help_outline,
                        color: orphans.isEmpty ? incomeColor.ink(context) : debtColor.ink(context),
                      ),
                    ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                        if (orphans.isNotEmpty)
                          Text(
                            sel != null
                                ? 'Marque para selecionar todos'
                                : 'Escolha uma categoria. Os outros sem categoria com a mesma descrição vão junto.',
                            style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              for (final o in orphans)
                _Separated(
                  child: sel != null
                      ? _EntryRow(o: o, selection: sel)
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _EntryRow(o: o, selection: null),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                ...() {
                                  final suggestion = _suggestion(s, o.expense);
                                  final others = ranked.where((c) => c.id != suggestion?.id).take(suggestion == null ? 4 : 3);
                                  return [
                                    if (suggestion != null)
                                      ActionChip(
                                        avatar: Icon(Icons.auto_awesome, size: 16, color: scheme.primary),
                                        label: Text('${suggestion.name} · sugestão'),
                                        backgroundColor: scheme.secondaryContainer,
                                        side: BorderSide.none,
                                        onPressed: () => _pick(s, o.expense, suggestion),
                                      ),
                                    for (final c in others)
                                      ActionChip(
                                        avatar: Icon(Icons.circle, size: 12, color: Color(c.color)),
                                        label: Text(c.name),
                                        onPressed: () => _pick(s, o.expense, c),
                                      ),
                                  ];
                                }(),
                                ActionChip(
                                  avatar: const Icon(Icons.more_horiz, size: 18),
                                  label: const Text('Outra…'),
                                  onPressed: () => showCategorizeDialog(context, o.expense),
                                ),
                              ],
                            ),
                          ],
                        ),
                ),
              for (final d in _done)
                _Separated(
                  child: Row(
                    children: [
                      Icon(Icons.check_circle, size: 18, color: incomeColor.ink(context)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${d.expense.description}: em ${d.category.name}'
                          '${d.similar > 0 ? ' (e mais ${d.similar} ${d.similar == 1 ? 'igual' : 'iguais'})' : ''}',
                          style: t.bodyMedium?.copyWith(color: incomeColor.ink(context), fontWeight: FontWeight.w500),
                        ),
                      ),
                      TextButton(onPressed: () => _undo(s, d), child: const Text('Desfazer')),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Separated extends StatelessWidget {
  final Widget child;
  const _Separated({required this.child});

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 14),
    padding: const EdgeInsets.only(top: 14),
    decoration: BoxDecoration(
      border: Border(top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.5))),
    ),
    child: child,
  );
}

class _CategoryCard extends StatelessWidget {
  final CategoryLine line;
  final List<Occurrence> occurrences;
  final YearMonth month;
  final _Selection? selection;
  final bool open;
  final ValueChanged<bool> onToggle;

  const _CategoryCard({
    required this.line,
    required this.occurrences,
    required this.month,
    required this.selection,
    required this.open,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final c = line.category;
    final color = Color(c.color);
    final over = line.budget > 0 && line.actual > line.budget + 0.005;
    final barColor = over ? expenseColor : _groupColor(c.group);
    final sel = selection;
    final hasOverride = c.budgetOverrides.containsKey(month.key);
    final n = line.occurrences.length;

    final status = line.budget <= 0
        ? Text('Sem orçamento', style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant))
        : over
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.warning_amber_rounded, size: 18, color: expenseColor.ink(context)),
              const SizedBox(width: 4),
              Text(
                'Estourou ${brl(line.actual - line.budget)}',
                style: t.bodyMedium?.copyWith(color: expenseColor.ink(context), fontWeight: FontWeight.w500),
              ),
            ],
          )
        : Text(
            'Restam ${brl(line.budget - line.actual)}',
            style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w500),
          );

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: sel != null ? null : () => onToggle(!open),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 8, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(color: color.soft(context), shape: BoxShape.circle),
                        child: Icon(
                          c.id == PurchasePlan.categoryId ? Icons.flag_outlined : Icons.label_outline,
                          color: color.ink(context),
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              c.name,
                              style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: brl(line.actual),
                                    style: TextStyle(fontWeight: FontWeight.w600, color: scheme.onSurface),
                                  ),
                                  if (line.budget > 0) TextSpan(text: ' de ${brl(line.budget)}'),
                                  TextSpan(text: ' · ${n == 1 ? '1 lançamento' : '$n lançamentos'}'),
                                ],
                              ),
                              style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      if (MediaQuery.sizeOf(context).width >= 700) ...[status, const SizedBox(width: 4)],
                      if (sel != null)
                        Tooltip(
                          message: 'Selecionar todos de ${c.name}',
                          child: Checkbox(
                            tristate: true,
                            value: sel.stateOf(occurrences.map((o) => o.expense.id)),
                            onChanged: (v) => sel.set(occurrences.map((o) => o.expense.id), v == true),
                          ),
                        )
                      else ...[
                        if (c.id == PurchasePlan.categoryId)
                          const Tooltip(
                            message: 'O orçamento desta categoria vem da tela Planos: as parcelas que a caixinha não cobre.',
                            child: Padding(padding: EdgeInsets.all(12), child: Icon(Icons.info_outline, size: 20)),
                          )
                        else
                          IconButton(
                            tooltip: 'Editar orçamento',
                            icon: Icon(Icons.edit_note, color: hasOverride ? brandColor.ink(context) : null),
                            onPressed: () => editCategoryBudget(context, s, c, month),
                          ),
                        IconButton(
                          tooltip: 'Adicionar em ${c.name}',
                          icon: Icon(Icons.add, color: scheme.primary),
                          onPressed: () => showFormSheet(context, ExpenseForm(initialGroup: c.group, initialCategoryId: c.id)),
                        ),
                        Icon(open ? Icons.expand_less : Icons.expand_more, color: scheme.onSurfaceVariant),
                        const SizedBox(width: 8),
                      ],
                    ],
                  ),
                  if (MediaQuery.sizeOf(context).width < 700)
                    Padding(padding: const EdgeInsets.only(top: 4, left: 52), child: status),
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: line.budget > 0 ? (line.actual / line.budget).clamp(0.0, 1.0) : (line.actual > 0 ? 1 : 0),
                        minHeight: 8,
                        color: barColor,
                        backgroundColor: scheme.surfaceContainerHighest,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (open)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: _EntryTable(group: c.group, occurrences: occurrences, selection: sel),
            ),
        ],
      ),
    );
  }
}

/// Categorias sem lançamento no mês, numa lista compacta.
class _EmptyCategories extends StatelessWidget {
  final List<CategoryLine> lines;
  final YearMonth month;
  const _EmptyCategories({required this.lines, required this.month});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Sem lançamentos em ${month.name}', style: t.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            for (final l in lines)
              Row(
                children: [
                  Icon(Icons.circle, size: 12, color: Color(l.category.color)),
                  const SizedBox(width: 10),
                  Expanded(child: Text(l.category.name, overflow: TextOverflow.ellipsis)),
                  Text(
                    l.budget > 0 ? 'orçado ${brl(l.budget)}' : 'sem orçamento',
                    style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  if (l.category.id != PurchasePlan.categoryId)
                    IconButton(
                      tooltip: 'Editar orçamento',
                      icon: const Icon(Icons.edit_note, size: 20),
                      onPressed: () => editCategoryBudget(context, s, l.category, month),
                    ),
                  IconButton(
                    tooltip: 'Adicionar em ${l.category.name}',
                    icon: Icon(Icons.add, size: 20, color: scheme.primary),
                    onPressed: () =>
                        showFormSheet(context, ExpenseForm(initialGroup: l.category.group, initialCategoryId: l.category.id)),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// "Onde foi o dinheiro": categorias do que mais pesa para o que menos pesa. Clicar leva à categoria.
class _WhereMoneyWent extends StatelessWidget {
  final GroupSummary group;
  final ValueChanged<String> onGoTo;
  const _WhereMoneyWent({required this.group, required this.onGoTo});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final lines = group.lines.where((l) => l.actual > 0).toList()..sort((a, b) => b.actual.compareTo(a.actual));
    final orphanSum = group.orphans.fold(0.0, (a, o) => a + o.amount);
    final max = [...lines.map((l) => l.actual), orphanSum].fold(0.0, (a, b) => a > b ? a : b);
    if (max <= 0) return const SizedBox.shrink();

    Widget bar(String name, double value, Color color, {String? note, VoidCallback? onTap}) => InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: name),
                        if (note != null)
                          TextSpan(
                            text: ' · $note',
                            style: t.bodySmall?.copyWith(color: expenseColor.ink(context), fontWeight: FontWeight.w500),
                          ),
                      ],
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Text(brl(value), style: const TextStyle(fontWeight: FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: value / max,
                minHeight: 6,
                color: color,
                backgroundColor: scheme.surfaceContainerHighest,
              ),
            ),
          ],
        ),
      ),
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Onde foi o dinheiro', style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(
              'Do que mais pesa para o que menos pesa. Clique para ir à categoria.',
              style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            for (final l in lines)
              bar(
                l.category.name,
                l.actual,
                l.budget > 0 && l.actual > l.budget + 0.005 ? expenseColor : _groupColor(group.group),
                note: l.budget > 0 && l.actual > l.budget + 0.005 ? 'estourou' : null,
                onTap: () => onGoTo(l.category.id),
              ),
            if (orphanSum > 0) bar('Sem categoria', orphanSum, Colors.grey),
          ],
        ),
      ),
    );
  }
}

/// Tabela de lançamentos de uma categoria. Em largura pequena, vira lista de duas linhas.
class _EntryTable extends StatelessWidget {
  final ExpenseGroup group;
  final List<Occurrence> occurrences;
  final _Selection? selection;
  const _EntryTable({required this.group, required this.occurrences, required this.selection});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final fixed = group == ExpenseGroup.fixed;
    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 560;
        final head = t.bodySmall?.copyWith(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w500);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (wide)
              Padding(
                padding: EdgeInsets.fromLTRB(selection != null ? 60 : 12, 4, 12, 8),
                child: Row(
                  children: [
                    Expanded(flex: 40, child: Text(fixed ? 'Conta' : 'Descrição', style: head)),
                    Expanded(
                      flex: fixed ? 14 : 30,
                      child: Text(fixed ? 'Vence' : 'Pago com', style: head),
                    ),
                    Expanded(
                      flex: fixed ? 28 : 12,
                      child: Text(fixed ? 'Situação' : 'Compra', style: head),
                    ),
                    Expanded(
                      flex: 18,
                      child: Text('Valor', style: head, textAlign: TextAlign.right),
                    ),
                  ],
                ),
              ),
            for (final o in occurrences) ...[
              Divider(height: 1, color: scheme.outlineVariant.withValues(alpha: 0.5)),
              _EntryRow(o: o, selection: selection, table: wide),
            ],
          ],
        );
      },
    );
  }
}

/// Uma linha de lançamento: em tabela (colunas) ou compacta. Toque abre as ações; na seleção, marca.
class _EntryRow extends StatelessWidget {
  final Occurrence o;
  final _Selection? selection;
  final bool table;
  const _EntryRow({required this.o, required this.selection, this.table = false});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final e = o.expense;
    final card = s.calc.cardOf(e);
    final fixed = e.group == ExpenseGroup.fixed;
    final sel = selection;
    final checked = sel?.ids.contains(e.id) ?? false;
    final muted = t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant);

    final last = lastChargeMonth(e, card);
    final detail = [
      if (o.isInstallment)
        'Parcela ${o.installmentLabel}${o.remainingAfter > 0 ? ' · faltam ${o.remainingAfter}' : ' · última!'}'
      else if (e.recurring)
        'Todo mês${last != null ? ' até ${last.shortLabel}' : ''}'
      else
        'À vista',
      if (fixed && card != null) card.name,
      if (e.overrides.containsKey(o.month.key)) 'valor ajustado neste mês',
    ].join(' · ');

    final paidWith = card != null ? '${card.name} · fatura de ${dayMonth(dueDateFor(o.month, card))}' : 'Pix ou débito';
    final status = fixed ? _FixedStatus(o: o, card: card) : null;
    final amount = Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(brl(o.amount), style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
        if (o.isInstallment) Text('total ${brl(e.totalAmount)}', style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
      ],
    );
    // Na linha compacta de gasto variável, forma de pagamento e data da compra vêm na mesma linha do detalhe.
    final subtitle = table || fixed ? detail : '$detail · $paidWith · compra em ${dayMonth(e.date)}';
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(e.description, style: const TextStyle(fontWeight: FontWeight.w500)),
        Text(subtitle, style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
      ],
    );

    final Widget row;
    if (table) {
      row = Row(
        children: [
          Expanded(flex: 40, child: title),
          if (fixed) ...[
            Expanded(flex: 14, child: Text(card != null ? 'Fatura' : 'Dia ${e.date.day}', style: muted)),
            Expanded(flex: 28, child: status!),
          ] else ...[
            Expanded(flex: 30, child: Text(paidWith, style: muted)),
            Expanded(flex: 12, child: Text(dayMonth(e.date), style: muted)),
          ],
          Expanded(
            flex: 18,
            child: Align(alignment: Alignment.centerRight, child: amount),
          ),
        ],
      );
    } else {
      row = Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                title,
                if (fixed) ...[const SizedBox(height: 2), status!],
              ],
            ),
          ),
          const SizedBox(width: 8),
          amount,
        ],
      );
    }

    return InkWell(
      onTap: sel != null
          ? () => sel.set([e.id], !checked)
          : () => e.isUncategorized || !s.data.categories.any((c) => c.id == e.categoryId)
                ? showCategorizeDialog(context, e)
                : _entryActions(context, s, o),
      onLongPress: sel != null ? null : () => _entryActions(context, s, o),
      child: Container(
        color: checked ? scheme.secondaryContainer.withValues(alpha: 0.5) : null,
        padding: EdgeInsets.symmetric(horizontal: table ? 12 : 4, vertical: 10),
        child: Row(
          children: [
            if (sel != null) ...[
              Checkbox(value: checked, onChanged: (v) => sel.set([e.id], v ?? false)),
              const SizedBox(width: 8),
            ],
            Expanded(child: row),
          ],
        ),
      ),
    );
  }
}

/// Situação de um gasto fixo: pago, atrasado, vence hoje, em breve, a pagar ou na fatura. A caixa marca como pago.
class _FixedStatus extends StatelessWidget {
  final Occurrence o;
  final CreditCard? card;
  const _FixedStatus({required this.o, required this.card});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final t = Theme.of(context).textTheme;
    final e = o.expense;
    final today = DateUtils.dateOnly(DateTime.now());
    final (IconData icon, Color color, String text) = () {
      if (o.paid) return (Icons.check_circle, incomeColor, 'Pago');
      if (card != null) return (Icons.credit_card, Colors.grey, 'Na fatura de ${dayMonth(dueDateFor(o.month, card!))}');
      final due = o.month.dateWithDay(e.date.day);
      final days = due.difference(today).inDays;
      if (days < 0) return (Icons.warning_amber_rounded, expenseColor, 'Atrasado ${-days} ${days == -1 ? 'dia' : 'dias'}');
      if (days == 0) return (Icons.schedule, debtColor, 'Vence hoje');
      if (days <= 7) return (Icons.schedule, debtColor, 'Vence em breve');
      return (Icons.schedule, Colors.grey, 'A pagar');
    }();
    return Row(
      children: [
        SizedBox(
          width: 32,
          height: 32,
          child: Tooltip(
            message: o.paid ? 'Desmarcar como pago' : 'Marcar como pago',
            child: Checkbox(value: o.paid, onChanged: (_) => s.togglePaid(e, o.month)),
          ),
        ),
        const SizedBox(width: 4),
        Icon(icon, size: 16, color: color.ink(context)),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            text,
            style: t.bodyMedium?.copyWith(color: color.ink(context), fontWeight: FontWeight.w500),
          ),
        ),
      ],
    );
  }
}

void _entryActions(BuildContext context, AppState s, Occurrence o) {
  final e = o.expense;
  final ym = o.month;
  showModalBottomSheet(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text(e.description, style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
          ListTile(
            leading: const Icon(Icons.label_outline),
            title: const Text('Mudar categoria'),
            onTap: () {
              Navigator.pop(c);
              showCategorizeDialog(context, e);
            },
          ),
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: const Text('Editar lançamento'),
            onTap: () {
              Navigator.pop(c);
              showFormSheet(context, ExpenseForm(expense: e));
            },
          ),
          ListTile(
            leading: const Icon(Icons.tune),
            title: Text('Alterar valor só em ${ym.name}'),
            onTap: () async {
              Navigator.pop(c);
              final v = await askMoney(context, 'Valor em ${ym.name}', initial: o.amount);
              if (v != null) s.setExpenseOverride(e, ym, v);
            },
          ),
          if (e.overrides.containsKey(ym.key))
            ListTile(
              leading: const Icon(Icons.undo),
              title: const Text('Voltar ao valor padrão neste mês'),
              onTap: () {
                Navigator.pop(c);
                s.setExpenseOverride(e, ym, null);
              },
            ),
          if (e.recurring)
            ListTile(
              leading: const Icon(Icons.event_busy),
              title: Text('Encerrar a partir de ${ym.name}'),
              subtitle: const Text('Mantém os meses anteriores'),
              onTap: () {
                Navigator.pop(c);
                s.endRecurringBefore(e, ym);
              },
            ),
          ListTile(
            leading: const Icon(Icons.delete_outline),
            title: const Text('Excluir de todos os meses'),
            onTap: () async {
              Navigator.pop(c);
              if (await confirmDialog(context, 'Excluir gasto', 'Excluir "${e.description}" de todos os meses?')) {
                s.deleteExpense(e.id);
              }
            },
          ),
        ],
      ),
    ),
  );
}

/// Editar o orçamento da categoria (todos os meses ou só o mês).
Future<void> editCategoryBudget(BuildContext context, AppState s, Category c, YearMonth ym) async {
  final ctrl = TextEditingController(text: moneyInput(c.budgetFor(ym)));
  var onlyThisMonth = false;
  final result = await showDialog<bool>(
    context: context,
    builder: (dc) => StatefulBuilder(
      builder: (dc, set) => AlertDialog(
        title: Text('Orçamento: ${c.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            MoneyField(controller: ctrl, label: 'Valor orçado por mês', autofocus: true),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: onlyThisMonth,
              onChanged: (v) => set(() => onlyThisMonth = v ?? false),
              title: Text('Só para ${ym.name}'),
              subtitle: const Text('Desmarcado: vale para todos os meses'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(dc, true), child: const Text('Salvar')),
        ],
      ),
    ),
  );
  if (result == true) {
    final v = parseMoney(ctrl.text) ?? 0;
    s.setCategoryBudget(c, v, onlyMonth: onlyThisMonth ? ym : null);
  }
}

// ---------------------------------------------------------------------------
// Receitas
// ---------------------------------------------------------------------------

class _IncomesView extends StatelessWidget {
  final MonthSummary month;
  final String query;
  const _IncomesView({required this.month, required this.query});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final ym = month.month;
    final incomes = s.data.incomes.where((i) => i.amountFor(ym) > 0).toList()..sort((a, b) => a.payDay.compareTo(b.payDay));
    final withdrawals = [
      for (final inv in s.data.investments)
        if ((inv.withdrawals[ym.key] ?? 0) > 0) (inv, inv.withdrawals[ym.key]!),
    ];
    final received = incomes.where((i) => i.receivedMonths.contains(ym.key)).fold(0.0, (a, i) => a + i.amountFor(ym));
    final pending = incomes.where((i) => !i.receivedMonths.contains(ym.key)).fold(0.0, (a, i) => a + i.amountFor(ym));
    final visibleIncomes = incomes.where((i) => _matches(query, i.description, i.amountFor(ym))).toList();
    final visibleWithdrawals = withdrawals.where((w) => _matches(query, 'Resgate ${w.$1.name}', w.$2)).toList();

    final summary = incomes.isEmpty
        ? 'Nenhuma receita neste mês.'
        : pending <= 0
        ? 'Tudo recebido: ${brl(received)}.'
        : received <= 0
        ? 'Falta receber ${brl(pending)}.'
        : 'Já caiu ${brl(received)}. Falta receber ${brl(pending)}.';

    final main = Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Receitas de ${_monthName(ym).toLowerCase()}', style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
            Text(summary, style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
            const SizedBox(height: 8),
            if (incomes.isEmpty && withdrawals.isEmpty)
              EmptyState(
                icon: Icons.payments_outlined,
                tint: incomeColor,
                title: 'Nenhuma receita em ${ym.name}',
                message: 'Cadastre o salário e outras entradas uma vez: as recorrentes se repetem todo mês '
                    'e entram no Livre para gastar e na projeção do Futuro.',
                action: FilledButton.icon(
                  onPressed: () => showFormSheet(context, const IncomeForm()),
                  icon: const Icon(Icons.add),
                  label: const Text('Cadastrar receita'),
                ),
              )
            else if (visibleIncomes.isEmpty && visibleWithdrawals.isEmpty)
              const EmptyState(icon: Icons.search_off, message: 'Nenhuma receita encontrada.')
            else
              LayoutBuilder(
                builder: (context, c) {
                  final wide = c.maxWidth >= 560;
                  final head = t.bodySmall?.copyWith(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w500);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (wide)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                          child: Row(
                            children: [
                              Expanded(flex: 34, child: Text('Receita', style: head)),
                              Expanded(flex: 20, child: Text('Cai na conta', style: head)),
                              Expanded(flex: 26, child: Text('Situação', style: head)),
                              Expanded(
                                flex: 20,
                                child: Text('Valor', style: head, textAlign: TextAlign.right),
                              ),
                            ],
                          ),
                        ),
                      for (final i in visibleIncomes) ...[
                        Divider(height: 1, color: scheme.outlineVariant.withValues(alpha: 0.5)),
                        _IncomeRow(income: i, month: ym, table: wide),
                      ],
                      for (final (inv, value) in visibleWithdrawals) ...[
                        Divider(height: 1, color: scheme.outlineVariant.withValues(alpha: 0.5)),
                        _WithdrawalRow(name: inv.name, value: value, table: wide),
                      ],
                    ],
                  );
                },
              ),
          ],
        ),
      ),
    );

    final next = [for (var k = 1; k <= 3; k++) s.calc.month(ym.add(k))];
    final aside = Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('O que vem por aí', style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(
              'Receitas e resgates que o app já conta para os próximos meses.',
              style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 4),
            for (var k = 0; k < next.length; k++) ...[
              if (k > 0) Divider(height: 1, color: scheme.outlineVariant.withValues(alpha: 0.5)),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    Expanded(child: Text(next[k].month.label)),
                    Text(brl(next[k].inflow), style: const TextStyle(fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );

    return LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth >= 860) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: main),
              const SizedBox(width: 12),
              SizedBox(width: 300, child: aside),
            ],
          );
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [main, const SizedBox(height: 12), aside]);
      },
    );
  }
}

class _IncomeRow extends StatelessWidget {
  final Income income;
  final YearMonth month;
  final bool table;
  const _IncomeRow({required this.income, required this.month, required this.table});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final i = income;
    final received = i.receivedMonths.contains(month.key);
    final detail = [
      i.recurring ? 'Todo mês${i.endMonth != null ? ' até ${i.endMonth!.shortLabel}' : ''}' : 'Só neste mês',
      if (i.overrides.containsKey(month.key)) 'valor ajustado neste mês',
    ].join(' · ');
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(i.description, style: const TextStyle(fontWeight: FontWeight.w500)),
        Text(detail, style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
      ],
    );
    final status = Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(received ? Icons.check_circle : Icons.schedule, size: 16, color: received ? incomeColor.ink(context) : investColor.ink(context)),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                received ? 'Recebido' : 'A receber',
                overflow: TextOverflow.ellipsis,
                style: t.bodyMedium?.copyWith(color: received ? incomeColor.ink(context) : investColor.ink(context), fontWeight: FontWeight.w500),
              ),
            ),
          ],
        ),
        SizedBox(
          height: 32,
          child: received
              ? TextButton(onPressed: () => s.toggleDue(i, month), child: const Text('Desfazer'))
              : OutlinedButton(onPressed: () => s.toggleDue(i, month), child: const Text('Já recebi')),
        ),
      ],
    );
    final amount = Text(
      '+${brl(i.amountFor(month))}',
      style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600, color: incomeColor.ink(context)),
    );
    final muted = t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant);

    return InkWell(
      onTap: () => _incomeActions(context, s, i, month),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: table ? 12 : 4, vertical: 10),
        child: table
            ? Row(
                children: [
                  Expanded(flex: 34, child: title),
                  Expanded(flex: 20, child: Text('Dia ${i.payDay}', style: muted)),
                  Expanded(flex: 26, child: status),
                  Expanded(
                    flex: 20,
                    child: Align(alignment: Alignment.centerRight, child: amount),
                  ),
                ],
              )
            : Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        title,
                        Text('Cai dia ${i.payDay}', style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                        const SizedBox(height: 4),
                        status,
                      ],
                    ),
                  ),
                  amount,
                ],
              ),
      ),
    );
  }
}

class _WithdrawalRow extends StatelessWidget {
  final String name;
  final double value;
  final bool table;
  const _WithdrawalRow({required this.name, required this.value, required this.table});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Resgate: $name', style: const TextStyle(fontWeight: FontWeight.w500)),
        Text('Sai do investimento e entra nas contas do mês', style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
      ],
    );
    final amount = Text(
      '+${brl(value)}',
      style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600, color: incomeColor.ink(context)),
    );
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: table ? 12 : 4, vertical: 10),
      child: table
          ? Row(
              children: [
                Expanded(flex: 34, child: title),
                Expanded(
                  flex: 20,
                  child: Text('No mês', style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
                ),
                const Expanded(flex: 26, child: SizedBox()),
                Expanded(
                  flex: 20,
                  child: Align(alignment: Alignment.centerRight, child: amount),
                ),
              ],
            )
          : Row(
              children: [
                Expanded(child: title),
                amount,
              ],
            ),
    );
  }
}

void _incomeActions(BuildContext context, AppState s, Income i, YearMonth ym) {
  showModalBottomSheet(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: const Text('Editar receita'),
            onTap: () {
              Navigator.pop(c);
              showFormSheet(context, IncomeForm(income: i));
            },
          ),
          if (i.recurring)
            ListTile(
              leading: const Icon(Icons.tune),
              title: Text('Alterar valor só em ${ym.name}'),
              onTap: () async {
                Navigator.pop(c);
                final v = await askMoney(context, 'Valor em ${ym.name}', initial: i.amountFor(ym));
                if (v != null) {
                  i.overrides[ym.key] = v;
                  s.upsertIncome(i);
                }
              },
            ),
        ],
      ),
    ),
  );
}
