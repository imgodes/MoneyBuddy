import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../logic/billing.dart';
import '../models/models.dart';
import '../services/update_service.dart';
import '../widgets/update_actions.dart';
import '../utils/format.dart';
import '../widgets/common.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Configurações'),
          bottom: const TabBar(tabs: [Tab(text: 'Categorias'), Tab(text: 'Cartões'), Tab(text: 'Geral e backup')]),
        ),
        body: const TabBarView(children: [_CategoriesTab(), _CardsTab(), _GeneralTab()]),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  final List<Widget> children;
  const _Body({required this.children});

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(16), children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 800),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
          ),
        ),
      ]);
}

class _CategoriesTab extends StatelessWidget {
  const _CategoriesTab();

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    return _Body(children: [
      for (final g in ExpenseGroup.values) ...[
        SectionCard(
          title: g.label,
          trailing: TextButton.icon(
            onPressed: () => showFormSheet(context, CategoryForm(group: g)),
            icon: const Icon(Icons.add),
            label: const Text('Nova'),
          ),
          child: ReorderableListView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            onReorderItem: (o, n) => s.reorderCategories(g, o, n),
            children: [
              for (final (i, c) in s.data.categories.where((c) => c.group == g).indexed)
                ListTile(
                  key: ValueKey(c.id),
                  contentPadding: EdgeInsets.zero,
                  leading: ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_indicator)),
                  title: Row(children: [
                    Icon(Icons.circle, size: 12, color: Color(c.color)),
                    const SizedBox(width: 8),
                    Flexible(child: Text(c.name)),
                  ]),
                  subtitle: Text(c.monthlyBudget > 0 ? 'Orçamento: ${brl(c.monthlyBudget)}/mês' : 'Sem orçamento'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showFormSheet(context, CategoryForm(group: g, category: c)),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
      ],
    ]);
  }
}

class CategoryForm extends StatefulWidget {
  final ExpenseGroup group;
  final Category? category;
  const CategoryForm({super.key, required this.group, this.category});

  @override
  State<CategoryForm> createState() => _CategoryFormState();
}

class _CategoryFormState extends State<CategoryForm> {
  final _key = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.category?.name ?? '');
  late final _budget = TextEditingController(text: moneyInput(widget.category?.monthlyBudget ?? 0));
  late ExpenseGroup _group = widget.category?.group ?? widget.group;
  late int _color = widget.category?.color ??
      categoryPalette[context.read<AppState>().data.categories.length % categoryPalette.length];

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final c = widget.category;
    final used = c == null ? 0 : s.data.expenses.where((e) => e.categoryId == c.id).length;
    return FormScaffold(
      title: c == null ? 'Nova categoria' : 'Editar categoria',
      formKey: _key,
      onDelete: c == null || (c.id == PurchasePlan.categoryId && s.data.plans.isNotEmpty)
          ? null
          : () async {
              final nav = Navigator.of(context);
              final msg = used > 0
                  ? 'Existem $used lançamento(s) nesta categoria. Eles aparecerão como "Sem categoria".'
                  : 'Excluir a categoria "${c.name}"?';
              if (await confirmDialog(context, 'Excluir categoria', msg)) {
                s.deleteCategory(c.id);
                nav.pop();
              }
            },
      onSave: () {
        if (!_key.currentState!.validate()) return;
        final cat = Category(
          id: c?.id ?? newId(),
          name: _name.text.trim(),
          group: _group,
          color: _color,
          monthlyBudget: parseMoney(_budget.text) ?? 0,
          budgetOverrides: c?.budgetOverrides,
        );
        if (c != null && c.group != _group) {
          for (final e in s.data.expenses.where((e) => e.categoryId == c.id)) {
            e.group = _group;
          }
        }
        s.upsertCategory(cat);
        Navigator.pop(context, cat);
      },
      children: [
        TextFormField(
          controller: _name,
          autofocus: c == null,
          decoration: const InputDecoration(labelText: 'Nome'),
          validator: (v) => (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
        ),
        SegmentedButton<ExpenseGroup>(
          segments: const [
            ButtonSegment(value: ExpenseGroup.fixed, label: Text('Fixo')),
            ButtonSegment(value: ExpenseGroup.variable, label: Text('Variável')),
          ],
          selected: {_group},
          onSelectionChanged: (v) => setState(() => _group = v.first),
        ),
        MoneyField(controller: _budget, label: 'Orçamento mensal padrão', required: false),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final col in categoryPalette)
            InkWell(
              onTap: () => setState(() => _color = col),
              customBorder: const CircleBorder(),
              child: CircleAvatar(
                radius: 16,
                backgroundColor: Color(col),
                child: _color == col ? const Icon(Icons.check, color: Colors.white, size: 18) : null,
              ),
            ),
        ]),
      ],
    );
  }
}

class _CardsTab extends StatelessWidget {
  const _CardsTab();

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    return _Body(children: [
      SectionCard(
        title: 'Cartões de crédito',
        trailing: TextButton.icon(
          onPressed: () => showFormSheet(context, const CardForm()),
          icon: const Icon(Icons.add),
          label: const Text('Novo'),
        ),
        child: Column(children: [
          Text(
            'Compras no cartão entram no mês do VENCIMENTO da fatura. '
            'Compras feitas a partir do dia de fechamento vão para a fatura seguinte.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          if (s.data.cards.isEmpty) const EmptyState(icon: Icons.credit_card_off_outlined, message: 'Nenhum cartão cadastrado.'),
          for (final c in s.data.cards)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(backgroundColor: Color(c.color), child: const Icon(Icons.credit_card, color: Colors.white, size: 18)),
              title: Text(c.name),
              subtitle: Text(cardDatesLabel(c)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => showFormSheet(context, CardForm(card: c)),
            ),
        ]),
      ),
    ]);
  }
}

class CardForm extends StatefulWidget {
  final CreditCard? card;
  const CardForm({super.key, this.card});

  @override
  State<CardForm> createState() => _CardFormState();
}

class _CardFormState extends State<CardForm> {
  final _key = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.card?.name ?? '');
  late final _due = TextEditingController(text: widget.card == null ? '' : '${widget.card!.dueDay}');
  late final _closing = TextEditingController(text: widget.card == null ? '' : '${widget.card!.closingDay}');
  late final _pay = TextEditingController(text: widget.card?.payDay == null ? '' : '${widget.card!.payDay}');
  late final _limit = TextEditingController(text: moneyInput(widget.card?.spendLimit ?? 0));
  late int _color = widget.card?.color ?? 0xFF820AD1;
  bool _closingTouched = false;

  static const _cardColors = [0xFF820AD1, 0xFFEC7000, 0xFFCC092F, 0xFF005CA9, 0xFF1A1A1A, 0xFF00A868, 0xFFFF7A00, 0xFF5C6BC0];

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final c = widget.card;
    final due = int.tryParse(_due.text);
    final closing = int.tryParse(_closing.text);
    String? example;
    if (due != null && closing != null && due >= 1 && due <= 31 && closing >= 1 && closing <= 31) {
      final tmp = CreditCard(id: '', name: '', closingDay: closing, dueDay: due, color: 0);
      final now = DateTime.now();
      final before = DateTime(now.year, now.month, (closing - 1).clamp(1, 28));
      final after = DateTime(now.year, now.month, closing.clamp(1, 28));
      final pay = int.tryParse(_pay.text);
      if (pay != null && pay >= 1 && pay <= 31 && payDayProblem(closingDay: closing, dueDay: due, payDay: pay) == null) {
        tmp.payDay = pay;
      }
      example = 'Ex.: compra em ${dateBr(before)} → paga em ${chargeMonth(before, tmp).label}; '
          'compra em ${dateBr(after)} → paga em ${chargeMonth(after, tmp).label}.';
      if (tmp.paysMonthBefore) {
        final ym = chargeMonth(before, tmp);
        example += '\nA fatura que vence em ${dateBr(dueDateFor(ym, tmp))} é paga em ${dateBr(payDateFor(ym, tmp))} '
            'e entra nas contas de ${ym.label}.';
      }
    }
    return FormScaffold(
      title: c == null ? 'Novo cartão' : 'Editar cartão',
      formKey: _key,
      onDelete: c == null
          ? null
          : () async {
              final nav = Navigator.of(context);
              if (await confirmDialog(context, 'Excluir cartão', 'Os gastos deste cartão passarão a contar como débito/pix. Continuar?')) {
                s.deleteCard(c.id);
                nav.pop();
              }
            },
      onSave: () {
        if (!_key.currentState!.validate()) return;
        s.upsertCard(CreditCard(
          id: c?.id ?? newId(),
          name: _name.text.trim(),
          dueDay: int.parse(_due.text),
          closingDay: int.parse(_closing.text),
          payDay: _pay.text.trim().isEmpty ? null : int.parse(_pay.text),
          spendLimit: switch (parseMoney(_limit.text)) { final v? when v > 0 => v, _ => null },
          color: _color,
          paidMonths: c?.paidMonths,
        ));
        Navigator.pop(context);
      },
      children: [
        TextFormField(
          controller: _name,
          decoration: const InputDecoration(labelText: 'Nome', hintText: 'Nubank, Itaú Visa...'),
          validator: (v) => (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
        ),
        IntField(
          controller: _due,
          label: 'Dia de vencimento',
          min: 1,
          max: 31,
          onChanged: (v) => setState(() {
            final d = int.tryParse(v);
            if (!_closingTouched && c == null && d != null && d >= 1 && d <= 31) _closing.text = '${defaultClosingDay(d)}';
          }),
        ),
        IntField(
          controller: _closing,
          label: 'Dia de fechamento',
          min: 1,
          max: 31,
          helper: 'Normalmente ~7 dias antes do vencimento (veja na fatura: "melhor dia de compra")',
          onChanged: (_) => setState(() => _closingTouched = true),
        ),
        TextFormField(
          controller: _pay,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(
            labelText: 'Dia em que você paga (opcional)',
            hintText: 'Deixe vazio se paga no vencimento',
            helperText: 'Paga antes de vencer? Ex.: vence dia 2 e você paga dia 25, quando recebe:\n'
                'a fatura sai das contas do mês do pagamento, não do mês do vencimento.',
            helperMaxLines: 3,
          ),
          onChanged: (_) => setState(() {}),
          validator: (v) {
            final t = v?.trim() ?? '';
            if (t.isEmpty) return null;
            final p = int.tryParse(t);
            if (p == null || p < 1 || p > 31) return 'Entre 1 e 31';
            final due = int.tryParse(_due.text), closing = int.tryParse(_closing.text);
            if (due == null || closing == null) return null;
            return payDayProblem(closingDay: closing, dueDay: due, payDay: p);
          },
        ),
        if (example != null) Text(example, style: Theme.of(context).textTheme.bodySmall),
        MoneyField(
          controller: _limit,
          label: 'Limite de gasto por fatura (opcional)',
          required: false,
          helper: 'Opcional. Quanto você quer gastar no máximo neste cartão por mês — não é o limite do banco.\n'
              'A tela Início compara a fatura com esse valor. Deixe vazio para não acompanhar.',
        ),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final col in _cardColors)
            InkWell(
              onTap: () => setState(() => _color = col),
              customBorder: const CircleBorder(),
              child: CircleAvatar(
                radius: 16,
                backgroundColor: Color(col),
                child: _color == col ? const Icon(Icons.check, color: Colors.white, size: 18) : null,
              ),
            ),
        ]),
      ],
    );
  }
}

class _GeneralTab extends StatelessWidget {
  const _GeneralTab();

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final st = s.data.settings;
    return _Body(children: [
      SectionCard(
        title: 'Geral',
        child: Column(children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Saldo em conta hoje'),
            subtitle: const Text('Ponto de partida da projeção'),
            trailing: Text(brl(st.currentCash)),
            onTap: () async {
              final v = await askMoney(context, 'Saldo em conta hoje', initial: st.currentCash);
              if (v != null) s.updateSettings(currentCash: v);
            },
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Inflação estimada'),
            subtitle: const Text('Usada para mostrar valores em dinheiro de hoje'),
            trailing: Text('${(st.inflationRate * 100).toStringAsFixed(2).replaceAll('.', ',')}% a.a.'),
            onTap: () async {
              final v = await askMoney(context, 'Inflação anual (%)', initial: st.inflationRate * 100);
              if (v != null) s.updateSettings(inflationRate: v / 100);
            },
          ),
        ]),
      ),
      const SizedBox(height: 16),
      const _UpdatesCard(),
      const SizedBox(height: 16),
      SectionCard(
        title: 'Backup',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(
            'Os dados ficam salvos apenas neste computador. Faça backup copiando o JSON e guardando em um arquivo.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 12, runSpacing: 8, children: [
            FilledButton.tonalIcon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: s.exportJson()));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Backup copiado para a área de transferência')));
                }
              },
              icon: const Icon(Icons.copy),
              label: const Text('Copiar backup (JSON)'),
            ),
            OutlinedButton.icon(
              onPressed: () => _import(context, s),
              icon: const Icon(Icons.paste),
              label: const Text('Restaurar backup'),
            ),
            TextButton.icon(
              onPressed: () async {
                if (await confirmDialog(context, 'Apagar tudo', 'Isso apaga TODOS os dados e não pode ser desfeito. Faça um backup antes.',
                    confirm: 'Apagar tudo')) {
                  s.resetAll();
                }
              },
              icon: const Icon(Icons.delete_forever_outlined),
              label: const Text('Apagar todos os dados'),
            ),
          ]),
        ]),
      ),
    ]);
  }

  Future<void> _import(BuildContext context, AppState s) async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Restaurar backup'),
        content: SizedBox(
          width: 500,
          child: TextField(
            controller: ctrl,
            maxLines: 12,
            decoration: const InputDecoration(hintText: 'Cole aqui o JSON do backup'),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Restaurar (substitui tudo)')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      s.importJson(ctrl.text);
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Backup restaurado')));
    } catch (e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('JSON inválido: $e')));
    }
  }
}

class _UpdatesCard extends StatelessWidget {
  const _UpdatesCard();

  @override
  Widget build(BuildContext context) {
    final u = context.watch<UpdateService>();
    final statusText = switch (u.status) {
      UpdateStatus.idle => 'Ainda não verificado nesta sessão.',
      UpdateStatus.checking => 'Verificando...',
      UpdateStatus.upToDate => 'Você está na versão mais recente.',
      UpdateStatus.available => 'Versão ${u.latest!.version} disponível!',
      UpdateStatus.error => 'Não foi possível verificar: ${u.error}',
    };
    return SectionCard(
      title: 'Sobre e atualizações',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Image.asset('assets/icon/icon.png', width: 48, height: 48),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('MoneyBuddy ${u.currentVersion}', style: const TextStyle(fontWeight: FontWeight.w600)),
              Text(statusText, style: Theme.of(context).textTheme.bodySmall),
              if (u.phase != InstallPhase.none)
                Text(installPhaseText(u), style: Theme.of(context).textTheme.bodySmall),
              if (u.status == UpdateStatus.available && !u.canSelfUpdate && u.selfUpdate.reason != null)
                Text('Atualização automática indisponível: ${u.selfUpdate.reason}',
                    style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
        ]),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Verificar atualizações automaticamente'),
          value: u.autoCheck,
          onChanged: u.setAutoCheck,
        ),
        Wrap(spacing: 12, runSpacing: 8, children: [
          FilledButton.tonalIcon(
            onPressed: u.status == UpdateStatus.checking ? null : () => u.check(),
            icon: const Icon(Icons.refresh),
            label: const Text('Verificar agora'),
          ),
          if (u.status == UpdateStatus.available && u.canSelfUpdate)
            FilledButton.icon(
              onPressed: u.installing ? null : () => startSelfUpdate(context),
              icon: const Icon(Icons.system_update_alt),
              label: Text('Atualizar para ${u.latest!.version}'),
            )
          else if (u.status == UpdateStatus.available)
            FilledButton.icon(
              onPressed: u.openDownload,
              icon: const Icon(Icons.download),
              label: Text('Baixar ${u.latest!.version}'),
            ),
          TextButton(onPressed: u.openReleasePage, child: const Text('Ver todas as versões')),
        ]),
      ]),
    );
  }
}
