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
import 'simulator_screen.dart';
import 'tour.dart';

/// Título e subtítulo de Investimentos no cabeçalho da janela larga.
const investmentsHeader = ('Investimentos', 'Quanto você tem, quanto rendeu e o aporte do mês');

String _monthName(YearMonth ym) => DateFormat('MMMM', 'pt_BR').format(ym.firstDay);

class InvestmentsScreen extends StatelessWidget {
  /// Troca a aba do app (a etiqueta da caixinha leva a Planos).
  final ValueChanged<int>? onNavigate;
  const InvestmentsScreen({super.key, this.onNavigate});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final ym = s.selectedMonth;
    final list = s.data.investments;
    final perf = {for (final i in list) i.id: performanceOf(i, ym)};

    if (list.isEmpty) {
      return ListView(
        padding: pagePadding(context),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1200),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: EmptyState(
                    icon: Icons.trending_up,
                    tint: investColor,
                    title: 'Comece a acompanhar o que você guarda',
                    message: 'Informe quanto tem investido e quanto quer aportar por mês. '
                        'O app mostra o rendimento real e quanto falta para a meta.',
                    action: FilledButton.icon(
                      onPressed: () => showFormSheet(context, const InvestmentForm()),
                      icon: const Icon(Icons.add),
                      label: const Text('Adicionar investimento'),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          const _SimulatorLinks(),
        ],
      );
    }

    final wealth = KeyedSubtree(key: TourKeys.investWealth, child: _WealthCard(perf: perf, ym: ym));
    final deposits = KeyedSubtree(key: TourKeys.investDeposits, child: _DepositsCard(ym: ym));
    return ListView(
      padding: pagePadding(context),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1200),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LayoutBuilder(
                  builder: (context, c) {
                    if (c.maxWidth < 860) return Column(children: [wealth, const SizedBox(height: 12), deposits]);
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 3, child: wealth),
                        const SizedBox(width: 12),
                        Expanded(flex: 2, child: deposits),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 12),
                _InvestmentsTable(perf: perf, ym: ym, onNavigate: onNavigate),
                const SizedBox(height: 12),
                const _SimulatorLinks(),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Patrimônio investido, rendimento e a divisão entre os investimentos.
class _WealthCard extends StatelessWidget {
  final Map<String, InvestmentPerformance> perf;
  final YearMonth ym;
  const _WealthCard({required this.perf, required this.ym});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final value = perf.values.fold(0.0, (a, p) => a + p.currentValue);
    final invested = perf.values.fold(0.0, (a, p) => a + p.invested);
    final gain = value - invested;

    // Divisão: investimentos comuns em azul, caixinhas de planos em verde-azulado (cada um num tom).
    const alphas = [1.0, 0.75, 0.55, 0.4, 0.3];
    final parts = [
      for (final i in s.data.investments)
        if ((perf[i.id]?.currentValue ?? 0) > 0) (i, perf[i.id]!.currentValue, s.calc.planOfSavings(i) != null),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    var nInv = 0, nBox = 0;
    final colored = [
      for (final (i, v, box) in parts)
        (
          i,
          v,
          box,
          (box ? planColor : investColor).withValues(alpha: alphas[math.min(box ? nBox++ : nInv++, alphas.length - 1)]),
        ),
    ];
    final boxes = colored.where((p) => p.$3).toList();
    final legend = [
      for (final (i, v, box, color) in colored)
        if (!box || boxes.length == 1) (i.name, v, color),
      if (boxes.length > 1) ('Caixinhas de planos', boxes.fold(0.0, (a, p) => a + p.$2), planColor),
    ];
    String share(double v) => NumberFormat.percentPattern('pt_BR').format(value > 0 ? v / value : 0);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.account_balance_outlined, size: 18, color: investColor.ink(context)),
                const SizedBox(width: 8),
                Text(
                  'Patrimônio investido',
                  style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w500),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 16,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.end,
              children: [
                Text(brl(value), style: t.displaySmall?.copyWith(fontWeight: FontWeight.w600)),
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    gain >= 0 ? '+${brl(gain)} de rendimento' : '${brl(gain)} de perda',
                    style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w600, color: gain >= 0 ? incomeColor.ink(context) : expenseColor.ink(context)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              invested > 0
                  ? 'Você aportou ${brl(invested)}. O dinheiro já ${gain >= 0 ? 'rendeu' : 'perdeu'} '
                        '${pct((gain / invested).abs())} sobre isso.'
                  : 'Nenhum aporte registrado até ${ym.name}.',
              style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
            if (colored.isNotEmpty) ...[
              const SizedBox(height: 16),
              Semantics(
                label: 'Divisão: ${colored.map((p) => '${p.$1.name} ${share(p.$2)}').join(', ')}',
                child: ExcludeSemantics(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: SizedBox(
                      height: 14,
                      child: Row(
                        children: [
                          for (var k = 0; k < colored.length; k++) ...[
                            if (k > 0) const SizedBox(width: 2),
                            Expanded(
                              flex: math.max(1, (colored[k].$2 / value * 1000).round()),
                              child: Container(color: colored[k].$4),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              ExcludeSemantics(
                child: Wrap(
                  spacing: 16,
                  runSpacing: 4,
                  children: [
                    for (final (name, v, color) in legend)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
                          ),
                          const SizedBox(width: 6),
                          Text('$name ${share(v)}', style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                        ],
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Aportes do mês: quanto já foi, quanto falta e onde, com "Registrar aporte".
class _DepositsCard extends StatelessWidget {
  final YearMonth ym;
  const _DepositsCard({required this.ym});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final planned = s.calc.investPlanned(ym);
    final actual = s.calc.investActual(ym);
    final missing = [
      for (final i in s.data.investments)
        if (i.plannedFor(ym) - (i.contributions[ym.key] ?? 0) > 0.005) (i, i.plannedFor(ym) - (i.contributions[ym.key] ?? 0)),
    ];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Aportes de ${_monthName(ym)}', style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: brl(actual),
                    style: t.titleLarge?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  if (planned > 0)
                    TextSpan(
                      text: '  de ${brl(planned)}',
                      style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                ],
              ),
            ),
            if (planned > 0) ...[
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: (actual / planned).clamp(0.0, 1.0),
                  minHeight: 8,
                  color: investColor,
                  backgroundColor: scheme.surfaceContainerHighest,
                ),
              ),
            ],
            const SizedBox(height: 12),
            if (planned <= 0)
              Text(
                'Sem aporte mensal previsto. Defina em cada investimento quanto pretende aportar por mês.',
                style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              )
            else if (missing.isEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(color: incomeColor.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(8)),
                child: Row(
                  children: [
                    Icon(Icons.check_circle, size: 18, color: incomeColor.ink(context)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Meta do mês batida',
                        style: t.bodyMedium?.copyWith(color: incomeColor.ink(context), fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              )
            else
              for (final (i, gap) in missing)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(8)),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('Falta ${brl(gap)}', style: const TextStyle(fontWeight: FontWeight.w600)),
                            Text(
                              [i.name, if (s.calc.planOfSavings(i) case final p?) 'para ${p.name}'].join(' · '),
                              style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                        FilledButton(onPressed: () => editDeposit(context, i, ym), child: const Text('Registrar aporte')),
                      ],
                    ),
                  ),
                ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline, size: 16, color: scheme.onSurfaceVariant),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'No fim do mês, informe o saldo do extrato de cada investimento para ver o rendimento real.',
                    style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Tabela "Seus investimentos": taxa, situação do mês, saldo e quanto já rendeu.
class _InvestmentsTable extends StatelessWidget {
  final Map<String, InvestmentPerformance> perf;
  final YearMonth ym;
  final ValueChanged<int>? onNavigate;
  const _InvestmentsTable({required this.perf, required this.ym, this.onNavigate});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final head = t.bodySmall?.copyWith(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w500);
    final month = _monthName(ym);

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Seus investimentos', style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => informBalances(context, ym),
                      icon: const Icon(Icons.receipt_long_outlined, size: 18),
                      label: const Text('Informar saldos'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => showFormSheet(context, const InvestmentForm()),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Investimento'),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, c) {
                final wide = c.maxWidth >= 680;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (wide)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                        child: Row(
                          children: [
                            Expanded(flex: 32, child: Text('Investimento', style: head)),
                            Expanded(
                              flex: 12,
                              child: Text('Rende ao ano', style: head, textAlign: TextAlign.right),
                            ),
                            const SizedBox(width: 16),
                            Expanded(flex: 22, child: Text(month[0].toUpperCase() + month.substring(1), style: head)),
                            Expanded(
                              flex: 16,
                              child: Text('Saldo', style: head, textAlign: TextAlign.right),
                            ),
                            Expanded(
                              flex: 18,
                              child: Text('Já rendeu', style: head, textAlign: TextAlign.right),
                            ),
                          ],
                        ),
                      ),
                    for (final i in s.data.investments) ...[
                      Divider(height: 1, color: scheme.outlineVariant.withValues(alpha: 0.5)),
                      _InvestmentRow(inv: i, perf: perf[i.id]!, ym: ym, wide: wide, onNavigate: onNavigate),
                    ],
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

class _InvestmentRow extends StatelessWidget {
  final Investment inv;
  final InvestmentPerformance perf;
  final YearMonth ym;
  final bool wide;
  final ValueChanged<int>? onNavigate;
  const _InvestmentRow({required this.inv, required this.perf, required this.ym, required this.wide, this.onNavigate});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final plan = s.calc.planOfSavings(inv);
    final contrib = inv.contributions[ym.key] ?? 0;
    final withdrawn = inv.withdrawals[ym.key] ?? 0;
    final planned = inv.plannedFor(ym);

    final name = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(inv.name, style: const TextStyle(fontWeight: FontWeight.w500)),
            if (plan != null)
              ActionChip(
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                avatar: const Icon(Icons.flag_outlined, size: 14),
                label: Text('Plano: ${plan.name}', style: t.labelSmall),
                tooltip: onNavigate == null ? null : 'Abrir Planos',
                onPressed: onNavigate == null ? null : () => onNavigate!(6),
              ),
          ],
        ),
        Text(
          [inv.type, perf.fromStatement ? 'saldo de ${perf.lastStatementMonth!.shortLabel}' : 'valor estimado'].join(' · '),
          style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );

    Widget line(IconData icon, Color color, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: color.ink(context)),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            text,
            style: t.bodyMedium?.copyWith(color: color.ink(context), fontWeight: FontWeight.w500),
          ),
        ),
      ],
    );
    final status = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (contrib > 0) line(Icons.check_circle, incomeColor, 'Aportou ${brl(contrib)}'),
        if (planned - contrib > 0.005) line(Icons.schedule, debtColor, 'Falta aportar ${brl(planned - contrib)}'),
        if (withdrawn > 0) line(Icons.north_east, investColor, 'Resgate ${brl(withdrawn)}'),
        if (contrib <= 0 && planned <= 0 && withdrawn <= 0)
          Text('Sem aporte previsto', style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
      ],
    );
    final rate = Text(pct(inv.expectedAnnualRate), style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant));
    final balance = Text(brl(perf.currentValue), style: const TextStyle(fontWeight: FontWeight.w600));
    final gainColor = perf.gain >= 0 ? incomeColor : expenseColor;
    final gain = Text(
      '${perf.gain >= 0 ? '+' : ''}${brl(perf.gain)} · ${pct(perf.gainPct)}',
      style: t.bodyMedium?.copyWith(color: gainColor.ink(context), fontWeight: FontWeight.w500),
      textAlign: TextAlign.right,
    );

    return InkWell(
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => InvestmentDetailScreen(id: inv.id))),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: wide ? 12 : 4, vertical: 12),
        child: wide
            ? Row(
                children: [
                  Expanded(flex: 32, child: name),
                  Expanded(
                    flex: 12,
                    child: Align(alignment: Alignment.centerRight, child: rate),
                  ),
                  const SizedBox(width: 16),
                  Expanded(flex: 22, child: status),
                  Expanded(
                    flex: 16,
                    child: Align(alignment: Alignment.centerRight, child: balance),
                  ),
                  Expanded(
                    flex: 18,
                    child: Align(alignment: Alignment.centerRight, child: gain),
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: name),
                      const SizedBox(width: 8),
                      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [balance, gain]),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      status,
                      Text(
                        'rende ${pct(inv.expectedAnnualRate)} ao ano',
                        style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ],
              ),
      ),
    );
  }
}

/// "Informar saldos": o saldo do extrato de cada investimento no fim do mês, de uma vez.
Future<void> informBalances(BuildContext context, YearMonth ym) async {
  final s = context.read<AppState>();
  final list = s.data.investments;
  final ctrls = {
    for (final i in list)
      i.id: TextEditingController(text: i.balances.containsKey(ym.key) ? moneyInput(i.balances[ym.key]!) : ''),
  };
  final saved = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text('Saldos no fim de ${ym.name}'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Copie o saldo do extrato de cada um. Deixe em branco o que não souber: o app continua estimando pela taxa.',
                style: Theme.of(c).textTheme.bodyMedium,
              ),
              for (final i in list)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: MoneyField(
                    controller: ctrls[i.id]!,
                    label: i.name,
                    required: false,
                    helper: 'Estimado: ${brl(performanceOf(i, ym).currentValue)}',
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Salvar')),
      ],
    ),
  );
  if (saved != true) return;
  for (final i in list) {
    final text = ctrls[i.id]!.text.trim();
    final v = text.isEmpty ? null : parseMoney(text);
    if (v != i.balances[ym.key]) s.setBalance(i, ym, v);
  }
}

/// Atalhos para os simuladores.
class _SimulatorLinks extends StatelessWidget {
  const _SimulatorLinks();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    Widget link(IconData icon, String title, String subtitle, int tab) => Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => SimulatorScreen(initialTab: tab))),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: investColor.withValues(alpha: 0.15), shape: BoxShape.circle),
                child: Icon(icon, color: investColor.ink(context)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(subtitle, style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                  ],
                ),
              ),
              Icon(Icons.arrow_forward, color: scheme.primary),
            ],
          ),
        ),
      ),
    );
    return TileGrid(
      minTileWidth: 320,
      children: [
        link(Icons.calculate_outlined, 'Quanto vou ter em X anos?', 'Simule aportes e rentabilidade', 0),
        link(Icons.beach_access_outlined, 'Independência financeira', 'Quando os rendimentos pagam suas contas', 1),
      ],
    );
  }
}

class InvestmentDetailScreen extends StatefulWidget {
  final String id;
  const InvestmentDetailScreen({super.key, required this.id});

  @override
  State<InvestmentDetailScreen> createState() => _InvestmentDetailScreenState();
}

class _InvestmentDetailScreenState extends State<InvestmentDetailScreen> {
  double _years = 10;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final inv = s.data.investments.where((i) => i.id == widget.id).firstOrNull;
    if (inv == null) return const Scaffold(body: Center(child: Text('Investimento removido')));
    final ym = s.selectedMonth;
    final p = performanceOf(inv, ym);
    final future = futureValue(
      initial: p.currentValue,
      monthlyContribution: inv.plannedMonthlyContribution,
      annualRate: inv.expectedAnnualRate,
      months: (_years * 12).round(),
    );
    final futureInvested = p.invested + inv.plannedMonthlyContribution * _years * 12;
    final realFuture = future / math.pow(1 + s.data.settings.inflationRate, _years);

    final months = <YearMonth>[];
    for (var m = ym; m >= inv.startMonth; m = m.add(-1)) {
      months.add(m);
    }

    return Scaffold(
      appBar: AppBar(title: Text(inv.name), actions: [
        IconButton(
          icon: const Icon(Icons.edit_outlined),
          tooltip: 'Editar',
          onPressed: () => showFormSheet(context, InvestmentForm(investment: inv)),
        ),
      ]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1000),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TileGrid(children: [
                StatTile(label: 'Valor atual', value: p.currentValue, color: investColor, subtitle: p.fromStatement ? 'Saldo informado' : 'Estimado pela taxa esperada'),
                StatTile(label: 'Aportado', value: p.invested),
                StatTile(
                  label: 'Rendimento',
                  value: p.gain,
                  color: p.gain >= 0 ? incomeColor : expenseColor,
                  subtitle: pct(p.gainPct),
                ),
                if (p.lastMonthYield != null)
                  StatTile(
                    label: 'Rendeu em ${p.lastStatementMonth!.shortLabel}',
                    value: p.lastMonthYield!,
                    color: p.lastMonthYield! >= 0 ? incomeColor : expenseColor,
                    subtitle: p.lastMonthYieldPct == null ? null : '${pct(p.lastMonthYieldPct!)} no mês',
                  ),
              ]),
              const SizedBox(height: 12),
              Wrap(spacing: 12, runSpacing: 8, children: [
                FilledButton.icon(
                  onPressed: () => editDeposit(context, inv, ym),
                  icon: const Icon(Icons.add),
                  label: const Text('Registrar aporte'),
                ),
                OutlinedButton.icon(
                  onPressed: () async {
                    final v = await askMoney(context, 'Saldo no fim de ${ym.name}',
                        initial: inv.balances[ym.key] ?? p.currentValue, message: 'Valor que aparece no extrato/corretora.');
                    if (v != null) s.setBalance(inv, ym, v);
                  },
                  icon: const Icon(Icons.sync),
                  label: Text('Atualizar saldo de ${ym.shortLabel}'),
                ),
              ]),
              const SizedBox(height: 16),
              SectionCard(
                title: 'Aportes de ${ym.name}',
                trailing: Text(brl(inv.contributions[ym.key] ?? 0), style: const TextStyle(fontWeight: FontWeight.w600)),
                child: _MonthDeposits(investmentId: inv.id, month: ym),
              ),
              const SizedBox(height: 16),
              SectionCard(
                title: 'Quanto vou ter em ${_years.round()} anos?',
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Slider(value: _years, min: 1, max: 40, divisions: 39, label: '${_years.round()} anos', onChanged: (v) => setState(() => _years = v)),
                  Text(
                    'Com aportes de ${brl(inv.plannedMonthlyContribution)}/mês a ${pct(inv.expectedAnnualRate)} a.a.:',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 4),
                  Text(brl(future), style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: investColor.ink(context), fontWeight: FontWeight.w700)),
                  Text('Aportado: ${brl(futureInvested)} · Juros: ${brl(future - futureInvested)}'),
                  Text('Em valores de hoje (inflação ${pct(s.data.settings.inflationRate)} a.a.): ${brl(realFuture)}',
                      style: Theme.of(context).textTheme.bodySmall),
                ]),
              ),
              const SizedBox(height: 16),
              SectionCard(
                title: 'Histórico',
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    columnSpacing: 28,
                    columns: const [
                      DataColumn(label: Text('Mês')),
                      DataColumn(label: Text('Aporte'), numeric: true),
                      DataColumn(label: Text('Resgate'), numeric: true),
                      DataColumn(label: Text('Saldo informado'), numeric: true),
                      DataColumn(label: Text('Rendimento'), numeric: true),
                      DataColumn(label: Text('%'), numeric: true),
                    ],
                    rows: [
                      for (final m in months) _historyRow(context, s, inv, m),
                    ],
                  ),
                ),
              ),
            ]),
          ),
        ),
      ]),
    );
  }

  DataRow _historyRow(BuildContext context, AppState s, Investment inv, YearMonth m) {
    final c = inv.contributions[m.key];
    final w = inv.withdrawals[m.key];
    final b = inv.balances[m.key];
    final prevB = inv.balances[m.add(-1).key] ?? (m == inv.startMonth ? inv.initialAmount : null);
    double? y, yp;
    if (b != null && prevB != null) {
      y = b - prevB - (c ?? 0) + (w ?? 0);
      yp = prevB > 0 ? y / prevB : null;
    }
    return DataRow(cells: [
      DataCell(Text(m.shortLabel)),
      DataCell(
        Text(c == null ? '—' : '${brl(c)}${inv.depositsIn(m).length > 1 ? ' (${inv.depositsIn(m).length})' : ''}'),
        showEditIcon: true,
        onTap: () => showMonthDeposits(context, inv, m),
      ),
      DataCell(Text(w == null ? '—' : brl(w))),
      DataCell(Text(b == null ? '—' : brl(b)), showEditIcon: true, onTap: () async {
        final v = await askMoney(context, 'Saldo no fim de ${m.name}', initial: b);
        if (v != null) s.setBalance(inv, m, v);
      }),
      DataCell(Text(y == null ? '—' : brl(y), style: TextStyle(color: y == null ? null : (y >= 0 ? incomeColor.ink(context) : expenseColor.ink(context))))),
      DataCell(Text(yp == null ? '—' : pct(yp))),
    ]);
  }
}

/// Lista dos aportes de um mês, com edição, exclusão e "Adicionar aporte".
class _MonthDeposits extends StatelessWidget {
  final String investmentId;
  final YearMonth month;
  const _MonthDeposits({required this.investmentId, required this.month});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final inv = s.data.investments.where((i) => i.id == investmentId).firstOrNull;
    if (inv == null) return const SizedBox.shrink();
    final list = inv.depositsIn(month);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (list.isEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text('Nenhum aporte em ${month.name}.', style: Theme.of(context).textTheme.bodySmall),
        ),
      for (final d in list)
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.add_card, color: investColor.ink(context), size: 20),
          title: Text(brl(d.amount), style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text(dateBr(d.date)),
          onTap: () => editDeposit(context, inv, month, deposit: d),
          trailing: IconButton(
            tooltip: 'Excluir aporte',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => s.removeContribution(inv, d.id),
          ),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => editDeposit(context, inv, month),
          icon: const Icon(Icons.add),
          label: const Text('Adicionar aporte'),
        ),
      ),
    ]);
  }
}

/// Diálogo com os aportes de um mês (aberto pelo histórico).
Future<void> showMonthDeposits(BuildContext context, Investment inv, YearMonth month) => showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Aportes de ${month.name}'),
        content: SizedBox(width: 400, child: _MonthDeposits(investmentId: inv.id, month: month)),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Fechar'))],
      ),
    );

/// Cria (ou, com [deposit], edita) um aporte. A data sugerida cai em [month].
Future<void> editDeposit(BuildContext context, Investment inv, YearMonth month, {Contribution? deposit}) async {
  final s = context.read<AppState>();
  final today = DateTime.now();
  var date = deposit?.date ?? (YearMonth.fromDate(today) == month ? today : month.dateWithDay(today.day));
  final firstOfMonth = inv.depositsIn(month).isEmpty && inv.plannedMonthlyContribution > 0;
  final ctrl = TextEditingController(
    text: moneyInput(deposit?.amount ?? (firstOfMonth ? inv.plannedMonthlyContribution : 0)),
  );
  final key = GlobalKey<FormState>();
  final saved = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: Text(deposit == null ? 'Novo aporte em ${inv.name}' : 'Editar aporte'),
        content: Form(
          key: key,
          child: SizedBox(
            width: 360,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              DateField(label: 'Data', date: date, onChanged: (d) => set(() => date = d)),
              const SizedBox(height: 14),
              MoneyField(controller: ctrl, label: 'Valor', autofocus: true),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () {
              if (key.currentState!.validate()) Navigator.pop(c, true);
            },
            child: const Text('Salvar'),
          ),
        ],
      ),
    ),
  );
  if (saved != true) return;
  final amount = parseMoney(ctrl.text) ?? 0;
  if (deposit == null) {
    if (amount > 0) s.addContribution(inv, date, amount);
  } else if (amount <= 0) {
    s.removeContribution(inv, deposit.id);
  } else {
    s.updateContribution(inv, deposit.id, date: date, amount: amount);
  }
}

class InvestmentForm extends StatefulWidget {
  final Investment? investment;
  const InvestmentForm({super.key, this.investment});

  @override
  State<InvestmentForm> createState() => _InvestmentFormState();
}

class _InvestmentFormState extends State<InvestmentForm> {
  final _key = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.investment?.name ?? '');
  late String _type = widget.investment?.type ?? investmentTypes.first;
  late final _initial = TextEditingController(text: moneyInput(widget.investment?.initialAmount ?? 0));
  late final _rate = TextEditingController(
      text: widget.investment == null ? '12' : (widget.investment!.expectedAnnualRate * 100).toStringAsFixed(2).replaceAll('.', ','));
  late final _monthly = TextEditingController(text: moneyInput(widget.investment?.plannedMonthlyContribution ?? 0));
  late YearMonth _start = widget.investment?.startMonth ?? context.read<AppState>().selectedMonth;

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return FormScaffold(
      title: widget.investment == null ? 'Novo investimento' : 'Editar investimento',
      formKey: _key,
      onDelete: widget.investment == null
          ? null
          : () async {
              final nav = Navigator.of(context);
              if (await confirmDialog(context, 'Excluir investimento', 'Excluir "${widget.investment!.name}" e todo o histórico?')) {
                s.deleteInvestment(widget.investment!.id);
                nav.pop();
              }
            },
      onSave: () {
        if (!_key.currentState!.validate()) return;
        final old = widget.investment;
        s.upsertInvestment(Investment(
          id: old?.id ?? newId(),
          name: _name.text.trim(),
          type: _type,
          expectedAnnualRate: (parseMoney(_rate.text) ?? 0) / 100,
          plannedMonthlyContribution: parseMoney(_monthly.text) ?? 0,
          initialAmount: parseMoney(_initial.text) ?? 0,
          startMonth: _start,
          deposits: old?.deposits,
          balances: old?.balances,
          withdrawals: old?.withdrawals,
          plannedUntil: old?.plannedUntil,
        ));
        Navigator.pop(context);
      },
      children: [
        TextFormField(
          controller: _name,
          decoration: const InputDecoration(labelText: 'Nome', hintText: 'CDB Inter, Tesouro IPCA 2035, Carteira de ações...'),
          validator: (v) => (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
        ),
        DropdownButtonFormField<String>(
          initialValue: investmentTypes.contains(_type) ? _type : investmentTypes.last,
          decoration: const InputDecoration(labelText: 'Tipo'),
          items: [for (final t in investmentTypes) DropdownMenuItem(value: t, child: Text(t))],
          onChanged: (v) => setState(() => _type = v!),
        ),
        MoneyField(controller: _initial, label: 'Valor aplicado no início', required: false, helper: 'Quanto já tinha aplicado em ${_start.name}'),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Mês inicial'),
          trailing: Text(_start.label),
          onTap: () async {
            final m = await pickMonth(context, _start);
            if (m != null) setState(() => _start = m);
          },
        ),
        TextFormField(
          controller: _rate,
          decoration: const InputDecoration(labelText: 'Rentabilidade esperada', suffixText: '% ao ano', helperText: 'Ex.: CDI ~ 14, Tesouro IPCA ~ 11, ações ~ 12'),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          validator: (v) => parseMoney(v ?? '') == null ? 'Informe a taxa' : null,
        ),
        MoneyField(
          controller: _monthly,
          label: 'Meta de aporte mensal',
          required: false,
          helper: widget.investment?.plannedUntil == null ? null : 'Até ${widget.investment!.plannedUntil!.label}',
        ),
      ],
    );
  }
}
