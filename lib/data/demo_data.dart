import '../logic/financing.dart';
import '../models/models.dart';
import '../utils/month.dart';

/// Dados FICTÍCIOS do modo "Explorar com dados de exemplo" e das capturas do README. As datas são relativas
/// ao mês atual ([now]), então o exemplo está sempre "em dia". Nenhum nome, valor ou loja é de verdade.
AppData demoData({YearMonth? now}) {
  final cur = now ?? YearMonth.now();
  DateTime d(int monthOffset, int day) {
    final m = cur.add(monthOffset);
    return DateTime(m.year, m.month, day);
  }

  String k(int monthOffset) => cur.add(monthOffset).key;

  var n = 0;
  String id() => 'demo${n++}';
  Category cat(String name, ExpenseGroup g, int color, double budget) =>
      Category(id: name, name: name, group: g, color: color, monthlyBudget: budget);
  final fixed = ExpenseGroup.fixed, variable = ExpenseGroup.variable;

  Expense bill(String desc, String c, double v, int day, {Set<int> paid = const {}, String? card}) => Expense(
    id: id(),
    description: desc,
    group: fixed,
    categoryId: c,
    amount: v,
    date: d(-6, day),
    cardId: card,
    recurring: true,
    paidMonths: {for (final p in paid) k(p)},
  );
  Expense buy(String desc, String c, double v, DateTime date, String? card, {int installments = 1}) => Expense(
    id: id(),
    description: desc,
    group: variable,
    categoryId: c,
    amount: v,
    date: date,
    cardId: card,
    installments: installments,
  );

  return AppData(
    categories: [
      cat('Moradia', fixed, 0xFF5C6BC0, 2300),
      cat('Contas da casa', fixed, 0xFF26A69A, 400),
      cat('Saúde', fixed, 0xFFEF5350, 300),
      cat('Educação', fixed, 0xFF8D6E63, 200),
      cat('Assinaturas', fixed, 0xFFAB47BC, 120),
      cat('Mercado', variable, 0xFFFFA726, 900),
      cat('Restaurantes e delivery', variable, 0xFFEC407A, 400),
      cat('Lazer', variable, 0xFF42A5F5, 300),
      cat('Compras', variable, 0xFF7E57C2, 600),
      cat('Transporte e apps', variable, 0xFF66BB6A, 350),
    ],
    cards: [
      CreditCard(id: 'nu', name: 'Nubank', closingDay: 3, dueDay: 10, color: 0xFF8A05BE, paidMonths: {k(-1)}),
      CreditCard(id: 'inter', name: 'Inter', closingDay: 5, dueDay: 12, color: 0xFFFF7A00, paidMonths: {k(-1)}),
    ],
    incomes: [
      Income(id: id(), description: 'Salário', amount: 9200, startMonth: cur.add(-6), payDay: 5, receivedMonths: {k(-1), k(0)}),
      Income(id: id(), description: 'Freela de design', amount: 1200, startMonth: cur, recurring: false, payDay: 20),
    ],
    expenses: [
      bill('Aluguel', 'Moradia', 1800, 10, paid: {-1}),
      bill('Condomínio', 'Moradia', 380, 8, paid: {-1, 0}),
      bill('Energia', 'Contas da casa', 210, 3, paid: {-1}),
      bill('Internet', 'Contas da casa', 110, 20, paid: {-1}),
      bill('Academia', 'Saúde', 99, 5, paid: {-1, 0}),
      bill('Streaming de vídeo', 'Assinaturas', 55.9, 15, card: 'nu'),
      bill('Streaming de música', 'Assinaturas', 21.9, 18, card: 'inter'),
      buy('Supermercado', 'Mercado', 412.3, d(-1, 15), 'nu'),
      buy('Feira', 'Mercado', 86.5, d(-1, 22), 'inter'),
      buy('Padaria', 'Mercado', 38, d(-1, 28), 'inter'),
      buy('Restaurante', 'Restaurantes e delivery', 132, d(-1, 20), 'nu'),
      buy('Delivery', 'Restaurantes e delivery', 64.9, d(-1, 25), 'inter'),
      buy('Cinema', 'Lazer', 58, d(-1, 23), 'nu'),
      buy('Notebook', 'Compras', 389.9, d(-6, 12), 'nu', installments: 10),
      buy('Tênis de corrida', 'Compras', 133.3, d(-2, 18), 'inter', installments: 3),
      buy('Combustível', 'Transporte e apps', 180, d(-1, 29), 'inter'),
      buy('Corrida de app', 'Transporte e apps', 42.7, d(-1, 27), 'nu'),
      buy('Curso de inglês (boleto)', 'Educação', 150, d(-3, 15), null, installments: 6)..group = fixed,
      // Vindos da importação da fatura, ainda sem categoria.
      buy('PAG*LOJA EXEMPLO', Expense.uncategorized, 74.9, d(-1, 29), 'nu'),
      buy('IFD*LANCHONETE', Expense.uncategorized, 45.8, d(-1, 26), 'nu'),
    ],
    debts: [
      Debt(
        id: id(),
        name: 'Financiamento do carro',
        creditor: 'Banco Exemplo',
        monthlyPayment: 890,
        totalInstallments: 48,
        firstMonth: cur.add(-21),
        dueDay: 20,
        paidMonths: {k(-1)},
        // 48 parcelas a 1,5% ao mês: dá os mesmos R$ 890,00.
        financing: Financing(principal: 30298, system: AmortizationSystem.price, rate: 0.015, rateIsMonthly: true),
      ),
      Debt(
        id: id(),
        name: 'Empréstimo pessoal',
        creditor: 'Financeira Exemplo',
        monthlyPayment: 420,
        totalInstallments: 12,
        firstMonth: cur.add(-8),
        dueDay: 25,
        paidMonths: {k(-1)},
      ),
    ],
    investments: [
      Investment(
        id: id(),
        name: 'Reserva de emergência',
        type: 'Tesouro Selic',
        expectedAnnualRate: 0.11,
        plannedMonthlyContribution: 800,
        initialAmount: 12000,
        startMonth: cur.add(-6),
        contributions: {for (var i = -6; i <= 0; i++) k(i): 800},
        balances: {
          k(-6): 12904.4, k(-5): 13816.2, k(-4): 14736.1, k(-3): 15664.3, k(-2): 16600.9, k(-1): 17546.0, //
        },
      ),
      Investment(
        id: id(),
        name: 'Fundos imobiliários',
        type: 'FIIs',
        expectedAnnualRate: 0.10,
        plannedMonthlyContribution: 500,
        initialAmount: 5000,
        startMonth: cur.add(-6),
        contributions: {for (var i = -6; i <= 0; i++) k(i): 500},
        balances: {k(-6): 5548, k(-5): 6012.5, k(-4): 6590.2, k(-3): 7020.8, k(-2): 7611.4, k(-1): 8180.9},
      ),
      Investment(
        id: id(),
        name: 'CDB 2029',
        type: 'Renda fixa',
        expectedAnnualRate: 0.125,
        plannedMonthlyContribution: 200,
        initialAmount: 3000,
        startMonth: cur.add(-3),
        contributions: {for (var i = -3; i <= 0; i++) k(i): 200},
        balances: {k(-3): 3229.4, k(-2): 3461.9, k(-1): 3697.6},
      ),
      // Caixinhas dos planos de compra.
      Investment(
        id: 'cx-viagem',
        name: 'Caixinha Viagem',
        type: 'Renda fixa (CDB/LCI/LCA)',
        expectedAnnualRate: 0.14,
        initialAmount: 1500,
        startMonth: cur.add(-2),
        contributions: {k(-2): 450, k(-1): 450},
      ),
      Investment(
        id: 'cx-sofa',
        name: 'Caixinha Sofá',
        type: 'Renda fixa (CDB/LCI/LCA)',
        expectedAnnualRate: 0.14,
        initialAmount: 1200,
        startMonth: cur.add(-4),
      ),
    ],
    plans: [
      PurchasePlan(
        id: 'plano-viagem',
        name: 'Viagem de férias',
        amount: 6000,
        date: d(7, 15),
        installments: 6,
        cardId: 'nu',
        savingsId: 'cx-viagem',
      ),
      PurchasePlan(id: 'plano-notebook', name: 'Notebook novo', amount: 4800, cashDiscount: 0.05, date: d(4, 10)),
      PurchasePlan(
        id: 'plano-sofa',
        name: 'Sofá da sala',
        amount: 2400,
        date: d(-1, 8),
        installments: 4,
        cardId: 'inter',
        savingsId: 'cx-sofa',
      ),
    ],
    // Já passou pelo assistente e pelos Primeiros passos: o exemplo mostra o app em uso.
    settings: Settings(birthYear: 1995, onboardingDone: true, firstStepsDone: true),
    openingBalances: {k(0): 5000},
  );
}
