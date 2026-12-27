import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ChangeNotifier, debugPrint;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../logic/billing.dart';
import '../logic/finance.dart';
import '../logic/plans.dart';
import '../logic/scenario.dart';
import '../models/models.dart';
import '../utils/month.dart';
import 'demo_data.dart';

const _storageKey = 'money_buddy_data_v1';
const _uuid = Uuid();

String newId() => _uuid.v4();

const categoryPalette = <int>[
  0xFF5C6BC0,
  0xFF26A69A,
  0xFFEF5350,
  0xFFFFA726,
  0xFFAB47BC,
  0xFF42A5F5,
  0xFF66BB6A,
  0xFFEC407A,
  0xFF8D6E63,
  0xFF78909C,
  0xFFD4E157,
  0xFF29B6F6,
];

/// Estado global do app: dados, mês selecionado e persistência local.
class AppState extends ChangeNotifier {
  AppData data = AppData();
  YearMonth selectedMonth = YearMonth.now();
  bool loaded = false;

  /// Mostra o assistente inicial: decidido ao abrir (não some enquanto a pessoa preenche).
  bool onboarding = false;

  SharedPreferences? _prefs;
  Timer? _saveTimer;
  FinanceCalculator? _calc;

  FinanceCalculator get calc => _calc ??= FinanceCalculator(data);

  /// Ajustes do simulador "e se...?" (só em memória, não alteram nem salvam os dados).
  final List<Adjustment> scenario = [];

  void upsertAdjustment(Adjustment a) {
    final i = scenario.indexWhere((x) => x.id == a.id);
    i >= 0 ? scenario[i] = a : scenario.add(a);
    notifyListeners();
  }

  void removeAdjustment(Adjustment a) {
    scenario.removeWhere((x) => x.id == a.id);
    notifyListeners();
  }

  void toggleAdjustment(Adjustment a, bool on) {
    a.enabled = on;
    notifyListeners();
  }

  void clearScenario() {
    scenario.clear();
    notifyListeners();
  }

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    final raw = _prefs!.getString(_storageKey);
    if (raw != null) {
      try {
        data = AppData.fromJson(jsonDecode(raw));
      } catch (e) {
        debugPrint('Falha ao ler dados salvos: $e');
        data = _seed();
      }
    } else {
      data = _seed();
    }
    if (data.plans.isNotEmpty) _ensurePlanCategory();
    onboarding = _needsOnboarding();
    loaded = true;
    _changed(save: raw == null);
  }

  /// Só quem ainda não tem nada seu no app vê o assistente: quem já usava vê só os Primeiros passos.
  bool _needsOnboarding() =>
      !data.settings.onboardingDone &&
      data.incomes.isEmpty &&
      data.expenses.isEmpty &&
      data.cards.isEmpty &&
      data.debts.isEmpty &&
      data.investments.isEmpty &&
      data.plans.isEmpty &&
      data.openingBalances.isEmpty;

  /// "Explorar com dados de exemplo": troca tudo pelos dados fictícios. Sair é [resetAll], que volta ao assistente.
  void startExample() {
    data = demoData()..settings.exampleData = true;
    onboarding = false;
    selectedMonth = YearMonth.now();
    scenario.clear();
    if (data.plans.isNotEmpty) _ensurePlanCategory();
    _changed();
  }

  /// Fecha o assistente ("Ir para o Início" ou "Fazer depois"), mantendo o que já foi preenchido.
  void finishOnboarding() {
    onboarding = false;
    data.settings.onboardingDone = true;
    _changed();
  }

  AppData _seed() {
    var i = 0;
    Category c(String name, ExpenseGroup g) =>
        Category(id: newId(), name: name, group: g, color: categoryPalette[i++ % categoryPalette.length]);
    return AppData(
      categories: [
        c('Moradia', ExpenseGroup.fixed),
        c('Contas da casa', ExpenseGroup.fixed),
        c('Saúde', ExpenseGroup.fixed),
        c('Educação', ExpenseGroup.fixed),
        c('Assinaturas', ExpenseGroup.fixed),
        c('Transporte', ExpenseGroup.fixed),
        c('Mercado', ExpenseGroup.variable),
        c('Restaurantes e delivery', ExpenseGroup.variable),
        c('Lazer', ExpenseGroup.variable),
        c('Compras', ExpenseGroup.variable),
        c('Combustível e apps', ExpenseGroup.variable),
        c('Outros', ExpenseGroup.variable),
      ],
    );
  }

  /// Muda a cada alteração dos dados (usado para saber se ainda dá para desfazer uma exclusão).
  int _revision = 0;

  void _changed({bool save = true}) {
    _revision++;
    _calc = null;
    notifyListeners();
    if (save) {
      _saveTimer?.cancel();
      _saveTimer = Timer(const Duration(milliseconds: 300), _persist);
    }
  }

  Future<void> _persist() async {
    await _prefs?.setString(_storageKey, jsonEncode(data.toJson()));
  }

  /// Grava imediatamente alterações que ainda estavam aguardando o salvamento.
  Future<void> flush() async {
    if (_saveTimer?.isActive ?? false) {
      _saveTimer!.cancel();
      await _persist();
    }
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    _persist();
    super.dispose();
  }

  // ---------- Mês ----------
  void setMonth(YearMonth ym) {
    selectedMonth = ym;
    notifyListeners();
  }

  void shiftMonth(int delta) => setMonth(selectedMonth.add(delta));

  // ---------- CRUD genérico ----------
  void _upsert<T>(List<T> list, T item, String Function(T) id) {
    final idx = list.indexWhere((e) => id(e) == id(item));
    if (idx >= 0) {
      list[idx] = item;
    } else {
      list.add(item);
    }
    _changed();
  }

  void upsertCategory(Category c) => _upsert(data.categories, c, (e) => e.id);
  void deleteCategory(String id) {
    if (id == PurchasePlan.categoryId && data.plans.isNotEmpty) return;
    data.categories.removeWhere((e) => e.id == id);
    _changed();
  }

  void reorderCategories(ExpenseGroup g, int oldIndex, int newIndex) {
    final ofGroup = data.categories.where((c) => c.group == g).toList();
    final item = ofGroup.removeAt(oldIndex);
    ofGroup.insert(newIndex, item);
    data.categories = [...data.categories.where((c) => c.group != g), ...ofGroup];
    _changed();
  }

  void setCategoryBudget(Category c, double value, {YearMonth? onlyMonth}) {
    if (onlyMonth != null) {
      c.budgetOverrides[onlyMonth.key] = value;
    } else {
      c.monthlyBudget = value;
      c.budgetOverrides.clear();
    }
    _changed();
  }

  /// Orçamento mensal padrão, mantendo os meses que têm valor próprio (como o formulário da categoria).
  void setDefaultBudget(Category c, double value) {
    c.monthlyBudget = value;
    _changed();
  }

  void upsertCard(CreditCard c) {
    // As faturas pagas são guardadas pelo mês em que saem do caixa: se o cartão passou a ser pago
    // no mês anterior ao vencimento (ou deixou de ser), as marcações acompanham a mudança.
    final old = data.cards.where((e) => e.id == c.id).firstOrNull;
    if (old != null && old.paysMonthBefore != c.paysMonthBefore) {
      final shift = c.paysMonthBefore ? -1 : 1;
      c.paidMonths = {for (final k in c.paidMonths) YearMonth.parse(k).add(shift).key};
    }
    _upsert(data.cards, c, (e) => e.id);
  }

  void deleteCard(String id) {
    data.cards.removeWhere((e) => e.id == id);
    for (final e in data.expenses) {
      if (e.cardId == id) e.cardId = null;
    }
    _changed();
  }

  void upsertIncome(Income i) => _upsert(data.incomes, i, (e) => e.id);
  void deleteIncome(String id) {
    data.incomes.removeWhere((e) => e.id == id);
    _changed();
  }

  void upsertExpense(Expense e) => _upsert(data.expenses, e, (x) => x.id);
  void deleteExpense(String id) => deleteExpenses([id]);

  /// Exclui gastos de todos os meses. Se um deles é a compra de um plano, a compra é desfeita
  /// (o plano volta a "Planejando" e os resgates da caixinha saem).
  ///
  /// Retorna uma função que desfaz a exclusão: ela devolve true se conseguiu, ou false se os
  /// dados já mudaram depois disso (aí não desfaz, para não perder a outra alteração).
  bool Function() deleteExpenses(Iterable<String> ids) {
    final ids0 = ids.toSet();
    final undo = _snapshot();
    for (final p in data.plans.where((p) => ids0.contains(p.expenseId))) {
      _removeWithdrawals(p);
      p
        ..expenseId = null
        ..paidTotal = null
        ..savingsUsed = 0;
      _syncSavings(p);
    }
    data.expenses.removeWhere((e) => ids0.contains(e.id));
    _changed();
    return undo();
  }

  /// Guarda os dados de agora. Chame o resultado depois da alteração (e do [_changed]) para ter a função
  /// que desfaz: ela devolve false, sem desfazer, se os dados já mudaram de novo.
  bool Function() Function() _snapshot() {
    final before = jsonEncode(data.toJson());
    return () {
      final rev = _revision;
      return () {
        if (_revision != rev) return false;
        data = AppData.fromJson(jsonDecode(before) as Map<String, dynamic>);
        _changed();
        return true;
      };
    };
  }

  void addExpenses(List<Expense> list) {
    data.expenses.addAll(list);
    _changed();
  }

  /// Gastos que já existiam e foram reconhecidos numa fatura importada: passam a lembrar da chave
  /// da fatura (reimportar não duplica) e, se não tinham, do mês de vencimento da fatura.
  void completeFromStatement(Iterable<({String expenseId, String importKey, YearMonth dueMonth})> items) {
    var changed = false;
    for (final it in items) {
      final e = data.expenses.where((x) => x.id == it.expenseId).firstOrNull;
      if (e == null) continue;
      e
        ..importKey = it.importKey
        ..chargeStart ??= it.dueMonth;
      changed = true;
    }
    if (changed) _changed();
  }

  /// Aplica a importação de um extrato de conta de uma vez só:
  /// - [expenses] e [incomes]: lançamentos novos;
  /// - [paid]: contas, faturas, parcelas e receitas do app que o extrato confirmou. Se o valor do
  ///   extrato for outro, ele passa a valer naquele mês (conta fixa, parcela de dívida ou receita);
  /// - [stamps]: gastos lançados à mão que recebem a chave do extrato (reimportar não duplica);
  /// - [openings]: saldos iniciais que o usuário escolheu usar.
  void applyBankImport({
    List<Expense> expenses = const [],
    List<Income> incomes = const [],
    List<({Object source, YearMonth month, double amount})> paid = const [],
    Map<String, String> stamps = const {},
    Map<YearMonth, double> openings = const {},
  }) {
    data.expenses.addAll(expenses);
    data.incomes.addAll(incomes);
    for (final p in paid) {
      final k = p.month.key, v = _round2(p.amount);
      switch (p.source) {
        case Expense e:
          final current = e.overrides[k] ?? e.amount;
          if ((current - v).abs() >= 0.005) e.overrides[k] = v;
          e.paidMonths.add(k);
        case Debt d:
          if ((d.actualFor(p.month) - v).abs() >= 0.005) d.paidAmounts[k] = v;
          d.paidMonths.add(k);
        case Income i:
          if ((i.amountFor(p.month) - v).abs() >= 0.005) i.overrides[k] = v;
          i.receivedMonths.add(k);
        case CreditCard c:
          c.paidMonths.add(k);
      }
    }
    for (final MapEntry(key: id, value: key) in stamps.entries) {
      data.expenses.where((x) => x.id == id).firstOrNull?.importKey = key;
    }
    for (final MapEntry(key: ym, value: v) in openings.entries) {
      data.openingBalances[ym.key] = _round2(v);
    }
    _changed();
  }

  /// Define a categoria (e o grupo fixo/variável correspondente) de vários gastos.
  void categorize(List<Expense> list, Category c) {
    for (final e in list) {
      e.categoryId = c.id;
      e.group = c.group;
    }
    _changed();
  }

  /// Volta a categoria e o grupo de cada gasto ao que eram antes (o "Desfazer" de [categorize]).
  void restoreCategories(Map<Expense, (String, ExpenseGroup)> before) {
    for (final MapEntry(key: e, value: (categoryId, group)) in before.entries) {
      e.categoryId = categoryId;
      e.group = group;
    }
    _changed();
  }

  /// Marca/desmarca um vencimento (conta fixa, fatura, dívida ou recebimento) como pago.
  void toggleDue(Object source, YearMonth ym) {
    final Set<String> set = switch (source) {
      Expense e => e.paidMonths,
      CreditCard c => c.paidMonths,
      Debt d => d.paidMonths,
      Income i => i.receivedMonths,
      _ => throw ArgumentError('Origem desconhecida: $source'),
    };
    if (!set.remove(ym.key)) set.add(ym.key);
    _changed();
  }

  void togglePaid(Expense e, YearMonth ym) {
    if (!e.paidMonths.remove(ym.key)) e.paidMonths.add(ym.key);
    _changed();
  }

  void setExpenseOverride(Expense e, YearMonth ym, double? value) {
    if (value == null) {
      e.overrides.remove(ym.key);
    } else {
      e.overrides[ym.key] = value;
    }
    _changed();
  }

  /// Encerra um gasto recorrente no mês anterior a [ym].
  void endRecurringBefore(Expense e, YearMonth ym) {
    e.endMonth = ym.add(-1);
    _changed();
  }

  void upsertDebt(Debt d) => _upsert(data.debts, d, (e) => e.id);
  void deleteDebt(String id) {
    data.debts.removeWhere((e) => e.id == id);
    _changed();
  }

  void setDebtPayment(Debt d, YearMonth ym, double? value) {
    if (value == null) {
      d.paidAmounts.remove(ym.key);
    } else {
      d.paidAmounts[ym.key] = value;
    }
    _changed();
  }

  void upsertInvestment(Investment i) => _upsert(data.investments, i, (e) => e.id);
  void deleteInvestment(String id) {
    data.investments.removeWhere((e) => e.id == id);
    for (final p in data.plans) {
      if (p.savingsId == id) p.savingsId = null;
    }
    _changed();
  }

  void addContribution(Investment i, DateTime date, double amount) {
    i.addDeposit(Contribution(id: newId(), date: date, amount: amount));
    _changed();
  }

  void updateContribution(Investment i, String id, {DateTime? date, double? amount}) {
    i.updateDeposit(id, date: date, amount: amount);
    _changed();
  }

  void removeContribution(Investment i, String id) {
    i.removeDeposit(id);
    _changed();
  }

  void setBalance(Investment i, YearMonth ym, double? value) {
    if (value == null) {
      i.balances.remove(ym.key);
    } else {
      i.balances[ym.key] = value;
    }
    _changed();
  }

  // ---------- Planos de compra ----------
  void _ensurePlanCategory() {
    if (data.categories.any((c) => c.id == PurchasePlan.categoryId)) return;
    data.categories.add(
      Category(id: PurchasePlan.categoryId, name: PurchasePlan.categoryName, group: ExpenseGroup.variable, color: 0xFF00897B),
    );
  }

  /// Salva um plano (e a caixinha nova, se houver). Enquanto não comprado, o aporte planejado
  /// da caixinha passa a ser o necessário para juntar o preço até a data da compra.
  void upsertPlan(PurchasePlan p, {Investment? newSavings}) {
    if (newSavings != null) data.investments.add(newSavings);
    final idx = data.plans.indexWhere((e) => e.id == p.id);
    if (idx >= 0) {
      data.plans[idx] = p;
    } else {
      data.plans.add(p);
    }
    _ensurePlanCategory();
    if (!p.bought) _syncSavings(p);
    _changed();
  }

  /// Troca a forma de pagar de um plano ainda não comprado ("Usar esta opção"). Com caixinha e sem uma
  /// ligada, cria a caixinha do plano; sem caixinha, a atual fica em Investimentos com o que já tem e
  /// deixa de ter aporte planejado, como a comparação supõe.
  ///
  /// Retorna a função que desfaz (veja [deleteExpenses]).
  bool Function() applyPlanOption(PurchasePlan p, {required int installments, required bool useSavings}) {
    assert(!p.bought);
    final undo = _snapshot();
    p.installments = math.max(1, installments);
    final inv = FinanceCalculator(data).savingsOf(p);
    if (useSavings && inv == null) {
      final created = Investment(
        id: newId(),
        name: 'Caixinha ${p.name}',
        type: investmentTypes.first,
        expectedAnnualRate: defaultSavingsRate,
        startMonth: YearMonth.now(),
      );
      data.investments.add(created);
      p.savingsId = created.id;
    } else if (!useSavings) {
      p.savingsId = null;
      inv
        ?..plannedMonthlyContribution = 0
        ..plannedUntil = null;
    }
    _syncSavings(p);
    _changed();
    return undo();
  }

  void _syncSavings(PurchasePlan p) {
    final calc = FinanceCalculator(data);
    final inv = calc.savingsOf(p);
    if (inv == null) return;
    inv.plannedMonthlyContribution = _round2(calc.requiredSaving(inv, p.plannedPrice, p.purchaseMonth));
    inv.plannedUntil = p.purchaseMonth.add(-1);
  }

  /// Exclui o plano. A caixinha vira um investimento comum; o lançamento da compra (se houver) continua.
  void deletePlan(String id) {
    data.plans.removeWhere((p) => p.id == id);
    _changed();
  }

  /// Registra a compra: cria o gasto parcelado em "Compras planejadas" e, se a caixinha
  /// paga parte dela, lança resgates proporcionais em cada parcela.
  void buyPlan(
    PurchasePlan p, {
    required DateTime date,
    required double total,
    required int installments,
    String? cardId,
    double savingsUsed = 0,
    YearMonth? chargeStart,
    String? importKey,
    double? parcelAmount,
  }) {
    final n = math.max(1, installments);
    final e = Expense(
      id: newId(),
      description: p.name,
      group: ExpenseGroup.variable,
      categoryId: PurchasePlan.categoryId,
      amount: parcelAmount ?? _round2(total / n),
      date: date,
      cardId: cardId,
      installments: n,
      chargeStart: chargeStart,
      importKey: importKey,
      notes: 'Compra planejada',
    );
    data.expenses.add(e);
    p
      ..expenseId = e.id
      ..paidTotal = total
      ..date = date
      ..installments = n
      ..cardId = cardId
      ..savingsUsed = math.max(0, math.min(savingsUsed, total));
    if (!data.plans.contains(p)) data.plans.add(p);
    _ensurePlanCategory();
    final inv = FinanceCalculator(data).savingsOf(p);
    // A caixinha para de receber aportes planejados a partir do mês da compra.
    if (inv != null) inv.plannedUntil = YearMonth.fromDate(date).add(-1);
    _applyWithdrawals(p, e);
    _changed();
  }

  /// Desfaz a compra: apaga o lançamento e os resgates, e o plano volta a "Planejando".
  void undoPurchase(PurchasePlan p) {
    _removeWithdrawals(p);
    data.expenses.removeWhere((e) => e.id == p.expenseId);
    p
      ..expenseId = null
      ..paidTotal = null
      ..savingsUsed = 0;
    _syncSavings(p);
    _changed();
  }

  /// Usa um lançamento vindo da fatura como a compra do plano, sem duplicar.
  /// Plano já comprado: o lançamento do plano assume os dados da fatura.
  /// Plano ainda não comprado: é marcado como comprado com esses dados.
  void linkPlanToImport(PurchasePlan p, Expense imported) {
    final total = imported.amount * imported.installments;
    final calc = FinanceCalculator(data);
    final current = p.expenseId == null ? null : data.expenses.where((e) => e.id == p.expenseId).firstOrNull;
    if (current == null) {
      final inv = calc.savingsOf(p);
      final available = inv == null ? 0.0 : performanceOf(inv, calc.today).currentValue;
      buyPlan(
        p,
        date: imported.date,
        total: total,
        installments: imported.installments,
        cardId: imported.cardId,
        savingsUsed: p.bought ? p.savingsUsed : math.min(available, total),
        chargeStart: imported.chargeStart,
        importKey: imported.importKey,
        parcelAmount: imported.amount,
      );
      return;
    }
    _removeWithdrawals(p);
    current
      ..amount = imported.amount
      ..installments = imported.installments
      ..date = imported.date
      ..cardId = imported.cardId
      ..chargeStart = imported.chargeStart
      ..importKey = imported.importKey
      ..notes = 'Compra planejada · ${imported.notes}';
    p
      ..paidTotal = total
      ..date = imported.date
      ..installments = imported.installments
      ..cardId = imported.cardId
      ..savingsUsed = math.min(p.savingsUsed, total);
    _applyWithdrawals(p, current);
    _changed();
  }

  void _applyWithdrawals(PurchasePlan p, Expense e) {
    p.withdrawals = {};
    final calc = FinanceCalculator(data);
    final inv = calc.savingsOf(p);
    final total = e.amount * e.installments;
    if (inv == null || p.savingsUsed <= 0 || total <= 0) return;
    final ratio = math.min(1.0, p.savingsUsed / total);
    final card = calc.cardOf(e);
    final last = lastChargeMonth(e, card)!;
    for (var m = firstChargeMonth(e, card); m <= last; m = m.add(1)) {
      final o = occurrenceIn(e, m, card);
      if (o == null) continue;
      final w = _round2(o.amount * ratio);
      if (w <= 0) continue;
      p.withdrawals[m.key] = w;
      inv.withdrawals[m.key] = _round2((inv.withdrawals[m.key] ?? 0) + w);
    }
  }

  void _removeWithdrawals(PurchasePlan p) {
    final inv = FinanceCalculator(data).savingsOf(p);
    if (inv != null) {
      for (final w in p.withdrawals.entries) {
        final left = _round2((inv.withdrawals[w.key] ?? 0) - w.value);
        if (left.abs() < 0.005) {
          inv.withdrawals.remove(w.key);
        } else {
          inv.withdrawals[w.key] = left;
        }
      }
    }
    p.withdrawals = {};
  }

  static double _round2(double v) => (v * 100).roundToDouble() / 100;

  /// Informa (ou, com null, remove) o saldo da conta no início de [ym].
  void setOpeningBalance(YearMonth ym, double? value) {
    if (value == null) {
      data.openingBalances.remove(ym.key);
    } else {
      data.openingBalances[ym.key] = value;
    }
    _changed();
  }

  void updateSettings({double? inflationRate, int? birthYear, String? themeMode, DateTime? lastBackup}) {
    if (birthYear != null) data.settings.birthYear = birthYear;
    if (inflationRate != null) data.settings.inflationRate = inflationRate;
    if (themeMode != null) data.settings.themeMode = themeMode;
    if (lastBackup != null) data.settings.lastBackup = lastBackup;
    _changed();
  }

  /// Estado da lista "Primeiros passos" do Início e dos balões de ajuda.
  void updateFirstSteps({bool? done, bool? hidden, bool? tipsOff}) {
    if (done != null) data.settings.firstStepsDone = done;
    if (hidden != null) data.settings.firstStepsHidden = hidden;
    if (tipsOff != null) data.settings.tipsOff = tipsOff;
    _changed();
  }

  /// Marca ou desmarca à mão um passo da lista "Primeiros passos".
  /// Tour de balões de uma tela visto ou pulado: não aparece sozinho de novo.
  void markTourSeen(String id) {
    if (data.settings.toursSeen.add(id)) _changed();
  }

  /// "Rever o tour": os balões voltam a aparecer na primeira visita de cada tela.
  void resetTours() {
    data.settings.toursSeen.clear();
    data.settings.tipsOff = false;
    _changed();
  }

  void setFirstStepChecked(String id, bool checked) {
    final set = data.settings.firstStepsChecked;
    checked ? set.add(id) : set.remove(id);
    _changed();
  }

  // ---------- Backup ----------
  /// Os dados em texto. [at] é a data do backup, que vai junto para aparecer ao restaurar.
  String exportJson({DateTime? at}) {
    final json = data.toJson();
    if (at != null) (json['settings'] as Map<String, dynamic>)['lastBackup'] = at.toIso8601String();
    return const JsonEncoder.withIndent('  ').convert(json);
  }

  /// Troca todos os dados pelos do backup. Retorna a função que desfaz (veja [deleteExpenses]).
  bool Function() importJson(String raw) {
    final undo = _snapshot();
    data = AppData.fromJson(jsonDecode(raw));
    onboarding = false;
    _changed();
    return undo();
  }

  /// Apaga tudo e volta ao começo, com o assistente inicial.
  void resetAll() {
    data = _seed();
    onboarding = true;
    _changed();
  }
}
