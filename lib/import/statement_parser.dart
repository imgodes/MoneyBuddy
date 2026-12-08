// Leitura de faturas de cartão exportadas pelos bancos.
//
// Formatos suportados:
//  - Nubank: CSV "date,title,amount" (exportado pelo app/site).
//  - Inter: PDF da fatura (o texto é extraído antes e passado para [InterStatementParser]).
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

  /// Vencimento informado na fatura (Inter). Nubank CSV não traz.
  final DateTime? dueDate;

  /// Total da fatura informado no documento (para conferência).
  final double? total;

  const ParsedStatement({required this.bank, required this.items, this.dueDate, this.total});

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
  if (d.contains('pagamento recebido') || d.contains('pagamento on line') || d.contains('pagamento online') ||
      d.startsWith('pagamento de fatura') || d == 'pagamento') {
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
      items.add(StatementItem(
        date: date,
        description: title,
        baseDescription: base,
        amount: amount,
        installment: i,
        installments: n,
        kind: _classify(title, amount),
      ));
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
  'jan': 1, 'fev': 2, 'mar': 3, 'abr': 4, 'mai': 5, 'jun': 6,
  'jul': 7, 'ago': 8, 'set': 9, 'out': 10, 'nov': 11, 'dez': 12,
};

class InterStatementParser {
  static bool looksLike(String text) {
    final t = text.toLowerCase();
    return t.contains('despesas da fatura') && (t.contains('inter') || t.contains('pontos loop')) &&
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
      items.add(StatementItem(
        date: date,
        description: desc,
        baseDescription: base,
        amount: value,
        installment: i,
        installments: n,
        kind: _classify(desc, value),
        cardSuffix: card,
      ));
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
