import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../logic/financing.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/month.dart';
import '../widgets/common.dart';
import 'scenario_tab.dart';
import 'tour.dart';

/// Título e subtítulo de Dívidas no cabeçalho da janela larga.
const debtsHeader = ('Dívidas', 'Quanto falta e quando você fica livre');

IconData _iconFor(Debt d) {
  final n = d.name.toLowerCase();
  bool has(List<String> words) => words.any(n.contains);
  if (has(['carro', 'moto', 'veículo', 'veiculo'])) return Icons.directions_car_outlined;
  if (has(['casa', 'imóvel', 'imovel', 'apartamento'])) return Icons.home_outlined;
  if (has(['estud', 'faculdade', 'fies'])) return Icons.school_outlined;
  return Icons.account_balance_outlined;
}

class DebtsScreen extends StatelessWidget {
  /// Troca a aba do app (usado no aviso do "E se eu adiantar?" para abrir Futuro).
  final ValueChanged<int>? onNavigate;
  const DebtsScreen({super.key, this.onNavigate});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final ym = s.selectedMonth;
    final debts = [...s.data.debts]..sort((a, b) => a.lastMonth.compareTo(b.lastMonth));
    final active = debts.where((d) => d.lastMonth >= ym).toList();
    final finished = debts.where((d) => d.lastMonth < ym).toList();

    final add = SizedBox(
      height: 56,
      child: OutlinedButton.icon(
        style: OutlinedButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
        onPressed: () => showFormSheet(context, const DebtForm()),
        icon: const Icon(Icons.add),
        label: const Text('Adicionar dívida'),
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
                if (debts.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: EmptyState(
                        icon: Icons.credit_score_outlined,
                        tint: debtColor,
                        title: 'Nenhuma dívida cadastrada',
                        message: 'Cadastre financiamentos, empréstimos e acordos para ver em que mês fica livre '
                            'e quanto economiza adiantando parcelas. Sem dívidas? Melhor ainda: esta tela fica assim.',
                        action: FilledButton.icon(
                          onPressed: () => showFormSheet(context, const DebtForm()),
                          icon: const Icon(Icons.add),
                          label: const Text('Adicionar dívida'),
                        ),
                      ),
                    ),
                  )
                else
                  KeyedSubtree(key: TourKeys.debtsOverview, child: _Overview(active: active, ym: ym)),
                const SizedBox(height: 12),
                if (active.isNotEmpty)
                  LayoutBuilder(
                    builder: (context, c) {
                      final cols = c.maxWidth >= 860 ? 2 : 1;
                      final w = (c.maxWidth - 12 * (cols - 1)) / cols;
                      return Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          for (final d in active)
                            SizedBox(
                              width: w,
                              child: _DebtCard(debt: d, ym: ym, onNavigate: onNavigate),
                            ),
                        ],
                      );
                    },
                  ),
                if (debts.isNotEmpty) ...[const SizedBox(height: 12), add],
                if (finished.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  Text('Quitadas', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  Card(
                    child: Column(
                      children: [
                        for (final d in finished)
                          ListTile(
                            leading: Icon(Icons.check_circle, color: incomeColor.ink(context)),
                            title: Text(d.name),
                            subtitle: Text(
                              'Quitada em ${d.lastMonth.name} · ${d.totalInstallments} parcelas'
                              '${d.financing == null ? ' de ${brl(d.monthlyPayment)}' : ''}',
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => showFormSheet(context, DebtForm(debt: d)),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// "Livre de dívidas em", parcelas do mês, quanto ainda deve e a linha do tempo de cada dívida.
class _Overview extends StatelessWidget {
  final List<Debt> active;
  final YearMonth ym;
  const _Overview({required this.active, required this.ym});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final planned = s.calc.debtPlanned(ym);
    final paid = s.calc.debtActual(ym);
    final income = s.calc.income(ym);
    final remaining = active.fold(0.0, (a, d) => a + d.remainingBalance(ym));
    final freeAt = active.isEmpty ? null : active.map((d) => d.lastMonth).reduce((a, b) => a > b ? a : b);
    final now = YearMonth.now();
    final months = freeAt?.diff(ym) ?? 0;
    final when = freeAt == null
        ? 'Nenhuma parcela a partir de ${ym.name}.'
        : months == 0
        ? 'A última parcela é a de ${ym.name}.'
        : ym == now
        ? 'Daqui a $months ${months == 1 ? 'mês' : 'meses'}, se você mantiver as parcelas em dia.'
        : '$months ${months == 1 ? 'mês' : 'meses'} depois de ${ym.name}, se você mantiver as parcelas em dia.';

    // Só o financiamento separa juros de amortização: sem nenhum, os dois números seriam iguais.
    final financed = active.any((d) => d.financing != null);

    Widget figure(String label, String value, String note, {Widget? tip}) => ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 180),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [Text(label, style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)), ?tip],
          ),
          Text(value, style: t.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
          Text(note, style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
        ],
      ),
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 32,
              runSpacing: 20,
              crossAxisAlignment: WrapCrossAlignment.end,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 280),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.celebration_outlined, size: 18, color: incomeColor.ink(context)),
                          const SizedBox(width: 8),
                          Text(
                            freeAt == null ? 'Você está livre de dívidas' : 'Livre de dívidas em',
                            style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w500),
                          ),
                        ],
                      ),
                      if (freeAt != null)
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            freeAt.label,
                            style: t.displaySmall?.copyWith(fontWeight: FontWeight.w600, color: incomeColor.ink(context)),
                          ),
                        ),
                      Text(when, style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
                    ],
                  ),
                ),
                figure(
                  'Parcelas em ${DateFormat('MMMM', 'pt_BR').format(ym.firstDay)}',
                  brl(paid),
                  (paid - planned).abs() > 0.005
                      ? 'Previsto ${brl(planned)}'
                      : (income > 0 ? '${pct(planned / income)} da sua renda' : 'Sem renda cadastrada no mês'),
                ),
                figure(
                  'Falta pagar',
                  brl(remaining),
                  financed ? 'Parcelas que faltam, com juros' : 'Soma das parcelas que faltam',
                  tip: financed
                      ? const InfoTip(
                          term: 'Falta pagar',
                          message: 'Tudo o que ainda vai sair do seu bolso se você seguir as parcelas até o fim. '
                              'Inclui os juros previstos, por isso é maior que o saldo devedor.',
                        )
                      : null,
                ),
                if (financed)
                  figure(
                    'Saldo devedor',
                    brl(active.fold(0.0, (a, d) => a + d.outstandingAfter(ym))),
                    'Depois das parcelas de ${ym.shortLabel}',
                    tip: const InfoTip(
                      term: 'Saldo devedor',
                      message: 'Quanto custaria quitar tudo agora, sem os juros futuros dos financiamentos. '
                          'Nas dívidas de parcela fixa, o app não conhece os juros e soma as parcelas que faltam.',
                    ),
                  ),
              ],
            ),
            if (freeAt != null && months > 0) ...[const SizedBox(height: 20), _Timeline(debts: active, from: ym, to: freeAt)],
          ],
        ),
      ),
    );
  }
}

/// Uma barra por dívida, do mês escolhido até a última parcela.
class _Timeline extends StatelessWidget {
  final List<Debt> debts;
  final YearMonth from;
  final YearMonth to;
  const _Timeline({required this.debts, required this.from, required this.to});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final span = to.diff(from) + 1;
    final small = t.labelSmall?.copyWith(color: scheme.onSurfaceVariant);
    return Semantics(
      label: 'Linha do tempo: ${debts.map((d) => '${d.name} termina em ${d.lastMonth.name}').join(', ')}',
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (context, c) {
            final nameW = c.maxWidth >= 600 ? 168.0 : 110.0;
            final barW = c.maxWidth - nameW - 12;
            // Marcas de ano em ano, a partir do mês escolhido; em prazos longos, de 2, 5 ou 10 em 10 anos.
            final step = const [12, 24, 60, 120].firstWhere((m) => m / span * barW >= 64, orElse: () => 120);
            final ticks = [for (var k = step; k < span - 2; k += step) k];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.only(left: nameW + 12),
                  child: SizedBox(
                    height: 16,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned(
                          left: 0,
                          child: Text(from == YearMonth.now() ? '${from.shortLabel} · hoje' : from.shortLabel, style: small),
                        ),
                        for (final k in ticks)
                          if (k / span * barW > 90 && (span - k) / span * barW > 50)
                            Positioned(
                              left: k / span * barW - 18,
                              child: Text(from.add(k).shortLabel, style: small),
                            ),
                        Positioned(right: 0, child: Text(to.shortLabel, style: small)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                for (final d in debts) ...[
                  Row(
                    children: [
                      SizedBox(
                        width: nameW,
                        child: Text(d.name, style: small, overflow: TextOverflow.ellipsis),
                      ),
                      const SizedBox(width: 12),
                      SizedBox(
                        width: barW,
                        height: 20,
                        child: Stack(
                          children: [
                            Container(
                              decoration: BoxDecoration(
                                color: scheme.surfaceContainerHigh,
                                borderRadius: BorderRadius.circular(6),
                              ),
                            ),
                            () {
                              final f = ((d.lastMonth.diff(from) + 1) / span).clamp(0.02, 1.0);
                              final w = f * barW;
                              final label = Text(
                                d.lastMonth.shortLabel,
                                style: t.labelSmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: f > 0.85 ? Colors.black87 : null,
                                ),
                              );
                              return Stack(
                                fit: StackFit.expand,
                                children: [
                                  Container(
                                    width: w,
                                    margin: EdgeInsets.only(right: barW - w),
                                    decoration: BoxDecoration(color: debtColor, borderRadius: BorderRadius.circular(6)),
                                  ),
                                  if (f > 0.85)
                                    Positioned(right: barW - w + 8, top: 3, child: label)
                                  else
                                    Positioned(left: w + 8, top: 3, child: label),
                                ],
                              );
                            }(),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _DebtCard extends StatelessWidget {
  final Debt debt;
  final YearMonth ym;
  final ValueChanged<int>? onNavigate;
  const _DebtCard({required this.debt, required this.ym, this.onNavigate});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final d = debt;
    final f = d.financing;
    final planned = d.plannedFor(ym);
    final row = d.rowAt(ym);
    final paidCount = d.paidCount(ym);
    final remaining = d.remainingCount(ym);
    final current = d.installmentAt(ym);
    final custom = d.paidAmounts[ym.key];
    final notStarted = ym < d.firstMonth;
    final paid = d.paidMonths.contains(ym.key);
    final today = DateUtils.dateOnly(DateTime.now());
    final due = ym.dateWithDay(d.dueDay);
    final days = due.difference(today).inDays;
    final monthName = DateFormat('MMMM', 'pt_BR').format(ym.firstDay);

    final (String status, Color statusColor) = paid
        ? ('Paga', incomeColor)
        : days < 0
        ? ('Atrasada ${-days} ${days == -1 ? 'dia' : 'dias'}', expenseColor)
        : days == 0
        ? ('Vence hoje', debtColor)
        : ('Vence em ${dayMonth(due)}', scheme.onSurfaceVariant);

    void togglePaid() {
      s.toggleDue(d, ym);
      final messenger = ScaffoldMessenger.of(context);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text(paid ? 'Parcela desmarcada: ${d.name}' : 'Parcela paga: ${d.name}'),
          persist: false,
          action: SnackBarAction(label: 'Desfazer', onPressed: () => s.toggleDue(d, ym)),
        ),
      );
    }

    Future<void> otherValue() async {
      final v = await askMoney(
        context,
        'Valor pago em ${ym.name}',
        initial: custom ?? planned,
        message: f == null
            ? 'Use se pagou um valor diferente da parcela (juros, multa, amortização...).'
            : 'Vale só para este mês. Se você amortizou, abra Editar e informe o saldo devedor do banco: '
                  'as próximas parcelas são recalculadas.',
      );
      if (v != null) s.setDebtPayment(d, ym, (v - planned).abs() < 0.005 ? null : v);
    }

    Future<void> simulate() async {
      final messenger = ScaffoldMessenger.of(context);
      if (!await (f == null ? simulateDebtPrepayment(context, d) : simulateAmortization(context, d))) return;
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: const Text('Simulação guardada em Futuro › E se...? Seus dados não mudam.'),
          persist: false,
          action: onNavigate == null ? null : SnackBarAction(label: 'Ver', onPressed: () => onNavigate!(5)),
        ),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => showFormSheet(context, DebtForm(debt: d)),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(color: debtColor.withValues(alpha: 0.15), shape: BoxShape.circle),
                    child: Icon(_iconFor(d), color: debtColor.ink(context), size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(d.name, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                        Text(
                          [
                            if (d.creditor.isNotEmpty) d.creditor,
                            if (f == null)
                              '${brl(d.monthlyPayment)}/mês'
                            else
                              '${f.system.label}, ${percentInput(f.rate)}% ${f.rateIsMonthly ? 'a.m.' : 'a.a.'}',
                            'vence dia ${d.dueDay}',
                          ].join(' · '),
                          style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(brl(d.outstandingAfter(ym)), style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                      Text(f == null ? 'ainda a pagar' : 'saldo devedor', style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: paidCount / d.totalInstallments,
                minHeight: 8,
                color: debtColor,
                backgroundColor: scheme.surfaceContainerHighest,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 12,
              children: [
                Text(
                  notStarted
                      ? 'Começa em ${d.firstMonth.name}'
                      : 'Parcela $paidCount de ${d.totalInstallments}'
                            '${remaining > 0 ? ' · depois desta, ${remaining == 1 ? 'falta 1' : 'faltam $remaining'}' : ' · a última'}',
                  style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
                Text.rich(
                  TextSpan(
                    children: [
                      const TextSpan(text: 'Termina em '),
                      TextSpan(
                        text: d.lastMonth.shortLabel,
                        style: TextStyle(fontWeight: FontWeight.w600, color: scheme.onSurface),
                      ),
                    ],
                  ),
                  style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
            if (current != null) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: paid ? incomeColor.withValues(alpha: 0.15) : scheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(8),
                ),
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
                        Text(
                          'Parcela $current/${d.totalInstallments} de $monthName',
                          style: const TextStyle(fontWeight: FontWeight.w500),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(paid ? Icons.check_circle : Icons.schedule, size: 14, color: statusColor.ink(context)),
                            const SizedBox(width: 4),
                            Text(
                              status,
                              style: t.bodySmall?.copyWith(color: statusColor.ink(context), fontWeight: FontWeight.w500),
                            ),
                          ],
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(brl(custom ?? planned), style: const TextStyle(fontWeight: FontWeight.w600)),
                            if (custom != null)
                              Text(
                                'previsto ${brl(planned)}',
                                style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                              ),
                          ],
                        ),
                        paid
                            ? TextButton.icon(
                                onPressed: togglePaid,
                                icon: const Icon(Icons.undo, size: 18),
                                label: const Text('Desfazer'),
                              )
                            : FilledButton(onPressed: togglePaid, child: const Text('Marcar como paga')),
                      ],
                    ),
                  ],
                ),
              ),
            ],
            if (row != null) ...[
              const SizedBox(height: 10),
              Text(
                [
                  'Desta parcela, ${brl(row.interest)} são juros e ${brl(row.amortization)} abatem a dívida',
                  if (row.fees > 0) '${brl(row.fees)} são seguros e taxas',
                ].join('; '),
                style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 4,
              children: [
                if (current != null)
                  TextButton.icon(
                    onPressed: otherValue,
                    icon: const Icon(Icons.edit_note, size: 18),
                    label: const Text('Paguei outro valor'),
                  ),
                if (d.lastMonth > YearMonth.now())
                  TextButton.icon(
                    onPressed: simulate,
                    icon: Icon(f == null ? Icons.fast_forward_outlined : Icons.balance, size: 18),
                    label: Text(f == null ? 'E se eu adiantar?' : 'Amortizar ou investir?'),
                  ),
                if (f != null)
                  TextButton.icon(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => _ScheduleDialog(debt: d, ym: ym),
                    ),
                    icon: const Icon(Icons.table_rows_outlined, size: 18),
                    label: const Text('Ver parcelas'),
                  ),
                TextButton.icon(
                  onPressed: () => showFormSheet(context, DebtForm(debt: d)),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Editar'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Tabela do financiamento: juros, amortização e saldo de cada parcela, aberta na do mês.
class _ScheduleDialog extends StatefulWidget {
  final Debt debt;
  final YearMonth ym;
  const _ScheduleDialog({required this.debt, required this.ym});

  @override
  State<_ScheduleDialog> createState() => _ScheduleDialogState();
}

class _ScheduleDialogState extends State<_ScheduleDialog> {
  static const _rowHeight = 36.0;
  late final _scroll = ScrollController(
    // Uma linha antes, para dar contexto.
    initialScrollOffset: ((widget.debt.paidCount(widget.ym) - 2) * _rowHeight).clamp(0, double.infinity),
  );

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final d = widget.debt;
    final rows = d.schedule;
    double sum(double Function(FinancingRow) f) => rows.fold(0.0, (s, r) => s + f(r));
    final correction = sum((r) => r.correction);
    final fees = sum((r) => r.fees);
    final muted = t.bodySmall?.copyWith(color: scheme.onSurfaceVariant);

    Widget line(List<String> cells, {TextStyle? style, Color? color}) => Container(
      height: _rowHeight,
      color: color,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          for (var i = 0; i < cells.length; i++)
            Expanded(
              flex: i == 0 ? 2 : 3,
              child: Text(cells[i], textAlign: i < 2 ? TextAlign.start : TextAlign.end, style: style, maxLines: 1),
            ),
        ],
      ),
    );

    return AlertDialog(
      title: Text('Parcelas de ${d.name}'),
      content: SizedBox(
        width: 680,
        height: 560,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              [
                'No contrato todo: ${brl(sum((r) => r.interest))} de juros',
                if (correction > 0) '${brl(correction)} de correção',
                if (fees > 0) '${brl(fees)} de seguros e taxas',
              ].join(', '),
              style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: LayoutBuilder(
                builder: (context, c) => SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: c.maxWidth < 560 ? 560 : c.maxWidth,
                    child: Column(
                      children: [
                        line(['Nº', 'Mês', 'Juros', 'Amortização', 'Parcela', 'Saldo'], style: muted),
                        const Divider(height: 1),
                        Expanded(
                          child: ListView.builder(
                            controller: _scroll,
                            itemExtent: _rowHeight,
                            itemCount: rows.length,
                            itemBuilder: (_, i) {
                              final r = rows[i];
                              final current = r.month == widget.ym;
                              return line(
                                [
                                  '${r.number}',
                                  r.month.shortLabel,
                                  brl(r.interest),
                                  brl(r.amortization),
                                  brl(r.payment),
                                  brl(r.balance),
                                ],
                                style: current ? const TextStyle(fontWeight: FontWeight.w600) : null,
                                color: current ? scheme.secondaryContainer : null,
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Fechar'))],
    );
  }
}

/// Correções prontas do formulário (estimativas ao mês). O resto é "Outra".
const _corrections = [
  (0.0, 'Nenhuma'),
  (0.001, 'TR (cerca de 0,10% ao mês)'),
  (0.005, 'Poupança (cerca de 0,50% ao mês)'),
  (0.004, 'IPCA (cerca de 0,40% ao mês)'),
];

class DebtForm extends StatefulWidget {
  final Debt? debt;

  /// Dívida nova: já abre em "Financiamento".
  final bool startFinancing;
  const DebtForm({super.key, this.debt, this.startFinancing = false});

  @override
  State<DebtForm> createState() => _DebtFormState();
}

class _DebtFormState extends State<DebtForm> {
  final _key = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.debt?.name ?? '');
  late final _creditor = TextEditingController(text: widget.debt?.creditor ?? '');
  late final _payment = TextEditingController(text: moneyInput(widget.debt?.monthlyPayment ?? 0));
  late final _total = TextEditingController(text: widget.debt == null ? '' : '${widget.debt!.totalInstallments}');
  late final _notes = TextEditingController(text: widget.debt?.notes ?? '');
  late final _dueDay = TextEditingController(text: '${widget.debt?.dueDay ?? 10}');
  late final YearMonth _ref = context.read<AppState>().selectedMonth;
  late YearMonth _first = widget.debt?.firstMonth ?? _ref;
  late final _current = TextEditingController(text: '${_ref.diff(_first) + 1}');

  late final Financing? _old = widget.debt?.financing;
  late bool _financed = widget.debt == null ? widget.startFinancing : _old != null;
  late AmortizationSystem _system = _old?.system ?? AmortizationSystem.price;
  late bool _monthlyRate = _old?.rateIsMonthly ?? false;
  late final _principal = TextEditingController(text: moneyInput(_old?.principal ?? 0));
  late final _rate = TextEditingController(text: _old == null ? '' : percentInput(_old.rate));
  late final _fees = TextEditingController(text: moneyInput(_old?.fees ?? 0));
  late final _balance = TextEditingController(text: moneyInput(_old?.balance ?? 0));
  late YearMonth _balanceMonth = _old?.balanceMonth ?? _lastDue();

  /// Correção escolhida na lista, ou null para "Outra" (digitada em [_otherCorrection]).
  late double? _correction = _corrections.any((c) => c.$1 == (_old?.correction ?? 0)) ? _old?.correction ?? 0 : null;
  late final _otherCorrection = TextEditingController(text: _correction == null ? percentInput(_old!.correction) : '');

  /// Mês da última parcela que já venceu: é até ela que o saldo do banco costuma valer.
  YearMonth _lastDue() {
    final now = YearMonth.now();
    return DateTime.now().day >= (widget.debt?.dueDay ?? 10) ? now : now.add(-1);
  }

  @override
  void initState() {
    super.initState();
    for (final c in [_payment, _principal, _rate, _fees, _balance, _otherCorrection]) {
      c.addListener(() => setState(() {}));
    }
  }

  /// O contrato digitado, ou null enquanto falta algum dado.
  Financing? get _contract {
    final principal = parseMoney(_principal.text);
    final rate = PercentField.ratioOf(_rate);
    if (principal == null || principal <= 0 || rate == null) return null;
    final balance = parseMoney(_balance.text);
    return Financing(
      principal: principal,
      system: _system,
      rate: rate,
      rateIsMonthly: _monthlyRate,
      correction: _correction ?? PercentField.ratioOf(_otherCorrection) ?? 0,
      fees: parseMoney(_fees.text) ?? 0,
      balance: balance == null || balance <= 0 ? null : balance,
      balanceMonth: balance == null || balance <= 0 ? null : _balanceMonth,
    );
  }

  /// O mês do saldo do banco precisa cair antes da última parcela.
  String? _balanceError(int total) {
    if ((parseMoney(_balance.text) ?? 0) <= 0 || total <= 0) return null;
    final n = _balanceMonth.diff(_first) + 1;
    if (n < 0) return 'Em ${_balanceMonth.shortLabel} o financiamento ainda não tinha começado.';
    if (n >= total) return 'Em ${_balanceMonth.shortLabel} o financiamento já teria acabado.';
    return null;
  }

  String _contractSummary(int total) {
    final d = Debt(id: '', name: '', monthlyPayment: 0, totalInstallments: total, firstMonth: _first, financing: _contract);
    final rows = d.schedule;
    final at = d.installmentAt(_ref) == null ? _first : _ref;
    final interest = rows.fold(0.0, (s, r) => s + r.interest);
    final last = rows.last;
    return 'Parcela de ${at.shortLabel}: ${brl(d.plannedFor(at))}, com ${brl(d.rowAt(at)!.interest)} de juros. '
        '${rows.first.payment != last.payment ? 'A última, em ${last.month.name}: ${brl(last.payment)}. ' : 'Termina em ${last.month.name}. '}'
        'Juros no contrato todo: ${brl(interest)}. Saldo devedor depois de ${at.shortLabel}: ${brl(d.outstandingAfter(at))}.';
  }

  void _syncFromCurrent(String v) {
    final c = int.tryParse(v);
    if (c != null) setState(() => _first = _ref.add(-(c - 1)));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final total = int.tryParse(_total.text) ?? 0;
    final last = total > 0 ? _first.add(total - 1) : null;
    final pay = parseMoney(_payment.text) ?? 0;
    return FormScaffold(
      title: widget.debt == null ? 'Nova dívida' : 'Editar dívida',
      formKey: _key,
      onDelete: widget.debt == null
          ? null
          : () async {
              final nav = Navigator.of(context);
              if (await confirmDialog(context, 'Excluir dívida', 'Excluir "${widget.debt!.name}"?')) {
                s.deleteDebt(widget.debt!.id);
                nav.pop();
              }
            },
      onSave: () {
        if (!_key.currentState!.validate()) return;
        final contract = _financed ? _contract : null;
        if (_financed && (contract == null || _balanceError(total) != null)) return;
        final debt = Debt(
          id: widget.debt?.id ?? newId(),
          name: _name.text.trim(),
          creditor: _creditor.text.trim(),
          monthlyPayment: contract == null ? parseMoney(_payment.text)! : 0,
          totalInstallments: int.parse(_total.text),
          firstMonth: _first,
          paidAmounts: widget.debt?.paidAmounts,
          notes: _notes.text.trim(),
          dueDay: int.parse(_dueDay.text),
          paidMonths: widget.debt?.paidMonths,
          financing: contract,
        );
        if (contract != null) {
          debt.monthlyPayment = debt.plannedFor(debt.installmentAt(_ref) == null ? _first : _ref);
        }
        s.upsertDebt(debt);
        Navigator.pop(context);
      },
      children: [
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Parcela fixa')),
            ButtonSegment(value: true, label: Text('Financiamento')),
          ],
          selected: {_financed},
          onSelectionChanged: (x) => setState(() => _financed = x.first),
        ),
        Text(
          _financed
              ? 'Com o valor, a taxa e o prazo do contrato, o app calcula parcelas, juros e saldo devedor.'
              : 'Para empréstimos e acordos em que você só precisa do valor da parcela.',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
        TextFormField(
          controller: _name,
          decoration: const InputDecoration(labelText: 'Nome', hintText: 'Financiamento do carro, empréstimo...'),
          validator: (v) => (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
        ),
        TextFormField(controller: _creditor, decoration: const InputDecoration(labelText: 'Credor (opcional)')),
        if (!_financed)
          MoneyField(controller: _payment, label: 'Valor da parcela mensal')
        else ...[
          MoneyField(controller: _principal, label: 'Valor financiado', helper: 'Sem a entrada', positive: true),
          SegmentedButton<AmortizationSystem>(
            segments: const [
              ButtonSegment(value: AmortizationSystem.price, label: Text('Price: parcela fixa')),
              ButtonSegment(value: AmortizationSystem.sac, label: Text('SAC: parcela cai')),
            ],
            selected: {_system},
            onSelectionChanged: (x) => setState(() => _system = x.first),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: PercentField(controller: _rate, label: 'Taxa de juros')),
              const SizedBox(width: 12),
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: false, label: Text('ao ano')),
                  ButtonSegment(value: true, label: Text('ao mês')),
                ],
                selected: {_monthlyRate},
                onSelectionChanged: (x) => setState(() => _monthlyRate = x.first),
              ),
            ],
          ),
        ],
        IntField(controller: _dueDay, label: 'Dia de vencimento da parcela', min: 1, max: 31),
        IntField(controller: _total, label: 'Total de parcelas', min: 1, max: 600, onChanged: (_) => setState(() {})),
        IntField(
          controller: _current,
          label: 'Em qual parcela está em ${_ref.label}?',
          min: -600,
          helper: 'Use 0 ou negativo se a dívida começa no futuro',
          onChanged: _syncFromCurrent,
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Primeira parcela em'),
          trailing: Text(_first.label),
          onTap: () async {
            final m = await pickMonth(context, _first);
            if (m != null) {
              setState(() {
                _first = m;
                _current.text = '${_ref.diff(m) + 1}';
              });
            }
          },
        ),
        if (_financed) ...[
          DropdownButtonFormField<double?>(
            initialValue: _correction,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Correção monetária',
              helperText: 'Está no contrato. O índice muda todo mês: o app usa a estimativa.',
              helperMaxLines: 2,
            ),
            items: [
              for (final (v, label) in _corrections) DropdownMenuItem(value: v, child: Text(label)),
              const DropdownMenuItem(value: null, child: Text('Outra')),
            ],
            onChanged: (v) => setState(() => _correction = v),
          ),
          if (_correction == null)
            PercentField(controller: _otherCorrection, label: 'Correção', suffix: '% ao mês', max: 10),
          MoneyField(
            controller: _fees,
            label: 'Seguros e taxas por mês (opcional)',
            required: false,
            helper: 'O que vem na parcela além dos juros e da amortização',
          ),
          MoneyField(
            controller: _balance,
            label: 'Saldo devedor no banco (opcional)',
            required: false,
            helper: 'Se for diferente do calculado: as próximas parcelas partem dele',
          ),
          if ((parseMoney(_balance.text) ?? 0) > 0)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Saldo depois da parcela de'),
              subtitle: _balanceError(total) == null
                  ? null
                  : Text(_balanceError(total)!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              trailing: Text(_balanceMonth.label),
              onTap: () async {
                final m = await pickMonth(context, _balanceMonth);
                if (m != null) setState(() => _balanceMonth = m);
              },
            ),
        ],
        if (last != null && (!_financed || _contract != null))
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              _financed ? _contractSummary(total) : 'Termina em ${last.name}. Total ${brl(pay * total)}.'
              '${_ref <= last ? ' Faltam ${(last.diff(_ref)).clamp(0, total)} parcelas depois de ${_ref.shortLabel} '
                  '(${brl(pay * last.diff(_ref).clamp(0, total))}).' : ''}',
            ),
          ),
        TextFormField(controller: _notes, decoration: const InputDecoration(labelText: 'Observações (opcional)')),
      ],
    );
  }
}
