import 'dart:convert';
import 'dart:io';

import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_buddy/data/app_state.dart';
import 'package:money_buddy/data/backup.dart';
import 'package:money_buddy/models/models.dart';
import 'package:money_buddy/screens/settings_screen.dart';
import 'package:money_buddy/services/update_service.dart';
import 'package:money_buddy/utils/month.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Seletor de arquivos do sistema de mentira: devolve os caminhos combinados.
class _FakeSelector extends FileSelectorPlatform {
  String? open, save, suggested;

  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async => open == null ? null : XFile(open!);

  @override
  Future<FileSaveLocation?> getSaveLocation({
    List<XTypeGroup>? acceptedTypeGroups,
    SaveDialogOptions options = const SaveDialogOptions(),
  }) async {
    suggested = options.suggestedName;
    return save == null ? null : FileSaveLocation(save!);
  }
}

void main() {
  late Directory dir;
  late _FakeSelector selector;

  setUpAll(() async {
    Intl.defaultLocale = 'pt_BR';
    await initializeDateFormatting('pt_BR');
  });

  setUp(() {
    dir = Directory.systemTemp.createTempSync('moneybuddy_backup_test');
    selector = _FakeSelector();
    FileSelectorPlatform.instance = selector;
  });

  tearDown(() => dir.deleteSync(recursive: true));

  Income income(String name) => Income(id: name, description: name, amount: 1000, startMonth: YearMonth.now());

  Future<AppState> state(List<Income> incomes) async {
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    await s.load();
    s.finishOnboarding();
    s.data = AppData(incomes: incomes);
    return s;
  }

  test('lê um backup do app, com data e o que ele tem', () async {
    final s = await state([income('Salário')]);
    final when = DateTime(2026, 12, 20, 9, 5);
    final b = Backup.parse(s.exportJson(at: when));
    expect(b.date, when);
    expect(b.contents, contains('1 receita'));
    expect(s.data.settings.lastBackup, isNull); // exportar não mexe nos dados
  });

  test('recusa o que não é backup, com motivo legível', () async {
    final s = await state([]);
    final newer = (jsonDecode(s.exportJson()) as Map<String, dynamic>)..['version'] = AppData.schemaVersion + 1;
    for (final (raw, reason) in [
      ('  ', 'Está vazio'),
      ('{"categories": [', 'incompleto'),
      ('{"nome": "outro arquivo"}', 'não é um backup'),
      ('[1, 2]', 'não é um backup'),
      ('{"categories": [], "expenses": [{"id": 1}]}', 'danificado'),
      (jsonEncode(newer), 'versão mais nova'),
    ]) {
      expect(
        () => Backup.parse(raw),
        throwsA(isA<FormatException>().having((e) => e.message, 'mensagem', contains(reason))),
        reason: raw,
      );
    }
  });

  test('restaurar pode ser desfeito', () async {
    final s = await state([income('Atual')]);
    final other = await state([income('Do backup')]);
    final undo = s.importJson(other.exportJson());
    expect(s.data.incomes.single.description, 'Do backup');
    expect(undo(), isTrue);
    expect(s.data.incomes.single.description, 'Atual');
  });

  Future<void> open(WidgetTester tester, AppState s) async {
    tester.view.physicalSize = const Size(1300, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: s),
          ChangeNotifierProvider(create: (_) => UpdateService()),
        ],
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  testWidgets('salva em arquivo e restaura dele, com cópia dos dados atuais antes', (tester) async {
    final s = await state([income('Salário')]);
    await open(tester, s);

    // Cancelar o seletor não conta como backup feito.
    await tap(tester, 'Salvar backup');
    expect(s.data.settings.lastBackup, isNull);

    selector.save = '${dir.path}/meu.json';
    await tap(tester, 'Salvar backup');
    expect(selector.suggested, matches(r'^moneybuddy-backup-\d{4}-\d{2}-\d{2}\.json$'));
    expect(Backup.parse(File(selector.save!).readAsStringSync()).data.incomes.single.description, 'Salário');
    expect(s.data.settings.lastBackup, isNotNull);

    // Depois do backup, os dados mudam; restaurar mostra o que vem e guarda uma cópia do que sai.
    s.data.incomes.single.description = 'Mudou';
    selector.open = selector.save;
    selector.save = '${dir.path}/antes.json';
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tap(tester, 'Restaurar backup');
    await tap(tester, 'Escolher arquivo');
    expect(find.text('Conferir antes de restaurar'), findsOneWidget);
    expect(find.text('1 receita'), findsOneWidget);
    expect(s.data.incomes.single.description, 'Mudou'); // ainda não trocou nada
    await tap(tester, 'Restaurar');
    expect(s.data.incomes.single.description, 'Salário');
    expect(Backup.parse(File('${dir.path}/antes.json').readAsStringSync()).data.incomes.single.description, 'Mudou');

    await tap(tester, 'Desfazer');
    expect(s.data.incomes.single.description, 'Mudou');
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('texto colado com erro continua no campo e nada é trocado', (tester) async {
    final s = await state([income('Salário')]);
    await open(tester, s);
    await tap(tester, 'Restaurar backup');
    await tap(tester, 'Colar o texto de um backup');
    final field = find.widgetWithText(TextField, 'Texto do backup');
    await tester.enterText(field, 'isto não é um backup');
    await tap(tester, 'Conferir texto');
    expect(find.textContaining('não é um backup do MoneyBuddy'), findsOneWidget);
    expect(find.text('isto não é um backup'), findsOneWidget);
    expect(s.data.incomes.single.description, 'Salário');
    expect(tester.takeException(), isNull);
  });
}
