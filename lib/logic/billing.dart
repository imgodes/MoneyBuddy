import '../models/models.dart';
import '../utils/month.dart';

/// Regras de cobrança: em qual mês um gasto realmente sai do bolso.
///
/// Sem cartão: o mês da própria data.
/// Com cartão: compras ANTES do dia de fechamento entram na fatura que fecha
/// neste mês; a partir do dia de fechamento, na fatura do mês seguinte.
/// O mês de cobrança é o mês do VENCIMENTO dessa fatura — se o vencimento é
/// um dia menor ou igual ao fechamento, ele cai no mês seguinte ao fechamento.
///
/// Ex.: fecha dia 3, vence dia 10 → compra em 05/12 fecha em 03/01 e vence 10/01 → janeiro.
YearMonth chargeMonth(DateTime date, CreditCard? card) {
  final ym = YearMonth.fromDate(date);
  if (card == null) return ym;
  final closingThisMonth = ym.dateWithDay(card.closingDay);
  final purchaseDay = DateTime(date.year, date.month, date.day);
  final closingMonth = purchaseDay.isBefore(closingThisMonth) ? ym : ym.add(1);
  return card.dueDay > card.closingDay ? closingMonth : closingMonth.add(1);
}

/// Data de vencimento da fatura de um mês de cobrança.
DateTime dueDateFor(YearMonth chargeYm, CreditCard card) => chargeYm.dateWithDay(card.dueDay);

/// Fechamento padrão sugerido: 7 dias antes do vencimento.
int defaultClosingDay(int dueDay) {
  final c = dueDay - 7;
  return c >= 1 ? c : c + 30;
}

/// Uma ocorrência de um gasto em um mês específico.
class Occurrence {
  final Expense expense;
  final YearMonth month;
  final double amount;

  /// Número da parcela (1-based) para parcelados; null para recorrentes.
  final int? installment;

  const Occurrence(this.expense, this.month, this.amount, this.installment);

  bool get isInstallment => !expense.recurring && expense.installments > 1;
  int get remainingAfter => isInstallment ? expense.installments - installment! : 0;
  bool get paid => expense.paidMonths.contains(month.key);

  String get installmentLabel => isInstallment ? '$installment/${expense.installments}' : '';
}

/// Primeiro mês de cobrança de um gasto.
YearMonth firstChargeMonth(Expense e, CreditCard? card) => e.chargeStart ?? chargeMonth(e.date, card);

/// Último mês de cobrança (null = recorrente sem fim).
YearMonth? lastChargeMonth(Expense e, CreditCard? card) {
  final first = firstChargeMonth(e, card);
  if (e.recurring) return e.endMonth;
  return first.add(e.installments - 1);
}

/// Ocorrência de [e] em [ym], se houver.
Occurrence? occurrenceIn(Expense e, YearMonth ym, CreditCard? card) {
  final first = firstChargeMonth(e, card);
  if (ym < first) return null;
  if (e.recurring) {
    if (e.endMonth != null && ym > e.endMonth!) return null;
    return Occurrence(e, ym, e.overrides[ym.key] ?? e.amount, null);
  }
  final k = ym.diff(first);
  if (k >= e.installments) return null;
  return Occurrence(e, ym, e.overrides[ym.key] ?? e.amount, k + 1);
}

/// Dado "estou na parcela [current] em [ym]", retorna uma data de compra
/// equivalente para que a parcela 1 caia [current]-1 meses antes.
DateTime purchaseDateForCurrentInstallment({
  required YearMonth ym,
  required int current,
  required int day,
  CreditCard? card,
}) {
  final firstCharge = ym.add(-(current - 1));
  if (card == null) return firstCharge.dateWithDay(day);
  // Compra logo após o fechamento anterior ao vencimento de firstCharge.
  final closingMonth = card.dueDay > card.closingDay ? firstCharge : firstCharge.add(-1);
  final purchase = closingMonth.add(-1).dateWithDay(card.closingDay);
  return purchase;
}
