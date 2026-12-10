import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../logic/finance.dart';
import '../logic/plans.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/month.dart';
import '../widgets/common.dart';
import 'simulator_screen.dart';

class InvestmentsScreen extends StatelessWidget {
  const InvestmentsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final ym = s.selectedMonth;
    final perf = {for (final i in s.data.investments) i.id: performanceOf(i, ym)};
    final value = perf.values.fold(0.0, (a, p) => a + p.currentValue);
    final invested = perf.values.fold(0.0, (a, p) => a + p.invested);
    final gain = value - invested;
    final planned = s.calc.investPlanned(ym);
    final actual = s.calc.investActual(ym);

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: () => showFormSheet(context, const InvestmentForm()),
        icon: const Icon(Icons.add),
        label: const Text('Investimento'),
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 96), children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TileGrid(children: [
                StatTile(label: 'Patrimônio investido', value: value, color: investColor, icon: Icons.account_balance),
                StatTile(label: 'Total aportado', value: invested, icon: Icons.savings_outlined),
                StatTile(
                  label: 'Rendimento acumulado',
                  value: gain,
                  color: gain >= 0 ? incomeColor : expenseColor,
                  icon: Icons.show_chart,
                  subtitle: invested > 0 ? '${pct(gain / invested)} sobre o aportado' : null,
                ),
                StatTile(
                  label: 'Aportes em ${ym.shortLabel}',
                  value: actual,
                  color: investColor,
                  icon: Icons.add_card,
                  subtitle: planned > 0
                      ? (actual >= planned ? 'Meta de ${brl(planned)} batida!' : 'Falta ${brl(planned - actual)} da meta')
                      : 'Sem meta definida',
                ),
              ]),
              const SizedBox(height: 16),
              Wrap(spacing: 12, runSpacing: 12, children: [
                FilledButton.tonalIcon(
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SimulatorScreen(initialTab: 0))),
                  icon: const Icon(Icons.calculate_outlined),
                  label: const Text('Simulador: quanto vou ter em X anos'),
                ),
                FilledButton.tonalIcon(
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SimulatorScreen(initialTab: 1))),
                  icon: const Icon(Icons.beach_access_outlined),
                  label: const Text('Independência financeira'),
                ),
              ]),
              const SizedBox(height: 16),
              if (s.data.investments.isEmpty)
                const EmptyState(
                  icon: Icons.trending_up,
                  message: 'Nenhum investimento cadastrado.\nCadastre suas aplicações e atualize o saldo todo mês para ver quanto estão rendendo.',
                )
              else
                Card(
                  child: Column(children: [
                    for (final i in s.data.investments) _InvestmentTile(inv: i, perf: perf[i.id]!, ym: ym),
                  ]),
                ),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _InvestmentTile extends StatelessWidget {
  final Investment inv;
  final InvestmentPerformance perf;
  final YearMonth ym;
  const _InvestmentTile({required this.inv, required this.perf, required this.ym});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final contrib = inv.contributions[ym.key] ?? 0;
    final withdrawn = inv.withdrawals[ym.key] ?? 0;
    final plan = context.read<AppState>().calc.planOfSavings(inv);
    return ListTile(
      leading: const CircleAvatar(backgroundColor: Color(0x224A78C2), child: Icon(Icons.trending_up, color: investColor)),
      title: Text(inv.name, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text([
        if (plan != null) 'caixinha: ${plan.name}',
        inv.type,
        'esperado ${pct(inv.expectedAnnualRate)} a.a.',
        if (contrib > 0) 'aporte ${ym.shortLabel}: ${brl(contrib)}',
        if (withdrawn > 0) 'resgate ${ym.shortLabel}: ${brl(withdrawn)}',
        perf.fromStatement ? 'saldo de ${perf.lastStatementMonth!.shortLabel}' : 'valor estimado',
      ].join(' · ')),
      trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
        Text(brl(perf.currentValue), style: t.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
        Text(
          '${perf.gain >= 0 ? '+' : ''}${brl(perf.gain)} (${pct(perf.gainPct)})',
          style: t.bodySmall?.copyWith(color: perf.gain >= 0 ? incomeColor : expenseColor),
        ),
      ]),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => InvestmentDetailScreen(id: inv.id))),
    );
  }
}

class InvestmentDetailScreen extends StatefulWidget {
  final String id;
  const InvestmentDetailScreen({super.key, required this.id});

  @override
  State<InvestmentDetailScreen> createState() => _InvestmentDetailScreenState();
}

class _InvestmentDetailScreenState extends State<InvestmentDetailScreen> {
  double _years = 10;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final inv = s.data.investments.where((i) => i.id == widget.id).firstOrNull;
    if (inv == null) return const Scaffold(body: Center(child: Text('Investimento removido')));
    final ym = s.selectedMonth;
    final p = performanceOf(inv, ym);
    final future = futureValue(
      initial: p.currentValue,
      monthlyContribution: inv.plannedMonthlyContribution,
      annualRate: inv.expectedAnnualRate,
      months: (_years * 12).round(),
    );
    final futureInvested = p.invested + inv.plannedMonthlyContribution * _years * 12;
    final realFuture = future / math.pow(1 + s.data.settings.inflationRate, _years);

    final months = <YearMonth>[];
    for (var m = ym; m >= inv.startMonth; m = m.add(-1)) {
      months.add(m);
    }

    return Scaffold(
      appBar: AppBar(title: Text(inv.name), actions: [
        IconButton(
          icon: const Icon(Icons.edit_outlined),
          tooltip: 'Editar',
          onPressed: () => showFormSheet(context, InvestmentForm(investment: inv)),
        ),
      ]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1000),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TileGrid(children: [
                StatTile(label: 'Valor atual', value: p.currentValue, color: investColor, subtitle: p.fromStatement ? 'Saldo informado' : 'Estimado pela taxa esperada'),
                StatTile(label: 'Aportado', value: p.invested),
                StatTile(
                  label: 'Rendimento',
                  value: p.gain,
                  color: p.gain >= 0 ? incomeColor : expenseColor,
                  subtitle: pct(p.gainPct),
                ),
                if (p.lastMonthYield != null)
                  StatTile(
                    label: 'Rendeu em ${p.lastStatementMonth!.shortLabel}',
                    value: p.lastMonthYield!,
                    color: p.lastMonthYield! >= 0 ? incomeColor : expenseColor,
                    subtitle: p.lastMonthYieldPct == null ? null : '${pct(p.lastMonthYieldPct!)} no mês',
                  ),
              ]),
              const SizedBox(height: 12),
              Wrap(spacing: 12, runSpacing: 8, children: [
                FilledButton.icon(
                  onPressed: () async {
                    final v = await askMoney(context, 'Aporte em ${ym.label}', initial: inv.contributions[ym.key] ?? inv.plannedMonthlyContribution);
                    if (v != null) s.setContribution(inv, ym, v);
                  },
                  icon: const Icon(Icons.add),
                  label: Text('Registrar aporte de ${ym.shortLabel}'),
                ),
                OutlinedButton.icon(
                  onPressed: () async {
                    final v = await askMoney(context, 'Saldo no fim de ${ym.label}',
                        initial: inv.balances[ym.key] ?? p.currentValue, message: 'Valor que aparece no extrato/corretora.');
                    if (v != null) s.setBalance(inv, ym, v);
                  },
                  icon: const Icon(Icons.sync),
                  label: Text('Atualizar saldo de ${ym.shortLabel}'),
                ),
              ]),
              const SizedBox(height: 16),
              SectionCard(
                title: 'Quanto vou ter em ${_years.round()} anos?',
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Slider(value: _years, min: 1, max: 40, divisions: 39, label: '${_years.round()} anos', onChanged: (v) => setState(() => _years = v)),
                  Text(
                    'Com aportes de ${brl(inv.plannedMonthlyContribution)}/mês a ${pct(inv.expectedAnnualRate)} a.a.:',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 4),
                  Text(brl(future), style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: investColor, fontWeight: FontWeight.w700)),
                  Text('Aportado: ${brl(futureInvested)} · Juros: ${brl(future - futureInvested)}'),
                  Text('Em valores de hoje (inflação ${pct(s.data.settings.inflationRate)} a.a.): ${brl(realFuture)}',
                      style: Theme.of(context).textTheme.bodySmall),
                ]),
              ),
              const SizedBox(height: 16),
              SectionCard(
                title: 'Histórico',
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    columnSpacing: 28,
                    columns: const [
                      DataColumn(label: Text('Mês')),
                      DataColumn(label: Text('Aporte'), numeric: true),
                      DataColumn(label: Text('Resgate'), numeric: true),
                      DataColumn(label: Text('Saldo informado'), numeric: true),
                      DataColumn(label: Text('Rendimento'), numeric: true),
                      DataColumn(label: Text('%'), numeric: true),
                    ],
                    rows: [
                      for (final m in months) _historyRow(context, s, inv, m),
                    ],
                  ),
                ),
              ),
            ]),
          ),
        ),
      ]),
    );
  }

  DataRow _historyRow(BuildContext context, AppState s, Investment inv, YearMonth m) {
    final c = inv.contributions[m.key];
    final w = inv.withdrawals[m.key];
    final b = inv.balances[m.key];
    final prevB = inv.balances[m.add(-1).key] ?? (m == inv.startMonth ? inv.initialAmount : null);
    double? y, yp;
    if (b != null && prevB != null) {
      y = b - prevB - (c ?? 0) + (w ?? 0);
      yp = prevB > 0 ? y / prevB : null;
    }
    return DataRow(cells: [
      DataCell(Text(m.shortLabel)),
      DataCell(Text(c == null ? '—' : brl(c)), showEditIcon: true, onTap: () async {
        final v = await askMoney(context, 'Aporte em ${m.label}', initial: c);
        if (v != null) s.setContribution(inv, m, v);
      }),
      DataCell(Text(w == null ? '—' : brl(w))),
      DataCell(Text(b == null ? '—' : brl(b)), showEditIcon: true, onTap: () async {
        final v = await askMoney(context, 'Saldo no fim de ${m.label}', initial: b);
        if (v != null) s.setBalance(inv, m, v);
      }),
      DataCell(Text(y == null ? '—' : brl(y), style: TextStyle(color: y == null ? null : (y >= 0 ? incomeColor : expenseColor)))),
      DataCell(Text(yp == null ? '—' : pct(yp))),
    ]);
  }
}

class InvestmentForm extends StatefulWidget {
  final Investment? investment;
  const InvestmentForm({super.key, this.investment});

  @override
  State<InvestmentForm> createState() => _InvestmentFormState();
}

class _InvestmentFormState extends State<InvestmentForm> {
  final _key = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.investment?.name ?? '');
  late String _type = widget.investment?.type ?? investmentTypes.first;
  late final _initial = TextEditingController(text: moneyInput(widget.investment?.initialAmount ?? 0));
  late final _rate = TextEditingController(
      text: widget.investment == null ? '12' : (widget.investment!.expectedAnnualRate * 100).toStringAsFixed(2).replaceAll('.', ','));
  late final _monthly = TextEditingController(text: moneyInput(widget.investment?.plannedMonthlyContribution ?? 0));
  late YearMonth _start = widget.investment?.startMonth ?? context.read<AppState>().selectedMonth;

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return FormScaffold(
      title: widget.investment == null ? 'Novo investimento' : 'Editar investimento',
      formKey: _key,
      onDelete: widget.investment == null
          ? null
          : () async {
              final nav = Navigator.of(context);
              if (await confirmDialog(context, 'Excluir investimento', 'Excluir "${widget.investment!.name}" e todo o histórico?')) {
                s.deleteInvestment(widget.investment!.id);
                nav.pop();
              }
            },
      onSave: () {
        if (!_key.currentState!.validate()) return;
        final old = widget.investment;
        s.upsertInvestment(Investment(
          id: old?.id ?? newId(),
          name: _name.text.trim(),
          type: _type,
          expectedAnnualRate: (parseMoney(_rate.text) ?? 0) / 100,
          plannedMonthlyContribution: parseMoney(_monthly.text) ?? 0,
          initialAmount: parseMoney(_initial.text) ?? 0,
          startMonth: _start,
          contributions: old?.contributions,
          balances: old?.balances,
          withdrawals: old?.withdrawals,
          plannedUntil: old?.plannedUntil,
        ));
        Navigator.pop(context);
      },
      children: [
        TextFormField(
          controller: _name,
          decoration: const InputDecoration(labelText: 'Nome', hintText: 'CDB Inter, Tesouro IPCA 2035, Carteira de ações...'),
          validator: (v) => (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
        ),
        DropdownButtonFormField<String>(
          initialValue: investmentTypes.contains(_type) ? _type : investmentTypes.last,
          decoration: const InputDecoration(labelText: 'Tipo'),
          items: [for (final t in investmentTypes) DropdownMenuItem(value: t, child: Text(t))],
          onChanged: (v) => setState(() => _type = v!),
        ),
        MoneyField(controller: _initial, label: 'Valor aplicado no início', required: false, helper: 'Quanto já tinha aplicado em ${_start.label}'),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Mês inicial'),
          trailing: Text(_start.label),
          onTap: () async {
            final m = await pickMonth(context, _start);
            if (m != null) setState(() => _start = m);
          },
        ),
        TextFormField(
          controller: _rate,
          decoration: const InputDecoration(labelText: 'Rentabilidade esperada', suffixText: '% ao ano', helperText: 'Ex.: CDI ~ 14, Tesouro IPCA ~ 11, ações ~ 12'),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          validator: (v) => parseMoney(v ?? '') == null ? 'Informe a taxa' : null,
        ),
        MoneyField(
          controller: _monthly,
          label: 'Meta de aporte mensal',
          required: false,
          helper: widget.investment?.plannedUntil == null ? null : 'Até ${widget.investment!.plannedUntil!.label}',
        ),
      ],
    );
  }
}
