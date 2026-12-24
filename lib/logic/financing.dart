import 'dart:math' as math;

import '../utils/month.dart';

/// Como o contrato divide cada parcela entre juros e amortização.
enum AmortizationSystem {
  /// Parcela fixa: no começo quase tudo é juros.
  price('Price'),

  /// Amortização fixa: a parcela começa maior e cai todo mês.
  sac('SAC');

  final String label;
  const AmortizationSystem(this.label);
}

/// O que muda no contrato depois de uma amortização extra.
enum AmortizeGoal {
  /// A parcela continua parecida e o financiamento acaba antes.
  term,

  /// O prazo continua igual e a parcela diminui.
  payment,
}

/// Pagamento extra feito logo depois da parcela de [month], abatido direto do saldo devedor.
class ExtraAmortization {
  final YearMonth month;
  final double amount;
  final AmortizeGoal goal;
  const ExtraAmortization(this.month, this.amount, this.goal);
}

/// Uma parcela da tabela do financiamento.
class FinancingRow {
  /// Número da parcela (1..N).
  final int number;
  final YearMonth month;

  /// Correção monetária somada ao saldo antes dos juros do mês.
  final double correction;
  final double interest;
  final double amortization;

  /// Seguros e taxas cobrados junto com a parcela.
  final double fees;

  /// Amortização extra paga no mês, além da parcela.
  final double extra;

  /// Saldo devedor depois da parcela e da amortização extra.
  final double balance;

  const FinancingRow({
    required this.number,
    required this.month,
    required this.correction,
    required this.interest,
    required this.amortization,
    required this.fees,
    required this.extra,
    required this.balance,
  });

  /// Valor da parcela, em centavos fechados (sem a amortização extra).
  double get payment => ((interest + amortization + fees) * 100).roundToDouble() / 100;
}

/// Contrato de um financiamento: o que é preciso para calcular juros, parcelas e saldo devedor.
class Financing {
  double principal;
  AmortizationSystem system;

  /// Taxa de juros como está no contrato (0.115 = 11,5%), ao ano ou ao mês.
  double rate;
  bool rateIsMonthly;

  /// Correção monetária do saldo por mês (TR, IPCA...), como fração. 0 = sem correção.
  double correction;

  /// Seguros e taxas somados a cada parcela.
  double fees;

  /// Saldo devedor informado pelo banco, depois da parcela de [balanceMonth]. A tabela é recalculada daí em diante.
  double? balance;
  YearMonth? balanceMonth;

  /// Amortizações do simulador "E se...?". Só em memória: não vão para o JSON.
  final List<ExtraAmortization> extras = [];

  Financing({
    required this.principal,
    required this.system,
    required this.rate,
    this.rateIsMonthly = false,
    this.correction = 0,
    this.fees = 0,
    this.balance,
    this.balanceMonth,
  });

  /// Juros por mês. A taxa anual é efetiva: 12 meses compostos dão a taxa do contrato.
  double get interestPerMonth => rateIsMonthly ? rate : math.pow(1 + rate, 1 / 12).toDouble() - 1;

  /// Quanto o financiamento custa por ano, com juros e correção.
  double get annualCost => math.pow((1 + interestPerMonth) * (1 + correction), 12).toDouble() - 1;

  /// Parte da parcela que se mantém de um mês para o outro: a amortização (SAC) ou juros + amortização (Price).
  double _quota(double balance, int count) {
    final i = interestPerMonth;
    if (system == AmortizationSystem.sac || i.abs() < 1e-12) return balance / count;
    return balance * i / (1 - math.pow(1 + i, -count));
  }

  /// Quantas parcelas de [quota] faltam para zerar [balance].
  int _count(double balance, double quota, int max) {
    final i = interestPerMonth;
    final n = system == AmortizationSystem.sac || i.abs() < 1e-12
        ? balance / quota
        : -math.log(1 - balance * i / quota) / math.log(1 + i);
    return n.isFinite ? (n - 1e-6).ceil().clamp(1, max) : max;
  }

  /// Tabela mês a mês de um contrato de [count] parcelas que começa em [first]. Com amortização extra para
  /// reduzir o prazo, tem menos linhas.
  List<FinancingRow> schedule(YearMonth first, int count) {
    final rows = <FinancingRow>[];
    final i = interestPerMonth;
    var debt = principal;
    if (balance != null && balanceMonth == first.add(-1)) debt = balance!;
    var quota = _quota(debt, count);
    for (var n = 1; n <= count && debt > 0.005; n++) {
      final month = first.add(n - 1);
      final corrected = debt * correction;
      debt += corrected;
      quota *= 1 + correction;
      final interest = debt * i;
      final amortization = n == count
          ? debt
          : math.min(debt, system == AmortizationSystem.sac ? quota : quota - interest);
      debt -= amortization;

      if (balance != null && balanceMonth == month && n < count) {
        debt = balance!;
        quota = _quota(debt, count - n);
      }
      var extra = 0.0;
      if (n < count) {
        for (final e in extras) {
          if (e.month != month || debt <= 0.005) continue;
          final left = _count(debt, quota, count - n);
          final x = math.min(e.amount, debt);
          debt -= x;
          extra += x;
          if (e.goal == AmortizeGoal.payment) quota = _quota(debt, left);
        }
      }
      if (debt < 0.005) debt = 0;
      rows.add(
        FinancingRow(
          number: n,
          month: month,
          correction: corrected,
          interest: interest,
          amortization: amortization,
          fees: fees,
          extra: extra,
          balance: debt,
        ),
      );
    }
    return rows;
  }

  Map<String, dynamic> toJson() => {
    'principal': principal,
    'system': system.name,
    'rate': rate,
    'rateIsMonthly': rateIsMonthly,
    if (correction != 0) 'correction': correction,
    if (fees != 0) 'fees': fees,
    if (balance != null && balanceMonth != null) ...{'balance': balance, 'balanceMonth': balanceMonth!.key},
  };

  factory Financing.fromJson(Map<String, dynamic> j) => Financing(
    principal: (j['principal'] as num).toDouble(),
    system: AmortizationSystem.values.asNameMap()[j['system']] ?? AmortizationSystem.price,
    rate: (j['rate'] as num).toDouble(),
    rateIsMonthly: j['rateIsMonthly'] ?? false,
    correction: (j['correction'] as num?)?.toDouble() ?? 0,
    fees: (j['fees'] as num?)?.toDouble() ?? 0,
    balance: (j['balance'] as num?)?.toDouble(),
    balanceMonth: j['balanceMonth'] == null ? null : YearMonth.parse(j['balanceMonth']),
  );
}
