import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../import/bank_import.dart';
import '../import/bank_statement.dart';
import '../logic/agenda.dart';
import '../logic/categorize.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/month.dart';
import '../widgets/category_picker.dart';
import '../widgets/common.dart';
import 'import_screen.dart';

/// Revisão de um extrato de conta: o que vira gasto ou receita nova, o que parece conta já cadastrada
/// (o usuário confirma), o que já está no app e o que fica de fora. Também sugere o saldo inicial
/// dos meses que o extrato cobre, a partir do saldo após cada lançamento.
class BankImportView extends StatefulWidget {
  final String fileName;
  final BankStatement statement;
  final VoidCallback onOtherFile;

  /// Dentro do menu do app (sem barra própria).
  final bool embedded;

  /// Fim da revisão: com o resumo do que entrou, ou sem nada se cancelou.
  final void Function([String? message]) onClose;

  const BankImportView({
    super.key,
    required this.fileName,
    required this.statement,
    required this.onOtherFile,
    required this.onClose,
    this.embedded = false,
  });

  @override
  State<BankImportView> createState() => _BankImportViewState();
}

class _BankImportViewState extends State<BankImportView> {
  late YearMonth _from;
  List<BankCandidate> _candidates = [];

  /// Saldos iniciais que o usuário escolheu usar.
  final Set<YearMonth> _useOpening = {};

  BankStatement get _st => widget.statement;
  AppState get _s => context.read<AppState>();

  @override
  void initState() {
    super.initState();
    _from = _defaultFrom();
    _analyze();
  }

  @override
  void didUpdateWidget(BankImportView old) {
    super.didUpdateWidget(old);
    if (!identical(old.statement, widget.statement)) {
      _from = _defaultFrom();
      _useOpening.clear();
      _analyze();
    }
  }

  YearMonth get _first => _st.lines.first.month;
  YearMonth get _last => _st.lines.last.month;

  /// A partir do primeiro mês com saldo inicial informado (quando o usuário começou no app) ou do mês
  /// aberto no app, dentro do período do extrato.
  YearMonth _defaultFrom() {
    final informed = _s.data.openingBalances.keys.map(YearMonth.parse).toList()..sort();
    final m = informed.isNotEmpty ? informed.first : _s.selectedMonth;
    if (m < _first) return _first;
    if (m > _last) return _last;
    return m;
  }

  void _analyze() {
    final chosen = {for (final c in _candidates) c.line: c.category};
    _candidates = analyzeBankStatement(statement: _st, from: _from, calc: _s.calc);
    for (final c in _candidates.where((c) => !c.isIncome)) {
      c.category = chosen.containsKey(c.line) ? chosen[c.line] : suggestCategory(_s.data, c.line.title);
    }
  }

  /// Categoria de uma saída; as outras iguais do extrato que ainda não têm acompanham.
  void _setCategory(BankCandidate c, Category? category) => setState(() {
    c.category = category;
    if (category == null) return;
    for (final x in _candidates) {
      if (!x.isIncome && x.category == null && descriptionKey(x.line.title) == descriptionKey(c.line.title)) {
        x.category = category;
      }
    }
  });

  Map<YearMonth, double> get _openings => {
    for (final e in _st.openingBalances().entries)
      if (e.key >= _from) e.key: e.value,
  };

  void _import() {
    final s = _s;
    final expenses = [
      for (final c in _candidates)
        if (c.creates && !c.isIncome) expenseFromLine(c, bank: _st.bank, newId: newId),
    ];
    final incomes = [
      for (final c in _candidates)
        if (c.creates && c.isIncome) incomeFromLine(c, newId: newId),
    ];
    final paid = [
      for (final c in _candidates)
        if (c.marksDue) (source: c.due!.source, month: c.due!.month, amount: c.line.amount.abs()),
    ];
    final openings = {
      for (final e in _openings.entries)
        if (_useOpening.contains(e.key)) e.key: e.value,
    };
    s.applyBankImport(
      expenses: expenses,
      incomes: incomes,
      paid: paid,
      stamps: {
        for (final c in _candidates)
          if (c.stamps) c.expense!.id: c.key,
      },
      openings: openings,
    );
    s.setMonth(_last);
    const n = count;
    final loose = expenses.where((e) => e.isUncategorized).length;
    widget.onClose(
      [
        if (expenses.isNotEmpty) '${n(expenses.length, 'gasto importado', 'gastos importados')}.',
        if (loose > 0) '${n(loose, 'ficou', 'ficaram')} sem categoria.',
        if (incomes.isNotEmpty) '${n(incomes.length, 'receita importada', 'receitas importadas')}.',
        if (paid.isNotEmpty) '${n(paid.length, 'conta marcada', 'contas marcadas')} como paga ou recebida.',
        if (openings.isNotEmpty) 'Saldo inicial de ${openings.keys.map((m) => m.name).join(', ')} atualizado.',
        if (expenses.isEmpty && incomes.isEmpty && paid.isEmpty && openings.isEmpty) 'Nenhum lançamento novo.',
      ].join(' '),
    );
  }

  int get _changes =>
      _candidates.where((c) => c.creates || c.marksDue || c.stamps).length +
      _useOpening.where(_openings.containsKey).length;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final suggestions = <BankCandidate>[], outs = <BankCandidate>[], ins = <BankCandidate>[];
    final known = <BankCandidate>[], ignored = <BankCandidate>[];
    for (final c in _candidates) {
      switch (c.status) {
        case BankStatus.suggestion:
          suggestions.add(c);
        case BankStatus.ready:
          (c.isIncome ? ins : outs).add(c);
        case BankStatus.existing || BankStatus.duplicate:
          known.add(c);
        case BankStatus.ignored:
          ignored.add(c);
      }
    }
    final before = _st.lines.where((l) => l.month < _from).length;

    final main = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _balanceCard(s),
        if (suggestions.isNotEmpty)
          _Group(
            title: 'Confirme: parece algo do app',
            hint:
                'Tem o mesmo valor (ou quase) de uma conta, fatura, parcela ou receita deste mês. '
                'Se for ela, só marca como paga; se for outra coisa, vira lançamento novo. Sem resposta, não entra.',
            icon: Icons.help_outline,
            color: debtColor,
            items: suggestions,
            onChanged: () => setState(() {}),
            onCategory: _setCategory,
          ),
        if (outs.isNotEmpty)
          _Group(
            title: 'Saídas novas',
            hint: 'Entram como gasto no dia em que saíram da conta. Escolha a categoria de cada uma.',
            icon: Icons.north_east,
            color: expenseColor,
            items: outs,
            selectAll: true,
            onChanged: () => setState(() {}),
            onCategory: _setCategory,
          ),
        if (ins.isNotEmpty)
          _Group(
            title: 'Entradas novas',
            hint: 'Entram como receita avulsa, já recebida, no mês em que caíram na conta.',
            icon: Icons.south_west,
            color: incomeColor,
            items: ins,
            selectAll: true,
            onChanged: () => setState(() {}),
            onCategory: _setCategory,
          ),
        if (known.isNotEmpty)
          _Group(
            title: 'Já estava no app',
            hint: 'Lançado à mão, importado antes ou conta já marcada como paga. Marque só se for mesmo outro lançamento.',
            icon: Icons.merge,
            color: investColor,
            items: known,
            onChanged: () => setState(() {}),
            onCategory: _setCategory,
          ),
        if (ignored.isNotEmpty)
          _Group(
            title: 'Ficam de fora',
            hint:
                'Transferências para poupança ou aplicação, resgates, rendimentos, Pix devolvido e pagamento de fatura '
                '(a fatura é importada à parte). Marque se quiser lançar algum.',
            icon: Icons.block,
            color: Colors.grey,
            items: ignored,
            onChanged: () => setState(() {}),
            onCategory: _setCategory,
          ),
        if (_candidates.isEmpty)
          EmptyState(
            icon: Icons.inbox_outlined,
            message: before > 0 ? 'Nenhum lançamento a partir de ${_from.name}.' : 'Nenhum lançamento neste extrato.',
          ),
      ],
    );

    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 900;
        return ImportFrame(
          embedded: widget.embedded,
          actions: wide ? null : _actions(compact: true),
          child: ImportReviewLayout(wide: wide, file: _fileCard(before), main: main, aside: _summary(wide)),
        );
      },
    );
  }

  Widget _fileCard(int before) {
    final first = _st.lines.first.date, last = _st.lines.last.date;
    return ImportFileCard(
      icon: Icons.account_balance_outlined,
      fileName: widget.fileName,
      notes: [
        'Lido como extrato ${_st.bank} · ${_st.lines.length} lançamentos de ${dateBr(first)} a ${dateBr(last)}',
        if (before > 0)
          '${count(before, 'lançamento', 'lançamentos')} antes de ${_from.name} ${before == 1 ? 'fica' : 'ficam'} de fora.',
      ],
      onOtherFile: widget.onOtherFile,
      fields: [
        SizedBox(
          width: 230,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () async {
              final m = await pickMonth(context, _from, title: 'Importar a partir de');
              if (m == null) return;
              setState(() {
                _from = m < _first ? _first : (m > _last ? _last : m);
                _analyze();
              });
            },
            child: InputDecorator(
              decoration: const InputDecoration(
                labelText: 'Importar a partir de',
                suffixIcon: Icon(Icons.calendar_today_outlined, size: 18),
              ),
              child: Text(_from.label, overflow: TextOverflow.ellipsis),
            ),
          ),
        ),
      ],
    );
  }

  /// Saldo pelo extrato: o saldo inicial de cada mês coberto (o usuário escolhe usar) e o saldo final.
  Widget _balanceCard(AppState s) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final openings = _openings;
    final end = _st.endBalance!;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ImportGroupHeader(
                icon: Icons.flag_outlined,
                color: brandColor,
                title: 'Saldo pelo extrato',
                hint: _st.balancesChain
                    ? 'O extrato traz o saldo depois de cada lançamento. Daí sai o saldo inicial de cada mês que ele cobre desde o dia 1.'
                    : 'Os saldos do arquivo não fecham de um lançamento para o outro (falta algum?). Por isso não dá para sugerir o saldo inicial.',
              ),
              for (final MapEntry(key: m, value: v) in openings.entries)
                Builder(
                  builder: (context) {
                    final informed = s.data.openingBalances[m.key];
                    final current = s.calc.openingBalance(m);
                    final same = current != null && (current - v).abs() < 0.005;
                    final app = informed != null
                        ? 'No app: ${brl(informed)}, informado por você.'
                        : current != null
                        ? 'No app: ${brl(current)}, calculado pelo mês anterior.'
                        : 'No app: ainda não informado.';
                    return Container(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        border: Border(top: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5))),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Saldo inicial de ${m.name}: ${brl(v)}',
                                  style: const TextStyle(fontWeight: FontWeight.w500),
                                ),
                                Text(
                                  same ? 'Igual ao do app.' : app,
                                  style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                                ),
                              ],
                            ),
                          ),
                          if (same)
                            Icon(Icons.check_circle, color: incomeColor.ink(context))
                          else
                            FilterChip(
                              label: Text(_useOpening.contains(m) ? 'Vai usar' : 'Usar este valor'),
                              selected: _useOpening.contains(m),
                              onSelected: (on) => setState(() => on ? _useOpening.add(m) : _useOpening.remove(m)),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5))),
                ),
                child: Text(
                  'Saldo no fim do extrato (${dateBr(_st.lines.last.date)}): ${brl(end)}',
                  style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _summary(bool wide) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final newOut = _candidates.where((c) => c.creates && !c.isIncome).toList();
    final newIn = _candidates.where((c) => c.creates && c.isIncome).toList();
    final loose = newOut.where((c) => c.category == null).length;
    final marks = _candidates.where((c) => c.marksDue).length;
    final undecided = _candidates.where((c) => c.status == BankStatus.suggestion && c.isDue == null).length;
    final stamps = _candidates.where((c) => c.stamps).length;
    final openings = _useOpening.where(_openings.containsKey).length;
    double sum(List<BankCandidate> l) => l.fold(0.0, (a, c) => a + c.line.amount.abs());
    final notes = [
      if (newOut.isNotEmpty)
        (
          Icons.north_east,
          expenseColor,
          '${newOut.length} ${newOut.length == 1 ? 'gasto novo' : 'gastos novos'}: ${brl(sum(newOut))}.',
        ),
      if (loose > 0)
        (
          Icons.help_outline,
          debtColor,
          '${count(loose, 'gasto entra', 'gastos entram')} em "Sem categoria" e aparece no Início até você escolher.',
        ),
      if (newIn.isNotEmpty)
        (
          Icons.south_west,
          incomeColor,
          '${newIn.length} ${newIn.length == 1 ? 'receita nova' : 'receitas novas'}: ${brl(sum(newIn))}.',
        ),
      if (marks > 0)
        (
          Icons.check_circle_outline,
          investColor,
          '$marks ${marks == 1 ? 'conta marcada' : 'contas marcadas'} como paga ou recebida.',
        ),
      if (stamps > 0)
        (
          Icons.merge,
          investColor,
          '$stamps já ${stamps == 1 ? 'lançado' : 'lançados'} à mão: só ${stamps == 1 ? 'recebe' : 'recebem'} a marca do extrato, sem duplicar.',
        ),
      if (openings > 0)
        (Icons.flag_outlined, brandColor, 'Saldo inicial de $openings ${openings == 1 ? 'mês' : 'meses'} atualizado.'),
      if (undecided > 0)
        (
          Icons.help_outline,
          debtColor,
          '$undecided sem resposta em "Confirme": não ${undecided == 1 ? 'entra' : 'entram'}.',
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ImportSummaryHead(title: 'Vai entrar no app'),
        const SizedBox(height: 8),
        if (notes.isEmpty) Text('Nada selecionado.', style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
        for (final (icon, color, text) in notes)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 18, color: color.ink(context)),
                const SizedBox(width: 8),
                Expanded(child: Text(text, style: t.bodyMedium)),
              ],
            ),
          ),
        const Divider(height: 20),
        for (final (icon, text) in const [
          (Icons.category_outlined, 'Você pode mudar as categorias depois, em Lançamentos.'),
          (Icons.verified_outlined, 'Reimportar o extrato não duplica nada. O que você lançou à mão é reconhecido.'),
        ])
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 18, color: scheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(text, style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
                ),
              ],
            ),
          ),
        if (wide) ...[const SizedBox(height: 16), _actions(compact: false)],
      ],
    );
  }

  Widget _actions({required bool compact}) {
    final n = _changes;
    return ImportActions(
      compact: compact,
      label: n == 0 ? 'Nada para importar' : 'Importar ${count(n, 'alteração', 'alterações')}',
      onImport: n == 0 ? null : _import,
      onCancel: widget.onClose,
    );
  }
}

class _Group extends StatelessWidget {
  final String title;
  final String hint;
  final IconData icon;
  final Color color;
  final List<BankCandidate> items;
  final bool selectAll;
  final VoidCallback onChanged;
  final void Function(BankCandidate c, Category? category) onCategory;

  const _Group({
    required this.title,
    required this.hint,
    required this.icon,
    required this.color,
    required this.items,
    required this.onChanged,
    required this.onCategory,
    this.selectAll = false,
  });

  @override
  Widget build(BuildContext context) {
    final allOn = items.every((c) => c.selected);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ImportGroupHeader(
                icon: icon,
                color: color,
                title: '$title (${items.length})',
                hint: hint,
                trailing: selectAll && items.length > 1
                    ? TextButton(
                        onPressed: () {
                          for (final c in items) {
                            c.selected = !allOn;
                          }
                          onChanged();
                        },
                        child: Text(allOn ? 'Desmarcar todas' : 'Marcar todas'),
                      )
                    : null,
              ),
              for (final c in items) _BankRow(c: c, onChanged: onChanged, onCategory: onCategory),
            ],
          ),
        ),
      ),
    );
  }
}

class _BankRow extends StatelessWidget {
  final BankCandidate c;
  final VoidCallback onChanged;
  final void Function(BankCandidate c, Category? category) onCategory;
  const _BankRow({required this.c, required this.onChanged, required this.onCategory});

  static String _dueKind(DueItem d) => switch (d.kind) {
    DueKind.income => 'receita',
    DueKind.fixed => 'conta fixa',
    DueKind.invoice => 'fatura',
    DueKind.debt => 'parcela de dívida',
  };

  @override
  Widget build(BuildContext context) {
    final l = c.line;
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final muted = t.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final active = c.creates || c.marksDue;
    final toggle = c.selectable
        ? () {
            c.selected = !c.selected;
            onChanged();
          }
        : null;

    final (String tag, Color tagColor) = switch (c.status) {
      BankStatus.duplicate => ('Já importado', investColor),
      BankStatus.existing => c.selected ? ('Vira outro lançamento', debtColor) : ('Já no app', investColor),
      BankStatus.ignored =>
        c.selected ? ('Vai entrar', incomeColor) : (c.reason ?? 'Fica de fora', scheme.onSurfaceVariant),
      BankStatus.suggestion => switch (c.isDue) {
        true => (c.isIncome ? 'Marca recebida' : 'Marca paga', investColor),
        false => ('Lançamento novo', incomeColor),
        null => ('Sem resposta', debtColor),
      },
      BankStatus.ready => c.selected ? ('Novo', incomeColor) : ('Não entra', scheme.onSurfaceVariant),
    };

    final String? note = switch (c.status) {
      BankStatus.existing when c.due != null =>
        '${c.due!.title} (${_dueKind(c.due!)}) já está marcada como ${c.due!.isIncome ? 'recebida' : 'paga'}',
      BankStatus.existing || BankStatus.duplicate when c.expense != null =>
        'No app como "${c.expense!.description}" (${dayMonth(c.expense!.date)})',
      BankStatus.duplicate when c.income != null => 'No app como receita "${c.income!.description}"',
      _ => null,
    };

    final amount = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 120),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            '${l.amount > 0 ? '+' : '−'}${brl(l.amount.abs())}',
            style: t.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
              color: !active ? scheme.onSurfaceVariant : (l.amount > 0 ? incomeColor.ink(context) : null),
            ),
          ),
          Text(
            tag,
            textAlign: TextAlign.end,
            style: t.bodySmall?.copyWith(color: tagColor.ink(context), fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );

    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l.title,
          style: TextStyle(fontWeight: FontWeight.w500, color: active ? null : scheme.onSurfaceVariant),
        ),
        Text('${dayMonth(l.date)} · ${l.type}', style: muted),
        if (note != null) Text(note, style: t.bodySmall?.copyWith(color: investColor.ink(context))),
        if (c.status == BankStatus.suggestion) ...[
          Text(
            'Parece ${c.due!.title} (${_dueKind(c.due!)} de ${brl(c.due!.amount)}, ${dayMonth(c.due!.date)})',
            style: t.bodySmall?.copyWith(color: debtColor.ink(context)),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              ChoiceChip(
                label: Text(c.isIncome ? 'É essa receita' : 'É essa conta'),
                selected: c.isDue == true,
                onSelected: (on) {
                  c.isDue = on ? true : null;
                  onChanged();
                },
              ),
              ChoiceChip(
                label: Text(c.isIncome ? 'É outra receita' : 'É outro gasto'),
                selected: c.isDue == false,
                onSelected: (on) {
                  c.isDue = on ? false : null;
                  onChanged();
                },
              ),
            ],
          ),
        ],
      ],
    );

    return ImportRow(
      checkbox: c.status == BankStatus.suggestion
          ? const SizedBox(width: 40)
          : Checkbox(value: c.selected, onChanged: toggle == null ? null : (_) => toggle()),
      onTap: toggle,
      info: info,
      amount: amount,
      picker: c.creates && !c.isIncome
          ? CategoryPicker(value: c.category, what: l.title, onChanged: (v) => onCategory(c, v))
          : null,
    );
  }
}
