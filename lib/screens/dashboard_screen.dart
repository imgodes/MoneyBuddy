import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../logic/agenda.dart';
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
      base: base,
      openingSubtitle: opening == null
          ? 'Toque para informar o saldo da conta'
          : informed
              ? 'Informado por você'
              : 'Calculado do mês anterior',
      onEditOpening: () => editOpeningBalance(context, s, ym),
      onExplain: showPending,
      ),
    );
    final needs = KeyedSubtree(key: TourKeys.homeNeeds, child: _NeedsYouCard(summary: m, ym: ym, onNavigate: onNavigate));
    final healthCard = SectionCard(child: _HealthCard(health: health));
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

    const gap = SizedBox(width: 12, height: 12);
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
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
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
  if (ym != YearMonth.fromDate(today)) return ('Início', null);
  final day = DateFormat("EEEE, d 'de' MMMM", 'pt_BR').format(today);
  final left = ym.dateWithDay(31).day - today.day;
  final rest = switch (left) {
    0 => 'último dia do mês',
    1 => 'falta 1 dia para o mês acabar',
    _ => 'faltam $left dias para o mês acabar',
  };
  return ('Olá! Este é o seu mês até aqui', '${day[0].toUpperCase()}${day.substring(1)} · $rest');
}

/// Círculo colorido com ícone, usado nas linhas do Início.
class _IconDot extends StatelessWidget {
  final IconData icon;
  final Color color;
  const _IconDot(this.icon, this.color);

  @override
  Widget build(BuildContext context) => Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(color: color.withValues(alpha: 0.15), shape: BoxShape.circle),
        child: Icon(icon, color: color, size: 20),
      );
}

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
    final t = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final today = DateTime.now();
    final current = ym == YearMonth.fromDate(today);
    final free = m.closed ? m.balanceExpected : base + m.balanceExpected;
    final color = free >= 0 ? incomeColor : expenseColor;
    final lastDay = ym.dateWithDay(31).day;
    final monthName = DateFormat('MMMM', 'pt_BR').format(ym.dateWithDay(1));
    final String title;
    final String text;
    // O que entra no cálculo: saldo inicial + MonthSummary.balanceExpected (entradas, com resgates de
    // caixinha, menos o previsto para sair). Em mês encerrado, só entradas menos o que saiu de fato.
    const expected = 'contas fixas e gastos variáveis (o orçado ou o já gasto, o que for maior), '
        'parcelas de dívidas e a meta de investimentos (ou o aporte feito, se for maior).';
    if (m.closed) {
      title = 'Sobrou em ${ym.label}';
      text = 'Entradas do mês, com resgates de caixinha, menos tudo o que saiu: gastos, parcelas e aportes.';
    } else if (current) {
      title = 'Livre para gastar até $lastDay de $monthName';
      text = 'Saldo inicial do mês mais as entradas, com resgates de caixinha, menos tudo o que está previsto sair: $expected';
    } else {
      title = 'Previsto para sobrar em ${ym.label}';
      text = 'Saldo inicial do mês mais as entradas previstas, com resgates de caixinha, menos tudo o que está previsto sair: $expected';
    }
    final daysLeft = lastDay - today.day + 1;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(Icons.savings_outlined, size: 18, color: incomeColor),
            const SizedBox(width: 8),
            Flexible(child: Text(title, style: t.bodyMedium?.copyWith(color: muted, fontWeight: FontWeight.w500))),
            InfoTip(term: m.closed ? 'Sobrou' : 'Livre para gastar', message: text),
          ]),
          const SizedBox(height: 8),
          Wrap(crossAxisAlignment: WrapCrossAlignment.end, spacing: 16, runSpacing: 4, children: [
            Text(brl(free), style: t.displaySmall?.copyWith(fontWeight: FontWeight.w600, color: color)),
            if (current && free > 0)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text.rich(TextSpan(style: t.titleMedium?.copyWith(color: muted), children: [
                  const TextSpan(text: '≈ '),
                  TextSpan(
                    text: '${brl(free / daysLeft)} por dia',
                    style: TextStyle(color: t.bodyMedium?.color, fontWeight: FontWeight.w600),
                  ),
                ])),
              ),
          ]),
          if (!m.closed && m.pending > 0.004)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: onExplain,
                style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4)),
                icon: const Icon(Icons.info_outline, size: 18),
                label: Text('Ainda falta sair ${brl(m.pending)}'),
              ),
            ),
          ]),
          Padding(padding: const EdgeInsets.only(top: 12), child: IncomeSplitBar(summary: m)),
        ]),
      ),
    );
  }
}

/// Entrou, saiu, quanto há na conta e o saldo com que o mês começou.
class _FlowCard extends StatelessWidget {
  final MonthSummary summary;
  final double base;
  final String openingSubtitle;
  final VoidCallback onEditOpening;
  final VoidCallback onExplain;
  const _FlowCard({
    required this.summary,
    required this.base,
    required this.openingSubtitle,
    required this.onEditOpening,
    required this.onExplain,
  });

  @override
  Widget build(BuildContext context) {
    final m = summary;
    final divider = Divider(height: 1, color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.5));
    final spentShare = m.expensesBudget > 0 ? '${(m.expensesActual / m.expensesBudget * 100).round()}% do orçado de ${brl(m.expensesBudget)}' : 'Gastos fixos e variáveis';
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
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
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            label: m.closed ? 'Saldo no fim do mês' : 'Na conta agora',
            subtitle: m.closed ? 'Mês encerrado' : 'Fim do mês: ${brl(base + m.balanceExpected)} previsto',
            value: brl(base + m.balanceActual),
            onTap: m.closed ? null : onExplain,
            actionIcon: Icons.info_outline,
            tooltip: 'O que ainda falta sair',
          ),
          divider,
          _FlowRow(
            icon: Icons.flag_outlined,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            label: 'Saldo inicial',
            subtitle: openingSubtitle,
            value: brl(base),
            onTap: onEditOpening,
            actionIcon: Icons.edit_outlined,
            tooltip: 'Editar o saldo do início do mês',
          ),
        ]),
      ),
    );
  }
}

class _FlowRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label, subtitle, value;
  final Color? valueColor;
  final VoidCallback? onTap;
  final IconData? actionIcon;
  final String? tooltip;
  const _FlowRow({
    required this.icon,
    required this.color,
    required this.label,
    required this.subtitle,
    required this.value,
    this.valueColor,
    this.onTap,
    this.actionIcon,
    this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(children: [
        _IconDot(icon, color),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: t.bodyMedium?.copyWith(color: muted)),
            Text(subtitle, style: t.bodySmall?.copyWith(color: muted), maxLines: 2, overflow: TextOverflow.ellipsis),
          ]),
        ),
        const SizedBox(width: 8),
        Text(value, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600, color: valueColor)),
        if (onTap != null && actionIcon != null) ...[
          const SizedBox(width: 6),
          Tooltip(message: tooltip ?? '', child: Icon(actionIcon, size: 16, color: muted)),
        ],
      ]),
    );
    if (onTap == null) return row;
    return InkWell(onTap: onTap, borderRadius: BorderRadius.circular(8), child: row);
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
          m.debtActual,
          m.debtPlanned,
          m.debtPlanned <= 0
              ? 'Nenhuma parcela no mês'
              : m.debtActual > m.debtPlanned + 0.005
                  ? 'Acima do previsto em ${brl(m.debtActual - m.debtPlanned)}'
                  : 'Dentro do previsto',
          false,
          () => onNavigate(3)),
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
      title: 'Orçamento do mês',
      trailing: TextButton.icon(
        onPressed: () => onNavigate(2),
        iconAlignment: IconAlignment.end,
        icon: const Icon(Icons.arrow_forward, size: 18),
        label: const Text('Ver por categoria'),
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
        return Wrap(spacing: spacing, runSpacing: 16, children: [
          for (final g in groups) SizedBox(width: w, child: g),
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
  const _GroupBudget(this.label, this.icon, this.color, this.actual, this.budget, this.note, this.over, this.onTap);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final ratio = budget > 0 ? (actual / budget).clamp(0.0, 1.0) : (actual > 0 ? 1.0 : 0.0);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 8),
            Expanded(child: Text(label, style: const TextStyle(fontWeight: FontWeight.w500))),
          ]),
          const SizedBox(height: 8),
          Text.rich(TextSpan(children: [
            TextSpan(text: brl(actual), style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
            TextSpan(text: '  de ${brl(budget)}', style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
          ])),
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
          Text(note, style: t.bodySmall?.copyWith(color: over ? expenseColor : scheme.onSurfaceVariant)),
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

/// Nota de 0 a 100 de saúde financeira do mês, com dicas.
class HealthScore {
  final int score;
  final List<(bool good, String text)> insights;
  HealthScore(this.score, this.insights);

  String get label => score >= 80
      ? 'A todo vapor!'
      : score >= 60
          ? 'Rota certa'
          : score >= 40
              ? 'Atenção'
              : 'Hora de ajustar';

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
        ? (savingsRate >= 0.1, 'Você está gastando ${pct(savingsRate)} a menos do que ganha.')
        : (false, 'Você está gastando ${pct(-savingsRate)} a MAIS do que ganha.'));

    final debtRatio = m.debtPlanned / m.income;
    final dScore = (1 - (debtRatio / 0.3).clamp(0.0, 1.0)) * 25;
    if (m.debtPlanned > 0) {
      insights.add((debtRatio <= 0.15, 'Dívidas comprometem ${pct(debtRatio)} da sua renda.'));
    }

    final budgeted = [...m.fixed.lines, ...m.variable.lines].where((l) => l.budget > 0).toList();
    final within = budgeted.where((l) => l.actual <= l.budget).length;
    final bScore = budgeted.isEmpty ? 10.0 : within / budgeted.length * 20;
    if (budgeted.isEmpty) {
      insights.add((false, 'Defina orçamentos nas categorias para acompanhar seus limites.'));
    } else if (within < budgeted.length) {
      insights.add((false, '${budgeted.length - within} categoria(s) acima do orçamento.'));
    } else {
      insights.add((true, 'Todas as categorias dentro do orçamento.'));
    }

    final iScore = m.investPlanned > 0
        ? (m.investActual / m.investPlanned).clamp(0.0, 1.0) * 15
        : (portfolio > 0 ? 8.0 : 0.0);
    if (m.investPlanned > 0 && m.investActual < m.investPlanned) {
      insights.add((false, 'Faltam ${brl(m.investPlanned - m.investActual)} para a meta de aportes do mês.'));
    }
    final free = m.income - spent - math.max(m.investPlanned, m.investActual);
    if (free > 0) insights.add((true, 'Potencial de investir mais ${brl(free)} neste mês.'));

    return HealthScore((sScore + dScore + bScore + iScore).round().clamp(0, 100), insights);
  }
}

class _HealthCard extends StatelessWidget {
  final HealthScore health;
  const _HealthCard({required this.health});

  static const _colors = [Color(0xFFC0504D), Color(0xFFE08A3C), Color(0xFFF2C94C), Color(0xFF6FBF73), Color(0xFF5B8DEF)];

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final band = _colors[(health.score / 20).floor().clamp(0, _colors.length - 1)];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
          child: Row(children: [
            Flexible(
              child: Text(
                'Saúde financeira',
                overflow: TextOverflow.ellipsis,
                style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            const InfoTip(
              term: 'Saúde financeira',
              message: 'Nota de 0 a 100 para o mês. Até 40 pontos pelo quanto sobra da renda (nota cheia ao sobrar 20%), '
                  'até 25 por dívidas pesarem pouco (zero a partir de 30% da renda), até 20 pelas categorias dentro '
                  'do orçamento e até 15 pela meta de aportes do mês.',
            ),
          ]),
        ),
        Text('de 0 a 100', style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
      ]),
      const SizedBox(height: 8),
      Wrap(crossAxisAlignment: WrapCrossAlignment.end, spacing: 12, children: [
        Text('${health.score}', style: t.displaySmall?.copyWith(fontWeight: FontWeight.w600)),
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(
            health.label,
            style: t.titleMedium?.copyWith(fontWeight: FontWeight.w500, color: Color.lerp(band, scheme.onSurface, 0.35)),
          ),
        ),
      ]),
      const SizedBox(height: 12),
      Semantics(
        label: 'Nota ${health.score} de 100: ${health.label}',
        child: SizedBox(
          height: 16,
          child: LayoutBuilder(builder: (context, c) {
            final x = c.maxWidth * health.score / 100;
            return Stack(clipBehavior: Clip.none, children: [
              Positioned(
                left: 0,
                right: 0,
                top: 4,
                height: 8,
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (var i = 0; i < _colors.length; i++) ...[
                    if (i > 0) const SizedBox(width: 3),
                    Expanded(
                      child: DecoratedBox(
                        decoration: BoxDecoration(color: _colors[i], borderRadius: BorderRadius.circular(4)),
                      ),
                    ),
                  ],
                ]),
              ),
              Positioned(
                left: (x - 2).clamp(0.0, c.maxWidth - 4),
                top: 0,
                width: 4,
                height: 16,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.onSurface,
                    borderRadius: BorderRadius.circular(2),
                    border: Border.all(color: scheme.surfaceContainerLowest, width: 1),
                  ),
                ),
              ),
            ]);
          }),
        ),
      ),
      const SizedBox(height: 16),
      for (final i in health.insights)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(i.$1 ? Icons.check_circle_outline : Icons.warning_amber_rounded,
                size: 18, color: i.$1 ? incomeColor : debtColor),
            const SizedBox(width: 8),
            Expanded(child: Text(i.$2)),
          ]),
        ),
    ]);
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

  static const _shown = 6;

  String _when(DueItem i, DateTime today) {
    final d = DateTime(i.date.year, i.date.month, i.date.day);
    final days = d.difference(DateTime(today.year, today.month, today.day)).inDays;
    final date = DateFormat('dd/MM').format(i.date);
    return switch (days) {
      < -1 => 'Venceu há ${-days} dias · $date',
      -1 => 'Venceu ontem · $date',
      0 => 'Vence hoje',
      1 => 'Vence amanhã',
      _ => 'Vence em $days dias · $date',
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
      required String subtitle,
      required Color subtitleColor,
      String? amount,
      required Widget action,
      bool struck = false,
    }) =>
        Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(border: Border(top: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)))),
          child: Row(children: [
            _IconDot(icon, color),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  title,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: FontWeight.w500, decoration: struck ? TextDecoration.lineThrough : null),
                ),
                Text(subtitle, style: t.bodySmall?.copyWith(color: subtitleColor, fontWeight: FontWeight.w500)),
              ]),
            ),
            if (amount != null) ...[
              const SizedBox(width: 8),
              Text(amount, style: const TextStyle(fontWeight: FontWeight.w600)),
            ],
            const SizedBox(width: 12),
            SizedBox(width: 150, child: action),
          ]),
        );

    final rows = <Widget>[
      for (final i in bills.take(_shown))
        () {
          final key = (i.source, i.month.key);
          if (i.paid) {
            return row(
              icon: Icons.check_circle,
              color: incomeColor,
              title: i.title,
              subtitle: 'Marcado como pago',
              subtitleColor: scheme.onSurfaceVariant,
              amount: brl(i.amount),
              struck: true,
              action: FilledButton.tonalIcon(
                onPressed: () {
                  s.toggleDue(i.source, i.month);
                  setState(() => _done.remove(key));
                },
                icon: const Icon(Icons.undo, size: 18),
                label: const Text('Desfazer'),
              ),
            );
          }
          final overdue = i.statusOn(today) == DueStatus.overdue;
          final color = overdue ? expenseColor : debtColor;
          return row(
            icon: overdue
                ? Icons.warning_amber_rounded
                : i.kind == DueKind.invoice
                    ? Icons.credit_card
                    : Icons.schedule,
            color: color,
            title: i.title,
            subtitle: _when(i, today),
            subtitleColor: overdue ? expenseColor : scheme.onSurfaceVariant,
            amount: brl(i.amount),
            action: OutlinedButton(
              onPressed: () {
                s.toggleDue(i.source, i.month);
                setState(() => _done.add(key));
              },
              child: const Text('Paguei'),
            ),
          );
        }(),
      if (loose.isNotEmpty)
        row(
          icon: Icons.category_outlined,
          color: scheme.onSurfaceVariant,
          title: loose.length == 1 ? '1 lançamento sem categoria' : '${loose.length} lançamentos sem categoria',
          subtitle: 'Em ${widget.ym.label}',
          subtitleColor: scheme.onSurfaceVariant,
          action: OutlinedButton(onPressed: () => widget.onNavigate(2), child: const Text('Categorizar')),
        ),
    ];

    return SectionCard(
      title: 'Precisa de você',
      trailing: TextButton.icon(
        onPressed: () => widget.onNavigate(1),
        iconAlignment: IconAlignment.end,
        icon: const Icon(Icons.arrow_forward, size: 18),
        label: const Text('Ver agenda'),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(
          pending == 0
              ? 'Tudo em dia. Nada vence nos próximos 7 dias.'
              : pending == 1
                  ? '1 coisa para resolver'
                  : '$pending coisas para resolver',
          style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 8),
        ...rows,
        if (bills.length > _shown)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('+ ${bills.length - _shown} na agenda', style: t.bodySmall),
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
          style: t.bodySmall?.copyWith(color: color, fontWeight: FontWeight.w600),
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
      title: Text('O que ainda falta sair em ${ym.label}'),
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
                    leading: const Icon(Icons.credit_score, size: 18, color: debtColor),
                    title: const Text('Dívidas'),
                    subtitle: Text('Parcelas do mês ainda não pagas (marque como pagas em Dívidas)', style: TextStyle(color: muted)),
                    trailing: Text(brl(m.debtPending), style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                  ),
                if (m.investPending > 0.004)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.trending_up, size: 18, color: investColor),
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
                          color: bold ? (value >= 0 ? incomeColor : expenseColor) : null,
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
