import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../logic/billing.dart';
import '../logic/finance.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/month.dart';
import '../widgets/common.dart';
import 'expense_form.dart';
import 'import_screen.dart';

class EntriesScreen extends StatefulWidget {
  const EntriesScreen({super.key});

  @override
  State<EntriesScreen> createState() => _EntriesScreenState();
}

class _EntriesScreenState extends State<EntriesScreen> with SingleTickerProviderStateMixin {
  late final _tabs = TabController(length: 3, vsync: this, initialIndex: 1)..addListener(() => setState(() {}));

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _add() {
    if (_tabs.index == 0) {
      showFormSheet(context, const IncomeForm());
    } else {
      showFormSheet(
        context,
        ExpenseForm(initialGroup: _tabs.index == 1 ? ExpenseGroup.fixed : ExpenseGroup.variable),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: _add,
        icon: const Icon(Icons.add),
        label: Text(_tabs.index == 0 ? 'Receita' : 'Gasto'),
      ),
      body: Column(children: [
        TabBar(controller: _tabs, tabs: const [
          Tab(text: 'Receitas'),
          Tab(text: 'Gastos Fixos'),
          Tab(text: 'Gastos Variáveis'),
        ]),
        Expanded(
          child: TabBarView(controller: _tabs, children: const [
            _IncomesTab(),
            _GroupTab(group: ExpenseGroup.fixed),
            _GroupTab(group: ExpenseGroup.variable),
          ]),
        ),
      ]),
    );
  }
}

class _Constrained extends StatelessWidget {
  final List<Widget> children;
  const _Constrained({required this.children});

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
            ),
          ),
        ],
      );
}

class _IncomesTab extends StatelessWidget {
  const _IncomesTab();

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final ym = s.selectedMonth;
    final items = s.data.incomes.where((i) => i.amountFor(ym) > 0).toList();
    final total = items.fold(0.0, (a, i) => a + i.amountFor(ym));
    return _Constrained(children: [
      StatTile(label: 'Total de receitas em ${ym.label}', value: total, color: incomeColor),
      const SizedBox(height: 12),
      if (items.isEmpty)
        const EmptyState(icon: Icons.payments_outlined, message: 'Nenhuma receita neste mês.\nToque em "+ Receita" para adicionar seu salário.')
      else
        Card(
          child: Column(children: [
            for (final i in items)
              ListTile(
                leading: const CircleAvatar(child: Icon(Icons.south_west, size: 18)),
                title: Text(i.description),
                subtitle: Text([
                  'Cai dia ${i.payDay}',
                  i.recurring ? 'Mensal${i.endMonth != null ? ' até ${i.endMonth!.shortLabel}' : ''}' : 'Pontual',
                  if (i.overrides.containsKey(ym.key)) 'valor ajustado neste mês',
                ].join(' · ')),
                trailing: Text(brl(i.amountFor(ym)), style: const TextStyle(color: incomeColor, fontWeight: FontWeight.w600)),
                onTap: () => _incomeActions(context, s, i, ym),
              ),
          ]),
        ),
    ]);
  }

  void _incomeActions(BuildContext context, AppState s, Income i, YearMonth ym) {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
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
              title: Text('Alterar valor só em ${ym.label}'),
              onTap: () async {
                Navigator.pop(c);
                final v = await askMoney(context, 'Valor em ${ym.label}', initial: i.amountFor(ym));
                if (v != null) {
                  i.overrides[ym.key] = v;
                  s.upsertIncome(i);
                }
              },
            ),
        ]),
      ),
    );
  }
}

/// Seleção de vários lançamentos (ids dos gastos) para excluir de uma vez.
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

class _GroupTab extends StatefulWidget {
  final ExpenseGroup group;
  const _GroupTab({required this.group});

  @override
  State<_GroupTab> createState() => _GroupTabState();
}

class _GroupTabState extends State<_GroupTab> {
  /// Null = fora do modo de seleção.
  Set<String>? _selected;

  void _set(Iterable<String> ids, bool on) => setState(() => on ? _selected!.addAll(ids) : _selected!.removeAll(ids));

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
    final g = s.calc.group(ym, widget.group);
    final color = widget.group == ExpenseGroup.fixed ? brandColor : const Color(0xFF8E6BBF);
    final all = [...g.orphans, for (final l in g.lines) ...l.occurrences];
    final allIds = all.map((o) => o.expense.id).toSet();
    // Lançamentos que saíram da tela (mês trocado, excluídos) deixam de contar.
    _selected?.retainAll(allIds);
    final sel = _selected == null ? null : _Selection(_selected!, _set);

    final orphanSum = g.orphans.fold(0.0, (a, o) => a + o.amount);
    final list = _Constrained(
      children: [
        SectionCard(
          title: '${widget.group.label} — ${ym.label}',
          trailing: sel == null && all.isNotEmpty
              ? TextButton.icon(
                  onPressed: () => setState(() => _selected = {}),
                  icon: const Icon(Icons.checklist, size: 18),
                  label: const Text('Selecionar'),
                )
              : null,
          child: BudgetBar(actual: g.actual, budget: g.budget, color: color),
        ),
        const SizedBox(height: 12),
        if (g.orphans.isNotEmpty) ...[
          Card(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: debtColor, width: 1.2),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ListTile(
                    leading: sel == null
                        ? const Icon(Icons.help_outline, color: debtColor)
                        : Checkbox(
                            tristate: true,
                            value: sel.stateOf(g.orphans.map((o) => o.expense.id)),
                            onChanged: (v) => sel.set(g.orphans.map((o) => o.expense.id), v == true),
                          ),
                    title: Text('Sem categoria (${g.orphans.length})', style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(
                      sel == null ? 'Toque em um lançamento para escolher a categoria' : 'Marque para selecionar todos',
                    ),
                    trailing: Text(brl(orphanSum), style: const TextStyle(fontWeight: FontWeight.w600)),
                  ),
                  for (final o in g.orphans) _OccurrenceTile(o: o, selection: sel),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
        for (final line in g.lines) ...[_CategoryCard(line: line, ym: ym, selection: sel), const SizedBox(height: 10)],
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
                Checkbox(tristate: true, value: sel.stateOf(allIds), onChanged: (v) => _set(allIds, v == true)),
                Expanded(
                  child: Text(
                    sel.ids.isEmpty
                        ? 'Selecione os lançamentos'
                        : '${sel.ids.length} selecionado(s) · ${brl(sum)} em ${ym.shortLabel}',
                    style: t.titleSmall,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: expenseColor),
                  onPressed: sel.ids.isEmpty ? null : () => _deleteSelected(s),
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const Text('Excluir'),
                ),
                const SizedBox(width: 8),
                TextButton(onPressed: () => setState(() => _selected = null), child: const Text('Cancelar')),
              ],
            ),
          ),
        ),
        Expanded(child: list),
      ],
    );
  }
}

class _CategoryCard extends StatelessWidget {
  final CategoryLine line;
  final YearMonth ym;
  final _Selection? selection;
  const _CategoryCard({required this.line, required this.ym, this.selection});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final c = line.category;
    final color = Color(c.color);
    final hasOverride = c.budgetOverrides.containsKey(ym.key);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        shape: const Border(),
        initiallyExpanded: line.occurrences.isNotEmpty && (selection != null || line.occurrences.length <= 6),
        // Ao entrar no modo de seleção a categoria abre, para dar para ver o que está marcado.
        key: PageStorageKey('cat-${c.id}-${selection != null}'),
        leading: CircleAvatar(radius: 16, backgroundColor: color.withValues(alpha: 0.15), child: Icon(Icons.label, size: 16, color: color)),
        title: Row(children: [
          Expanded(child: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600))),
          if (selection != null)
            if (line.occurrences.isEmpty)
              const SizedBox()
            else
              Tooltip(
                message: 'Selecionar todos de ${c.name}',
                child: Checkbox(
                  tristate: true,
                  value: selection!.stateOf(line.occurrences.map((o) => o.expense.id)),
                  onChanged: (v) => selection!.set(line.occurrences.map((o) => o.expense.id), v == true),
                ),
              )
          else if (c.id == PurchasePlan.categoryId)
            const Tooltip(
              message: 'O orçamento desta categoria vem da aba Planos: as parcelas que a caixinha não cobre.',
              child: Padding(padding: EdgeInsets.all(8), child: Icon(Icons.flag_outlined, size: 18)),
            )
          else
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Editar orçamento',
              icon: Icon(Icons.edit_note, size: 20, color: hasOverride ? brandColor : null),
              onPressed: () => _editBudget(context, s),
            ),
          if (selection == null)
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Adicionar gasto nesta categoria',
              icon: const Icon(Icons.add, size: 20),
              onPressed: () => showFormSheet(context, ExpenseForm(initialGroup: c.group, initialCategoryId: c.id)),
            ),
        ]),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: BudgetBar(actual: line.actual, budget: line.budget, color: color, compact: true),
        ),
        childrenPadding: const EdgeInsets.only(bottom: 8),
        children: line.occurrences.isEmpty
            ? [const Padding(padding: EdgeInsets.all(12), child: Text('Nenhum lançamento neste mês.'))]
            : [for (final o in line.occurrences) _OccurrenceTile(o: o, selection: selection)],
      ),
    );
  }

  Future<void> _editBudget(BuildContext context, AppState s) async {
    final c = line.category;
    final ctrl = TextEditingController(text: moneyInput(c.budgetFor(ym)));
    var onlyThisMonth = false;
    final result = await showDialog<bool>(
      context: context,
      builder: (dc) => StatefulBuilder(
        builder: (dc, set) => AlertDialog(
          title: Text('Orçamento: ${c.name}'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            MoneyField(controller: ctrl, label: 'Valor orçado por mês', autofocus: true),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: onlyThisMonth,
              onChanged: (v) => set(() => onlyThisMonth = v ?? false),
              title: Text('Só para ${ym.label}'),
              subtitle: const Text('Desmarcado: vale para todos os meses'),
            ),
          ]),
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
}

class _OccurrenceTile extends StatelessWidget {
  final Occurrence o;
  final _Selection? selection;
  const _OccurrenceTile({required this.o, this.selection});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final e = o.expense;
    final card = s.calc.cardOf(e);
    final parts = <String>[
      if (o.isInstallment) 'Parcela ${o.installmentLabel}${o.remainingAfter > 0 ? ' · faltam ${o.remainingAfter}' : ' · última!'}',
      if (e.recurring) 'Mensal',
      if (!e.recurring && e.installments == 1) 'À vista',
      card != null ? '${card.name} (fatura vence dia ${card.dueDay})' : 'Débito/Pix',
      if (card == null && (e.group == ExpenseGroup.fixed || o.isInstallment)) 'vence dia ${e.date.day}',
      if (card != null) 'compra ${dateBr(e.date)}',
    ];
    final t = Theme.of(context).textTheme;
    final sel = selection;
    final checked = sel?.ids.contains(e.id) ?? false;
    return ListTile(
      dense: true,
      selected: checked,
      leading: sel != null
          ? Checkbox(value: checked, onChanged: (v) => sel.set([e.id], v ?? false))
          : Icon(card != null ? Icons.credit_card : Icons.payments_outlined, color: card != null ? Color(card.color) : null),
      title: Text(e.description),
      subtitle: Text(parts.join(' · ')),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(brl(o.amount), style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
          if (o.isInstallment) Text('total ${brl(e.totalAmount)}', style: t.bodySmall),
          if (e.overrides.containsKey(o.month.key)) Text('ajustado', style: t.bodySmall?.copyWith(color: brandColor)),
        ]),
        if (e.group == ExpenseGroup.fixed && sel == null)
          Checkbox(value: o.paid, onChanged: (_) => s.togglePaid(e, o.month)),
      ]),
      onTap: sel != null
          ? () => sel.set([e.id], !checked)
          : () => e.isUncategorized || !s.data.categories.any((c) => c.id == e.categoryId)
              ? showCategorizeDialog(context, e)
              : _actions(context, s),
      onLongPress: sel != null ? null : () => _actions(context, s),
    );
  }

  void _actions(BuildContext context, AppState s) {
    final e = o.expense;
    final ym = o.month;
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text(e.description, style: const TextStyle(fontWeight: FontWeight.w600))),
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
            title: Text('Alterar valor só em ${ym.label}'),
            onTap: () async {
              Navigator.pop(c);
              final v = await askMoney(context, 'Valor em ${ym.label}', initial: o.amount);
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
              title: Text('Encerrar a partir de ${ym.label}'),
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
        ]),
      ),
    );
  }
}
