import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/month.dart';
import '../widgets/common.dart';

class DebtsScreen extends StatelessWidget {
  const DebtsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final ym = s.selectedMonth;
    final debts = [...s.data.debts]..sort((a, b) => a.lastMonth.compareTo(b.lastMonth));
    final active = debts.where((d) => d.lastMonth >= ym).toList();
    final finished = debts.where((d) => d.lastMonth < ym).toList();
    final planned = s.calc.debtPlanned(ym);
    final paid = s.calc.debtActual(ym);
    final remaining = active.fold(0.0, (a, d) => a + d.remainingBalance(ym));
    final freeAt = active.isEmpty ? null : active.map((d) => d.lastMonth).reduce((a, b) => a > b ? a : b);
    final income = s.calc.income(ym);

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: () => showFormSheet(context, const DebtForm()),
        icon: const Icon(Icons.add),
        label: const Text('Dívida'),
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 96), children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1000),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TileGrid(children: [
                StatTile(
                  label: 'Parcelas em ${ym.shortLabel}',
                  value: paid,
                  color: debtColor,
                  subtitle: paid != planned ? 'Previsto ${brl(planned)}' : (income > 0 ? '${pct(planned / income)} da renda' : null),
                ),
                StatTile(label: 'Saldo devedor restante', value: remaining, color: expenseColor, subtitle: 'Soma das parcelas que faltam'),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Livre de dívidas em', style: Theme.of(context).textTheme.bodySmall),
                      const SizedBox(height: 6),
                      Text(freeAt?.label ?? 'Já está! 🎉',
                          style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600, color: incomeColor)),
                      if (freeAt != null)
                        Text('${freeAt.diff(ym)} meses a partir de ${ym.shortLabel}', style: Theme.of(context).textTheme.bodySmall),
                    ]),
                  ),
                ),
              ]),
              const SizedBox(height: 16),
              if (debts.isEmpty)
                const EmptyState(
                  icon: Icons.credit_score_outlined,
                  message: 'Nenhuma dívida cadastrada.\nCadastre financiamentos, empréstimos e acordos para saber quando terminam.',
                ),
              for (final d in active) ...[_DebtCard(debt: d, ym: ym), const SizedBox(height: 10)],
              if (finished.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('Quitadas', style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 8),
                for (final d in finished) ...[_DebtCard(debt: d, ym: ym), const SizedBox(height: 10)],
              ],
            ]),
          ),
        ),
      ]),
    );
  }
}

class _DebtCard extends StatelessWidget {
  final Debt debt;
  final YearMonth ym;
  const _DebtCard({required this.debt, required this.ym});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final d = debt;
    final t = Theme.of(context).textTheme;
    final paidCount = d.paidCount(ym);
    final remaining = d.remainingCount(ym);
    final current = d.installmentAt(ym);
    final custom = d.paidAmounts[ym.key];
    final notStarted = ym < d.firstMonth;

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => showFormSheet(context, DebtForm(debt: d)),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const CircleAvatar(backgroundColor: Color(0x22E08A3C), child: Icon(Icons.account_balance, color: debtColor, size: 20)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(d.name, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                  Text(
                    [if (d.creditor.isNotEmpty) d.creditor, '${brl(d.monthlyPayment)}/mês', 'vence dia ${d.dueDay}'].join(' · '),
                    style: t.bodySmall,
                  ),
                ]),
              ),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(brl(d.remainingBalance(ym)), style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                Text('restante', style: t.bodySmall),
              ]),
            ]),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: paidCount / d.totalInstallments,
                minHeight: 8,
                color: debtColor,
                backgroundColor: debtColor.withValues(alpha: 0.12),
              ),
            ),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(
                child: Text(
                  notStarted
                      ? 'Começa em ${d.firstMonth.label}'
                      : remaining == 0
                          ? 'Quitada em ${d.lastMonth.label}'
                          : '$paidCount de ${d.totalInstallments} pagas · faltam $remaining ($remaining ${remaining == 1 ? 'mês' : 'meses'})',
                  style: t.bodySmall,
                ),
              ),
              Text('Termina em ${d.lastMonth.shortLabel}', style: t.bodySmall?.copyWith(color: brandColor)),
            ]),
            if (current != null) ...[
              const Divider(height: 20),
              Row(children: [
                Expanded(
                  child: Text(
                    'Parcela $current/${d.totalInstallments} em ${ym.shortLabel}: '
                    '${custom == null ? brl(d.monthlyPayment) : '${brl(custom)} pago (previsto ${brl(d.monthlyPayment)})'}',
                  ),
                ),
                TextButton(
                  onPressed: () async {
                    final v = await askMoney(context, 'Valor pago em ${ym.label}',
                        initial: custom ?? d.monthlyPayment, message: 'Use se pagou um valor diferente da parcela (juros, amortização...).');
                    if (v != null) s.setDebtPayment(d, ym, v == d.monthlyPayment ? null : v);
                  },
                  child: const Text('Valor pago'),
                ),
              ]),
            ],
          ]),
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
