import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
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

Future<void> _editOpening(BuildContext context, AppState s, YearMonth ym, double? current, bool informed) async {
  final v = await askMoney(
    context,
    'Saldo da conta no início de ${ym.label}',
    initial: current,
    allowNegative: true,
    message: 'Quanto havia na conta corrente no primeiro dia do mês, antes de entrar o salário e de pagar as contas.\n'
        'Os meses seguintes são calculados a partir dele (saldo inicial + receitas − saídas).',
    extraAction: informed
        ? Builder(builder: (c) => TextButton(onPressed: () => Navigator.pop(c, double.nan), child: const Text('Remover')))
        : null,
  );
  if (v == null) return;
  s.setOpeningBalance(ym, v.isNaN ? null : v);
}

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

    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth >= 900;
      final left = <Widget>[
        TileGrid(minTileWidth: 145, children: [
          StatTile(
            label: 'Receitas',
            value: m.income,
            color: incomeColor,
            icon: Icons.south_west,
            subtitle: m.investWithdrawn > 0 ? '+ ${brl(m.investWithdrawn)} de resgates das caixinhas' : null,
          ),
          StatTile(
            label: 'Gastos',
            value: m.expensesActual,
            color: expenseColor,
            icon: Icons.north_east,
            subtitle: 'Orçado ${brl(m.expensesBudget)}',
          ),
          StatTile(label: 'Dívidas', value: m.debtActual, color: debtColor, icon: Icons.credit_score),
          StatTile(
            label: 'Investido no mês',
            value: m.investActual,
            color: investColor,
            icon: Icons.trending_up,
            subtitle: 'Meta ${brl(m.investPlanned)}',
          ),
          StatTile(
            label: 'Saldo inicial',
            value: base,
            icon: Icons.account_balance_outlined,
            subtitle: opening == null
                ? 'Toque para informar o saldo da conta'
                : informed
                    ? 'Informado por você'
                    : 'Calculado do mês anterior',
            onTap: () => _editOpening(context, s, ym, opening, informed),
          ),
          StatTile(
            label: 'Saldo previsto',
            value: base + m.balanceExpected,
            color: base + m.balanceExpected >= 0 ? incomeColor : expenseColor,
            icon: Icons.account_balance_wallet_outlined,
            subtitle: m.closed
                ? 'Mês encerrado: igual ao real'
                : m.pending > 0.004
                    ? 'Real ${brl(base + m.balanceActual)} · falta sair ${brl(m.pending)}'
                    : 'Real até agora ${brl(base + m.balanceActual)}',
            actionIcon: Icons.info_outline,
            onTap: m.closed ? null : () => showDialog<void>(context: context, builder: (_) => _PendingDialog(ym: ym)),
          ),
        ]),
        const SizedBox(height: 16),
        BudgetSummaryCard(summary: m),
        const SizedBox(height: 16),
        SectionCard(
          title: 'Orçado x Real',
          child: Column(children: [
            _GroupRow('Gastos Fixos', Icons.home_outlined, m.fixed.actual, m.fixed.budget, brandColor, () => onNavigate(2)),
            _GroupRow('Gastos Variáveis', Icons.shopping_bag_outlined, m.variable.actual, m.variable.budget, variableColor,
                () => onNavigate(2)),
            _GroupRow('Dívidas', Icons.credit_score, m.debtActual, m.debtPlanned, debtColor, () => onNavigate(3)),
            _GroupRow('Investimentos', Icons.trending_up, m.investActual, m.investPlanned, investColor, () => onNavigate(4),
                higherIsBetter: true),
          ]),
        ),
        const SizedBox(height: 16),
        CategoryBudgetCard(summary: m),
        const SizedBox(height: 16),
        SectionCard(title: 'Para onde vai o dinheiro', child: _CategoryPie(summary: m)),
      ];

      final upcoming = upcomingBills(calc, DateTime.now());
      final right = <Widget>[
        _UpcomingCard(items: upcoming, onSeeAll: () => onNavigate(1)),
        const SizedBox(height: 16),
        SectionCard(child: _HealthCard(health: health)),
        const SizedBox(height: 16),
        SectionCard(
          title: 'Faturas deste mês',
          child: invoiceCards.isEmpty
              ? const Text('Nenhum gasto em cartão neste mês.')
              : Column(children: [
                  for (final c in invoiceCards) _InvoiceTile(card: c, ym: ym, spent: invoices[c] ?? 0),
                  if (limited.length > 1) _InvoiceTotal(spent: limitedSpent, limit: limitedTotal),
                ]),
        ),
        const SizedBox(height: 16),
        InstallmentsCard(summary: installments, timeline: timeline),
      ];

      return SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1300),
            child: wide
                ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(flex: 3, child: Column(children: left)),
                    const SizedBox(width: 16),
                    Expanded(flex: 2, child: Column(children: right)),
                  ])
                : Column(children: [...right.take(3), const SizedBox(height: 16), ...left, const SizedBox(height: 16), ...right.skip(4)]),
          ),
        ),
      );
    });
  }
}

class _GroupRow extends StatelessWidget {
  final String label;
  final IconData icon;
  final double actual, budget;
  final Color color;
  final VoidCallback onTap;
  final bool higherIsBetter;

  const _GroupRow(this.label, this.icon, this.actual, this.budget, this.color, this.onTap, {this.higherIsBetter = false});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Row(children: [
          CircleAvatar(radius: 18, backgroundColor: color.withValues(alpha: 0.12), child: Icon(icon, color: color, size: 18)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              higherIsBetter
                  ? _ContributionBar(actual: actual, goal: budget, color: color)
                  : BudgetBar(actual: actual, budget: budget, color: color, compact: true),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _ContributionBar extends StatelessWidget {
  final double actual, goal;
  final Color color;
  const _ContributionBar({required this.actual, required this.goal, required this.color});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme.bodySmall;
    final ratio = goal > 0 ? (actual / goal).clamp(0.0, 1.0) : 0.0;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: LinearProgressIndicator(value: ratio, minHeight: 5, color: color, backgroundColor: color.withValues(alpha: 0.12)),
      ),
      const SizedBox(height: 4),
      Row(children: [
        Expanded(
          child: Text(
            goal > 0 && actual < goal ? 'Aportado: ${brl(actual)}  (falta ${brl(goal - actual)})' : 'Aportado: ${brl(actual)}',
            style: t,
          ),
        ),
        Text(goal > 0 ? 'Meta: ${brl(goal)}' : 'Sem meta', style: t?.copyWith(color: brandColor)),
      ]),
    ]);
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

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Text('Saúde financeira', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
      const SizedBox(height: 12),
      SizedBox(
        width: 220,
        height: 120,
        child: CustomPaint(
          painter: _GaugePainter(health.score / 100, Theme.of(context).colorScheme.surfaceContainerHighest),
          child: Align(
            alignment: const Alignment(0, 0.7),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('${health.score}', style: const TextStyle(fontSize: 36, fontWeight: FontWeight.w700)),
              Text(health.label, style: const TextStyle(fontWeight: FontWeight.w500)),
            ]),
          ),
        ),
      ),
      const SizedBox(height: 12),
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

class _GaugePainter extends CustomPainter {
  final double value;
  final Color track;
  _GaugePainter(this.value, this.track);

  static const _colors = [Color(0xFFC0504D), Color(0xFFE08A3C), Color(0xFFF2C94C), Color(0xFF6FBF73), Color(0xFF5B8DEF)];

  @override
  void paint(Canvas canvas, Size size) {
    final r = math.min(size.width / 2, size.height) - 10;
    final center = Offset(size.width / 2, size.height - 4);
    final rect = Rect.fromCircle(center: center, radius: r);
    const stroke = 14.0;
    final seg = math.pi / _colors.length;
    for (var i = 0; i < _colors.length; i++) {
      final p = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.butt
        ..color = _colors[i];
      canvas.drawArc(rect, math.pi + i * seg + 0.03, seg - 0.06, false, p);
    }
    final a = math.pi + math.pi * value.clamp(0.0, 1.0);
    final knob = center + Offset(math.cos(a), math.sin(a)) * r;
    canvas.drawCircle(knob, 9, Paint()..color = Colors.white);
    canvas.drawCircle(knob, 9, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = track);
  }

  @override
  bool shouldRepaint(_GaugePainter old) => old.value != value;
}

class _UpcomingCard extends StatelessWidget {
  final List<DueItem> items;
  final VoidCallback onSeeAll;
  const _UpcomingCard({required this.items, required this.onSeeAll});

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    final overdue = items.where((i) => i.statusOn(today) == DueStatus.overdue).length;
    final t = Theme.of(context).textTheme;
    return SectionCard(
      title: 'Próximos vencimentos',
      trailing: TextButton(onPressed: onSeeAll, child: const Text('Ver agenda')),
      child: items.isEmpty
          ? const Text('Nenhuma conta em aberto nos próximos 7 dias. 🎉')
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (overdue > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text('$overdue conta(s) atrasada(s)!', style: const TextStyle(color: expenseColor, fontWeight: FontWeight.w600)),
                ),
              for (final i in items.take(6))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(children: [
                    Container(
                      width: 44,
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      decoration: BoxDecoration(
                        color: (i.statusOn(today) == DueStatus.overdue ? expenseColor : debtColor).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(children: [
                        Text('${i.date.day}', style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text(YearMonth.fromDate(i.date).shortLabel.split('/').first, style: t.labelSmall),
                      ]),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(i.title, overflow: TextOverflow.ellipsis),
                        Text(i.subtitle, style: t.bodySmall, overflow: TextOverflow.ellipsis),
                      ]),
                    ),
                    Text(brl(i.amount), style: const TextStyle(fontWeight: FontWeight.w600)),
                  ]),
                ),
              if (items.length > 6) Text('+ ${items.length - 6} outras', style: t.bodySmall),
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
