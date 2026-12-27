import 'dart:math' as math;

import 'package:intl/intl.dart';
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
import 'tour.dart';

String _period(YearMonth? a, YearMonth? b) {
  if (a == null) return '—';
  if (b == null || a == b) return a.shortLabel;
  return '${a.shortLabel} – ${b.shortLabel}';
}

String _paymentLabel(PurchasePlan p, CreditCard? card) {
  final how = p.isCash ? 'à vista' : '${p.installments}× de ${brl(p.price / p.installments)}';
  return card == null ? how : '$how no ${card.name}';
}

/// Título e subtítulo de Planos no cabeçalho da janela larga.
const plansHeader = ('Planos de compra', 'Decida com clareza antes de assumir uma parcela.');

IconData _iconFor(PurchasePlan p) {
  final n = p.name.toLowerCase();
  bool has(List<String> words) => words.any(n.contains);
  if (has(['viagem', 'férias', 'ferias', 'passagem'])) return Icons.flight_outlined;
  if (has(['notebook', 'computador', 'laptop', 'pc'])) return Icons.laptop_mac_outlined;
  if (has(['celular', 'iphone', 'telefone'])) return Icons.smartphone_outlined;
  if (has(['sofá', 'sofa', 'móvel', 'movel', 'cama', 'mesa', 'cadeira'])) return Icons.chair_outlined;
  if (has(['carro', 'moto', 'bicicleta'])) return Icons.directions_car_outlined;
  if (has(['tv', 'televis', 'geladeira', 'fogão', 'fogao', 'máquina', 'maquina'])) return Icons.tv_outlined;
  return Icons.flag_outlined;
}

/// Aba "Planos": compras planejadas, caixinhas e quanto pesam no orçamento.
class PlansScreen extends StatefulWidget {
  const PlansScreen({super.key});

  @override
  State<PlansScreen> createState() => _PlansScreenState();
}

class _PlansScreenState extends State<PlansScreen> {
  /// Plano com a comparação "Posso comprar?" aberta. Até o usuário escolher, abre o próximo a comprar.
  String? _open;
  bool _chosen = false;

  void _toggle(String id) => setState(() {
    _open = _effectiveOpen == id ? null : id;
    _chosen = true;
  });

  String? _effectiveOpen;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final ym = s.selectedMonth;
    final calc = s.calc;
    int rank(PlanOutlook o) => o.status == PlanStatus.paidOff ? 1 : 0;
    final outlooks = [for (final p in s.data.plans) calc.planOutlook(p)]
      ..sort((a, b) => rank(a) != rank(b) ? rank(a) - rank(b) : a.plan.date.compareTo(b.plan.date));
    final active = outlooks.where((o) => o.status != PlanStatus.paidOff).toList();
    final load = outlooks.fold(0.0, (a, o) => a + (o.at(ym)?.load ?? 0));
    final saving = outlooks.fold(0.0, (a, o) => a + (o.at(ym)?.saving ?? 0));
    final saved = {
      for (final o in active)
        if (o.savings != null) o.savings!.id: o.savedNow,
    }.values.fold(0.0, (a, v) => a + v);
    final loadedNames = [
      for (final o in outlooks)
        if ((o.at(ym)?.load ?? 0) > 0.005) o.plan.name,
    ];

    final auto = outlooks.where((o) => !o.plan.bought).firstOrNull?.plan.id;
    _effectiveOpen = _chosen ? _open : auto;
    final open = outlooks.where((o) => o.plan.id == _effectiveOpen && !o.plan.bought).firstOrNull;
    final others = outlooks.where((o) => o != open).toList();

    final add = SizedBox(
      height: 56,
      child: OutlinedButton.icon(
        style: OutlinedButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
        onPressed: () => showFormSheet(context, const PlanForm()),
        icon: const Icon(Icons.add),
        label: const Text('Novo plano de compra'),
      ),
    );

    return ListView(
      padding: pagePadding(context),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1200),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (outlooks.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: EmptyState(
                        icon: Icons.flag_outlined,
                        tint: planColor,
                        title: 'Planeje uma compra grande',
                        message: 'Diga o que quer comprar e quando: viagem, notebook, sofá. O app mostra quanto ela vai pesar '
                            'no orçamento e compara à vista, parcelado ou juntando numa caixinha.',
                        action: FilledButton.icon(
                          onPressed: () => showFormSheet(context, const PlanForm()),
                          icon: const Icon(Icons.add),
                          label: const Text('Criar plano'),
                        ),
                      ),
                    ),
                  )
                else ...[
                  TileGrid(
                    minTileWidth: 260,
                    children: [
                      SummaryCard(
                        icon: Icons.account_balance_wallet_outlined,
                        color: brandColor,
                        label: 'Total dos planos',
                        value: active.fold(0.0, (a, o) => a + o.price),
                        note: active.length == 1 ? '1 plano ativo' : '${active.length} planos ativos',
                      ),
                      SummaryCard(
                        icon: Icons.savings_outlined,
                        color: incomeColor,
                        label: 'Guardado nas caixinhas',
                        value: saved,
                        note: saving > 0
                            ? '${brl(saving)} de aporte em ${ym.shortLabel}'
                            : 'Sem aporte previsto em ${ym.shortLabel}',
                      ),
                      SummaryCard(
                        icon: Icons.event_outlined,
                        color: debtColor,
                        label: 'Pesa no orçamento de ${DateFormat('MMMM', 'pt_BR').format(ym.firstDay)}',
                        value: load,
                        note: load > 0
                            ? 'O que a caixinha não cobre: ${loadedNames.join(', ')}'
                            : 'Nenhuma parcela fora da caixinha',
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (open != null) ...[
                    KeyedSubtree(
                      key: TourKeys.plansOpen,
                      child: _PlanCard(o: open, ym: ym, open: true, onToggle: () => _toggle(open.plan.id)),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (others.isNotEmpty)
                    LayoutBuilder(
                      builder: (context, c) {
                        Widget card(PlanOutlook o, {bool fill = false}) =>
                            _PlanCard(o: o, ym: ym, open: false, fill: fill, onToggle: () => _toggle(o.plan.id));
                        if (c.maxWidth < 860) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (var k = 0; k < others.length; k++) ...[if (k > 0) const SizedBox(height: 12), card(others[k])],
                            ],
                          );
                        }
                        // Dois por linha, com a mesma altura e os botões no rodapé.
                        return Column(
                          children: [
                            for (var k = 0; k < others.length; k += 2) ...[
                              if (k > 0) const SizedBox(height: 12),
                              IntrinsicHeight(
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Expanded(child: card(others[k], fill: true)),
                                    const SizedBox(width: 12),
                                    Expanded(child: k + 1 < others.length ? card(others[k + 1], fill: true) : const SizedBox()),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        );
                      },
                    ),
                  const SizedBox(height: 12),
                  add,
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Etapas do plano: juntar, comprar, pagar e quitar.
class _Steps extends StatelessWidget {
  final PlanOutlook o;
  final YearMonth ym;
  const _Steps({required this.o, required this.ym});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final p = o.plan;
    final current = switch (o.status) {
      PlanStatus.saving => 0,
      PlanStatus.overdue => 1,
      PlanStatus.paying => 2,
      PlanStatus.paidOff => 4,
    };
    final charges = o.chargeMonths;
    final paidSoFar = charges.where((m) => m.month <= ym).length;
    final last = o.lastCharge;
    // Título e quando, de cada etapa.
    final labels = <(String, String)>[
      (
        o.savings != null ? (current > 0 ? 'Juntou' : 'Juntando') : (current > 0 ? 'Planejou' : 'Planejando'),
        current > 0 ? 'feito' : 'agora',
      ),
      (
        p.bought ? 'Comprou' : 'Comprar',
        o.status == PlanStatus.overdue ? 'a data passou' : p.purchaseMonth.shortLabel,
      ),
      (
        switch (o.status) {
          PlanStatus.paying when charges.length > 1 && paidSoFar > 0 => 'Pagando $paidSoFar de ${charges.length}',
          PlanStatus.paidOff => 'Pagou',
          _ => p.isCash ? 'Pagar' : 'Pagar em ${p.installments}×',
        },
        _period(o.firstCharge, last),
      ),
      ('Quitado', last?.shortLabel ?? '—'),
    ];
    final accent = o.status == PlanStatus.overdue ? debtColor : brandColor;
    return Semantics(
      label: current < 4 ? 'Etapa ${current + 1} de 4: ${labels[current].$1}, ${labels[current].$2}' : 'Plano quitado',
      child: ExcludeSemantics(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (k, (title, date)) in labels.indexed)
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: k < current ? accent : null,
                            border: Border.all(width: k == current ? 7 : 2, color: k <= current ? accent : scheme.outlineVariant),
                          ),
                          child: k < current ? const Icon(Icons.check, size: 14, color: Colors.white) : null,
                        ),
                        if (k < 3)
                          Expanded(child: Container(height: 3, color: k < current ? accent : scheme.surfaceContainerHighest)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Text(
                        title,
                        style: t.bodyMedium?.copyWith(
                          color: k <= current ? accent.ink(context) : scheme.onSurfaceVariant,
                          fontWeight: k == current ? FontWeight.w700 : FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(date, style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _PlanCard extends StatelessWidget {
  final PlanOutlook o;
  final YearMonth ym;

  /// Com a comparação "Posso comprar?" aberta (cartão largo).
  final bool open;
  final VoidCallback onToggle;

  /// Ocupa a altura toda (cartões lado a lado), com os botões no rodapé.
  final bool fill;
  const _PlanCard({required this.o, required this.ym, required this.open, required this.onToggle, this.fill = false});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final p = o.plan;
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final card = s.calc.cardById(p.cardId);
    final scenarios = open ? s.calc.planScenarios(p) : const <PlanScenario>[];

    final strong = TextStyle(color: scheme.onSurface, fontWeight: FontWeight.w600);
    final header = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        IconBadge(_iconFor(p), color: brandColor, size: 48),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(p.name, style: t.titleLarge?.copyWith(fontSize: 19, fontWeight: FontWeight.w700)),
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: brl(o.price), style: strong),
                    TextSpan(text: ' · ${_paymentLabel(p, card)} · ${p.bought ? 'comprado em' : 'compra prevista para'} '),
                    TextSpan(text: dateLong(p.date), style: strong),
                  ],
                ),
                style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Tooltip(
          message: 'Editar plano ${p.name}',
          child: OutlinedButton.icon(
            onPressed: () => showFormSheet(context, PlanForm(plan: p)),
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: const Text('Editar'),
          ),
        ),
      ],
    );

    final savingsBox = o.savings == null || p.bought
        ? null
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 8,
                children: [
                  Text(o.savings!.name, style: const TextStyle(fontWeight: FontWeight.w500)),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: brl(o.savedNow),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        TextSpan(
                          text: ' de ${brl(o.price)}',
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: o.progress,
                  minHeight: 8,
                  color: planColor,
                  backgroundColor: scheme.surfaceContainerHighest,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                o.savingMonths > 0
                    ? 'Guarde ${brl(o.savings!.plannedMonthlyContribution)} por mês até '
                          '${p.purchaseMonth.add(-1).shortLabel} (${o.savingMonths} ${o.savingMonths == 1 ? 'mês' : 'meses'}, '
                          'rendendo ${pct(o.savings!.expectedAnnualRate)} ao ano)'
                    : 'Sem tempo para juntar mais: a caixinha paga o que já tiver.',
                style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          );

    final loaded = o.loadedMonths.isNotEmpty;
    final loadBox = Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: loaded && !p.bought && o.savings == null ? debtColor.soft(context) : scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
      ),
      child: _LoadLine(o: o),
    );

    final actions = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (!p.bought && o.savings == null)
          OutlinedButton.icon(
            onPressed: () => showFormSheet(context, PlanForm(plan: p, startWithSavings: true)),
            icon: const Icon(Icons.savings_outlined, size: 18),
            label: const Text('Criar caixinha'),
          ),
        if (!p.bought)
          OutlinedButton.icon(
            onPressed: onToggle,
            icon: Icon(open ? Icons.expand_less : Icons.balance_outlined, size: 18),
            label: Text(open ? 'Esconder comparação' : 'Posso comprar?'),
          ),
        if (!p.bought)
          OutlinedButton.icon(
            onPressed: () => showBuyDialog(context, p),
            icon: const Icon(Icons.shopping_bag_outlined, size: 18),
            label: const Text('Marcar como comprado'),
          )
        else if (o.status != PlanStatus.paidOff)
          OutlinedButton.icon(
            onPressed: () => confirmUndoPurchase(context, p),
            icon: const Icon(Icons.undo, size: 18),
            label: const Text('Desfazer compra'),
          ),
        TextButton.icon(
          onPressed: () => openPlan(context, p),
          icon: const Icon(Icons.calendar_view_month_outlined, size: 18),
          label: const Text('Ver cronograma'),
        ),
      ],
    );

    final overdueNote = o.status == PlanStatus.overdue
        ? Text(
            'A data prevista já passou. Marque como comprado ou ajuste a data.',
            style: t.bodyMedium?.copyWith(color: debtColor.ink(context), fontWeight: FontWeight.w500),
          )
        : null;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            const SizedBox(height: 14),
            _Steps(o: o, ym: ym),
            const SizedBox(height: 16),
            if (open) ...[
              if (savingsBox != null) ...[savingsBox, const SizedBox(height: 16)],
              if (overdueNote != null) ...[overdueNote, const SizedBox(height: 12)],
              _Comparison(plan: p, scenarios: scenarios),
            ]
            else ...[
              ?savingsBox,
              if (savingsBox != null) const SizedBox(height: 12),
              loadBox,
            ],
            if (!open && overdueNote != null) ...[const SizedBox(height: 10), overdueNote],
            const SizedBox(height: 14),
            if (fill) const Spacer(),
            actions,
          ],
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
                '${loaded.length > 1 ? 'de ${loaded.first.month.shortLabel} a ${loaded.last.month.shortLabel}' : 'em ${loaded.first.month.shortLabel}'}'
                '${covered ? ' (a caixinha paga ${pct(o.coverage)} de cada parcela)' : ''}.',
          );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: color.ink(context)),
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
                            : sentence(_paymentLabel(p, calc.cardById(p.cardId))),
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
                  if (!p.bought) ...[
                    SectionCard(child: _Comparison(plan: p, scenarios: calc.planScenarios(p))),
                    const SizedBox(height: 16),
                  ],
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
                                          style: TextStyle(color: m.covered > 0.005 ? planColor.ink(context) : null),
                                        ),
                                      ),
                                      DataCell(
                                        Text(
                                          m.charge > 0 ? brl(m.load) : '—',
                                          style: TextStyle(
                                            color: m.load > 0.005 ? expenseColor.ink(context) : null,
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

/// Opção que o app destaca: a de menor custo entre as que não criam mês no vermelho. No empate, a do plano
/// atual e depois a de menos parcelas. Null quando nenhuma serve ou quando já é a do plano.
PlanScenario? recommendedOption(List<PlanScenario> scenarios) {
  final safe = scenarios.where((x) => !x.causesRed).toList()
    ..sort((a, b) {
      final cost = (a.outOfPocket * 100).round().compareTo((b.outOfPocket * 100).round());
      if (cost != 0) return cost;
      if (a.isCurrent != b.isCurrent) return a.isCurrent ? -1 : 1;
      return a.installments.compareTo(b.installments);
    });
  final best = safe.firstOrNull;
  return best == null || best.isCurrent ? null : best;
}

/// Nome da opção em duas linhas: a forma e o complemento.
(String, String) _optionLabel(PlanScenario x) {
  if (x.usesSavings && x.savingMonths > 0) {
    return ('Juntar na caixinha', x.installments > 1 ? 'e parcelar em ${x.installments}×' : 'e pagar à vista');
  }
  return (x.label, x.installments > 1 ? 'compra parcelada' : 'pagamento único');
}

String _tightText(PlanScenario x) =>
    '${x.tightestLeft! < 0 ? 'falta' : 'sobram'} ${brl(x.tightestLeft!.abs())}';

/// Confirma e troca a forma de pagar do plano, com "Desfazer" no aviso.
Future<void> _useOption(BuildContext context, PurchasePlan plan, PlanScenario x, PlanScenario? current) async {
  final s = context.read<AppState>();
  final messenger = ScaffoldMessenger.of(context);
  final savings = s.calc.savingsOf(plan);
  final rows = <(String, String, String)>[
    ('Forma de pagar', current?.label ?? '—', x.label),
    ('Por mês', current == null ? '—' : brl(current.maxMonthly), brl(x.maxMonthly)),
    ('Do seu bolso', current == null ? '—' : brl(current.outOfPocket), brl(x.outOfPocket)),
    if (x.tightestMonth != null)
      (
        'Mês mais apertado',
        current?.tightestMonth == null ? '—' : '${current!.tightestMonth!.shortLabel}: ${_tightText(current)}',
        '${x.tightestMonth!.shortLabel}: ${_tightText(x)}',
      ),
  ];
  final note = x.usesSavings && savings == null
      ? 'O app cria a "Caixinha ${plan.name}" em Investimentos, com aporte planejado de ${brl(x.monthlySaving)} por mês.'
      : !x.usesSavings && savings != null
      ? '"${savings.name}" continua em Investimentos com o que já tem e deixa de ter aporte planejado.'
      : null;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) {
      final t = Theme.of(c).textTheme;
      final muted = Theme.of(c).colorScheme.onSurfaceVariant;
      return AlertDialog(
        title: Text('Mudar "${plan.name}"?'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (label, before, after) in rows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label, style: t.bodySmall?.copyWith(color: muted)),
                        Text(after, style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
                        if (before != after) Text('antes: $before', style: t.bodySmall?.copyWith(color: muted)),
                      ],
                    ),
                  ),
                if (note != null) Text(note),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Usar esta opção')),
        ],
      );
    },
  );
  if (ok != true) return;
  final undo = s.applyPlanOption(plan, installments: x.installments, useSavings: x.usesSavings);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text('"${plan.name}" agora é: ${x.label.toLowerCase()}'),
        duration: const Duration(seconds: 8),
        persist: false,
        action: SnackBarAction(
          label: 'Desfazer',
          onPressed: () {
            if (!undo()) {
              messenger.showSnackBar(const SnackBar(content: Text('Os dados já mudaram depois disso. Nada foi desfeito.')));
            }
          },
        ),
      ),
    );
}

/// "Posso comprar?": o veredito do plano e a tabela para comparar e trocar a forma de pagar.
class _Comparison extends StatelessWidget {
  final PurchasePlan plan;
  final List<PlanScenario> scenarios;
  const _Comparison({required this.plan, required this.scenarios});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final best = recommendedOption(scenarios);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            Text('Posso comprar?', style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            if (best != null) const Pill('1 opção recomendada', color: incomeColor, icon: Icons.auto_awesome_outlined),
          ],
        ),
        const SizedBox(height: 10),
        _PlanTips(scenarios: scenarios, best: best),
        const SizedBox(height: 18),
        Text('Compare as formas de pagar', style: t.titleSmall?.copyWith(fontSize: 15, fontWeight: FontWeight.w700)),
        Text(
          'Trocar a forma muda o seu plano, com confirmação antes.',
          style: t.bodySmall?.copyWith(color: muted),
        ),
        const SizedBox(height: 8),
        _ScenarioTable(plan: plan, scenarios: scenarios, best: best),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(onPressed: () => _showHow(context), child: const Text('Como calculamos?')),
        ),
      ],
    );
  }

  void _showHow(BuildContext context) {
    final rate = context.read<AppState>().calc.savingsOf(plan)?.expectedAnnualRate ?? defaultSavingsRate;
    showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Como calculamos'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (term, text) in [
                  ('Por mês', 'A maior saída extra num mês: aporte na caixinha ou parcela.'),
                  ('Do seu bolso', 'O que sai da sua conta, já sem o rendimento da caixinha e o que você guardou até hoje.'),
                  ('Mês mais apertado', 'Quanto sobra ou falta no mês (receitas menos saídas previstas), já contando a compra.'),
                  (
                    'Juntar na caixinha',
                    'O aporte necessário para ter o valor na data prevista, rendendo ${pct(rate)} ao ano.',
                  ),
                  (
                    'Recomendado',
                    'A opção que menos sai do seu bolso entre as que não deixam no vermelho um mês que fecharia no azul.',
                  ),
                ])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: '$term. ', style: const TextStyle(fontWeight: FontWeight.w700)),
                          TextSpan(text: text),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Entendi'))],
      ),
    );
  }
}

/// As conclusões do "Posso comprar?": se o plano cabe, a opção recomendada e o rendimento da caixinha.
class _PlanTips extends StatelessWidget {
  final List<PlanScenario> scenarios;
  final PlanScenario? best;
  const _PlanTips({required this.scenarios, required this.best});

  @override
  Widget build(BuildContext context) {
    final current = scenarios.where((x) => x.isCurrent).firstOrNull;
    final interest = scenarios.where((x) => x.usesSavings).fold(0.0, (a, x) => math.max(a, x.interest));
    final cheaper = best != null && current != null && best!.outOfPocket < current.outOfPocket - 0.005;

    final tips = <(bool, String)>[
      if (current != null && current.tightestMonth != null)
        if (current.causesRed)
          (false, 'No seu plano, ${current.tightestMonth!.name} fecha no vermelho em ${brl(-current.tightestLeft!)}.')
        else if (current.alreadyRed)
          (
            false,
            '${current.tightestMonth!.label} já fica no vermelho em ${brl(-current.tightestBase!)} sem esta compra, '
                'por causa de outros gastos e planos. Com ela, falta ${brl(-current.tightestLeft!)}.',
          )
        else
          (true, 'Seu plano cabe no orçamento: nenhum mês fica no vermelho.'),
      if (best != null)
        (
          true,
          '${cheaper ? 'Há uma opção mais barata' : 'Há uma opção'}'
              '${current?.causesRed ?? true ? '${cheaper ? ' e' : ''} sem mês no vermelho' : ''}: '
              '${best!.label.toLowerCase()} (${brl(best!.outOfPocket)} do seu bolso).',
        ),
      if (interest >= 1) (true, 'Guardando na caixinha, o rendimento paga até ${brl(interest)} da compra.'),
      if (scenarios.every((x) => x.causesRed))
        (false, 'Todas as opções deixam algum mês no vermelho. Adiar a compra ou reduzir o valor muda a conta.'),
    ];
    final color = tips.any((x) => !x.$1) ? debtColor : incomeColor;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
      decoration: BoxDecoration(
        color: color.soft(context),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (good, text) in tips)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    good ? Icons.check : Icons.warning_amber_rounded,
                    size: 18,
                    color: (good ? incomeColor : debtColor).ink(context),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(text, style: TextStyle(fontWeight: good ? null : FontWeight.w600))),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Tabela "Compare as formas de pagar", com o plano atual marcado e "Usar" nas outras linhas.
/// Sem largura, cada forma vira um bloco.
class _ScenarioTable extends StatelessWidget {
  final PurchasePlan plan;
  final List<PlanScenario> scenarios;
  final PlanScenario? best;
  const _ScenarioTable({required this.plan, required this.scenarios, required this.best});

  static const _flex = [27, 14, 16, 17, 16, 18];

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final small = t.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final current = scenarios.where((x) => x.isCurrent).firstOrNull;
    final line = BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6));

    Widget two(String value, String? sub, {Color? color, Color? subColor}) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(value, style: TextStyle(fontWeight: FontWeight.w600, color: color)),
        if (sub != null) Text(sub, style: small?.copyWith(color: subColor)),
      ],
    );

    List<Widget> cells(PlanScenario x) {
      final (title, sub) = _optionLabel(x);
      return [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                if (x.isCurrent) Pill('Seu plano', color: scheme.onSurfaceVariant),
                if (x == best) const Pill('Recomendado', color: incomeColor),
              ],
            ),
            Text(sub, style: small),
          ],
        ),
        two(
          x.maxMonthly > 0 ? brl(x.maxMonthly) : '—',
          x.maxMonthly > 0 ? (x.impact.length == 1 ? 'uma vez' : 'por mês') : null,
        ),
        Text(_period(x.firstMonth, x.lastMonth)),
        two(
          brl(x.outOfPocket),
          x.interest >= 1
              ? 'rendimento ${brl(x.interest)}'
              : x.alreadySaved >= 1
              ? '+ ${brl(x.alreadySaved)} já guardado'
              : null,
          subColor: x.interest >= 1 ? incomeColor.ink(context) : null,
        ),
        x.tightestMonth == null
            ? const Text('—')
            : two(
                _tightText(x),
                '${x.tightestMonth!.shortLabel}${x.alreadyRed ? ', já no vermelho' : ''}',
                color: (x.causesRed
                        ? expenseColor
                        : x.tightestLeft! < 0
                        ? debtColor
                        : incomeColor)
                    .ink(context),
              ),
        Align(
          alignment: Alignment.centerRight,
          child: x.isCurrent
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.check, size: 18, color: scheme.primary),
                      const SizedBox(width: 6),
                      Text('Em uso', style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w600)),
                    ],
                  ),
                )
              : x == best
              ? FilledButton(
                  onPressed: () => _useOption(context, plan, x, current),
                  style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 14)),
                  child: const Text('Usar esta opção', maxLines: 1),
                )
              : TextButton(
                  onPressed: () => _useOption(context, plan, x, current),
                  child: Text('Usar', semanticsLabel: 'Usar ${x.label}'),
                ),
        ),
      ];
    }

    Widget framed(PlanScenario x, Widget child) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: x == best
            ? incomeColor.softFor(Theme.of(context).brightness).withValues(alpha: 0.1)
            : x.isCurrent
            ? scheme.secondaryContainer.withValues(alpha: 0.6)
            : null,
        border: Border(top: line),
      ),
      child: child,
    );

    return LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth < 860) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final x in scenarios)
                framed(x, () {
                  final v = cells(x);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(children: [Expanded(child: v[0]), v[5]]),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 24,
                        runSpacing: 8,
                        children: [
                          for (final (label, i) in const [('Por mês', 1), ('Período', 2), ('Do seu bolso', 3), ('Mês mais apertado', 4)])
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [Text(label, style: small), v[i]],
                            ),
                        ],
                      ),
                    ],
                  );
                }()),
            ],
          );
        }
        Widget row(List<Widget> v) => Row(
          children: [
            for (final (i, w) in v.indexed) ...[if (i > 0) const SizedBox(width: 12), Expanded(flex: _flex[i], child: w)],
          ],
        );
        final head = small?.copyWith(fontWeight: FontWeight.w600);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: row([
                for (final h in ['Forma de pagamento', 'Por mês', 'Período', 'Do seu bolso', 'Mês mais apertado', ''])
                  Text(h, style: head),
              ]),
            ),
            for (final x in scenarios) framed(x, row(cells(x))),
          ],
        );
      },
    );
  }
}

/// Formulário do plano de compra.
class PlanForm extends StatefulWidget {
  final PurchasePlan? plan;

  /// Abre com "Juntar numa caixinha" ligado (botão "Criar caixinha" de um plano sem caixinha).
  final bool startWithSavings;
  const PlanForm({super.key, this.plan, this.startWithSavings = false});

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
  late bool _useSavings = _old == null || _old!.savingsId != null || widget.startWithSavings;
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
