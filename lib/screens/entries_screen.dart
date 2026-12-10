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

class _GroupTab extends StatelessWidget {
  final ExpenseGroup group;
  const _GroupTab({required this.group});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final ym = s.selectedMonth;
    final g = s.calc.group(ym, group);
    final color = group == ExpenseGroup.fixed ? brandColor : const Color(0xFF8E6BBF);

    final orphanSum = g.orphans.fold(0.0, (a, o) => a + o.amount);
    return _Constrained(children: [
      SectionCard(
        title: '${group.label} — ${ym.label}',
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
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              ListTile(
                leading: const Icon(Icons.help_outline, color: debtColor),
                title: Text('Sem categoria (${g.orphans.length})', style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: const Text('Toque em um lançamento para escolher a categoria'),
                trailing: Text(brl(orphanSum), style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
              for (final o in g.orphans) _OccurrenceTile(o: o),
            ]),
          ),
        ),
        const SizedBox(height: 10),
      ],
      for (final line in g.lines) ...[
        _CategoryCard(line: line, ym: ym),
        const SizedBox(height: 10),
      ],
    ]);
  }
}

class _CategoryCard extends StatelessWidget {
  final CategoryLine line;
  final YearMonth ym;
  const _CategoryCard({required this.line, required this.ym});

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
        initiallyExpanded: line.occurrences.isNotEmpty && line.occurrences.length <= 6,
        leading: CircleAvatar(radius: 16, backgroundColor: color.withValues(alpha: 0.15), child: Icon(Icons.label, size: 16, color: color)),
        title: Row(children: [
          Expanded(child: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600))),
          if (c.id == PurchasePlan.categoryId)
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
            : [for (final o in line.occurrences) _OccurrenceTile(o: o)],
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
  const _OccurrenceTile({required this.o});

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
    return ListTile(
      dense: true,
      leading: Icon(card != null ? Icons.credit_card : Icons.payments_outlined, color: card != null ? Color(card.color) : null),
      title: Text(e.description),
      subtitle: Text(parts.join(' · ')),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(brl(o.amount), style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
          if (o.isInstallment) Text('total ${brl(e.totalAmount)}', style: t.bodySmall),
          if (e.overrides.containsKey(o.month.key)) Text('ajustado', style: t.bodySmall?.copyWith(color: brandColor)),
        ]),
        if (e.group == ExpenseGroup.fixed)
          Checkbox(value: o.paid, onChanged: (_) => s.togglePaid(e, o.month)),
      ]),
      onTap: () => e.isUncategorized || !s.data.categories.any((c) => c.id == e.categoryId)
          ? showCategorizeDialog(context, e)
          : _actions(context, s),
      onLongPress: () => _actions(context, s),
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
