import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../logic/finance.dart';
import '../logic/scenario.dart';
import '../theme.dart';
import '../utils/format.dart';
import 'investment_projection.dart';
import 'scenario_tab.dart';
import 'simulator_screen.dart';

/// Receita, gastos, investimentos e sobras de cada mês (sem acumular), já com os ajustes ligados
/// do "E se...?". Sobras é a mesma da tabela: num mês com resgate, ele conta na sobra, mas não na receita.
/// As linhas ligam os meses em reta: os picos são os meses que fogem do normal.
class MonthlyFlowChart extends StatelessWidget {
  final ScenarioComparison cmp;
  const MonthlyFlowChart({super.key, required this.cmp});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final on = context.watch<AppState>().scenario.any((a) => a.enabled);
    final rows = cmp.scenario;
    final best = rows.reduce((a, b) => b.net > a.net + 0.005 ? b : a), worst = cmp.scenarioTightest;

    List<FlSpot> spots(double Function(ProjectionRow) f) => [
      for (var i = 0; i < rows.length; i++) FlSpot(i.toDouble(), f(rows[i])),
    ];
    String amount(ProjectionRow r) => r.net < -0.005 ? 'faltam ${brl(-r.net)}' : 'sobram ${brl(r.net)}';
    final summary = best.net - worst.net < 0.01
        ? 'Todos os meses ficam iguais: ${amount(best)}.'
        : 'Mês com mais folga: ${monthYearLabel(best.month)}, ${amount(best)}. '
              'Mais apertado: ${monthYearLabel(worst.month)}, ${amount(worst)}.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(summary, style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
        const SizedBox(height: 16),
        SizedBox(
          height: 300,
          child: Semantics(
            label: 'Gráfico de receita, gastos, investimentos e sobras de cada mês. $summary',
            child: GrowthChart(
              fill: false,
              xLabel: projectionMonthLabel(rows),
              xInterval: projectionMonthStep(rows).toDouble(),
              tooltipTitle: (i) => rows[i].month.label,
              series: [
                GrowthSeries('Receita', incomeColor, spots((r) => r.revenue)),
                GrowthSeries('Gastos', expenseColor, spots((r) => r.spending), dash: const [8, 5]),
                GrowthSeries('Investimentos', investColor, spots((r) => r.investments), dash: const [2, 4]),
                // A linha que responde à pergunta da tela: mais grossa e na cor do texto.
                GrowthSeries(
                  'Sobras',
                  scheme.onSurface,
                  spots((r) => r.net),
                  width: 3.5,
                  note: (i) {
                    final diff = rows[i].net - cmp.base[i].net, withdrawn = rows[i].withdrawn;
                    final notes = [
                      if (withdrawn > 0.005) 'com ${brl(withdrawn)} de resgate',
                      if (on && diff.abs() >= 0.005) '${diff > 0 ? '+' : '−'}${brl(diff.abs())} no cenário',
                    ];
                    return notes.isEmpty ? null : notes.join(', ');
                  },
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
