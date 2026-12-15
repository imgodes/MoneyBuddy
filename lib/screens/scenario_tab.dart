import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../data/app_state.dart';
import '../logic/finance.dart';
import '../logic/installments.dart';
import '../logic/scenario.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/month.dart';
import '../widgets/common.dart';
import 'simulator_screen.dart';

/// Aba "E se...?" da tela Futuro: compara a projeção atual com um cenário editável.
class ScenarioTab extends StatefulWidget {
  const ScenarioTab({super.key});

  @override
  State<ScenarioTab> createState() => _ScenarioTabState();
}

class _ScenarioTabState extends State<ScenarioTab> {
  int _months = 24;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final today = YearMonth.now();
    final cmp = compareScenario(s.data, s.scenario, today, _months);

    final adjustments = _AdjustmentsCard(today: today);
    final prepay = _PrepayCard(today: today);
    final results = _Results(cmp: cmp, months: _months, onMonths: (m) => setState(() => _months = m));

    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 1000;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1300),
                child: wide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(width: 400, child: Column(children: [adjustments, const SizedBox(height: 16), prepay])),
                          const SizedBox(width: 16),
                          Expanded(child: results),
                        ],
                      )
                    : Column(children: [adjustments, const SizedBox(height: 16), prepay, const SizedBox(height: 16), results]),
              ),
            ),
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Ajustes

String _monthly(double v) => '${v >= 0 ? '+' : '−'} ${brl(v.abs())}/mês';

String _describe(Adjustment a, AppState s) => switch (a) {
  IncomeChange i =>
    i.percent
        ? '${i.value >= 0 ? '+' : '−'}${pct(i.value.abs())} (${_monthly(i.monthlyAmount(s.calc))}) a partir de ${i.from.shortLabel}'
        : '${_monthly(i.value)} a partir de ${i.from.shortLabel}',
  NewInstallment n => '${n.count}× de ${brl(n.amount)} (${brl(n.total)}) · ${n.from.shortLabel} a ${n.lastMonth.shortLabel}',
  ExtraInvestment e => '${_monthly(e.amount)} a partir de ${e.from.shortLabel} · rende ${pct(e.annualRate)} a.a.',
  Prepayment p => '${p.count} parcela(s) por ${brl(p.parcelValue)} cada = ${brl(p.total)} em ${p.from.shortLabel}',
};

IconData _icon(Adjustment a) => switch (a) {
  IncomeChange() => Icons.payments_outlined,
  NewInstallment() => Icons.shopping_cart_outlined,
  ExtraInvestment() => Icons.trending_up,
  Prepayment() => Icons.fast_forward_outlined,
};

Color _color(Adjustment a) => switch (a) {
  IncomeChange() => incomeColor,
  NewInstallment() => expenseColor,
  ExtraInvestment() => investColor,
  Prepayment() => debtColor,
};

Future<void> editAdjustment(BuildContext context, Adjustment a) async {
  final s = context.read<AppState>();
  final r = await showDialog<Adjustment>(
    context: context,
    builder: (_) => switch (a) {
      IncomeChange i => _IncomeDialog(initial: i),
      NewInstallment n => _InstallmentDialog(initial: n),
      ExtraInvestment e => _InvestDialog(initial: e),
      Prepayment p => _PrepayDialog(initial: p, calc: s.calc),
    },
  );
  if (r != null) s.upsertAdjustment(r);
}

class _AdjustmentsCard extends StatelessWidget {
  final YearMonth today;
  const _AdjustmentsCard({required this.today});

  Future<void> _add(BuildContext context, Adjustment a) async {
    final s = context.read<AppState>();
    final r = await showDialog<Adjustment>(
      context: context,
      builder: (_) => switch (a) {
        IncomeChange i => _IncomeDialog(initial: i, isNew: true),
        NewInstallment n => _InstallmentDialog(initial: n, isNew: true),
        ExtraInvestment e => _InvestDialog(initial: e, isNew: true),
        Prepayment p => _PrepayDialog(initial: p, calc: s.calc, isNew: true),
      },
    );
    if (r != null) s.upsertAdjustment(r);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final t = Theme.of(context).textTheme;
    String id() => const Uuid().v4();
    final next = today.add(1);
    return SectionCard(
      title: 'E se...?',
      trailing: s.scenario.isEmpty ? null : TextButton(onPressed: s.clearScenario, child: const Text('Limpar')),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Monte um cenário e compare com o que já está no orçamento. Nada aqui altera seus lançamentos.',
            style: t.bodySmall,
          ),
          const SizedBox(height: 12),
          if (s.scenario.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text('Nenhum ajuste ainda. Comece por um dos botões abaixo.', style: t.bodyMedium),
            ),
          for (final a in s.scenario) _AdjustmentTile(a),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => _add(context, IncomeChange(id(), value: 0.10, percent: true, from: next)),
                icon: const Icon(Icons.payments_outlined, size: 18),
                label: const Text('Mudar salário'),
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
            ],
          ),
        ],
      ),
    );
  }
}

class _AdjustmentTile extends StatelessWidget {
  final Adjustment a;
  const _AdjustmentTile(this.a);

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final t = Theme.of(context).textTheme;
    final color = _color(a);
    return Opacity(
      opacity: a.enabled ? 1 : 0.5,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => editAdjustment(context, a),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              CircleAvatar(
                radius: 16,
                backgroundColor: color.withValues(alpha: 0.12),
                child: Icon(_icon(a), size: 16, color: color),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      a.title,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(_describe(a, s), style: t.bodySmall),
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

class _PrepayCard extends StatelessWidget {
  final YearMonth today;
  const _PrepayCard({required this.today});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final t = Theme.of(context).textTheme;
    final items = prepayable(s.calc, today);
    return SectionCard(
      title: 'Adiantar parcelas',
      child: items.isEmpty
          ? Text('Nenhuma parcela em andamento para adiantar.', style: t.bodyMedium)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Informe quanto fica cada parcela paga antes e veja o efeito no cenário.', style: t.bodySmall),
                const SizedBox(height: 8),
                for (final i in items) _PrepayRow(i, today: today),
              ],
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
                  '${item.current}/${item.total} · ${brl(item.amount)}/mês · faltam ${item.remaining} (acaba ${item.lastMonth.shortLabel})',
                  style: t.bodySmall,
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
  const _AdjustDialog({
    required this.title,
    required this.formKey,
    required this.fields,
    required this.onSave,
    required this.isNew,
    this.preview,
  });

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(title),
    content: SizedBox(
      width: 420,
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

// ---------------------------------------------------------------------------
// Resultado

class _Results extends StatelessWidget {
  final ScenarioComparison cmp;
  final int months;
  final ValueChanged<int> onMonths;
  const _Results({required this.cmp, required this.months, required this.onMonths});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final base = cmp.base, sim = cmp.scenario;
    final last = cmp.lastMonth;
    final neg = cmp.scenarioFirstNegative;
    final baseNeg = cmp.baseFirstNegative;
    final tight = cmp.scenarioTightest;
    final step = (months / 8).ceil();
    final dimBrand = brandColor.withValues(alpha: 0.35);
    final dimCash = Colors.grey;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Horizonte:', style: t.titleSmall),
            for (final m in const [12, 24, 36, 60])
              ChoiceChip(
                label: Text(m < 24 ? '$m meses' : '${m ~/ 12} anos'),
                selected: months == m,
                onSelected: (_) => onMonths(m),
              ),
          ],
        ),
        const SizedBox(height: 16),
        TileGrid(
          minTileWidth: 200,
          children: [
            _CompareTile(
              label: 'Sobra média por mês',
              before: cmp.baseAvgNet,
              after: cmp.scenarioAvgNet,
              icon: Icons.savings_outlined,
            ),
            _CompareTile(
              label: 'Caixa em ${last.shortLabel}',
              before: base.last.cash,
              after: sim.last.cash,
              icon: Icons.account_balance_wallet_outlined,
            ),
            _CompareTile(
              label: 'Patrimônio em ${last.shortLabel}',
              before: base.last.netWorth,
              after: sim.last.netWorth,
              icon: Icons.account_balance,
            ),
            _CompareTile(
              label: 'Mês mais apertado',
              before: cmp.baseTightest.net,
              after: tight.net,
              icon: Icons.compress,
              caption: tight.month.label,
            ),
          ],
        ),
        if (neg != null || baseNeg != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: (neg != null ? expenseColor : incomeColor).withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Icon(
                  neg != null ? Icons.warning_amber_rounded : Icons.check_circle_outline,
                  color: neg != null ? expenseColor : incomeColor,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    neg != null
                        ? 'No cenário o caixa fica negativo em ${neg.month.label}'
                              '${baseNeg == null
                                  ? ' (na projeção atual isso não acontece).'
                                  : baseNeg.month == neg.month
                                  ? ', igual à projeção atual.'
                                  : ' (na projeção atual: ${baseNeg.month.label}).'}'
                        : 'No cenário o caixa deixa de ficar negativo (na projeção atual fica em ${baseNeg!.month.label}).',
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        SectionCard(
          title: 'Atual x cenário',
          child: SizedBox(
            height: 300,
            child: GrowthChart(
              xLabel: (x) {
                final i = x.round();
                if (i < 0 || i >= sim.length) return '';
                return i % step == 0 ? sim[i].month.shortLabel : '';
              },
              series: [
                ('Patrimônio atual', dimBrand, [for (var i = 0; i < base.length; i++) FlSpot(i.toDouble(), base[i].netWorth)]),
                (
                  'Patrimônio no cenário',
                  brandColor,
                  [for (var i = 0; i < sim.length; i++) FlSpot(i.toDouble(), sim[i].netWorth)],
                ),
                ('Caixa atual', dimCash, [for (var i = 0; i < base.length; i++) FlSpot(i.toDouble(), base[i].cash)]),
                ('Caixa no cenário', incomeColor, [for (var i = 0; i < sim.length; i++) FlSpot(i.toDouble(), sim[i].cash)]),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        _MonthTable(cmp: cmp),
      ],
    );
  }
}

class _CompareTile extends StatelessWidget {
  final String label;
  final double before, after;
  final IconData icon;
  final String? caption;
  const _CompareTile({required this.label, required this.before, required this.after, required this.icon, this.caption});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final diff = after - before;
    final same = diff.abs() < 0.005;
    final color = same ? null : (diff > 0 ? incomeColor : expenseColor);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 16, color: brandColor),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(label, style: t.labelLarge, overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              brl(after),
              style: t.titleLarge?.copyWith(fontWeight: FontWeight.w700, color: after < 0 ? expenseColor : null),
            ),
            const SizedBox(height: 2),
            Text(
              same ? 'igual ao atual (${brl(before)})' : '${diff > 0 ? '+' : '−'} ${brl(diff.abs())} · atual ${brl(before)}',
              style: t.bodySmall?.copyWith(color: color, fontWeight: same ? null : FontWeight.w600),
            ),
            if (caption != null) Text(caption!, style: t.bodySmall),
          ],
        ),
      ),
    );
  }
}

class _MonthTable extends StatelessWidget {
  final ScenarioComparison cmp;
  const _MonthTable({required this.cmp});

  @override
  Widget build(BuildContext context) {
    final diffs = cmp.netDiff;
    Text money(double v, {bool signed = false, bool colored = false}) => Text(
      signed && v.abs() >= 0.005 ? '${v > 0 ? '+' : '−'} ${brl(v.abs())}' : (signed ? '—' : brl(v)),
      style: TextStyle(color: colored && v.abs() >= 0.005 ? (v > 0 ? incomeColor : expenseColor) : null),
    );
    return SectionCard(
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
            DataColumn(label: Text('Entradas'), numeric: true),
            DataColumn(label: Text('Saídas'), numeric: true),
            DataColumn(label: Text('Sobra atual'), numeric: true),
            DataColumn(label: Text('Sobra no cenário'), numeric: true),
            DataColumn(label: Text('Diferença'), numeric: true),
            DataColumn(label: Text('Caixa no cenário'), numeric: true),
            DataColumn(label: Text('Patrimônio'), numeric: true),
          ],
          rows: [
            for (var i = 0; i < cmp.scenario.length; i++)
              DataRow(
                cells: [
                  DataCell(Text(cmp.scenario[i].month.shortLabel)),
                  DataCell(money(cmp.scenario[i].income)),
                  DataCell(money(cmp.scenario[i].outflow)),
                  DataCell(money(cmp.base[i].net, colored: true)),
                  DataCell(money(cmp.scenario[i].net, colored: true)),
                  DataCell(money(diffs[i], signed: true, colored: true)),
                  DataCell(
                    Text(brl(cmp.scenario[i].cash), style: TextStyle(color: cmp.scenario[i].cash < 0 ? expenseColor : null)),
                  ),
                  DataCell(money(cmp.scenario[i].netWorth)),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
