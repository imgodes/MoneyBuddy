import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../logic/agenda.dart';
import '../logic/categorize.dart';
import '../logic/finance.dart';
import '../logic/installments.dart';
import '../theme.dart';
import '../logic/billing.dart';
import '../models/models.dart';
import '../utils/format.dart';
import '../utils/month.dart';
import '../widgets/common.dart';
import 'dashboard_cards.dart';
import 'first_steps_card.dart';
import 'opening_balance.dart';
import 'tour.dart';

class DashboardScreen extends StatelessWidget {
  final ValueChanged<int> onNavigate;
  const DashboardScreen({super.key, required this.onNavigate});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final ym = s.selectedMonth;
    final calc = s.calc;
    final m = calc.month(ym);
    final invoices = calc.cardInvoices(ym);
    // Cartões com gasto no mês e os que têm limite de gasto (mesmo sem gasto ainda).
    final invoiceCards = [
      ...invoices.keys,
      ...s.data.cards.where((c) => c.spendLimit != null && !invoices.containsKey(c)),
    ];
    final limited = invoiceCards.where((c) => c.spendLimit != null).toList();
    final limitedSpent = limited.fold(0.0, (a, c) => a + (invoices[c] ?? 0));
    final limitedTotal = limited.fold(0.0, (a, c) => a + c.spendLimit!);
    final health = HealthScore.of(m, calc.portfolioValue(ym));
    final opening = calc.openingBalance(ym);
    final informed = s.data.openingBalances.containsKey(ym.key);
    final base = opening ?? 0;
    final installments = calc.installmentSummary(ym);
    final horizon = installments.lastMonth == null ? 6 : (installments.lastMonth!.diff(ym) + 1).clamp(6, 12);
    final timeline = calc.installmentTimeline(ym, horizon);
    void showPending() => showDialog<void>(context: context, builder: (_) => _PendingDialog(ym: ym));

    final free = KeyedSubtree(key: TourKeys.homeFree, child: _FreeToSpendCard(summary: m, ym: ym, base: base, onExplain: showPending));
    final flow = KeyedSubtree(
      key: TourKeys.homeFlow,
      child: _FlowCard(
      summary: m,
      ym: ym,
      base: base,
      openingSubtitle: opening == null
          ? 'Toque para informar o saldo da conta'
          : informed
              ? 'Informado por você'
              : 'Calculado do mês anterior',
      onExplain: showPending,
      onEditOpening: () => editOpeningBalance(context, s, ym),
      ),
    );
    final needs = KeyedSubtree(key: TourKeys.homeNeeds, child: _NeedsYouCard(summary: m, ym: ym, onNavigate: onNavigate));
    final healthCard = _HealthCard(health: health);
    final budget = _GroupBudgetCard(summary: m, onNavigate: onNavigate);
    final invoicesCard = SectionCard(
      title: 'Faturas deste mês',
      child: invoiceCards.isEmpty
          ? const Text('Nenhum gasto em cartão neste mês.')
          : Column(children: [
              for (final c in invoiceCards) _InvoiceTile(card: c, ym: ym, spent: invoices[c] ?? 0),
              if (limited.length > 1) _InvoiceTotal(spent: limitedSpent, limit: limitedTotal),
            ]),
    );
    final categories = CategoryBudgetCard(summary: m);
    final pie = SectionCard(title: 'Para onde vai o dinheiro', child: _CategoryPie(summary: m));
    final installmentsCard = InstallmentsCard(summary: installments, timeline: timeline);

    final today = YearMonth.now();
    final firstStepsCard = FirstStepsCard(
      onNavigate: onNavigate,
      onEditCash: () => editOpeningBalance(context, s, today),
    );

    const gap = SizedBox(width: 16, height: 16);
    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth >= 900;
      final List<Widget> children;
      if (wide) {
        children = [
          firstStepsCard,
          IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(flex: 3, child: free),
              gap,
              Expanded(flex: 2, child: flow),
            ]),
          ),
          gap,
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(flex: 3, child: needs),
            gap,
            Expanded(flex: 2, child: healthCard),
          ]),
          gap,
          budget,
          gap,
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(flex: 3, child: Column(children: [categories, gap, pie])),
            gap,
            Expanded(flex: 2, child: Column(children: [invoicesCard, gap, installmentsCard])),
          ]),
        ];
      } else {
        children = [
          firstStepsCard,
          for (final w in [free, flow, needs, healthCard, budget, invoicesCard, categories, pie, installmentsCard]) ...[w, gap],
        ];
      }
      return SingleChildScrollView(
        padding: pagePadding(context),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1200),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
          ),
        ),
      );
    });
  }
}

/// Título e linha de data da tela Início no mês de hoje ("Quinta-feira, 10 de dezembro · faltam 21 dias...").
(String, String?) dashboardHeader(YearMonth ym, DateTime today) {
  if (ym != YearMonth.fromDate(today)) return ('Início', 'Você está vendo ${ym.name}.');
  final day = DateFormat("EEEE, d 'de' MMMM", 'pt_BR').format(today);
  final left = ym.dateWithDay(31).day - today.day;
  final rest = switch (left) {
    0 => 'hoje é o último dia do mês.',
    1 => 'falta 1 dia depois de hoje.',
    _ => 'faltam $left dias depois de hoje.',
  };
  return ('Seu mês até aqui', '${day[0].toUpperCase()}${day.substring(1)} · $rest');
}

/// O destaque verde é escuro nos dois temas: o conteúdo dele usa sempre os tons do tema escuro.
final _heroTheme = buildTheme(Brightness.dark);

/// "Livre para gastar": o saldo inicial do mês mais o que sobra depois de tudo o que está previsto e da
/// meta de investimentos (é o "Fim do mês previsto"). Em mês encerrado, só o resultado do mês.
class _FreeToSpendCard extends StatelessWidget {
  final MonthSummary summary;
  final YearMonth ym;
  final double base;
  final VoidCallback onExplain;
  const _FreeToSpendCard({required this.summary, required this.ym, required this.base, required this.onExplain});

  @override
  Widget build(BuildContext context) {
    final m = summary;
    final today = DateTime.now();
    final current = ym == YearMonth.fromDate(today);
    final free = m.closed ? m.balanceExpected : base + m.balanceExpected;
    final lastDay = ym.dateWithDay(31).day;
    final monthName = DateFormat('MMMM', 'pt_BR').format(ym.dateWithDay(1));
    final String title;
    final String text;
    // O que entra no cálculo: saldo inicial + MonthSummary.balanceExpected (entradas, com resgates de
    // caixinha, menos o previsto para sair). Em mês encerrado, só entradas menos o que saiu de fato.
    const expected = 'contas fixas e gastos variáveis (o orçado ou o já gasto, o que for maior), '
        'parcelas de dívidas e a meta de investimentos (ou o aporte feito, se for maior).';
    if (m.closed) {
      title = 'Sobrou em ${ym.name}';
      text = 'Entradas do mês, com resgates de caixinha, menos tudo o que saiu: gastos, parcelas e aportes.';
    } else if (current) {
      title = 'Livre para gastar até $lastDay de $monthName';
      text = 'Saldo inicial do mês mais as entradas, com resgates de caixinha, menos tudo o que está previsto sair: $expected';
    } else {
      title = 'Previsto para sobrar em ${ym.name}';
      text = 'Saldo inicial do mês mais as entradas previstas, com resgates de caixinha, menos tudo o que está previsto sair: $expected';
    }

    return Theme(
      data: _heroTheme,
      child: Builder(builder: (context) {
        final t = Theme.of(context).textTheme.apply(bodyColor: Colors.white, displayColor: Colors.white);
        const soft = Color(0xFFCFE3DB);
        return Card(
          elevation: 3,
          clipBehavior: Clip.antiAlias,
          child: Ink(
            decoration: const BoxDecoration(gradient: heroGradient),
            padding: const EdgeInsets.fromLTRB(24, 18, 24, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    children: [
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.account_balance_wallet_outlined, size: 18, color: soft),
                        const SizedBox(width: 8),
                        Flexible(child: Text(title, style: t.bodyLarge?.copyWith(color: soft, fontWeight: FontWeight.w500))),
                        InfoTip(term: m.closed ? 'Sobrou' : 'Livre para gastar', message: text),
                      ]),
                      if (!m.closed && m.pending > 0.004)
                        TextButton.icon(
                          onPressed: onExplain,
                          style: TextButton.styleFrom(
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                          ),
                          iconAlignment: IconAlignment.end,
                          icon: const Icon(Icons.arrow_forward, size: 16),
                          label: Text('Ainda falta sair ${brl(m.pending)}'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 18, runSpacing: 4, children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        brl(free),
                        style: t.displaySmall?.copyWith(
                          fontSize: 44,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -1.2,
                          color: free >= 0 ? null : const Color(0xFFFFCFCB),
                        ),
                      ),
                    ),
                    if (free < 0 && !m.closed)
                      Text('Falta dinheiro para tudo o que está previsto.', style: t.bodyMedium?.copyWith(color: soft)),
                  ]),
                ]),
                Padding(padding: const EdgeInsets.only(top: 24), child: IncomeSplitBar(summary: m)),
              ],
            ),
          ),
        );
      }),
    );
  }
}

/// Entrou, saiu, quanto há na conta e o saldo com que o mês começou.
class _FlowCard extends StatelessWidget {
  final MonthSummary summary;
  final YearMonth ym;
  final double base;
  final String openingSubtitle;
  final VoidCallback onEditOpening, onExplain;
  const _FlowCard({
    required this.summary,
    required this.ym,
    required this.base,
    required this.openingSubtitle,
    required this.onEditOpening,
    required this.onExplain,
  });

  @override
  Widget build(BuildContext context) {
    final m = summary;
    final scheme = Theme.of(context).colorScheme;
    final divider = Divider(height: 1, color: scheme.outlineVariant.withValues(alpha: 0.6));
    final spentShare = m.expensesBudget > 0
        ? '${(m.expensesActual / m.expensesBudget * 100).round()}% do orçado de ${brl(m.expensesBudget)}'
        : 'Gastos fixos e variáveis';
    return SectionCard(
      title: 'Seu mês em números',
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
      trailing: Text(
        m.closed ? 'mês encerrado' : 'previsto até ${dayMonth(ym.dateWithDay(31))}',
        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
      ),
      child: Column(children: [
        _FlowRow(
          icon: Icons.south_west,
          color: incomeColor,
          label: 'Entrou',
          subtitle: m.investWithdrawn > 0 ? 'Receitas + ${brl(m.investWithdrawn)} de resgates' : 'Receitas do mês',
          value: '+${brl(m.inflow)}',
          valueColor: incomeColor,
        ),
        divider,
        _FlowRow(
          icon: Icons.north_east,
          color: expenseColor,
          label: 'Saiu',
          subtitle: spentShare,
          value: '−${brl(m.expensesActual)}',
          valueColor: expenseColor,
        ),
        divider,
        _FlowRow(
          icon: Icons.account_balance_outlined,
          color: brandColor,
          label: m.closed ? 'Saldo no fim do mês' : 'Na conta agora',
          subtitle: m.closed ? 'Mês encerrado' : 'Fim do mês previsto: ${brl(base + m.balanceExpected)}',
          value: brl(base + m.balanceActual),
          onTap: m.closed ? null : onExplain,
          tooltip: 'O que ainda falta sair',
        ),
        divider,
        _FlowRow(
          icon: Icons.edit_outlined,
          color: brandColor,
          label: 'Saldo inicial',
          subtitle: openingSubtitle,
          value: brl(base),
          onTap: onEditOpening,
          tooltip: 'Editar o saldo do início do mês',
        ),
      ]),
    );
  }
}

class _FlowRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label, subtitle, value;
  final Color? valueColor;
  final VoidCallback? onTap;
  final String? tooltip;
  const _FlowRow({
    required this.icon,
    required this.color,
    required this.label,
    required this.subtitle,
    required this.value,
    this.valueColor,
    this.onTap,
    this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(children: [
        IconBadge(icon, color: color, size: 36, round: true),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
            Text(subtitle, style: t.bodySmall?.copyWith(color: muted), maxLines: 2, overflow: TextOverflow.ellipsis),
          ]),
        ),
        const SizedBox(width: 8),
        Text(value, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700, color: valueColor?.ink(context))),
      ]),
    );
    if (onTap == null) return row;
    return Tooltip(
      message: tooltip ?? '',
      child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(8), child: row),
    );
  }
}

/// Orçado x real de cada grupo, em colunas: fixos, variáveis, dívidas e investimentos.
class _GroupBudgetCard extends StatelessWidget {
  final MonthSummary summary;
  final ValueChanged<int> onNavigate;
  const _GroupBudgetCard({required this.summary, required this.onNavigate});

  @override
  Widget build(BuildContext context) {
    final m = summary;
    String spendNote(double actual, double budget) => budget <= 0
        ? 'Sem orçamento'
        : actual > budget + 0.005
            ? 'Estourou ${brl(actual - budget)}'
            : 'Restam ${brl(budget - actual)}';
    final groups = [
      _GroupBudget('Gastos fixos', Icons.home_outlined, brandColor, m.fixed.actual, m.fixed.budget,
          spendNote(m.fixed.actual, m.fixed.budget), m.fixed.budget > 0 && m.fixed.actual > m.fixed.budget + 0.005, () => onNavigate(2)),
      _GroupBudget('Gastos variáveis', Icons.shopping_bag_outlined, variableColor, m.variable.actual, m.variable.budget,
          spendNote(m.variable.actual, m.variable.budget), m.variable.budget > 0 && m.variable.actual > m.variable.budget + 0.005,
          () => onNavigate(2)),
      _GroupBudget(
          'Dívidas',
          Icons.credit_score,
          debtColor,
          m.debtPlanned,
          m.income,
          m.debtPlanned <= 0
              ? 'Nenhuma parcela no mês'
              : m.debtActual > m.debtPlanned + 0.005
                  ? 'Acima do previsto em ${brl(m.debtActual - m.debtPlanned)}'
                  : m.income > 0
                      ? '${pct1(m.debtPlanned / m.income)} da renda'
                      : 'Parcelas do mês',
          false,
          () => onNavigate(3),
          suffix: 'previstos'),
      _GroupBudget(
          'Investimentos',
          Icons.trending_up,
          investColor,
          m.investActual,
          m.investPlanned,
          m.investPlanned <= 0
              ? 'Sem meta'
              : m.investActual >= m.investPlanned - 0.005
                  ? 'Meta batida'
                  : 'Faltam ${brl(m.investPlanned - m.investActual)} para a meta',
          false,
          () => onNavigate(4)),
    ];
    return SectionCard(
      title: 'Orçamento e compromissos',
      subtitle: 'Como o mês está distribuído',
      trailing: TextButton.icon(
        onPressed: () => onNavigate(2),
        iconAlignment: IconAlignment.end,
        icon: const Icon(Icons.arrow_forward, size: 18),
        label: const Text('Abrir orçamento'),
      ),
      child: LayoutBuilder(builder: (context, c) {
        const spacing = 24.0;
        // 4 colunas, 2 ou 1: nunca 3 + 1.
        final cols = c.maxWidth >= 4 * 210 + 3 * spacing
            ? 4
            : c.maxWidth >= 2 * 210 + spacing
                ? 2
                : 1;
        final w = (c.maxWidth - spacing * (cols - 1)) / cols;
        final line = BorderSide(color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.6));
        return Wrap(spacing: spacing, runSpacing: 16, children: [
          for (final (i, g) in groups.indexed)
            Container(
              width: w,
              // Divisória só entre colunas da mesma linha.
              decoration: BoxDecoration(border: Border(right: (i + 1) % cols == 0 ? BorderSide.none : line)),
              child: g,
            ),
        ]);
      }),
    );
  }
}

class _GroupBudget extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final double actual, budget;
  final String note;
  final bool over;
  final VoidCallback onTap;

  /// No lugar de "de R$ X" (dívidas: o valor é o previsto e a barra é a parte da renda).
  final String? suffix;
  const _GroupBudget(this.label, this.icon, this.color, this.actual, this.budget, this.note, this.over, this.onTap,
      {this.suffix});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final ratio = budget > 0 ? (actual / budget).clamp(0.0, 1.0) : (actual > 0 ? 1.0 : 0.0);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 16, 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(icon, size: 18, color: color.ink(context)),
            const SizedBox(width: 8),
            Expanded(child: Text(label, style: const TextStyle(fontWeight: FontWeight.w500))),
          ]),
          const SizedBox(height: 8),
          Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.end, children: [
            Text(brl(actual), style: t.titleMedium?.copyWith(fontSize: 19, fontWeight: FontWeight.w700)),
            Text(suffix ?? 'de ${brl(budget)}', style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
          ]),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 8,
              color: over ? expenseColor : color,
              backgroundColor: scheme.surfaceContainerHighest,
            ),
          ),
          const SizedBox(height: 8),
          Text(note, style: t.bodySmall?.copyWith(color: over ? expenseColor.ink(context) : scheme.onSurfaceVariant)),
        ]),
      ),
    );
  }
}

class _CategoryPie extends StatefulWidget {
  final MonthSummary summary;
  const _CategoryPie({required this.summary});

  @override
  State<_CategoryPie> createState() => _CategoryPieState();
}

class _CategoryPieState extends State<_CategoryPie> {
  int? _touched;

  @override
  Widget build(BuildContext context) {
    final lines = [...widget.summary.fixed.lines, ...widget.summary.variable.lines].where((l) => l.actual > 0).toList()
      ..sort((a, b) => b.actual.compareTo(a.actual));
    final orphan = [...widget.summary.fixed.orphans, ...widget.summary.variable.orphans].fold(0.0, (s, o) => s + o.amount);
    final entries = <(String, double, Color)>[
      for (final l in lines) (l.category.name, l.actual, Color(l.category.color)),
      if (orphan > 0) ('Sem categoria', orphan, Colors.grey),
      if (widget.summary.debtActual > 0) ('Dívidas', widget.summary.debtActual, debtColor),
    ];
    final total = entries.fold(0.0, (s, e) => s + e.$2);
    if (total == 0) {
      return const EmptyState(icon: Icons.pie_chart_outline, message: 'Nenhum gasto lançado neste mês ainda.');
    }

    final pie = SizedBox(
      height: 200,
      width: 200,
      child: PieChart(PieChartData(
        sectionsSpace: 2,
        centerSpaceRadius: 50,
        pieTouchData: PieTouchData(touchCallback: (e, r) {
          setState(() => _touched = (e.isInterestedForInteractions ? r?.touchedSection?.touchedSectionIndex : null));
        }),
        sections: [
          for (var i = 0; i < entries.length; i++)
            PieChartSectionData(
              value: entries[i].$2,
              color: entries[i].$3,
              radius: _touched == i ? 48 : 40,
              title: entries[i].$2 / total >= 0.08 ? '${(entries[i].$2 / total * 100).round()}%' : '',
              titleStyle: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
            ),
        ],
      )),
    );

    final legend = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (var i = 0; i < entries.length; i++)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            Container(width: 10, height: 10, decoration: BoxDecoration(color: entries[i].$3, shape: BoxShape.circle)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(entries[i].$1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: _touched == i ? FontWeight.w700 : FontWeight.normal)),
            ),
            Text(brl(entries[i].$2)),
          ]),
        ),
    ]);

    return LayoutBuilder(
      builder: (context, c) => c.maxWidth > 480
          ? Row(children: [pie, const SizedBox(width: 24), Expanded(child: legend)])
          : Column(children: [pie, const SizedBox(height: 16), legend]),
    );
  }
}

/// Nota de 0 a 100 de saúde financeira do mês, com a leitura e o próximo passo.
class HealthScore {
  final int score;
  final List<(bool good, String text)> insights;

  /// A ação que mais ajuda agora, se houver.
  final String? next;
  HealthScore(this.score, this.insights, {this.next});

  String get label => score >= 80
      ? 'Muito saudável'
      : score >= 60
          ? 'Saudável'
          : score >= 40
              ? 'Pede atenção'
              : 'Hora de ajustar';

  String get text => score >= 80
      ? 'Você está no caminho certo.'
      : score >= 60
          ? 'O mês está sob controle, com espaço para melhorar.'
          : score >= 40
              ? 'Alguns pontos do mês estão apertados.'
              : 'As contas do mês precisam de ajuste.';

  static HealthScore of(MonthSummary m, double portfolio) {
    final insights = <(bool, String)>[];
    if (m.income <= 0) {
      return HealthScore(0, [(false, 'Cadastre suas receitas em Lançamentos › Receitas para calcular sua saúde financeira.')]);
    }
    // Parcelas pagas com resgate de caixinha não pesam no orçamento.
    final spent = m.fixed.expected + m.variable.expected + m.debtPlanned - m.investWithdrawn;
    final savingsRate = (m.income - spent) / m.income;
    final sScore = (savingsRate / 0.2).clamp(0.0, 1.0) * 40;
    insights.add(savingsRate >= 0
        ? (savingsRate >= 0.1, 'Você gasta ${pct1(savingsRate)} menos do que ganha.')
        : (false, 'Você gasta ${pct1(-savingsRate)} mais do que ganha.'));

    final debtRatio = m.debtPlanned / m.income;
    final dScore = (1 - (debtRatio / 0.3).clamp(0.0, 1.0)) * 25;
    if (m.debtPlanned > 0) {
      insights.add((debtRatio <= 0.15, 'Dívidas usam ${pct1(debtRatio)} da renda.'));
    }

    final budgeted = [...m.fixed.lines, ...m.variable.lines].where((l) => l.budget > 0).toList();
    final within = budgeted.where((l) => l.actual <= l.budget).length;
    final bScore = budgeted.isEmpty ? 10.0 : within / budgeted.length * 20;
    final over = budgeted.length - within;
    if (budgeted.isEmpty) {
      insights.add((false, 'Nenhuma categoria tem orçamento.'));
    } else if (over > 0) {
      insights.add((false, over == 1 ? '1 categoria acima do orçamento.' : '$over categorias acima do orçamento.'));
    } else {
      insights.add((true, 'Tudo dentro do orçamento.'));
    }

    final iScore = m.investPlanned > 0
        ? (m.investActual / m.investPlanned).clamp(0.0, 1.0) * 15
        : (portfolio > 0 ? 8.0 : 0.0);
    final gap = m.investPlanned - m.investActual;
    if (m.investPlanned > 0) {
      insights.add(gap > 0.005
          ? (false, 'Faltam ${brl(gap)} para a meta de aportes.')
          : (true, 'Meta de aportes do mês batida.'));
    }

    final free = m.income - spent - math.max(m.investPlanned, m.investActual);
    final next = m.closed
        ? null
        : savingsRate < 0
            ? 'Rever o previsto do mês: ele passa a renda em ${brl(spent - m.income)}.'
            : over > 0
                ? 'Rever ${over == 1 ? 'a categoria que passou' : 'as $over categorias que passaram'} do orçamento.'
                : budgeted.isEmpty
                    ? 'Definir orçamentos nas categorias para acompanhar seus limites.'
                    : m.investPlanned > 0 && gap > 0.005
                        ? 'Separar ${brl(gap)} para completar a meta de aportes do mês.'
                        : free > 0.005
                            ? 'Ainda sobram ${brl(free)} da renda deste mês para guardar ou investir.'
                            : null;

    return HealthScore((sScore + dScore + bScore + iScore).round().clamp(0, 100), insights, next: next);
  }
}

class _HealthCard extends StatelessWidget {
  final HealthScore health;
  const _HealthCard({required this.health});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurfaceVariant;
    final color = health.score >= 60 ? incomeColor : (health.score >= 40 ? debtColor : expenseColor);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Flexible(
              child: Text(
                'Saúde financeira',
                overflow: TextOverflow.ellipsis,
                style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            const InfoTip(
              term: 'Saúde financeira',
              message: 'Nota de 0 a 100 para o mês. Até 40 pontos pelo quanto sobra da renda (nota cheia ao sobrar 20%), '
                  'até 25 por dívidas pesarem pouco (zero a partir de 30% da renda), até 20 pelas categorias dentro '
                  'do orçamento e até 15 pela meta de aportes do mês.',
            ),
          ]),
          Text('Uma leitura simples do seu mês', style: t.bodySmall?.copyWith(color: muted)),
          const SizedBox(height: 16),
          Row(children: [
            Semantics(
              label: 'Nota ${health.score} de 100: ${health.label}',
              excludeSemantics: true,
              child: SizedBox(
                width: 104,
                height: 104,
                child: Stack(fit: StackFit.expand, children: [
                  Padding(
                    padding: const EdgeInsets.all(5),
                    child: CircularProgressIndicator(
                      value: health.score / 100,
                      strokeWidth: 10,
                      color: color,
                      backgroundColor: scheme.surfaceContainerHighest,
                    ),
                  ),
                  Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text('${health.score}', style: t.headlineMedium?.copyWith(fontWeight: FontWeight.w700, height: 1.1)),
                      Text('de 100', style: t.labelSmall?.copyWith(color: muted)),
                    ]),
                  ),
                ]),
              ),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(health.label, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700, color: color.ink(context))),
                const SizedBox(height: 2),
                Text(health.text, style: t.bodyMedium?.copyWith(color: muted)),
              ]),
            ),
          ]),
          if (health.next != null) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: scheme.secondaryContainer.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(children: [
                const IconBadge(Icons.auto_awesome_outlined, color: brandColor, size: 32, round: true),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Próximo passo', style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
                    Text(health.next!, style: t.bodyMedium?.copyWith(color: muted)),
                  ]),
                ),
              ]),
            ),
          ],
          const SizedBox(height: 14),
          for (final (good, text) in health.insights)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(
                  good ? Icons.check : Icons.schedule,
                  size: 18,
                  color: (good ? incomeColor : debtColor).ink(context),
                  semanticLabel: good ? 'Bom' : 'Atenção',
                ),
                const SizedBox(width: 10),
                Expanded(child: Text(text)),
              ]),
            ),
        ]),
      ),
    );
  }
}

/// "Precisa de você": contas atrasadas ou que vencem nos próximos 7 dias e lançamentos sem categoria,
/// cada um com sua ação. O que você marca como pago fica na lista (com "desfazer") até sair da tela.
class _NeedsYouCard extends StatefulWidget {
  final MonthSummary summary;
  final YearMonth ym;
  final ValueChanged<int> onNavigate;
  const _NeedsYouCard({required this.summary, required this.ym, required this.onNavigate});

  @override
  State<_NeedsYouCard> createState() => _NeedsYouCardState();
}

class _NeedsYouCardState extends State<_NeedsYouCard> {
  /// Itens marcados como pagos aqui (origem e mês), para mostrar "desfazer".
  final _done = <(Object, String)>{};

  static const _shown = 5;

  String _when(DueItem i, DateTime today) {
    final d = DateTime(i.date.year, i.date.month, i.date.day);
    final days = d.difference(DateTime(today.year, today.month, today.day)).inDays;
    return switch (days) {
      < -1 => 'Venceu há ${-days} dias',
      -1 => 'Venceu ontem',
      0 => 'Vence hoje',
      1 => 'Vence amanhã',
      _ => 'Vence em $days dias',
    };
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final today = DateTime.now();
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final thisMonth = YearMonth.fromDate(today);
    final open = upcomingBills(s.calc, today);
    final done = [
      for (final ym in [thisMonth, thisMonth.add(1)])
        ...dueItems(s.calc, ym).where((i) => i.paid && _done.contains((i.source, i.month.key))),
    ];
    final bills = [...open, ...done]..sort((a, b) => a.date.compareTo(b.date));
    final loose = uncategorized(widget.summary);
    final pending = open.length + (loose.isEmpty ? 0 : 1);

    Widget row({
      required IconData icon,
      required Color color,
      required String title,
      required String kind,
      String? status,
      Color? statusColor,
      required String amount,
      required Widget action,
      bool struck = false,
    }) =>
        Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(border: Border(top: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6)))),
          child: LayoutBuilder(builder: (context, c) {
            final narrow = c.maxWidth < 440;
            final value = Text(amount, style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w700));
            return Row(children: [
              IconBadge(icon, color: color, round: true),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    title,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w600, decoration: struck ? TextDecoration.lineThrough : null),
                  ),
                  Text.rich(
                    TextSpan(text: kind, children: [
                      if (status != null)
                        TextSpan(
                          text: ' · $status',
                          style: TextStyle(color: statusColor?.ink(context), fontWeight: FontWeight.w600),
                        ),
                    ]),
                    style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  if (narrow) value,
                ]),
              ),
              if (!narrow) ...[const SizedBox(width: 8), value],
              const SizedBox(width: 12),
              action,
            ]);
          }),
        );

    final rows = <Widget>[
      for (final i in bills.take(_shown))
        () {
          final key = (i.source, i.month.key);
          final kind = i.subtitle.split(' · ').first;
          if (i.paid) {
            return row(
              icon: Icons.check,
              color: incomeColor,
              title: i.title,
              kind: kind,
              status: 'marcada como paga',
              statusColor: incomeColor,
              amount: brl(i.amount),
              struck: true,
              action: TextButton.icon(
                onPressed: () {
                  s.toggleDue(i.source, i.month);
                  setState(() => _done.remove(key));
                },
                icon: const Icon(Icons.undo, size: 18),
                label: const Text('Desfazer'),
              ),
            );
          }
          final color = i.statusOn(today) == DueStatus.overdue ? expenseColor : debtColor;
          return row(
            icon: switch (i.kind) {
              DueKind.invoice => Icons.credit_card,
              DueKind.debt => Icons.account_balance_outlined,
              _ => Icons.receipt_long_outlined,
            },
            color: color,
            title: i.title,
            kind: kind,
            status: _when(i, today),
            statusColor: color,
            amount: brl(i.amount),
            action: OutlinedButton(
              onPressed: () {
                s.toggleDue(i.source, i.month);
                setState(() => _done.add(key));
              },
              child: const Text('Já paguei'),
            ),
          );
        }(),
      if (loose.isNotEmpty)
        row(
          icon: Icons.sell_outlined,
          color: debtColor,
          title: loose.length == 1 ? '1 gasto sem categoria' : '${loose.length} gastos sem categoria',
          kind: loose.any((e) => suggestCategory(s.data, e.description, exceptId: e.id) != null)
              ? 'Sugestões prontas pelo histórico'
              : 'Em ${widget.ym.name}',
          amount: brl([...widget.summary.fixed.orphans, ...widget.summary.variable.orphans].fold(0.0, (a, o) => a + o.amount)),
          action: FilledButton.tonal(onPressed: () => widget.onNavigate(2), child: const Text('Categorizar')),
        ),
    ];
    final hidden = bills.length - _shown;

    return SectionCard(
      title: 'Precisa de você',
      subtitle: pending == 0 ? 'Nada vence nos próximos 7 dias.' : 'O que pede atenção primeiro.',
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
      trailing: pending == 0
          ? const Pill('Tudo em dia', color: incomeColor, icon: Icons.check)
          : Pill(
              '$pending para resolver',
              color: open.any((i) => i.statusOn(today) == DueStatus.overdue) ? expenseColor : debtColor,
              icon: Icons.warning_amber_rounded,
            ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ...rows,
        DecoratedBox(
          decoration: BoxDecoration(border: Border(top: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6)))),
          child: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(children: [
              Expanded(
                child: Text(
                  hidden > 0
                      ? 'Mais $hidden ${hidden == 1 ? 'conta' : 'contas'} na Agenda.'
                      : 'Contas dos próximos 7 dias e gastos sem categoria.',
                  style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
              TextButton.icon(
                onPressed: () => widget.onNavigate(1),
                iconAlignment: IconAlignment.end,
                icon: const Icon(Icons.arrow_forward, size: 18),
                label: const Text('Ver agenda'),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// "Vence 02/12 · você paga 25/11" (ou "Vence dia 10 · fecha dia 3" quando paga no vencimento).
String _invoiceDates(CreditCard c, YearMonth ym) {
  final due = dueDateFor(ym, c);
  final pay = payDateFor(ym, c);
  if (pay == due) return 'Vence dia ${c.dueDay} · fecha dia ${c.closingDay}';
  return 'Vence ${dateBr(due)} · você paga ${dateBr(pay)}';
}

/// Fatura de um cartão no mês; com limite de gasto, mostra quanto já foi do limite.
class _InvoiceTile extends StatelessWidget {
  final CreditCard card;
  final YearMonth ym;
  final double spent;
  const _InvoiceTile({required this.card, required this.ym, required this.spent});

  @override
  Widget build(BuildContext context) {
    final limit = card.spendLimit;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: CircleAvatar(backgroundColor: Color(card.color), child: const Icon(Icons.credit_card, color: Colors.white, size: 18)),
        title: Text(card.name),
        subtitle: Text(_invoiceDates(card, ym)),
        trailing: Text(brl(spent), style: const TextStyle(fontWeight: FontWeight.w600)),
      ),
      if (limit != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: _LimitBar(spent: spent, limit: limit)),
    ]);
  }
}

class _InvoiceTotal extends StatelessWidget {
  final double spent;
  final double limit;
  const _InvoiceTotal({required this.spent, required this.limit});

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Divider(),
        Text('Cartões com limite', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 6),
        _LimitBar(spent: spent, limit: limit),
      ]);
}

/// "Gasto x limite": barra (laranja perto do limite, vermelha acima) e quanto resta ou passou.
class _LimitBar extends StatelessWidget {
  final double spent;
  final double limit;
  const _LimitBar({required this.spent, required this.limit});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final ratio = limit <= 0 ? 1.0 : spent / limit;
    final color = ratio > 1 ? expenseColor : (ratio >= 0.85 ? debtColor : incomeColor);
    final over = spent - limit;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: LinearProgressIndicator(
          value: ratio.clamp(0.0, 1.0),
          minHeight: 10,
          color: color,
          backgroundColor: color.withValues(alpha: 0.15),
        ),
      ),
      const SizedBox(height: 4),
      Row(children: [
        Expanded(
          child: Text(
            'Gastou ${brl(spent)} de ${brl(limit)} (${(ratio * 100).round()}%)',
            style: t.bodySmall,
          ),
        ),
        Text(
          over > 0 ? '${brl(over)} acima do limite' : 'restam ${brl(-over)}',
          style: t.bodySmall?.copyWith(color: color.ink(context), fontWeight: FontWeight.w600),
        ),
      ]),
    ]);
  }
}

/// O que o "Saldo previsto" ainda conta como saída no mês: orçado não gasto por categoria (com o
/// botão "Não vou gastar mais este mês"), dívidas a pagar e aporte que falta para a meta.
class _PendingDialog extends StatelessWidget {
  final YearMonth ym;
  const _PendingDialog({required this.ym});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final m = s.calc.month(ym);
    final t = Theme.of(context).textTheme;
    final muted = t.bodySmall?.color?.withValues(alpha: 0.75);
    final lines = m.unspentLines;
    final base = s.calc.openingBalance(ym) ?? 0;
    return AlertDialog(
      title: Text('O que ainda falta sair em ${ym.name}'),
      content: SizedBox(
        width: 520,
        child: m.pending <= 0.004
            ? const Text('Nada. O saldo previsto já é igual ao real até agora.')
            : ListView(shrinkWrap: true, children: [
                Text(
                  'O saldo previsto conta que você ainda vai gastar o que orçou e não gastou, pagar as dívidas '
                  'do mês e completar a meta de investimento. Se já não vai gastar mais em uma categoria, '
                  'tire esse valor só deste mês.',
                  style: t.bodySmall,
                ),
                const SizedBox(height: 12),
                for (final l in lines)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.circle, size: 14, color: Color(l.category.color)),
                    title: Text(l.category.name),
                    subtitle: Text('Orçado ${brl(l.budget)} · gasto ${brl(l.actual)}', style: TextStyle(color: muted)),
                    trailing: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, children: [
                      Text(brl(l.unspent), style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                      if (l.category.id == PurchasePlan.categoryId)
                        Tooltip(
                          message: 'Vem das parcelas dos planos de compra',
                          child: Icon(Icons.flag_outlined, size: 18, color: muted),
                        )
                      else
                        OutlinedButton(
                          onPressed: () => s.setCategoryBudget(l.category, l.actual, onlyMonth: ym),
                          child: const Text('Não vou gastar mais'),
                        ),
                    ]),
                  ),
                if (m.debtPending > 0.004)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.credit_score, size: 18, color: debtColor.ink(context)),
                    title: const Text('Dívidas'),
                    subtitle: Text('Parcelas do mês ainda não pagas (marque como pagas em Dívidas)', style: TextStyle(color: muted)),
                    trailing: Text(brl(m.debtPending), style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                  ),
                if (m.investPending > 0.004)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.trending_up, size: 18, color: investColor.ink(context)),
                    title: const Text('Investimentos'),
                    subtitle: Text(
                      'Falta para a meta de ${brl(m.investPlanned)} (lance os aportes em Investimentos)',
                      style: TextStyle(color: muted),
                    ),
                    trailing: Text(brl(m.investPending), style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                  ),
                const Divider(),
                for (final (label, value, bold) in [
                  ('Real até agora', base + m.balanceActual, false),
                  ('Ainda a sair', -m.pending, false),
                  ('Saldo previsto', base + m.balanceExpected, true),
                ])
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(children: [
                      Expanded(child: Text(label, style: bold ? const TextStyle(fontWeight: FontWeight.w600) : null)),
                      Text(
                        brl(value),
                        style: TextStyle(
                          fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
                          color: bold ? (value >= 0 ? incomeColor.ink(context) : expenseColor.ink(context)) : null,
                        ),
                      ),
                    ]),
                  ),
              ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Fechar'))],
    );
  }
}
