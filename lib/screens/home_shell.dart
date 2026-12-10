import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../services/update_service.dart';
import '../widgets/update_actions.dart';
import 'agenda_screen.dart';

import '../widgets/common.dart';
import 'dashboard_screen.dart';
import 'debts_screen.dart';
import 'entries_screen.dart';
import 'import_screen.dart';
import 'investments_screen.dart';
import 'plans_screen.dart';
import 'projection_screen.dart';
import 'settings_screen.dart';

class _Dest {
  final String label;
  final IconData icon, selectedIcon;
  final Widget page;
  final bool showMonth;
  const _Dest(this.label, this.icon, this.selectedIcon, this.page, {this.showMonth = true});
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  late final _dests = <_Dest>[
    _Dest('Resumo', Icons.space_dashboard_outlined, Icons.space_dashboard, DashboardScreen(onNavigate: _go)),
    const _Dest('Vencimentos', Icons.event_note_outlined, Icons.event_note, AgendaScreen()),
    const _Dest('Lançamentos', Icons.swap_vert, Icons.swap_vert_circle, EntriesScreen()),
    const _Dest('Dívidas', Icons.credit_score_outlined, Icons.credit_score, DebtsScreen()),
    const _Dest('Investimentos', Icons.trending_up_outlined, Icons.trending_up, InvestmentsScreen()),
    const _Dest('Planos', Icons.flag_outlined, Icons.flag, PlansScreen()),
    const _Dest('Futuro', Icons.auto_graph_outlined, Icons.auto_graph, ProjectionScreen(), showMonth: false),
  ];

  void _go(int i) => setState(() => _index = i);

  Future<void> _openImport() async {
    final n = await Navigator.of(context).push<int>(MaterialPageRoute(builder: (_) => const ImportScreen()));
    if (!mounted || n == null || n == 0) return;
    setState(() => _index = 2);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('$n lançamento(s) importado(s) em "Sem categoria". Toque em cada um para categorizar.'),
    ));
  }

  void _openSettings() =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsScreen()));

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final d = _dests[_index];

    final settingsButton =
        IconButton(onPressed: _openSettings, icon: const Icon(Icons.settings_outlined), tooltip: 'Configurações');
    final importButton = Padding(
      padding: const EdgeInsets.only(right: 4),
      child: TextButton.icon(onPressed: _openImport, icon: const Icon(Icons.upload_file), label: const Text('Importar fatura')),
    );

    final body = Column(children: [
      const _UpdateBanner(),
      if (d.showMonth) const Center(child: MonthSelector()),
      Expanded(child: IndexedStack(index: _index, children: [for (final x in _dests) x.page])),
    ]);

    if (wide) {
      return Scaffold(
        body: Row(children: [
          NavigationRail(
            extended: MediaQuery.sizeOf(context).width >= 1200,
            selectedIndex: _index,
            onDestinationSelected: _go,
            leading: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(9),
                  child: Image.asset('assets/icon/icon.png', width: 40, height: 40),
                ),
                if (MediaQuery.sizeOf(context).width >= 1200) ...[
                  const SizedBox(width: 8),
                  Text('MoneyBuddy', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                ],
              ]),
            ),
            destinations: [
              for (final x in _dests)
                NavigationRailDestination(icon: Icon(x.icon), selectedIcon: Icon(x.selectedIcon), label: Text(x.label)),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(
            child: Scaffold(
              appBar: AppBar(title: Text(d.label), titleSpacing: 24, automaticallyImplyLeading: false, actions: [importButton, settingsButton]),
              body: body,
            ),
          ),
        ]),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(d.label),
        actions: [
          IconButton(onPressed: _openImport, icon: const Icon(Icons.upload_file), tooltip: 'Importar fatura'),
          settingsButton,
        ],
      ),
      body: body,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: _go,
        labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
        destinations: [
          for (final x in _dests) NavigationDestination(icon: Icon(x.icon), selectedIcon: Icon(x.selectedIcon), label: x.label),
        ],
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
