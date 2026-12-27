import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../logic/agenda.dart';
import '../models/models.dart';
import '../services/update_service.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/update_actions.dart';
import 'agenda_screen.dart';
import 'dashboard_screen.dart';
import 'debts_screen.dart';
import 'entries_screen.dart';
import 'expense_form.dart';
import 'quick_entry.dart';
import 'import_screen.dart';
import 'investments_screen.dart';
import 'onboarding_screen.dart' show leaveExample;
import 'plans_screen.dart';
import 'projection_screen.dart';
import 'settings_screen.dart';
import 'tour.dart';

class _Dest {
  final String label;
  final IconData icon, selectedIcon;
  final Widget page;
  final bool showMonth;
  const _Dest(this.label, this.icon, this.selectedIcon, this.page, {this.showMonth = true});
}

/// Grupos do menu lateral, com os índices de [_HomeShellState._dests].
const _groups = <(String, List<int>)>[
  ('Dia a dia', [0, 1, 2]),
  ('Patrimônio', [3, 4]),
  ('Planejamento', [5, 6]),
];

/// "Importar dados" fica depois das telas do menu: não tem mês nem tour.
const _importIndex = 7;

/// Quantas telas têm lugar próprio na barra de baixo (janela estreita); as outras ficam em "Mais".
const _barCount = 3;

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  /// A importação só é criada quando aberta; enquanto não termina, trocar de tela não perde a revisão.
  bool _importing = false;

  /// Aviso de dados de exemplo fechado (a marca permanente continua).
  bool _exampleNoticeHidden = false;

  late final _dests = <_Dest>[
    _Dest('Início', Icons.home_outlined, Icons.home, DashboardScreen(onNavigate: _go)),
    const _Dest('Agenda', Icons.calendar_today_outlined, Icons.calendar_today, AgendaScreen()),
    const _Dest('Lançamentos', Icons.swap_vert, Icons.swap_vert, EntriesScreen()),
    _Dest('Dívidas', Icons.account_balance_outlined, Icons.account_balance, DebtsScreen(onNavigate: _go)),
    _Dest('Investimentos', Icons.trending_up, Icons.trending_up, InvestmentsScreen(onNavigate: _go)),
    _Dest('Futuro', Icons.show_chart, Icons.show_chart, ProjectionScreen(onNavigate: _go), showMonth: false),
    const _Dest('Planos', Icons.flag_outlined, Icons.flag, PlansScreen()),
  ];

  void _go(int i) => setState(() => _index = i);

  /// Tour de balões aberto: id da tela e passos.
  (String, List<TourStep>)? _tour;

  /// Abre o tour da tela atual na primeira visita (ou sempre, com [force] = "Como usar esta tela").
  void _maybeStartTour({bool force = false}) {
    if (!mounted || _tour != null || _index >= tours.length || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
    final settings = context.read<AppState>().data.settings;
    final (id, all) = tours[_index];
    if (!force && (settings.tipsOff || settings.toursSeen.contains(id))) return;
    final steps = all.where((st) => st.target.currentContext != null).toList();
    if (steps.isEmpty) {
      if (force) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Cadastre algo nesta tela para ver como ela funciona.')));
      }
      return;
    }
    setState(() => _tour = (id, steps));
  }

  void _endTour(String id) {
    final s = context.read<AppState>();
    final first = s.data.settings.toursSeen.isEmpty;
    s.markTourSeen(id);
    setState(() => _tour = null);
    if (first) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Pronto. Para ver de novo, use "Como usar esta tela", no alto de cada tela.'),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    context.watch<AppState>();
    // Depois de desenhar a tela (os alvos dos balões precisam existir).
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeStartTour());
    final tour = _tour;
    return ImportScope(
      open: _openImport,
      child: Stack(children: [
        _shell(context),
        if (tour != null)
          Positioned.fill(child: TourLayer(key: ValueKey(tour.$1), steps: tour.$2, onDone: (_) => _endTour(tour.$1))),
      ]),
    );
  }

  void _openImport() => setState(() {
    _importing = true;
    _index = _importIndex;
  });

  /// Fim da importação: com mensagem, algo entrou e os Lançamentos mostram; sem mensagem, foi cancelada.
  void _closeImport(String? message) {
    setState(() {
      _importing = false;
      _index = message == null ? 0 : 2;
    });
    if (message != null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  void _openSettings() =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsScreen()));

  Widget _shell(BuildContext context) {
    final s = context.watch<AppState>();
    final width = MediaQuery.sizeOf(context).width;
    final importing = _index == _importIndex;
    final example = s.data.settings.exampleData;
    // Contadores do menu: contas atrasadas ou de hoje (Agenda) e lançamentos sem categoria no mês (Lançamentos).
    final badges = <int, (int, bool)>{
      1: (urgentBillCount(s.calc, DateTime.now()), true),
      2: (uncategorized(s.calc.month(s.selectedMonth)).length, false),
    };

    final pages = IndexedStack(index: _index, children: [
      for (final x in _dests) x.page,
      if (_importing) ImportScreen(onClose: _closeImport),
    ]);
    final showMonth = !importing && _dests[_index].showMonth;
    final notice = example && !_exampleNoticeHidden
        ? _ExampleBanner(onHide: () => setState(() => _exampleNoticeHidden = true))
        : null;

    if (width >= 900) {
      final (title, subtitle) = switch (_index) {
        0 => dashboardHeader(s.selectedMonth, DateTime.now()),
        1 => agendaHeader,
        2 => entriesHeader(s.selectedMonth),
        3 => debtsHeader,
        4 => investmentsHeader,
        5 => futureHeader,
        6 => plansHeader,
        _ => importHeader,
      };
      final t = Theme.of(context).textTheme;
      final scheme = Theme.of(context).colorScheme;
      final helpText = importing ? 'Como funciona' : 'Como usar esta tela';
      void help() => importing ? showImportHelp(context) : _maybeStartTour(force: true);
      return Scaffold(
        body: Row(children: [
          _SideMenu(
            extended: width >= 1200,
            index: _index,
            dests: _dests,
            badges: badges,
            example: example,
            onSelect: _go,
            onImport: _openImport,
            onSettings: _openSettings,
          ),
          Expanded(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: Theme.of(context).brightness == Brightness.light
                    ? const LinearGradient(
                        begin: Alignment.topRight,
                        end: Alignment(0.2, 0.2),
                        colors: [Color(0xFFE4F0EB), Color(0xFFF1F5F3)],
                      )
                    : null,
              ),
              child: Column(children: [
                const _UpdateBanner(),
                ?notice,
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 18, 24, 12),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(
                          title,
                          style: t.headlineSmall?.copyWith(fontSize: 26, fontWeight: FontWeight.w700, letterSpacing: -0.5),
                        ),
                        if (subtitle != null)
                          Text(subtitle, style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
                      ]),
                    ),
                    if (width >= 1100)
                      TextButton.icon(
                        onPressed: help,
                        style: TextButton.styleFrom(foregroundColor: scheme.onSurfaceVariant),
                        icon: const Icon(Icons.help_outline, size: 18),
                        label: Text(helpText),
                      )
                    else
                      IconButton(onPressed: help, icon: const Icon(Icons.help_outline), tooltip: helpText),
                    if (showMonth) ...[const SizedBox(width: 12), const MonthSelector()],
                  ]),
                ),
                Expanded(child: pages),
              ]),
            ),
          ),
        ]),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(importing ? importHeader.$1 : _dests[_index].label),
        actions: [
          IconButton(
            onPressed: importing ? () => showImportHelp(context) : () => _maybeStartTour(force: true),
            icon: const Icon(Icons.help_outline),
            tooltip: importing ? 'Como funciona' : 'Como usar esta tela',
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(children: [
        const _UpdateBanner(),
        if (notice != null) notice else if (example) const _ExampleMark.strip(),
        if (showMonth) const Padding(padding: EdgeInsets.only(bottom: 4), child: Center(child: MonthSelector())),
        Expanded(child: pages),
      ]),
      floatingActionButton: importing
          ? null
          : NewMenu(
              builder: (context, open) => FloatingActionButton(
                onPressed: open,
                tooltip: 'Novo',
                child: const Icon(Icons.add),
              ),
            ),
      bottomNavigationBar: _bottomBar(context, badges),
    );
  }

  Widget _bottomBar(BuildContext context, Map<int, (int, bool)> badges) {
    final scheme = Theme.of(context).colorScheme;
    Widget badged(int i, IconData icon) {
      final (n, urgent) = badges[i] ?? (0, false);
      return Badge(
        isLabelVisible: n > 0,
        label: Text('$n'),
        backgroundColor: urgent ? scheme.error : scheme.surfaceContainerHighest,
        textColor: urgent ? scheme.onError : scheme.onSurfaceVariant,
        child: Icon(icon),
      );
    }

    return NavigationBar(
      selectedIndex: _index < _barCount ? _index : _barCount,
      onDestinationSelected: (i) => i < _barCount ? _go(i) : _openMore(context),
      destinations: [
        for (var i = 0; i < _barCount; i++)
          NavigationDestination(
            icon: badged(i, _dests[i].icon),
            selectedIcon: badged(i, _dests[i].selectedIcon),
            label: _dests[i].label,
          ),
        const NavigationDestination(icon: Icon(Icons.menu), label: 'Mais'),
      ],
    );
  }

  /// "Mais", na janela estreita: as telas que não cabem na barra, importar e configurações.
  Future<void> _openMore(BuildContext context) async {
    final go = await showModalBottomSheet<VoidCallback>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (var i = _barCount; i < _dests.length; i++)
              ListTile(
                leading: Icon(_dests[i].icon),
                title: Text(_dests[i].label),
                selected: _index == i,
                onTap: () => Navigator.pop(c, () => _go(i)),
              ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.file_upload_outlined),
              title: const Text('Importar dados'),
              subtitle: const Text('Faturas de cartão e extratos da conta'),
              selected: _index == _importIndex,
              onTap: () => Navigator.pop(c, _openImport),
            ),
            ListTile(
              leading: const Icon(Icons.tune),
              title: const Text('Configurações'),
              onTap: () => Navigator.pop(c, _openSettings),
            ),
          ]),
        ),
      ),
    );
    go?.call();
  }
}

/// Menu do botão "Novo": gasto e receita abrem a captura rápida; o resto, o formulário de cada coisa.
class NewMenu extends StatelessWidget {
  final Widget Function(BuildContext context, VoidCallback open) builder;
  const NewMenu({super.key, required this.builder});

  static final _items = <(IconData, Color, String, String, Widget Function())>[
    (Icons.north_east, expenseColor, 'Gasto', 'Compra à vista ou parcelada', () => const QuickEntryForm()),
    (Icons.south_west, incomeColor, 'Receita', 'Dinheiro que entrou', () => const QuickEntryForm(income: true)),
    (Icons.home_outlined, brandColor, 'Conta fixa', 'Aluguel, energia, assinatura',
        () => const ExpenseForm(initialGroup: ExpenseGroup.fixed)),
    (Icons.account_balance_outlined, debtColor, 'Dívida', 'Empréstimo ou financiamento', () => const DebtForm()),
    (Icons.trending_up, investColor, 'Investimento', 'Aplicação ou caixinha', () => const InvestmentForm()),
    (Icons.flag_outlined, planColor, 'Plano de compra', 'Algo que você quer comprar', () => const PlanForm()),
  ];

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return MenuAnchor(
      alignmentOffset: const Offset(0, 6),
      style: MenuStyle(
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 6)),
      ),
      menuChildren: [
        for (final (icon, color, label, hint, form) in _items)
          MenuItemButton(
            onPressed: () => showFormSheet(context, form()),
            style: MenuItemButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8)),
            leadingIcon: IconBadge(icon, color: color, size: 32),
            child: Padding(
              padding: const EdgeInsets.only(left: 4, right: 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(label, style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                Text(hint, style: t.bodySmall?.copyWith(color: muted)),
              ]),
            ),
          ),
      ],
      builder: (context, menu, _) => builder(context, () => menu.isOpen ? menu.close() : menu.open()),
    );
  }
}

/// Menu lateral em grupos: "Novo" no topo, Importar dados e Configurações no rodapé.
/// Estendido (a partir de 1200px), o nome fica ao lado do ícone; compacto, embaixo dele.
class _SideMenu extends StatelessWidget {
  final bool extended;
  final int index;
  final List<_Dest> dests;
  final Map<int, (int, bool)> badges;
  final bool example;
  final ValueChanged<int> onSelect;
  final VoidCallback onImport, onSettings;

  const _SideMenu({
    required this.extended,
    required this.index,
    required this.dests,
    required this.badges,
    required this.example,
    required this.onSelect,
    required this.onImport,
    required this.onSettings,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final light = Theme.of(context).brightness == Brightness.light;
    final roomy = MediaQuery.sizeOf(context).height >= 720;
    return Container(
      width: extended ? 240 : 108,
      decoration: BoxDecoration(
        color: light ? const Color(0xFFFBFDFC) : scheme.surface,
        border: Border(right: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.7))),
      ),
      padding: EdgeInsets.symmetric(horizontal: extended ? 14 : 8, vertical: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: extended ? 6 : 0),
          child: Row(mainAxisAlignment: extended ? MainAxisAlignment.start : MainAxisAlignment.center, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.asset('assets/icon/icon.png', width: 38, height: 38),
            ),
            if (extended) ...[
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  'MoneyBuddy',
                  overflow: TextOverflow.ellipsis,
                  style: t.titleLarge?.copyWith(fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -0.4),
                ),
              ),
            ],
          ]),
        ),
        const SizedBox(height: 16),
        NewMenu(builder: (context, open) => _NewButton(extended: extended, onPressed: open)),
        const SizedBox(height: 4),
        Expanded(
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final (label, items) in _groups) ...[
                if (extended)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 14, 12, 6),
                    child: Text(
                      label.toUpperCase(),
                      semanticsLabel: label,
                      style: t.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 1.3,
                      ),
                    ),
                  )
                else
                  const Padding(padding: EdgeInsets.symmetric(vertical: 5), child: Divider(height: 1)),
                for (final i in items)
                  _MenuItem(
                    extended: extended,
                    icon: index == i ? dests[i].selectedIcon : dests[i].icon,
                    label: dests[i].label,
                    selected: index == i,
                    badge: badges[i],
                    onTap: () => onSelect(i),
                  ),
              ],
            ]),
          ),
        ),
        if (example)
          _ExampleMark(extended: extended)
        else if (extended && roomy)
          const _LocalDataNote(),
        const SizedBox(height: 10),
        Divider(height: 1, color: scheme.outlineVariant.withValues(alpha: 0.6)),
        const SizedBox(height: 8),
        _MenuItem(
          extended: extended,
          icon: Icons.file_upload_outlined,
          label: extended ? 'Importar dados' : 'Importar',
          selected: index == _importIndex,
          onTap: onImport,
        ),
        _MenuItem(extended: extended, icon: Icons.tune, label: 'Configurações', onTap: onSettings),
      ]),
    );
  }
}

class _NewButton extends StatelessWidget {
  final bool extended;
  final VoidCallback onPressed;
  const _NewButton({required this.extended, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    const white = Colors.white;
    const label = Text('Novo', style: TextStyle(color: white, fontSize: 15, fontWeight: FontWeight.w600));
    return Semantics(
      button: true,
      child: Material(
        color: Colors.transparent,
        elevation: 3,
        shadowColor: const Color(0x661B4A3D),
        borderRadius: BorderRadius.circular(13),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: const BoxDecoration(gradient: heroGradient),
          child: InkWell(
            onTap: onPressed,
            child: SizedBox(
              height: extended ? 46 : 52,
              child: extended
                  ? const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 14),
                      child: Row(children: [
                        Icon(Icons.add, color: white, size: 20),
                        SizedBox(width: 10),
                        Expanded(child: label),
                        Icon(Icons.expand_more, color: white, size: 20),
                      ]),
                    )
                  : const Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(Icons.add, color: white, size: 20),
                      label,
                    ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _MenuItem extends StatelessWidget {
  final bool extended;
  final IconData icon;
  final String label;
  final bool selected;
  final (int, bool)? badge;
  final VoidCallback onTap;

  const _MenuItem({
    required this.extended,
    required this.icon,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.badge,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = selected ? scheme.onSecondaryContainer : scheme.onSurface;
    final (count, urgent) = badge ?? (0, false);
    final bg = urgent ? scheme.error : scheme.surfaceContainerHighest;
    final onBg = urgent ? scheme.onError : scheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Semantics(
        selected: selected,
        button: true,
        child: Material(
          color: selected ? scheme.secondaryContainer : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: extended
                ? SizedBox(
                    height: 42,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(children: [
                        Icon(icon, size: 20, color: fg),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            label,
                            style: TextStyle(color: fg, fontWeight: selected ? FontWeight.w700 : FontWeight.w500),
                          ),
                        ),
                        if (count > 0)
                          Container(
                            constraints: const BoxConstraints(minWidth: 22),
                            height: 22,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(11)),
                            child: Text(
                              '$count',
                              style: TextStyle(color: onBg, fontSize: 12, fontWeight: FontWeight.w600),
                            ),
                          ),
                      ]),
                    ),
                  )
                : Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                    child: Column(children: [
                      Badge(
                        isLabelVisible: count > 0,
                        label: Text('$count'),
                        backgroundColor: bg,
                        textColor: onBg,
                        child: Icon(icon, size: 20, color: fg),
                      ),
                      const SizedBox(height: 3),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          label,
                          maxLines: 1,
                          style: TextStyle(
                            color: fg,
                            fontSize: 12,
                            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                      ),
                    ]),
                  ),
          ),
        ),
      ),
    );
  }
}

/// "Dados só aqui": o app não envia nada para a nuvem.
class _LocalDataNote extends StatelessWidget {
  const _LocalDataNote();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.verified_user_outlined, size: 16, color: scheme.primary),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Dados só aqui', style: t.bodySmall?.copyWith(fontWeight: FontWeight.w700)),
            Text('Nada é enviado para a nuvem.', style: t.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
          ]),
        ),
      ]),
    );
  }
}

/// Marca permanente do modo de exemplo: fica no menu (ou numa faixa fina, na janela estreita) mesmo depois
/// de fechar o aviso. Tocar oferece começar com os próprios dados.
class _ExampleMark extends StatelessWidget {
  final bool extended;
  final bool strip;
  const _ExampleMark({required this.extended}) : strip = false;
  const _ExampleMark.strip() : extended = true, strip = true;

  @override
  Widget build(BuildContext context) {
    final fg = debtColor.ink(context);
    final t = Theme.of(context).textTheme;
    const icon = Icons.science_outlined;
    final title = Text(
      extended ? 'Dados de exemplo' : 'Exemplo',
      style: t.bodySmall?.copyWith(color: fg, fontWeight: FontWeight.w700),
    );
    final link = Text(
      'Começar com meus dados',
      style: t.labelSmall?.copyWith(color: fg, decoration: TextDecoration.underline, decorationColor: fg),
    );
    return Tooltip(
      message: 'Tudo aqui é fictício. Começar com meus dados',
      child: Material(
        color: debtColor.soft(context),
        borderRadius: strip ? null : BorderRadius.circular(12),
        clipBehavior: strip ? Clip.none : Clip.antiAlias,
        child: InkWell(
          onTap: () => leaveExample(context),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: extended ? 12 : 4, vertical: strip ? 6 : 10),
            child: strip
                ? Row(children: [
                    Icon(icon, size: 16, color: fg),
                    const SizedBox(width: 8),
                    Expanded(child: title),
                    link,
                  ])
                : extended
                ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(icon, size: 16, color: fg),
                    const SizedBox(width: 10),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [title, link])),
                  ])
                : Column(children: [Icon(icon, size: 18, color: fg), const SizedBox(height: 2), title]),
          ),
        ),
      ),
    );
  }
}

/// Aviso do modo de exemplo: nada ali é da pessoa, e "Começar com meus dados" apaga tudo. Fechar esconde só
/// até reabrir o app; a marca [_ExampleMark] continua.
class _ExampleBanner extends StatelessWidget {
  final VoidCallback onHide;
  const _ExampleBanner({required this.onHide});

  @override
  Widget build(BuildContext context) {
    final fg = debtColor.ink(context);
    return Semantics(
      liveRegion: true,
      child: Material(
        color: debtColor.soft(context),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Row(children: [
            Icon(Icons.science_outlined, color: fg),
            const SizedBox(width: 12),
            Expanded(
              child: Text.rich(
                const TextSpan(children: [
                  TextSpan(text: 'Você está explorando com dados de exemplo. ', style: TextStyle(fontWeight: FontWeight.w600)),
                  TextSpan(text: 'Nada aqui é seu. Ao começar com os seus dados, tudo isto é apagado.'),
                ]),
                style: TextStyle(color: fg),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              style: OutlinedButton.styleFrom(foregroundColor: fg, side: BorderSide(color: fg)),
              onPressed: () => leaveExample(context),
              child: const Text('Começar com meus dados'),
            ),
            IconButton(
              tooltip: 'Esconder aviso de dados de exemplo',
              icon: Icon(Icons.close, color: fg),
              onPressed: onHide,
            ),
          ]),
        ),
      ),
    );
  }
}

class _UpdateBanner extends StatelessWidget {
  const _UpdateBanner();

  @override
  Widget build(BuildContext context) {
    final u = context.watch<UpdateService>();
    if (!u.showBanner) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final failed = u.phase == InstallPhase.failed;
    final fg = failed ? scheme.onErrorContainer : scheme.onPrimaryContainer;
    final children = <Widget>[
      Icon(failed ? Icons.error_outline : Icons.system_update_alt, color: fg),
      const SizedBox(width: 12),
    ];
    if (u.installing) {
      children.addAll([
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Text(installPhaseText(u), style: TextStyle(color: fg)),
            const SizedBox(height: 6),
            LinearProgressIndicator(value: u.phase == InstallPhase.downloading ? u.progress : null),
          ]),
        ),
        const SizedBox(width: 12),
      ]);
    } else if (failed) {
      children.addAll([
        Expanded(child: Text(installPhaseText(u), style: TextStyle(color: fg))),
        TextButton(onPressed: u.openDownload, child: const Text('Baixar manualmente')),
        FilledButton(onPressed: () => startSelfUpdate(context), child: const Text('Tentar de novo')),
      ]);
    } else {
      children.addAll([
        Expanded(
          child: Text(
            'Nova versão ${u.latest!.version} disponível (você tem a ${u.currentVersion}).'
            '${!u.canSelfUpdate && u.selfUpdate.reason != null && u.os == 'macos' ? ' ${u.selfUpdate.reason}' : ''}',
            style: TextStyle(color: fg),
          ),
        ),
        TextButton(onPressed: u.openReleasePage, child: const Text('Novidades')),
        if (u.canSelfUpdate)
          FilledButton(onPressed: () => startSelfUpdate(context), child: const Text('Atualizar agora'))
        else
          FilledButton(onPressed: u.openDownload, child: const Text('Baixar')),
        IconButton(onPressed: u.dismiss, icon: const Icon(Icons.close), tooltip: 'Lembrar depois'),
      ]);
    }
    return Material(
      color: failed ? scheme.errorContainer : scheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Row(children: children),
      ),
    );
  }
}
