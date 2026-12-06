import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../logic/billing.dart';
import '../models/models.dart';
import '../utils/format.dart';
import '../utils/month.dart';
import '../widgets/common.dart';
import 'settings_screen.dart';

class ExpenseForm extends StatefulWidget {
  final Expense? expense;
  final ExpenseGroup initialGroup;
  final String? initialCategoryId;

  const ExpenseForm({super.key, this.expense, this.initialGroup = ExpenseGroup.variable, this.initialCategoryId});

  @override
  State<ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends State<ExpenseForm> {
  final _key = GlobalKey<FormState>();
  late final _desc = TextEditingController(text: widget.expense?.description ?? '');
  late final _amount = TextEditingController(text: moneyInput(widget.expense?.amount ?? 0));
  late final _installments = TextEditingController(text: '${widget.expense?.installments ?? 2}');
  final _current = TextEditingController(text: '1');
  late final _notes = TextEditingController(text: widget.expense?.notes ?? '');

  late ExpenseGroup _group = widget.expense?.group ?? widget.initialGroup;
  String? _categoryId;
  String? _cardId;
  late DateTime _date;
  late bool _recurring;
  late bool _parcelado;
  YearMonth? _endMonth;
  bool _amountIsTotal = false;
  bool _alreadyStarted = false;

  @override
  void initState() {
    super.initState();
    final e = widget.expense;
    final s = context.read<AppState>();
    _categoryId = e?.categoryId ?? widget.initialCategoryId;
    _cardId = e?.cardId;
    final today = DateTime.now();
    final sel = s.selectedMonth;
    _date = e?.date ?? (YearMonth.fromDate(today) == sel ? today : sel.dateWithDay(today.day));
    _recurring = e?.recurring ?? (_group == ExpenseGroup.fixed);
    _parcelado = (e?.installments ?? 1) > 1;
    _endMonth = e?.endMonth;
    _amountIsTotal = e == null && _group == ExpenseGroup.variable;
  }

  @override
  void dispose() {
    for (final c in [_desc, _amount, _installments, _current, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  int get _n => _parcelado && !_recurring ? (int.tryParse(_installments.text) ?? 1).clamp(1, 600) : 1;

  double get _installmentValue {
    final v = parseMoney(_amount.text) ?? 0;
    return _amountIsTotal && _n > 1 ? v / _n : v;
  }

  DateTime _effectiveDate(AppState s) {
    if (_parcelado && !_recurring && _alreadyStarted) {
      final cur = (int.tryParse(_current.text) ?? 1).clamp(1, _n);
      return purchaseDateForCurrentInstallment(ym: s.selectedMonth, current: cur, day: _date.day, card: _card(s));
    }
    return _date;
  }

  CreditCard? _card(AppState s) => _cardId == null ? null : s.data.cards.where((c) => c.id == _cardId).firstOrNull;

  String _preview(AppState s) {
    final card = _card(s);
    final first = chargeMonth(_effectiveDate(s), card);
    final b = StringBuffer();
    if (card != null) {
      b.write('Entra na fatura ${card.name} que vence em ${dateBr(dueDateFor(first, card))}');
    } else {
      b.write('Sai do caixa em ${first.label}');
    }
    if (_recurring) {
      b.write(', e repete todo mês${_endMonth != null ? ' até ${_endMonth!.shortLabel}' : ''}.');
    } else if (_n > 1) {
      b.write('.\n$_n parcelas de ${brl(_installmentValue)}: ${first.shortLabel} → ${first.add(_n - 1).shortLabel}.');
      final at = occurrenceInPreview(first, s.selectedMonth);
      if (at != null) b.write('\nEm ${s.selectedMonth.shortLabel}: parcela $at/$_n (faltam ${_n - at}).');
    } else {
      b.write('.');
    }
    return b.toString();
  }

  int? occurrenceInPreview(YearMonth first, YearMonth ym) {
    final k = ym.diff(first);
    return (k >= 0 && k < _n) ? k + 1 : null;
  }

  void _save() {
    if (!_key.currentState!.validate()) return;
    final s = context.read<AppState>();
    final old = widget.expense;
    final date = _effectiveDate(s);
    // Mantém o mês de cobrança vindo da importação se data/cartão/parcelas não mudaram.
    final keepImport = old != null &&
        old.chargeStart != null &&
        old.date == date &&
        old.cardId == _cardId &&
        old.installments == _n &&
        old.recurring == _recurring;
    final e = Expense(
      id: old?.id ?? newId(),
      description: _desc.text.trim(),
      group: _group,
      categoryId: _categoryId ?? Expense.uncategorized,
      amount: double.parse(_installmentValue.toStringAsFixed(2)),
      date: date,
      cardId: _cardId,
      installments: _n,
      recurring: _recurring,
      endMonth: _recurring ? _endMonth : null,
      overrides: old?.overrides,
      paidMonths: old?.paidMonths,
      notes: _notes.text.trim(),
      chargeStart: keepImport ? old.chargeStart : null,
      importKey: old?.importKey,
    );
    s.upsertExpense(e);
    Navigator.pop(context);
  }

  Future<void> _addCategory() async {
    final c = await showFormSheet<Category>(context, CategoryForm(group: _group));
    if (c != null) setState(() => _categoryId = c.id);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final cats = s.data.categories.where((c) => c.group == _group).toList();
    if (_categoryId != null && _categoryId != Expense.uncategorized && !cats.any((c) => c.id == _categoryId)) {
      _categoryId = Expense.uncategorized;
    }
    final isNew = widget.expense == null;

    return FormScaffold(
      title: isNew ? 'Novo gasto' : 'Editar gasto',
      formKey: _key,
      onSave: _save,
      onDelete: isNew
          ? null
          : () async {
              final nav = Navigator.of(context);
              if (await confirmDialog(context, 'Excluir gasto', 'Excluir "${widget.expense!.description}" de todos os meses?')) {
                s.deleteExpense(widget.expense!.id);
                nav.pop();
              }
            },
      children: [
        SegmentedButton<ExpenseGroup>(
          segments: const [
            ButtonSegment(value: ExpenseGroup.fixed, label: Text('Fixo'), icon: Icon(Icons.home_outlined)),
            ButtonSegment(value: ExpenseGroup.variable, label: Text('Variável'), icon: Icon(Icons.shopping_bag_outlined)),
          ],
          selected: {_group},
          onSelectionChanged: (v) => setState(() {
            _group = v.first;
            if (isNew) {
              _recurring = _group == ExpenseGroup.fixed;
              _amountIsTotal = _group == ExpenseGroup.variable;
            }
          }),
        ),
        TextFormField(
          controller: _desc,
          decoration: const InputDecoration(labelText: 'Descrição'),
          textCapitalization: TextCapitalization.sentences,
          validator: (v) => (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
        ),
        Row(children: [
          Expanded(
            child: DropdownButtonFormField<String>(
              key: ValueKey('cat-$_group-$_categoryId'),
              initialValue: _categoryId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Categoria'),
              items: [
                const DropdownMenuItem(value: Expense.uncategorized, child: Text('Sem categoria')),
                for (final c in cats)
                  DropdownMenuItem(
                    value: c.id,
                    child: Row(children: [
                      Icon(Icons.circle, size: 12, color: Color(c.color)),
                      const SizedBox(width: 8),
                      Flexible(child: Text(c.name, overflow: TextOverflow.ellipsis)),
                    ]),
                  ),
              ],
              onChanged: (v) => setState(() => _categoryId = v),
            ),
          ),
          IconButton(onPressed: _addCategory, icon: const Icon(Icons.add), tooltip: 'Nova categoria'),
        ]),
        DropdownButtonFormField<String?>(
          initialValue: _cardId,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Forma de pagamento'),
          items: [
            const DropdownMenuItem(value: null, child: Text('Dinheiro / Pix / Débito / Boleto')),
            for (final c in s.data.cards)
              DropdownMenuItem(
                value: c.id,
                child: Row(children: [
                  Icon(Icons.credit_card, size: 16, color: Color(c.color)),
                  const SizedBox(width: 8),
                  Flexible(child: Text('${c.name} (vence dia ${c.dueDay})', overflow: TextOverflow.ellipsis)),
                ]),
              ),
          ],
          onChanged: (v) => setState(() => _cardId = v),
        ),
        if (s.data.cards.isEmpty)
          Text('Dica: cadastre seus cartões em Configurações para que as compras caiam no mês da fatura.',
              style: Theme.of(context).textTheme.bodySmall),
        if (_group == ExpenseGroup.fixed)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Repete todo mês'),
            subtitle: const Text('Aluguel, escola, assinaturas...'),
            value: _recurring,
            onChanged: (v) => setState(() => _recurring = v),
          ),
        if (!_recurring)
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('À vista')),
              ButtonSegment(value: true, label: Text('Parcelado')),
            ],
            selected: {_parcelado},
            onSelectionChanged: (v) => setState(() => _parcelado = v.first),
          ),
        if (!_recurring && _parcelado) ...[
          IntField(
            controller: _installments,
            label: 'Número de parcelas',
            min: 2,
            max: 600,
            onChanged: (_) => setState(() {}),
          ),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('Informar valor total')),
              ButtonSegment(value: false, label: Text('Valor da parcela')),
            ],
            selected: {_amountIsTotal},
            onSelectionChanged: (v) => setState(() => _amountIsTotal = v.first),
          ),
        ],
        MoneyField(
          controller: _amount,
          label: _recurring
              ? 'Valor mensal'
              : (_parcelado ? (_amountIsTotal ? 'Valor total da compra' : 'Valor de cada parcela') : 'Valor'),
        ),
        if (!_recurring && _parcelado)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Já estou pagando este parcelamento'),
            subtitle: Text('Informe em qual parcela está em ${s.selectedMonth.label}'),
            value: _alreadyStarted,
            onChanged: (v) => setState(() => _alreadyStarted = v),
          ),
        if (!_recurring && _parcelado && _alreadyStarted)
          IntField(
            controller: _current,
            label: 'Parcela atual (ex.: 3 de ${_installments.text})',
            min: 1,
            max: _n,
            onChanged: (_) => setState(() {}),
          )
        else
          _DateField(
            label: _recurring ? 'Primeira cobrança em (o dia é o dia de vencimento)' : 'Data da compra',
            date: _date,
            onChanged: (d) => setState(() => _date = d),
          ),
        if (_recurring)
          Row(children: [
            Expanded(child: Text(_endMonth == null ? 'Sem data para terminar' : 'Termina em ${_endMonth!.label}')),
            TextButton(
              onPressed: () async {
                final m = await pickMonth(context, _endMonth ?? s.selectedMonth.add(11), title: 'Último mês');
                if (m != null) setState(() => _endMonth = m);
              },
              child: const Text('Definir fim'),
            ),
            if (_endMonth != null) IconButton(onPressed: () => setState(() => _endMonth = null), icon: const Icon(Icons.close)),
          ]),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.4),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.info_outline, size: 18),
            const SizedBox(width: 8),
            Expanded(child: Text(_preview(s))),
          ]),
        ),
        TextFormField(controller: _notes, decoration: const InputDecoration(labelText: 'Observações (opcional)')),
      ],
    );
  }
}

class _DateField extends StatelessWidget {
  final String label;
  final DateTime date;
  final ValueChanged<DateTime> onChanged;
  const _DateField({required this.label, required this.date, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () async {
        final d = await showDatePicker(
          context: context,
          initialDate: date,
          firstDate: DateTime(2000),
          lastDate: DateTime(2100),
        );
        if (d != null) onChanged(d);
      },
      child: InputDecorator(
        decoration: InputDecoration(labelText: label, suffixIcon: const Icon(Icons.calendar_today, size: 18)),
        child: Text(dateBr(date)),
      ),
    );
  }
}

class IncomeForm extends StatefulWidget {
  final Income? income;
  const IncomeForm({super.key, this.income});

  @override
  State<IncomeForm> createState() => _IncomeFormState();
}

class _IncomeFormState extends State<IncomeForm> {
  final _key = GlobalKey<FormState>();
  late final _desc = TextEditingController(text: widget.income?.description ?? '');
  late final _amount = TextEditingController(text: moneyInput(widget.income?.amount ?? 0));
  late bool _recurring = widget.income?.recurring ?? true;
  late YearMonth _start = widget.income?.startMonth ?? context.read<AppState>().selectedMonth;
  late YearMonth? _end = widget.income?.endMonth;
  late final _payDay = TextEditingController(text: '${widget.income?.payDay ?? 5}');

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return FormScaffold(
      title: widget.income == null ? 'Nova receita' : 'Editar receita',
      formKey: _key,
      onDelete: widget.income == null
          ? null
          : () async {
              final nav = Navigator.of(context);
              if (await confirmDialog(context, 'Excluir receita', 'Excluir "${widget.income!.description}"?')) {
                s.deleteIncome(widget.income!.id);
                nav.pop();
              }
            },
      onSave: () {
        if (!_key.currentState!.validate()) return;
        s.upsertIncome(Income(
          id: widget.income?.id ?? newId(),
          description: _desc.text.trim(),
          amount: parseMoney(_amount.text)!,
          startMonth: _start,
          recurring: _recurring,
          endMonth: _recurring ? _end : null,
          overrides: widget.income?.overrides,
          payDay: int.parse(_payDay.text),
          receivedMonths: widget.income?.receivedMonths,
        ));
        Navigator.pop(context);
      },
      children: [
        TextFormField(
          controller: _desc,
          decoration: const InputDecoration(labelText: 'Descrição', hintText: 'Salário, freela, aluguel recebido...'),
          validator: (v) => (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
        ),
        MoneyField(controller: _amount, label: _recurring ? 'Valor mensal (líquido)' : 'Valor'),
        IntField(
          controller: _payDay,
          label: 'Dia em que cai na conta',
          min: 1,
          max: 31,
          helper: 'Ex.: 5 para salário no dia 5. Aparece em Vencimentos.',
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Recebo todo mês'),
          value: _recurring,
          onChanged: (v) => setState(() => _recurring = v),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(_recurring ? 'A partir de' : 'Mês'),
          trailing: Text(_start.label),
          onTap: () async {
            final m = await pickMonth(context, _start);
            if (m != null) setState(() => _start = m);
          },
        ),
        if (_recurring)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Até'),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(_end?.label ?? 'Sem fim'),
              if (_end != null) IconButton(onPressed: () => setState(() => _end = null), icon: const Icon(Icons.close)),
            ]),
            onTap: () async {
              final m = await pickMonth(context, _end ?? _start.add(11));
              if (m != null) setState(() => _end = m);
            },
          ),
      ],
    );
  }
}
