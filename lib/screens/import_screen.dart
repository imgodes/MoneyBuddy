import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../import/bank_statement.dart';
import '../import/file_reader.dart';
import '../import/importer.dart';
import '../import/statement_parser.dart';
import '../logic/billing.dart';
import '../logic/categorize.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/month.dart';
import '../widgets/category_picker.dart';
import '../widgets/common.dart';
import 'bank_import_view.dart';

/// Título e subtítulo no cabeçalho da janela larga.
const importHeader = ('Importar dados', 'Faturas de cartão e extratos da conta, com revisão antes de entrar.');

/// Quem estiver dentro do app (não em tela aberta por cima) abre a importação como mais uma tela do menu.
class ImportScope extends InheritedWidget {
  final VoidCallback open;
  const ImportScope({super.key, required this.open, required super.child});

  @override
  bool updateShouldNotify(ImportScope old) => false;
}

/// Abre a importação. Fora do menu (assistente inicial), abre por cima e mostra o resumo ao voltar.
Future<void> openImport(BuildContext context) async {
  final scope = context.getInheritedWidgetOfExactType<ImportScope>();
  if (scope != null) return scope.open();
  final msg = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const ImportScreen()));
  if (msg == null || !context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
}

const _formats = [
  ('Nubank', 'arquivo CSV exportado pelo app'),
  ('Inter', 'PDF da fatura'),
  ('Itaú', 'PDF da fatura ou planilha .xlsx de lançamentos (também da fatura aberta)'),
  ('Mercado Pago', 'PDF da fatura do cartão'),
  ('Santander', 'extrato da conta em CSV: traz o saldo inicial de cada mês'),
];

const _facts = [
  (Icons.category_outlined, 'A categoria vem de compras iguais que você já categorizou. Você troca ou escolhe na revisão.'),
  (Icons.event_repeat, 'Compras parceladas trazem as parcelas que faltam para os próximos meses.'),
  (Icons.verified_outlined, 'Importar o mesmo arquivo de novo não duplica nada. O que você lançou à mão é reconhecido.'),
  (Icons.block, 'Pagamentos da fatura e saldo anterior ficam de fora.'),
];

Widget _factLines(BuildContext context) {
  final scheme = Theme.of(context).colorScheme;
  return Column(children: [
    for (final (icon, text) in _facts)
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 18, color: scheme.primary),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: TextStyle(color: scheme.onSurfaceVariant))),
        ]),
      ),
  ]);
}

Widget _formatLines(BuildContext context) => Column(children: [
  for (final (bank, format) in _formats)
    Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.description_outlined, size: 18, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Text.rich(TextSpan(children: [
            TextSpan(text: bank, style: const TextStyle(fontWeight: FontWeight.w600)),
            TextSpan(text: ': $format'),
          ])),
        ),
      ]),
    ),
]);

/// "Como funciona" do cabeçalho.
Future<void> showImportHelp(BuildContext context) => showDialog<void>(
  context: context,
  builder: (c) => AlertDialog(
    title: const Text('Como funciona a importação'),
    content: SizedBox(
      width: 480,
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          _factLines(c),
          const SizedBox(height: 16),
          Text('Arquivos aceitos', style: Theme.of(c).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          _formatLines(c),
        ]),
      ),
    ),
    actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Entendi'))],
  ),
);

/// Moldura das telas de importação. Dentro do app ([embedded]) o título fica no cabeçalho do menu;
/// aberta por cima, tem a própria barra. [actions] fica fixo embaixo quando não há lugar para o resumo ao lado.
class ImportFrame extends StatelessWidget {
  final bool embedded;
  final Widget child;
  final Widget? actions;
  const ImportFrame({super.key, required this.embedded, required this.child, this.actions});

  @override
  Widget build(BuildContext context) {
    final bottom = actions == null ? null : Material(elevation: 6, child: SafeArea(top: false, child: actions!));
    if (embedded) return Column(children: [Expanded(child: child), ?bottom]);
    return Scaffold(appBar: AppBar(title: Text(importHeader.$1)), body: child, bottomNavigationBar: bottom);
  }
}

/// Importação de faturas (Nubank CSV / Inter, Itaú e Mercado Pago PDF / Itaú planilha) e de extratos de conta
/// (Santander CSV, revisados em [BankImportView]). A categoria de cada compra é escolhida na revisão, a partir
/// da sugestão do histórico; sem escolha, entra como "Sem categoria".
///
/// O que já está no app é mesclado: lançamentos iguais não duplicam, os lançados à mão (ou vindos de
/// outro arquivo da mesma fatura) são reconhecidos, e o que foi importado antes mas sumiu do arquivo
/// aparece para o usuário decidir se exclui.
class ImportScreen extends StatefulWidget {
  /// Fatura já lida (nome do arquivo, conteúdo), para abrir direto na revisão. Usado em testes.
  @visibleForTesting
  final (String, ParsedStatement)? preloaded;

  /// Extrato de conta já lido, para abrir direto na revisão. Usado em testes.
  @visibleForTesting
  final (String, BankStatement)? preloadedBank;

  /// Dentro do menu do app: chamado no fim, com o resumo do que entrou (null se cancelou).
  /// Sem ele, a tela foi aberta por cima e fecha devolvendo o resumo.
  final ValueChanged<String?>? onClose;

  const ImportScreen({super.key, this.preloaded, this.preloadedBank, this.onClose});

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

  /// Pagamentos e estornos à mostra (começam recolhidos).
  bool _showOut = false;

  void _close([String? message]) => widget.onClose != null ? widget.onClose!(message) : Navigator.pop(context, message);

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
    // Trocar o cartão ou o mês analisa tudo de novo, sem perder as categorias já escolhidas.
    final chosen = {for (final c in _candidates) c.item: c.category};
    _candidates = analyzeStatement(
      statement: _statement!,
      invoiceMonth: _invoiceMonth,
      cardId: _cardId,
      existing: _s.data.expenses,
      plans: _s.data.plans,
      cards: _s.data.cards,
    );
    for (final c in _candidates) {
      c.category = chosen.containsKey(c.item) ? chosen[c.item] : suggestCategory(_s.data, c.description);
    }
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

  /// Categoria de uma compra; as outras iguais do arquivo que ainda não têm acompanham.
  void _setCategory(ImportCandidate c, Category? category) => setState(() {
    c.category = category;
    if (category == null) return;
    for (final x in _candidates) {
      if (x.category == null && descriptionKey(x.description) == descriptionKey(c.description)) x.category = category;
    }
  });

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
    final loose = expenses.where((e) => e.isUncategorized).length;
    _close(
      [
        if (n > 0) '${count(n, 'lançamento importado', 'lançamentos importados')}.' else 'Nenhum lançamento novo.',
        if (loose > 0) '${count(loose, 'ficou', 'ficaram')} sem categoria.',
        if (merges.isNotEmpty)
          '${count(merges.length, 'já estava no app e recebeu', 'já estavam no app e receberam')} os dados da fatura.',
        if (_remove.isNotEmpty) '${count(_remove.length, 'excluído', 'excluídos')} por não estar mais na fatura.',
      ].join(' '),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bank = _bank;
    final embedded = widget.onClose != null;
    if (bank != null) {
      return BankImportView(
        fileName: bank.$1,
        statement: bank.$2,
        onOtherFile: _pick,
        embedded: embedded,
        onClose: _close,
      );
    }
    if (_statement == null) return ImportFrame(embedded: embedded, child: _pickView());
    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 900;
        return ImportFrame(embedded: embedded, actions: wide ? null : _actions(compact: true), child: _reviewView(wide));
      },
    );
  }

  Widget _pickView() {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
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
                        IconBadge(Icons.receipt_long_outlined, color: brandColor, size: 64),
                        const SizedBox(height: 14),
                        Text(
                          'Escolha a fatura do cartão ou o extrato da conta',
                          style: t.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Você confere e categoriza antes. Nada entra no app sem a sua confirmação.',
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
                            style: TextStyle(color: expenseColor.ink(context)),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SectionCard(title: 'Arquivos aceitos', child: _formatLines(context)),
                const SizedBox(height: 12),
                SectionCard(title: 'O que acontece na importação', child: _factLines(context)),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _reviewView(bool wide) {
    final s = context.watch<AppState>();
    final st = _statement!;
    final scheme = Theme.of(context).colorScheme;
    final card = s.data.cards.where((c) => c.id == _cardId).firstOrNull;
    // _invoiceMonth já é o mês de VENCIMENTO (não o de saída do caixa, que muda com o dia de pagamento).
    final due = card != null ? _invoiceMonth.dateWithDay(card.dueDay) : null;

    final fileCard = ImportFileCard(
      icon: Icons.description_outlined,
      fileName: _fileName!,
      notes: ['Lida como fatura ${st.bank}${st.total != null ? ' · total ${brl(st.total!)}' : ''}'],
      onOtherFile: _pick,
      fields: [
        SizedBox(
          width: 180,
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
          width: 250,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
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
                labelText: 'Vencimento',
                suffixIcon: Icon(Icons.calendar_today_outlined, size: 18),
              ),
              child: Text(due != null ? dateLong(due) : _invoiceMonth.label, overflow: TextOverflow.ellipsis),
            ),
          ),
        ),
        if (_matchCard(st.bank) == null)
          OutlinedButton.icon(
            onPressed: _createCard,
            icon: const Icon(Icons.add_card),
            label: Text('Criar cartão ${st.bank}${_suggestedDueDay != null ? ' (vence dia $_suggestedDueDay)' : ''}'),
          ),
      ],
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
    final suggested = newOnes.any((c) => suggestCategory(s.data, c.description) != null);
    void refresh() => setState(() {});

    final main = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (st.isOpen)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: debtColor.soft(context), borderRadius: BorderRadius.circular(14)),
              child: Row(
                children: [
                  Icon(Icons.hourglass_top, color: debtColor.ink(context)),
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
            title: count(newOnes.length, 'compra nova', 'compras novas'),
            hint: suggested
                ? 'As categorias sugeridas vêm do seu histórico. Troque nas que quiser.'
                : 'Escolha a categoria de cada uma, ou deixe para depois em Lançamentos.',
            icon: Icons.shopping_bag_outlined,
            color: brandColor,
            items: newOnes,
            total: _candidates.length,
            onCategory: _setCategory,
            onChanged: refresh,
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
            onCategory: _setCategory,
            onChanged: refresh,
          ),
        if (out.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 12, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.info_outline, size: 18, color: scheme.onSurfaceVariant),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text.rich(
                            TextSpan(
                              children: [
                                const TextSpan(
                                  text: 'Pagamentos e estornos ficam de fora. ',
                                  style: TextStyle(fontWeight: FontWeight.w600),
                                ),
                                TextSpan(
                                  text: 'Somam ${brl(out.fold(0.0, (a, c) => a + c.item.amount.abs()))}.'
                                      '${out.any((c) => c.selectable) ? ' Um estorno pode ser marcado para abater dos gastos.' : ''}',
                                ),
                              ],
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () => setState(() => _showOut = !_showOut),
                          child: Text(_showOut ? 'Esconder' : 'Ver ${count(out.length, 'item', 'itens')}'),
                        ),
                      ],
                    ),
                    if (_showOut)
                      for (final c in out) _CandidateRow(c: c, onChanged: refresh, onCategory: _setCategory),
                  ],
                ),
              ),
            ),
          ),
        if (_candidates.isEmpty)
          const EmptyState(icon: Icons.inbox_outlined, message: 'Nenhum lançamento encontrado neste arquivo.'),
        if (_missing.isNotEmpty) _missingCard(s),
      ],
    );

    return ImportReviewLayout(
      wide: wide,
      file: fileCard,
      main: main,
      aside: _summary(st, card, wide: wide, ignored: out.where((c) => !c.selected).length),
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
          borderRadius: BorderRadius.circular(cardRadius),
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
                    'Foi importado antes para a fatura de ${_invoiceMonth.name} deste cartão e não está mais no arquivo. '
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
                                color: _remove.contains(e.id) ? expenseColor.ink(context) : incomeColor.ink(context),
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

  /// "Revisão final": quanto entra, o que vai acontecer, categorias preenchidas e o botão de importar.
  Widget _summary(ParsedStatement st, CreditCard? card, {required bool wide, required int ignored}) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final selected = _candidates.where((c) => c.selected).toList();
    final sum = selected.fold(0.0, (a, c) => a + c.item.amount);
    final merges = _candidates.where((c) => c.merges).length;
    final dupes = _candidates.where((c) => c.status == ImportStatus.duplicate).length;
    final plans = selected.where((c) => c.linksPlan).length;
    // Quem vira gasto novo e precisa de categoria (a compra de um plano já tem a dela).
    final entering = selected.where((c) => !c.linksPlan).toList();
    final filled = entering.where((c) => c.category != null).length;
    final parcels = entering.where((c) => c.item.isInstallment && c.item.installment! < c.item.installments!).length;
    // O total da fatura inclui o que já estava no app (mesclado ou importado antes).
    final inInvoice = _candidates
        .where((c) => c.selected || c.merges || c.status == ImportStatus.duplicate)
        .fold(0.0, (a, c) => a + c.item.amount);
    final matchesTotal = st.total != null && (inInvoice - st.total!).abs() < 0.01;
    final undecided = _missing.where((e) => !_remove.contains(e.id) && !_kept.contains(e.id)).length;
    final notes = [
      if (entering.isNotEmpty)
        (
          Icons.check,
          incomeColor,
          '${count(entering.length, 'lançamento novo entra', 'lançamentos novos entram')} na fatura de ${_invoiceMonth.name}.',
        ),
      if (parcels > 0)
        (Icons.check, incomeColor, '${count(parcels, 'parcelamento segue', 'parcelamentos seguem')} nos próximos meses.'),
      if (merges > 0)
        (
          Icons.merge,
          investColor,
          '${count(merges, 'já está no app e recebe', 'já estão no app e recebem')} os dados da fatura, sem duplicar.',
        ),
      if (dupes > 0)
        (Icons.verified_outlined, investColor, '${count(dupes, 'já importado', 'já importados')} antes: não entra de novo.'),
      if (merges == 0 && dupes == 0 && entering.isNotEmpty) (Icons.check, incomeColor, 'Nada duplicado.'),
      if (plans > 0)
        (
          Icons.flag_outlined,
          planColor,
          '${count(plans, 'é a compra de um plano e não vira', 'são compras de planos e não viram')} gasto novo.',
        ),
      if (st.total != null)
        (
          matchesTotal ? Icons.check : Icons.info_outline,
          matchesTotal ? incomeColor : scheme.onSurfaceVariant,
          matchesTotal ? 'Bate com o total da fatura (${brl(st.total!)}).' : 'Total da fatura: ${brl(st.total!)}.',
        ),
      if (_remove.isNotEmpty)
        (Icons.delete_outline, expenseColor, '${count(_remove.length, 'lançamento sai', 'lançamentos saem')} do app.'),
      if (undecided > 0)
        (
          Icons.help_outline,
          debtColor,
          '${count(undecided, 'sumiu da fatura sem decisão: fica', 'sumiram da fatura sem decisão: ficam')} no app.',
        ),
      if (card == null) (Icons.credit_card_off_outlined, debtColor, 'Sem cartão: os gastos contam no mês escolhido.'),
    ];

    final byCategory = <Category, double>{};
    for (final c in entering) {
      if (c.category != null && c.item.amount > 0) {
        byCategory.update(c.category!, (v) => v + c.item.amount, ifAbsent: () => c.item.amount);
      }
    }
    final top = byCategory.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final strong = t.bodyMedium?.copyWith(fontWeight: FontWeight.w600);
    final muted = t.bodySmall?.copyWith(color: scheme.onSurfaceVariant);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ImportSummaryHead(
          title: selected.isEmpty
              ? 'Nada selecionado'
              : filled == entering.length
              ? 'Tudo certo para importar'
              : 'Pronto para importar',
          value: sum,
        ),
        Text(
          '${count(selected.length, 'lançamento', 'lançamentos')}'
          '${entering.isEmpty ? '' : ' · ${count(filled, 'categoria definida', 'categorias definidas')}'}',
          style: t.bodyMedium?.copyWith(
            color: filled == entering.length ? incomeColor.ink(context) : scheme.onSurfaceVariant,
            fontWeight: FontWeight.w500,
          ),
        ),
        const Divider(height: 24),
        Text('O que vai acontecer', style: strong),
        const SizedBox(height: 4),
        for (final (icon, color, text) in notes) ImportNote(icon: icon, color: color, text: text),
        if (entering.isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: (filled == entering.length ? incomeColor : debtColor).soft(context),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: Text('Categorias preenchidas', style: strong)),
                    Text('$filled de ${entering.length}', style: strong),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: filled / entering.length,
                    minHeight: 7,
                    color: incomeColor,
                    backgroundColor: scheme.surfaceContainerLowest,
                  ),
                ),
                if (filled < entering.length) ...[
                  const SizedBox(height: 6),
                  Text('As outras entram em "Sem categoria" e aparecem no Início até você escolher.', style: t.bodySmall),
                ],
              ],
            ),
          ),
        ],
        if (ignored > 0) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: Text('Pagamentos e estornos', style: muted)),
              Text(count(ignored, 'ignorado', 'ignorados'), style: muted?.copyWith(fontWeight: FontWeight.w600)),
            ],
          ),
        ],
        if (top.isNotEmpty) ...[
          const Divider(height: 24),
          Text('Maiores categorias', style: strong),
          for (final MapEntry(key: c, value: v) in top.take(3))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(c.name, style: t.bodySmall, overflow: TextOverflow.ellipsis)),
                      Text(brl(v), style: t.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: v / top.first.value,
                      minHeight: 5,
                      color: Color(c.color),
                      backgroundColor: scheme.surfaceContainerHighest,
                    ),
                  ),
                ],
              ),
            ),
        ],
        if (wide) ...[
          const SizedBox(height: 20),
          _actions(compact: false),
          const SizedBox(height: 8),
          Text(
            'Você pode mudar categorias depois, em Lançamentos. Nada entra no app até você confirmar.',
            style: muted,
          ),
        ],
      ],
    );
  }

  Widget _actions({required bool compact}) {
    final n = _candidates.where((c) => c.selected).length;
    final merges = _candidates.where((c) => c.merges).length;
    final changes = n + merges + _remove.length;
    return ImportActions(
      compact: compact,
      label: n > 0
          ? 'Importar ${count(n, 'lançamento', 'lançamentos')}'
          : (changes > 0 ? 'Aplicar' : 'Nada para importar'),
      onImport: changes == 0 ? null : _import,
      onCancel: _close,
    );
  }
}

/// "1 compra nova", "3 compras novas".
String count(int n, String one, String many) => '$n ${n == 1 ? one : many}';

/// Etapas da importação. Categorizar faz parte da revisão.
Widget importSteps(BuildContext context, int current) {
  final t = Theme.of(context).textTheme;
  final scheme = Theme.of(context).colorScheme;
  Widget step(int n, String label) {
    final done = n < current, now = n == current;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: done ? incomeColor.soft(context) : (now ? scheme.primary : null),
            border: done || now ? null : Border.all(color: scheme.outline),
          ),
          child: done
              ? Icon(Icons.check, size: 15, color: incomeColor.ink(context))
              : Text('$n', style: t.labelMedium?.copyWith(color: now ? scheme.onPrimary : scheme.onSurfaceVariant)),
        ),
        const SizedBox(width: 8),
        Text(
          label,
          style: t.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
            color: done || now ? scheme.primary : scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  return Semantics(
    label: 'Etapa $current de 2',
    child: Wrap(
      spacing: 10,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        step(1, 'Arquivo'),
        Container(width: 32, height: 1, color: scheme.outlineVariant),
        step(2, 'Revisar e categorizar'),
      ],
    ),
  );
}

/// Arquivo lido, com os campos que mudam a análise (cartão, vencimento, período) e "Trocar arquivo".
class ImportFileCard extends StatelessWidget {
  final IconData icon;
  final String fileName;
  final List<String> notes;
  final List<Widget> fields;
  final VoidCallback onOtherFile;
  const ImportFileCard({
    super.key,
    required this.icon,
    required this.fileName,
    required this.notes,
    required this.fields,
    required this.onOtherFile,
  });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final ok = incomeColor.ink(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        child: Wrap(
          spacing: 16,
          runSpacing: 14,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 240, maxWidth: 460),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconBadge(icon, color: brandColor, size: 44),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          fileName,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                          overflow: TextOverflow.ellipsis,
                        ),
                        for (final (i, n) in notes.indexed)
                          Text.rich(
                            TextSpan(
                              children: [
                                if (i == 0)
                                  WidgetSpan(
                                    alignment: PlaceholderAlignment.middle,
                                    child: Padding(
                                      padding: const EdgeInsets.only(right: 4),
                                      child: Icon(Icons.check, size: 14, color: ok),
                                    ),
                                  ),
                                TextSpan(text: n),
                              ],
                            ),
                            style: t.bodySmall?.copyWith(
                              color: i == 0 ? ok : Theme.of(context).colorScheme.onSurfaceVariant,
                              fontWeight: i == 0 ? FontWeight.w500 : null,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ...fields,
                TextButton(onPressed: onOtherFile, child: const Text('Trocar arquivo')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Etapas, arquivo, lista e a revisão final: ao lado se couber, senão embaixo da lista.
class ImportReviewLayout extends StatelessWidget {
  final bool wide;
  final Widget file, main, aside;
  const ImportReviewLayout({super.key, required this.wide, required this.file, required this.main, required this.aside});

  @override
  Widget build(BuildContext context) {
    final card = Card(child: Padding(padding: const EdgeInsets.all(20), child: aside));
    return ListView(
      padding: pagePadding(context),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1200),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                importSteps(context, 2),
                const SizedBox(height: 14),
                file,
                const SizedBox(height: 14),
                if (wide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: main),
                      const SizedBox(width: 14),
                      SizedBox(width: 320, child: card),
                    ],
                  )
                else ...[
                  main,
                  card,
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class ImportSummaryHead extends StatelessWidget {
  final String title;
  final double? value;
  const ImportSummaryHead({super.key, required this.title, this.value});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'REVISÃO FINAL',
          semanticsLabel: 'Revisão final',
          style: t.labelSmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            letterSpacing: 1.2,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        Text(title, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
        if (value != null)
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(brl(value!), style: t.headlineMedium?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.5)),
          ),
      ],
    );
  }
}

class ImportNote extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;
  const ImportNote({super.key, required this.icon, required this.color, required this.text});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 17, color: color.ink(context)),
        const SizedBox(width: 8),
        Expanded(child: Text(text)),
      ],
    ),
  );
}

/// Importar e Cancelar: empilhados no resumo ou lado a lado na barra de baixo.
class ImportActions extends StatelessWidget {
  final bool compact;
  final String label;
  final VoidCallback? onImport;
  final VoidCallback onCancel;
  const ImportActions({
    super.key,
    required this.compact,
    required this.label,
    required this.onImport,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final import = FilledButton.icon(
      onPressed: onImport,
      iconAlignment: IconAlignment.end,
      icon: const Icon(Icons.arrow_forward, size: 18),
      label: Text(label, overflow: TextOverflow.ellipsis),
    );
    final cancel = TextButton(onPressed: onCancel, child: const Text('Cancelar'));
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
        const SizedBox(height: 4),
        cancel,
      ],
    );
  }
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
          IconBadge(icon, color: color, round: true),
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

/// Um grupo da revisão (compras novas ou já no app).
class _CandidateGroup extends StatelessWidget {
  final String title;
  final String hint;
  final IconData icon;
  final Color color;
  final List<ImportCandidate> items;

  /// Transações no arquivo inteiro. Só nas compras novas: mostra "Selecionar todas" e quantas entram.
  final int? total;
  final void Function(ImportCandidate c, Category? category) onCategory;
  final VoidCallback onChanged;

  const _CandidateGroup({
    required this.title,
    required this.hint,
    required this.icon,
    required this.color,
    required this.items,
    required this.onCategory,
    required this.onChanged,
    this.total,
  });

  @override
  Widget build(BuildContext context) {
    final selectable = items.where((c) => c.selectable).toList();
    final on = selectable.where((c) => c.selected).length;
    void setAll(bool v) {
      for (final c in selectable) {
        c.selected = v;
      }
      onChanged();
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ImportGroupHeader(icon: icon, color: color, title: title, hint: hint),
              if (total != null && selectable.length > 1)
                InkWell(
                  onTap: () => setAll(on < selectable.length),
                  borderRadius: BorderRadius.circular(8),
                  child: Row(
                    children: [
                      Checkbox(
                        tristate: true,
                        value: on == 0 ? false : (on == selectable.length ? true : null),
                        onChanged: (_) => setAll(on < selectable.length),
                      ),
                      const SizedBox(width: 6),
                      const Text('Selecionar todas', style: TextStyle(fontWeight: FontWeight.w600)),
                      const SizedBox(width: 14),
                      Flexible(
                        child: Text(
                          '$on de $total transações entram',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                        ),
                      ),
                    ],
                  ),
                ),
              for (final c in items) _CandidateRow(c: c, onChanged: onChanged, onCategory: onCategory),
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
  final void Function(ImportCandidate c, Category? category) onCategory;
  const _CandidateRow({required this.c, required this.onChanged, required this.onCategory});

  @override
  Widget build(BuildContext context) {
    final it = c.item;
    final enabled = c.selectable;
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    // Uma compra nova marcada dispensa etiqueta: o seletor de categoria já diz que ela entra.
    final (String, Color)? tag = switch (c.status) {
      ImportStatus.duplicate => ('Já importado', investColor),
      ImportStatus.existing => c.selected ? ('Vira outro gasto', debtColor) : ('Junta com o existente', investColor),
      ImportStatus.ignored => (
        it.kind == ItemKind.carriedBalance ? 'Saldo anterior · ignorado' : 'Ignorado',
        scheme.onSurfaceVariant,
      ),
      ImportStatus.ready => switch (it.kind) {
        ItemKind.refund => (c.selected ? 'Estorno · abate dos gastos' : 'Estorno', debtColor),
        ItemKind.fee => ('Encargo', debtColor),
        _ => c.selected ? null : ('Não entra', scheme.onSurfaceVariant),
      },
    };
    final toggle = enabled
        ? () {
            c.selected = !c.selected;
            onChanged();
          }
        : null;
    final muted = t.bodySmall?.copyWith(color: scheme.onSurfaceVariant);

    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          c.description,
          style: TextStyle(fontWeight: FontWeight.w600, color: enabled && c.selected ? null : scheme.onSurfaceVariant),
        ),
        Text.rich(
          TextSpan(
            text: dayMonth(it.date),
            children: [
              if (it.isInstallment)
                TextSpan(
                  text: ' · parcela ${it.installment}/${it.installments} de ${brl(it.amount * it.installments!)}',
                  style: TextStyle(color: investColor.ink(context), fontWeight: FontWeight.w500),
                ),
              if (it.cardSuffix != null) TextSpan(text: ' · final ${it.cardSuffix}'),
              if (it.kind == ItemKind.payment) const TextSpan(text: ' · pagamento da fatura anterior'),
            ],
          ),
          style: muted,
        ),
        if (c.status == ImportStatus.existing && c.match != null)
          Text(
            c.selected
                ? 'Vai virar outro gasto, além de "${c.match!.description}" (${dayMonth(c.match!.date)})'
                : 'Já está no app como "${c.match!.description}" (${dayMonth(c.match!.date)}): só recebe os dados da fatura',
            style: t.bodySmall?.copyWith(color: investColor.ink(context)),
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
    );
    final amount = Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          brl(it.amount),
          style: t.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
            color: it.amount < 0 ? incomeColor.ink(context) : (enabled && c.selected ? null : scheme.onSurfaceVariant),
          ),
        ),
        if (tag != null)
          Text(
            tag.$1,
            style: t.bodySmall?.copyWith(color: tag.$2.ink(context), fontWeight: FontWeight.w500),
          ),
      ],
    );
    final picker = c.selected && enabled && !c.linksPlan
        ? CategoryPicker(value: c.category, what: c.description, onChanged: (v) => onCategory(c, v))
        : null;

    return ImportRow(
      checkbox: Checkbox(value: c.selected, onChanged: toggle == null ? null : (_) => toggle()),
      onTap: toggle,
      info: info,
      amount: amount,
      picker: picker,
    );
  }
}

/// Linha da revisão: marcar, descrição, valor e categoria. Sem largura, a categoria vai para baixo.
class ImportRow extends StatelessWidget {
  final Widget checkbox, info, amount;
  final Widget? picker;
  final VoidCallback? onTap;
  const ImportRow({
    super.key,
    required this.checkbox,
    required this.info,
    required this.amount,
    this.picker,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Container(
      constraints: const BoxConstraints(minHeight: 60),
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.5))),
      ),
      child: LayoutBuilder(
        builder: (context, c) {
          final side = c.maxWidth >= 560;
          final row = Row(
            children: [
              checkbox,
              const SizedBox(width: 6),
              Expanded(child: info),
              const SizedBox(width: 12),
              amount,
              if (side && picker != null) ...[const SizedBox(width: 14), SizedBox(width: 210, child: picker)],
            ],
          );
          if (side || picker == null) return row;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              row,
              Padding(padding: const EdgeInsets.only(left: 46, top: 6), child: picker),
            ],
          );
        },
      ),
    ),
  );
}

/// Diálogo para definir a categoria de um gasto (e, opcionalmente, de outros iguais sem categoria).
Future<void> showCategorizeDialog(BuildContext context, Expense e) async {
  final s = context.read<AppState>();
  final similar = s.data.expenses
      .where((x) => x.id != e.id && x.isUncategorized && descriptionKey(x.description) == descriptionKey(e.description))
      .toList();
  var applyAll = similar.isNotEmpty;
  final chosen = await pickCategory(
    context,
    title: 'Categoria de "${e.description}"',
    selectedId: e.categoryId,
    footer: similar.isEmpty
        ? null
        : (_) => StatefulBuilder(
            builder: (_, set) => CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: applyAll,
              onChanged: (v) => set(() => applyAll = v ?? false),
              title: Text('Aplicar também aos outros ${similar.length} "${e.description}" sem categoria'),
            ),
          ),
  );
  if (chosen == null) return;
  s.categorize([e, if (applyAll) ...similar], chosen);
}
