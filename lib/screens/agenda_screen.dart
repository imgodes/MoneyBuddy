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
const agendaHeader = ('Agenda', 'Contas e recebimentos em ordem de prioridade.');

enum _Filter { pending, done, all }

/// O que mostrar, além da situação: tudo ou um tipo só.
const _types = <(DueKind?, String)>[
  (null, 'Todos'),
  (DueKind.fixed, 'Contas e parcelas'),
  (DueKind.invoice, 'Faturas de cartão'),
  (DueKind.debt, 'Dívidas'),
  (DueKind.income, 'Recebimentos'),
];

String _count(int n, String one, String many) => n == 1 ? '1 $one' : '$n $many';

/// Agenda do mês: contas e recebimentos agrupados por urgência, com o calendário ao lado.
class AgendaScreen extends StatefulWidget {
  const AgendaScreen({super.key});

  @override
  State<AgendaScreen> createState() => _AgendaScreenState();
}

class _AgendaScreenState extends State<AgendaScreen> {
  int? _day;
  _Filter _filter = _Filter.pending;
  DueKind? _type;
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
    final current = ym == YearMonth.fromDate(today);
    final all = dueItems(s.calc, ym);
    final bills = all.where((i) => !i.isIncome).toList();
    double sum(Iterable<DueItem> xs) => xs.fold(0.0, (a, i) => a + i.amount);

    final overdue = bills.where((i) => agendaGroupOf(i, today) == AgendaGroup.overdue).toList();
    final open = bills.where((i) => !i.paid).toList();
    final paid = bills.where((i) => i.paid).toList();
    final toReceive = all.where((i) => i.isIncome && !i.paid).toList();
    // O total em aberto já inclui as vencidas: elas aparecem como parte dele, não como outro número.
    final summary = TileGrid(
      key: TourKeys.agendaSummary,
      minTileWidth: 260,
      children: [
        SummaryCard(
          icon: Icons.schedule,
          color: debtColor,
          label: 'A pagar em aberto',
          value: sum(open),
          note: open.isEmpty ? 'Nenhuma conta em aberto' : _count(open.length, 'conta', 'contas'),
          highlight: overdue.isEmpty
              ? null
              : '${_count(overdue.length, 'vencida soma', 'vencidas somam')} ${brl(sum(overdue))}',
          highlightColor: expenseColor,
        ),
        SummaryCard(
          icon: Icons.check,
          color: incomeColor,
          label: current ? 'Já pagas neste mês' : 'Já pagas',
          value: sum(paid),
          note: paid.isEmpty ? 'Nada pago ainda' : _count(paid.length, 'conta paga', 'contas pagas'),
        ),
        SummaryCard(
          icon: Icons.south_west,
          color: investColor,
          label: 'A receber',
          value: sum(toReceive),
          note: toReceive.isEmpty
              ? 'Nada a receber'
              : _count(toReceive.length, 'recebimento previsto', 'recebimentos previstos'),
          highlight: toReceive.isEmpty ? null : 'fora do total a pagar',
        ),
      ],
    );

    final typed = _type == null ? all : all.where((i) => i.kind == _type).toList();
    List<DueItem> of(_Filter f) => switch (f) {
      _Filter.pending => typed.where((i) => !i.paid).toList(),
      _Filter.done => typed.where((i) => i.paid).toList(),
      _Filter.all => typed,
    };
    var visible = of(_filter);
    if (_day != null) visible = visible.where((i) => i.date.month == ym.month && i.date.day == _day).toList();
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final line = Divider(height: 1, color: scheme.outlineVariant.withValues(alpha: 0.6));
    final filtered = _type != null || _day != null;
    final hiddenOpen = open.where((i) => !visible.contains(i)).length;

    final list = Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 12, 14),
            child: Wrap(
              key: TourKeys.agendaFilters,
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SegmentedButton<_Filter>(
                  showSelectedIcon: false,
                  style: const ButtonStyle(visualDensity: VisualDensity.compact),
                  segments: [
                    for (final f in _Filter.values)
                      ButtonSegment(
                        value: f,
                        label: Text(
                          '${switch (f) {
                            _Filter.pending => 'Pendentes',
                            _Filter.done => 'Concluídos',
                            _Filter.all => 'Tudo',
                          }} ${of(f).length}',
                        ),
                      ),
                  ],
                  selected: {_filter},
                  onSelectionChanged: (v) => setState(() => _filter = v.first),
                ),
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (_day != null)
                      InputChip(
                        avatar: const Icon(Icons.event, size: 18),
                        label: Text('Só o dia $_day'),
                        onDeleted: () => setState(() => _day = null),
                        deleteButtonTooltipMessage: 'Ver mês todo',
                      ),
                    MenuAnchor(
                      menuChildren: [
                        for (final (kind, label) in _types)
                          MenuItemButton(
                            leadingIcon: Icon(_type == kind ? Icons.check : null, size: 18),
                            onPressed: () => setState(() => _type = kind),
                            child: Text(label),
                          ),
                      ],
                      builder: (context, menu, _) => TextButton.icon(
                        onPressed: () => menu.isOpen ? menu.close() : menu.open(),
                        icon: const Icon(Icons.filter_list, size: 18),
                        label: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('Tipo: ${_types.firstWhere((x) => x.$1 == _type).$2}'),
                            const Icon(Icons.expand_more, size: 18),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          line,
          if (all.isEmpty)
            EmptyState(
              icon: Icons.event_available,
              tint: brandColor,
              title: 'Nenhuma conta para acompanhar ainda',
              message: 'Aqui aparecem as contas do mês por urgência: vencidas, vencendo hoje e nos próximos dias, '
                  'cada uma com o botão Já paguei. Contas fixas, faturas de cartão, dívidas e receitas entram sozinhas.',
              action: FilledButton.icon(
                onPressed: () => showFormSheet(context, const ExpenseForm(initialGroup: ExpenseGroup.fixed)),
                icon: const Icon(Icons.add),
                label: const Text('Adicionar conta fixa'),
              ),
              secondary: OutlinedButton(onPressed: () => openImport(context), child: const Text('Importar dados')),
            )
          else if (visible.isEmpty)
            EmptyState(
              icon: Icons.event_available,
              message: switch (_filter) {
                _ when filtered => 'Nada com este filtro.',
                _Filter.pending => 'Tudo em dia. Nada pendente em ${ym.name}.',
                _Filter.done => 'Nada pago ou recebido em ${ym.name} ainda.',
                _Filter.all => 'Nada em ${ym.name}.',
              },
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _groups(context, s, visible, ym, today)),
            ),
          if (open.isNotEmpty) ...[
            line,
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${_count(open.length, 'conta em aberto', 'contas em aberto')} · '
                      '${hiddenOpen == 0 ? 'todas na lista acima' : '$hiddenOpen fora da lista'}',
                      style: t.bodySmall?.copyWith(color: scheme.primary, fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (hiddenOpen > 0)
                    TextButton(
                      onPressed: () => setState(() {
                        _day = null;
                        _type = null;
                        _filter = _Filter.pending;
                      }),
                      child: const Text('Ver todas'),
                    )
                  else
                    const SizedBox(height: 32),
                ],
              ),
            ),
          ],
        ],
      ),
    );

    final calendar = SectionCard(
      key: TourKeys.agendaCalendar,
      title: '${_monthName(ym)}, dia a dia',
      subtitle: 'Clique em um dia para filtrar',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (icon, delta, tip) in const [
            (Icons.chevron_left, -1, 'Ver o mês anterior'),
            (Icons.chevron_right, 1, 'Ver o próximo mês'),
          ])
            IconButton(
              onPressed: () => s.shiftMonth(delta),
              tooltip: tip,
              visualDensity: VisualDensity.compact,
              icon: Icon(icon, size: 20),
            ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _MonthCalendar(
            month: ym,
            items: all,
            today: today,
            selectedDay: _day,
            onSelect: (d) => setState(() {
              _day = _day == d ? null : d;
              // O dia pode só ter contas já pagas: sem isto, a lista ficaria vazia.
              if (_day != null) _filter = _Filter.all;
            }),
          ),
          if (current) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: scheme.secondaryContainer.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: 'Hoje, ${DateFormat("d 'de' MMMM", 'pt_BR').format(today)}: ',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    TextSpan(text: _todayText(open, today)),
                  ],
                ),
                style: t.bodySmall,
              ),
            ),
          ],
        ],
      ),
    );

    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 900;
        return ListView(
          padding: pagePadding(context),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1200),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    summary,
                    const SizedBox(height: 16),
                    if (wide)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 7, child: list),
                          const SizedBox(width: 16),
                          Expanded(flex: 3, child: calendar),
                        ],
                      )
                    else ...[
                      list,
                      const SizedBox(height: 16),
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

  /// "nenhuma conta vence. A próxima é Internet, em 3 dias."
  static String _todayText(List<DueItem> open, DateTime today) {
    final now = open.where((i) => agendaGroupOf(i, today) == AgendaGroup.today).toList();
    final next = open.where((i) => _daysTo(i, today) > 0).firstOrNull;
    final first = switch (now.length) {
      0 => 'nenhuma conta vence.',
      1 => 'vence ${now.single.title}.',
      final n => 'vencem $n contas.',
    };
    if (next == null) return first;
    final d = _daysTo(next, today);
    return '$first A próxima é ${next.title}, ${d == 1 ? 'amanhã' : 'em $d dias'}.';
  }

  List<Widget> _groups(BuildContext context, AppState s, List<DueItem> items, YearMonth ym, DateTime today) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final byGroup = <AgendaGroup, List<DueItem>>{};
    for (final i in items) {
      byGroup.putIfAbsent(agendaGroupOf(i, today), () => []).add(i);
    }
    final out = <Widget>[];
    for (final g in AgendaGroup.values) {
      final list = byGroup[g];
      if (list == null) continue;
      final total = list.fold(0.0, (a, i) => a + i.amount);
      final color = _statusColor(g).ink(context);
      final title = _groupTitle(g, ym, today);
      // Em "Pagas e recebidas", somar o que saiu com o que entrou não diz nada: só a quantidade.
      final mixed = list.any((i) => i.isIncome) && list.any((i) => !i.isIncome);
      out.add(
        Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(_statusIcon(g), size: 18, color: color),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        title.toUpperCase(),
                        semanticsLabel: title,
                        style: t.labelLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: 1, color: color),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  [
                    switch (g) {
                      AgendaGroup.receive => _count(list.length, 'recebimento', 'recebimentos'),
                      AgendaGroup.done => _count(list.length, 'item', 'itens'),
                      _ => _count(list.length, 'conta', 'contas'),
                    },
                    if (!mixed) brl(total),
                  ].join(' · '),
                  textAlign: TextAlign.end,
                  style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      );
      for (final i in list) {
        out.add(_DueRow(item: i, group: g, today: today, onToggle: () => _toggle(s, i)));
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

int _daysTo(DueItem i, DateTime today) => DateTime.utc(i.date.year, i.date.month, i.date.day)
    .difference(DateTime.utc(today.year, today.month, today.day))
    .inDays;

String _groupTitle(AgendaGroup g, YearMonth ym, DateTime today) => switch (g) {
  AgendaGroup.overdue => 'Vencidas',
  AgendaGroup.today => 'Vencem hoje',
  AgendaGroup.week => 'Próximos 7 dias',
  AgendaGroup.later => ym == YearMonth.fromDate(today) ? 'Mais adiante no mês' : 'Mais adiante',
  AgendaGroup.receive => 'A receber',
  AgendaGroup.done => 'Pagas e recebidas',
};

/// Cor e ícone de cada situação: os mesmos na lista e no calendário, para não depender só da cor.
Color _statusColor(AgendaGroup g) => switch (g) {
  AgendaGroup.overdue => expenseColor,
  AgendaGroup.today || AgendaGroup.week => debtColor,
  AgendaGroup.later => brandColor,
  AgendaGroup.receive => investColor,
  AgendaGroup.done => incomeColor,
};

IconData _statusIcon(AgendaGroup g) => switch (g) {
  AgendaGroup.overdue => Icons.warning_amber_rounded,
  AgendaGroup.today || AgendaGroup.week => Icons.schedule,
  AgendaGroup.later => Icons.calendar_today_outlined,
  AgendaGroup.receive => Icons.south_west,
  AgendaGroup.done => Icons.check,
};

String _statusLabel(DueItem i, DateTime today) {
  if (i.paid) return i.isIncome ? 'recebido' : 'paga';
  final d = _daysTo(i, today);
  if (i.isIncome) {
    return switch (d) {
      < 0 => 'ainda não recebido',
      0 => 'cai hoje',
      1 => 'cai amanhã',
      _ => 'cai em $d dias',
    };
  }
  return switch (d) {
    -1 => 'atrasada há 1 dia',
    < 0 => 'atrasada há ${-d} dias',
    0 => 'vence hoje',
    1 => 'vence amanhã',
    _ => 'vence em $d dias',
  };
}

class _DueRow extends StatelessWidget {
  final DueItem item;
  final AgendaGroup group;
  final DateTime today;
  final VoidCallback onToggle;
  const _DueRow({required this.item, required this.group, required this.today, required this.onToggle});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 10),
    decoration: BoxDecoration(
      border: Border(top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.6))),
    ),
    child: LayoutBuilder(builder: (context, c) => _layout(context, c.maxWidth < 460)),
  );

  Widget _layout(BuildContext context, bool compact) {
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final color = _statusColor(group);
    final month = DateFormat('MMM', 'pt_BR').format(item.date).replaceAll('.', '').toUpperCase();
    final label = item.isIncome ? 'Já recebi' : 'Já paguei';

    final Widget action;
    if (compact) {
      action = item.paid
          ? IconButton(onPressed: onToggle, icon: const Icon(Icons.undo))
          : IconButton.outlined(onPressed: onToggle, icon: const Icon(Icons.check));
    } else if (item.paid) {
      action = TextButton.icon(onPressed: onToggle, icon: const Icon(Icons.undo, size: 18), label: const Text('Desfazer'));
    } else {
      action = OutlinedButton.icon(
        onPressed: onToggle,
        style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 12)),
        icon: const Icon(Icons.check, size: 18),
        label: Text(label),
      );
    }

    final amountText = Text(
      '${item.isIncome ? '+' : ''}${brl(item.amount)}',
      style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w700, color: item.isIncome ? incomeColor.ink(context) : null),
    );
    final statusText = Text(
      _statusLabel(item, today),
      style: t.bodySmall?.copyWith(color: color.ink(context), fontWeight: FontWeight.w600),
    );

    return Row(
      children: [
        Container(
          width: 46,
          height: 48,
          decoration: BoxDecoration(color: color.soft(context), borderRadius: BorderRadius.circular(12)),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '${item.date.day}',
                style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700, height: 1.1, color: color.ink(context)),
              ),
              Text(
                month,
                style: t.labelSmall?.copyWith(color: color.ink(context), fontWeight: FontWeight.w600, letterSpacing: 0.8),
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
                style: TextStyle(fontWeight: FontWeight.w600, decoration: item.paid ? TextDecoration.lineThrough : null),
              ),
              Text(
                item.subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
              // Na linha compacta, valor e situação ficam embaixo do título.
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
    );
  }
}

/// Calendário compacto: em cada dia, um ícone por situação. Tocar num dia filtra a lista.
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

  static const _legend = [
    (AgendaGroup.overdue, 'Vencida'),
    (AgendaGroup.week, 'Vence em breve'),
    (AgendaGroup.later, 'Mais adiante'),
    (AgendaGroup.receive, 'A receber'),
    (AgendaGroup.done, 'Paga ou recebida'),
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    // Faturas pagas antes do vencimento podem cair no mês anterior: o calendário mostra só os dias deste mês.
    final byDay = <int, List<AgendaGroup>>{};
    for (final i in items.where((i) => i.date.year == month.year && i.date.month == month.month)) {
      final g = agendaGroupOf(i, today);
      final list = byDay.putIfAbsent(i.date.day, () => []);
      // "Vence hoje" e "próximos 7 dias" têm o mesmo ícone.
      if (!list.any((x) => _statusIcon(x) == _statusIcon(g))) list.add(g);
    }
    // Domingo = 0.
    final offset = month.firstDay.weekday % 7;
    final days = month.daysInMonth;
    final rows = ((offset + days) / 7).ceil();
    const weekdays = ['D', 'S', 'T', 'Q', 'Q', 'S', 'S'];

    Widget cell(int day) {
      final groups = byDay[day]?..sort((a, b) => a.index.compareTo(b.index));
      final isToday = DateUtils.isSameDay(month.dateWithDay(day), today);
      final selected = selectedDay == day;
      final box = InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: groups == null ? null : () => onSelect(day),
        child: Container(
          height: 44,
          decoration: BoxDecoration(
            color: selected ? scheme.primary : (isToday ? scheme.secondaryContainer : null),
            borderRadius: BorderRadius.circular(10),
            border: isToday ? Border.all(color: scheme.primary.withValues(alpha: 0.5)) : null,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '$day',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: isToday || groups != null ? FontWeight.w700 : FontWeight.w400,
                  color: selected ? scheme.onPrimary : (groups == null && !isToday ? scheme.onSurfaceVariant : null),
                ),
              ),
              const SizedBox(height: 2),
              SizedBox(
                height: 13,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final g in groups ?? const <AgendaGroup>[])
                        Icon(_statusIcon(g), size: 13, color: selected ? scheme.onPrimary : _statusColor(g).ink(context)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      if (groups == null) return Padding(padding: const EdgeInsets.all(1), child: box);
      final what = groups.map((g) => _legend.firstWhere((l) => _statusIcon(l.$1) == _statusIcon(g)).$2.toLowerCase());
      return Padding(
        padding: const EdgeInsets.all(1),
        child: Tooltip(message: selected ? 'Ver mês todo' : 'Dia $day: ${what.join(', ')}', child: box),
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
                    return day < 1 || day > days ? const SizedBox(height: 46) : cell(day);
                  }(),
                ),
            ],
          ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 14,
          runSpacing: 6,
          children: [
            for (final (g, label) in _legend)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(_statusIcon(g), size: 14, color: _statusColor(g).ink(context)),
                  const SizedBox(width: 5),
                  Text(label, style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                ],
              ),
          ],
        ),
      ],
    );
  }
}
