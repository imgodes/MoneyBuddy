import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/month.dart';
import '../widgets/common.dart';
import 'scenario_tab.dart';
import 'simulator_screen.dart';

/// Tela "Futuro": projeção do patrimônio e simulador de cenários.
class ProjectionScreen extends StatelessWidget {
  const ProjectionScreen({super.key});

  @override
  Widget build(BuildContext context) => const DefaultTabController(
    length: 2,
    child: Column(
      children: [
        TabBar(
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: [
            Tab(icon: Icon(Icons.auto_graph, size: 18), iconMargin: EdgeInsets.zero, height: 44, text: 'Projeção'),
            Tab(icon: Icon(Icons.tune, size: 18), iconMargin: EdgeInsets.zero, height: 44, text: 'Simulador: e se...?'),
          ],
        ),
        Expanded(child: TabBarView(children: [_ProjectionTab(), ScenarioTab()])),
      ],
    ),
  );
}

class _ProjectionTab extends StatefulWidget {
  const _ProjectionTab();

  @override
  State<_ProjectionTab> createState() => _ProjectionTabState();
}

class _ProjectionTabState extends State<_ProjectionTab> {
  int _months = 24;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final from = YearMonth.now();
    final rows = s.calc.projection(from, _months);
    final events = s.calc.endingEvents(from, _months);
    final last = rows.last;
    final negative = rows.where((r) => r.cash < 0).firstOrNull;
    final t = Theme.of(context).textTheme;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1300),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('Horizonte:', style: t.titleSmall),
                    for (final m in const [12, 24, 36, 60, 120])
                      ChoiceChip(
                        label: Text(m < 24 ? '$m meses' : '${m ~/ 12} anos'),
                        selected: _months == m,
                        onSelected: (_) => setState(() => _months = m),
                      ),
                    const SizedBox(width: 12),
                    OutlinedButton.icon(
                      onPressed: () =>
                          Navigator.push(context, MaterialPageRoute(builder: (_) => const SimulatorScreen(initialTab: 1))),
                      icon: const Icon(Icons.beach_access_outlined, size: 18),
                      label: const Text('Independência financeira'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                TileGrid(
                  children: [
                    StatTile(
                      label: 'Saldo em conta hoje',
                      value: s.data.settings.currentCash,
                      icon: Icons.account_balance_wallet_outlined,
                      onTap: () async {
                        final v = await askMoney(
                          context,
                          'Saldo em conta hoje',
                          initial: s.data.settings.currentCash,
                          message: 'Soma das suas contas correntes (fora investimentos).',
                        );
                        if (v != null) s.updateSettings(currentCash: v);
                      },
                    ),
                    StatTile(
                      label: 'Caixa em ${last.month.shortLabel}',
                      value: last.cash,
                      color: last.cash >= 0 ? incomeColor : expenseColor,
                      icon: Icons.savings_outlined,
                    ),
                    StatTile(
                      label: 'Investimentos em ${last.month.shortLabel}',
                      value: last.invested,
                      color: investColor,
                      icon: Icons.trending_up,
                    ),
                    StatTile(label: 'Patrimônio total', value: last.netWorth, color: brandColor, icon: Icons.account_balance),
                  ],
                ),
                if (negative != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: expenseColor.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.warning_amber_rounded, color: expenseColor),
                        const SizedBox(width: 8),
                        Expanded(child: Text('Atenção: no ritmo atual seu caixa fica negativo em ${negative.month.label}.')),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                SectionCard(
                  title: 'Evolução do patrimônio',
                  child: SizedBox(
                    height: 300,
                    child: GrowthChart(
                      xLabel: (x) {
                        final i = x.round();
                        if (i < 0 || i >= rows.length) return '';
                        final step = (_months / 8).ceil();
                        return i % step == 0 ? rows[i].month.shortLabel : '';
                      },
                      series: [
                        (
                          'Patrimônio total',
                          brandColor,
                          [for (var i = 0; i < rows.length; i++) FlSpot(i.toDouble(), rows[i].netWorth)],
                        ),
                        (
                          'Investimentos',
                          investColor,
                          [for (var i = 0; i < rows.length; i++) FlSpot(i.toDouble(), rows[i].invested)],
                        ),
                        ('Caixa', incomeColor, [for (var i = 0; i < rows.length; i++) FlSpot(i.toDouble(), rows[i].cash)]),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                LayoutBuilder(
                  builder: (context, c) {
                    final table = SectionCard(
                      title: 'Mês a mês',
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: DataTable(
                          columnSpacing: 22,
                          headingRowHeight: 40,
                          dataRowMinHeight: 36,
                          dataRowMaxHeight: 40,
                          columns: const [
                            DataColumn(label: Text('Mês')),
                            DataColumn(label: Text('Receitas'), numeric: true),
                            DataColumn(label: Text('Fixos'), numeric: true),
                            DataColumn(label: Text('Variáveis'), numeric: true),
                            DataColumn(label: Text('Dívidas'), numeric: true),
                            DataColumn(label: Text('Aportes'), numeric: true),
                            DataColumn(label: Text('Sobra'), numeric: true),
                            DataColumn(label: Text('Caixa'), numeric: true),
                            DataColumn(label: Text('Investido'), numeric: true),
                          ],
                          rows: [
                            for (final r in rows)
                              DataRow(
                                cells: [
                                  DataCell(Text(r.month.shortLabel)),
                                  DataCell(Text(brl(r.income))),
                                  DataCell(Text(brl(r.fixed))),
                                  DataCell(Text(brl(r.variable))),
                                  DataCell(Text(brl(r.debts))),
                                  DataCell(Text(brl(r.investments))),
                                  DataCell(Text(brl(r.net), style: TextStyle(color: r.net >= 0 ? incomeColor : expenseColor))),
                                  DataCell(Text(brl(r.cash), style: TextStyle(color: r.cash >= 0 ? null : expenseColor))),
                                  DataCell(Text(brl(r.invested))),
                                ],
                              ),
                          ],
                        ),
                      ),
                    );
                    final side = Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SectionCard(
                          title: 'Alívios no orçamento',
                          child: events.isEmpty
                              ? const Text('Nenhuma dívida ou parcelamento termina neste período.')
                              : Column(
                                  children: [
                                    for (final e in events)
                                      ListTile(
                                        dense: true,
                                        contentPadding: EdgeInsets.zero,
                                        leading: const Icon(Icons.celebration_outlined, color: incomeColor),
                                        title: Text(e.label),
                                        subtitle: Text('${e.month.shortLabel} · libera ${brl(e.monthlyRelief)}/mês depois'),
                                      ),
                                  ],
                                ),
                        ),
                        const SizedBox(height: 16),
                        SectionCard(
                          title: 'Como a projeção é feita',
                          child: Text(
                            '• Receitas recorrentes cadastradas.\n'
                            '• Para cada categoria de gasto: o MAIOR entre o orçado e o já lançado (parcelas futuras e fixos recorrentes).\n'
                            '• Parcelas de dívidas até a última.\n'
                            '• Compras planejadas: a parte das parcelas que a caixinha não cobre (os resgates entram como receita).\n'
                            '• Aportes: meta mensal de cada investimento, rendendo a taxa esperada.\n'
                            '• Caixa parte do saldo em conta de hoje.',
                            style: t.bodySmall,
                          ),
                        ),
                      ],
                    );
                    if (c.maxWidth > 1000) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 3, child: table),
                          const SizedBox(width: 16),
                          Expanded(flex: 1, child: side),
                        ],
                      );
                    }
                    return Column(children: [side, const SizedBox(height: 16), table]);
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
