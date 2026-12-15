import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../import/file_reader.dart';
import '../import/importer.dart';
import '../import/statement_parser.dart';
import '../logic/billing.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/month.dart';
import '../widgets/common.dart';

/// Importação de faturas (Nubank CSV / Inter e Itaú PDF). Tudo entra como "Sem categoria".
class ImportScreen extends StatefulWidget {
  const ImportScreen({super.key});

  @override
  State<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends State<ImportScreen> {
  bool _loading = false;
  String? _error;
  String? _fileName;
  ParsedStatement? _statement;
  String? _cardId;
  late YearMonth _invoiceMonth;
  List<ImportCandidate> _candidates = [];

  AppState get _s => context.read<AppState>();

  Future<void> _pick() async {
    const group = XTypeGroup(
      label: 'Faturas',
      extensions: ['csv', 'pdf'],
      uniformTypeIdentifiers: ['public.comma-separated-values-text', 'com.adobe.pdf'],
    );
    final file = await openFile(acceptedTypeGroups: [group]);
    if (file == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final bytes = await file.readAsBytes();
      final st = await readStatement(file.name, bytes);
      final card = _matchCard(st.bank);
      setState(() {
        _fileName = file.name;
        _statement = st;
        _cardId = card?.id;
        _invoiceMonth = guessInvoiceMonth(st, fileName: file.name, card: card, fallback: _s.selectedMonth);
        _analyze();
      });
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Cartão com o nome do banco (sem diferenciar acentos: "Itaú" encontra o cartão "Itau").
  CreditCard? _matchCard(String bank) => _s.data.cards.where((c) => _plain(c.name).contains(_plain(bank))).firstOrNull;

  static String _plain(String s) => s
      .toLowerCase()
      .replaceAll(RegExp('[áàâã]'), 'a')
      .replaceAll(RegExp('[éê]'), 'e')
      .replaceAll('í', 'i')
      .replaceAll(RegExp('[óôõ]'), 'o')
      .replaceAll('ú', 'u')
      .replaceAll('ç', 'c');

  void _analyze() {
    _candidates = analyzeStatement(
      statement: _statement!,
      invoiceMonth: _invoiceMonth,
      cardId: _cardId,
      existing: _s.data.expenses,
      plans: _s.data.plans,
      cards: _s.data.cards,
    );
  }

  int? get _suggestedDueDay =>
      _statement?.dueDate?.day ?? (_fileName == null ? null : NubankCsvParser.dueDateFromFileName(_fileName!)?.day);

  Future<void> _createCard() async {
    final due = _suggestedDueDay ?? 10;
    final card = CreditCard(
      id: newId(),
      name: _statement!.bank,
      dueDay: due,
      closingDay: defaultClosingDay(due),
      color: switch (_statement!.bank) {
        'Nubank' => 0xFF820AD1,
        'Inter' => 0xFFFF7A00,
        'Itaú' => 0xFFEC7000,
        _ => 0xFF5C6BC0,
      },
    );
    _s.upsertCard(card);
    setState(() {
      _cardId = card.id;
      _analyze();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Cartão ${card.name} criado (vence dia ${card.dueDay}, fecha dia ${card.closingDay}). Ajuste em Configurações › Cartões.',
        ),
      ),
    );
  }

  void _import() {
    final linked = _candidates.where((c) => c.selected && c.status == ImportStatus.ready && c.linksPlan).toList();
    final expenses = buildExpenses(
      candidates: _candidates.where((c) => !c.linksPlan).toList(),
      cardId: _cardId,
      bank: _statement!.bank,
      invoiceMonth: _invoiceMonth,
      newId: newId,
    );
    _s.addExpenses(expenses);
    for (final c in linked) {
      _s.linkPlanToImport(
        c.plan!,
        expenseFromCandidate(c, cardId: _cardId, bank: _statement!.bank, invoiceMonth: _invoiceMonth, newId: newId),
      );
    }
    _s.setMonth(_invoiceMonth);
    Navigator.pop(context, expenses.length + linked.length);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Importar fatura')),
      body: _statement == null ? _pickView() : _reviewView(),
      bottomNavigationBar: _statement == null ? null : _bottomBar(),
    );
  }

  Widget _pickView() {
    final t = Theme.of(context).textTheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.receipt_long_outlined, size: 64, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 16),
              Text('Importe a fatura do seu cartão', style: t.headlineSmall),
              const SizedBox(height: 8),
              const Text(
                'Formatos suportados:\n• Nubank — arquivo CSV exportado pelo app\n• Inter — PDF da fatura\n• Itaú — PDF da fatura',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                'Os gastos entram como "Sem categoria" para você categorizar depois. '
                'Pagamentos e saldo do mês anterior são ignorados, e reimportar a mesma fatura não duplica nada.',
                textAlign: TextAlign.center,
                style: t.bodySmall,
              ),
              const SizedBox(height: 24),
              if (_loading)
                const CircularProgressIndicator()
              else
                FilledButton.icon(onPressed: _pick, icon: const Icon(Icons.upload_file), label: const Text('Escolher arquivo')),
              if (_error != null) ...[
                const SizedBox(height: 16),
                Text(
                  _error!,
                  style: const TextStyle(color: expenseColor),
                  textAlign: TextAlign.center,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _reviewView() {
    final s = context.watch<AppState>();
    final st = _statement!;
    final t = Theme.of(context).textTheme;
    final selected = _candidates.where((c) => c.selected);
    final selectedSum = selected.fold(0.0, (a, c) => a + c.item.amount);
    final dupes = _candidates.where((c) => c.status == ImportStatus.duplicate).length;
    final matchesTotal = st.total != null && (selectedSum - st.total!).abs() < 0.01;
    final card = s.data.cards.where((c) => c.id == _cardId).firstOrNull;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1000),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionCard(
                  title: 'Fatura ${st.bank} · $_fileName',
                  trailing: TextButton.icon(
                    onPressed: _pick,
                    icon: const Icon(Icons.swap_horiz),
                    label: const Text('Outro arquivo'),
                  ),
                  child: Wrap(
                    spacing: 16,
                    runSpacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 280,
                        child: DropdownButtonFormField<String?>(
                          key: ValueKey('card-$_cardId-${s.data.cards.length}'),
                          initialValue: _cardId,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Cartão'),
                          items: [
                            const DropdownMenuItem(value: null, child: Text('Sem cartão')),
                            for (final c in s.data.cards) DropdownMenuItem(value: c.id, child: Text(c.name)),
                          ],
                          onChanged: (v) => setState(() {
                            _cardId = v;
                            _analyze();
                          }),
                        ),
                      ),
                      if (_matchCard(st.bank) == null)
                        OutlinedButton.icon(
                          onPressed: _createCard,
                          icon: const Icon(Icons.add_card),
                          label: Text(
                            'Criar cartão ${st.bank}${_suggestedDueDay != null ? ' (vence dia $_suggestedDueDay)' : ''}',
                          ),
                        ),
                      SizedBox(
                        width: 240,
                        child: InkWell(
                          onTap: () async {
                            final m = await pickMonth(context, _invoiceMonth, title: 'Mês de vencimento da fatura');
                            if (m != null) {
                              setState(() {
                                _invoiceMonth = m;
                                _analyze();
                              });
                            }
                          },
                          child: InputDecorator(
                            decoration: const InputDecoration(
                              labelText: 'Fatura que vence em',
                              suffixIcon: Icon(Icons.edit_calendar, size: 18),
                            ),
                            child: Text(_invoiceMonth.label),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    [
                      '${selected.length} de ${_candidates.length} lançamentos selecionados: ${brl(selectedSum)}.',
                      if (selected.any((c) => c.linksPlan))
                        '${selected.where((c) => c.linksPlan).length} vinculado(s) a planos de compra — não viram gasto novo.',
                      if (st.total != null)
                        matchesTotal ? 'Bate com o total da fatura (${brl(st.total!)}) ✓' : 'Total da fatura: ${brl(st.total!)}.',
                      if (dupes > 0) '$dupes já importado(s) antes — não serão duplicados.',
                      'Parcelados entram com as parcelas restantes nos próximos meses.',
                      if (card == null) 'Sem cartão: os gastos contam no mês escolhido acima.',
                    ].join(' '),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Text('Lançamentos', style: t.titleMedium),
                    const Spacer(),
                    TextButton(
                      onPressed: () => setState(() {
                        for (final c in _candidates) {
                          c.selected = c.status == ImportStatus.ready;
                        }
                      }),
                      child: const Text('Marcar todos'),
                    ),
                    TextButton(
                      onPressed: () => setState(() {
                        for (final c in _candidates) {
                          c.selected = false;
                        }
                      }),
                      child: const Text('Desmarcar todos'),
                    ),
                  ],
                ),
                Card(
                  child: Column(
                    children: [for (final c in _candidates) _CandidateTile(c: c, onChanged: () => setState(() {}))],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _bottomBar() {
    final n = _candidates.where((c) => c.selected).length;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
            const SizedBox(width: 8),
            FilledButton.icon(
              onPressed: n == 0 ? null : _import,
              icon: const Icon(Icons.download_done),
              label: Text('Importar $n lançamento${n == 1 ? '' : 's'}'),
            ),
          ],
        ),
      ),
    );
  }
}

class _CandidateTile extends StatelessWidget {
  final ImportCandidate c;
  final VoidCallback onChanged;
  const _CandidateTile({required this.c, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final it = c.item;
    final enabled = c.status == ImportStatus.ready;
    final t = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.outline;
    final statusColor = switch (c.status) {
      ImportStatus.ready => it.kind == ItemKind.purchase ? incomeColor : debtColor,
      ImportStatus.duplicate => investColor,
      ImportStatus.ignored => muted,
    };
    return CheckboxListTile(
      dense: true,
      value: c.selected,
      onChanged: enabled
          ? (v) {
              c.selected = v ?? false;
              onChanged();
            }
          : null,
      controlAffinity: ListTileControlAffinity.leading,
      title: Text(it.isInstallment ? it.baseDescription : it.description, style: TextStyle(color: enabled ? null : muted)),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [
              dateBr(it.date),
              if (it.isInstallment) 'parcela ${it.installment}/${it.installments} (total ${brl(it.amount * it.installments!)})',
              if (it.cardSuffix != null) 'final ${it.cardSuffix}',
            ].join(' · '),
          ),
          if (c.plan != null && enabled)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: FilterChip(
                visualDensity: VisualDensity.compact,
                avatar: const Icon(Icons.flag_outlined, size: 16),
                label: Text('Vincular a ${c.plan!.name}'),
                selected: c.linkToPlan,
                onSelected: (v) {
                  c.linkToPlan = v;
                  onChanged();
                },
              ),
            ),
        ],
      ),
      secondary: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            brl(it.amount),
            style: t.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
              color: it.amount < 0 ? incomeColor : (enabled ? null : muted),
            ),
          ),
          Text(c.statusLabel, style: t.bodySmall?.copyWith(color: statusColor)),
        ],
      ),
    );
  }
}

/// Diálogo para definir a categoria de um gasto (e, opcionalmente, de outros iguais sem categoria).
Future<void> showCategorizeDialog(BuildContext context, Expense e) async {
  final s = context.read<AppState>();
  final similar = s.data.expenses
      .where((x) => x.id != e.id && x.isUncategorized && x.description.trim().toLowerCase() == e.description.trim().toLowerCase())
      .toList();
  var applyAll = similar.isNotEmpty;
  final chosen = await showDialog<Category>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: Text('Categoria de "${e.description}"'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final g in [ExpenseGroup.variable, ExpenseGroup.fixed]) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
                        child: Text(g.label, style: Theme.of(c).textTheme.labelLarge),
                      ),
                      for (final cat in s.data.categories.where((x) => x.group == g))
                        ListTile(
                          dense: true,
                          leading: Icon(Icons.circle, size: 14, color: Color(cat.color)),
                          title: Text(cat.name),
                          selected: cat.id == e.categoryId,
                          onTap: () => Navigator.pop(c, cat),
                        ),
                    ],
                  ],
                ),
              ),
              if (similar.isNotEmpty)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: applyAll,
                  onChanged: (v) => set(() => applyAll = v ?? false),
                  title: Text('Aplicar também aos outros ${similar.length} "${e.description}" sem categoria'),
                ),
            ],
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar'))],
      ),
    ),
  );
  if (chosen == null) return;
  s.categorize([e, if (applyAll) ...similar], chosen);
}
