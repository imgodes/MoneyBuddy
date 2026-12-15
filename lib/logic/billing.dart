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
///
/// Quem paga a fatura antes do vencimento ([CreditCard.payDay]) pode pagar no mês anterior:
/// vence 02/12 e é paga em 25/11 → a fatura entra nas contas de novembro.
YearMonth chargeMonth(DateTime date, CreditCard? card) => payMonthFor(dueMonthOf(date, card), card);

/// Mês de VENCIMENTO da fatura em que cai uma compra feita em [date].
YearMonth dueMonthOf(DateTime date, CreditCard? card) {
  final ym = YearMonth.fromDate(date);
  if (card == null) return ym;
  final closingThisMonth = ym.dateWithDay(card.closingDay);
  final purchaseDay = DateTime(date.year, date.month, date.day);
  final closingMonth = purchaseDay.isBefore(closingThisMonth) ? ym : ym.add(1);
  return card.dueDay > card.closingDay ? closingMonth : closingMonth.add(1);
}

/// Mês em que a fatura que vence em [dueMonth] sai do caixa.
YearMonth payMonthFor(YearMonth dueMonth, CreditCard? card) => card != null && card.paysMonthBefore ? dueMonth.add(-1) : dueMonth;

/// Mês de vencimento da fatura paga em [chargeYm] (inverso de [payMonthFor]).
YearMonth dueMonthFor(YearMonth chargeYm, CreditCard card) => card.paysMonthBefore ? chargeYm.add(1) : chargeYm;

/// Data de vencimento da fatura que sai do caixa em [chargeYm].
DateTime dueDateFor(YearMonth chargeYm, CreditCard card) => dueMonthFor(chargeYm, card).dateWithDay(card.dueDay);

/// Data em que a fatura que sai do caixa em [chargeYm] é paga (o vencimento, se não houver dia de pagamento).
DateTime payDateFor(YearMonth chargeYm, CreditCard card) =>
    card.payDay == null ? dueDateFor(chargeYm, card) : chargeYm.dateWithDay(card.payDay!);

/// Resumo das datas do cartão, ex.: "Fecha dia 25 · vence dia 2 · você paga dia 25 (mês anterior)".
String cardDatesLabel(CreditCard c) => [
  'Fecha dia ${c.closingDay}',
  'vence dia ${c.dueDay}',
  if (c.payDay != null && c.payDay != c.dueDay) 'você paga dia ${c.payDay}${c.paysMonthBefore ? ' (mês anterior)' : ''}',
].join(' · ');

/// Valida o dia de pagamento antecipado: a fatura precisa já ter fechado e ainda não ter vencido.
/// Retorna a mensagem de erro, ou null se estiver ok.
String? payDayProblem({required int closingDay, required int dueDay, required int payDay}) {
  if (payDay == dueDay) return null;
  // Fechamento no mesmo mês do vencimento (fecha 3, vence 10) ou no mês anterior (fecha 25, vence 2).
  final closesMonthBefore = dueDay <= closingDay;
  if (payDay < dueDay) {
    // Paga no mês do vencimento, antes dele.
    if (!closesMonthBefore && payDay < closingDay) return 'A fatura só fecha no dia $closingDay';
    return null;
  }
  // Paga no mês anterior ao vencimento: só dá se a fatura já fechou nesse mês.
  if (!closesMonthBefore) return 'Antes do dia $dueDay a fatura ainda não fechou (fecha dia $closingDay)';
  if (payDay < closingDay) return 'A fatura só fecha no dia $closingDay';
  return null;
}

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

/// Mês de vencimento da fatura da 1ª parcela ([Expense.chargeStart] guarda esse mês).
YearMonth firstDueMonth(Expense e, CreditCard? card) => e.chargeStart ?? dueMonthOf(e.date, card);

/// Primeiro mês de cobrança de um gasto (quando sai do caixa).
YearMonth firstChargeMonth(Expense e, CreditCard? card) => payMonthFor(firstDueMonth(e, card), card);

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
DateTime purchaseDateForCurrentInstallment({required YearMonth ym, required int current, required int day, CreditCard? card}) {
  final firstPay = ym.add(-(current - 1));
  if (card == null) return firstPay.dateWithDay(day);
  final firstCharge = dueMonthFor(firstPay, card);
  // Compra logo após o fechamento anterior ao vencimento de firstCharge.
  final closingMonth = card.dueDay > card.closingDay ? firstCharge : firstCharge.add(-1);
  final purchase = closingMonth.add(-1).dateWithDay(card.closingDay);
  return purchase;
}
