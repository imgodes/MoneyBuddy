import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../logic/agenda.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/month.dart';
import '../widgets/common.dart';
import 'expense_form.dart';
import 'import_screen.dart';
import 'tour.dart';

/// Título e subtítulo da Agenda no cabeçalho da janela larga.
const agendaHeader = ('Agenda de contas', 'Ordenada pelo que precisa de atenção primeiro');

enum _Filter { pending, bills, all }

/// Agenda do mês: contas e recebimentos agrupados por urgência, com o calendário ao lado.
class AgendaScreen extends StatefulWidget {
  const AgendaScreen({super.key});

  @override
  State<AgendaScreen> createState() => _AgendaScreenState();
}

class _AgendaScreenState extends State<AgendaScreen> {
  int? _day;
  _Filter _filter = _Filter.pending;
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
    double sum(Iterable<DueItem> xs) => xs.fold(0.0, (a, i) => a + i.amount);

    final overdue = bills.where((i) => agendaGroupOf(i, today) == AgendaGroup.overdue).toList();
    final open = bills.where((i) => !i.paid).toList();
    final paid = bills.where((i) => i.paid).toList();
    final toReceive = all.where((i) => i.isIncome && !i.paid).toList();
    String count(int n, String one, String many) => n == 1 ? '1 $one' : '$n $many';
    final summary = TileGrid(
      key: TourKeys.agendaSummary,
      minTileWidth: 200,
      children: [
        StatTile(
          label: switch (overdue.length) {
            0 => 'Nada atrasado',
            1 => '1 conta atrasada',
            final n => '$n contas atrasadas',
          },
          value: sum(overdue),
          color: overdue.isEmpty ? null : expenseColor,
          icon: Icons.warning_amber_rounded,
          subtitle: overdue.isEmpty ? 'Tudo em dia até hoje' : 'Pague o quanto antes',
        ),
        StatTile(
          label: 'Ainda a pagar',
          value: sum(open),
          color: debtColor,
          icon: Icons.schedule,
          subtitle: open.isEmpty ? 'Nada em aberto' : count(open.length, 'conta em aberto', 'contas em aberto'),
        ),
        StatTile(
          label: 'Já pago',
          value: sum(paid),
          color: incomeColor,
          icon: Icons.check_circle_outline,
          subtitle: paid.isEmpty ? 'Nada pago ainda' : count(paid.length, 'conta paga', 'contas pagas'),
        ),
        StatTile(
          label: 'A receber',
          value: sum(toReceive),
          color: investColor,
          icon: Icons.south_west,
          subtitle: toReceive.isEmpty ? 'Tudo recebido' : count(toReceive.length, 'recebimento', 'recebimentos'),
        ),
      ],
    );

    var visible = switch (_filter) {
      _Filter.pending => all.where((i) => !i.paid).toList(),
      _Filter.bills => bills,
      _Filter.all => all,
    };
    if (_day != null) visible = visible.where((i) => i.date.month == ym.month && i.date.day == _day).toList();

    final list = Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              key: TourKeys.agendaFilters,
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final f in _Filter.values)
                  ChoiceChip(
                    label: Text(switch (f) {
                      _Filter.pending => 'Pendentes',
                      _Filter.bills => 'Só contas',
                      _Filter.all => 'Tudo',
                    }),
                    selected: _filter == f,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _filter = f),
                  ),
                if (_day != null)
                  InputChip(
                    avatar: const Icon(Icons.event, size: 18),
                    label: Text('Só o dia $_day'),
                    onDeleted: () => setState(() => _day = null),
                    deleteButtonTooltipMessage: 'Ver mês todo',
                  ),
              ],
            ),
            if (all.isEmpty)
              EmptyState(
                icon: Icons.event_available,
                tint: brandColor,
                title: 'Nenhuma conta para acompanhar ainda',
                message: 'Aqui aparecem as contas do mês por urgência: atrasadas, vencendo hoje e nos próximos dias, '
                    'cada uma com o botão Paguei. Contas fixas, faturas de cartão, dívidas e receitas entram sozinhas.',
                action: FilledButton.icon(
                  onPressed: () => showFormSheet(context, const ExpenseForm(initialGroup: ExpenseGroup.fixed)),
                  icon: const Icon(Icons.add),
                  label: const Text('Adicionar conta fixa'),
                ),
                secondary: OutlinedButton(onPressed: () => openImport(context), child: const Text('Importar fatura')),
              )
            else if (visible.isEmpty)
              EmptyState(
                icon: Icons.event_available,
                message: _filter == _Filter.pending
                    ? 'Tudo em dia. Nada pendente ${_day == null ? 'em ${ym.label}' : 'no dia $_day'}.'
                    : 'Nada neste dia.',
              )
            else
              ..._groups(context, s, visible, ym, today),
          ],
        ),
      ),
    );

    final calendar = SectionCard(
      key: TourKeys.agendaCalendar,
      title: '${_monthName(ym)} num relance',
      child: _MonthCalendar(
        month: ym,
        items: all,
        today: today,
        selectedDay: _day,
        onSelect: (d) => setState(() => _day = _day == d ? null : d),
      ),
    );

    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 900;
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1120),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    summary,
                    const SizedBox(height: 12),
                    if (wide)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 3, child: list),
                          const SizedBox(width: 12),
                          Expanded(flex: 2, child: calendar),
                        ],
                      )
                    else ...[
                      list,
                      const SizedBox(height: 12),
                      calendar,
                    ],
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  List<Widget> _groups(BuildContext context, AppState s, List<DueItem> items, YearMonth ym, DateTime today) {
    final t = Theme.of(context).textTheme;
    final byGroup = <AgendaGroup, List<DueItem>>{};
    for (final i in items) {
      byGroup.putIfAbsent(agendaGroupOf(i, today), () => []).add(i);
    }
    final out = <Widget>[];
    for (final g in AgendaGroup.values) {
      final list = byGroup[g];
      if (list == null) continue;
      final total = list.fold(0.0, (a, i) => a + i.amount);
      out.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 20, 2, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _groupTitle(g, ym, today),
                  style: t.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: g == AgendaGroup.today ? Theme.of(context).colorScheme.primary : _groupColor(g),
                  ),
                ),
              ),
              Text(brl(total), style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w500)),
            ],
          ),
        ),
      );
      for (final i in list) {
        out.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _DueRow(item: i, group: g, today: today, onToggle: () => _toggle(s, i)),
          ),
        );
      }
    }
    return out;
  }

  /// Marca ou desmarca como pago/recebido. Ao marcar, o item some de "Pendentes": o aviso permite desfazer.
  void _toggle(AppState s, DueItem i) {
    s.toggleDue(i.source, i.month);
    final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    if (i.paid) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text('${i.isIncome ? 'Recebido' : 'Pago'}: ${i.title}'),
        persist: false,
        action: SnackBarAction(label: 'Desfazer', onPressed: () => s.toggleDue(i.source, i.month)),
      ),
    );
  }
}

String _monthName(YearMonth ym) {
  final s = DateFormat('MMMM', 'pt_BR').format(ym.firstDay);
  return s[0].toUpperCase() + s.substring(1);
}

String _groupTitle(AgendaGroup g, YearMonth ym, DateTime today) => switch (g) {
  AgendaGroup.overdue => 'Atrasadas',
  AgendaGroup.today => 'Hoje, ${DateFormat("EEEE, d 'de' MMMM", 'pt_BR').format(today)}',
  AgendaGroup.week => 'Próximos 7 dias',
  AgendaGroup.later => ym == YearMonth.fromDate(today) ? 'Mais para o fim do mês' : 'Mais adiante',
  AgendaGroup.receive => 'A receber',
  AgendaGroup.done => 'Pago e recebido',
};

Color? _groupColor(AgendaGroup g) => switch (g) {
  AgendaGroup.overdue => expenseColor,
  AgendaGroup.today => brandColor,
  AgendaGroup.receive => investColor,
  AgendaGroup.done => incomeColor,
  _ => null,
};

/// Cor de cada grupo no calendário e no status das linhas.
Color _statusColor(AgendaGroup g) => switch (g) {
  AgendaGroup.overdue => expenseColor,
  AgendaGroup.today || AgendaGroup.week => debtColor,
  AgendaGroup.later => Colors.grey,
  AgendaGroup.receive => investColor,
  AgendaGroup.done => incomeColor,
};

String _statusLabel(DueItem i, AgendaGroup g, DateTime today) => switch (g) {
  AgendaGroup.overdue => 'Atrasado',
  AgendaGroup.today => 'Vence hoje',
  AgendaGroup.week => 'Vence em breve',
  AgendaGroup.later => 'A pagar',
  AgendaGroup.receive => switch (i.statusOn(today)) {
    DueStatus.overdue => 'Não recebido',
    DueStatus.today => 'Cai hoje',
    _ => 'A receber',
  },
  AgendaGroup.done => i.isIncome ? 'Recebido' : 'Pago',
};

class _DueRow extends StatelessWidget {
  final DueItem item;
  final AgendaGroup group;
  final DateTime today;
  final VoidCallback onToggle;
  const _DueRow({required this.item, required this.group, required this.today, required this.onToggle});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final compact = c.maxWidth < 460;
        return _layout(context, compact);
      },
    );
  }

  Widget _layout(BuildContext context, bool compact) {
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final color = _statusColor(group);
    final soft = switch (group) {
      AgendaGroup.week || AgendaGroup.later => scheme.surfaceContainerHigh,
      _ => color.withValues(alpha: 0.15),
    };
    final month = DateFormat('MMM', 'pt_BR').format(item.date).replaceAll('.', '');

    final Widget action;
    if (compact) {
      action = item.paid
          ? IconButton.filledTonal(onPressed: onToggle, icon: const Icon(Icons.undo))
          : IconButton.filled(
              onPressed: onToggle,
              style: item.isIncome ? IconButton.styleFrom(backgroundColor: investColor) : null,
              icon: const Icon(Icons.check),
            );
    } else if (item.paid) {
      action = FilledButton.tonalIcon(
        onPressed: onToggle,
        style: FilledButton.styleFrom(
          backgroundColor: incomeColor.withValues(alpha: 0.15),
          foregroundColor: incomeColor,
          padding: const EdgeInsets.symmetric(horizontal: 12),
        ),
        icon: const Icon(Icons.undo, size: 18),
        label: const Text('Desfazer'),
      );
    } else {
      action = FilledButton(
        onPressed: onToggle,
        style: item.isIncome ? FilledButton.styleFrom(backgroundColor: investColor, foregroundColor: Colors.white) : null,
        child: Text(item.isIncome ? 'Receber' : 'Pagar'),
      );
    }

    final amountText = Text(
      '${item.isIncome ? '+' : ''}${brl(item.amount)}',
      style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600, color: item.isIncome ? incomeColor : null),
    );
    final statusText = Text(
      _statusLabel(item, group, today),
      style: t.bodySmall?.copyWith(color: color, fontWeight: FontWeight.w500),
    );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: group == AgendaGroup.overdue ? expenseColor : scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 48,
            decoration: BoxDecoration(color: soft, borderRadius: BorderRadius.circular(8)),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('${item.date.day}', style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600, height: 1.2)),
                Text(
                  '${month[0].toUpperCase()}${month.substring(1)}',
                  style: t.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          SizedBox(width: compact ? 10 : 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: FontWeight.w500, decoration: item.paid ? TextDecoration.lineThrough : null),
                ),
                Text(
                  item.subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
                // Na linha compacta, valor e status ficam embaixo do título.
                if (compact) ...[const SizedBox(height: 2), amountText, statusText],
              ],
            ),
          ),
          if (!compact) ...[
            const SizedBox(width: 12),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [amountText, statusText]),
          ],
          SizedBox(width: compact ? 8 : 14),
          Tooltip(
            message: item.paid
                ? (item.isIncome ? 'Desmarcar como recebido' : 'Desmarcar como pago')
                : (item.isIncome ? 'Marcar como recebido' : 'Marcar como pago'),
            child: compact ? action : SizedBox(width: 124, child: action),
          ),
        ],
      ),
    );
  }
}

/// Calendário compacto: um ponto por dia, na cor do item mais urgente. Tocar num dia filtra a lista.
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
    final t = Theme.of(context).textTheme;
    // Faturas pagas antes do vencimento podem cair no mês anterior: o calendário mostra só os dias deste mês.
    final byDay = <int, List<AgendaGroup>>{};
    for (final i in items.where((i) => i.date.year == month.year && i.date.month == month.month)) {
      byDay.putIfAbsent(i.date.day, () => []).add(agendaGroupOf(i, today));
    }
    // Domingo = 0.
    final offset = month.firstDay.weekday % 7;
    final days = month.daysInMonth;
    final rows = ((offset + days) / 7).ceil();
    const weekdays = ['D', 'S', 'T', 'Q', 'Q', 'S', 'S'];

    Widget cell(int day) {
      final groups = byDay[day];
      final isToday = DateUtils.isSameDay(month.dateWithDay(day), today);
      final selected = selectedDay == day;
      // A ordem do enum já é a de urgência: o menor índice manda na cor do ponto.
      final top = groups?.reduce((a, b) => a.index <= b.index ? a : b);
      final box = InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: groups == null ? null : () => onSelect(day),
        child: Container(
          height: 44,
          decoration: BoxDecoration(
            color: selected
                ? scheme.primaryContainer
                : (groups == null ? null : scheme.surfaceContainerHighest.withValues(alpha: 0.5)),
            borderRadius: BorderRadius.circular(8),
            border: isToday ? Border.all(color: brandColor, width: 2) : null,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('$day', style: TextStyle(fontSize: 13, fontWeight: isToday ? FontWeight.w700 : FontWeight.w400)),
              const SizedBox(height: 3),
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(color: top == null ? Colors.transparent : _statusColor(top), shape: BoxShape.circle),
              ),
            ],
          ),
        ),
      );
      return Padding(
        padding: const EdgeInsets.all(2),
        child: groups == null ? box : Tooltip(message: selected ? 'Ver mês todo' : 'Ver só o dia $day', child: box),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            for (final w in weekdays)
              Expanded(
                child: Center(
                  child: Text(w, style: t.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        for (var r = 0; r < rows; r++)
          Row(
            children: [
              for (var c = 0; c < 7; c++)
                Expanded(
                  child: () {
                    final day = r * 7 + c - offset + 1;
                    return day < 1 || day > days ? const SizedBox(height: 48) : cell(day);
                  }(),
                ),
            ],
          ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 14,
          runSpacing: 6,
          children: [
            for (final (label, color) in [
              ('Atrasado', expenseColor),
              ('Vence em breve', debtColor),
              ('A pagar', Colors.grey),
              ('Pago', incomeColor),
              ('Receita', investColor),
            ])
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 6),
                  Text(label, style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                ],
              ),
          ],
        ),
      ],
    );
  }
}
