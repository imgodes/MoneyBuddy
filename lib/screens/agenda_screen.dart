import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../logic/agenda.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/month.dart';
import '../widgets/common.dart';

enum _Filter { all, bills, pending }

/// Agenda do mês: o que vence (e o que entra) em cada dia, com status de pagamento.
class AgendaScreen extends StatefulWidget {
  const AgendaScreen({super.key});

  @override
  State<AgendaScreen> createState() => _AgendaScreenState();
}

class _AgendaScreenState extends State<AgendaScreen> {
  int? _day;
  _Filter _filter = _Filter.all;
  YearMonth? _lastMonth;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final ym = s.selectedMonth;
    if (_lastMonth != ym) {
      _day = null;
      _lastMonth = ym;
    }
    final today = DateTime.now();
    final all = dueItems(s.calc, ym);
    final bills = all.where((i) => !i.isIncome).toList();

    final toPay = bills.where((i) => !i.paid).fold(0.0, (a, i) => a + i.amount);
    final paid = bills.where((i) => i.paid).fold(0.0, (a, i) => a + i.amount);
    final overdue = bills.where((i) => i.statusOn(today) == DueStatus.overdue).toList();
    final incoming = all.where((i) => i.isIncome).fold(0.0, (a, i) => a + i.amount);

    var visible = switch (_filter) {
      _Filter.all => all,
      _Filter.bills => bills,
      _Filter.pending => all.where((i) => !i.paid).toList(),
    };
    if (_day != null) visible = visible.where((i) => i.date.day == _day).toList();

    final summary = TileGrid(minTileWidth: 160, children: [
      StatTile(label: 'A pagar em ${ym.shortLabel}', value: toPay, color: debtColor, icon: Icons.schedule),
      StatTile(label: 'Já pago', value: paid, color: incomeColor, icon: Icons.check_circle_outline),
      StatTile(
        label: overdue.isEmpty ? 'Nada atrasado' : '${overdue.length} atrasado(s)',
        value: overdue.fold(0.0, (a, i) => a + i.amount),
        color: overdue.isEmpty ? null : expenseColor,
        icon: Icons.warning_amber_rounded,
      ),
      StatTile(label: 'A receber', value: incoming, color: investColor, icon: Icons.south_west),
    ]);

    final calendar = SectionCard(
      title: 'Calendário',
      trailing: _day == null ? null : TextButton(onPressed: () => setState(() => _day = null), child: const Text('Ver mês todo')),
      child: _MonthCalendar(
        month: ym,
        items: all,
        today: today,
        selectedDay: _day,
        onSelect: (d) => setState(() => _day = _day == d ? null : d),
      ),
    );

    final list = SectionCard(
      title: _day == null ? 'Vencimentos de ${ym.label}' : 'Dia $_day',
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 8, children: [
          for (final f in _Filter.values)
            ChoiceChip(
              label: Text(switch (f) {
                _Filter.all => 'Tudo',
                _Filter.bills => 'Só contas',
                _Filter.pending => 'Pendentes',
              }),
              selected: _filter == f,
              onSelected: (_) => setState(() => _filter = f),
            ),
        ]),
        const SizedBox(height: 8),
        if (visible.isEmpty)
          const EmptyState(
            icon: Icons.event_available,
            message: 'Nada por aqui.\nCadastre contas fixas (com o dia de vencimento), dívidas, cartões e receitas para vê-los na agenda.',
          )
        else
          ..._grouped(context, s, visible, ym, today),
      ]),
    );

    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth >= 1000;
      return ListView(padding: const EdgeInsets.all(16), children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1300),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              summary,
              const SizedBox(height: 16),
              if (wide)
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 420, child: calendar),
                  const SizedBox(width: 16),
                  Expanded(child: list),
                ])
              else ...[
                calendar,
                const SizedBox(height: 16),
                list,
              ],
            ]),
          ),
        ),
      ]);
    });
  }

  List<Widget> _grouped(BuildContext context, AppState s, List<DueItem> items, YearMonth ym, DateTime today) {
    final out = <Widget>[];
    int? currentDay;
    final fmt = DateFormat("EEEE, d 'de' MMMM", 'pt_BR');
    for (final it in items) {
      if (it.date.day != currentDay) {
        currentDay = it.date.day;
        final label = fmt.format(it.date);
        final isToday = DateUtils.isSameDay(it.date, today);
        out.add(Padding(
          padding: const EdgeInsets.fromLTRB(4, 14, 4, 4),
          child: Text(
            '${label[0].toUpperCase()}${label.substring(1)}${isToday ? ' · hoje' : ''}',
            style: Theme.of(context).textTheme.labelLarge?.copyWith(color: isToday ? brandColor : null),
          ),
        ));
      }
      out.add(_DueTile(item: it, today: today, onToggle: () => s.toggleDue(it.source, ym)));
    }
    return out;
  }
}

Color _statusColor(DueStatus st, bool income) => switch (st) {
      DueStatus.paid => incomeColor,
      DueStatus.overdue => expenseColor,
      DueStatus.today => debtColor,
      DueStatus.soon => debtColor,
      DueStatus.upcoming => income ? investColor : Colors.grey,
    };

String _statusLabel(DueStatus st, bool income) => switch (st) {
      DueStatus.paid => income ? 'Recebido' : 'Pago',
      DueStatus.overdue => income ? 'Não recebido' : 'Atrasado',
      DueStatus.today => income ? 'Cai hoje' : 'Vence hoje',
      DueStatus.soon => income ? 'Em breve' : 'Vence em breve',
      DueStatus.upcoming => income ? 'A receber' : 'A pagar',
    };

IconData _kindIcon(DueKind k) => switch (k) {
      DueKind.income => Icons.south_west,
      DueKind.fixed => Icons.receipt_long_outlined,
      DueKind.invoice => Icons.credit_card,
      DueKind.debt => Icons.account_balance,
    };

class _DueTile extends StatelessWidget {
  final DueItem item;
  final DateTime today;
  final VoidCallback onToggle;
  const _DueTile({required this.item, required this.today, required this.onToggle});

  @override
  Widget build(BuildContext context) {
    final st = item.statusOn(today);
    final color = _statusColor(st, item.isIncome);
    final t = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 3),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: st == DueStatus.overdue ? expenseColor : Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: ListTile(
        dense: true,
        leading: CircleAvatar(
          radius: 16,
          backgroundColor: color.withValues(alpha: 0.15),
          child: Icon(_kindIcon(item.kind), size: 16, color: color),
        ),
        title: Text(item.title, style: TextStyle(decoration: item.paid ? TextDecoration.lineThrough : null)),
        subtitle: Text(item.subtitle),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(
              '${item.isIncome ? '+' : ''}${brl(item.amount)}',
              style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600, color: item.isIncome ? incomeColor : null),
            ),
            Text(_statusLabel(st, item.isIncome), style: t.bodySmall?.copyWith(color: color)),
          ]),
          const SizedBox(width: 4),
          Tooltip(
            message: item.isIncome ? 'Marcar como recebido' : 'Marcar como pago',
            child: Checkbox(value: item.paid, onChanged: (_) => onToggle()),
          ),
        ]),
      ),
    );
  }
}

class _MonthCalendar extends StatelessWidget {
  final YearMonth month;
  final List<DueItem> items;
  final DateTime today;
  final int? selectedDay;
  final ValueChanged<int> onSelect;

  const _MonthCalendar({
    required this.month,
    required this.items,
    required this.today,
    required this.selectedDay,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final byDay = <int, List<DueItem>>{};
    for (final i in items) {
      byDay.putIfAbsent(i.date.day, () => []).add(i);
    }
    // Domingo = 0.
    final offset = month.firstDay.weekday % 7;
    final days = month.daysInMonth;
    final cells = offset + days;
    final rows = (cells / 7).ceil();
    const weekdays = ['D', 'S', 'T', 'Q', 'Q', 'S', 'S'];

    return Column(children: [
      Row(children: [
        for (final w in weekdays)
          Expanded(child: Center(child: Text(w, style: Theme.of(context).textTheme.labelSmall))),
      ]),
      const SizedBox(height: 4),
      for (var r = 0; r < rows; r++)
        Row(children: [
          for (var c = 0; c < 7; c++)
            Expanded(
              child: Builder(builder: (context) {
                final day = r * 7 + c - offset + 1;
                if (day < 1 || day > days) return const SizedBox(height: 58);
                final list = byDay[day] ?? const <DueItem>[];
                final isToday = DateUtils.isSameDay(month.dateWithDay(day), today);
                final selected = selectedDay == day;
                final billsSum = list.where((i) => !i.isIncome).fold(0.0, (a, i) => a + i.amount);
                return Padding(
                  padding: const EdgeInsets.all(2),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: list.isEmpty ? null : () => onSelect(day),
                    child: Container(
                      height: 54,
                      decoration: BoxDecoration(
                        color: selected ? scheme.primaryContainer : (list.isEmpty ? null : scheme.surfaceContainerHighest.withValues(alpha: 0.5)),
                        borderRadius: BorderRadius.circular(8),
                        border: isToday ? Border.all(color: brandColor, width: 2) : null,
                      ),
                      padding: const EdgeInsets.all(3),
                      child: Column(children: [
                        Text('$day', style: TextStyle(fontWeight: isToday ? FontWeight.w700 : FontWeight.w500, fontSize: 12)),
                        const Spacer(),
                        if (billsSum > 0)
                          FittedBox(child: Text(brlCompact(billsSum), style: const TextStyle(fontSize: 9))),
                        Wrap(spacing: 2, alignment: WrapAlignment.center, children: [
                          for (final i in list.take(4))
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: _statusColor(i.statusOn(today), i.isIncome),
                                shape: BoxShape.circle,
                              ),
                            ),
                        ]),
                      ]),
                    ),
                  ),
                );
              }),
            ),
        ]),
      const SizedBox(height: 8),
      Wrap(spacing: 12, runSpacing: 4, children: [
        for (final (label, color) in [
          ('Atrasado', expenseColor),
          ('Vence em breve', debtColor),
          ('A pagar', Colors.grey),
          ('Pago', incomeColor),
          ('Receita', investColor),
        ])
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
            const SizedBox(width: 4),
            Text(label, style: Theme.of(context).textTheme.bodySmall),
          ]),
      ]),
    ]);
  }
}
