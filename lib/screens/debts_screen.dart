import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/month.dart';
import '../widgets/common.dart';
import 'scenario_tab.dart';
import 'tour.dart';

/// Título e subtítulo de Dívidas no cabeçalho da janela larga.
const debtsHeader = ('Dívidas', 'Quanto falta e quando você fica livre');

/// "Fevereiro de 2029".
String _monthYear(YearMonth ym) {
  final l = ym.label;
  final i = l.lastIndexOf(' ');
  return '${l.substring(0, i)} de ${l.substring(i + 1)}';
}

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
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1120),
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
                            leading: const Icon(Icons.check_circle, color: incomeColor),
                            title: Text(d.name),
                            subtitle: Text(
                              'Quitada em ${d.lastMonth.label} · ${d.totalInstallments} parcelas de ${brl(d.monthlyPayment)}',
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
        ? 'Nenhuma parcela a partir de ${ym.label}.'
        : months == 0
        ? 'A última parcela é a de ${ym.label}.'
        : ym == now
        ? 'Daqui a $months ${months == 1 ? 'mês' : 'meses'}, se você mantiver as parcelas em dia.'
        : '$months ${months == 1 ? 'mês' : 'meses'} depois de ${ym.label}, se você mantiver as parcelas em dia.';

    Widget figure(String label, String value, String note) => ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 180),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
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
                          const Icon(Icons.celebration_outlined, size: 18, color: incomeColor),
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
                            _monthYear(freeAt),
                            style: t.displaySmall?.copyWith(fontWeight: FontWeight.w600, color: incomeColor),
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
                figure('Ainda deve no total', brl(remaining), 'Soma das parcelas que faltam'),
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
      label: 'Linha do tempo: ${debts.map((d) => '${d.name} termina em ${d.lastMonth.label}').join(', ')}',
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (context, c) {
            final nameW = c.maxWidth >= 600 ? 168.0 : 110.0;
            final barW = c.maxWidth - nameW - 12;
            // Marcas de ano em ano, a partir do mês escolhido.
            final ticks = [for (var k = 12; k < span - 2; k += 12) k];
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
        'Valor pago em ${ym.label}',
        initial: custom ?? d.monthlyPayment,
        message: 'Use se pagou um valor diferente da parcela (juros, multa, amortização...).',
      );
      if (v != null) s.setDebtPayment(d, ym, (v - d.monthlyPayment).abs() < 0.005 ? null : v);
    }

    Future<void> simulate() async {
      final messenger = ScaffoldMessenger.of(context);
      if (!await simulateDebtPrepayment(context, d)) return;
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
                    child: Icon(_iconFor(d), color: debtColor, size: 22),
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
                            '${brl(d.monthlyPayment)}/mês',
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
                      Text(brl(d.remainingBalance(ym)), style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                      Text('ainda a pagar', style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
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
                      ? 'Começa em ${d.firstMonth.label}'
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
                            Icon(paid ? Icons.check_circle : Icons.schedule, size: 14, color: statusColor),
                            const SizedBox(width: 4),
                            Text(
                              status,
                              style: t.bodySmall?.copyWith(color: statusColor, fontWeight: FontWeight.w500),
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
                            Text(brl(custom ?? d.monthlyPayment), style: const TextStyle(fontWeight: FontWeight.w600)),
                            if (custom != null)
                              Text(
                                'previsto ${brl(d.monthlyPayment)}',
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
                    icon: const Icon(Icons.fast_forward_outlined, size: 18),
                    label: const Text('E se eu adiantar?'),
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

class DebtForm extends StatefulWidget {
  final Debt? debt;
  const DebtForm({super.key, this.debt});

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

  @override
  void initState() {
    super.initState();
    _payment.addListener(() => setState(() {}));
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
        s.upsertDebt(Debt(
          id: widget.debt?.id ?? newId(),
          name: _name.text.trim(),
          creditor: _creditor.text.trim(),
          monthlyPayment: parseMoney(_payment.text)!,
          totalInstallments: int.parse(_total.text),
          firstMonth: _first,
          paidAmounts: widget.debt?.paidAmounts,
          notes: _notes.text.trim(),
          dueDay: int.parse(_dueDay.text),
          paidMonths: widget.debt?.paidMonths,
        ));
        Navigator.pop(context);
      },
      children: [
        TextFormField(
          controller: _name,
          decoration: const InputDecoration(labelText: 'Nome', hintText: 'Financiamento do carro, empréstimo...'),
          validator: (v) => (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
        ),
        TextFormField(controller: _creditor, decoration: const InputDecoration(labelText: 'Credor (opcional)')),
        MoneyField(controller: _payment, label: 'Valor da parcela mensal'),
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
        if (last != null)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              'Termina em ${last.label}. Total ${brl(pay * total)}.'
              '${_ref <= last ? ' Faltam ${(last.diff(_ref)).clamp(0, total)} parcelas depois de ${_ref.shortLabel} '
                  '(${brl(pay * last.diff(_ref).clamp(0, total))}).' : ''}',
            ),
          ),
        TextFormField(controller: _notes, decoration: const InputDecoration(labelText: 'Observações (opcional)')),
      ],
    );
  }
}
