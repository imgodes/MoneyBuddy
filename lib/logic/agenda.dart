import '../models/models.dart';
import '../utils/format.dart';
import '../utils/month.dart';
import 'billing.dart';
import 'finance.dart';

enum DueKind { income, fixed, invoice, debt }

enum DueStatus { paid, overdue, today, soon, upcoming }

/// Algo com data marcada no mês: conta fixa, fatura, parcela de dívida ou recebimento.
class DueItem {
  final DueKind kind;
  final DateTime date;
  final String title;
  final String subtitle;
  final double amount;
  final bool paid;

  /// Objeto de origem (Expense, CreditCard, Debt ou Income) para marcar como pago.
  final Object source;

  /// Mês em que o item é marcado como pago (`AppState.toggleDue(source, month)`).
  final YearMonth month;

  const DueItem({
    required this.kind,
    required this.date,
    required this.title,
    required this.subtitle,
    required this.amount,
    required this.paid,
    required this.source,
    required this.month,
  });

  bool get isIncome => kind == DueKind.income;

  DueStatus statusOn(DateTime today) {
    if (paid) return DueStatus.paid;
    final d = DateTime(date.year, date.month, date.day);
    final t = DateTime(today.year, today.month, today.day);
    if (d.isBefore(t)) return DueStatus.overdue;
    if (d == t) return DueStatus.today;
    if (d.difference(t).inDays <= 3) return DueStatus.soon;
    return DueStatus.upcoming;
  }
}

/// Todos os vencimentos e recebimentos de [ym], ordenados por data.
///
/// - Gastos fixos e parcelamentos SEM cartão vencem no dia da data cadastrada.
/// - Gastos no cartão aparecem agrupados na fatura, no dia de vencimento do cartão.
/// - Dívidas vencem no dia de vencimento cadastrado.
List<DueItem> dueItems(FinanceCalculator calc, YearMonth ym) {
  final data = calc.data;
  final out = <DueItem>[];

  for (final i in data.incomes) {
    final v = i.amountFor(ym);
    if (v <= 0) continue;
    out.add(DueItem(
      kind: DueKind.income,
      date: i.payDateIn(ym),
      title: i.description,
      subtitle: 'Recebimento',
      amount: v,
      paid: i.receivedMonths.contains(ym.key),
      source: i,
      month: ym,
    ));
  }

  for (final o in calc.occurrences(ym)) {
    final e = o.expense;
    if (calc.cardOf(e) != null) continue; // entra na fatura
    final isBill = e.group == ExpenseGroup.fixed || o.isInstallment;
    if (!isBill) continue;
    out.add(DueItem(
      kind: DueKind.fixed,
      date: ym.dateWithDay(e.date.day),
      title: e.description,
      subtitle: o.isInstallment ? 'Parcela ${o.installmentLabel}' : (e.recurring ? 'Conta fixa mensal' : 'Conta fixa'),
      amount: o.amount,
      paid: o.paid,
      source: e,
      month: ym,
    ));
  }

  for (final entry in calc.cardInvoices(ym).entries) {
    final card = entry.key;
    final due = dueDateFor(ym, card);
    final pay = payDateFor(ym, card);
    out.add(DueItem(
      kind: DueKind.invoice,
      date: pay,
      title: 'Fatura ${card.name}',
      subtitle: pay == due ? 'Cartão de crédito' : 'Cartão de crédito · vence ${dateBr(due)}, você paga antes',
      amount: entry.value,
      paid: card.paidMonths.contains(ym.key),
      source: card,
      month: ym,
    ));
  }

  for (final d in data.debts) {
    final n = d.installmentAt(ym);
    if (n == null) continue;
    out.add(DueItem(
      kind: DueKind.debt,
      date: ym.dateWithDay(d.dueDay),
      title: d.name,
      subtitle: 'Dívida · parcela $n/${d.totalInstallments}${d.creditor.isNotEmpty ? ' · ${d.creditor}' : ''}',
      amount: d.actualFor(ym),
      paid: d.paidMonths.contains(ym.key),
      source: d,
      month: ym,
    ));
  }

  out.sort((a, b) {
    final c = a.date.compareTo(b.date);
    if (c != 0) return c;
    return a.isIncome == b.isIncome ? a.title.compareTo(b.title) : (a.isIncome ? -1 : 1);
  });
  return out;
}

/// Contas a pagar ainda em aberto que estão atrasadas ou vencem nos próximos [days] dias.
List<DueItem> upcomingBills(FinanceCalculator calc, DateTime today, {int days = 7}) {
  final ym = YearMonth.fromDate(today);
  final limit = DateTime(today.year, today.month, today.day).add(Duration(days: days));
  return [
    ...dueItems(calc, ym).where((i) => !i.isIncome && !i.paid),
    ...dueItems(calc, ym.add(1)).where((i) => !i.isIncome && !i.paid),
  ].where((i) => !i.date.isAfter(limit)).toList()
    ..sort((a, b) => a.date.compareTo(b.date));
}

/// Contas atrasadas ou que vencem hoje, ainda em aberto (o contador da Agenda no menu).
int urgentBillCount(FinanceCalculator calc, DateTime today) => upcomingBills(calc, today, days: 0).length;

/// Gastos do mês sem categoria (a categoria foi apagada ou nunca existiu), sem repetir o mesmo gasto.
List<Expense> uncategorized(MonthSummary m) => {
      for (final o in [...m.fixed.orphans, ...m.variable.orphans]) o.expense,
    }.toList();

/// Grupos da Agenda, na ordem em que aparecem: o que precisa de atenção primeiro.
enum AgendaGroup { overdue, today, week, later, receive, done }

/// Em que grupo da Agenda o item entra, olhando a data de [today].
///
/// Recebimentos em aberto ficam todos em "A receber"; pagos e recebidos, em "Pago e recebido".
/// Contas: atrasada, vence hoje, nos próximos 7 dias ou mais adiante.
AgendaGroup agendaGroupOf(DueItem i, DateTime today) {
  if (i.paid) return AgendaGroup.done;
  if (i.isIncome) return AgendaGroup.receive;
  final d = DateTime(i.date.year, i.date.month, i.date.day);
  final t = DateTime(today.year, today.month, today.day);
  if (d.isBefore(t)) return AgendaGroup.overdue;
  if (d == t) return AgendaGroup.today;
  if (d.difference(t).inDays <= 7) return AgendaGroup.week;
  return AgendaGroup.later;
}
