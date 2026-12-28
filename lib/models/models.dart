import '../logic/financing.dart';
import '../utils/month.dart';

enum ExpenseGroup { fixed, variable }

extension ExpenseGroupX on ExpenseGroup {
  String get label => this == ExpenseGroup.fixed ? 'Gastos Fixos' : 'Gastos Variáveis';
}

Map<String, double> _doubleMap(dynamic m) =>
    (m as Map?)?.map((k, v) => MapEntry(k as String, (v as num).toDouble())) ?? {};

/// Categoria personalizável de gasto (fixo ou variável) com orçamento mensal.
class Category {
  final String id;
  String name;
  ExpenseGroup group;
  int color;

  /// Orçamento padrão para todo mês.
  double monthlyBudget;

  /// Orçamento específico de um mês (chave "yyyy-MM"), sobrescreve o padrão.
  Map<String, double> budgetOverrides;

  Category({
    required this.id,
    required this.name,
    required this.group,
    required this.color,
    this.monthlyBudget = 0,
    Map<String, double>? budgetOverrides,
  }) : budgetOverrides = budgetOverrides ?? {};

  double budgetFor(YearMonth ym) => budgetOverrides[ym.key] ?? monthlyBudget;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'group': group.name,
        'color': color,
        'monthlyBudget': monthlyBudget,
        'budgetOverrides': budgetOverrides,
      };

  factory Category.fromJson(Map<String, dynamic> j) => Category(
        id: j['id'],
        name: j['name'],
        group: ExpenseGroup.values.byName(j['group']),
        color: j['color'],
        monthlyBudget: (j['monthlyBudget'] as num?)?.toDouble() ?? 0,
        budgetOverrides: _doubleMap(j['budgetOverrides']),
      );
}

/// Cartão de crédito. O gasto entra no mês do vencimento da fatura.
class CreditCard {
  final String id;
  String name;

  /// Dia em que a fatura fecha. Compras a partir deste dia vão para a próxima fatura.
  int closingDay;

  /// Dia de vencimento da fatura.
  int dueDay;

  /// Dia em que a pessoa paga a fatura, quando paga antes do vencimento (null = paga no vencimento).
  /// Se for depois do [dueDay] (ex.: vence dia 2 e paga dia 25), o pagamento cai no mês ANTERIOR
  /// ao do vencimento e a fatura entra nas contas desse mês.
  int? payDay;

  /// Quanto a pessoa se propõe a gastar por fatura (opcional; não é o limite do banco).
  double? spendLimit;
  int color;

  /// Faturas marcadas como pagas (mês em que a fatura sai do caixa, "yyyy-MM").
  Set<String> paidMonths;

  CreditCard({
    required this.id,
    required this.name,
    required this.closingDay,
    required this.dueDay,
    required this.color,
    this.payDay,
    this.spendLimit,
    Set<String>? paidMonths,
  }) : paidMonths = paidMonths ?? {};

  /// Paga no mês anterior ao do vencimento.
  bool get paysMonthBefore => payDay != null && payDay! > dueDay;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'closingDay': closingDay,
        'dueDay': dueDay,
        if (payDay != null) 'payDay': payDay,
        if (spendLimit != null) 'spendLimit': spendLimit,
        'color': color,
        'paidMonths': paidMonths.toList(),
      };

  factory CreditCard.fromJson(Map<String, dynamic> j) => CreditCard(
        id: j['id'],
        name: j['name'],
        closingDay: j['closingDay'],
        dueDay: j['dueDay'],
        payDay: j['payDay'],
        spendLimit: (j['spendLimit'] as num?)?.toDouble(),
        color: j['color'],
        paidMonths: ((j['paidMonths'] as List?) ?? []).cast<String>().toSet(),
      );
}

/// Receita (salário, extra...). Pode ser recorrente mensal.
class Income {
  final String id;
  String description;
  double amount;
  YearMonth startMonth;
  bool recurring;
  YearMonth? endMonth;
  Map<String, double> overrides;

  /// Dia do mês em que o dinheiro cai na conta.
  int payDay;

  /// Meses em que o recebimento já foi confirmado.
  Set<String> receivedMonths;

  Income({
    required this.id,
    required this.description,
    required this.amount,
    required this.startMonth,
    this.recurring = true,
    this.endMonth,
    Map<String, double>? overrides,
    this.payDay = 5,
    Set<String>? receivedMonths,
  })  : overrides = overrides ?? {},
        receivedMonths = receivedMonths ?? {};

  DateTime payDateIn(YearMonth ym) => ym.dateWithDay(payDay);

  double amountFor(YearMonth ym) {
    if (!recurring) return ym == startMonth ? (overrides[ym.key] ?? amount) : 0;
    if (ym < startMonth) return 0;
    if (endMonth != null && ym > endMonth!) return 0;
    return overrides[ym.key] ?? amount;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'description': description,
        'amount': amount,
        'startMonth': startMonth.key,
        'recurring': recurring,
        'endMonth': endMonth?.key,
        'overrides': overrides,
        'payDay': payDay,
        'receivedMonths': receivedMonths.toList(),
      };

  factory Income.fromJson(Map<String, dynamic> j) => Income(
        id: j['id'],
        description: j['description'],
        amount: (j['amount'] as num).toDouble(),
        startMonth: YearMonth.parse(j['startMonth']),
        recurring: j['recurring'] ?? true,
        endMonth: j['endMonth'] == null ? null : YearMonth.parse(j['endMonth']),
        overrides: _doubleMap(j['overrides']),
        payDay: j['payDay'] ?? 5,
        receivedMonths: ((j['receivedMonths'] as List?) ?? []).cast<String>().toSet(),
      );
}

/// Lançamento de gasto (fixo ou variável).
///
/// - Fixo recorrente: repete todo mês a partir do mês de cobrança da [date].
/// - Variável/fixo não recorrente: [installments] parcelas mensais (1 = à vista).
/// Se [cardId] estiver preenchido, o mês de cobrança segue a fatura do cartão.
class Expense {
  final String id;
  String description;
  ExpenseGroup group;
  String categoryId;

  /// Valor mensal (fixo recorrente) ou valor de CADA parcela.
  double amount;

  /// Data da compra / primeiro lançamento.
  DateTime date;
  String? cardId;
  int installments;
  bool recurring;
  YearMonth? endMonth;

  /// Ajuste de valor em um mês específico (fixo recorrente).
  Map<String, double> overrides;

  /// Meses marcados como pagos.
  Set<String> paidMonths;
  String notes;

  /// Mês de VENCIMENTO da fatura da 1ª parcela definido explicitamente (ex.: importado da fatura).
  /// Se o cartão é pago antes do vencimento, o gasto sai do caixa no mês anterior (ver billing.dart).
  /// Quando nulo, é calculado a partir da [date] e do cartão.
  YearMonth? chargeStart;

  /// Identificador de importação, usado para não importar o mesmo lançamento duas vezes.
  String? importKey;

  Expense({
    required this.id,
    required this.description,
    required this.group,
    required this.categoryId,
    required this.amount,
    required this.date,
    this.cardId,
    this.installments = 1,
    this.recurring = false,
    this.endMonth,
    Map<String, double>? overrides,
    Set<String>? paidMonths,
    this.notes = '',
    this.chargeStart,
    this.importKey,
  })  : overrides = overrides ?? {},
        paidMonths = paidMonths ?? {};

  /// Categoria vazia = "Sem categoria".
  static const uncategorized = '';

  bool get isUncategorized => categoryId == uncategorized;

  double get totalAmount => recurring ? amount : amount * installments;

  Map<String, dynamic> toJson() => {
        'id': id,
        'description': description,
        'group': group.name,
        'categoryId': categoryId,
        'amount': amount,
        'date': date.toIso8601String(),
        'cardId': cardId,
        'installments': installments,
        'recurring': recurring,
        'endMonth': endMonth?.key,
        'overrides': overrides,
        'paidMonths': paidMonths.toList(),
        'notes': notes,
        if (chargeStart != null) 'chargeStart': chargeStart!.key,
        if (importKey != null) 'importKey': importKey,
      };

  factory Expense.fromJson(Map<String, dynamic> j) => Expense(
        id: j['id'],
        description: j['description'],
        group: ExpenseGroup.values.byName(j['group']),
        categoryId: j['categoryId'],
        amount: (j['amount'] as num).toDouble(),
        date: DateTime.parse(j['date']),
        cardId: j['cardId'],
        installments: j['installments'] ?? 1,
        recurring: j['recurring'] ?? false,
        endMonth: j['endMonth'] == null ? null : YearMonth.parse(j['endMonth']),
        overrides: _doubleMap(j['overrides']),
        paidMonths: ((j['paidMonths'] as List?) ?? []).cast<String>().toSet(),
        notes: j['notes'] ?? '',
        chargeStart: j['chargeStart'] == null ? null : YearMonth.parse(j['chargeStart']),
        importKey: j['importKey'],
      );
}

/// Dívida parcelada (financiamento, empréstimo, acordo...).
class Debt {
  final String id;
  String name;
  String creditor;

  /// Valor da parcela. Em financiamento, é só a parcela do mês em que foi salvo (para versões antigas do app
  /// lerem o backup): use [plannedFor], que segue a tabela do contrato.
  double monthlyPayment;
  int totalInstallments;

  /// Mês em que a parcela 1 foi/será paga.
  YearMonth firstMonth;

  /// Valor pago de fato em um mês (se diferente da parcela prevista).
  Map<String, double> paidAmounts;
  String notes;

  /// Dia de vencimento da parcela.
  int dueDay;

  /// Meses em que a parcela foi marcada como paga.
  Set<String> paidMonths;

  /// Contrato do financiamento (null = parcela fixa informada).
  Financing? financing;

  Debt({
    required this.id,
    required this.name,
    this.creditor = '',
    required this.monthlyPayment,
    required this.totalInstallments,
    required this.firstMonth,
    Map<String, double>? paidAmounts,
    this.notes = '',
    this.dueDay = 10,
    Set<String>? paidMonths,
    this.financing,
  })  : paidAmounts = paidAmounts ?? {},
        paidMonths = paidMonths ?? {};

  List<FinancingRow>? _schedule;
  Object? _scheduleKey;

  /// Tabela do financiamento, parcela a parcela (vazia se a dívida tem parcela fixa).
  List<FinancingRow> get schedule {
    final f = financing;
    if (f == null) return const [];
    final key = (
      (f.principal, f.system, f.rate, f.rateIsMonthly, f.correction, f.fees, f.balance, f.balanceMonth, f.extras.length),
      totalInstallments,
      firstMonth,
    );
    if (key != _scheduleKey) {
      _schedule = f.schedule(firstMonth, totalInstallments);
      _scheduleKey = key;
    }
    return _schedule!;
  }

  FinancingRow? rowAt(YearMonth ym) => schedule.elementAtOrNull(_index(ym));

  /// Posição de [ym] na tabela, ou uma posição que não existe (o elementAtOrNull não aceita negativo).
  int _index(YearMonth ym) => ym < firstMonth ? totalInstallments : ym.diff(firstMonth);

  /// Quantas parcelas serão pagas: menos que [totalInstallments] só com amortização simulada que reduz o prazo.
  int get installmentCount => financing == null ? totalInstallments : schedule.length;

  YearMonth get lastMonth => firstMonth.add(installmentCount - 1);

  /// Número da parcela (1..N) que cai em [ym], ou null se fora do período.
  int? installmentAt(YearMonth ym) {
    final n = ym.diff(firstMonth) + 1;
    return (n >= 1 && n <= installmentCount) ? n : null;
  }

  /// Parcela prevista em [ym] (mais a amortização extra, no simulador).
  double plannedFor(YearMonth ym) {
    if (installmentAt(ym) == null) return 0;
    if (financing == null) return monthlyPayment;
    final r = rowAt(ym)!;
    return r.payment + r.extra;
  }

  /// O que sai em [ym]: o valor informado em "Paguei outro valor" ou, sem ele, a parcela prevista
  /// (mais a amortização extra, no simulador).
  double actualFor(YearMonth ym) {
    final paid = paidAmounts[ym.key];
    if (paid == null || installmentAt(ym) == null) return plannedFor(ym);
    return financing == null ? paid : paid + rowAt(ym)!.extra;
  }

  /// Parcelas já pagas considerando [ref] como mês atual (a parcela do mês conta como paga).
  int paidCount(YearMonth ref) => (ref.diff(firstMonth) + 1).clamp(0, installmentCount);

  int remainingCount(YearMonth ref) => installmentCount - paidCount(ref);

  /// Soma das parcelas que faltam depois de [ref] (em financiamento, com os juros que ainda vão ser cobrados).
  double remainingBalance(YearMonth ref) => financing == null
      ? remainingCount(ref) * monthlyPayment
      : schedule.skip(paidCount(ref)).fold(0.0, (s, r) => s + r.payment + r.extra);

  /// Saldo devedor do financiamento depois da parcela de [ref]: quanto custaria quitar, sem os juros futuros.
  double outstandingAfter(YearMonth ref) {
    final f = financing;
    if (f == null) return remainingBalance(ref);
    if (ref < firstMonth) return f.balanceMonth == firstMonth.add(-1) ? f.balance ?? f.principal : f.principal;
    return rowAt(ref)?.balance ?? 0;
  }

  double get totalAmount => financing == null
      ? monthlyPayment * totalInstallments
      : schedule.fold(0.0, (s, r) => s + r.payment + r.extra);

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'creditor': creditor,
        'monthlyPayment': monthlyPayment,
        'totalInstallments': totalInstallments,
        'firstMonth': firstMonth.key,
        'paidAmounts': paidAmounts,
        'notes': notes,
        'dueDay': dueDay,
        'paidMonths': paidMonths.toList(),
        if (financing != null) 'financing': financing!.toJson(),
      };

  factory Debt.fromJson(Map<String, dynamic> j) => Debt(
        id: j['id'],
        name: j['name'],
        creditor: j['creditor'] ?? '',
        monthlyPayment: (j['monthlyPayment'] as num).toDouble(),
        totalInstallments: j['totalInstallments'],
        firstMonth: YearMonth.parse(j['firstMonth']),
        paidAmounts: _doubleMap(j['paidAmounts']),
        notes: j['notes'] ?? '',
        dueDay: j['dueDay'] ?? 10,
        paidMonths: ((j['paidMonths'] as List?) ?? []).cast<String>().toSet(),
        financing: j['financing'] == null ? null : Financing.fromJson((j['financing'] as Map).cast<String, dynamic>()),
      );
}

const investmentTypes = [
  'Renda fixa (CDB/LCI/LCA)',
  'Tesouro Direto',
  'Ações',
  'FIIs',
  'ETFs',
  'Previdência',
  'Cripto',
  'Reserva de emergência',
  'Outros',
];

/// Um aporte feito em um investimento.
class Contribution {
  final String id;
  DateTime date;
  double amount;

  Contribution({required this.id, required this.date, required this.amount});

  YearMonth get month => YearMonth.fromDate(date);

  Map<String, dynamic> toJson() => {'id': id, 'date': date.toIso8601String(), 'amount': amount};

  factory Contribution.fromJson(Map<String, dynamic> j) =>
      Contribution(id: j['id'], date: DateTime.parse(j['date']), amount: (j['amount'] as num).toDouble());
}

/// Investimento com aportes e saldos informados mês a mês.
class Investment {
  final String id;
  String name;
  String type;

  /// Rentabilidade esperada ao ano (0.12 = 12% a.a.), usada em projeções.
  double expectedAnnualRate;

  /// Aporte mensal planejado (orçamento).
  double plannedMonthlyContribution;

  /// Valor que já existia quando o investimento foi cadastrado.
  double initialAmount;
  YearMonth startMonth;

  /// Aportes feitos (vários por mês, cada um com a data).
  final List<Contribution> _deposits;

  /// Total aportado por mês ("2026-12" → valor), calculado a partir dos aportes.
  Map<String, double>? _totals;

  /// Saldo informado (extrato) ao fim de cada mês.
  Map<String, double> balances;

  /// Resgates por mês (dinheiro que sai da aplicação e volta para a conta).
  Map<String, double> withdrawals;

  /// Último mês com aporte planejado (null = sem fim). Usado pelas caixinhas de planos de compra.
  YearMonth? plannedUntil;

  Investment({
    required this.id,
    required this.name,
    required this.type,
    required this.expectedAnnualRate,
    this.plannedMonthlyContribution = 0,
    this.initialAmount = 0,
    required this.startMonth,
    List<Contribution>? deposits,
    Map<String, double>? contributions,
    Map<String, double>? balances,
    Map<String, double>? withdrawals,
    this.plannedUntil,
  })  : _deposits = [
          ...?deposits,
          // Formato antigo: um total por mês, sem data → vira um aporte no dia 1.
          for (final e in (contributions ?? const <String, double>{}).entries)
            if (e.value != 0) Contribution(id: 'm-${e.key}', date: YearMonth.parse(e.key).firstDay, amount: e.value),
        ],
        balances = balances ?? {},
        withdrawals = withdrawals ?? {};

  /// Aportes em ordem de data.
  List<Contribution> get deposits => List.unmodifiable([..._deposits]..sort((a, b) => a.date.compareTo(b.date)));

  List<Contribution> depositsIn(YearMonth ym) => deposits.where((d) => d.month == ym).toList();

  /// Total aportado por mês. Não altere este mapa: use [addDeposit], [removeDeposit] ou [setMonthTotal].
  Map<String, double> get contributions => _totals ??= () {
        final m = <String, double>{};
        for (final d in _deposits) {
          m[d.month.key] = (m[d.month.key] ?? 0) + d.amount;
        }
        return Map<String, double>.unmodifiable(m);
      }();

  void addDeposit(Contribution c) {
    _deposits.add(c);
    _totals = null;
  }

  void removeDeposit(String id) {
    _deposits.removeWhere((d) => d.id == id);
    _totals = null;
  }

  void updateDeposit(String id, {DateTime? date, double? amount}) {
    final d = _deposits.firstWhere((d) => d.id == id);
    if (date != null) d.date = date;
    if (amount != null) d.amount = amount;
    _totals = null;
  }

  /// Aporte planejado em [ym].
  double plannedFor(YearMonth ym) =>
      ym >= startMonth && (plannedUntil == null || ym <= plannedUntil!) ? plannedMonthlyContribution : 0;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'type': type,
        'expectedAnnualRate': expectedAnnualRate,
        'plannedMonthlyContribution': plannedMonthlyContribution,
        'initialAmount': initialAmount,
        'startMonth': startMonth.key,
        'deposits': deposits.map((d) => d.toJson()).toList(),
        // Totais por mês: mantidos para versões antigas do app conseguirem ler o backup.
        'contributions': contributions,
        'balances': balances,
        if (withdrawals.isNotEmpty) 'withdrawals': withdrawals,
        if (plannedUntil != null) 'plannedUntil': plannedUntil!.key,
      };

  factory Investment.fromJson(Map<String, dynamic> j) => Investment(
        id: j['id'],
        name: j['name'],
        type: j['type'],
        expectedAnnualRate: (j['expectedAnnualRate'] as num).toDouble(),
        plannedMonthlyContribution: (j['plannedMonthlyContribution'] as num?)?.toDouble() ?? 0,
        initialAmount: (j['initialAmount'] as num?)?.toDouble() ?? 0,
        startMonth: YearMonth.parse(j['startMonth']),
        deposits: j['deposits'] == null
            ? null
            : [for (final d in j['deposits'] as List) Contribution.fromJson(Map<String, dynamic>.from(d))],
        contributions: j['deposits'] == null ? _doubleMap(j['contributions']) : null,
        balances: _doubleMap(j['balances']),
        withdrawals: _doubleMap(j['withdrawals']),
        plannedUntil: j['plannedUntil'] == null ? null : YearMonth.parse(j['plannedUntil']),
      );
}

/// Compra planejada (viagem, notebook...), paga à vista ou parcelada,
/// com uma caixinha (investimento) opcional para juntar o dinheiro antes.
class PurchasePlan {
  /// Categoria de gasto onde as compras planejadas entram. O orçamento dela vem dos planos.
  static const categoryId = 'compras-planejadas';
  static const categoryName = 'Compras planejadas';

  final String id;
  String name;

  /// Preço cheio (o valor parcelado).
  double amount;

  /// Desconto para pagar à vista (0.05 = 5%).
  double cashDiscount;

  /// Data prevista da compra (ou a data real, depois de comprado).
  DateTime date;

  /// 1 = à vista.
  int installments;
  String? cardId;

  /// Investimento usado como caixinha para juntar o dinheiro.
  String? savingsId;
  String notes;

  // ---- Depois da compra ----
  /// Lançamento de gasto criado na compra (null = ainda não comprado).
  String? expenseId;

  /// Valor pago de fato.
  double? paidTotal;

  /// Quanto da caixinha paga a compra (abatido proporcionalmente em cada parcela).
  double savingsUsed;

  /// Resgates lançados na caixinha por esta compra, por mês.
  Map<String, double> withdrawals;

  PurchasePlan({
    required this.id,
    required this.name,
    required this.amount,
    this.cashDiscount = 0,
    required this.date,
    this.installments = 1,
    this.cardId,
    this.savingsId,
    this.notes = '',
    this.expenseId,
    this.paidTotal,
    this.savingsUsed = 0,
    Map<String, double>? withdrawals,
  }) : withdrawals = withdrawals ?? {};

  bool get bought => expenseId != null;
  bool get isCash => installments <= 1;

  /// Preço para a forma de pagamento escolhida (à vista com desconto).
  double get plannedPrice => priceFor(installments);
  double priceFor(int n) => n <= 1 ? amount * (1 - cashDiscount) : amount;

  /// Preço efetivo: o pago (se comprado) ou o planejado.
  double get price => paidTotal ?? plannedPrice;

  YearMonth get purchaseMonth => YearMonth.fromDate(date);

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'amount': amount,
        'cashDiscount': cashDiscount,
        'date': date.toIso8601String(),
        'installments': installments,
        'cardId': cardId,
        'savingsId': savingsId,
        'notes': notes,
        'expenseId': expenseId,
        'paidTotal': paidTotal,
        'savingsUsed': savingsUsed,
        'withdrawals': withdrawals,
      };

  factory PurchasePlan.fromJson(Map<String, dynamic> j) => PurchasePlan(
        id: j['id'],
        name: j['name'],
        amount: (j['amount'] as num).toDouble(),
        cashDiscount: (j['cashDiscount'] as num?)?.toDouble() ?? 0,
        date: DateTime.parse(j['date']),
        installments: j['installments'] ?? 1,
        cardId: j['cardId'],
        savingsId: j['savingsId'],
        notes: j['notes'] ?? '',
        expenseId: j['expenseId'],
        paidTotal: (j['paidTotal'] as num?)?.toDouble(),
        savingsUsed: (j['savingsUsed'] as num?)?.toDouble() ?? 0,
        withdrawals: _doubleMap(j['withdrawals']),
      );
}

class Settings {
  /// Inflação anual estimada (para valores reais nas simulações).
  double inflationRate;

  /// Ano de nascimento (para o simulador de independência financeira).
  int? birthYear;

  /// Tema: 'system' (segue o computador), 'light' ou 'dark'.
  String themeMode;

  /// Quando o backup foi copiado pela última vez.
  DateTime? lastBackup;

  /// Lista "Primeiros passos" do Início encerrada (concluída ou "Já conheço tudo"). Não volta sozinha.
  bool firstStepsDone;

  /// Lista "Primeiros passos" escondida por agora: o Início mostra só uma linha para reabrir.
  bool firstStepsHidden;

  /// Passos marcados à mão como feitos (ex.: "não tenho cartão"). Os demais vêm dos dados.
  Set<String> firstStepsChecked;

  /// Balões de ajuda das telas desligados.
  bool tipsOff;

  /// Telas cujo tour de balões já foi visto (ou pulado).
  Set<String> toursSeen;

  /// Assistente inicial concluído ou deixado para depois (não aparece de novo).
  bool onboardingDone;

  /// Dados de exemplo (fictícios) carregados pelo assistente: mostra o aviso e esconde os Primeiros passos.
  bool exampleData;

  Settings({
    this.inflationRate = 0.045,
    this.birthYear,
    this.themeMode = 'system',
    this.lastBackup,
    this.firstStepsDone = false,
    this.firstStepsHidden = false,
    Set<String>? firstStepsChecked,
    Set<String>? toursSeen,
    this.tipsOff = false,
    this.onboardingDone = false,
    this.exampleData = false,
  })  : firstStepsChecked = firstStepsChecked ?? {},
        toursSeen = toursSeen ?? {};

  Map<String, dynamic> toJson() => {
        'inflationRate': inflationRate,
        'birthYear': birthYear,
        'themeMode': themeMode,
        if (lastBackup != null) 'lastBackup': lastBackup!.toIso8601String(),
        if (firstStepsDone) 'firstStepsDone': true,
        if (firstStepsHidden) 'firstStepsHidden': true,
        if (firstStepsChecked.isNotEmpty) 'firstStepsChecked': firstStepsChecked.toList()..sort(),
        if (toursSeen.isNotEmpty) 'toursSeen': toursSeen.toList()..sort(),
        if (tipsOff) 'tipsOff': true,
        if (onboardingDone) 'onboardingDone': true,
        if (exampleData) 'exampleData': true,
      };

  factory Settings.fromJson(Map<String, dynamic>? j) => Settings(
        inflationRate: (j?['inflationRate'] as num?)?.toDouble() ?? 0.045,
        birthYear: j?['birthYear'] as int?,
        themeMode: switch (j?['themeMode']) { 'light' => 'light', 'dark' => 'dark', _ => 'system' },
        lastBackup: DateTime.tryParse(j?['lastBackup'] as String? ?? ''),
        firstStepsDone: j?['firstStepsDone'] == true,
        firstStepsHidden: j?['firstStepsHidden'] == true,
        firstStepsChecked: ((j?['firstStepsChecked'] as List?) ?? []).whereType<String>().toSet(),
        toursSeen: ((j?['toursSeen'] as List?) ?? []).whereType<String>().toSet(),
        tipsOff: j?['tipsOff'] == true,
        onboardingDone: j?['onboardingDone'] == true,
        exampleData: j?['exampleData'] == true,
      );
}

class AppData {
  List<Category> categories;
  List<CreditCard> cards;
  List<Income> incomes;
  List<Expense> expenses;
  List<Debt> debts;
  List<Investment> investments;
  List<PurchasePlan> plans;
  Settings settings;

  /// Saldo da conta corrente no início do mês ("2026-12" → valor), informado pelo usuário.
  /// Meses sem valor herdam o saldo do mês anterior + o resultado real dele.
  Map<String, double> openingBalances;

  AppData({
    List<Category>? categories,
    List<CreditCard>? cards,
    List<Income>? incomes,
    List<Expense>? expenses,
    List<Debt>? debts,
    List<Investment>? investments,
    List<PurchasePlan>? plans,
    Settings? settings,
    Map<String, double>? openingBalances,
  })  : openingBalances = openingBalances ?? {},
        categories = categories ?? [],
        cards = cards ?? [],
        incomes = incomes ?? [],
        expenses = expenses ?? [],
        debts = debts ?? [],
        investments = investments ?? [],
        plans = plans ?? [],
        settings = settings ?? Settings();

  static const schemaVersion = 1;

  Map<String, dynamic> toJson() => {
        'version': schemaVersion,
        'categories': categories.map((e) => e.toJson()).toList(),
        'cards': cards.map((e) => e.toJson()).toList(),
        'incomes': incomes.map((e) => e.toJson()).toList(),
        'expenses': expenses.map((e) => e.toJson()).toList(),
        'debts': debts.map((e) => e.toJson()).toList(),
        'investments': investments.map((e) => e.toJson()).toList(),
        'plans': plans.map((e) => e.toJson()).toList(),
        'settings': settings.toJson(),
        'openingBalances': openingBalances,
      };

  factory AppData.fromJson(Map<String, dynamic> j) {
    List<T> list<T>(String k, T Function(Map<String, dynamic>) f) =>
        ((j[k] as List?) ?? []).map((e) => f(Map<String, dynamic>.from(e))).toList();
    return AppData(
      categories: list('categories', Category.fromJson),
      cards: list('cards', CreditCard.fromJson),
      incomes: list('incomes', Income.fromJson),
      expenses: list('expenses', Expense.fromJson),
      debts: list('debts', Debt.fromJson),
      investments: list('investments', Investment.fromJson),
      plans: list('plans', PurchasePlan.fromJson),
      settings: Settings.fromJson(j['settings'] == null ? null : Map<String, dynamic>.from(j['settings'])),
      openingBalances: _openingBalances(j),
    );
  }

  /// Saldos iniciais do backup. Backups até a 1.9 tinham também "Saldo em conta hoje" (settings.currentCash),
  /// que a projeção usava como saldo do início do mês atual: sem nenhum saldo inicial informado, ele vira o
  /// saldo inicial do mês atual; com algum informado, é descartado (o saldo inicial é a única fonte).
  static Map<String, double> _openingBalances(Map<String, dynamic> j) {
    final out = <String, double>{
      for (final e in ((j['openingBalances'] as Map?) ?? {}).entries) '${e.key}': (e.value as num).toDouble(),
    };
    final legacy = ((j['settings'] as Map?)?['currentCash'] as num?)?.toDouble() ?? 0;
    if (out.isEmpty && legacy != 0) out[YearMonth.now().key] = legacy;
    return out;
  }
}
