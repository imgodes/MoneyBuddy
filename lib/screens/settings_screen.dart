import 'dart:io' show FileSystemException;
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../data/backup.dart';
import '../logic/billing.dart';
import '../logic/plans.dart';
import '../models/models.dart';
import '../services/update_service.dart';
import '../widgets/update_actions.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/month.dart';
import '../widgets/common.dart';
import 'onboarding_screen.dart' show leaveExample;

/// Configurações: categorias e orçamento, cartões, aparência e dados.
class SettingsScreen extends StatefulWidget {
  /// Seção que abre visível: 0 categorias e orçamento, 1 cartões, 2 aparência e dados.
  final int initialSection;
  const SettingsScreen({super.key, this.initialSection = 0});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _keys = [GlobalKey(), GlobalKey(), GlobalKey()];
  int _current = 0;

  static const _sections = [
    (Icons.category_outlined, 'Categorias e orçamento'),
    (Icons.credit_card_outlined, 'Cartões'),
    (Icons.tune, 'Aparência e dados'),
  ];

  @override
  void initState() {
    super.initState();
    if (widget.initialSection > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _goTo(widget.initialSection);
      });
    }
  }

  void _goTo(int i) {
    setState(() => _current = i);
    final ctx = _keys[i].currentContext;
    if (ctx != null) Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _CategoriesSection(key: _keys[0]),
        const SizedBox(height: 12),
        _CardsSection(key: _keys[1]),
        const SizedBox(height: 12),
        _GeneralSection(key: _keys[2]),
      ],
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Configurações')),
      body: LayoutBuilder(
        builder: (context, c) {
          final wide = c.maxWidth >= 900;
          final subtitle = Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text('Categorias, orçamento, cartões, aparência e backup.', style: TextStyle(color: scheme.onSurfaceVariant)),
          );
          if (!wide) {
            return ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 32), children: [subtitle, content]);
          }
          final nav = Card(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (i, (icon, label)) in _sections.indexed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Material(
                        color: _current == i ? scheme.secondaryContainer : Colors.transparent,
                        shape: const StadiumBorder(),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => _goTo(i),
                          child: SizedBox(
                            height: 44,
                            child: Row(
                              children: [
                                const SizedBox(width: 12),
                                Icon(icon, size: 22, color: _current == i ? scheme.onSecondaryContainer : null),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    label,
                                    overflow: TextOverflow.ellipsis,
                                    style: t.bodyMedium?.copyWith(
                                      fontWeight: _current == i ? FontWeight.w600 : FontWeight.w500,
                                      color: _current == i ? scheme.onSecondaryContainer : null,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1200),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    subtitle,
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(width: 240, child: nav),
                          const SizedBox(width: 12),
                          Expanded(
                            child: SingleChildScrollView(padding: const EdgeInsets.only(bottom: 32), child: content),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Cartão de uma seção, com título, texto e ação à direita.
class _Section extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final List<Widget> children;
  const _Section({required this.title, this.subtitle, this.trailing, required this.children});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.start,
              spacing: 12,
              runSpacing: 8,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                    if (subtitle != null)
                      Text(subtitle!, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                  ],
                ),
                ?trailing,
              ],
            ),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _CategoriesSection extends StatelessWidget {
  const _CategoriesSection({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final ym = YearMonth.now();
    final planLoad = s.calc.planLoad(ym);
    double budgetOf(Category c) => c.id == PurchasePlan.categoryId ? planLoad : c.monthlyBudget;
    final total = s.data.categories.fold(0.0, (a, c) => a + budgetOf(c));
    final income = s.calc.income(ym);
    final left = income - total;

    return _Section(
      title: 'Categorias e orçamento',
      subtitle: 'O valor salva ao sair do campo ou com Enter. Arraste para reordenar.',
      trailing: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text('${brl(total)} por mês', style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
          if (income > 0)
            Text(
              left >= 0 ? 'Deixa ${brl(left)} da renda para dívidas e investimentos' : 'Passa a renda em ${brl(-left)}',
              style: t.bodySmall?.copyWith(
                color: left >= 0 ? scheme.onSurfaceVariant : expenseColor.ink(context),
                fontWeight: FontWeight.w500,
              ),
            ),
        ],
      ),
      children: [
        for (final g in ExpenseGroup.values) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 4),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6))),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      text: g.label,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                      children: [
                        TextSpan(
                          text:
                              ' · ${brl(s.data.categories.where((c) => c.group == g).fold(0.0, (a, c) => a + budgetOf(c)))}/mês',
                          style: TextStyle(fontWeight: FontWeight.w400, color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => showFormSheet(context, CategoryForm(group: g)),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Nova categoria'),
                ),
              ],
            ),
          ),
          ReorderableListView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            onReorderItem: (o, n) => s.reorderCategories(g, o, n),
            children: [
              for (final (i, c) in s.data.categories.where((c) => c.group == g).indexed)
                _CategoryRow(key: ValueKey(c.id), category: c, index: i, planLoad: planLoad, now: ym),
            ],
          ),
        ],
      ],
    );
  }
}

class _CategoryRow extends StatelessWidget {
  final Category category;
  final int index;
  final double planLoad;
  final YearMonth now;
  const _CategoryRow({super.key, required this.category, required this.index, required this.planLoad, required this.now});

  @override
  Widget build(BuildContext context) {
    final c = category;
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final fromPlans = c.id == PurchasePlan.categoryId;
    final own = c.budgetOverrides.keys.where((k) => k.compareTo(now.key) >= 0).length;
    final note = fromPlans
        ? ' · vem dos seus planos'
        : own > 0
        ? ' · valor próprio em $own ${own == 1 ? 'mês' : 'meses'}'
        : '';
    return Container(
      constraints: const BoxConstraints(minHeight: 56),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6))),
      ),
      child: Row(
        children: [
          ReorderableDragStartListener(
            index: index,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Icon(Icons.drag_indicator, color: scheme.outline, semanticLabel: 'Arrastar ${c.name}'),
            ),
          ),
          const SizedBox(width: 8),
          Icon(Icons.circle, size: 12, color: Color(c.color)),
          const SizedBox(width: 10),
          Expanded(
            child: Text.rich(
              TextSpan(
                text: c.name,
                style: const TextStyle(fontWeight: FontWeight.w500),
                children: [
                  if (note.isNotEmpty)
                    TextSpan(
                      text: note,
                      style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w400),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 150,
            child: fromPlans
                ? Text(
                    brl(planLoad),
                    textAlign: TextAlign.end,
                    style: const TextStyle(fontWeight: FontWeight.w500),
                  )
                : _BudgetField(category: c),
          ),
          IconButton(
            tooltip: 'Editar nome e cor de ${c.name}',
            onPressed: () => showFormSheet(context, CategoryForm(group: c.group, category: c)),
            icon: const Icon(Icons.edit_outlined, size: 20),
          ),
        ],
      ),
    );
  }
}

/// Orçamento mensal padrão, editado na própria lista. Salva ao sair do campo ou com Enter.
class _BudgetField extends StatefulWidget {
  final Category category;
  const _BudgetField({required this.category});

  @override
  State<_BudgetField> createState() => _BudgetFieldState();
}

class _BudgetFieldState extends State<_BudgetField> {
  late final _ctrl = TextEditingController(text: moneyInput(widget.category.monthlyBudget));
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _save();
    });
  }

  @override
  void didUpdateWidget(covariant _BudgetField old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus && !_invalid) _ctrl.text = moneyInput(widget.category.monthlyBudget);
  }

  /// Valor que não dá para entender: fica no campo, com o aviso, até a pessoa corrigir.
  bool _invalid = false;

  void _save() {
    if (!mounted) return;
    final c = widget.category;
    final v = _ctrl.text.trim().isEmpty ? 0.0 : parseMoney(_ctrl.text);
    if (v == null || v < 0) {
      setState(() => _invalid = true);
      return;
    }
    setState(() => _invalid = false);
    _ctrl.text = moneyInput(v);
    final before = c.monthlyBudget;
    if ((v - before).abs() < 0.005) return;
    final s = context.read<AppState>();
    s.setDefaultBudget(c, v);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Orçamento de ${c.name} salvo: ${brl(v)} por mês'),
          persist: false,
          action: SnackBarAction(label: 'Desfazer', onPressed: () => s.setDefaultBudget(c, before)),
        ),
      );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _ctrl,
    focusNode: _focus,
    textAlign: TextAlign.end,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    onChanged: (_) {
      if (_invalid) setState(() => _invalid = false);
    },
    onSubmitted: (_) => _focus.unfocus(),
    decoration: InputDecoration(
      prefixText: 'R\$ ',
      hintText: '0,00',
      errorText: _invalid ? 'Não salvo: digite só números' : null,
      errorMaxLines: 2,
      semanticCounterText: 'Orçamento de ${widget.category.name}',
    ),
  );
}

class CategoryForm extends StatefulWidget {
  final ExpenseGroup group;
  final Category? category;
  const CategoryForm({super.key, required this.group, this.category});

  @override
  State<CategoryForm> createState() => _CategoryFormState();
}

class _CategoryFormState extends State<CategoryForm> {
  final _key = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.category?.name ?? '');
  late final _budget = TextEditingController(text: moneyInput(widget.category?.monthlyBudget ?? 0));
  late ExpenseGroup _group = widget.category?.group ?? widget.group;
  late int _color = widget.category?.color ??
      categoryPalette[context.read<AppState>().data.categories.length % categoryPalette.length];

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final c = widget.category;
    final used = c == null ? 0 : s.data.expenses.where((e) => e.categoryId == c.id).length;
    return FormScaffold(
      title: c == null ? 'Nova categoria' : 'Editar categoria',
      formKey: _key,
      onDelete: c == null || (c.id == PurchasePlan.categoryId && s.data.plans.isNotEmpty)
          ? null
          : () async {
              final nav = Navigator.of(context);
              final msg = used > 0
                  ? 'Existem $used lançamento(s) nesta categoria. Eles aparecerão como "Sem categoria".'
                  : 'Excluir a categoria "${c.name}"?';
              if (await confirmDialog(context, 'Excluir categoria', msg)) {
                s.deleteCategory(c.id);
                nav.pop();
              }
            },
      onSave: () {
        if (!_key.currentState!.validate()) return;
        final cat = Category(
          id: c?.id ?? newId(),
          name: _name.text.trim(),
          group: _group,
          color: _color,
          monthlyBudget: parseMoney(_budget.text) ?? 0,
          budgetOverrides: c?.budgetOverrides,
        );
        if (c != null && c.group != _group) {
          for (final e in s.data.expenses.where((e) => e.categoryId == c.id)) {
            e.group = _group;
          }
        }
        s.upsertCategory(cat);
        Navigator.pop(context, cat);
      },
      children: [
        TextFormField(
          controller: _name,
          autofocus: c == null,
          decoration: const InputDecoration(labelText: 'Nome'),
          validator: (v) => (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
        ),
        SegmentedButton<ExpenseGroup>(
          segments: const [
            ButtonSegment(value: ExpenseGroup.fixed, label: Text('Fixo')),
            ButtonSegment(value: ExpenseGroup.variable, label: Text('Variável')),
          ],
          selected: {_group},
          onSelectionChanged: (v) => setState(() => _group = v.first),
        ),
        MoneyField(controller: _budget, label: 'Orçamento mensal padrão', required: false),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final col in categoryPalette)
            InkWell(
              onTap: () => setState(() => _color = col),
              customBorder: const CircleBorder(),
              child: CircleAvatar(
                radius: 16,
                backgroundColor: Color(col),
                child: _color == col ? const Icon(Icons.check, color: Colors.white, size: 18) : null,
              ),
            ),
        ]),
      ],
    );
  }
}

class _CardsSection extends StatelessWidget {
  const _CardsSection({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final invoices = s.calc.cardInvoices(YearMonth.now());
    return _Section(
      title: 'Cartões',
      subtitle: 'Compras no cartão entram no mês do vencimento da fatura.',
      trailing: TextButton.icon(
        onPressed: () => showFormSheet(context, const CardForm()),
        icon: const Icon(Icons.add, size: 18),
        label: const Text('Novo cartão'),
      ),
      children: [
        const SizedBox(height: 12),
        if (s.data.cards.isEmpty)
          const EmptyState(icon: Icons.credit_card_off_outlined, message: 'Nenhum cartão cadastrado.')
        else
          LayoutBuilder(
            builder: (context, c) {
              final cols = math.max(1, ((c.maxWidth + 12) / 312).floor());
              final w = (c.maxWidth - 12 * (cols - 1)) / cols;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final card in s.data.cards)
                    SizedBox(
                      width: w,
                      child: _CardTile(card: card, spent: invoices[card] ?? 0),
                    ),
                ],
              );
            },
          ),
      ],
    );
  }
}

class _CardTile extends StatelessWidget {
  final CreditCard card;

  /// Fatura do mês atual.
  final double spent;
  const _CardTile({required this.card, required this.spent});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final c = card;
    final early = c.payDay != null && c.payDay != c.dueDay;
    final month = DateFormat('MMMM', 'pt_BR').format(DateTime.now());
    Widget box(String label, String value) => Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(8)),
        child: Column(
          children: [
            Text(label, style: t.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      ),
    );
    final notes = [
      if (c.spendLimit != null)
        'A fatura de $month usou ${brl(spent)} desse limite.'
      else
        'Compras a partir do dia ${c.closingDay} vão para a fatura seguinte.',
      if (early && c.spendLimit != null) 'Você paga no dia ${c.payDay}${c.paysMonthBefore ? ' do mês anterior' : ''}.',
    ];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.credit_card, color: Color(c.color)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  c.name,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              TextButton(
                onPressed: () => showFormSheet(context, CardForm(card: c)),
                child: Text('Editar', semanticsLabel: 'Editar ${c.name}'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              box('Fecha', 'dia ${c.closingDay}'),
              const SizedBox(width: 8),
              box('Vence', 'dia ${c.dueDay}'),
              const SizedBox(width: 8),
              if (c.spendLimit != null)
                box('Limite de gasto', brl(c.spendLimit!))
              else
                box('Você paga', early ? 'dia ${c.payDay}${c.paysMonthBefore ? ' (antes)' : ''}' : 'no vencimento'),
            ],
          ),
          const SizedBox(height: 10),
          for (final n in notes) Text(n, style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}
class CardForm extends StatefulWidget {
  final CreditCard? card;
  const CardForm({super.key, this.card});

  @override
  State<CardForm> createState() => _CardFormState();
}

class _CardFormState extends State<CardForm> {
  final _key = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.card?.name ?? '');
  late final _due = TextEditingController(text: widget.card == null ? '' : '${widget.card!.dueDay}');
  late final _closing = TextEditingController(text: widget.card == null ? '' : '${widget.card!.closingDay}');
  late final _pay = TextEditingController(text: widget.card?.payDay == null ? '' : '${widget.card!.payDay}');
  late final _limit = TextEditingController(text: moneyInput(widget.card?.spendLimit ?? 0));
  late int _color = widget.card?.color ?? 0xFF820AD1;
  bool _closingTouched = false;

  static const _cardColors = [0xFF820AD1, 0xFFEC7000, 0xFFCC092F, 0xFF005CA9, 0xFF1A1A1A, 0xFF00A868, 0xFFFF7A00, 0xFF5C6BC0];

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final c = widget.card;
    final due = int.tryParse(_due.text);
    final closing = int.tryParse(_closing.text);
    String? example;
    if (due != null && closing != null && due >= 1 && due <= 31 && closing >= 1 && closing <= 31) {
      final tmp = CreditCard(id: '', name: '', closingDay: closing, dueDay: due, color: 0);
      final now = DateTime.now();
      final before = DateTime(now.year, now.month, (closing - 1).clamp(1, 28));
      final after = DateTime(now.year, now.month, closing.clamp(1, 28));
      final pay = int.tryParse(_pay.text);
      if (pay != null && pay >= 1 && pay <= 31 && payDayProblem(closingDay: closing, dueDay: due, payDay: pay) == null) {
        tmp.payDay = pay;
      }
      example = 'Ex.: compra em ${dateBr(before)} → paga em ${chargeMonth(before, tmp).label}; '
          'compra em ${dateBr(after)} → paga em ${chargeMonth(after, tmp).label}.';
      if (tmp.paysMonthBefore) {
        final ym = chargeMonth(before, tmp);
        example += '\nA fatura que vence em ${dateBr(dueDateFor(ym, tmp))} é paga em ${dateBr(payDateFor(ym, tmp))} '
            'e entra nas contas de ${ym.name}.';
      }
    }
    return FormScaffold(
      title: c == null ? 'Novo cartão' : 'Editar cartão',
      formKey: _key,
      onDelete: c == null
          ? null
          : () async {
              final nav = Navigator.of(context);
              if (await confirmDialog(context, 'Excluir cartão', 'Os gastos deste cartão passarão a contar como débito/pix. Continuar?')) {
                s.deleteCard(c.id);
                nav.pop();
              }
            },
      onSave: () {
        if (!_key.currentState!.validate()) return;
        s.upsertCard(CreditCard(
          id: c?.id ?? newId(),
          name: _name.text.trim(),
          dueDay: int.parse(_due.text),
          closingDay: int.parse(_closing.text),
          payDay: _pay.text.trim().isEmpty ? null : int.parse(_pay.text),
          spendLimit: switch (parseMoney(_limit.text)) { final v? when v > 0 => v, _ => null },
          color: _color,
          paidMonths: c?.paidMonths,
        ));
        Navigator.pop(context);
      },
      children: [
        TextFormField(
          controller: _name,
          decoration: const InputDecoration(labelText: 'Nome', hintText: 'Nubank, Itaú Visa...'),
          validator: (v) => (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
        ),
        IntField(
          controller: _due,
          label: 'Dia de vencimento',
          min: 1,
          max: 31,
          onChanged: (v) => setState(() {
            final d = int.tryParse(v);
            if (!_closingTouched && c == null && d != null && d >= 1 && d <= 31) _closing.text = '${defaultClosingDay(d)}';
          }),
        ),
        IntField(
          controller: _closing,
          label: 'Dia de fechamento',
          min: 1,
          max: 31,
          helper: 'Normalmente ~7 dias antes do vencimento (veja na fatura: "melhor dia de compra")',
          onChanged: (_) => setState(() => _closingTouched = true),
        ),
        TextFormField(
          controller: _pay,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(
            labelText: 'Dia em que você paga (opcional)',
            hintText: 'Deixe vazio se paga no vencimento',
            helperText: 'Paga antes de vencer? Ex.: vence dia 2 e você paga dia 25, quando recebe:\n'
                'a fatura sai das contas do mês do pagamento, não do mês do vencimento.',
            helperMaxLines: 3,
          ),
          onChanged: (_) => setState(() {}),
          validator: (v) {
            final t = v?.trim() ?? '';
            if (t.isEmpty) return null;
            final p = int.tryParse(t);
            if (p == null || p < 1 || p > 31) return 'Entre 1 e 31';
            final due = int.tryParse(_due.text), closing = int.tryParse(_closing.text);
            if (due == null || closing == null) return null;
            return payDayProblem(closingDay: closing, dueDay: due, payDay: p);
          },
        ),
        if (example != null) Text(example, style: Theme.of(context).textTheme.bodySmall),
        MoneyField(
          controller: _limit,
          label: 'Limite de gasto por fatura (opcional)',
          required: false,
          helper: 'Opcional. Quanto você quer gastar no máximo neste cartão por mês — não é o limite do banco.\n'
              'A tela Início compara a fatura com esse valor. Deixe vazio para não acompanhar.',
        ),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final col in _cardColors)
            InkWell(
              onTap: () => setState(() => _color = col),
              customBorder: const CircleBorder(),
              child: CircleAvatar(
                radius: 16,
                backgroundColor: Color(col),
                child: _color == col ? const Icon(Icons.check, color: Colors.white, size: 18) : null,
              ),
            ),
        ]),
      ],
    );
  }
}

/// Uma linha de "Aparência e dados": título e explicação à esquerda, controles à direita.
class _SettingRow extends StatelessWidget {
  final String title;
  final Widget? subtitle;
  final List<Widget> actions;
  final bool last;
  const _SettingRow({required this.title, this.subtitle, required this.actions, this.last = false});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(minHeight: 64),
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: last ? null : Border(bottom: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6))),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 8,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 200, maxWidth: 420),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w500)),
                if (subtitle != null)
                  DefaultTextStyle.merge(
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    child: subtitle!,
                  ),
              ],
            ),
          ),
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: actions),
        ],
      ),
    );
  }
}

class _GeneralSection extends StatelessWidget {
  const _GeneralSection({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final u = context.watch<UpdateService>();
    final st = s.data.settings;
    final last = st.lastBackup;
    final (String status, Color? statusColor) = switch (u.status) {
      UpdateStatus.idle => ('Ainda não verificado nesta sessão.', null),
      UpdateStatus.checking => ('Verificando...', null),
      UpdateStatus.upToDate => ('Você está na versão mais recente.', incomeColor),
      UpdateStatus.available => ('Versão ${u.latest!.version} disponível!', investColor),
      UpdateStatus.error => ('Não foi possível verificar: ${u.error}', expenseColor),
    };

    return _Section(
      title: 'Aparência e dados',
      children: [
        const SizedBox(height: 8),
        _SettingRow(
          title: 'Tema',
          subtitle: const Text('"Sistema" segue o claro ou escuro do computador'),
          actions: [
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 'system', label: Text('Sistema')),
                ButtonSegment(value: 'light', label: Text('Claro')),
                ButtonSegment(value: 'dark', label: Text('Escuro')),
              ],
              selected: {st.themeMode},
              onSelectionChanged: (v) => s.updateSettings(themeMode: v.first),
            ),
          ],
        ),
        _SettingRow(
          title: 'Primeiros passos',
          subtitle: Text(
            st.firstStepsDone || st.firstStepsHidden
                ? 'A lista do Início que ensina a montar o seu mês está fechada'
                : 'A lista do Início que ensina a montar o seu mês está aberta',
          ),
          actions: [
            OutlinedButton(
              onPressed: st.firstStepsDone || st.firstStepsHidden
                  ? () {
                      s.updateFirstSteps(done: false, hidden: false);
                      ScaffoldMessenger.of(context)
                          .showSnackBar(const SnackBar(content: Text('Primeiros passos de volta no Início')));
                    }
                  : null,
              child: const Text('Mostrar no Início'),
            ),
          ],
        ),
        _SettingRow(
          title: 'Balões de ajuda',
          subtitle: const Text('Explicam cada tela na primeira visita. "Como usar esta tela" abre de novo a qualquer hora.'),
          actions: [
            Switch(value: !st.tipsOff, onChanged: (v) => s.updateFirstSteps(tipsOff: !v)),
            TextButton(
              onPressed: () {
                s.resetTours();
                ScaffoldMessenger.of(context)
                    .showSnackBar(const SnackBar(content: Text('Os balões aparecem de novo na próxima visita a cada tela')));
              },
              child: const Text('Mostrar de novo em todas as telas'),
            ),
          ],
        ),
        _SettingRow(
          title: 'Inflação estimada',
          subtitle: const Text('Usada para mostrar valores em dinheiro de hoje'),
          actions: [
            OutlinedButton(
              onPressed: () async {
                final v = await askPercent(context, 'Inflação anual', initial: st.inflationRate, max: 50);
                if (v != null) s.updateSettings(inflationRate: v);
              },
              child: Text('${percentInput(st.inflationRate)}% ao ano'),
            ),
          ],
        ),
        _SettingRow(
          title: 'Backup',
          subtitle: Text(
            '${last == null ? 'Nenhum backup feito ainda' : 'Último backup: ${dateLong(last)}'}. '
            'Os dados ficam só neste computador: salve um arquivo e guarde em outro lugar também.',
          ),
          actions: [
            TextButton(
              onPressed: () async {
                final now = DateTime.now();
                await Clipboard.setData(ClipboardData(text: s.exportJson(at: now)));
                s.updateSettings(lastBackup: now);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      duration: Duration(seconds: 8),
                      persist: false,
                      content: Text(
                        'Texto copiado. Ele tem todos os seus dados e some ao copiar outra coisa: '
                        'cole num arquivo seu agora.',
                      ),
                    ),
                  );
                }
              },
              child: const Text('Copiar como texto'),
            ),
            OutlinedButton.icon(
              onPressed: () => restoreBackup(context, s),
              icon: const Icon(Icons.restore, size: 18),
              label: const Text('Restaurar backup'),
            ),
            FilledButton.icon(
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                try {
                  final path = await saveBackupFile(s);
                  if (path == null) return;
                  messenger.showSnackBar(SnackBar(content: Text('Backup salvo em $path')));
                } on FileSystemException {
                  messenger.showSnackBar(
                    const SnackBar(content: Text('Não foi possível gravar nesse lugar. Escolha outra pasta.')),
                  );
                }
              },
              icon: const Icon(Icons.save_alt, size: 18),
              label: const Text('Salvar backup'),
            ),
          ],
        ),
        _SettingRow(
          title: 'MoneyBuddy ${u.currentVersion}',
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                status,
                style: TextStyle(color: statusColor?.ink(context), fontWeight: statusColor == null ? null : FontWeight.w500),
              ),
              if (u.phase != InstallPhase.none) Text(installPhaseText(u)),
              if (u.status == UpdateStatus.available && !u.canSelfUpdate && u.selfUpdate.reason != null)
                Text('Atualização automática indisponível: ${u.selfUpdate.reason}'),
            ],
          ),
          actions: [
            if (u.status == UpdateStatus.available && u.canSelfUpdate)
              FilledButton.icon(
                onPressed: u.installing ? null : () => startSelfUpdate(context),
                icon: const Icon(Icons.system_update_alt, size: 18),
                label: Text('Atualizar para ${u.latest!.version}'),
              )
            else if (u.status == UpdateStatus.available)
              FilledButton.icon(
                onPressed: u.openDownload,
                icon: const Icon(Icons.download, size: 18),
                label: Text('Baixar ${u.latest!.version}'),
              ),
            OutlinedButton(
              onPressed: u.status == UpdateStatus.checking ? null : () => u.check(),
              child: const Text('Procurar atualização'),
            ),
            TextButton(onPressed: u.openReleasePage, child: const Text('Ver todas as versões')),
          ],
        ),
        _SettingRow(
          title: 'Procurar atualizações automaticamente',
          subtitle: const Text('Ao abrir o app'),
          actions: [Switch(value: u.autoCheck, onChanged: u.setAutoCheck)],
        ),
        if (s.data.settings.exampleData)
          _SettingRow(
            title: 'Dados de exemplo',
            subtitle: const Text('Tudo o que está no app agora é fictício.'),
            actions: [OutlinedButton(onPressed: () => leaveExample(context), child: const Text('Começar com meus dados'))],
          ),
        _SettingRow(
          title: 'Apagar todos os dados',
          subtitle: const Text('Não pode ser desfeito. Salve um backup antes.'),
          last: true,
          actions: [
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: expenseColor.ink(context)),
              onPressed: () async {
                if (await confirmDialog(
                  context,
                  'Apagar tudo',
                  'Isso apaga TODOS os dados e não pode ser desfeito. Salve um backup antes.',
                  confirm: 'Apagar tudo',
                )) {
                  // Volta ao assistente inicial, que fica embaixo desta tela.
                  if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
                  s.resetAll();
                }
              },
              icon: const Icon(Icons.delete_forever_outlined, size: 18),
              label: const Text('Apagar tudo'),
            ),
          ],
        ),
      ],
    );
  }
}

/// Escolhe um backup (arquivo ou texto colado), mostra o que ele tem e só então substitui os dados.
Future<void> restoreBackup(BuildContext context, AppState s) async {
  final messenger = ScaffoldMessenger.of(context);
  final backup = await showDialog<Backup>(context: context, builder: (_) => _RestoreDialog(state: s));
  if (backup == null) return;
  final undo = s.importJson(backup.raw);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: const Text('Backup restaurado'),
        duration: const Duration(seconds: 10),
        persist: false,
        action: SnackBarAction(
          label: 'Desfazer',
          onPressed: () {
            if (!undo()) {
              messenger.showSnackBar(
                const SnackBar(content: Text('Não deu para desfazer: os dados mudaram depois da restauração.')),
              );
            }
          },
        ),
      ),
    );
}

class _RestoreDialog extends StatefulWidget {
  final AppState state;
  const _RestoreDialog({required this.state});

  @override
  State<_RestoreDialog> createState() => _RestoreDialogState();
}

class _RestoreDialogState extends State<_RestoreDialog> {
  final _text = TextEditingController();
  bool _paste = false;
  String? _error;
  Backup? _backup;
  late final bool _hasData = hasOwnData(widget.state.data) && !widget.state.data.settings.exampleData;
  late bool _keepCopy = _hasData;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  /// Em erro, o texto colado continua no campo.
  Future<void> _read(Future<Backup?> Function() read) async {
    try {
      final b = await read();
      if (!mounted) return;
      setState(() {
        _error = null;
        _backup = b ?? _backup;
      });
    } on FormatException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _restore() async {
    if (_keepCopy) {
      try {
        if (await saveBackupFile(widget.state, prefix: 'moneybuddy-antes-de-restaurar') == null) return;
      } on FileSystemException {
        if (mounted) setState(() => _error = 'Não foi possível gravar a cópia nesse lugar. Nada foi restaurado.');
        return;
      }
    }
    if (mounted) Navigator.pop(context, _backup);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final b = _backup;
    final date = b?.date;
    return AlertDialog(
      title: Text(b == null ? 'Restaurar backup' : 'Conferir antes de restaurar'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (b == null) ...[
                const Text('Escolha o arquivo salvo pelo MoneyBuddy. Você confere o que ele tem antes de trocar os dados.'),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () => _read(openBackupFile),
                  icon: const Icon(Icons.folder_open, size: 18),
                  label: const Text('Escolher arquivo'),
                ),
                const SizedBox(height: 8),
                if (!_paste)
                  TextButton(onPressed: () => setState(() => _paste = true), child: const Text('Colar o texto de um backup'))
                else ...[
                  const SizedBox(height: 8),
                  TextField(
                    controller: _text,
                    maxLines: 7,
                    decoration: const InputDecoration(labelText: 'Texto do backup', alignLabelWithHint: true),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: OutlinedButton(
                      onPressed: () => _read(() async => Backup.parse(_text.text)),
                      child: const Text('Conferir texto'),
                    ),
                  ),
                ],
              ] else ...[
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: scheme.secondaryContainer.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        date == null
                            ? 'Backup sem data'
                            : 'Backup de ${dateLong(date)}, ${DateFormat('HH:mm').format(date)}',
                        style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 4),
                      Text(b.contents.isEmpty ? 'Sem nenhum lançamento.' : b.contents.join(' · ')),
                    ],
                  ),
                ),
                if (_hasData) ...[
                  const SizedBox(height: 14),
                  Text(
                    'Substitui tudo o que está no app agora: ${Backup.contentsOf(widget.state.data).join(' · ')}.',
                    style: TextStyle(color: expenseColor.ink(context), fontWeight: FontWeight.w500),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: _keepCopy,
                    onChanged: (v) => setState(() => _keepCopy = v ?? false),
                    title: const Text('Salvar antes uma cópia dos dados atuais'),
                  ),
                ],
              ],
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(_error!, style: TextStyle(color: expenseColor.ink(context), fontWeight: FontWeight.w500)),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        if (b != null)
          TextButton(
            onPressed: () => setState(() {
              _backup = null;
              _error = null;
            }),
            child: const Text('Escolher outro'),
          ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        if (b != null) FilledButton(onPressed: _restore, child: const Text('Restaurar')),
      ],
    );
  }
}
