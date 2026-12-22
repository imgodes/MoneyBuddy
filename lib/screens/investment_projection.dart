import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../logic/finance.dart';
import '../logic/scenario.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import 'scenario_tab.dart';
import 'simulator_screen.dart';

/// Distância entre os meses mostrados no eixo: uns cinco rótulos ao longo do período.
int projectionMonthStep(List<ProjectionRow> rows) => (rows.length / 5).ceil();

/// Rótulos do eixo dos meses, com o último sempre à vista.
String Function(double) projectionMonthLabel(List<ProjectionRow> rows) {
  final step = projectionMonthStep(rows);
  final last = rows.length - 1;
  return (x) {
    final i = x.round();
    if (i < 0 || i > last) return '';
    // O último sempre aparece; o anterior some se ficar colado nele.
    return i == last || (i % step == 0 && last - i >= step / 2) ? rows[i].month.shortLabel : '';
  };
}

/// Horizonte da projeção: 1, 2, 5 ou 10 anos.
class HorizonChips extends StatelessWidget {
  final int months;
  final ValueChanged<int> onMonths;
  const HorizonChips({super.key, required this.months, required this.onMonths});

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Horizonte',
    child: Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final m in const [12, 24, 60, 120])
          ChoiceChip(
            label: Text(m == 12 ? '1 ano' : '${m ~/ 12} anos'),
            selected: months == m,
            showCheckmark: false,
            onSelected: (_) => onMonths(m),
          ),
      ],
    ),
  );
}

/// "Projeção dos investimentos": total aportado e total bruto ao longo do tempo, já com os ajustes
/// ligados do "E se...?".
class InvestmentProjection extends StatelessWidget {
  final ScenarioComparison cmp;
  final int months;
  final ValueChanged<int> onMonths;
  const InvestmentProjection({super.key, required this.cmp, required this.months, required this.onMonths});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final on = context.watch<AppState>().scenario.any((a) => a.enabled);
    final rows = cmp.scenario;
    final last = rows.last;
    final diff = last.invested - cmp.base.last.invested;

    List<FlSpot> spots(double Function(ProjectionRow) f) => [
      for (var i = 0; i < rows.length; i++) FlSpot(i.toDouble(), f(rows[i])),
    ];
    final empty = rows.every((r) => r.invested.abs() < 0.005 && r.contributed.abs() < 0.005);

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text('Projeção dos investimentos', style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                ),
                const InfoTip(
                  term: 'Projeção dos investimentos',
                  message:
                      'Total aportado é o que você já colocou nos investimentos mais os próximos aportes, menos os resgates.\n'
                      'Total bruto é esse dinheiro com a rentabilidade esperada de cada investimento, sem descontar '
                      'imposto nem inflação.',
                ),
              ],
            ),
            HorizonChips(months: months, onMonths: onMonths),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          empty
              ? 'Você ainda não tem investimentos com aporte. Use "Investir mais" para simular.'
              : 'Em ${monthYearLabel(last.month)}: ${brl(last.invested)}, sendo ${brl(last.invested - last.contributed)} de juros.',
          style: t.bodyMedium?.copyWith(color: muted),
        ),
        if (on)
          Text(
            diff.abs() < 0.005
                ? 'Nos investimentos, o cenário fica igual à projeção atual.'
                : 'No cenário: ${diff > 0 ? '+' : '−'}${brl(diff.abs())} no total bruto, comparado à projeção atual.',
            style: t.bodySmall?.copyWith(
              color: diff.abs() < 0.005 ? muted : (diff > 0 ? incomeColor : expenseColor),
              fontWeight: FontWeight.w500,
            ),
          ),
        const SizedBox(height: 16),
        SizedBox(
          height: 300,
          child: Semantics(
            label:
                'Gráfico até ${last.month.shortLabel}: total aportado ${brl(last.contributed)}, total bruto ${brl(last.invested)}',
            child: GrowthChart(
              xLabel: projectionMonthLabel(rows),
              xInterval: projectionMonthStep(rows).toDouble(),
              tooltipTitle: (i) => rows[i].month.label,
              series: [
                GrowthSeries(
                  'Total aportado',
                  investColor,
                  spots((r) => r.contributed),
                  dash: const [8, 5],
                  legendValue: brl(last.contributed),
                ),
                GrowthSeries('Total bruto', investColor, spots((r) => r.invested), legendValue: brl(last.invested)),
              ],
            ),
          ),
        ),
      ],
    );
    return Card(child: Padding(padding: const EdgeInsets.all(24), child: content));
  }
}
