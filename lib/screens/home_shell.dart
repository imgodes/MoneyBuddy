import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../logic/agenda.dart';
import '../services/update_service.dart';
import '../widgets/update_actions.dart';
import 'agenda_screen.dart';

import '../widgets/common.dart';
import 'dashboard_screen.dart';
import 'debts_screen.dart';
import 'entries_screen.dart';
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

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  late final _dests = <_Dest>[
    _Dest('Início', Icons.space_dashboard_outlined, Icons.space_dashboard, DashboardScreen(onNavigate: _go)),
    const _Dest('Agenda', Icons.event_note_outlined, Icons.event_note, AgendaScreen()),
    const _Dest('Lançamentos', Icons.swap_vert, Icons.swap_vert_circle, EntriesScreen()),
    _Dest('Dívidas', Icons.credit_score_outlined, Icons.credit_score, DebtsScreen(onNavigate: _go)),
    _Dest('Investimentos', Icons.trending_up_outlined, Icons.trending_up, InvestmentsScreen(onNavigate: _go)),
    _Dest('Futuro', Icons.auto_graph_outlined, Icons.auto_graph, ProjectionScreen(onNavigate: _go), showMonth: false),
    const _Dest('Planos', Icons.flag_outlined, Icons.flag, PlansScreen()),
  ];

  void _go(int i) => setState(() => _index = i);

  /// Tour de balões aberto: id da tela e passos.
  (String, List<TourStep>)? _tour;

  /// Abre o tour da tela atual na primeira visita (ou sempre, com [force] = "Como usar esta tela").
  void _maybeStartTour({bool force = false}) {
    if (!mounted || _tour != null || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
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
        content: Text('Pronto. Para ver de novo, use "Como usar esta tela" ou Configurações › Rever o tour.'),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    context.watch<AppState>();
    // Depois de desenhar a tela (os alvos dos balões precisam existir).
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeStartTour());
    final tour = _tour;
    return Stack(children: [
      _shell(context),
      if (tour != null)
        Positioned.fill(child: TourLayer(key: ValueKey(tour.$1), steps: tour.$2, onDone: (_) => _endTour(tour.$1))),
    ]);
  }

  Future<void> _openImport() async {
    final msg = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const ImportScreen()));
    if (!mounted || msg == null) return;
    setState(() => _index = 2);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  void _openSettings() =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsScreen()));

  void _newEntry() => showFormSheet(context, const QuickEntryForm());

  Widget _shell(BuildContext context) {
    final s = context.watch<AppState>();
    final width = MediaQuery.sizeOf(context).width;
    final d = _dests[_index];
    // Contadores do menu: contas atrasadas ou de hoje (Agenda) e lançamentos sem categoria no mês (Lançamentos).
    final badges = <int, (int, bool)>{
      1: (urgentBillCount(s.calc, DateTime.now()), true),
      2: (uncategorized(s.calc.month(s.selectedMonth)).length, false),
    };

    final pages = IndexedStack(index: _index, children: [for (final x in _dests) x.page]);

    if (width >= 900) {
      final (title, subtitle) = switch (_index) {
        0 => dashboardHeader(s.selectedMonth, DateTime.now()),
        1 => agendaHeader,
        2 => entriesHeader(s.selectedMonth),
        3 => debtsHeader,
        4 => investmentsHeader,
        5 => futureHeader,
        6 => plansHeader,
        _ => (d.label, null),
      };
      final t = Theme.of(context).textTheme;
      return Scaffold(
        body: Row(children: [
          _SideMenu(
            extended: width >= 1200,
            index: _index,
            dests: _dests,
            badges: badges,
            onSelect: _go,
            onNew: _newEntry,
            onImport: _openImport,
            onSettings: _openSettings,
          ),
          Expanded(
            child: Column(children: [
              const _UpdateBanner(),
              const _ExampleBanner(),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(title, style: t.headlineSmall?.copyWith(fontSize: 22)),
                      if (subtitle != null)
                        Text(subtitle, style: t.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                    ]),
                  ),
                  TextButton.icon(
                    onPressed: () => _maybeStartTour(force: true),
                    icon: const Icon(Icons.help_outline, size: 18),
                    label: const Text('Como usar esta tela'),
                  ),
                  if (d.showMonth) ...[const SizedBox(width: 8), const MonthSelector()],
                ]),
              ),
              Expanded(child: pages),
            ]),
          ),
        ]),
      );
    }

    Widget badged(int i, IconData icon) {
      final (n, urgent) = badges[i] ?? (0, false);
      if (n == 0) return Icon(icon);
      final scheme = Theme.of(context).colorScheme;
      return Badge(
        label: Text('$n'),
        backgroundColor: urgent ? scheme.error : scheme.surfaceContainerHighest,
        textColor: urgent ? scheme.onError : scheme.onSurfaceVariant,
        child: Icon(icon),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(d.label),
        actions: [
          IconButton(
            onPressed: () => _maybeStartTour(force: true),
            icon: const Icon(Icons.help_outline),
            tooltip: 'Como usar esta tela',
          ),
          IconButton(onPressed: _openImport, icon: const Icon(Icons.upload_file), tooltip: 'Importar fatura'),
          IconButton(onPressed: _openSettings, icon: const Icon(Icons.settings_outlined), tooltip: 'Configurações'),
        ],
      ),
      body: Column(children: [
        const _UpdateBanner(),
        const _ExampleBanner(),
        if (d.showMonth) const Center(child: MonthSelector()),
        Expanded(child: pages),
      ]),
      floatingActionButton: FloatingActionButton(
        onPressed: _newEntry,
        tooltip: 'Novo lançamento',
        child: const Icon(Icons.add),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: _go,
        labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
        destinations: [
          for (var i = 0; i < _dests.length; i++)
            NavigationDestination(
              icon: badged(i, _dests[i].icon),
              selectedIcon: badged(i, _dests[i].selectedIcon),
              label: _dests[i].label,
            ),
        ],
      ),
    );
  }
}

/// Menu lateral em grupos: "Novo lançamento" no topo, Importar fatura e Configurações no rodapé.
/// Estendido (a partir de 1200px) mostra os nomes; compacto mostra só os ícones, com dica.
class _SideMenu extends StatelessWidget {
  final bool extended;
  final int index;
  final List<_Dest> dests;
  final Map<int, (int, bool)> badges;
  final ValueChanged<int> onSelect;
  final VoidCallback onNew, onImport, onSettings;

  const _SideMenu({
    required this.extended,
    required this.index,
    required this.dests,
    required this.badges,
    required this.onSelect,
    required this.onNew,
    required this.onImport,
    required this.onSettings,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return Container(
      width: extended ? 248 : 80,
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(right: BorderSide(color: scheme.outlineVariant)),
      ),
      padding: EdgeInsets.symmetric(horizontal: extended ? 16 : 12, vertical: 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: extended ? 8 : 0),
          child: Row(mainAxisAlignment: extended ? MainAxisAlignment.start : MainAxisAlignment.center, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.asset('assets/icon/icon.png', width: 40, height: 40),
            ),
            if (extended) ...[
              const SizedBox(width: 12),
              Flexible(
                child: Text(
                  'MoneyBuddy',
                  overflow: TextOverflow.ellipsis,
                  style: t.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ]),
        ),
        const SizedBox(height: 20),
        if (extended)
          SizedBox(
            height: 48,
            child: FilledButton.icon(onPressed: onNew, icon: const Icon(Icons.add), label: const Text('Novo lançamento')),
          )
        else
          Center(
            child: IconButton.filled(
              onPressed: onNew,
              icon: const Icon(Icons.add),
              tooltip: 'Novo lançamento',
              style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
            ),
          ),
        const SizedBox(height: 8),
        Expanded(
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final (label, items) in _groups) ...[
                if (extended)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                    child: Text(label, style: t.labelMedium?.copyWith(color: scheme.onSurfaceVariant)),
                  )
                else
                  const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Divider(height: 1)),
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
        Divider(height: 1, color: scheme.outlineVariant.withValues(alpha: 0.6)),
        const SizedBox(height: 12),
        _MenuItem(extended: extended, icon: Icons.upload_file, label: 'Importar fatura', onTap: onImport),
        _MenuItem(extended: extended, icon: Icons.settings_outlined, label: 'Configurações', onTap: onSettings),
      ]),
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
    Widget item = Material(
      color: selected ? scheme.secondaryContainer : Colors.transparent,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 44,
          child: extended
              ? Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(children: [
                    Icon(icon, size: 22, color: fg),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        label,
                        style: TextStyle(color: fg, fontWeight: selected ? FontWeight.w600 : FontWeight.w500),
                      ),
                    ),
                    if (count > 0)
                      Container(
                        constraints: const BoxConstraints(minWidth: 20),
                        height: 20,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
                        child: Text(
                          '$count',
                          style: TextStyle(color: onBg, fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ),
                  ]),
                )
              : Center(
                  child: Badge(
                    isLabelVisible: count > 0,
                    label: Text('$count'),
                    backgroundColor: bg,
                    textColor: onBg,
                    child: Icon(icon, size: 22, color: fg),
                  ),
                ),
        ),
      ),
    );
    item = Semantics(selected: selected, button: true, label: extended ? null : label, child: item);
    if (!extended) {
      final hint = count > 0 ? '$label ($count)' : label;
      item = Tooltip(message: hint, child: item);
    }
    return Padding(padding: const EdgeInsets.symmetric(vertical: 1), child: item);
  }
}

/// Aviso do modo de exemplo: nada ali é da pessoa, e "Começar com meus dados" apaga tudo. Fechar esconde só
/// até reabrir o app.
class _ExampleBanner extends StatefulWidget {
  const _ExampleBanner();

  @override
  State<_ExampleBanner> createState() => _ExampleBannerState();
}

class _ExampleBannerState extends State<_ExampleBanner> {
  bool _hidden = false;

  @override
  Widget build(BuildContext context) {
    final on = context.select<AppState, bool>((s) => s.data.settings.exampleData);
    if (!on || _hidden) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final fg = scheme.onTertiaryContainer;
    return Semantics(
      liveRegion: true,
      child: Material(
        color: scheme.tertiaryContainer,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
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
            FilledButton.tonal(onPressed: () => leaveExample(context), child: const Text('Começar com meus dados')),
            IconButton(
              tooltip: 'Esconder aviso de dados de exemplo',
              icon: Icon(Icons.close, color: fg),
              onPressed: () => setState(() => _hidden = true),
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
