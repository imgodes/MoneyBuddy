// Leitura de faturas de cartão exportadas pelos bancos.
//
// Formatos suportados:
//  - Nubank: CSV "date,title,amount" (exportado pelo app/site).
//  - Inter: PDF da fatura (o texto é extraído antes e passado para [InterStatementParser]).
//  - Mercado Pago: PDF da fatura do cartão ([MercadoPagoStatementParser]).
//  - Itaú: PDF da fatura ([ItauStatementParser]) e a planilha .xlsx de lançamentos, inclusive da
//    fatura ainda aberta ([ItauXlsxParser]; a planilha é lida antes por xlsx_reader.dart).
//
// Os parsers são puros (sem Flutter/IO) para serem testáveis.

import '../utils/month.dart';

enum ItemKind {
  /// Compra / cobrança normal.
  purchase,

  /// Encargos (juros, multa, IOF de atraso).
  fee,

  /// Estorno / crédito na fatura.
  refund,

  /// Pagamento da fatura anterior — nunca é importado.
  payment,

  /// Saldo trazido da fatura anterior — importar duplicaria gastos.
  carriedBalance,
}

class StatementItem {
  final DateTime date;
  final String description;

  /// Descrição sem o sufixo de parcela, usada para agrupar parcelas do mesmo item.
  final String baseDescription;

  /// Valor lançado nesta fatura (positivo = gasto, negativo = crédito).
  final double amount;
  final int? installment;
  final int? installments;
  final ItemKind kind;

  /// Final do cartão (quando a fatura informa), ex.: "1234".
  final String? cardSuffix;

  const StatementItem({
    required this.date,
    required this.description,
    required this.baseDescription,
    required this.amount,
    required this.kind,
    this.installment,
    this.installments,
    this.cardSuffix,
  });

  bool get isInstallment => installments != null && installments! > 1;

  /// Importado por padrão? Pagamentos e saldo anterior nunca; estornos ficam a critério do usuário.
  bool get selectedByDefault => kind == ItemKind.purchase || kind == ItemKind.fee;

  bool get importable => kind != ItemKind.payment;
}

class ParsedStatement {
  final String bank;
  final List<StatementItem> items;

  /// Vencimento informado na fatura (Inter, Itaú, Mercado Pago). Nubank CSV não traz.
  final DateTime? dueDate;

  /// Total da fatura informado no documento (para conferência).
  final double? total;

  /// Fatura ainda aberta (parcial): novos lançamentos podem aparecer até o fechamento.
  final bool isOpen;

  /// Data de fechamento informada no documento.
  final DateTime? closingDate;

  const ParsedStatement({
    required this.bank,
    required this.items,
    this.dueDate,
    this.total,
    this.isOpen = false,
    this.closingDate,
  });

  YearMonth? get dueMonth => dueDate == null ? null : YearMonth.fromDate(dueDate!);
}

class StatementFormatException implements Exception {
  final String message;
  StatementFormatException(this.message);
  @override
  String toString() => message;
}

// ---------------------------------------------------------------------------
// Utilidades

/// "1.234,56" / "- 2.434,21" / "R$ 10,00" → double.
double parseBrAmount(String s) {
  var t = s.replaceAll('R\$', '').replaceAll(' ', '').replaceAll(' ', '').trim();
  var negative = false;
  if (t.startsWith('-')) {
    negative = true;
    t = t.substring(1);
  } else if (t.startsWith('+')) {
    t = t.substring(1);
  }
  t = t.replaceAll('.', '').replaceAll(',', '.');
  final v = double.parse(t);
  return negative ? -v : v;
}

final _installmentPatterns = <RegExp>[
  // "Loja - Parcela 6/10", "Loja (Parcela 09 de 10)"
  RegExp(r'^(.*?)[\s\-–(]*Parcela\s+(\d{1,3})\s*(?:/|de)\s*(\d{1,3})\)?\s*$', caseSensitive: false),
  // "Loja - NuPay - 7/12", "Loja 3/10"
  RegExp(r'^(.*?)[\s\-–]+(\d{1,3})\s*/\s*(\d{1,3})\s*$'),
];

/// Separa "Descrição - 3/10" em (descrição base, 3, 10).
(String, int?, int?) splitInstallment(String description) {
  final d = description.trim();
  for (final re in _installmentPatterns) {
    final m = re.firstMatch(d);
    if (m != null) {
      final i = int.parse(m.group(2)!);
      final n = int.parse(m.group(3)!);
      if (i >= 1 && n >= 1 && i <= n && n <= 120) {
        return (m.group(1)!.trim().replaceAll(RegExp(r'[\s\-–]+$'), ''), i, n);
      }
    }
  }
  return (d, null, null);
}

ItemKind _classify(String description, double amount) {
  final d = description.toLowerCase();
  if (d.contains('pagamento recebido') ||
      d.contains('pagamento on line') ||
      d.contains('pagamento online') ||
      d.startsWith('pagamento de fatura') ||
      d == 'pagamento') {
    return ItemKind.payment;
  }
  if (d.contains('pendente do mês anterior') || d.contains('pendente do mes anterior') || d.contains('saldo anterior')) {
    return ItemKind.carriedBalance;
  }
  if (amount < 0) return ItemKind.refund;
  if (RegExp(r'(juros|multa|iof) (por|de) (fatura|atraso)|encargos|juros de mora|juros rotativ').hasMatch(d)) {
    return ItemKind.fee;
  }
  return ItemKind.purchase;
}

// ---------------------------------------------------------------------------
// Nubank (CSV)

class NubankCsvParser {
  static bool looksLike(String content) {
    final first = content.trimLeft().split(RegExp(r'\r?\n')).first.toLowerCase().replaceAll(' ', '');
    return first == 'date,title,amount';
  }

  static ParsedStatement parse(String content) {
    if (!looksLike(content)) {
      throw StatementFormatException('CSV não parece ser do Nubank (cabeçalho esperado: date,title,amount).');
    }
    final lines = content.replaceFirst('﻿', '').split(RegExp(r'\r?\n')).skip(1);
    final items = <StatementItem>[];
    for (final raw in lines) {
      if (raw.trim().isEmpty) continue;
      final cols = _splitCsvLine(raw);
      if (cols.length < 3) continue;
      final date = DateTime.tryParse(cols[0].trim());
      if (date == null) continue;
      final title = cols[1].trim();
      final amountText = cols.sublist(2).join(',').trim();
      final double amount;
      try {
        amount = _parseNubankAmount(amountText);
      } catch (_) {
        continue;
      }
      final (base, i, n) = splitInstallment(title);
      items.add(
        StatementItem(
          date: date,
          description: title,
          baseDescription: base,
          amount: amount,
          installment: i,
          installments: n,
          kind: _classify(title, amount),
        ),
      );
    }
    if (items.isEmpty) throw StatementFormatException('Nenhum lançamento encontrado no CSV.');
    return ParsedStatement(bank: 'Nubank', items: items);
  }

  /// O Nubank já exportou valores "69,90" (vírgula, entre aspas) e "69.90" (ponto).
  static double _parseNubankAmount(String s) {
    final t = s.replaceAll(' ', '');
    if (t.contains(',')) return parseBrAmount(t);
    return double.parse(t);
  }

  static List<String> _splitCsvLine(String line) {
    final out = <String>[];
    final sb = StringBuffer();
    var quoted = false;
    for (var i = 0; i < line.length; i++) {
      final c = line[i];
      if (c == '"') {
        if (quoted && i + 1 < line.length && line[i + 1] == '"') {
          sb.write('"');
          i++;
        } else {
          quoted = !quoted;
        }
      } else if (c == ',' && !quoted) {
        out.add(sb.toString());
        sb.clear();
      } else {
        sb.write(c);
      }
    }
    out.add(sb.toString());
    return out;
  }

  /// O arquivo exportado se chama "Nubank_AAAA-MM-DD.csv", com a data de vencimento.
  static DateTime? dueDateFromFileName(String fileName) {
    final m = RegExp(r'(\d{4})-(\d{2})-(\d{2})').firstMatch(fileName);
    if (m == null) return null;
    return DateTime.tryParse('${m.group(1)}-${m.group(2)}-${m.group(3)}');
  }
}

// ---------------------------------------------------------------------------
// Inter (texto extraído do PDF)

const _months = {
  'jan': 1,
  'fev': 2,
  'mar': 3,
  'abr': 4,
  'mai': 5,
  'jun': 6,
  'jul': 7,
  'ago': 8,
  'set': 9,
  'out': 10,
  'nov': 11,
  'dez': 12,
};

class InterStatementParser {
  static bool looksLike(String text) {
    final t = text.toLowerCase();
    return t.contains('despesas da fatura') &&
        (t.contains('inter') || t.contains('pontos loop')) &&
        RegExp(r'\d{2} de [a-zç]{3}\.? \d{4}').hasMatch(t);
  }

  static final _dateStart = RegExp(r'^(\d{1,2}) de ([a-zA-Zç]{3})\.? (\d{4})\s+(.*)$');
  static final _amountEnd = RegExp(r'^(.*?)\s*-\s*(\+\s*)?R\$\s*([\d.]+,\d{2})\s*$');
  // Pix no crédito: a coluna "Beneficiário" vem preenchida e o valor não tem o " - ".
  // Ex.: "PIX CRED A VISTA FULANO DE TAL R$ 42,00".
  static final _amountEndNoDash = RegExp(r'^(.*\S)\s+R\$\s*([\d.]+,\d{2})\s*$');
  static final _installmentTag = RegExp(r'\s*\(Parcela\s+\d+\s+de\s+\d+\)', caseSensitive: false);
  static final _cardHeader = RegExp(r'^CART[ÃA]O\s+\d{4}\*{4}(\d{4})\s*$', caseSensitive: false);
  static final _dueHeader = RegExp(r'^\d{4}\*{4}\d{4}\s+(\d{2})/(\d{2})/(\d{4})\s+R\$\s*([\d.]+,\d{2})');

  static ParsedStatement parse(String text) {
    final lines = text.split(RegExp(r'\r?\n')).map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
    DateTime? due;
    double? total;
    String? card;
    final items = <StatementItem>[];

    // Lançamento em andamento (descrição pode quebrar em várias linhas, ex.: compras em dólar).
    DateTime? pendingDate;
    String? pendingDesc;
    var inExpenses = false;

    void emit(DateTime date, String desc, String amountText, bool credit) {
      final value = parseBrAmount(amountText) * (credit ? -1 : 1);
      final (base, i, n) = splitInstallment(desc);
      items.add(
        StatementItem(
          date: date,
          description: desc,
          baseDescription: base,
          amount: value,
          installment: i,
          installments: n,
          kind: _classify(desc, value),
          cardSuffix: card,
        ),
      );
    }

    for (final line in lines) {
      final dm = _dueHeader.firstMatch(line);
      if (dm != null && due == null) {
        due = DateTime(int.parse(dm.group(3)!), int.parse(dm.group(2)!), int.parse(dm.group(1)!));
        total = parseBrAmount(dm.group(4)!);
        continue;
      }
      if (line.toLowerCase().startsWith('despesas da fatura')) {
        inExpenses = true;
        continue;
      }
      // Fim das tabelas de despesas: seção de limite / próxima fatura.
      if (line.toLowerCase().startsWith('limite de crédito total') || line.toLowerCase().startsWith('próxima fatura')) {
        inExpenses = false;
        pendingDate = null;
        continue;
      }
      if (!inExpenses) continue;

      final cm = _cardHeader.firstMatch(line);
      if (cm != null) {
        card = cm.group(1);
        continue;
      }

      final ds = _dateStart.firstMatch(line);
      if (ds != null) {
        final month = _months[ds.group(2)!.toLowerCase()];
        if (month == null) continue;
        final date = DateTime(int.parse(ds.group(3)!), month, int.parse(ds.group(1)!));
        final rest = ds.group(4)!;
        final am = _amountEnd.firstMatch(rest);
        final nd = am == null ? _amountEndNoDash.firstMatch(rest) : null;
        if (am != null) {
          emit(date, am.group(1)!.trim(), am.group(3)!, am.group(2) != null);
          pendingDate = null;
        } else if (nd != null) {
          emit(date, nd.group(1)!.trim(), nd.group(2)!, false);
          pendingDate = null;
        } else {
          pendingDate = date;
          pendingDesc = rest.trim();
        }
        continue;
      }

      if (pendingDate != null) {
        // Linha final de um lançamento multilinha: "- R$ 259,94".
        final am = _amountEnd.firstMatch(line);
        if (am != null && am.group(1)!.trim().isEmpty) {
          emit(pendingDate, pendingDesc!, am.group(3)!, am.group(2) != null);
          pendingDate = null;
          continue;
        }
        // Pix no crédito parcelado: "PIX CRED PARCELADO (Parcela 01 de 04)" / "Principal (...) + Juros (...)"
        // / "BENEFICIÁRIO R$ 14,43". Só para Pix, para não confundir com a linha da cotação do dólar.
        final nd = _amountEndNoDash.firstMatch(line);
        if (nd != null && pendingDesc!.toUpperCase().startsWith('PIX CRED')) {
          final tag = _installmentTag.firstMatch(pendingDesc)?.group(0)?.trim() ?? '';
          final desc = '${pendingDesc.replaceFirst(_installmentTag, '').trim()} ${nd.group(1)!.trim()} $tag'.trim();
          emit(pendingDate, desc, nd.group(2)!, false);
          pendingDate = null;
        }
        // Demais linhas (cotação do dólar, principal + juros etc.) são ignoradas.
      }
    }

    if (items.isEmpty) throw StatementFormatException('Nenhum lançamento encontrado na fatura do Inter.');
    return ParsedStatement(bank: 'Inter', items: items, dueDate: due, total: total);
  }
}

// ---------------------------------------------------------------------------
// Itaú (texto extraído do PDF)

/// Fatura do cartão Itaú. Os lançamentos vêm como "DD/MM ESTABELECIMENTO [NN/NN] VALOR",
/// sem o ano (deduzido da data de emissão), divididos por seções:
///  - "Pagamentos efetuados": pagamentos da fatura anterior (nunca importados);
///  - "Lançamentos: compras e saques": por titular/adicional, com a categoria do Itaú na linha de baixo;
///  - "Lançamentos internacionais": o valor em R$ fica na linha da data; depois vem o "Repasse de IOF";
///  - "Lançamentos: produtos e serviços": Pix no crédito, seguros etc.;
///  - "Compras parceladas - próximas faturas": parcelas FUTURAS, que não são desta fatura (ignoradas).
class ItauStatementParser {
  static bool looksLike(String text) {
    final t = text.toLowerCase();
    return t.contains('itaú') || t.contains('itau')
        ? t.contains('lançamentos: compras e saques') || t.contains('resumo da fatura em r\$')
        : false;
  }

  static final _item = RegExp(r'^(\d{2})/(\d{2})\s+(.+?)\s+(-?\s?\d{1,3}(?:\.\d{3})*,\d{2})$');
  static final _due = RegExp(r'^Vencimento:\s*(\d{2})/(\d{2})/(\d{4})', caseSensitive: false);
  static final _issued = RegExp(r'^Emiss[ãa]o:\s*(\d{2})/(\d{2})/(\d{4})', caseSensitive: false);
  // Para conferência usa os lançamentos atuais (o "Total desta fatura" já desconta os pagamentos).
  static final _total = RegExp(r'^(?:Total dos lançamentos atuais|Lançamentos atuais)\s+(-?[\d.]+,\d{2})$', caseSensitive: false);
  static final _card = RegExp(r'^Cart[ãa]o\s+\d{4}\.X{4}\.X{4}\.(\d{4})', caseSensitive: false);
  static final _iof = RegExp(r'^Repasse de IOF em R\$\s*([\d.]+,\d{2})', caseSensitive: false);

  static ParsedStatement parse(String text) {
    final lines = text.split(RegExp(r'\r?\n')).map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
    DateTime? due, issued;
    double? total;
    String? titularSuffix;
    for (final l in lines) {
      final d = _due.firstMatch(l);
      if (d != null) due ??= _date(d);
      final e = _issued.firstMatch(l);
      if (e != null) issued ??= _date(e);
      final t = _total.firstMatch(l);
      if (t != null) total ??= parseBrAmount(t.group(1)!);
      final c = _card.firstMatch(l);
      if (c != null) titularSuffix ??= c.group(1);
    }
    // Referência para descobrir o ano de cada lançamento ("06/10" numa fatura emitida em 25/11/2026 → 2026).
    final ref = issued ?? due ?? DateTime.now();

    DateTime dateOf(int day, int month) {
      final d = DateTime(ref.year, month, day);
      // Nada é lançado depois da emissão: se "passou", é do ano anterior (ex.: 28/12 numa fatura de janeiro).
      return d.isAfter(ref.add(const Duration(days: 7))) ? DateTime(ref.year - 1, month, day) : d;
    }

    final items = <StatementItem>[];
    String? section;
    String? firstHolder;
    String? suffix = titularSuffix;

    void add(DateTime date, String desc, double value, {ItemKind? kind}) {
      final (base, i, n) = splitInstallment(desc);
      items.add(
        StatementItem(
          date: date,
          description: desc,
          baseDescription: base,
          amount: value,
          installment: i,
          installments: n,
          kind: kind ?? _classify(desc, value),
          cardSuffix: suffix,
        ),
      );
    }

    for (var k = 0; k < lines.length; k++) {
      final line = lines[k];
      final lower = line.toLowerCase();
      if (lower == 'pagamentos efetuados') {
        section = 'payments';
        continue;
      }
      if (lower.startsWith('lançamentos: compras e saques')) {
        section = 'purchases';
        continue;
      }
      if (lower.startsWith('lançamentos internacionais')) {
        section = 'international';
        continue;
      }
      if (lower.startsWith('lançamentos: produtos e serviços')) {
        section = 'services';
        continue;
      }
      if (lower.startsWith('compras parceladas - próximas faturas') ||
          lower.startsWith('limites de crédito') ||
          lower.startsWith('encargos cobrados nesta fatura')) {
        section = null;
        continue;
      }
      if (section == null) continue;

      // Cabeçalho da tabela: a linha anterior, quando não é o título da seção, é o nome do portador.
      // O final do cartão impresso na fatura é o do titular; os adicionais ficam sem final.
      if (lower.startsWith('data estabelecimento') || lower.startsWith('data produtos')) {
        final prev = k > 0 ? lines[k - 1] : '';
        if (!prev.toLowerCase().startsWith('lançamentos') && !_item.hasMatch(prev)) {
          firstHolder ??= prev;
          suffix = prev == firstHolder ? titularSuffix : null;
        }
        continue;
      }

      if (section == 'international') {
        final iof = _iof.firstMatch(line);
        if (iof != null) {
          add(ref, 'Repasse de IOF (compras internacionais)', parseBrAmount(iof.group(1)!), kind: ItemKind.fee);
          continue;
        }
      }

      final m = _item.firstMatch(line);
      if (m == null) continue; // categoria/cidade, cotação do dólar, subtotais...
      final day = int.parse(m.group(1)!), month = int.parse(m.group(2)!);
      if (month < 1 || month > 12 || day < 1 || day > 31) continue;
      final desc = m.group(3)!.trim();
      final value = parseBrAmount(m.group(4)!);
      add(dateOf(day, month), desc, value, kind: section == 'payments' ? ItemKind.payment : null);
    }

    if (items.where((i) => i.kind != ItemKind.payment).isEmpty) {
      throw StatementFormatException('Nenhum lançamento encontrado na fatura do Itaú.');
    }
    return ParsedStatement(bank: 'Itaú', items: items, dueDate: due, total: total);
  }

  static DateTime _date(RegExpMatch m) => DateTime(int.parse(m.group(3)!), int.parse(m.group(2)!), int.parse(m.group(1)!));
}

// ---------------------------------------------------------------------------
// Mercado Pago (texto extraído do PDF)

/// Fatura do cartão de crédito Mercado Pago. Os lançamentos vêm como "DD/MM DESCRIÇÃO R$ VALOR",
/// sem o ano (deduzido da data de emissão), em "Detalhes de consumo":
///  - "Movimentações na fatura": pagamento da fatura anterior (nunca importado) e encargos
///    (juros do rotativo, multa, IOF, juros de mora);
///  - uma tabela por cartão ("Cartão Visa [************1234]"), com "Total R$ ..." no fim;
///  - parcelas como "LOJA Parcela 4 de 4", com a data da compra.
class MercadoPagoStatementParser {
  static bool looksLike(String text) {
    final t = text.toLowerCase();
    return t.contains('mercado pago') && t.contains('movimentações na fatura');
  }

  static final _item = RegExp(r'^(\d{2})/(\d{2})\s+(.+?)\s+(-\s*)?R\$\s*(-\s*)?(\d{1,3}(?:\.\d{3})*,\d{2})$');
  static final _issued = RegExp(r'^Emitida em:\s*(\d{2})/(\d{2})/(\d{4})', caseSensitive: false);
  static final _due = RegExp(r'^(?:Vencimento:\s*)?(\d{2})/(\d{2})/(\d{4})$', caseSensitive: false);
  static final _closing = RegExp(r'^Fechamento da fatura\s+(\d{2})/(\d{2})/(\d{4})', caseSensitive: false);
  static final _amount = RegExp(r'^R\$\s*(-?\s*[\d.]+,\d{2})$');
  static final _card = RegExp(r'^Cart[ãa]o\s.*\[\**(\d{4})\]', caseSensitive: false);
  static final _fee = RegExp(r'juros|multa|iof|encargo|tarifa', caseSensitive: false);
  static final _credit = RegExp(r'^(estorno|devolu|reembolso|cr[ée]dito|cashback|ajuste)', caseSensitive: false);

  static ParsedStatement parse(String text) {
    final lines = text.split(RegExp(r'\r?\n')).map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
    DateTime? due, issued, closing;
    double? total;
    for (var k = 0; k < lines.length; k++) {
      final l = lines[k];
      final lower = l.toLowerCase();
      final next = k + 1 < lines.length ? lines[k + 1] : '';
      final e = _issued.firstMatch(l);
      if (e != null) issued ??= _date(e);
      final c = _closing.firstMatch(l);
      if (c != null) closing ??= _date(c);
      // "Vence em" e "Total a pagar" têm o valor na linha de baixo; "Vencimento: dd/mm/aaaa" na mesma.
      if (lower.startsWith('vencimento:')) {
        final d = _due.firstMatch(l);
        if (d != null) due ??= _date(d);
      }
      if (lower == 'vence em') {
        final d = _due.firstMatch(next);
        if (d != null) due ??= _date(d);
      }
      if (lower == 'total a pagar') {
        final a = _amount.firstMatch(next);
        if (a != null) total ??= parseBrAmount(a.group(1)!);
      }
    }
    final ref = issued ?? closing ?? due ?? DateTime.now();

    DateTime dateOf(int day, int month) {
      final d = DateTime(ref.year, month, day);
      // Nada é lançado depois da emissão: se "passou", é do ano anterior (ex.: 28/12 numa fatura de janeiro).
      return d.isAfter(ref.add(const Duration(days: 7))) ? DateTime(ref.year - 1, month, day) : d;
    }

    final items = <StatementItem>[];
    String? section; // 'movements' (pagamentos e encargos) ou 'card'
    String? suffix;
    for (final line in lines) {
      final lower = line.toLowerCase();
      if (lower.startsWith('movimentações na fatura')) {
        section = 'movements';
        suffix = null;
        continue;
      }
      final cm = _card.firstMatch(line);
      if (cm != null && section != null) {
        section = 'card';
        suffix = cm.group(1);
        continue;
      }
      // Depois dos lançamentos vêm as páginas de parcelamento e de informações do cartão.
      if (lower.startsWith('parcele a fatura') || lower.startsWith('seu cartão de crédito') || lower.startsWith('datas importantes')) {
        section = null;
        continue;
      }
      if (section == null) continue;

      final m = _item.firstMatch(line);
      if (m == null) continue; // cabeçalho da tabela, "Total R$ ...", nome e vencimento repetidos na página
      final day = int.parse(m.group(1)!), month = int.parse(m.group(2)!);
      if (month < 1 || month > 12 || day < 1 || day > 31) continue;
      final desc = m.group(3)!.trim();
      final negative = m.group(4) != null || m.group(5) != null;
      var value = parseBrAmount(m.group(6)!) * (negative ? -1 : 1);
      final lowerDesc = desc.toLowerCase();
      final ItemKind kind;
      final movements = section == 'movements';
      if (movements && lowerDesc.startsWith('pagamento')) {
        // A fatura mostra o pagamento como valor positivo; aqui crédito é negativo, como nos outros bancos.
        kind = ItemKind.payment;
        value = -value.abs();
      } else if (value < 0 || (movements && _credit.hasMatch(desc))) {
        kind = ItemKind.refund;
        value = -value.abs();
      } else if (movements && _fee.hasMatch(desc)) {
        kind = ItemKind.fee;
      } else {
        kind = _classify(desc, value);
      }
      final (base, i, n) = splitInstallment(desc);
      items.add(
        StatementItem(
          date: dateOf(day, month),
          description: desc,
          baseDescription: base,
          amount: value,
          installment: i,
          installments: n,
          kind: kind,
          cardSuffix: suffix,
        ),
      );
    }

    if (items.where((i) => i.kind != ItemKind.payment).isEmpty) {
      throw StatementFormatException('Nenhum lançamento encontrado na fatura do Mercado Pago.');
    }
    return ParsedStatement(bank: 'Mercado Pago', items: items, dueDate: due, total: total, closingDate: closing);
  }

  static DateTime _date(RegExpMatch m) => DateTime(int.parse(m.group(3)!), int.parse(m.group(2)!), int.parse(m.group(1)!));
}

/// Remove bytes antes do cabeçalho "%PDF-" (alguns downloads do Inter vêm com preenchimento de zeros).
List<int> trimPdfPrefix(List<int> bytes) {
  const sig = [0x25, 0x50, 0x44, 0x46, 0x2D]; // %PDF-
  final limit = bytes.length - sig.length;
  for (var i = 0; i <= limit; i++) {
    if (bytes[i] != 0x25) continue;
    var ok = true;
    for (var j = 1; j < sig.length; j++) {
      if (bytes[i + j] != sig[j]) {
        ok = false;
        break;
      }
    }
    if (ok) return i == 0 ? bytes : bytes.sublist(i);
  }
  throw StatementFormatException('Arquivo não contém um PDF válido.');
}

// ---------------------------------------------------------------------------
// Itaú — planilha "Demonstrativo de Lançamentos" (.xlsx)

/// Planilha exportada pelo app/site do Itaú, inclusive da fatura ainda aberta ("Fatura Aberta - Janeiro/2027").
///
/// Cabeçalho: Data | Lançamento | Parcelamento | Valor | Titularidade | Nome | Tipo do cartão | Número final.
///  - Datas como número de série do Excel; valores como número (negativo = pagamento/crédito).
///  - "Valor da fatura anterior" é o saldo trazido; "PAGAMENTO ..." são pagamentos (inclusive antecipados).
///  - "Parcela 3 de 10" na coluna Parcelamento; a data é a da compra.
///  - "IOF INTERNACIONAL - ..." vem por compra (no PDF fechado vem somado em "Repasse de IOF").
class ItauXlsxParser {
  static int? _headerRow(List<List<String>> rows) {
    for (var i = 0; i < rows.length; i++) {
      final cells = rows[i].map((c) => c.trim().toLowerCase()).toList();
      if (cells.contains('lançamento') && cells.contains('valor') && cells.contains('data') && cells.contains('parcelamento')) {
        return i;
      }
    }
    return null;
  }

  static bool looksLike(List<List<String>> rows) => _headerRow(rows) != null;

  static final _parcel = RegExp(r'parcela\s+(\d+)\s+de\s+(\d+)', caseSensitive: false);
  static final _closing = RegExp(r'fechamento,?\s+em\s+(\d{2})/(\d{2})/(\d{4})', caseSensitive: false);
  static final _brDate = RegExp(r'^(\d{2})/(\d{2})/(\d{4})$');

  static ParsedStatement parse(List<List<String>> rows) {
    final h = _headerRow(rows);
    if (h == null) throw StatementFormatException('Planilha do Itaú não reconhecida.');
    final header = rows[h].map((c) => c.trim().toLowerCase()).toList();
    int col(String name) => header.indexOf(name);
    final cDate = col('data'), cDesc = col('lançamento'), cParcel = col('parcelamento'), cValue = col('valor');
    final cSuffix = col('número final');
    String at(List<String> r, int c) => c >= 0 && c < r.length ? r[c].trim() : '';

    DateTime? due, closing;
    var open = false;
    for (var i = 0; i < h; i++) {
      final r = rows[i];
      for (var c = 0; c < r.length; c++) {
        final cell = r[c].trim();
        if (cell.toLowerCase().startsWith('fatura aberta')) open = true;
        final cm = _closing.firstMatch(cell);
        if (cm != null) closing ??= DateTime(int.parse(cm[3]!), int.parse(cm[2]!), int.parse(cm[1]!));
        if (cell.toLowerCase() == 'vencimento' && i + 1 < rows.length) due ??= _date(at(rows[i + 1], c));
      }
    }

    final items = <StatementItem>[];
    for (var i = h + 1; i < rows.length; i++) {
      final r = rows[i];
      final desc = at(r, cDesc).replaceAll(RegExp(r'\s+'), ' ');
      final rawValue = at(r, cValue);
      if (desc.toLowerCase().startsWith('subtotal') || at(r, cDate).toLowerCase().startsWith('subtotal')) break;
      if (desc.isEmpty || rawValue.isEmpty) continue;
      final value = double.tryParse(rawValue) ?? parseBrAmount(rawValue);
      final lower = desc.toLowerCase();
      final date = _date(at(r, cDate)) ?? due ?? DateTime.now();
      final ItemKind kind;
      if (lower.contains('fatura anterior')) {
        kind = ItemKind.carriedBalance;
      } else if (value < 0) {
        kind = lower.contains('pagamento') ? ItemKind.payment : ItemKind.refund;
      } else if (lower.startsWith('iof')) {
        kind = ItemKind.fee;
      } else {
        kind = ItemKind.purchase;
      }
      final pm = _parcel.firstMatch(at(r, cParcel));
      final suffix = RegExp(r'(\d{4})$').firstMatch(at(r, cSuffix))?.group(1);
      items.add(StatementItem(
        date: date,
        description: pm == null ? desc : '$desc ${pm[1]!.padLeft(2, '0')}/${pm[2]!.padLeft(2, '0')}',
        baseDescription: desc,
        amount: double.parse(value.toStringAsFixed(2)),
        kind: kind,
        installment: pm == null ? null : int.parse(pm[1]!),
        installments: pm == null ? null : int.parse(pm[2]!),
        cardSuffix: suffix,
      ));
    }
    if (items.isEmpty) throw StatementFormatException('Nenhum lançamento encontrado na planilha do Itaú.');
    return ParsedStatement(bank: 'Itaú', items: items, dueDate: due, isOpen: open, closingDate: closing);
  }

  static DateTime? _date(String s) {
    final n = double.tryParse(s);
    if (n != null && n > 20000 && n < 80000) return DateTime(1899, 12, 30).add(Duration(days: n.floor()));
    final m = _brDate.firstMatch(s);
    return m == null ? null : DateTime(int.parse(m[3]!), int.parse(m[2]!), int.parse(m[1]!));
  }
}
