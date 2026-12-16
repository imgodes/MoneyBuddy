import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../logic/finance.dart';
import '../logic/scenario.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/month.dart';
import '../widgets/common.dart';
import 'expense_form.dart';
import 'opening_balance.dart';
import 'scenario_tab.dart';
import 'simulator_screen.dart';
import 'tour.dart';

/// Título e subtítulo de Futuro no cabeçalho da janela larga.
const futureHeader = ('Futuro', 'Para onde o seu dinheiro está indo, e o que dá para mudar');

/// Tela "Futuro": projeção do patrimônio, quando o orçamento alivia, "E se...?" e simuladores.
class ProjectionScreen extends StatefulWidget {
  /// Troca a aba do app (o estado vazio leva ao Início, com os Primeiros passos).
  final ValueChanged<int>? onNavigate;
  const ProjectionScreen({super.key, this.onNavigate});

  @override
  State<ProjectionScreen> createState() => _ProjectionScreenState();
}

class _ProjectionScreenState extends State<ProjectionScreen> {
  int _months = 24;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final from = YearMonth.now();
    final cmp = compareScenario(s.data, s.scenario, from, _months);
    final events = s.calc.endingEvents(from, _months);

    final projection = KeyedSubtree(
      key: TourKeys.futureProjection,
      child: _ProjectionCard(rows: cmp.base, months: _months, onMonths: (m) => setState(() => _months = m)),
    );
    final relief = _ReliefCard(events: events);
    final whatIf = KeyedSubtree(key: TourKeys.futureWhatIf, child: _WhatIfCard(cmp: cmp, today: from));
    final independence = _LinkCard(
      icon: Icons.beach_access_outlined,
      title: 'Independência financeira',
      text: 'Descubra quando os rendimentos passam a pagar as suas contas do mês.',
      action: 'Calcular',
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SimulatorScreen(initialTab: 1))),
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1120),
            child: LayoutBuilder(
              builder: (context, c) {
                final wide = c.maxWidth >= 900;
                Widget pair(Widget a, Widget b) => wide
                    ? IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(flex: 3, child: a),
                            const SizedBox(width: 12),
                            Expanded(flex: 2, child: b),
                          ],
                        ),
                      )
                    : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [a, const SizedBox(height: 12), b]);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (s.data.incomes.isEmpty)
                      Card(child: _NoIncome(onNavigate: widget.onNavigate))
                    else ...[
                      pair(projection, relief),
                      const SizedBox(height: 12),
                      whatIf,
                    ],
                    const SizedBox(height: 12),
                    // Os campos do simulador ficam lado a lado se o cartão tiver uns 480 px.
                    pair(_CompoundCard(wide: wide || c.maxWidth >= 530), independence),
                  ],
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

/// Futuro sem renda cadastrada: a projeção não diria nada útil, então ensina o que falta.
class _NoIncome extends StatelessWidget {
  final ValueChanged<int>? onNavigate;
  const _NoIncome({this.onNavigate});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: EmptyState(
        icon: Icons.auto_graph,
        tint: brandColor,
        title: 'A projeção precisa da sua renda e das contas',
        message: 'Com renda e contas fixas cadastradas, o Futuro mostra quanto você terá em 1, 2, 5 ou 10 anos '
            'e os meses que fecham no vermelho.',
        action: FilledButton.icon(
          onPressed: () => showFormSheet(context, const IncomeForm()),
          icon: const Icon(Icons.add),
          label: const Text('Cadastrar renda'),
        ),
        secondary: onNavigate == null
            ? null
            : OutlinedButton(
                onPressed: () {
                  context.read<AppState>().updateFirstSteps(done: false, hidden: false);
                  onNavigate!(0);
                },
                child: const Text('Ver Primeiros passos'),
              ),
      ),
    );
  }
}

/// "Se tudo seguir como está, em (mês) você terá": valor, divisão e gráfico, com o horizonte.
class _ProjectionCard extends StatelessWidget {
  final List<ProjectionRow> rows;
  final int months;
  final ValueChanged<int> onMonths;
  const _ProjectionCard({required this.rows, required this.months, required this.onMonths});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final last = rows.last;
    final negative = rows.where((r) => r.cash < 0).firstOrNull;
    final step = (rows.length / 5).ceil();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 8,
              children: [
                Text(
                  'Se tudo seguir como está, em ${monthYearLabel(last.month)} você terá',
                  style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w500),
                ),
                Semantics(
                  label: 'Horizonte',
                  child: Wrap(
                    spacing: 6,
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
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.end,
              spacing: 24,
              runSpacing: 4,
              children: [
                Text(
                  brl(last.netWorth),
                  style: t.displaySmall?.copyWith(
                    fontSize: 36,
                    fontWeight: FontWeight.w600,
                    color: last.netWorth < 0 ? expenseColor : null,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text.rich(
                    TextSpan(
                      style: TextStyle(color: scheme.onSurfaceVariant),
                      children: [
                        TextSpan(
                          text: brl(last.invested),
                          style: const TextStyle(color: investColor, fontWeight: FontWeight.w700),
                        ),
                        const TextSpan(text: ' investidos + '),
                        TextSpan(
                          text: brl(last.cash),
                          style: TextStyle(color: last.cash < 0 ? expenseColor : scheme.onSurface, fontWeight: FontWeight.w700),
                        ),
                        const TextSpan(text: ' em conta'),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            SizedBox(
              height: 240,
              child: Semantics(
                label:
                    'Gráfico: patrimônio vai de ${brl(rows.first.netWorth)} em ${rows.first.month.shortLabel} '
                    'para ${brl(last.netWorth)} em ${last.month.shortLabel}',
                child: GrowthChart(
                  xLabel: (x) {
                    final i = x.round();
                    if (i < 0 || i >= rows.length) return '';
                    return i % step == 0 || i == rows.length - 1 ? rows[i].month.shortLabel : '';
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
                    (
                      'Dinheiro em conta',
                      Colors.grey,
                      [for (var i = 0; i < rows.length; i++) FlSpot(i.toDouble(), rows[i].cash)],
                    ),
                  ],
                ),
              ),
            ),
            if (negative != null) ...[
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.warning_amber_rounded, size: 18, color: expenseColor),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'No ritmo atual, o dinheiro em conta fica negativo em ${monthYearLabel(negative.month)}.',
                      style: const TextStyle(color: expenseColor, fontWeight: FontWeight.w500),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 4,
              children: [
                TextButton.icon(
                  onPressed: () => editOpeningBalance(context, s, YearMonth.now()),
                  icon: const Icon(Icons.account_balance_wallet_outlined, size: 18),
                  label: Text(_openingLabel(s)),
                ),
                TextButton.icon(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: const Text('Como a projeção é feita'),
                      content: const Text(
                        '• Receitas recorrentes cadastradas.\n'
                        '• Para cada categoria de gasto: o MAIOR entre o orçado e o já lançado (parcelas futuras e fixos recorrentes).\n'
                        '• Parcelas de dívidas até a última.\n'
                        '• Compras planejadas: a parte das parcelas que a caixinha não cobre (os resgates entram como receita).\n'
                        '• Aportes: meta mensal de cada investimento, rendendo a taxa esperada.\n'
                        '• O dinheiro em conta parte do saldo inicial deste mês, o mesmo do Início.',
                      ),
                      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Entendi'))],
                    ),
                  ),
                  icon: const Icon(Icons.info_outline, size: 18),
                  label: const Text('Como é calculado'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// "Quando o orçamento alivia": dívidas e parcelamentos que terminam no horizonte.
class _ReliefCard extends StatefulWidget {
  final List<ProjectionEvent> events;
  const _ReliefCard({required this.events});

  @override
  State<_ReliefCard> createState() => _ReliefCardState();
}

class _ReliefCardState extends State<_ReliefCard> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final events = widget.events;
    final shown = _all ? events : events.take(6).toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Quando o orçamento alivia', style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: 12),
            if (events.isEmpty)
              Text('Nenhuma dívida ou parcelamento termina neste período.', style: TextStyle(color: scheme.onSurfaceVariant))
            else
              for (var i = 0; i < shown.length; i++)
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: 18,
                        child: Stack(
                          alignment: Alignment.topCenter,
                          children: [
                            if (i < shown.length - 1)
                              Positioned(
                                top: 4,
                                bottom: 0,
                                child: Container(width: 2, color: incomeColor.withValues(alpha: 0.3)),
                              ),
                            Container(
                              margin: const EdgeInsets.only(top: 2),
                              width: 12,
                              height: 12,
                              decoration: const BoxDecoration(color: incomeColor, shape: BoxShape.circle),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                shown[i].month.shortLabel,
                                style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w500),
                              ),
                              Text(shown[i].label, style: const TextStyle(fontWeight: FontWeight.w500)),
                              Text(
                                'Libera ${brl(shown[i].monthlyRelief)}/mês',
                                style: t.bodySmall?.copyWith(color: incomeColor, fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            if (events.length > 6)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => setState(() => _all = !_all),
                  child: Text(_all ? 'Mostrar menos' : 'Ver todos (${events.length})'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// "E se...?": o aviso dos meses no vermelho, os ajustes do cenário e a tabela mês a mês.
class _WhatIfCard extends StatelessWidget {
  final ScenarioComparison cmp;
  final YearMonth today;
  const _WhatIfCard({required this.cmp, required this.today});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final base = cmp.base;
    final red = [
      for (var i = 0; i < base.length; i++)
        if (base[i].net < -0.005) i,
    ];

    final String title, text;
    if (red.isEmpty) {
      title = 'Nenhum mês fecha no vermelho';
      text = 'Experimente uma mudança e veja o efeito na tabela. Nada aqui altera seus lançamentos.';
    } else {
      var end = red.first;
      while (end + 1 < base.length && base[end + 1].net < -0.005) {
        end++;
      }
      final a = base[red.first].month, b = base[end].month;
      final worst = [for (var i = red.first; i <= end; i++) -base[i].net].reduce(math.max);
      final others = red.where((i) => i > end).length;
      title = a == b
          ? 'Em ${monthYearLabel(a)}, o mês fecha no vermelho'
          : 'De ${a.year == b.year ? monthYearLabel(a).split(' de ').first : monthYearLabel(a)} a ${monthYearLabel(b)}, o mês fecha no vermelho';
      text =
          '${a == b ? 'Faltam ${brl(worst)}.' : 'Faltam até ${brl(worst)} por mês.'}'
          '${others > 0 ? ' Depois, mais $others ${others == 1 ? 'mês fecha' : 'meses fecham'} no vermelho.' : ''}'
          ' Experimente uma saída e veja o efeito na tabela.';
    }
    final color = red.isEmpty ? incomeColor : debtColor;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: color.withValues(alpha: 0.15), shape: BoxShape.circle),
                  child: Icon(red.isEmpty ? Icons.check_circle_outline : Icons.warning_amber_rounded, color: color),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                      Text(text, style: TextStyle(color: scheme.onSurfaceVariant)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            LayoutBuilder(
              builder: (context, c) {
                final choices = ScenarioChoices(today: today);
                final table = ScenarioTable(cmp: cmp);
                if (c.maxWidth < 820) return Column(children: [choices, const SizedBox(height: 16), table]);
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(width: 340, child: choices),
                    const SizedBox(width: 20),
                    Expanded(child: table),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// "Quanto vou ter em 10 anos?": juros compostos a partir da carteira de hoje.
class _CompoundCard extends StatefulWidget {
  /// Campos e resultados lado a lado.
  final bool wide;
  const _CompoundCard({required this.wide});

  @override
  State<_CompoundCard> createState() => _CompoundCardState();
}

class _CompoundCardState extends State<_CompoundCard> {
  static const _years = 10;
  late final _p = Portfolio.of(context.read<AppState>());
  late final _initial = TextEditingController(text: moneyInput(_p.value));
  late final _monthly = TextEditingController(text: moneyInput(_p.monthly));
  late final _rate = TextEditingController(text: (_p.rate * 100).toStringAsFixed(2).replaceAll('.', ','));

  @override
  void dispose() {
    for (final c in [_initial, _monthly, _rate]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final initial = parseMoney(_initial.text) ?? 0;
    final monthly = parseMoney(_monthly.text) ?? 0;
    final rate = (parseMoney(_rate.text) ?? 0) / 100;
    final total = compoundSeries(initial: initial, monthlyContribution: monthly, annualRate: rate, months: _years * 12).last;
    final invested = initial + monthly * _years * 12;

    Widget field(TextEditingController c, String label, {String? suffix}) => TextField(
      controller: c,
      onChanged: (_) => setState(() {}),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(labelText: label, prefixText: suffix == null ? 'R\$ ' : null, suffixText: suffix),
    );
    Widget result(String label, double v, {Color? color}) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: t.bodySmall?.copyWith(color: muted)),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            brl(v),
            style: t.titleLarge?.copyWith(fontWeight: FontWeight.w600, color: color),
          ),
        ),
      ],
    );
    Widget row(List<Widget> children, bool wide) => wide
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(width: 12), Expanded(child: children[i])],
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(height: 12), children[i]],
            ],
          );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Quanto vou ter em $_years anos?', style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: 14),
            row([
              field(_initial, 'Começo com'),
              field(_monthly, 'Guardo por mês'),
              field(_rate, 'Rende ao ano', suffix: '%'),
            ], widget.wide),
            const SizedBox(height: 16),
            row([
              result('Você terá', total, color: investColor),
              result('Desse total, juros', total - invested, color: incomeColor),
              result('Renda por mês', total * monthlyRate(rate)),
            ], widget.wide),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SimulatorScreen(initialTab: 0))),
                icon: const Icon(Icons.tune, size: 18),
                label: const Text('Mudar o prazo ou descontar a inflação'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Cartão que leva a outra tela (ex.: Independência financeira).
class _LinkCard extends StatelessWidget {
  final IconData icon;
  final String title, text, action;
  final VoidCallback onTap;
  const _LinkCard({required this.icon, required this.title, required this.text, required this.action, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: investColor.withValues(alpha: 0.15), shape: BoxShape.circle),
                child: Icon(icon, color: investColor),
              ),
              const SizedBox(height: 10),
              Text(title, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(text, style: TextStyle(color: scheme.onSurfaceVariant)),
              const SizedBox(height: 16),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    action,
                    style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(width: 4),
                  Icon(Icons.arrow_forward, size: 18, color: scheme.primary),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Botão do saldo de partida da projeção: o saldo inicial do mês atual, o mesmo do Início.
String _openingLabel(AppState s) {
  final now = YearMonth.now();
  final v = s.calc.openingBalance(now);
  if (v == null) return 'Informar o saldo inicial do mês';
  return 'Saldo inicial de ${DateFormat('MMMM', 'pt_BR').format(now.firstDay)}: ${brl(v)}';
}
