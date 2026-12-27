import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/month.dart';
import '../widgets/common.dart';
import 'debts_screen.dart' show DebtForm;
import 'expense_form.dart';
import 'import_screen.dart';
import 'settings_screen.dart' show CardForm, restoreBackup;

/// Assistente inicial, para quem abre o app sem nada seu: "Começar de hoje" (saldo inicial do mês e o que vem
/// pela frente) ou "Trazer meses anteriores" (saldo de um mês passado e as faturas desde então). Cada etapa grava
/// ao continuar, então "Fazer depois" mantém o que já foi preenchido. O que faltar fica nos Primeiros passos.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

enum _Path { today, history }

enum _Step { choose, balance, since, start, invoices, income, cards, fixed, debts, check, done }

const _flows = {
  _Path.today: [_Step.balance, _Step.income, _Step.cards, _Step.fixed, _Step.debts, _Step.done],
  _Path.history: [
    _Step.since,
    _Step.start,
    _Step.invoices,
    _Step.income,
    _Step.cards,
    _Step.fixed,
    _Step.debts,
    _Step.check,
    _Step.done,
  ],
};

/// Etapas que dá para pular (sem cartão, sem dívida, sem fatura para importar).
const _optional = {_Step.cards, _Step.fixed, _Step.debts, _Step.invoices};

/// Contas fixas comuns: nome, ícone, categoria inicial (do app novo) e dia de vencimento sugerido.
const _catalog = [
  ('aluguel', 'Aluguel', Icons.home_outlined, 'Moradia', 10),
  ('condominio', 'Condomínio', Icons.apartment_outlined, 'Moradia', 10),
  ('energia', 'Energia', Icons.bolt_outlined, 'Contas da casa', 10),
  ('agua', 'Água', Icons.water_drop_outlined, 'Contas da casa', 15),
  ('internet', 'Internet', Icons.wifi, 'Contas da casa', 20),
  ('celular', 'Celular', Icons.smartphone_outlined, 'Contas da casa', 20),
  ('saude', 'Plano de saúde', Icons.health_and_safety_outlined, 'Saúde', 5),
  ('escola', 'Escola ou curso', Icons.school_outlined, 'Educação', 10),
  ('academia', 'Academia', Icons.fitness_center_outlined, 'Assinaturas', 5),
  ('streaming', 'Streaming', Icons.live_tv_outlined, 'Assinaturas', 15),
];

class _Fixed {
  final amount = TextEditingController();
  final day = TextEditingController();
  String? expenseId;
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _form = GlobalKey<FormState>();
  final _now = YearMonth.now();
  _Path? _path;
  int _i = 0;

  final _balance = TextEditingController();
  final _startBalance = TextEditingController();
  late YearMonth _since = _now.add(-3);
  final _incomeDesc = TextEditingController(text: 'Salário');
  final _incomeValue = TextEditingController();
  final _incomeDay = TextEditingController(text: '5');
  String? _incomeId;
  final _fixed = <String, _Fixed>{};

  _Step get _step => _path == null ? _Step.choose : _flows[_path]![_i];

  /// Mês a partir do qual renda e contas fixas valem.
  YearMonth get _base => _path == _Path.history ? _since : _now;

  @override
  void dispose() {
    for (final c in [_balance, _startBalance, _incomeDesc, _incomeValue, _incomeDay]) {
      c.dispose();
    }
    for (final f in _fixed.values) {
      f.amount.dispose();
      f.day.dispose();
    }
    super.dispose();
  }

  void _start(_Path p) => setState(() {
    _path = p;
    _i = 0;
  });

  void _back() => setState(() => _i == 0 ? _path = null : _i--);

  void _next({bool skip = false}) {
    if (!skip) {
      if (!(_form.currentState?.validate() ?? true)) return;
      _save(context.read<AppState>());
    }
    setState(() => _i++);
  }

  /// Grava o que a etapa atual coletou.
  void _save(AppState s) {
    switch (_step) {
      case _Step.balance:
        s.setOpeningBalance(_now, parseMoney(_balance.text));
      case _Step.start:
        s.setOpeningBalance(_since, parseMoney(_startBalance.text));
      case _Step.income:
        final id = _incomeId ??= newId();
        s.upsertIncome(
          Income(
            id: id,
            description: _incomeDesc.text.trim(),
            amount: parseMoney(_incomeValue.text) ?? 0,
            startMonth: _base,
            payDay: int.tryParse(_incomeDay.text) ?? 5,
          ),
        );
      case _Step.fixed:
        for (final (id, label, _, category, _) in _catalog) {
          final f = _fixed[id];
          if (f == null) continue;
          final amount = parseMoney(f.amount.text) ?? 0;
          if (amount <= 0) continue;
          final cat = s.data.categories.where((c) => c.group == ExpenseGroup.fixed && c.name == category).firstOrNull;
          f.expenseId ??= newId();
          s.upsertExpense(
            Expense(
              id: f.expenseId!,
              description: label,
              group: ExpenseGroup.fixed,
              categoryId: cat?.id ?? Expense.uncategorized,
              amount: amount,
              date: _base.dateWithDay(int.tryParse(f.day.text) ?? 10),
              recurring: true,
            ),
          );
        }
      default:
    }
  }

  void _toggleFixed(String id, int day, AppState s) => setState(() {
    final f = _fixed.remove(id);
    if (f == null) {
      _fixed[id] = _Fixed()..day.text = '$day';
    } else {
      // Desmarcou uma conta que já tinha sido gravada (voltou a esta etapa): apaga.
      if (f.expenseId != null) s.deleteExpense(f.expenseId!);
      f.amount.dispose();
      f.day.dispose();
    }
  });

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final step = _step;
    final flow = _path == null ? const <_Step>[] : _flows[_path]!;
    final steps = flow.length - 1;

    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 32),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 880),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.asset('assets/icon/icon.png', width: 36, height: 36),
                      ),
                      const SizedBox(width: 10),
                      Text('MoneyBuddy', style: t.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
                      const Spacer(),
                      if (step != _Step.done) TextButton(onPressed: s.finishOnboarding, child: const Text('Fazer depois')),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Form(
                        key: _form,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (_path != null && step != _Step.done) ...[
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      _path == _Path.today ? 'Começar de hoje' : 'Trazer meses anteriores',
                                      style: t.labelLarge?.copyWith(color: scheme.primary),
                                    ),
                                  ),
                                  Text('Etapa ${_i + 1} de $steps', style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                                ],
                              ),
                              const SizedBox(height: 8),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: LinearProgressIndicator(value: (_i + 1) / steps, minHeight: 6),
                              ),
                              const SizedBox(height: 24),
                            ],
                            ..._content(context, s, step),
                            if (_path != null && step != _Step.done) ...[
                              const SizedBox(height: 24),
                              const Divider(height: 1),
                              const SizedBox(height: 16),
                              Row(
                                children: [
                                  TextButton.icon(
                                    onPressed: _back,
                                    icon: const Icon(Icons.arrow_back, size: 18),
                                    label: const Text('Voltar'),
                                  ),
                                  const Spacer(),
                                  if (_optional.contains(step)) ...[
                                    TextButton(onPressed: () => _next(skip: true), child: const Text('Pular esta etapa')),
                                    const SizedBox(width: 8),
                                  ],
                                  FilledButton(onPressed: _next, child: const Text('Continuar')),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _content(BuildContext context, AppState s, _Step step) {
    final monthName = _monthName(_now);
    return switch (step) {
      _Step.choose => [
        const _Title('Boas-vindas ao MoneyBuddy', 'Vamos montar o seu mês em poucos minutos. Por onde você quer começar?'),
        _Option(
          icon: Icons.today_outlined,
          title: 'Começar de hoje',
          badge: 'Recomendado',
          text:
              'Informe quanto havia na conta no início do mês e o que vem pela frente: renda, cartões, '
              'contas fixas e parcelas. Leva uns 5 minutos.',
          onTap: () => _start(_Path.today),
        ),
        const SizedBox(height: 12),
        _Option(
          icon: Icons.history,
          title: 'Trazer meses anteriores',
          text:
              'Importe faturas de meses passados para ver o seu histórico e ajustar o orçamento pelo que você '
              'gasta de verdade. O saldo de agora é calculado pelo histórico.',
          onTap: () => _start(_Path.history),
        ),
        const SizedBox(height: 12),
        _Option(
          icon: Icons.travel_explore,
          title: 'Explorar com dados de exemplo',
          text: 'Veja o app funcionando com dados fictícios antes de colocar os seus. Quando quiser, apague tudo '
              'e comece de verdade.',
          onTap: s.startExample,
        ),
        const SizedBox(height: 20),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Icon(Icons.settings_backup_restore, size: 18, color: Theme.of(context).colorScheme.onSurfaceVariant),
            const SizedBox(width: 8),
            const Text('Já usou o MoneyBuddy em outro computador?'),
            TextButton(onPressed: () => restoreBackup(context, s), child: const Text('Restaurar um backup')),
          ],
        ),
      ],
      _Step.balance => [
        _Title(
          'Quanto havia na conta em 1º de $monthName?',
          'Olhe o extrato do banco no dia 1º, antes de entrar o salário e de pagar as contas. O que entrou e saiu '
              'depois disso você lança, e o app calcula quanto há na conta agora. Investimentos entram depois, '
              'em Investimentos.',
        ),
        _Narrow(MoneyField(controller: _balance, label: 'Saldo inicial de $monthName', allowNegative: true, autofocus: true)),
        const SizedBox(height: 20),
        const _Tip(
          Icons.lightbulb_outline,
          'É o único saldo que você informa: o "Na conta agora" do Início e a projeção do Futuro saem dele. '
          'Dá para mudar em Início › Saldo inicial.',
        ),
      ],
      _Step.since => [
        const _Title(
          'Desde quando você quer trazer?',
          'Com mais meses, o orçamento fica mais perto do seu gasto real. Dá para trazer mais meses depois.',
        ),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final (label, months) in const [('Só o mês passado', 1), ('Últimos 3 meses', 3), ('Últimos 6 meses', 6)])
              _Choice(
                label: label,
                sub: 'Desde ${_now.add(-months).shortLabel}',
                selected: _since == _now.add(-months),
                onTap: () => setState(() => _since = _now.add(-months)),
              ),
            _Choice(
              label: 'Outro mês',
              sub: [1, 3, 6].any((m) => _since == _now.add(-m)) ? 'Escolher o mês' : 'Desde ${_since.shortLabel}',
              selected: ![1, 3, 6].any((m) => _since == _now.add(-m)),
              onTap: () async {
                final m = await pickMonth(context, _since, title: 'Trazer desde');
                if (m != null && m < _now) setState(() => _since = m);
              },
            ),
          ],
        ),
      ],
      _Step.start => [
        _Title(
          'Quanto havia na conta em 1º de ${_monthName(_since)} de ${_since.year}?',
          'Olhe o extrato do banco nesse dia. A partir dele o app soma o que entrou, tira o que saiu e chega ao '
              'saldo de agora.',
        ),
        _Narrow(
          MoneyField(
            controller: _startBalance,
            label: 'Saldo inicial de ${_monthName(_since)}',
            allowNegative: true,
            autofocus: true,
          ),
        ),
      ],
      _Step.invoices => [
        const _Title(
          'Importe as faturas desses meses',
          'Uma por cartão e por mês. Reimportar não duplica nada, então pode ir no seu ritmo.',
        ),
        for (var m = _since; m <= _now; m = m.add(1)) _InvoiceMonth(month: m),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.tonalIcon(
            onPressed: () => openImport(context),
            icon: const Icon(Icons.upload_file),
            label: const Text('Importar fatura ou extrato'),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Receitas e contas fixas vêm nos próximos passos e valem desde ${_since.shortLabel}.',
          style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ],
      _Step.income => [
        const _Title(
          'Quanto entra por mês?',
          'Salário, pró-labore, aluguel recebido... O dia ajuda a Agenda a avisar quando o dinheiro chega.',
        ),
        LayoutBuilder(
          builder: (context, c) {
            final fields = [
              TextFormField(
                controller: _incomeDesc,
                decoration: const InputDecoration(labelText: 'Descrição'),
                validator: (v) => (v ?? '').trim().isEmpty ? 'Obrigatório' : null,
              ),
              MoneyField(controller: _incomeValue, label: 'Valor por mês (líquido)'),
              IntField(controller: _incomeDay, label: 'Cai no dia', max: 31),
            ];
            if (c.maxWidth < 560) {
              return Column(
                children: [for (final f in fields) Padding(padding: const EdgeInsets.only(bottom: 14), child: f)],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: fields[0]),
                const SizedBox(width: 12),
                Expanded(flex: 2, child: fields[1]),
                const SizedBox(width: 12),
                SizedBox(width: 110, child: fields[2]),
              ],
            );
          },
        ),
        for (final i in s.data.incomes.where((i) => i.id != _incomeId))
          _ItemRow(
            icon: Icons.payments_outlined,
            title: i.description,
            sub: 'Dia ${i.payDay}',
            trailing: brl(i.amount),
            onEdit: () => showFormSheet(context, IncomeForm(income: i)),
          ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => showFormSheet(context, const IncomeForm()),
            icon: const Icon(Icons.add),
            label: const Text('Outra receita'),
          ),
        ),
      ],
      _Step.cards => [
        const _Title(
          'Seus cartões de crédito',
          'Com o dia de fechamento, o app sabe em qual fatura cada compra cai. Sem cartão? Pule esta etapa.',
        ),
        for (final c in s.data.cards)
          _ItemRow(
            icon: Icons.credit_card,
            color: Color(c.color),
            title: c.name,
            sub: 'Fecha dia ${c.closingDay} · vence dia ${c.dueDay}',
            onEdit: () => showFormSheet(context, CardForm(card: c)),
          ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: () => showFormSheet(context, const CardForm()),
            icon: const Icon(Icons.add),
            label: const Text('Adicionar cartão'),
          ),
        ),
      ],
      _Step.fixed => _fixedStep(context, s),
      _Step.debts => [
        const _Title(
          'Parcelas e dívidas que já estão rolando',
          'O que começou antes de hoje ainda pesa nos próximos meses. Traga para a projeção ficar certa.',
        ),
        _Option(
          icon: Icons.upload_file,
          title: 'Importar a fatura atual do cartão',
          text: 'As compras parceladas já trazem as parcelas que faltam. Nubank (CSV), Inter, Itaú e Mercado Pago (PDF) e Itaú (planilha).',
          onTap: () => openImport(context),
        ),
        const SizedBox(height: 20),
        Text('Empréstimos e financiamentos', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 4),
        for (final d in s.data.debts)
          _ItemRow(
            icon: Icons.account_balance_outlined,
            color: debtColor,
            title: d.name,
            sub: [
              if (d.creditor.isNotEmpty) d.creditor,
              if (d.installmentAt(_now) case final k?) 'parcela $k de ${d.totalInstallments}',
              'vence dia ${d.dueDay}',
            ].join(' · '),
            trailing: '${brl(d.plannedFor(d.installmentAt(_now) == null ? d.firstMonth : _now))}/mês',
            onEdit: () => showFormSheet(context, DebtForm(debt: d)),
          ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: () => showFormSheet(context, const DebtForm()),
            icon: const Icon(Icons.add),
            label: const Text('Adicionar dívida'),
          ),
        ),
      ],
      _Step.check => _checkStep(context, s),
      _Step.done => _doneStep(context, s),
    };
  }

  List<Widget> _fixedStep(BuildContext context, AppState s) {
    final scheme = Theme.of(context).colorScheme;
    final total = _fixed.values.fold(0.0, (a, f) => a + (parseMoney(f.amount.text) ?? 0));
    return [
      const _Title(
        'Contas fixas do mês',
        'Marque as que você paga todo mês e informe o valor. Elas aparecem na Agenda com a data de vencimento.',
      ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (id, label, icon, _, day) in _catalog)
            FilterChip(
              avatar: _fixed.containsKey(id) ? null : Icon(icon, size: 18),
              label: Text(label),
              selected: _fixed.containsKey(id),
              onSelected: (_) => _toggleFixed(id, day, s),
            ),
        ],
      ),
      if (_fixed.isNotEmpty) ...[
        const SizedBox(height: 20),
        for (final (id, label, icon, _, _) in _catalog)
          if (_fixed[id] case final f?)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: Icon(icon, color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: Text(label, style: const TextStyle(fontWeight: FontWeight.w500)),
                    ),
                  ),
                  SizedBox(
                    width: 180,
                    child: TextFormField(
                      controller: f.amount,
                      decoration: InputDecoration(labelText: 'Valor de $label', prefixText: 'R\$ '),
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setState(() {}),
                      validator: (v) => (parseMoney(v ?? '') ?? 0) <= 0 ? 'Informe o valor' : null,
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 90,
                    child: IntField(controller: f.day, label: 'Dia', max: 31),
                  ),
                ],
              ),
            ),
        const Divider(),
        Row(
          children: [
            const Expanded(
              child: Text('Total por mês', style: TextStyle(fontWeight: FontWeight.w500)),
            ),
            Text(brl(total), style: const TextStyle(fontWeight: FontWeight.w600)),
          ],
        ),
      ],
    ];
  }

  List<Widget> _checkStep(BuildContext context, AppState s) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final calc = s.calc;
    var inflow = 0.0, outflow = 0.0;
    for (var m = _since; m <= _now; m = m.add(1)) {
      final sm = calc.month(m);
      inflow += sm.inflow;
      outflow += sm.totalActual;
    }
    final now = (calc.openingBalance(_now) ?? 0) + calc.month(_now).balanceActual;
    Widget line(String label, String value, {Color? color}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: TextStyle(color: scheme.onSurfaceVariant)),
          ),
          Text(
            value,
            style: TextStyle(color: color?.ink(context), fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );
    return [
      _Title(
        'Confira o saldo de agora',
        'Calculado pelo saldo de 1º de ${_monthName(_since)} e pelo que você trouxe. Compare com o app do seu banco.',
      ),
      Wrap(
        spacing: 32,
        runSpacing: 16,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Na conta agora, pelo histórico', style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
              Text(brl(now), style: t.headlineMedium?.copyWith(fontWeight: FontWeight.w600)),
            ],
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Column(
              children: [
                line('Saldo inicial de ${_since.shortLabel}', brl(calc.openingBalance(_since) ?? 0)),
                line('Entrou de ${_since.shortLabel} até agora', '+${brl(inflow)}', color: incomeColor),
                line('Saiu de ${_since.shortLabel} até agora', '−${brl(outflow)}', color: expenseColor),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: 20),
      const _Tip(
        Icons.info_outline,
        'Não bate com o banco? Quase sempre é um lançamento que faltou ou uma tarifa. Lance o que faltou, ou corrija '
        'o saldo inicial de um mês em Início › Saldo inicial: o app mostra a diferença para o calculado.',
      ),
    ];
  }

  List<Widget> _doneStep(BuildContext context, AppState s) {
    final t = Theme.of(context).textTheme;
    final calc = s.calc;
    final history = _path == _Path.history;
    final fixed = s.data.expenses.where((e) => e.group == ExpenseGroup.fixed && e.recurring).toList();
    final debts = s.data.debts.where((d) => d.installmentAt(_now) != null).toList();
    final cards = s.data.cards.length;
    return [
      Row(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(color: incomeColor.withValues(alpha: 0.15), shape: BoxShape.circle),
            child: Icon(Icons.check_circle, size: 32, color: incomeColor.ink(context)),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Tudo pronto!', style: t.headlineSmall),
                const SizedBox(height: 4),
                const Text('Seu mês já está montado. O que faltar fica na lista "Primeiros passos", no Início.'),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: 24),
      TileGrid(
        minTileWidth: 180,
        children: [
          history
              ? StatTile(
                  label: 'Na conta agora',
                  value: (calc.openingBalance(_now) ?? 0) + calc.month(_now).balanceActual,
                  subtitle: 'Calculado do histórico',
                )
              : StatTile(
                  label: 'Saldo inicial de ${_monthName(_now)}',
                  value: calc.openingBalance(_now) ?? 0,
                  subtitle: 'Informado por você',
                ),
          StatTile(
            label: 'Renda',
            value: calc.income(_now),
            subtitle: s.data.incomes.length == 1 ? 'por mês, dia ${s.data.incomes.single.payDay}' : 'por mês',
          ),
          StatTile(
            label: 'Contas fixas',
            value: fixed.fold(0.0, (a, e) => a + e.amount),
            subtitle: fixed.length == 1 ? '1 conta' : '${fixed.length} contas',
          ),
          StatTile(
            label: 'Dívidas por mês',
            value: debts.fold(0.0, (a, d) => a + d.plannedFor(_now)),
            subtitle:
                '${cards == 1 ? '1 cartão' : '$cards cartões'} · '
                '${debts.length == 1 ? '1 dívida' : '${debts.length} dívidas'}',
          ),
        ],
      ),
      const SizedBox(height: 24),
      Align(
        alignment: Alignment.centerLeft,
        child: FilledButton.icon(
          onPressed: s.finishOnboarding,
          iconAlignment: IconAlignment.end,
          icon: const Icon(Icons.arrow_forward),
          label: const Text('Ir para o Início'),
        ),
      ),
    ];
  }
}

/// "Começar com meus dados": apaga os dados de exemplo e abre o assistente inicial.
Future<void> leaveExample(BuildContext context) async {
  final s = context.read<AppState>();
  final ok = await confirmDialog(
    context,
    'Começar com os seus dados?',
    'Os dados de exemplo são apagados e o assistente inicial abre para você montar o seu mês.',
    confirm: 'Começar',
  );
  if (!ok || !context.mounted) return;
  Navigator.of(context).popUntil((r) => r.isFirst);
  s.resetAll();
}

/// "dezembro", "setembro"...
String _monthName(YearMonth ym) => ym.label.split(' ').first.toLowerCase();

class _Title extends StatelessWidget {
  final String title;
  final String text;
  const _Title(this.title, this.text);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: t.headlineSmall),
          const SizedBox(height: 6),
          Text(text, style: t.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}

class _Narrow extends StatelessWidget {
  final Widget child;
  const _Narrow(this.child);

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 360), child: child),
  );
}

class _Tip extends StatelessWidget {
  final IconData icon;
  final String text;
  const _Tip(this.icon, this.text);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(color: scheme.primaryContainer.withValues(alpha: 0.4), borderRadius: BorderRadius.circular(12)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: scheme.primary),
          const SizedBox(width: 12),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}

/// Opção grande e clicável (caminhos do assistente, importar fatura).
class _Option extends StatelessWidget {
  final IconData icon;
  final String title;
  final String text;
  final String? badge;
  final VoidCallback onTap;
  const _Option({required this.icon, required this.title, required this.text, required this.onTap, this.badge});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: badge != null ? scheme.primary : scheme.outlineVariant, width: badge != null ? 2 : 1),
          ),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(color: scheme.primaryContainer, shape: BoxShape.circle),
                child: Icon(icon, color: scheme.onPrimaryContainer),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(title, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                        if (badge != null)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(color: scheme.secondaryContainer, borderRadius: BorderRadius.circular(999)),
                            child: Text(badge!, style: t.labelSmall?.copyWith(color: scheme.onSecondaryContainer)),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(text, style: TextStyle(color: scheme.onSurfaceVariant)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  final String label;
  final String sub;
  final bool selected;
  final VoidCallback onTap;
  const _Choice({required this.label, required this.sub, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 190,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            color: selected ? scheme.primaryContainer.withValues(alpha: 0.35) : null,
            border: Border.all(color: selected ? scheme.primary : scheme.outlineVariant, width: selected ? 2 : 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(sub, style: TextStyle(color: scheme.onSurfaceVariant)),
            ],
          ),
        ),
      ),
    );
  }
}

class _ItemRow extends StatelessWidget {
  final IconData icon;
  final Color? color;
  final String title;
  final String sub;
  final String? trailing;
  final VoidCallback onEdit;
  const _ItemRow({required this.icon, required this.title, required this.sub, required this.onEdit, this.color, this.trailing});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final c = color ?? scheme.primary;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        backgroundColor: c.withValues(alpha: 0.15),
        child: Icon(icon, color: c),
      ),
      title: Text(title),
      subtitle: Text(sub),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (trailing != null) Text(trailing!, style: const TextStyle(fontWeight: FontWeight.w600)),
          IconButton(tooltip: 'Editar $title', icon: const Icon(Icons.edit_outlined), onPressed: onEdit),
        ],
      ),
    );
  }
}

/// Um mês da etapa de faturas: quantas compras já vieram de faturas importadas com vencimento nele.
class _InvoiceMonth extends StatelessWidget {
  final YearMonth month;
  const _InvoiceMonth({required this.month});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final imported = s.data.expenses.where((e) => e.importKey != null && e.chargeStart == month).length;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: 160,
            child: Text(month.label, style: const TextStyle(fontWeight: FontWeight.w500)),
          ),
          Icon(
            imported > 0 ? Icons.check_circle : Icons.radio_button_unchecked,
            size: 18,
            color: imported > 0 ? incomeColor.ink(context) : scheme.outline,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              imported == 0
                  ? 'Nenhuma fatura importada'
                  : (imported == 1 ? '1 compra importada' : '$imported compras importadas'),
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}
