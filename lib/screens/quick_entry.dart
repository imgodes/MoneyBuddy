import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../logic/billing.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/month.dart';
import '../widgets/common.dart';
import 'expense_form.dart';
import 'settings_screen.dart';

enum _Kind { expense, income }

/// Captura rápida, em "Novo › Gasto" e "Novo › Receita": um gasto à vista ou parcelado no cartão, ou uma receita única.
///
/// O que não cabe aqui (gasto fixo, parcelamento já em andamento, receita mensal) fica em "Mais opções",
/// que abre o formulário completo com o que já foi preenchido.
class QuickEntryForm extends StatefulWidget {
  /// Abre em Receita (item "Receita" do menu "Novo").
  final bool income;
  const QuickEntryForm({super.key, this.income = false});

  @override
  State<QuickEntryForm> createState() => _QuickEntryFormState();
}

class _QuickEntryFormState extends State<QuickEntryForm> {
  final _key = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _desc = TextEditingController();
  final _amountFocus = FocusNode();

  late _Kind _kind = widget.income ? _Kind.income : _Kind.expense;

  /// Começa na categoria do último gasto variável lançado; null é "Sem categoria".
  late String? _categoryId = _lastCategory(context.read<AppState>());
  String? _cardId;
  int _installments = 1;
  DateTime _date = DateUtils.dateOnly(DateTime.now());

  @override
  void dispose() {
    _amount.dispose();
    _desc.dispose();
    _amountFocus.dispose();
    super.dispose();
  }

  bool get _isExpense => _kind == _Kind.expense;
  DateTime get _today => DateUtils.dateOnly(DateTime.now());
  DateTime get _yesterday => _today.subtract(const Duration(days: 1));

  CreditCard? _card(AppState s) => _cardId == null ? null : s.data.cards.where((c) => c.id == _cardId).firstOrNull;

  /// Categorias de gasto variável, das mais usadas para as menos usadas.
  List<Category> _ranked(AppState s) {
    final uses = <String, int>{};
    for (final e in s.data.expenses) {
      uses[e.categoryId] = (uses[e.categoryId] ?? 0) + 1;
    }
    final cats = s.data.categories.where((c) => c.group == ExpenseGroup.variable).toList()
      ..sort((a, b) {
        final d = (uses[b.id] ?? 0) - (uses[a.id] ?? 0);
        return d != 0 ? d : a.name.compareTo(b.name);
      });
    return cats;
  }

  /// Categoria do gasto variável lançado por último (a lista guarda a ordem de lançamento). Importados não
  /// contam: a categoria deles não foi escolha de quem está lançando agora.
  static String? _lastCategory(AppState s) {
    final variable = {
      for (final c in s.data.categories)
        if (c.group == ExpenseGroup.variable) c.id,
    };
    return s.data.expenses.reversed
        .where((e) => e.importKey == null && e.categoryId != PurchasePlan.categoryId && variable.contains(e.categoryId))
        .firstOrNull
        ?.categoryId;
  }

  double get _total => parseMoney(_amount.text) ?? 0;

  /// Valor de cada parcela, arredondado para centavos como no formulário completo.
  double get _installmentValue => double.parse((_total / _installments).toStringAsFixed(2));

  Expense _expenseDraft() => Expense(
    id: newId(),
    description: _desc.text.trim(),
    group: ExpenseGroup.variable,
    categoryId: _categoryId ?? Expense.uncategorized,
    amount: _total,
    date: _date,
    cardId: _cardId,
    installments: _installments,
  );

  Income _incomeDraft() => Income(
    id: newId(),
    description: _desc.text.trim(),
    amount: _total,
    startMonth: YearMonth.fromDate(_date),
    recurring: false,
    payDay: _date.day,
  );

  /// Salva e devolve true se deu certo. [again] limpa valor e descrição para o próximo lançamento.
  bool _save({bool again = false}) {
    if (!_key.currentState!.validate()) return false;
    final s = context.read<AppState>();
    final what = _desc.text.trim();
    if (_isExpense) {
      final e = _expenseDraft();
      e.amount = _installmentValue;
      s.upsertExpense(e);
    } else {
      s.upsertIncome(_incomeDraft());
    }
    if (!again) {
      Navigator.pop(context);
      return true;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('Salvo: $what')));
    setState(() {
      _amount.clear();
      _desc.clear();
      _installments = 1;
    });
    _amountFocus.requestFocus();
    return true;
  }

  /// Fecha o diálogo e abre o formulário completo com o que já foi preenchido.
  void _moreOptions() {
    final nav = Navigator.of(context);
    final form = _isExpense ? ExpenseForm(draft: _expenseDraft()) : IncomeForm(draft: _incomeDraft());
    final parent = nav.context;
    nav.pop();
    showFormSheet(parent, form);
  }

  Future<void> _pickOtherCategory(AppState s) async {
    const newCategory = '__nova__';
    final picked = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('Categoria'),
        children: [
          for (final cat in _ranked(s))
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, cat.id),
              child: Row(
                children: [
                  Icon(Icons.circle, size: 12, color: Color(cat.color)),
                  const SizedBox(width: 10),
                  Flexible(child: Text(cat.name, overflow: TextOverflow.ellipsis)),
                ],
              ),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(c, newCategory),
            child: const Row(children: [Icon(Icons.add, size: 18), SizedBox(width: 8), Text('Nova categoria')]),
          ),
        ],
      ),
    );
    if (!mounted || picked == null) return;
    if (picked == newCategory) {
      final cat = await showFormSheet<Category>(context, const CategoryForm(group: ExpenseGroup.variable));
      if (cat != null) setState(() => _categoryId = cat.id);
      return;
    }
    setState(() => _categoryId = picked);
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(context: context, initialDate: _date, firstDate: DateTime(2000), lastDate: DateTime(2100));
    if (d != null) setState(() => _date = DateUtils.dateOnly(d));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final ranked = _ranked(s);
    final top = ranked.take(5).toList();
    final chosen = ranked.where((c) => c.id == _categoryId).firstOrNull;
    if (chosen != null && !top.contains(chosen)) top.add(chosen);
    final card = _card(s);

    Widget label(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(text, style: t.labelMedium?.copyWith(color: scheme.onSurfaceVariant)),
    );

    Widget chip({required String text, required bool selected, required VoidCallback onTap, Widget? avatar}) =>
        ChoiceChip(label: Text(text), avatar: avatar, selected: selected, showCheckmark: false, onSelected: (_) => onTap());

    final isOtherDate = _date != _today && _date != _yesterday;

    final body = <Widget>[
      SegmentedButton<_Kind>(
        segments: const [
          ButtonSegment(value: _Kind.expense, label: Text('Gasto'), icon: Icon(Icons.north_east)),
          ButtonSegment(value: _Kind.income, label: Text('Receita'), icon: Icon(Icons.south_west)),
        ],
        selected: {_kind},
        showSelectedIcon: false,
        onSelectionChanged: (v) => setState(() => _kind = v.first),
      ),
      TextFormField(
        controller: _amount,
        focusNode: _amountFocus,
        autofocus: true,
        style: t.displaySmall?.copyWith(fontWeight: FontWeight.w600, color: _isExpense ? null : incomeColor.ink(context)),
        decoration: InputDecoration(
          labelText: 'Valor',
          hintText: '0,00',
          prefixText: 'R\$ ',
          prefixStyle: t.headlineSmall?.copyWith(color: scheme.onSurfaceVariant),
          border: const UnderlineInputBorder(),
          enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: scheme.outline)),
          focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: scheme.primary, width: 2)),
        ),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
        onChanged: (_) => setState(() {}),
        validator: (v) {
          final p = parseMoney(v ?? '');
          if (p == null || p <= 0) return 'Informe um valor';
          return null;
        },
      ),
      TextFormField(
        controller: _desc,
        decoration: InputDecoration(labelText: 'Descrição', hintText: _isExpense ? 'Ex.: Mercado' : 'Ex.: Trabalho extra'),
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.done,
        onFieldSubmitted: (_) => _save(),
        validator: (v) => (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
      ),
      if (_isExpense) ...[
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            label(ranked.isEmpty ? 'Categoria' : 'Categoria · começa na última que você usou'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in top)
                  chip(
                    text: c.name,
                    avatar: Icon(Icons.circle, size: 12, color: Color(c.color)),
                    selected: _categoryId == c.id,
                    onTap: () => setState(() => _categoryId = c.id),
                  ),
                chip(
                  text: 'Sem categoria',
                  avatar: const Icon(Icons.help_outline, size: 16),
                  selected: _categoryId == null,
                  onTap: () => setState(() => _categoryId = null),
                ),
                ActionChip(
                  avatar: const Icon(Icons.more_horiz, size: 18),
                  label: Text(ranked.isEmpty ? 'Escolher ou criar' : 'Outra'),
                  onPressed: () => _pickOtherCategory(s),
                ),
              ],
            ),
            if (_categoryId == null) ...[
              const SizedBox(height: 8),
              Text(
                'Sem categoria, o gasto conta no mês, mas fica em "Precisa de você" até você escolher uma.',
                style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ],
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            label('Como você pagou'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                chip(
                  text: 'Pix, débito ou dinheiro',
                  avatar: const Icon(Icons.account_balance_outlined, size: 18),
                  selected: _cardId == null,
                  onTap: () => setState(() {
                    _cardId = null;
                    _installments = 1;
                  }),
                ),
                for (final c in s.data.cards)
                  chip(
                    text: c.name,
                    avatar: Icon(Icons.credit_card, size: 18, color: Color(c.color)),
                    selected: _cardId == c.id,
                    onTap: () => setState(() => _cardId = c.id),
                  ),
              ],
            ),
            if (card != null) ...[
              const SizedBox(height: 12),
              _CardInfo(
                card: card,
                date: _date,
                installments: _installments,
                installmentValue: _total > 0 ? _installmentValue : null,
                onChange: (n) => setState(() => _installments = n),
              ),
            ],
          ],
        ),
      ] else
        Text(
          'Receita única, que cai na data abaixo. Salário ou outra que se repete: use "Mais opções".',
          style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          label('Quando'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              chip(text: 'Hoje, ${dayMonth(_today)}', selected: _date == _today, onTap: () => setState(() => _date = _today)),
              chip(text: 'Ontem', selected: _date == _yesterday, onTap: () => setState(() => _date = _yesterday)),
              chip(
                text: isOtherDate ? dateBr(_date) : 'Outra data',
                avatar: const Icon(Icons.event, size: 18),
                selected: isOtherDate,
                onTap: _pickDate,
              ),
            ],
          ),
        ],
      ),
    ];

    return Form(
      key: _key,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 12, 4),
            child: Row(
              children: [
                Expanded(child: Text(_kind == _Kind.expense ? 'Novo gasto' : 'Nova receita', style: t.headlineSmall?.copyWith(fontSize: 22))),
                IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close), tooltip: 'Fechar'),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < body.length; i++) ...[if (i > 0) const SizedBox(height: 20), body[i]],
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 24, 16),
            child: Row(
              children: [
                TextButton.icon(
                  onPressed: _moreOptions,
                  icon: const Icon(Icons.tune, size: 18),
                  label: const Text('Mais opções'),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OverflowBar(
                    alignment: MainAxisAlignment.end,
                    overflowAlignment: OverflowBarAlignment.end,
                    spacing: 8,
                    overflowSpacing: 8,
                    children: [
                      OutlinedButton(onPressed: () => _save(again: true), child: const Text('Salvar e adicionar outro')),
                      FilledButton(onPressed: _save, child: const Text('Salvar')),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Em qual fatura a compra entra e em quantas parcelas.
class _CardInfo extends StatelessWidget {
  final CreditCard card;
  final DateTime date;
  final int installments;
  final double? installmentValue;
  final ValueChanged<int> onChange;

  const _CardInfo({
    required this.card,
    required this.date,
    required this.installments,
    required this.installmentValue,
    required this.onChange,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final first = chargeMonth(date, card);
    final n = installments;
    final text = StringBuffer('Entra na fatura ${card.name} que vence em ${dateBr(dueDateFor(first, card))}');
    if (n > 1) {
      text.write('.\n$n parcelas');
      if (installmentValue != null) text.write(' de ${brl(installmentValue!)}');
      text.write(', de ${first.shortLabel} a ${first.add(n - 1).shortLabel}.');
    } else {
      text.write('.');
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(color: scheme.primaryContainer.withValues(alpha: 0.4), borderRadius: BorderRadius.circular(8)),
      child: Row(
        children: [
          Icon(Icons.info_outline, size: 20, color: scheme.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text.toString(), style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
          ),
          const SizedBox(width: 8),
          IconButton.outlined(
            onPressed: n > 1 ? () => onChange(n - 1) : null,
            icon: const Icon(Icons.remove, size: 18),
            tooltip: 'Menos parcelas',
          ),
          SizedBox(
            width: 64,
            child: Text(
              n == 1 ? 'À vista' : '${n}x',
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          IconButton.outlined(
            onPressed: n < 24 ? () => onChange(n + 1) : null,
            icon: const Icon(Icons.add, size: 18),
            tooltip: 'Mais parcelas',
          ),
        ],
      ),
    );
  }
}
