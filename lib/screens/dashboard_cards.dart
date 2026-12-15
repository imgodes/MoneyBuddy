import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../logic/finance.dart';
import '../models/models.dart';
import '../logic/installments.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';

const variableColor = Color(0xFF8E6BBF);

String _pct0(double ratio) => '${(ratio * 100).round()}%';

/// Opacidade das barras de "orçado" (mais forte no tema escuro para continuar visível).
double _fade(BuildContext context) => Theme.of(context).brightness == Brightness.dark ? 0.5 : 0.3;

class _Legend extends StatelessWidget {
  final Color color;
  final String text;
  final bool faded;
  const _Legend(this.color, this.text, {this.faded = false});

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          color: faded ? color.withValues(alpha: _fade(context)) : color,
          borderRadius: BorderRadius.circular(3),
        ),
      ),
      const SizedBox(width: 6),
      Text(text, style: Theme.of(context).textTheme.bodySmall),
    ],
  );
}

/// Faixa horizontal com a divisão de um total em partes coloridas.
class _StackedBar extends StatelessWidget {
  final List<(double, Color)> parts;
  final double height;
  const _StackedBar(this.parts, {this.height = 20});

  @override
  Widget build(BuildContext context) {
    final total = parts.fold(0.0, (s, p) => s + p.$1);
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        height: height,
        child: Row(
          children: [
            for (final p in parts)
              if (p.$1 > 0 && total > 0)
                Expanded(
                  flex: math.max(1, (p.$1 / total * 1000).round()),
                  child: Container(color: p.$2),
                ),
            if (total <= 0) Expanded(child: Container(color: Theme.of(context).colorScheme.surfaceContainerHighest)),
          ],
        ),
      ),
    );
  }
}

AxisTitles _moneyAxis() => AxisTitles(
  sideTitles: SideTitles(
    showTitles: true,
    reservedSize: 60,
    getTitlesWidget: (v, m) => v == m.max ? const SizedBox() : Text(brlCompact(v), style: const TextStyle(fontSize: 10)),
  ),
);

/// Resumo do orçamento: como a renda se divide e o orçado x real de cada grupo.
class BudgetSummaryCard extends StatelessWidget {
  final MonthSummary summary;
  const BudgetSummaryCard({super.key, required this.summary});

  @override
  Widget build(BuildContext context) {
    final m = summary;
    final t = Theme.of(context).textTheme;
    final invest = math.max(m.investPlanned, m.investActual);
    final committed = m.totalExpected;
    final free = m.inflow - committed;
    final base = math.max(m.inflow, committed);
    final parts = <(String, double, Color)>[
      ('Fixos', m.fixed.expected, brandColor),
      ('Variáveis', m.variable.expected, variableColor),
      ('Dívidas', m.debtPlanned, debtColor),
      ('Investimentos', invest, investColor),
      if (free > 0) ('Livre', free, incomeColor.withValues(alpha: _fade(context) + 0.05)),
    ];

    final groups = <(String, double, double, Color, bool)>[
      ('Fixos', m.fixed.budget, m.fixed.actual, brandColor, false),
      ('Variáveis', m.variable.budget, m.variable.actual, variableColor, false),
      ('Dívidas', m.debtPlanned, m.debtActual, debtColor, false),
      ('Investim.', m.investPlanned, m.investActual, investColor, true),
    ];
    final maxY = groups.fold(0.0, (s, g) => math.max(s, math.max(g.$2, g.$3)));
    final grid = Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.4);

    return SectionCard(
      title: 'Resumo do orçamento',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Entradas do mês: ${brl(m.inflow)}', style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
              Text(
                free >= 0 ? 'Sobra prevista ${brl(free)}' : 'Faltam ${brl(-free)}',
                style: t.bodyMedium?.copyWith(color: free >= 0 ? incomeColor : expenseColor, fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _StackedBar([for (final p in parts) (p.$2, p.$3)]),
          const SizedBox(height: 8),
          Wrap(
            spacing: 14,
            runSpacing: 4,
            children: [
              for (final p in parts)
                if (p.$2 > 0) _Legend(p.$3, '${p.$1} ${base > 0 ? _pct0(p.$2 / base) : ''}'),
            ],
          ),
          if (free < 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('As saídas previstas passam as entradas do mês.', style: t.bodySmall?.copyWith(color: expenseColor)),
            ),
          const SizedBox(height: 16),
          Row(
            children: [
              Text('Orçado x Real por grupo', style: t.titleSmall),
              const Spacer(),
              const _Legend(Colors.grey, 'Orçado', faded: true),
              const SizedBox(width: 12),
              const _Legend(Colors.grey, 'Real'),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 200,
            child: maxY <= 0
                ? const EmptyState(icon: Icons.bar_chart, message: 'Sem orçamento nem lançamentos neste mês.')
                : BarChart(
                    BarChartData(
                      maxY: maxY * 1.15,
                      alignment: BarChartAlignment.spaceAround,
                      borderData: FlBorderData(show: false),
                      gridData: FlGridData(
                        drawVerticalLine: false,
                        getDrawingHorizontalLine: (_) => FlLine(color: grid, strokeWidth: 1),
                      ),
                      titlesData: FlTitlesData(
                        topTitles: const AxisTitles(),
                        rightTitles: const AxisTitles(),
                        leftTitles: _moneyAxis(),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 24,
                            getTitlesWidget: (v, meta) => Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(groups[v.toInt()].$1, style: const TextStyle(fontSize: 11)),
                            ),
                          ),
                        ),
                      ),
                      barTouchData: BarTouchData(
                        touchTooltipData: BarTouchTooltipData(
                          getTooltipColor: (_) => Theme.of(context).colorScheme.inverseSurface,
                          getTooltipItem: (group, gi, rod, ri) => BarTooltipItem(
                            '${ri == 0 ? 'Orçado' : 'Real'}\n${brl(rod.toY)}',
                            TextStyle(color: Theme.of(context).colorScheme.onInverseSurface, fontSize: 12),
                          ),
                        ),
                      ),
                      barGroups: [
                        for (var i = 0; i < groups.length; i++)
                          () {
                            final (_, budget, actual, color, higherIsBetter) = groups[i];
                            final over = !higherIsBetter && budget > 0 && actual > budget + 0.005;
                            return BarChartGroupData(
                              x: i,
                              barsSpace: 4,
                              barRods: [
                                BarChartRodData(
                                  toY: budget,
                                  width: 18,
                                  color: color.withValues(alpha: _fade(context)),
                                  borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                                ),
                                BarChartRodData(
                                  toY: actual,
                                  width: 18,
                                  color: over ? expenseColor : color,
                                  borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                                ),
                              ],
                            );
                          }(),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// Parcelas do mês: quantas são, quanto pesam no orçamento e quando cada uma acaba.
class InstallmentsCard extends StatefulWidget {
  final InstallmentSummary summary;
  final List<InstallmentMonth> timeline;
  const InstallmentsCard({super.key, required this.summary, required this.timeline});

  @override
  State<InstallmentsCard> createState() => _InstallmentsCardState();
}

class _InstallmentsCardState extends State<InstallmentsCard> {
  static const _collapsed = 6;
  bool _all = false;

  Color _weightColor(double ratio) => ratio <= 0.15
      ? incomeColor
      : ratio <= 0.30
      ? debtColor
      : expenseColor;

  @override
  Widget build(BuildContext context) {
    final s = widget.summary;
    final t = Theme.of(context).textTheme;
    if (s.count == 0) {
      return const SectionCard(
        title: 'Parcelas',
        child: EmptyState(icon: Icons.view_week_outlined, message: 'Nenhuma parcela neste mês.'),
      );
    }
    final weight = _weightColor(s.ofIncome);
    final items = _all ? s.items : s.items.take(_collapsed).toList();

    return SectionCard(
      title: 'Parcelas',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _MiniStat('Parcelas', '${s.count}'),
              _MiniStat('Por mês', brl(s.total)),
              _MiniStat('Da renda', s.income > 0 ? pct(s.ofIncome) : '—', color: weight),
            ],
          ),
          const SizedBox(height: 10),
          if (s.income > 0)
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: s.ofIncome.clamp(0.0, 1.0),
                minHeight: 6,
                color: weight,
                backgroundColor: weight.withValues(alpha: 0.12),
              ),
            ),
          const SizedBox(height: 6),
          Text(
            [
              if (s.outflow > 0) '${pct(s.ofOutflow)} das saídas previstas do mês',
              'ainda faltam ${brl(s.remainingAmount)} no total',
            ].join(' · '),
            style: t.bodySmall,
          ),
          if (s.purchases > 0 && s.debts > 0) ...[
            const SizedBox(height: 4),
            Text('Compras parceladas ${brl(s.purchases)} · Dívidas ${brl(s.debts)}', style: t.bodySmall),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(child: Text('Próximos meses', style: t.titleSmall)),
              const _Legend(variableColor, 'Compras'),
              const SizedBox(width: 12),
              const _Legend(debtColor, 'Dívidas'),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(height: 160, child: _Timeline(widget.timeline)),
          const SizedBox(height: 16),
          Text('Quando cada uma acaba', style: t.titleSmall),
          const SizedBox(height: 4),
          for (final i in items) _InstallmentRow(i),
          if (s.count > _collapsed)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => setState(() => _all = !_all),
                child: Text(_all ? 'Mostrar menos' : 'Ver todas (${s.count})'),
              ),
            ),
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  final String label, value;
  final Color? color;
  const _MiniStat(this.label, this.value, {this.color});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: t.bodySmall),
          Text(
            value,
            style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700, color: color),
          ),
        ],
      ),
    );
  }
}

class _Timeline extends StatelessWidget {
  final List<InstallmentMonth> months;
  const _Timeline(this.months);

  @override
  Widget build(BuildContext context) {
    final maxY = months.fold(0.0, (s, m) => math.max(s, m.total));
    final grid = Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.4);
    final step = months.length > 8 ? 2 : 1;
    return BarChart(
      BarChartData(
        maxY: maxY <= 0 ? 1 : maxY * 1.15,
        alignment: BarChartAlignment.spaceAround,
        borderData: FlBorderData(show: false),
        gridData: FlGridData(drawVerticalLine: false, getDrawingHorizontalLine: (_) => FlLine(color: grid, strokeWidth: 1)),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          leftTitles: _moneyAxis(),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 22,
              getTitlesWidget: (v, meta) => v.toInt() % step != 0
                  ? const SizedBox()
                  : Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(months[v.toInt()].month.shortLabel, style: const TextStyle(fontSize: 10)),
                    ),
            ),
          ),
        ),
        barTouchData: BarTouchData(
          touchTooltipData: BarTouchTooltipData(
            getTooltipColor: (_) => Theme.of(context).colorScheme.inverseSurface,
            getTooltipItem: (group, gi, rod, ri) {
              final m = months[gi];
              return BarTooltipItem(
                '${m.month.shortLabel}: ${brl(m.total)}'
                '${m.purchases > 0 && m.debts > 0 ? '\nCompras ${brl(m.purchases)}\nDívidas ${brl(m.debts)}' : ''}',
                TextStyle(color: Theme.of(context).colorScheme.onInverseSurface, fontSize: 12),
              );
            },
          ),
        ),
        barGroups: [
          for (var i = 0; i < months.length; i++)
            BarChartGroupData(
              x: i,
              barRods: [
                BarChartRodData(
                  toY: months[i].total,
                  width: 14,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                  color: debtColor,
                  rodStackItems: [
                    BarChartRodStackItem(0, months[i].purchases, variableColor),
                    BarChartRodStackItem(months[i].purchases, months[i].total, debtColor),
                  ],
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _InstallmentRow extends StatelessWidget {
  final ActiveInstallment item;
  const _InstallmentRow(this.item);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final color = item.kind == InstallmentKind.debt ? debtColor : variableColor;
    final last = item.remaining == 0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Container(
            width: 52,
            padding: const EdgeInsets.symmetric(vertical: 4),
            decoration: BoxDecoration(
              color: (last ? incomeColor : color).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              children: [
                Text(
                  last ? 'Última' : item.lastMonth.shortLabel,
                  style: t.labelMedium?.copyWith(fontWeight: FontWeight.w700, color: last ? incomeColor : null),
                ),
                Text('${item.current}/${item.total}', style: t.labelSmall),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(item.name, overflow: TextOverflow.ellipsis)),
                    Text(brl(item.amount), style: const TextStyle(fontWeight: FontWeight.w600)),
                  ],
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: item.progress,
                    minHeight: 4,
                    color: color,
                    backgroundColor: color.withValues(alpha: 0.12),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  last
                      ? '${item.detail} · acaba neste mês'
                      : '${item.detail} · faltam ${item.remaining} (${brl(item.remainingAmount)})',
                  style: t.bodySmall,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Uma linha do gráfico de orçamento por categoria.
class _BudgetItem {
  final String name;
  final Color color;
  final double budget, actual;

  /// Sem estouro: investimentos (passar da meta é bom) e compras planejadas.
  final bool higherIsBetter;
  const _BudgetItem(this.name, this.color, this.budget, this.actual, {this.higherIsBetter = false});

  /// O que pesa no mês: o maior entre o orçado e o lançado.
  double get expected => math.max(budget, actual);
  double get over => higherIsBetter ? 0 : math.max(0, actual - budget);
}

enum _BudgetSort { weight, over }

/// Orçamento por categoria (com dívidas e investimentos): onde está o maior peso do mês
/// e quais categorias estouraram.
class CategoryBudgetCard extends StatefulWidget {
  final MonthSummary summary;
  const CategoryBudgetCard({super.key, required this.summary});

  @override
  State<CategoryBudgetCard> createState() => _CategoryBudgetCardState();
}

class _CategoryBudgetCardState extends State<CategoryBudgetCard> {
  _BudgetSort _sort = _BudgetSort.weight;

  List<_BudgetItem> _items() {
    final m = widget.summary;
    final orphan = [...m.fixed.orphans, ...m.variable.orphans].fold(0.0, (s, o) => s + o.amount);
    return [
      for (final l in [...m.fixed.lines, ...m.variable.lines])
        // O orçamento de "Compras planejadas" vem dos planos (não é definido pela pessoa) e as
        // compras já feitas saem dele: não faz sentido chamar isso de estouro.
        _BudgetItem(
          l.category.name,
          Color(l.category.color),
          l.budget,
          l.actual,
          higherIsBetter: l.category.id == PurchasePlan.categoryId,
        ),
      if (orphan > 0) _BudgetItem('Sem categoria', Colors.grey, 0, orphan),
      _BudgetItem('Dívidas', debtColor, m.debtPlanned, m.debtActual),
      _BudgetItem('Investimentos', investColor, m.investPlanned, m.investActual, higherIsBetter: true),
    ].where((i) => i.expected > 0.005).toList();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final items = _items();
    if (items.isEmpty) {
      return const SectionCard(
        title: 'Orçamento por categoria',
        child: EmptyState(icon: Icons.align_horizontal_left, message: 'Sem orçamento nem lançamentos neste mês.'),
      );
    }
    final total = items.fold(0.0, (s, i) => s + i.expected);
    final byWeight = [...items]..sort((a, b) => b.expected.compareTo(a.expected));
    final overs = items.where((i) => i.over > 0.005).toList()..sort((a, b) => b.over.compareTo(a.over));
    final sorted = _sort == _BudgetSort.weight ? byWeight : [...overs, ...byWeight.where((i) => !overs.contains(i))];
    final maxValue = byWeight.first.expected;
    final top = byWeight.first;

    return SectionCard(
      title: 'Orçamento por categoria',
      trailing: SegmentedButton<_BudgetSort>(
        showSelectedIcon: false,
        style: const ButtonStyle(visualDensity: VisualDensity.compact),
        segments: const [
          ButtonSegment(value: _BudgetSort.weight, label: Text('Maior peso')),
          ButtonSegment(value: _BudgetSort.over, label: Text('Estouros')),
        ],
        selected: {_sort},
        onSelectionChanged: (s) => setState(() => _sort = s.first),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 16,
            runSpacing: 4,
            children: [
              Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(text: 'Maior peso: '),
                    TextSpan(
                      text: top.name,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    TextSpan(text: ' (${_pct0(top.expected / total)} das saídas previstas)'),
                  ],
                ),
              ),
              if (overs.isNotEmpty)
                Text.rich(
                  TextSpan(
                    style: const TextStyle(color: expenseColor),
                    children: [
                      const TextSpan(text: 'Mais estourada: '),
                      TextSpan(
                        text: overs.first.name,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      TextSpan(text: ' (+${brl(overs.first.over)})'),
                    ],
                  ),
                )
              else
                const Text('Nenhuma categoria acima do orçado.', style: TextStyle(color: incomeColor)),
            ],
          ),
          const SizedBox(height: 12),
          for (final i in sorted) _BudgetRow(item: i, maxValue: maxValue, total: total),
          const SizedBox(height: 8),
          Wrap(
            spacing: 14,
            runSpacing: 4,
            children: [
              const _Legend(Colors.grey, 'Gasto'),
              const _Legend(Colors.grey, 'Orçado que ainda resta', faded: true),
              const _Legend(expenseColor, 'Acima do orçado'),
              Text('% = parte das saídas previstas do mês', style: t.bodySmall),
            ],
          ),
        ],
      ),
    );
  }
}

class _BudgetRow extends StatelessWidget {
  final _BudgetItem item;
  final double maxValue, total;
  const _BudgetRow({required this.item, required this.maxValue, required this.total});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final i = item;
    final spent = i.higherIsBetter ? i.actual : math.min(i.actual, i.budget);
    final left = math.max(0.0, i.budget - i.actual);
    final parts = <(double, Color)>[(spent, i.color), (left, i.color.withValues(alpha: _fade(context))), (i.over, expenseColor)];
    final share = maxValue > 0 ? i.expected / maxValue : 0.0;
    final status = i.over > 0.005
        ? '+${brl(i.over)} acima'
        : i.budget > 0
        ? '${brl(i.actual)} de ${brl(i.budget)}'
        : brl(i.actual);

    return Tooltip(
      message: '${i.name}\nOrçado ${brl(i.budget)} · ${i.higherIsBetter ? 'Aportado' : 'Gasto'} ${brl(i.actual)}',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(color: i.color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 8),
            SizedBox(width: 170, child: Text(i.name, overflow: TextOverflow.ellipsis)),
            const SizedBox(width: 8),
            Expanded(
              child: LayoutBuilder(
                builder: (context, c) => Align(
                  alignment: Alignment.centerLeft,
                  child: SizedBox(width: math.max(4, c.maxWidth * share), child: _StackedBar(parts, height: 14)),
                ),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 190,
              child: Text(
                status,
                textAlign: TextAlign.right,
                style: t.bodySmall?.copyWith(
                  color: i.over > 0.005 ? expenseColor : null,
                  fontWeight: i.over > 0.005 ? FontWeight.w600 : null,
                ),
              ),
            ),
            SizedBox(
              width: 44,
              child: Text(
                _pct0(i.expected / total),
                textAlign: TextAlign.right,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
