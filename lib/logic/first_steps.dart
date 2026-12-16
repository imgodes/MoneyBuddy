import '../models/models.dart';
import '../utils/format.dart';
import '../utils/month.dart';
import 'finance.dart';

/// Um passo da lista "Primeiros passos" do Início.
class FirstStep {
  final String id;

  /// Resumo do que já existe nos dados (ex.: "Nubank e Inter"). Nulo se o passo não vem feito dos dados.
  final String? fromData;

  /// Marcado à mão como feito.
  final bool checked;

  const FirstStep(this.id, {this.fromData, this.checked = false});

  bool get auto => fromData != null;
  bool get done => auto || checked;
}

/// Ordem dos passos: saldo, renda, contas fixas, cartões, fatura importada e orçamento de variáveis.
const firstStepIds = ['saldo', 'renda', 'fixas', 'cartoes', 'fatura', 'orcamento'];

/// Monta a lista olhando os dados: o que já existe vem marcado, o resto depende de [Settings.firstStepsChecked].
List<FirstStep> firstSteps(AppData data, FinanceCalculator calc, YearMonth ym) {
  String? fromData(String id) {
    switch (id) {
      case 'saldo':
        final opening = calc.openingBalance(ym);
        return opening == null ? null : 'Saldo inicial: ${brl(opening)}';
      case 'renda':
        if (data.incomes.isEmpty) return null;
        if (data.incomes.length == 1) {
          final i = data.incomes.first;
          return '${i.description} · ${brl(i.amount)}';
        }
        return '${data.incomes.length} receitas · ${brl(calc.income(ym))} em ${ym.shortLabel}';
      case 'fixas':
        final n = data.expenses.where((e) => e.group == ExpenseGroup.fixed && e.recurring).length;
        if (n == 0) return null;
        return n == 1 ? '1 conta fixa' : '$n contas fixas';
      case 'cartoes':
        if (data.cards.isEmpty) return null;
        return joinPt([for (final c in data.cards) c.name]);
      case 'fatura':
        return data.expenses.any((e) => e.importKey != null) ? 'Já tem fatura importada' : null;
      case 'orcamento':
        final total = data.categories
            .where((c) => c.group == ExpenseGroup.variable && c.monthlyBudget > 0)
            .fold(0.0, (s, c) => s + c.monthlyBudget);
        return total > 0 ? '${brl(total)} por mês em gastos variáveis' : null;
    }
    return null;
  }

  return [
    for (final id in firstStepIds) FirstStep(id, fromData: fromData(id), checked: data.settings.firstStepsChecked.contains(id)),
  ];
}

/// "A", "A e B", "A, B e C".
String joinPt(List<String> items) {
  if (items.length <= 1) return items.join();
  return '${items.sublist(0, items.length - 1).join(', ')} e ${items.last}';
}
