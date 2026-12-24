import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../data/app_state.dart';
import '../logic/finance.dart';
import '../logic/financing.dart';
import '../logic/installments.dart';
import '../logic/scenario.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/month.dart';
import '../widgets/common.dart';
import 'amortization_charts.dart';
import 'debts_screen.dart' show DebtForm;
import 'investment_projection.dart';
import 'monthly_flow_chart.dart';
import 'tour.dart';

// ---------------------------------------------------------------------------
// Ajustes

String _monthly(double v) => '${v >= 0 ? '+' : '−'} ${brl(v.abs())}/mês';

String _describe(Adjustment a, AppState s) => switch (a) {
  IncomeChange i =>
    i.percent
        ? '${i.value >= 0 ? '+' : '−'}${pct(i.value.abs())} (${_monthly(i.monthlyAmount(s.calc))}) a partir de ${i.from.shortLabel}'
        : '${_monthly(i.value)} a partir de ${i.from.shortLabel}',
  ExtraIncome x => '+ ${brl(x.amount)} em ${dateBr(x.date)}',
  NewInstallment n => '${n.count}× de ${brl(n.amount)} (${brl(n.total)}) · ${n.from.shortLabel} a ${n.lastMonth.shortLabel}',
  ExtraInvestment e => '${_monthly(e.amount)} a partir de ${e.from.shortLabel} · rende ${pct(e.annualRate)} a.a.',
  Prepayment p => '${p.count} parcela(s) por ${brl(p.parcelValue)} cada = ${brl(p.total)} em ${p.from.shortLabel}',
  Amortization m => _describeAmortization(m, s),
};

/// Frequências do pagamento extra, em meses (0 = uma vez).
const _frequencies = {0: 'Uma vez', 1: 'Todo mês', 6: 'A cada 6 meses', 12: 'Todo ano'};

String _describeAmortization(Amortization m, AppState s) {
  final debt = s.data.debts.where((d) => d.id == m.targetId && d.financing != null).firstOrNull;
  if (debt == null) return 'O financiamento não está mais em Dívidas';
  final o = AmortizationOutcome(debt, m);
  final when = m.every == 0
      ? '${brl(m.amount)} em ${m.from.shortLabel}'
      : '${brl(m.amount)}, ${_frequencies[m.every]!.toLowerCase()}, a partir de ${m.from.shortLabel}';
  if (m.invest) return '$when · rende ${brl(o.netYield)} até ${o.lastBefore.shortLabel}, já sem imposto';
  return '$when · ${m.goal == AmortizeGoal.term ? 'acaba em ${o.lastAfter.shortLabel}' : 'reduz a parcela'}'
      ' · deixa de pagar ${brl(o.saved)}';
}

IconData _icon(Adjustment a) => switch (a) {
  IncomeChange() => Icons.payments_outlined,
  ExtraIncome() => Icons.card_giftcard_outlined,
  NewInstallment() => Icons.shopping_cart_outlined,
  ExtraInvestment() => Icons.trending_up,
  Prepayment() => Icons.fast_forward_outlined,
  Amortization() => Icons.balance,
};

Color _color(Adjustment a) => switch (a) {
  IncomeChange() => incomeColor,
  ExtraIncome() => incomeColor,
  NewInstallment() => expenseColor,
  ExtraInvestment() => investColor,
  Prepayment() => debtColor,
  Amortization m => m.invest ? investColor : debtColor,
};

/// Simulação nova de amortização para [d], a partir deste mês (ou do primeiro do financiamento).
Amortization _newAmortization(Debt d) {
  final today = YearMonth.now();
  return Amortization(
    const Uuid().v4(),
    targetId: d.id,
    targetName: d.name,
    amount: 0,
    from: d.firstMonth > today ? d.firstMonth : today,
  );
}

/// "Amortizar ou investir?" de um financiamento (tela Dívidas): fica só em memória, em Futuro › E se...?.
/// Se já existe uma simulação para ele, abre para editar. Devolve true se ela ficou guardada.
Future<bool> simulateAmortization(BuildContext context, Debt d) async {
  final s = context.read<AppState>();
  final existing = s.scenario.whereType<Amortization>().where((a) => a.targetId == d.id).firstOrNull;
  final r = await showDialog<Adjustment>(
    context: context,
    builder: (_) => _AmortizeDialog(initial: existing ?? _newAmortization(d), isNew: existing == null),
  );
  if (r != null) s.upsertAdjustment(r);
  return r != null;
}

/// "E se eu adiantar?" de uma dívida (tela Dívidas): abre o adiantamento do simulador, que fica só em memória.
/// Se já existe um para a dívida, abre para editar. Devolve true se a simulação ficou guardada.
Future<bool> simulateDebtPrepayment(BuildContext context, Debt d) async {
  final s = context.read<AppState>();
  final existing = s.scenario.whereType<Prepayment>().where((p) => p.targetId == d.id).firstOrNull;
  if (existing != null) {
    await editAdjustment(context, existing);
    return true;
  }
  final today = YearMonth.now();
  final r = await showDialog<Adjustment>(
    context: context,
    builder: (_) => _PrepayDialog(
      calc: s.calc,
      isNew: true,
      initial: Prepayment(
        const Uuid().v4(),
        targetId: d.id,
        isDebt: true,
        targetName: d.name,
        count: remainingAfter(s.calc, targetId: d.id, isDebt: true, from: today),
        parcelValue: d.monthlyPayment,
        from: today,
      ),
    ),
  );
  if (r == null) return false;
  s.upsertAdjustment(r);
  return true;
}

Future<void> editAdjustment(BuildContext context, Adjustment a) async {
  final s = context.read<AppState>();
  final r = await showDialog<Adjustment>(
    context: context,
    builder: (_) => switch (a) {
      IncomeChange i => _IncomeDialog(initial: i),
      ExtraIncome x => _ExtraIncomeDialog(initial: x),
      NewInstallment n => _InstallmentDialog(initial: n),
      ExtraInvestment e => _InvestDialog(initial: e),
      Prepayment p => _PrepayDialog(initial: p, calc: s.calc),
      Amortization m => _AmortizeDialog(initial: m),
    },
  );
  if (r != null) s.upsertAdjustment(r);
}

/// "E se...?" da tela Futuro: ajustes do cenário e parcelas que dá para adiantar, em até três colunas.
/// Tudo fica só em memória: nada aqui altera os lançamentos.
class ScenarioChoices extends StatefulWidget {
  final YearMonth today;
  const ScenarioChoices({super.key, required this.today});

  @override
  State<ScenarioChoices> createState() => _ScenarioChoicesState();
}

class _ScenarioChoicesState extends State<ScenarioChoices> {
  /// Parcelas para adiantar mostradas antes de "Ver todas".
  static const _short = 6;
  bool _all = false;

  Future<void> _add(BuildContext context, Adjustment a) async {
    final s = context.read<AppState>();
    final r = await showDialog<Adjustment>(
      context: context,
      builder: (_) => switch (a) {
        IncomeChange i => _IncomeDialog(initial: i, isNew: true),
        ExtraIncome x => _ExtraIncomeDialog(initial: x, isNew: true),
        NewInstallment n => _InstallmentDialog(initial: n, isNew: true),
        ExtraInvestment e => _InvestDialog(initial: e, isNew: true),
        Prepayment p => _PrepayDialog(initial: p, calc: s.calc, isNew: true),
        Amortization m => _AmortizeDialog(initial: m, isNew: true),
      },
    );
    if (r != null) s.upsertAdjustment(r);
  }

  /// Abre a simulação do primeiro financiamento (dá para trocar no diálogo). Sem nenhum, ensina a cadastrar.
  Future<void> _amortize(BuildContext context) async {
    final s = context.read<AppState>();
    if (amortizable(s.data, widget.today).isEmpty) {
      final go = await confirmDialog(
        context,
        'Cadastre o financiamento',
        'Para comparar amortizar com investir, o app precisa do valor financiado, da taxa de juros e do número de parcelas.',
        confirm: 'Cadastrar',
      );
      if (!go || !context.mounted) return;
      await showFormSheet(context, const DebtForm(startFinancing: true));
      if (!context.mounted) return;
    }
    final debts = amortizable(s.data, widget.today);
    if (debts.isNotEmpty) await _add(context, _newAmortization(debts.first));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurfaceVariant;
    final today = widget.today;
    String id() => const Uuid().v4();
    final next = today.add(1);
    final items = prepayable(s.calc, today).where((i) => !s.scenario.whereType<Prepayment>().any((p) => p.targetId == i.id)).toList();
    final shown = _all ? items : items.take(_short).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'E se...?',
          style: t.titleSmall?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              onPressed: () => _add(context, IncomeChange(id(), value: 0.10, percent: true, from: next)),
              icon: const Icon(Icons.payments_outlined, size: 18),
              label: const Text('Mudar salário'),
            ),
            OutlinedButton.icon(
              onPressed: () => _add(context, ExtraIncome(id(), description: '', amount: 0, date: next.firstDay)),
              icon: const Icon(Icons.card_giftcard_outlined, size: 18),
              label: const Text('Receita extra'),
            ),
            OutlinedButton.icon(
              onPressed: () => _add(context, NewInstallment(id(), description: '', amount: 0, count: 10, from: next)),
              icon: const Icon(Icons.shopping_cart_outlined, size: 18),
              label: const Text('Nova parcela'),
            ),
            OutlinedButton.icon(
              onPressed: () => _add(context, ExtraInvestment(id(), amount: 0, from: today)),
              icon: const Icon(Icons.trending_up, size: 18),
              label: const Text('Investir mais'),
            ),
            OutlinedButton.icon(
              onPressed: () => _amortize(context),
              icon: const Icon(Icons.balance, size: 18),
              label: const Text('Amortizar ou investir'),
            ),
            if (s.scenario.isNotEmpty) TextButton(onPressed: s.clearScenario, child: const Text('Limpar')),
          ],
        ),
        const SizedBox(height: 12),
        if (s.scenario.isEmpty)
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: 'Deixar como está',
                  style: TextStyle(fontWeight: FontWeight.w600, color: scheme.onSurface),
                ),
                const TextSpan(text: ': os gráficos e a tabela mostram a projeção atual.'),
              ],
            ),
            style: t.bodySmall?.copyWith(color: muted),
          )
        else
          EvenColumns(children: [for (final a in s.scenario) _AdjustmentTile(a)]),
        if (items.isNotEmpty) ...[
          const Divider(height: 32),
          Text('Adiantar parcelas', style: t.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
          Text(
            'Informe quanto fica cada parcela paga antes e veja o efeito nos gráficos e na tabela.',
            style: t.bodySmall?.copyWith(color: muted),
          ),
          const SizedBox(height: 8),
          EvenColumns(children: [for (final i in shown) _PrepayRow(i, today: today)]),
          if (items.length > _short)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => setState(() => _all = !_all),
                child: Text(_all ? 'Mostrar menos' : 'Ver todas (${items.length})'),
              ),
            ),
        ],
      ],
    );
  }
}

/// Um ajuste do cenário: ligado (borda em destaque) ou desligado.
class _AdjustmentTile extends StatelessWidget {
  final Adjustment a;
  const _AdjustmentTile(this.a);

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final color = _color(a);
    return Material(
      color: a.enabled ? scheme.primary.withValues(alpha: 0.06) : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: a.enabled ? BorderSide(color: scheme.primary, width: 2) : BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => editAdjustment(context, a),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
          child: Row(
            children: [
              Icon(_icon(a), color: a.enabled ? color : scheme.onSurfaceVariant),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      a.title,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(_describe(a, s), style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                  ],
                ),
              ),
              Switch(value: a.enabled, onChanged: (v) => s.toggleAdjustment(a, v)),
              IconButton(
                tooltip: 'Remover ajuste',
                onPressed: () => s.removeAdjustment(a),
                icon: const Icon(Icons.close, size: 18),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PrepayRow extends StatelessWidget {
  final ActiveInstallment item;
  final YearMonth today;
  const _PrepayRow(this.item, {required this.today});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final t = Theme.of(context).textTheme;
    final isDebt = item.kind == InstallmentKind.debt;
    final existing = s.scenario.whereType<Prepayment>().where((p) => p.targetId == item.id).firstOrNull;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  'Parcela ${item.current} de ${item.total}, ${brl(item.amount)}/mês\n'
                  '${item.remaining == 1 ? 'Falta 1' : 'Faltam ${item.remaining}'}, acaba em ${item.lastMonth.shortLabel}',
                  style: t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          existing != null
              ? OutlinedButton(onPressed: () => editAdjustment(context, existing), child: const Text('Editar'))
              : FilledButton.tonal(
                  onPressed: () async {
                    final r = await showDialog<Adjustment>(
                      context: context,
                      builder: (_) => _PrepayDialog(
                        calc: s.calc,
                        isNew: true,
                        initial: Prepayment(
                          const Uuid().v4(),
                          targetId: item.id,
                          isDebt: isDebt,
                          targetName: item.name,
                          count: item.remaining,
                          parcelValue: item.amount,
                          from: today,
                        ),
                      ),
                    );
                    if (r != null) s.upsertAdjustment(r);
                  },
                  child: const Text('Adiantar'),
                ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Diálogos

class _MonthField extends StatelessWidget {
  final String label;
  final YearMonth value;
  final ValueChanged<YearMonth> onChanged;
  const _MonthField({required this.label, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () async {
      final m = await pickMonth(context, value, title: label);
      if (m != null) onChanged(m);
    },
    child: InputDecorator(
      decoration: InputDecoration(labelText: label, suffixIcon: const Icon(Icons.calendar_month, size: 18)),
      child: Text(value.label),
    ),
  );
}

/// Estrutura comum dos diálogos de ajuste.
class _AdjustDialog extends StatelessWidget {
  final String title;
  final GlobalKey<FormState> formKey;
  final List<Widget> fields;
  final Widget? preview;
  final VoidCallback onSave;
  final bool isNew;
  final double width;
  const _AdjustDialog({
    required this.title,
    required this.formKey,
    required this.fields,
    required this.onSave,
    required this.isNew,
    this.preview,
    this.width = 420,
  });

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(title),
    content: SizedBox(
      width: width,
      child: Form(
        key: formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < fields.length; i++) ...[if (i > 0) const SizedBox(height: 14), fields[i]],
              if (preview != null) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: preview,
                ),
              ],
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
      FilledButton(
        onPressed: () {
          if (formKey.currentState!.validate()) onSave();
        },
        child: Text(isNew ? 'Adicionar' : 'Salvar'),
      ),
    ],
  );
}

TextEditingController _moneyCtrl(double v) => TextEditingController(text: v == 0 ? '' : moneyInput(v));

class _IncomeDialog extends StatefulWidget {
  final IncomeChange initial;
  final bool isNew;
  const _IncomeDialog({required this.initial, this.isNew = false});

  @override
  State<_IncomeDialog> createState() => _IncomeDialogState();
}

class _IncomeDialogState extends State<_IncomeDialog> {
  final _key = GlobalKey<FormState>();
  late bool _percent = widget.initial.percent;
  late final _value = TextEditingController(
    text: widget.initial.percent
        ? (widget.initial.value * 100).toStringAsFixed(1).replaceAll('.', ',').replaceAll(',0', '')
        : moneyInput(widget.initial.value),
  );
  late YearMonth _from = widget.initial.from;

  double? get _parsed {
    final v = parseMoney(_value.text);
    if (v == null) return null;
    return _percent ? v / 100 : v;
  }

  @override
  Widget build(BuildContext context) {
    final calc = context.read<AppState>().calc;
    final income = calc.income(_from);
    final v = _parsed ?? 0;
    final monthly = _percent ? income * v : v;
    return _AdjustDialog(
      title: 'Mudar salário',
      formKey: _key,
      isNew: widget.isNew,
      fields: [
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: true, label: Text('Em %')),
            ButtonSegment(value: false, label: Text('Em R\$')),
          ],
          selected: {_percent},
          onSelectionChanged: (x) => setState(() {
            final old = monthly;
            _percent = x.first;
            _value.text = _percent
                ? (income > 0 ? (old / income * 100).toStringAsFixed(1).replaceAll('.', ',') : '')
                : moneyInput(old);
          }),
        ),
        TextFormField(
          controller: _value,
          autofocus: true,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: _percent ? 'Aumento (%)' : 'Aumento por mês',
            prefixText: _percent ? null : 'R\$ ',
            suffixText: _percent ? '%' : null,
            helperText: 'Use um valor negativo para simular uma redução.',
          ),
          keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
          validator: (x) => parseMoney(x ?? '') == null ? 'Informe um valor' : null,
        ),
        _MonthField(label: 'A partir de', value: _from, onChanged: (m) => setState(() => _from = m)),
      ],
      preview: Text(
        income > 0
            ? 'Renda em ${_from.shortLabel}: ${brl(income)} → ${brl(income + monthly)} (${_monthly(monthly)})'
            : 'Você ainda não tem receitas cadastradas nesse mês.',
      ),
      onSave: () => Navigator.pop(
        context,
        IncomeChange(widget.initial.id, value: _parsed!, percent: _percent, from: _from, enabled: widget.initial.enabled),
      ),
    );
  }
}

class _ExtraIncomeDialog extends StatefulWidget {
  final ExtraIncome initial;
  final bool isNew;
  const _ExtraIncomeDialog({required this.initial, this.isNew = false});

  @override
  State<_ExtraIncomeDialog> createState() => _ExtraIncomeDialogState();
}

class _ExtraIncomeDialogState extends State<_ExtraIncomeDialog> {
  final _key = GlobalKey<FormState>();
  late final _desc = TextEditingController(text: widget.initial.description);
  late final _amount = _moneyCtrl(widget.initial.amount);
  late DateTime _date = widget.initial.date;

  @override
  Widget build(BuildContext context) {
    final month = YearMonth.fromDate(_date);
    final income = context.read<AppState>().calc.income(month);
    final amount = parseMoney(_amount.text) ?? 0;
    return _AdjustDialog(
      title: 'Receita extra',
      formKey: _key,
      isNew: widget.isNew,
      fields: [
        TextFormField(
          controller: _desc,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Descrição (opcional)', hintText: 'Ex.: 13º salário, PLR'),
        ),
        Focus(
          onFocusChange: (_) => setState(() {}),
          child: MoneyField(controller: _amount, label: 'Valor que você vai receber'),
        ),
        // A projeção começa no mês atual: uma data anterior não teria efeito.
        DateField(
          label: 'Quando cai na conta',
          date: _date,
          first: YearMonth.now().firstDay,
          onChanged: (d) => setState(() => _date = d),
        ),
      ],
      preview: Text(
        amount > 0
            ? 'Receita em ${month.shortLabel}: ${brl(income)} → ${brl(income + amount)}, só nesse mês.'
            : 'Informe quanto você vai receber.',
      ),
      onSave: () => Navigator.pop(
        context,
        ExtraIncome(
          widget.initial.id,
          description: _desc.text.trim(),
          amount: parseMoney(_amount.text)!,
          date: _date,
          enabled: widget.initial.enabled,
        ),
      ),
    );
  }
}

class _InstallmentDialog extends StatefulWidget {
  final NewInstallment initial;
  final bool isNew;
  const _InstallmentDialog({required this.initial, this.isNew = false});

  @override
  State<_InstallmentDialog> createState() => _InstallmentDialogState();
}

class _InstallmentDialogState extends State<_InstallmentDialog> {
  final _key = GlobalKey<FormState>();
  late final _desc = TextEditingController(text: widget.initial.description);
  late final _amount = _moneyCtrl(widget.initial.amount);
  late final _count = TextEditingController(text: '${widget.initial.count}');
  late YearMonth _from = widget.initial.from;

  @override
  Widget build(BuildContext context) {
    final amount = parseMoney(_amount.text) ?? 0;
    final count = int.tryParse(_count.text) ?? 0;
    return _AdjustDialog(
      title: 'Nova parcela',
      formKey: _key,
      isNew: widget.isNew,
      fields: [
        TextFormField(
          controller: _desc,
          decoration: const InputDecoration(labelText: 'Descrição (opcional)', hintText: 'Ex.: Celular novo'),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Focus(
                onFocusChange: (_) => setState(() {}),
                child: MoneyField(controller: _amount, label: 'Valor da parcela', autofocus: true),
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: 110,
              child: IntField(controller: _count, label: 'Vezes', max: 120, onChanged: (_) => setState(() {})),
            ),
          ],
        ),
        _MonthField(label: 'Primeira parcela em', value: _from, onChanged: (m) => setState(() => _from = m)),
      ],
      preview: Text(
        amount > 0 && count > 0
            ? 'Total ${brl(amount * count)} · de ${_from.shortLabel} a ${_from.add(count - 1).shortLabel}'
            : 'Informe o valor e a quantidade de parcelas.',
      ),
      onSave: () => Navigator.pop(
        context,
        NewInstallment(
          widget.initial.id,
          description: _desc.text.trim(),
          amount: parseMoney(_amount.text)!,
          count: int.parse(_count.text),
          from: _from,
          enabled: widget.initial.enabled,
        ),
      ),
    );
  }
}

class _InvestDialog extends StatefulWidget {
  final ExtraInvestment initial;
  final bool isNew;
  const _InvestDialog({required this.initial, this.isNew = false});

  @override
  State<_InvestDialog> createState() => _InvestDialogState();
}

class _InvestDialogState extends State<_InvestDialog> {
  final _key = GlobalKey<FormState>();
  late final _amount = _moneyCtrl(widget.initial.amount);
  late final _rate = TextEditingController(text: (widget.initial.annualRate * 100).toStringAsFixed(1).replaceAll('.', ','));
  late YearMonth _from = widget.initial.from;

  @override
  Widget build(BuildContext context) {
    final amount = parseMoney(_amount.text) ?? 0;
    final rate = (parseMoney(_rate.text) ?? 0) / 100;
    final in12 = amount > 0 ? amount * 12 : 0.0;
    return _AdjustDialog(
      title: 'Investir mais por mês',
      formKey: _key,
      isNew: widget.isNew,
      fields: [
        Focus(
          onFocusChange: (_) => setState(() {}),
          child: MoneyField(controller: _amount, label: 'Aporte extra por mês', autofocus: true),
        ),
        TextFormField(
          controller: _rate,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(labelText: 'Rentabilidade esperada', suffixText: '% a.a.'),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          validator: (x) => parseMoney(x ?? '') == null ? 'Informe a taxa' : null,
        ),
        _MonthField(label: 'A partir de', value: _from, onChanged: (m) => setState(() => _from = m)),
      ],
      preview: Text(
        amount > 0
            ? 'Sai ${brl(amount)} da sobra todo mês. Em 12 meses: ${brl(in12)} aportados, rendendo ${pct(rate)} a.a.'
            : 'Informe quanto a mais você quer investir por mês.',
      ),
      onSave: () => Navigator.pop(
        context,
        ExtraInvestment(widget.initial.id, amount: amount, annualRate: rate, from: _from, enabled: widget.initial.enabled),
      ),
    );
  }
}

class _PrepayDialog extends StatefulWidget {
  final Prepayment initial;
  final FinanceCalculator calc;
  final bool isNew;
  const _PrepayDialog({required this.initial, required this.calc, this.isNew = false});

  @override
  State<_PrepayDialog> createState() => _PrepayDialogState();
}

class _PrepayDialogState extends State<_PrepayDialog> {
  final _key = GlobalKey<FormState>();
  late final _count = TextEditingController(text: '${widget.initial.count}');
  late final _value = _moneyCtrl(widget.initial.parcelValue);
  late YearMonth _from = widget.initial.from;

  int get _max => remainingAfter(widget.calc, targetId: widget.initial.targetId, isDebt: widget.initial.isDebt, from: _from);
  double get _normal => parcelAmountOf(widget.calc, targetId: widget.initial.targetId, isDebt: widget.initial.isDebt);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final max = _max;
    final normal = _normal;
    final count = math.min(int.tryParse(_count.text) ?? 0, max);
    final value = parseMoney(_value.text) ?? 0;
    final total = value * count;
    final saving = normal * count - total;
    final p = widget.initial;
    return _AdjustDialog(
      title: 'Adiantar ${p.targetName}',
      formKey: _key,
      isNew: widget.isNew,
      fields: [
        Text(
          max > 0
              ? 'Parcela normal ${brl(normal)} · depois de ${_from.shortLabel} ainda faltam $max.'
              : 'Não sobra nenhuma parcela depois de ${_from.shortLabel}.',
          style: t.bodyMedium,
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 150,
              child: IntField(
                controller: _count,
                label: 'Quantas adiantar',
                max: math.max(1, max),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Focus(
                onFocusChange: (_) => setState(() {}),
                child: MoneyField(
                  controller: _value,
                  label: 'Cada parcela paga antes',
                  autofocus: true,
                  helper: 'Valor com o desconto da antecipação',
                ),
              ),
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final d in const [0.0, 0.05, 0.10, 0.15])
              ActionChip(
                label: Text(d == 0 ? 'Sem desconto' : '−${(d * 100).round()}%'),
                onPressed: () => setState(() => _value.text = moneyInput((normal * (1 - d) * 100).roundToDouble() / 100)),
              ),
          ],
        ),
        _MonthField(label: 'Pagar em', value: _from, onChanged: (m) => setState(() => _from = m)),
      ],
      preview: count <= 0
          ? const Text('Escolha quantas parcelas adiantar.')
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Você paga ${brl(total)} em ${_from.shortLabel}, além da parcela normal do mês.'),
                const SizedBox(height: 4),
                Text(
                  saving > 0.005
                      ? 'Economia de ${brl(saving)} (${pct(saving / (normal * count))}).'
                      : saving < -0.005
                      ? 'Atenção: fica ${brl(-saving)} mais caro do que pagar normalmente.'
                      : 'Sem desconto: só antecipa o pagamento.',
                  style: TextStyle(
                    color: saving > 0.005 ? incomeColor : (saving < -0.005 ? expenseColor : null),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text('Libera ${brl(normal)}/mês nos últimos $count mês(es) do parcelamento.'),
              ],
            ),
      onSave: () {
        if (max <= 0) return Navigator.pop(context);
        Navigator.pop(
          context,
          Prepayment(
            p.id,
            targetId: p.targetId,
            isDebt: p.isDebt,
            targetName: p.targetName,
            count: math.min(int.parse(_count.text), max),
            parcelValue: parseMoney(_value.text)!,
            from: _from,
            enabled: p.enabled,
          ),
        );
      },
    );
  }
}

class _AmortizeDialog extends StatefulWidget {
  final Amortization initial;
  final bool isNew;
  const _AmortizeDialog({required this.initial, this.isNew = false});

  @override
  State<_AmortizeDialog> createState() => _AmortizeDialogState();
}

class _AmortizeDialogState extends State<_AmortizeDialog> {
  final _key = GlobalKey<FormState>();
  late final _debts = amortizable(context.read<AppState>().data, YearMonth.now());
  late Debt? _debt = _debts.where((d) => d.id == widget.initial.targetId).firstOrNull ?? _debts.firstOrNull;
  late final _amount = _moneyCtrl(widget.initial.amount);
  late final _rate = TextEditingController(text: percentInput(widget.initial.annualRate));
  late final _tax = TextEditingController(text: percentInput(widget.initial.taxRate));
  late YearMonth _from = widget.initial.from;
  late YearMonth? _until = widget.initial.until;
  late int _every = widget.initial.every;
  late AmortizeGoal _goal = widget.initial.goal;
  late bool _invest = widget.initial.invest;

  @override
  void initState() {
    super.initState();
    for (final c in [_amount, _rate, _tax]) {
      c.addListener(() => setState(() {}));
    }
  }

  /// Por que o mês escolhido não serve, ou null.
  String? _monthError(Debt d) {
    if (_from < YearMonth.now()) return 'Escolha este mês ou um mês à frente.';
    if (_from < d.firstMonth) return 'O financiamento começa em ${d.firstMonth.label}.';
    if (_from >= d.lastMonth) return 'A última parcela é a de ${d.lastMonth.label}: escolha um mês antes.';
    if (_every > 0 && _until != null && _until! < _from) return 'O último mês precisa vir depois do primeiro.';
    return null;
  }

  Amortization _value(Debt d) => Amortization(
    widget.initial.id,
    targetId: d.id,
    targetName: d.name,
    amount: parseMoney(_amount.text) ?? 0,
    from: _from,
    every: _every,
    until: _every == 0 ? null : _until,
    goal: _goal,
    invest: _invest,
    annualRate: PercentField.ratioOf(_rate) ?? 0,
    taxRate: PercentField.ratioOf(_tax) ?? 0,
    enabled: widget.initial.enabled,
  );

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final d = _debt;
    if (d == null) {
      return AlertDialog(
        title: const Text('Amortizar ou investir'),
        content: const Text('Este financiamento não está mais em Dívidas ou já acabou.'),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Fechar'))],
      );
    }
    final error = _monthError(d);
    final value = _value(d);
    final ready = error == null && value.amount > 0;
    Widget pair(Widget a, Widget b) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [Expanded(child: a), const SizedBox(width: 12), Expanded(child: b)],
    );

    return _AdjustDialog(
      title: 'Amortizar ou investir',
      formKey: _key,
      isNew: widget.isNew,
      width: 560,
      fields: [
        if (_debts.length > 1)
          DropdownButtonFormField<Debt>(
            initialValue: d,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Financiamento'),
            items: [for (final x in _debts) DropdownMenuItem(value: x, child: Text(x.name))],
            onChanged: (x) => setState(() {
              _debt = x;
              if (_from < x!.firstMonth) _from = x.firstMonth;
            }),
          ),
        Text(
          '${_debts.length > 1 ? 'Saldo' : '${d.name}: saldo'} devedor de ${brl(d.outstandingAfter(_from))} depois da parcela de '
          '${_from.shortLabel}, acaba em ${d.lastMonth.shortLabel}.',
          style: t.bodyMedium,
        ),
        pair(
          MoneyField(controller: _amount, label: 'Quanto você tem', autofocus: true, positive: true),
          DropdownButtonFormField<int>(
            initialValue: _every,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Com que frequência'),
            items: [for (final e in _frequencies.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
            onChanged: (v) => setState(() => _every = v!),
          ),
        ),
        if (_every == 0)
          _MonthField(label: 'Quando', value: _from, onChanged: (m) => setState(() => _from = m))
        else
          pair(
            _MonthField(label: 'A partir de', value: _from, onChanged: (m) => setState(() => _from = m)),
            _MonthField(label: 'Até', value: _until ?? d.lastMonth, onChanged: (m) => setState(() => _until = m)),
          ),
        if (error != null) Text(error, style: t.bodySmall?.copyWith(color: scheme.error)),
        SegmentedButton<AmortizeGoal>(
          segments: const [
            ButtonSegment(value: AmortizeGoal.term, label: Text('Reduzir o prazo')),
            ButtonSegment(value: AmortizeGoal.payment, label: Text('Reduzir a parcela')),
          ],
          selected: {_goal},
          onSelectionChanged: (x) => setState(() => _goal = x.first),
        ),
        pair(
          PercentField(controller: _rate, label: 'Se investir, rende', suffix: '% a.a.'),
          PercentField(controller: _tax, label: 'Imposto sobre o ganho', helper: 'Isento (LCI, LCA): 0'),
        ),
        if (ready) _result(context, d, value) else Text('Informe o valor para comparar as duas opções.', style: t.bodySmall),
      ],
      onSave: () {
        if (error == null) Navigator.pop(context, value);
      },
    );
  }

  Widget _result(BuildContext context, Debt d, Amortization value) {
    final t = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final f = d.financing!;
    final o = AmortizationOutcome(d, value);
    final options = [
      _ChoiceCard(
        selected: !_invest,
        color: debtColor,
        title: 'Amortizar',
        value: brl(o.saved),
        label: f.correction > 0 || f.fees > 0
            ? 'que você deixa de pagar em juros, correção e seguros'
            : 'de juros que você deixa de pagar',
        detail: amortizationEffect(o),
        onTap: () => setState(() => _invest = false),
      ),
      _ChoiceCard(
        selected: _invest,
        color: investColor,
        title: 'Investir',
        value: brl(o.netYield),
        label: 'de rendimento, já sem o imposto',
        detail: 'Em ${o.lastBefore.shortLabel}, ${brl(o.total)} viram ${brl(o.total + o.netYield)}.',
        onTap: () => setState(() => _invest = true),
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Qual entra na simulação?', style: t.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, c) => c.maxWidth >= 440
              ? IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [Expanded(child: options[0]), const SizedBox(width: 12), Expanded(child: options[1])],
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [options[0], const SizedBox(height: 8), options[1]],
                ),
        ),
        const SizedBox(height: 10),
        Text(
          'O financiamento custa ${pct(f.annualCost)} ao ano; o investimento rende ${pct(value.annualRate)}, antes do imposto. '
          'A conta de amortizar não inclui o que você faria com as parcelas que deixa de pagar: investi-las aumentaria '
          'o ganho desse lado.',
          style: t.bodySmall?.copyWith(color: muted),
        ),
      ],
    );
  }
}

/// Opção de escolha única com um valor em destaque.
class _ChoiceCard extends StatelessWidget {
  final bool selected;
  final Color color;
  final String title, value, label, detail;
  final VoidCallback onTap;
  const _ChoiceCard({
    required this.selected,
    required this.color,
    required this.title,
    required this.value,
    required this.label,
    required this.detail,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      child: Material(
        color: selected ? scheme.primary.withValues(alpha: 0.06) : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: selected ? BorderSide(color: scheme.primary, width: 2) : BorderSide(color: scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                      size: 18,
                      color: selected ? scheme.primary : scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Flexible(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w600))),
                  ],
                ),
                const SizedBox(height: 8),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(value, style: t.titleLarge?.copyWith(fontWeight: FontWeight.w600, color: color)),
                ),
                Text(label, style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                const SizedBox(height: 6),
                Text(detail, style: t.bodySmall),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Resultado

/// "dezembro de 2026".
String monthYearLabel(YearMonth ym) => DateFormat("MMMM 'de' y", 'pt_BR').format(ym.firstDay);

/// "Mês a mês": como o período termina, o gráfico de cada mês e a tabela do que entra, sai, sobra e fica em conta, já com o cenário.
class ScenarioTable extends StatefulWidget {
  final ScenarioComparison cmp;
  final int months;
  final ValueChanged<int> onMonths;
  const ScenarioTable({super.key, required this.cmp, required this.months, required this.onMonths});

  @override
  State<ScenarioTable> createState() => _ScenarioTableState();
}

class _ScenarioTableState extends State<ScenarioTable> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final cmp = widget.cmp;
    final t = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final on = context.watch<AppState>().scenario.any((a) => a.enabled);
    final n = cmp.scenario.length;
    final shown = _all ? n : math.min(12, n);
    String signed(double v) => '${v > 0 ? '+' : '−'}${brl(v.abs())}';

    final base = cmp.base.last, sim = cmp.scenario.last;
    final neg = cmp.scenarioFirstNegative, baseNeg = cmp.baseFirstNegative;
    // Pagar dívida tira dinheiro da conta, mas também diminui o que se deve: o patrimônio conta os dois lados.
    final dCash = sim.cash - base.cash, dInvested = sim.invested - base.invested, dOwed = cmp.owedDiff;
    final dWorth = dCash + dInvested - dOwed;
    final same = [dCash, dInvested, dOwed].every((v) => v.abs() < 0.005);
    final changes = [
      '${signed(dCash)} em conta',
      if (dOwed.abs() >= 0.005) ...[
        if (dInvested.abs() >= 0.005) '${signed(dInvested)} em investimentos',
        '${signed(dOwed)} de saldo devedor',
      ],
    ].join(', ');
    final note = !on
        ? 'Em ${monthYearLabel(sim.month)} você termina com ${brl(sim.cash)} em conta e ${brl(sim.invested)} investidos.'
        : 'No cenário, ${monthYearLabel(sim.month)} termina com ${brl(sim.cash)} em conta. '
              '${same ? 'Igual à projeção atual.' : 'Comparado à projeção atual: $changes${dOwed.abs() < 0.005 ? ' e' : '. Somando tudo,'} ${signed(dWorth)} de patrimônio.'} '
              'Sobra média: ${brl(cmp.scenarioAvgNet)} por mês (atual: ${brl(cmp.baseAvgNet)}).';
    final cashWarning = neg != null
        ? 'O dinheiro em conta fica negativo em ${monthYearLabel(neg.month)}'
              '${!on || baseNeg?.month == neg.month
                  ? '.'
                  : baseNeg == null
                  ? ' (sem o cenário, não fica).'
                  : ' (sem o cenário, em ${monthYearLabel(baseNeg.month)}).'}'
        : on && baseNeg != null
        ? 'No cenário, o dinheiro em conta deixa de ficar negativo (sem ele, fica em ${monthYearLabel(baseNeg.month)}).'
        : null;

    const width = IntrinsicColumnWidth(flex: 1);
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(child: Text('Mês a mês', style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600))),
                const InfoTip(
                  term: 'Mês a mês',
                  message:
                      'Valores de cada mês, sem somar os anteriores.\n'
                      'Receita são só as receitas daquele mês. Gastos incluem as dívidas e não contam os investimentos; '
                      'em cada categoria, vale o maior entre o orçado e o já lançado. Sobras são a receita menos os gastos '
                      'e os investimentos, mais o resgate, se houver um no mês.',
                ),
              ],
            ),
            HorizonChips(months: widget.months, onMonths: widget.onMonths),
          ],
        ),
        const SizedBox(height: 6),
        KeyedSubtree(key: TourKeys.futureMonthly, child: MonthlyFlowChart(cmp: cmp)),
        const SizedBox(height: 20),
        Text(note, style: t.bodyMedium?.copyWith(color: muted)),
        if (cashWarning != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(cashWarning, style: t.bodyMedium?.copyWith(color: neg != null ? expenseColor : incomeColor)),
          ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, c) => SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: c.maxWidth),
              child: DataTable(
                columnSpacing: 28,
                horizontalMargin: 8,
                headingRowHeight: 40,
                dataRowMinHeight: 40,
                dataRowMaxHeight: 44,
                headingTextStyle: t.bodySmall?.copyWith(color: muted, fontWeight: FontWeight.w500),
                columns: [
                  const DataColumn(label: Text('Mês'), columnWidth: width),
                  const DataColumn(label: Text('Entra'), numeric: true, columnWidth: width),
                  const DataColumn(label: Text('Sai + aportes'), numeric: true, columnWidth: width),
                  const DataColumn(
                    label: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text('Sobra'),
                      InfoTip(
                        term: 'Sobra',
                        size: 16,
                        message: 'O que entra no mês menos o que sai e os aportes. Negativa: o mês fecha no vermelho '
                            'e a diferença sai do dinheiro em conta.',
                      ),
                    ]),
                    numeric: true,
                    columnWidth: width,
                  ),
                  if (on) const DataColumn(label: Text('Mudança no cenário'), numeric: true, columnWidth: width),
                  const DataColumn(
                    label: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text('Em conta'),
                      InfoTip(
                        term: 'Em conta',
                        size: 16,
                        message: 'Quanto deve haver na conta no fim do mês: o saldo inicial deste mês mais as sobras '
                            '(menos as faltas) de cada mês até ali.',
                      ),
                    ]),
                    numeric: true,
                    columnWidth: width,
                  ),
                ],
                rows: [
                  for (var i = 0; i < shown; i++)
                    () {
                      final r = cmp.scenario[i];
                      final diff = r.net - cmp.base[i].net;
                      return DataRow(
                        cells: [
                          DataCell(Text(r.month.shortLabel, style: const TextStyle(fontWeight: FontWeight.w500))),
                          DataCell(Text(brl(r.income))),
                          DataCell(
                            Tooltip(
                              message:
                                  'Fixos ${brl(r.fixed)}\nVariáveis ${brl(r.variable)}\nDívidas ${brl(r.debts)}\nAportes ${brl(r.investments)}',
                              child: Text(brl(r.outflow)),
                            ),
                          ),
                          DataCell(
                            Text(
                              r.net < 0 ? '−${brl(-r.net)}' : brl(r.net),
                              style: TextStyle(color: r.net < 0 ? expenseColor : incomeColor, fontWeight: FontWeight.w600),
                            ),
                          ),
                          if (on)
                            DataCell(
                              Text(
                                diff.abs() < 0.005 ? '—' : signed(diff),
                                style: TextStyle(color: diff.abs() < 0.005 ? muted : (diff > 0 ? incomeColor : expenseColor)),
                              ),
                            ),
                          DataCell(Text(brl(r.cash), style: TextStyle(color: r.cash < 0 ? expenseColor : null))),
                        ],
                      );
                    }(),
                ],
              ),
            ),
          ),
        ),
        if (n > 12)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() => _all = !_all),
              child: Text(_all ? 'Mostrar só 12 meses' : 'Ver os $n meses'),
            ),
          ),
      ],
    );
    return Card(child: Padding(padding: const EdgeInsets.all(24), child: content));
  }
}
