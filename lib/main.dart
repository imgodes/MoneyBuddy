import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'data/app_state.dart';
import 'screens/home_shell.dart';
import 'screens/onboarding_screen.dart';
import 'services/mac_migration.dart';
import 'services/update_service.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Intl.defaultLocale = 'pt_BR';
  await initializeDateFormatting('pt_BR');
  // Precisa rodar antes de carregar os dados (macOS: saída da sandbox).
  final migration = await migrateMacSandboxData();
  final state = AppState();
  await state.load();
  final updates = UpdateService();
  runApp(MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: state),
      ChangeNotifierProvider.value(value: updates),
    ],
    child: const MoneyBuddyApp(),
  ));
  if (migration == MigrationResult.failed) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _warnMigrationFailed());
  }
  // Verifica atualizações em segundo plano, sem atrasar a abertura.
  updates.init();
}

final _navigatorKey = GlobalKey<NavigatorState>();

void _warnMigrationFailed() {
  final ctx = _navigatorKey.currentContext;
  if (ctx == null) return;
  showDialog<void>(
    context: ctx,
    builder: (c) => AlertDialog(
      title: const Text('Dados da versão anterior'),
      content: const Text(
        'Não foi possível trazer os seus dados da versão anterior do MoneyBuddy. '
        'Eles continuam guardados no Mac.\n\n'
        'Feche e abra o app de novo. Se o macOS perguntar se o MoneyBuddy pode acessar '
        'dados de outros apps, clique em Permitir. Até lá, evite fazer lançamentos: '
        'quando a cópia funcionar, os dados antigos substituem os desta tela.',
      ),
      actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Entendi'))],
    ),
  );
}

class MoneyBuddyApp extends StatelessWidget {
  const MoneyBuddyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MoneyBuddy',
      navigatorKey: _navigatorKey,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: switch (context.select<AppState, String>((s) => s.data.settings.themeMode)) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      },
      locale: const Locale('pt', 'BR'),
      supportedLocales: const [Locale('pt', 'BR')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      // Quem abre o app sem nada seu começa pelo assistente; quem já usava vai direto ao Início.
      home: context.select<AppState, bool>((s) => s.onboarding) ? const OnboardingScreen() : const HomeShell(),
    );
  }
}
