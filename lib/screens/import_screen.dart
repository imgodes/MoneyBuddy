import 'package:file_selector/file_selector.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../import/bank_statement.dart';
import '../import/file_reader.dart';
import '../import/importer.dart';
import '../import/statement_parser.dart';
import '../logic/billing.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/month.dart';
import '../widgets/common.dart';
import 'bank_import_view.dart';

/// Importação de faturas (Nubank CSV / Inter, Itaú e Mercado Pago PDF / Itaú planilha) e de extratos de conta
/// (Santander CSV, revisados em [BankImportView]). Tudo entra como "Sem categoria".
///
/// O que já está no app é mesclado: lançamentos iguais não duplicam, os lançados à mão (ou vindos de
/// outro arquivo da mesma fatura) são reconhecidos, e o que foi importado antes mas sumiu do arquivo
/// aparece para o usuário decidir se exclui.
/// Abre a importação e, ao voltar com lançamentos importados, mostra o resumo.
Future<void> openImport(BuildContext context) async {
  final msg = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const ImportScreen()));
  if (msg == null || !context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
}

class ImportScreen extends StatefulWidget {
  /// Fatura já lida (nome do arquivo, conteúdo), para abrir direto na revisão. Usado em testes.
  @visibleForTesting
  final (String, ParsedStatement)? preloaded;

  /// Extrato de conta já lido, para abrir direto na revisão. Usado em testes.
  @visibleForTesting
  final (String, BankStatement)? preloadedBank;

  const ImportScreen({super.key, this.preloaded, this.preloadedBank});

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

  /// Extrato de conta escolhido (nome do arquivo, extrato).
  (String, BankStatement)? _bank;

  /// Importados antes para esta fatura, mas que não estão no arquivo.
  List<Expense> _missing = [];
  final Set<String> _remove = {};

  /// Os que sumiram da fatura e o usuário decidiu manter.
  final Set<String> _kept = {};

  AppState get _s => context.read<AppState>();

  @override
  void initState() {
    super.initState();
    final pre = widget.preloaded;
    if (pre != null) WidgetsBinding.instance.addPostFrameCallback((_) => setState(() => _load(pre.$1, pre.$2)));
    _bank = widget.preloadedBank;
  }

  void _load(String fileName, ParsedStatement st) {
    _bank = null;
    final card = _matchCard(st.bank);
    _fileName = fileName;
    _statement = st;
    _cardId = card?.id;
    _invoiceMonth = guessInvoiceMonth(st, fileName: fileName, card: card, fallback: _s.selectedMonth);
    _analyze();
  }

  Future<void> _pick() async {
    const group = XTypeGroup(
      label: 'Faturas e extratos',
      extensions: ['csv', 'pdf', 'xlsx'],
      uniformTypeIdentifiers: ['public.comma-separated-values-text', 'com.adobe.pdf', 'org.openxmlformats.spreadsheetml.sheet'],
    );
    final file = await openFile(acceptedTypeGroups: [group]);
    if (file == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final bytes = await file.readAsBytes();
      final bank = readBankStatement(file.name, bytes);
      if (bank != null) {
        setState(() {
          _statement = null;
          _bank = (file.name, bank);
        });
        return;
      }
      final st = await readStatement(file.name, bytes);
      setState(() => _load(file.name, st));
    } catch (e) {
      setState(() {
        _error = '$e';
        _bank = null;
        _statement = null;
      });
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
    _missing = missingFromStatement(
      candidates: _candidates,
      existing: _s.data.expenses,
      invoiceMonth: _invoiceMonth,
      cardId: _cardId,
      cards: _s.data.cards,
    );
    _remove.retainAll(_missing.map((e) => e.id));
    _kept.retainAll(_missing.map((e) => e.id));
  }

  int? get _suggestedDueDay =>
      _statement?.dueDate?.day ?? (_fileName == null ? null : NubankCsvParser.dueDateFromFileName(_fileName!)?.day);

  Future<void> _createCard() async {
    final due = _suggestedDueDay ?? 10;
    final card = CreditCard(
      id: newId(),
      name: _statement!.bank,
      dueDay: due,
      closingDay: _statement!.closingDate?.day ?? defaultClosingDay(due),
      color: switch (_statement!.bank) {
        'Nubank' => 0xFF820AD1,
        'Inter' => 0xFFFF7A00,
        'Itaú' => 0xFFEC7000,
        'Mercado Pago' => 0xFF00B1EA,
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
    final merges = _candidates.where((c) => c.merges).toList();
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
    _s.completeFromStatement([
      for (final c in merges) (expenseId: c.match!.id, importKey: c.key, dueMonth: c.firstCharge),
    ]);
    if (_remove.isNotEmpty) _s.deleteExpenses(_remove);
    _s.setMonth(_invoiceMonth);
    final n = expenses.length + linked.length;
    Navigator.pop(
      context,
      [
        if (n > 0) '$n lançamento(s) importado(s) em "Sem categoria".' else 'Nenhum lançamento novo.',
        if (merges.isNotEmpty) '${merges.length} já estava(m) lançado(s) e foi(ram) mesclado(s).',
        if (_remove.isNotEmpty) '${_remove.length} excluído(s) por não estar(em) mais na fatura.',
      ].join(' '),
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final bank = _bank;
    if (bank != null) return BankImportView(fileName: bank.$1, statement: bank.$2, onOtherFile: _pick);
    return Scaffold(
      appBar: AppBar(title: const Text('Importar fatura')),
      body: _statement == null ? _pickView() : _reviewView(wide),
      bottomNavigationBar: _statement == null || wide ? null : SafeArea(child: _actions(compact: true)),
    );
  }

  Widget _pickView() {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                importSteps(context, 1),
                const SizedBox(height: 20),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      children: [
                        Icon(Icons.receipt_long_outlined, size: 56, color: scheme.primary),
                        const SizedBox(height: 12),
                        Text('Importe a fatura do cartão ou o extrato da conta', style: t.headlineSmall, textAlign: TextAlign.center),
                        const SizedBox(height: 8),
                        Text(
                          'Você confere tudo antes de importar. Nada entra no app sem a sua confirmação.',
                          style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 20),
                        if (_loading)
                          const CircularProgressIndicator()
                        else
                          FilledButton.icon(
                            onPressed: _pick,
                            icon: const Icon(Icons.upload_file),
                            label: const Text('Escolher arquivo'),
                          ),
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
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Formatos aceitos', style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 8),
                        for (final (bank, format) in const [
                          ('Nubank', 'arquivo CSV exportado pelo app'),
                          ('Inter', 'PDF da fatura'),
                          ('Itaú', 'PDF da fatura ou planilha .xlsx de lançamentos (também da fatura aberta)'),
                          ('Mercado Pago', 'PDF da fatura do cartão'),
                          ('Santander', 'extrato da conta em CSV: traz o saldo inicial de cada mês'),
                        ])
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(Icons.description_outlined, size: 18, color: scheme.primary),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text.rich(
                                    TextSpan(
                                      children: [
                                        TextSpan(
                                          text: bank,
                                          style: const TextStyle(fontWeight: FontWeight.w600),
                                        ),
                                        TextSpan(text: ': $format'),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        const SizedBox(height: 8),
                        ..._facts(),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// O que acontece na importação (tela inicial e resumo).
  List<Widget> _facts() {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return [
      for (final (icon, text) in const [
        (Icons.event_repeat, 'Parcelados trazem as parcelas restantes para os próximos meses.'),
        (Icons.category_outlined, 'Tudo entra em "Sem categoria". Depois você escolhe em Lançamentos.'),
        (
          Icons.verified_outlined,
          'Reimportar a fatura (aberta ou fechada) não duplica nada. O que você lançou à mão é reconhecido.',
        ),
        (Icons.block, 'Pagamentos e saldo da fatura anterior ficam de fora.'),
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
    ];
  }

  Widget _reviewView(bool wide) {
    final s = context.watch<AppState>();
    final st = _statement!;
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final card = s.data.cards.where((c) => c.id == _cardId).firstOrNull;
    // _invoiceMonth já é o mês de VENCIMENTO (não o de saída do caixa, que muda com o dia de pagamento).
    final due = card != null ? _invoiceMonth.dateWithDay(card.dueDay) : null;

    final fileCard = Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        child: Wrap(
          spacing: 16,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 240, maxWidth: 420),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(10)),
                    child: Icon(Icons.description_outlined, color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _fileName!,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          'Lido como fatura ${st.bank}${st.total != null ? ' · total ${brl(st.total!)}' : ''}.',
                          style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              width: 220,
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
            SizedBox(
              width: 240,
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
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
                  child: Text(due != null ? DateFormat("d 'de' MMMM 'de' y", 'pt_BR').format(due) : _invoiceMonth.label),
                ),
              ),
            ),
            if (_matchCard(st.bank) == null)
              OutlinedButton.icon(
                onPressed: _createCard,
                icon: const Icon(Icons.add_card),
                label: Text('Criar cartão ${st.bank}${_suggestedDueDay != null ? ' (vence dia $_suggestedDueDay)' : ''}'),
              ),
            TextButton.icon(onPressed: _pick, icon: const Icon(Icons.swap_horiz), label: const Text('Outro arquivo')),
          ],
        ),
      ),
    );

    final newOnes = <ImportCandidate>[], known = <ImportCandidate>[], out = <ImportCandidate>[];
    for (final c in _candidates) {
      if (c.status == ImportStatus.duplicate || c.status == ImportStatus.existing) {
        known.add(c);
      } else if (const {ItemKind.payment, ItemKind.carriedBalance, ItemKind.refund}.contains(c.item.kind)) {
        out.add(c);
      } else {
        newOnes.add(c);
      }
    }

    final main = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (st.isOpen)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: debtColor.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(14)),
              child: Row(
                children: [
                  const Icon(Icons.hourglass_top, color: debtColor),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Fatura aberta${st.closingDate != null ? ' (fecha em ${dateBr(st.closingDate!)})' : ''}: '
                      'os valores são parciais e novos lançamentos ainda podem aparecer. '
                      'Importe de novo quando quiser, ou a fatura fechada depois: o que já entrou é reconhecido.',
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (newOnes.isNotEmpty)
          _CandidateGroup(
            title: 'Compras novas',
            hint: 'Entram como gasto na fatura que vence em ${_invoiceMonth.label}.',
            icon: Icons.add_shopping_cart,
            color: incomeColor,
            items: newOnes,
            onChanged: () => setState(() {}),
          ),
        if (known.isNotEmpty)
          _CandidateGroup(
            title: 'Já estava no app',
            hint:
                'Não vira outro gasto: o que já está no app recebe os dados da fatura e mantém a categoria. '
                'Marque só se for mesmo outra compra.',
            icon: Icons.merge,
            color: investColor,
            items: known,
            onChanged: () => setState(() {}),
          ),
        if (out.isNotEmpty)
          _CandidateGroup(
            title: 'Pagamentos e estornos',
            hint: 'Ficam de fora por padrão. Marque um estorno se quiser abater dos gastos.',
            icon: Icons.block,
            color: Colors.grey,
            items: out,
            onChanged: () => setState(() {}),
          ),
        if (_candidates.isEmpty)
          const EmptyState(icon: Icons.inbox_outlined, message: 'Nenhum lançamento encontrado neste arquivo.'),
        if (_missing.isNotEmpty) _missingCard(s),
      ],
    );

    final aside = Card(
      child: Padding(padding: const EdgeInsets.all(20), child: _summary(st, card)),
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1120),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                importSteps(context, 2),
                const SizedBox(height: 16),
                fileCard,
                const SizedBox(height: 12),
                if (wide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: main),
                      const SizedBox(width: 12),
                      SizedBox(width: 320, child: aside),
                    ],
                  )
                else ...[
                  main,
                  aside,
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// "Sumiu desta fatura": decidir, um a um, se mantém ou exclui.
  Widget _missingCard(AppState s) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: debtColor),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ImportGroupHeader(
                icon: Icons.help_outline,
                color: debtColor,
                title: _missing.length == 1 ? 'Sumiu desta fatura' : 'Sumiram desta fatura (${_missing.length})',
                hint:
                    'Foi importado antes para a fatura de ${_invoiceMonth.label} deste cartão e não está mais no arquivo. '
                    'Pode ser compra cancelada ou estornada, ou o banco mostra de outro jeito '
                    '(ex.: o IOF de cada compra na planilha vira um só no PDF).',
              ),
              for (final e in _missing)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5))),
                  ),
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(minWidth: 200, maxWidth: 360),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(e.description, style: const TextStyle(fontWeight: FontWeight.w500)),
                            Text(
                              [
                                dayMonth(e.date),
                                if (e.installments > 1) '${e.installments}x',
                                if (!e.isUncategorized)
                                  s.data.categories.where((c) => c.id == e.categoryId).firstOrNull?.name ?? '',
                              ].where((x) => x.isNotEmpty).join(' · '),
                              style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(brl(e.amount), style: const TextStyle(fontWeight: FontWeight.w600)),
                          const SizedBox(width: 12),
                          if (_remove.contains(e.id) || _kept.contains(e.id)) ...[
                            Text(
                              _remove.contains(e.id) ? 'Será excluído' : 'Mantido',
                              style: TextStyle(
                                fontWeight: FontWeight.w500,
                                color: _remove.contains(e.id) ? expenseColor : incomeColor,
                              ),
                            ),
                            TextButton(
                              onPressed: () => setState(() {
                                _remove.remove(e.id);
                                _kept.remove(e.id);
                              }),
                              child: const Text('Mudar'),
                            ),
                          ] else ...[
                            OutlinedButton(onPressed: () => setState(() => _kept.add(e.id)), child: const Text('Manter')),
                            const SizedBox(width: 8),
                            OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: expenseColor,
                                side: const BorderSide(color: expenseColor),
                              ),
                              onPressed: () => setState(() => _remove.add(e.id)),
                              child: const Text('Excluir lançamento'),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Resumo lateral "Vai entrar no app".
  Widget _summary(ParsedStatement st, CreditCard? card) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final selected = _candidates.where((c) => c.selected).toList();
    final sum = selected.fold(0.0, (a, c) => a + c.item.amount);
    final merges = _candidates.where((c) => c.merges).length;
    final dupes = _candidates.where((c) => c.status == ImportStatus.duplicate).length;
    final plans = selected.where((c) => c.linksPlan).length;
    // O total da fatura inclui o que já estava no app (mesclado ou importado antes).
    final inInvoice = _candidates
        .where((c) => c.selected || c.merges || c.status == ImportStatus.duplicate)
        .fold(0.0, (a, c) => a + c.item.amount);
    final matchesTotal = st.total != null && (inInvoice - st.total!).abs() < 0.01;
    final undecided = _missing.where((e) => !_remove.contains(e.id) && !_kept.contains(e.id)).length;
    final notes = [
      if (st.total != null)
        (
          matchesTotal ? Icons.check_circle : Icons.info_outline,
          matchesTotal ? incomeColor : scheme.onSurfaceVariant,
          matchesTotal ? 'Bate com o total da fatura (${brl(st.total!)}).' : 'Total da fatura: ${brl(st.total!)}.',
        ),
      if (merges > 0) (Icons.merge, investColor, '$merges já lançado(s) no app: recebe(m) os dados da fatura, sem duplicar.'),
      if (dupes > 0) (Icons.verified_outlined, investColor, '$dupes já importado(s) antes: não será(ão) duplicado(s).'),
      if (plans > 0) (Icons.flag_outlined, planColor, '$plans vinculado(s) a planos de compra: não vira(m) gasto novo.'),
      if (_remove.isNotEmpty) (Icons.delete_outline, expenseColor, '${_remove.length} será(ão) excluído(s).'),
      if (undecided > 0) (Icons.help_outline, debtColor, '$undecided sumiu(ram) da fatura sem decisão: fica(m) no app.'),
      if (card == null) (Icons.credit_card_off_outlined, debtColor, 'Sem cartão: os gastos contam no mês escolhido.'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Vai entrar no app', style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(brl(sum), style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w600)),
        ),
        Text(
          '${selected.length} de ${_candidates.length} lançamentos selecionados',
          style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
        for (final (icon, color, text) in notes)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 18, color: color),
                const SizedBox(width: 8),
                Expanded(child: Text(text, style: t.bodyMedium)),
              ],
            ),
          ),
        if (notes.isNotEmpty) const Divider(height: 20),
        ..._facts(),
        if (MediaQuery.sizeOf(context).width >= 900) ...[const SizedBox(height: 16), _actions(compact: false)],
      ],
    );
  }

  Widget _actions({required bool compact}) {
    final n = _candidates.where((c) => c.selected).length;
    final merges = _candidates.where((c) => c.merges).length;
    final changes = n + merges + _remove.length;
    final label = n > 0
        ? 'Importar $n lançamento${n == 1 ? '' : 's'}'
        : (changes > 0 ? 'Mesclar e aplicar' : 'Nada para importar');
    final import = FilledButton.icon(
      onPressed: changes == 0 ? null : _import,
      icon: const Icon(Icons.check),
      label: Text(label, overflow: TextOverflow.ellipsis),
    );
    final cancel = TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar'));
    if (compact) {
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            cancel,
            const SizedBox(width: 8),
            Flexible(child: import),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: 48, child: import),
        const SizedBox(height: 8),
        cancel,
      ],
    );
  }
}

/// Etapas: escolher arquivo, revisar e categorizar (feito depois em Lançamentos).
Widget importSteps(BuildContext context, int current) {
  final t = Theme.of(context).textTheme;
  final scheme = Theme.of(context).colorScheme;
  Widget step(int n, String label) {
    final done = n < current, now = n == current;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (done)
          const Icon(Icons.check_circle, size: 22, color: incomeColor)
        else
          Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: now ? scheme.primary : null,
              border: now ? null : Border.all(color: scheme.outline),
            ),
            child: Text('$n', style: t.labelSmall?.copyWith(color: now ? scheme.onPrimary : scheme.onSurfaceVariant)),
          ),
        const SizedBox(width: 8),
        Text(
          label,
          style: t.bodyMedium?.copyWith(
            fontWeight: now ? FontWeight.w600 : FontWeight.w500,
            color: done ? incomeColor : (now ? scheme.onSurface : scheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }

  Widget line() => Container(width: 32, height: 1, color: scheme.outlineVariant);
  return Semantics(
    label: 'Etapa $current de 3',
    child: Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [step(1, 'Escolher arquivo'), line(), step(2, 'Revisar lançamentos'), line(), step(3, 'Categorizar')],
    ),
  );
}

class ImportGroupHeader extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String hint;
  final Widget? trailing;
  const ImportGroupHeader({super.key, required this.icon, required this.color, required this.title, required this.hint, this.trailing});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(color: color.withValues(alpha: 0.15), shape: BoxShape.circle),
            child: Icon(icon, size: 18, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                Text(hint, style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Um grupo da revisão (compras novas, já no app, pagamentos e estornos).
class _CandidateGroup extends StatelessWidget {
  final String title;
  final String hint;
  final IconData icon;
  final Color color;
  final List<ImportCandidate> items;
  final VoidCallback onChanged;

  const _CandidateGroup({
    required this.title,
    required this.hint,
    required this.icon,
    required this.color,
    required this.items,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final selectable = items.where((c) => c.selectable).toList();
    final allOn = selectable.isNotEmpty && selectable.every((c) => c.selected);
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
                title: title,
                hint: hint,
                trailing: selectable.length > 1 && title == 'Compras novas'
                    ? TextButton(
                        onPressed: () {
                          for (final c in selectable) {
                            c.selected = !allOn;
                          }
                          onChanged();
                        },
                        child: Text(allOn ? 'Desmarcar todas' : 'Marcar todas'),
                      )
                    : null,
              ),
              for (final c in items) _CandidateRow(c: c, onChanged: onChanged),
            ],
          ),
        ),
      ),
    );
  }
}

class _CandidateRow extends StatelessWidget {
  final ImportCandidate c;
  final VoidCallback onChanged;
  const _CandidateRow({required this.c, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final it = c.item;
    final enabled = c.selectable;
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final (String tag, Color tagColor) = switch (c.status) {
      ImportStatus.duplicate => ('Já importado', investColor),
      ImportStatus.existing => c.selected ? ('Vira outro gasto', debtColor) : ('Junta com o existente', investColor),
      ImportStatus.ignored => (
        it.kind == ItemKind.carriedBalance ? 'Saldo anterior · ignorado' : 'Ignorado',
        scheme.onSurfaceVariant,
      ),
      ImportStatus.ready => switch (it.kind) {
        ItemKind.refund => (c.selected ? 'Estorno · abate dos gastos' : 'Estorno', debtColor),
        ItemKind.fee => ('Encargo', debtColor),
        _ => (c.selected ? 'Novo' : 'Não entra', c.selected ? incomeColor : scheme.onSurfaceVariant),
      },
    };
    final sub = [
      dayMonth(it.date),
      if (it.isInstallment) 'parcela ${it.installment}/${it.installments} de ${brl(it.amount * it.installments!)}',
      if (it.cardSuffix != null) 'final ${it.cardSuffix}',
      if (it.kind == ItemKind.payment) 'pagamento da fatura anterior',
    ].join(' · ');
    final toggle = enabled
        ? () {
            c.selected = !c.selected;
            onChanged();
          }
        : null;

    return InkWell(
      onTap: toggle,
      child: Container(
        constraints: const BoxConstraints(minHeight: 60),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5))),
        ),
        child: Row(
          children: [
            Checkbox(value: c.selected, onChanged: toggle == null ? null : (_) => toggle()),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    it.isInstallment ? it.baseDescription : it.description,
                    style: TextStyle(fontWeight: FontWeight.w500, color: enabled && c.selected ? null : scheme.onSurfaceVariant),
                  ),
                  Text(sub, style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                  if (c.status == ImportStatus.existing && c.match != null)
                    Text(
                      c.selected
                          ? 'Vai virar outro gasto, além de "${c.match!.description}" (${dayMonth(c.match!.date)})'
                          : 'Já está no app como "${c.match!.description}" (${dayMonth(c.match!.date)}): só recebe os dados da fatura',
                      style: t.bodySmall?.copyWith(color: investColor),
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
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  brl(it.amount),
                  style: t.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: it.amount < 0 ? incomeColor : (enabled && c.selected ? null : scheme.onSurfaceVariant),
                  ),
                ),
                Text(
                  tag,
                  style: t.bodySmall?.copyWith(color: tagColor, fontWeight: FontWeight.w500),
                ),
              ],
            ),
          ],
        ),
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
