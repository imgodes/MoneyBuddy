import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show ChangeNotifier, debugPrint;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../logic/finance.dart';
import '../models/models.dart';
import '../utils/month.dart';

const _storageKey = 'money_buddy_data_v1';
const _uuid = Uuid();

String newId() => _uuid.v4();

const categoryPalette = <int>[
  0xFF5C6BC0, 0xFF26A69A, 0xFFEF5350, 0xFFFFA726, 0xFFAB47BC, 0xFF42A5F5,
  0xFF66BB6A, 0xFFEC407A, 0xFF8D6E63, 0xFF78909C, 0xFFD4E157, 0xFF29B6F6,
];

/// Estado global do app: dados, mês selecionado e persistência local.
class AppState extends ChangeNotifier {
  AppData data = AppData();
  YearMonth selectedMonth = YearMonth.now();
  bool loaded = false;

  SharedPreferences? _prefs;
  Timer? _saveTimer;
  FinanceCalculator? _calc;

  FinanceCalculator get calc => _calc ??= FinanceCalculator(data);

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
    loaded = true;
    _changed(save: raw == null);
  }

  AppData _seed() {
    var i = 0;
    Category c(String name, ExpenseGroup g) =>
        Category(id: newId(), name: name, group: g, color: categoryPalette[i++ % categoryPalette.length]);
    return AppData(categories: [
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
    ]);
  }

  void _changed({bool save = true}) {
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

  void upsertCard(CreditCard c) => _upsert(data.cards, c, (e) => e.id);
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
  void deleteExpense(String id) {
    data.expenses.removeWhere((e) => e.id == id);
    _changed();
  }

  void addExpenses(List<Expense> list) {
    data.expenses.addAll(list);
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
    _changed();
  }

  void setContribution(Investment i, YearMonth ym, double? value) {
    if (value == null || value == 0) {
      i.contributions.remove(ym.key);
    } else {
      i.contributions[ym.key] = value;
    }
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

  /// Informa (ou, com null, remove) o saldo da conta no início de [ym].
  void setOpeningBalance(YearMonth ym, double? value) {
    if (value == null) {
      data.openingBalances.remove(ym.key);
    } else {
      data.openingBalances[ym.key] = value;
    }
    _changed();
  }

  void updateSettings({double? currentCash, double? inflationRate, int? birthYear}) {
    if (currentCash != null) data.settings.currentCash = currentCash;
    if (birthYear != null) data.settings.birthYear = birthYear;
    if (inflationRate != null) data.settings.inflationRate = inflationRate;
    _changed();
  }

  // ---------- Backup ----------
  String exportJson() => const JsonEncoder.withIndent('  ').convert(data.toJson());

  void importJson(String raw) {
    data = AppData.fromJson(jsonDecode(raw));
    _changed();
  }

  void resetAll() {
    data = _seed();
    _changed();
  }
}
