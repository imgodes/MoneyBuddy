import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../logic/finance.dart';
import '../logic/plans.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/month.dart';
import '../widgets/common.dart';

String _period(YearMonth? a, YearMonth? b) {
  if (a == null) return '—';
  if (b == null || a == b) return a.shortLabel;
  return '${a.shortLabel} a ${b.shortLabel}';
}

String _paymentLabel(PurchasePlan p, CreditCard? card) {
  final how = p.isCash ? 'À vista' : '${p.installments}× de ${brl(p.price / p.installments)}';
  return card == null ? how : '$how no ${card.name}';
}

/// Aba "Planos": compras planejadas, caixinhas e quanto pesam no orçamento.
class PlansScreen extends StatelessWidget {
  const PlansScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final ym = s.selectedMonth;
    final calc = s.calc;
    int rank(PlanOutlook o) => o.status == PlanStatus.paidOff ? 1 : 0;
    final outlooks = [for (final p in s.data.plans) calc.planOutlook(p)]
      ..sort((a, b) => rank(a) != rank(b) ? rank(a) - rank(b) : a.plan.date.compareTo(b.plan.date));
    final active = outlooks.where((o) => o.status != PlanStatus.paidOff);
    final load = outlooks.fold(0.0, (a, o) => a + (o.at(ym)?.load ?? 0));
    final saving = outlooks.fold(0.0, (a, o) => a + (o.at(ym)?.saving ?? 0));
    final saved = {
      for (final o in active)
        if (o.savings != null) o.savings!.id: o.savedNow,
    }.values.fold(0.0, (a, v) => a + v);

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: () => showFormSheet(context, const PlanForm()),
        icon: const Icon(Icons.add),
        label: const Text('Plano de compra'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1100),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TileGrid(
                    children: [
                      StatTile(
                        label: 'Pesa no orçamento em ${ym.shortLabel}',
                        value: load,
                        color: load > 0 ? expenseColor : null,
                        icon: Icons.shopping_cart_outlined,
                        subtitle: 'Parcelas que a caixinha não cobre',
                      ),
                      StatTile(
                        label: 'Aportes nas caixinhas em ${ym.shortLabel}',
                        value: saving,
                        color: investColor,
                        icon: Icons.savings_outlined,
                      ),
                      StatTile(
                        label: 'Guardado nas caixinhas',
                        value: saved,
                        color: planColor,
                        icon: Icons.account_balance_outlined,
                      ),
                      StatTile(
                        label: 'Total dos planos ativos',
                        value: active.fold(0.0, (a, o) => a + o.price),
                        icon: Icons.flag_outlined,
                        subtitle: '${active.length} plano(s)',
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (outlooks.isEmpty)
                    EmptyState(
                      icon: Icons.flag_outlined,
                      message:
                          'Nenhum plano de compra ainda.\n'
                          'Planeje uma viagem, um notebook ou qualquer compra grande: o app mostra quanto ela vai pesar '
                          'no orçamento e quanto guardar por mês numa caixinha para pagar sem aperto.',
                      action: FilledButton.icon(
                        onPressed: () => showFormSheet(context, const PlanForm()),
                        icon: const Icon(Icons.add),
                        label: const Text('Criar plano'),
                      ),
                    )
                  else
                    for (final o in outlooks) ...[_PlanCard(o: o), const SizedBox(height: 12)],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PlanCard extends StatelessWidget {
  final PlanOutlook o;
  const _PlanCard({required this.o});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final p = o.plan;
    final t = Theme.of(context).textTheme;
    final card = s.calc.cardById(p.cardId);
    final muted = Theme.of(context).colorScheme.outline;
    final statusColor = switch (o.status) {
      PlanStatus.saving => planColor,
      PlanStatus.overdue => debtColor,
      PlanStatus.paying => investColor,
      PlanStatus.paidOff => muted,
    };

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openPlan(context, p),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    backgroundColor: planColor.withValues(alpha: 0.12),
                    child: const Icon(Icons.flag_outlined, color: planColor),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p.name, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                        Text(
                          '${brl(o.price)} · ${_paymentLabel(p, card)} · ${p.bought ? 'comprado em' : 'compra em'} ${dateBr(p.date)}',
                          style: t.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  Chip(
                    label: Text(o.status.label),
                    labelStyle: TextStyle(color: statusColor, fontWeight: FontWeight.w600),
                    side: BorderSide(color: statusColor.withValues(alpha: 0.5)),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
              if (o.savings != null && !p.bought) ...[
                const SizedBox(height: 14),
                Row(
                  children: [
                    const Icon(Icons.savings_outlined, size: 18, color: planColor),
                    const SizedBox(width: 6),
                    Expanded(child: Text(o.savings!.name, style: t.bodyMedium)),
                    Text('${brl(o.savedNow)} de ${brl(o.price)}', style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: o.progress,
                    minHeight: 7,
                    color: planColor,
                    backgroundColor: planColor.withValues(alpha: 0.12),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  o.savingMonths > 0
                      ? 'Aporte de ${brl(o.savings!.plannedMonthlyContribution)}/mês até '
                            '${p.purchaseMonth.add(-1).shortLabel} (${o.savingMonths} ${o.savingMonths == 1 ? 'mês' : 'meses'}, '
                            'rendendo ${pct(o.savings!.expectedAnnualRate)} a.a.)'
                      : 'Sem tempo para juntar mais: a caixinha paga o que já tiver.',
                  style: t.bodySmall,
                ),
              ],
              const SizedBox(height: 12),
              _LoadLine(o: o),
              if (o.status == PlanStatus.overdue) ...[
                const SizedBox(height: 6),
                Text(
                  'A data prevista já passou. Marque como comprado ou ajuste a data.',
                  style: t.bodySmall?.copyWith(color: debtColor),
                ),
              ],
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                alignment: WrapAlignment.end,
                children: [
                  if (!p.bought) ...[
                    TextButton.icon(
                      onPressed: () => openPlan(context, p),
                      icon: const Icon(Icons.balance_outlined, size: 18),
                      label: const Text('Posso comprar?'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => showBuyDialog(context, p),
                      icon: const Icon(Icons.shopping_bag_outlined, size: 18),
                      label: const Text('Marcar como comprado'),
                    ),
                  ] else
                    TextButton.icon(
                      onPressed: () => confirmUndoPurchase(context, p),
                      icon: const Icon(Icons.undo, size: 18),
                      label: const Text('Desfazer compra'),
                    ),
                  IconButton(
                    tooltip: 'Editar',
                    onPressed: () => showFormSheet(context, PlanForm(plan: p)),
                    icon: const Icon(Icons.edit_outlined),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Pesa R$ X/mês no orçamento de jan/27 a abr/27" ou "Não pesa no orçamento".
class _LoadLine extends StatelessWidget {
  final PlanOutlook o;
  const _LoadLine({required this.o});

  @override
  Widget build(BuildContext context) {
    final loaded = o.loadedMonths;
    final covered = o.coverage > 0.005;
    final (IconData icon, Color color, String text) = loaded.isEmpty
        ? (
            Icons.check_circle_outline,
            incomeColor,
            o.status == PlanStatus.paidOff ? 'Compra quitada.' : 'Não pesa no orçamento: a caixinha paga a compra.',
          )
        : (
            Icons.info_outline,
            debtColor,
            'Pesa ${brl(o.monthlyLoad)}${loaded.length > 1 ? '/mês' : ''} no orçamento '
                '${loaded.length > 1 ? 'de ${_period(loaded.first.month, loaded.last.month)}' : 'em ${loaded.first.month.shortLabel}'}'
                '${covered ? ' (a caixinha paga ${pct(o.coverage)} de cada parcela)' : ''}.',
          );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 8),
        Expanded(child: Text(text)),
      ],
    );
  }
}

void openPlan(BuildContext context, PurchasePlan p) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => PlanDetailScreen(id: p.id)));

Future<void> confirmUndoPurchase(BuildContext context, PurchasePlan p) async {
  final s = context.read<AppState>();
  if (await confirmDialog(
    context,
    'Desfazer compra',
    'O lançamento "${p.name}" e os resgates da caixinha serão removidos, e o plano volta a "Planejando".',
    confirm: 'Desfazer',
  )) {
    s.undoPurchase(p);
  }
}

/// Detalhe do plano: "Posso comprar?" (comparação de formas de pagamento) e o cronograma.
class PlanDetailScreen extends StatelessWidget {
  final String id;
  const PlanDetailScreen({super.key, required this.id});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final p = s.data.plans.where((x) => x.id == id).firstOrNull;
    if (p == null) return const Scaffold(body: Center(child: Text('Plano removido')));
    final calc = s.calc;
    final o = calc.planOutlook(p);
    final t = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(p.name),
        actions: [
          if (!p.bought)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: FilledButton.tonalIcon(
                onPressed: () => showBuyDialog(context, p),
                icon: const Icon(Icons.shopping_bag_outlined, size: 18),
                label: const Text('Marcar como comprado'),
              ),
            )
          else
            TextButton.icon(
              onPressed: () => confirmUndoPurchase(context, p),
              icon: const Icon(Icons.undo, size: 18),
              label: const Text('Desfazer compra'),
            ),
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            tooltip: 'Editar',
            onPressed: () => showFormSheet(context, PlanForm(plan: p)),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1100),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TileGrid(
                    children: [
                      StatTile(
                        label: p.bought ? 'Valor pago' : 'Preço',
                        value: o.price,
                        icon: Icons.sell_outlined,
                        subtitle: !p.bought && p.cashDiscount > 0
                            ? 'Cheio ${brl(p.amount)} · ${pct(p.cashDiscount)} de desconto à vista'
                            : _paymentLabel(p, calc.cardById(p.cardId)),
                      ),
                      if (o.savings != null)
                        StatTile(
                          label: 'Caixinha hoje',
                          value: o.savedNow,
                          color: planColor,
                          icon: Icons.savings_outlined,
                          subtitle: p.bought ? 'Paga ${brl(p.savingsUsed)} da compra' : 'Na compra: ${brl(o.savedAtPurchase)}',
                        ),
                      if (!p.bought && o.savings != null)
                        StatTile(
                          label: 'Aporte necessário',
                          value: o.requiredMonthly,
                          color: investColor,
                          icon: Icons.add_card,
                          subtitle: o.savingMonths > 0
                              ? 'por mês, durante ${o.savingMonths} ${o.savingMonths == 1 ? 'mês' : 'meses'}'
                              : 'Sem meses para juntar',
                        ),
                      StatTile(
                        label: 'Pesa no orçamento',
                        value: o.monthlyLoad,
                        color: o.monthlyLoad > 0 ? expenseColor : incomeColor,
                        icon: Icons.shopping_cart_outlined,
                        subtitle: o.monthlyLoad > 0
                            ? 'no mês mais pesado (${_period(o.loadedMonths.first.month, o.loadedMonths.last.month)})'
                            : o.savings != null
                            ? 'Coberto pela caixinha'
                            : 'Nada a pagar',
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (!p.bought) ...[_ScenariosCard(plan: p, scenarios: calc.planScenarios(p)), const SizedBox(height: 16)],
                  SectionCard(
                    title: 'Cronograma',
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: o.months.isEmpty
                        ? const Text('Nada a pagar.')
                        : SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: DataTable(
                              columnSpacing: 28,
                              headingRowHeight: 40,
                              dataRowMinHeight: 36,
                              dataRowMaxHeight: 40,
                              columns: const [
                                DataColumn(label: Text('Mês')),
                                DataColumn(label: Text('Aporte na caixinha'), numeric: true),
                                DataColumn(label: Text('Parcela'), numeric: true),
                                DataColumn(label: Text('Paga pela caixinha'), numeric: true),
                                DataColumn(label: Text('Pesa no orçamento'), numeric: true),
                              ],
                              rows: [
                                for (final m in o.months)
                                  DataRow(
                                    cells: [
                                      DataCell(Text(m.month.shortLabel)),
                                      DataCell(Text(m.saving > 0 ? brl(m.saving) : '—')),
                                      DataCell(Text(m.charge > 0 ? brl(m.charge) : '—')),
                                      DataCell(
                                        Text(
                                          m.covered > 0.005 ? brl(m.covered) : '—',
                                          style: TextStyle(color: m.covered > 0.005 ? planColor : null),
                                        ),
                                      ),
                                      DataCell(
                                        Text(
                                          m.charge > 0 ? brl(m.load) : '—',
                                          style: TextStyle(
                                            color: m.load > 0.005 ? expenseColor : null,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                  ),
                  if (p.notes.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    SectionCard(
                      title: 'Observações',
                      child: Text(p.notes, style: t.bodyMedium),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ScenariosCard extends StatelessWidget {
  final PurchasePlan plan;
  final List<PlanScenario> scenarios;
  const _ScenariosCard({required this.plan, required this.scenarios});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final current = scenarios.where((x) => x.isCurrent).firstOrNull;
    // "Seguro" = não deixa no vermelho nenhum mês que, sem a compra, fecharia no azul.
    final safe = scenarios.where((x) => !x.causesRed).toList()..sort((a, b) => a.outOfPocket.compareTo(b.outOfPocket));
    final best = safe.firstOrNull;
    final interest = scenarios.where((x) => x.usesSavings).fold(0.0, (a, x) => math.max(a, x.interest));

    final tips = <(bool, String)>[
      if (current != null)
        if (current.causesRed)
          (false, 'No seu plano, ${current.tightestMonth!.label} fica no vermelho (${brl(current.tightestLeft!)}).')
        else if (current.alreadyRed)
          (
            false,
            '${current.tightestMonth!.label} já fica no vermelho sem esta compra (${brl(current.tightestBase!)}), '
                'por causa de outros gastos e planos. Com ela: ${brl(current.tightestLeft!)}.',
          )
        else
          (true, 'Seu plano cabe no orçamento: nenhum mês fica no vermelho.'),
      if (best != null && !best.isCurrent)
        (
          true,
          'Mais barato sem deixar nenhum mês no vermelho: ${best.label.toLowerCase()} (${brl(best.outOfPocket)} do seu bolso).',
        ),
      if (interest >= 1) (true, 'Guardando na caixinha, o rendimento paga até ${brl(interest)} da compra.'),
      if (safe.isEmpty) (false, 'Todas as opções deixam algum mês no vermelho. Considere adiar a compra ou reduzir o valor.'),
    ];

    return SectionCard(
      title: 'Posso comprar?',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final tip in tips)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    tip.$1 ? Icons.check_circle_outline : Icons.warning_amber_rounded,
                    size: 18,
                    color: tip.$1 ? incomeColor : debtColor,
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text(tip.$2)),
                ],
              ),
            ),
          const SizedBox(height: 4),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columnSpacing: 24,
              headingRowHeight: 40,
              dataRowMinHeight: 40,
              dataRowMaxHeight: 52,
              columns: const [
                DataColumn(label: Text('Opção')),
                DataColumn(label: Text('Por mês'), numeric: true),
                DataColumn(label: Text('Período')),
                DataColumn(label: Text('Do seu bolso'), numeric: true),
                DataColumn(label: Text('Mês mais apertado')),
              ],
              rows: [
                for (final x in scenarios)
                  DataRow(
                    color: x.isCurrent ? WidgetStatePropertyAll(planColor.withValues(alpha: 0.08)) : null,
                    cells: [
                      DataCell(
                        Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(x.label, style: TextStyle(fontWeight: x.isCurrent ? FontWeight.w700 : null)),
                            if (x.isCurrent) Text('seu plano', style: t.labelSmall?.copyWith(color: planColor)),
                          ],
                        ),
                      ),
                      DataCell(Text(x.maxMonthly > 0 ? brl(x.maxMonthly) : '—')),
                      DataCell(Text(_period(x.firstMonth, x.lastMonth))),
                      DataCell(
                        Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(brl(x.outOfPocket)),
                            if (x.interest >= 1)
                              Text('rendimento ${brl(x.interest)}', style: t.labelSmall?.copyWith(color: incomeColor)),
                            if (x.alreadySaved >= 1) Text('+ ${brl(x.alreadySaved)} já guardado', style: t.labelSmall),
                          ],
                        ),
                      ),
                      DataCell(
                        x.tightestMonth == null
                            ? const Text('—')
                            : Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${x.tightestMonth!.shortLabel}: sobra ${brl(x.tightestLeft!)}',
                                    style: TextStyle(
                                      color: x.causesRed ? expenseColor : (x.tightestLeft! < 0 ? debtColor : null),
                                      fontWeight: x.tightestLeft! < 0 ? FontWeight.w600 : null,
                                    ),
                                  ),
                                  if (x.alreadyRed) Text('já negativo sem a compra', style: t.labelSmall),
                                ],
                              ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Por mês: a maior saída extra num mês (aporte na caixinha ou parcela). '
            'Mês mais apertado: quanto sobra no mês (receitas − saídas previstas) já contando a compra. '
            '"Juntar na caixinha" calcula o aporte para ter o valor na data prevista, rendendo '
            '${pct(context.read<AppState>().calc.savingsOf(plan)?.expectedAnnualRate ?? defaultSavingsRate)} a.a.',
            style: t.bodySmall,
          ),
        ],
      ),
    );
  }
}

/// Formulário do plano de compra.
class PlanForm extends StatefulWidget {
  final PurchasePlan? plan;
  const PlanForm({super.key, this.plan});

  @override
  State<PlanForm> createState() => _PlanFormState();
}

const _newSavings = '__nova__';

class _PlanFormState extends State<PlanForm> {
  final _key = GlobalKey<FormState>();
  PurchasePlan? get _old => widget.plan;
  late final _name = TextEditingController(text: _old?.name ?? '');
  late final _amount = TextEditingController(text: moneyInput(_old?.amount ?? 0));
  late final _discount = TextEditingController(
    text: (_old?.cashDiscount ?? 0) == 0
        ? ''
        : (_old!.cashDiscount * 100).toStringAsFixed(1).replaceAll('.', ',').replaceAll(',0', ''),
  );
  late final _installments = TextEditingController(text: '${math.max(2, _old?.installments ?? 4)}');
  late final _notes = TextEditingController(text: _old?.notes ?? '');
  late DateTime _date = _old?.date ?? DateTime.now().add(const Duration(days: 180));
  late bool _cash = _old?.isCash ?? false;
  late String? _cardId = _old?.cardId;
  late bool _useSavings = _old == null || _old!.savingsId != null;
  late String _savingsChoice = _old?.savingsId ?? _newSavings;

  // Caixinha nova
  final _savingsName = TextEditingController();
  String _savingsType = investmentTypes.first;
  final _rate = TextEditingController(text: (defaultSavingsRate * 100).toStringAsFixed(0));
  final _saved = TextEditingController();

  @override
  void initState() {
    super.initState();
    for (final c in [_name, _amount, _discount, _installments, _rate, _saved]) {
      c.addListener(_refresh);
    }
  }

  void _refresh() => setState(() {});

  double get _amountValue => parseMoney(_amount.text) ?? 0;
  double get _discountValue => ((parseMoney(_discount.text) ?? 0) / 100).clamp(0.0, 0.9);
  int get _n => _cash ? 1 : math.max(2, int.tryParse(_installments.text) ?? 2);
  double get _price => _n <= 1 ? _amountValue * (1 - _discountValue) : _amountValue;

  PurchasePlan _build(String? savingsId) => PurchasePlan(
    id: _old?.id ?? newId(),
    name: _name.text.trim(),
    amount: _amountValue,
    cashDiscount: _discountValue,
    date: _date,
    installments: _n,
    cardId: _cardId,
    savingsId: savingsId,
    notes: _notes.text.trim(),
    expenseId: _old?.expenseId,
    paidTotal: _old?.paidTotal,
    savingsUsed: _old?.savingsUsed ?? 0,
    withdrawals: _old?.withdrawals,
  );

  /// Texto com o aporte necessário, atualizado enquanto o usuário preenche.
  String _savingPreview(AppState s) {
    final calc = s.calc;
    final target = YearMonth.fromDate(_date);
    final price = _price;
    if (price <= 0) return 'Informe o valor para calcular o aporte.';
    double required;
    int months;
    double rate;
    if (_savingsChoice == _newSavings) {
      months = target.diff(calc.today);
      rate = (parseMoney(_rate.text) ?? 0) / 100;
      required = months <= 0
          ? 0
          : requiredMonthlyContribution(target: price, initial: parseMoney(_saved.text) ?? 0, annualRate: rate, months: months);
    } else {
      final inv = s.data.investments.where((i) => i.id == _savingsChoice).firstOrNull;
      if (inv == null) return '';
      months = target.diff(calc.savingStart(inv));
      rate = inv.expectedAnnualRate;
      required = calc.requiredSaving(inv, price, target);
    }
    if (months <= 0) return 'A compra é neste mês: não dá tempo de juntar. A caixinha paga o que já tiver guardado.';
    if (required <= 0) return 'A caixinha já tem o suficiente para pagar ${brl(price)} na data.';
    return 'Aporte necessário: ${brl(required)}/mês por $months ${months == 1 ? 'mês' : 'meses'} '
        '(rendendo ${pct(rate)} a.a.). Ele vira a meta de aporte da caixinha.';
  }

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final old = _old;
    final bought = old?.bought ?? false;
    final linked = {
      for (final p in s.data.plans)
        if (p.id != old?.id && p.savingsId != null) p.savingsId,
    };
    final available = s.data.investments.where((i) => !linked.contains(i.id)).toList();
    if (_savingsChoice != _newSavings && !available.any((i) => i.id == _savingsChoice)) _savingsChoice = _newSavings;

    return FormScaffold(
      title: old == null ? 'Novo plano de compra' : 'Editar plano',
      formKey: _key,
      onDelete: old == null
          ? null
          : () async {
              final nav = Navigator.of(context);
              final msg = bought
                  ? 'Excluir o plano "${old.name}"? O lançamento da compra e os resgates continuam registrados.'
                  : 'Excluir o plano "${old.name}"? A caixinha continua em Investimentos como um investimento comum.';
              if (await confirmDialog(context, 'Excluir plano', msg)) {
                s.deletePlan(old.id);
                nav.pop();
              }
            },
      onSave: () {
        if (!_key.currentState!.validate()) return;
        if (bought) {
          old!
            ..name = _name.text.trim()
            ..notes = _notes.text.trim();
          s.upsertPlan(old);
          Navigator.pop(context);
          return;
        }
        Investment? created;
        String? savingsId;
        if (_useSavings) {
          if (_savingsChoice == _newSavings) {
            final name = _savingsName.text.trim();
            created = Investment(
              id: newId(),
              name: name.isEmpty ? 'Caixinha ${_name.text.trim()}' : name,
              type: _savingsType,
              expectedAnnualRate: (parseMoney(_rate.text) ?? 0) / 100,
              initialAmount: parseMoney(_saved.text) ?? 0,
              startMonth: s.calc.today,
            );
            savingsId = created.id;
          } else {
            savingsId = _savingsChoice;
          }
        }
        s.upsertPlan(_build(savingsId), newSavings: created);
        Navigator.pop(context);
      },
      children: [
        TextFormField(
          controller: _name,
          autofocus: old == null,
          decoration: const InputDecoration(labelText: 'O que você quer comprar?', hintText: 'Viagem, notebook, sofá...'),
          validator: (v) => (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
        ),
        if (bought)
          const Text('Compra já registrada. Para mudar valor, parcelas ou caixinha, use "Desfazer compra" no plano.')
        else ...[
          MoneyField(controller: _amount, label: 'Valor', helper: 'Preço cheio (o valor parcelado)'),
          DateField(label: 'Data prevista da compra', date: _date, onChanged: (d) => setState(() => _date = d)),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('À vista'), icon: Icon(Icons.payments_outlined)),
              ButtonSegment(value: false, label: Text('Parcelado'), icon: Icon(Icons.credit_card)),
            ],
            selected: {_cash},
            onSelectionChanged: (v) => setState(() => _cash = v.first),
          ),
          if (_cash)
            TextFormField(
              controller: _discount,
              decoration: InputDecoration(
                labelText: 'Desconto à vista (opcional)',
                suffixText: '%',
                helperText: _discountValue > 0 ? 'À vista sai por ${brl(_price)}' : null,
              ),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
            )
          else
            IntField(
              controller: _installments,
              label: 'Parcelas',
              min: 2,
              max: 48,
              helper: _amountValue > 0 ? '$_n× de ${brl(_amountValue / _n)}' : null,
            ),
          DropdownButtonFormField<String?>(
            initialValue: s.data.cards.any((c) => c.id == _cardId) ? _cardId : null,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Cartão', helperText: 'Define em que mês cada parcela vence'),
            items: [
              const DropdownMenuItem(value: null, child: Text('Sem cartão (Pix, boleto, débito)')),
              for (final c in s.data.cards) DropdownMenuItem(value: c.id, child: Text(c.name)),
            ],
            onChanged: (v) => setState(() => _cardId = v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _useSavings,
            onChanged: (v) => setState(() => _useSavings = v),
            title: const Text('Juntar dinheiro numa caixinha'),
            subtitle: const Text('O que estiver guardado paga parte de cada parcela e alivia o orçamento.'),
          ),
          if (_useSavings) ...[
            DropdownButtonFormField<String>(
              initialValue: _savingsChoice,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Caixinha'),
              items: [
                const DropdownMenuItem(value: _newSavings, child: Text('Nova caixinha')),
                for (final i in available) DropdownMenuItem(value: i.id, child: Text('${i.name} (${i.type})')),
              ],
              onChanged: (v) => setState(() => _savingsChoice = v!),
            ),
            if (_savingsChoice == _newSavings) ...[
              TextFormField(
                controller: _savingsName,
                decoration: InputDecoration(
                  labelText: 'Nome da caixinha',
                  hintText: 'Caixinha ${_name.text.trim().isEmpty ? 'Viagem' : _name.text.trim()}',
                ),
              ),
              DropdownButtonFormField<String>(
                initialValue: _savingsType,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Onde vai ficar'),
                items: [for (final t in investmentTypes) DropdownMenuItem(value: t, child: Text(t))],
                onChanged: (v) => setState(() => _savingsType = v!),
              ),
              TextFormField(
                controller: _rate,
                decoration: const InputDecoration(
                  labelText: 'Rendimento esperado',
                  suffixText: '% ao ano',
                  helperText: 'CDB ou Tesouro Selic rendem perto do CDI',
                ),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                validator: (v) => parseMoney(v ?? '') == null ? 'Informe a taxa' : null,
              ),
              MoneyField(controller: _saved, label: 'Já guardado', required: false),
            ] else
              Text(
                'O aporte mensal desta aplicação passa a ser o necessário para o plano, até o mês anterior à compra.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: planColor.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(10)),
              child: Text(_savingPreview(context.watch<AppState>())),
            ),
          ],
        ],
        TextFormField(
          controller: _notes,
          decoration: const InputDecoration(labelText: 'Observações (opcional)'),
        ),
      ],
    );
  }
}

/// Diálogo "Marcar como comprado".
Future<void> showBuyDialog(BuildContext context, PurchasePlan p) => showFormSheet(context, _BuyForm(plan: p));

class _BuyForm extends StatefulWidget {
  final PurchasePlan plan;
  const _BuyForm({required this.plan});

  @override
  State<_BuyForm> createState() => _BuyFormState();
}

class _BuyFormState extends State<_BuyForm> {
  final _key = GlobalKey<FormState>();
  PurchasePlan get p => widget.plan;
  late DateTime _date = p.date.isAfter(DateTime.now()) ? DateTime.now() : p.date;
  late final _total = TextEditingController(text: moneyInput(p.plannedPrice));
  late bool _cash = p.isCash;
  late final _installments = TextEditingController(text: '${math.max(2, p.installments)}');
  late String? _cardId = p.cardId;
  late final _fromSavings = TextEditingController();

  @override
  void initState() {
    super.initState();
    final calc = context.read<AppState>().calc;
    final inv = calc.savingsOf(p);
    if (inv != null) {
      final now = performanceOf(inv, calc.today).currentValue;
      _fromSavings.text = moneyInput(math.max(0, math.min(now, p.plannedPrice)));
    }
    for (final c in [_total, _installments, _fromSavings]) {
      c.addListener(() => setState(() {}));
    }
  }

  int get _n => _cash ? 1 : math.max(2, int.tryParse(_installments.text) ?? 2);

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final inv = s.calc.savingsOf(p);
    final total = parseMoney(_total.text) ?? 0;
    final used = math.min(parseMoney(_fromSavings.text) ?? 0, total);
    final parcel = total / _n;
    final ratio = total > 0 ? used / total : 0.0;

    return FormScaffold(
      title: 'Comprei: ${p.name}',
      formKey: _key,
      onSave: () {
        if (!_key.currentState!.validate()) return;
        s.buyPlan(p, date: _date, total: total, installments: _n, cardId: _cardId, savingsUsed: inv == null ? 0 : used);
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Compra registrada em Lançamentos › ${PurchasePlan.categoryName}.'
              '${used > 0 ? ' A caixinha paga ${brl(used)} em resgates mensais.' : ''}',
            ),
          ),
        );
      },
      children: [
        DateField(label: 'Data da compra', date: _date, onChanged: (d) => setState(() => _date = d)),
        MoneyField(controller: _total, label: 'Valor total pago'),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: true, label: Text('À vista')),
            ButtonSegment(value: false, label: Text('Parcelado')),
          ],
          selected: {_cash},
          onSelectionChanged: (v) => setState(() => _cash = v.first),
        ),
        if (!_cash) IntField(controller: _installments, label: 'Parcelas', min: 2, max: 48, helper: '$_n× de ${brl(parcel)}'),
        DropdownButtonFormField<String?>(
          initialValue: s.data.cards.any((c) => c.id == _cardId) ? _cardId : null,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Cartão'),
          items: [
            const DropdownMenuItem(value: null, child: Text('Sem cartão (Pix, boleto, débito)')),
            for (final c in s.data.cards) DropdownMenuItem(value: c.id, child: Text(c.name)),
          ],
          onChanged: (v) => setState(() => _cardId = v),
        ),
        if (inv != null) ...[
          MoneyField(
            controller: _fromSavings,
            label: 'Usar da caixinha ${inv.name}',
            required: false,
            helper: 'Na caixinha hoje: ${brl(performanceOf(inv, s.calc.today).currentValue)}',
          ),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: planColor.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(10)),
            child: Text(
              used <= 0
                  ? 'A compra inteira pesa no orçamento: ${_n > 1 ? '${brl(parcel)} por mês' : brl(total)}.'
                  : 'Em cada parcela, ${brl(parcel * ratio)} sai da caixinha (resgate) e ${brl(parcel * (1 - ratio))} '
                        'pesa no orçamento.',
            ),
          ),
        ],
      ],
    );
  }
}
