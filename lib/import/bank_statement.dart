// Leitura de extratos de conta corrente (o que entrou e saiu da conta, com o saldo após cada lançamento).
//
// Formatos suportados:
//  - Santander: CSV "Data;Descrição;Detalhe;Valor;Saldo" exportado pelo internet banking.
//
// Puro (sem Flutter/IO) para ser testável.

import '../utils/month.dart';
import 'statement_parser.dart';

/// Um lançamento do extrato.
class BankLine {
  final DateTime date;

  /// Tipo do lançamento informado pelo banco ("Pix enviado", "Debito visa electron brasil"...).
  final String type;

  /// Detalhe (quem recebeu ou pagou, loja). Pode ser vazio.
  final String detail;

  /// Positivo = entrou na conta; negativo = saiu.
  final double amount;

  /// Saldo da conta logo depois deste lançamento.
  final double balance;

  const BankLine({
    required this.date,
    required this.type,
    required this.detail,
    required this.amount,
    required this.balance,
  });

  YearMonth get month => YearMonth.fromDate(date);

  /// Nome para mostrar e gravar: o detalhe sem a data repetida ("17/12 Ebn.spotify" → "Ebn.spotify"),
  /// ou o tipo, se não houver detalhe.
  String get title {
    final d = detail.replaceFirst(RegExp(r'^\d{2}/\d{2}\s+'), '').trim();
    return d.isEmpty ? type : d;
  }
}

/// Extrato lido, em ordem cronológica (o mais antigo primeiro).
class BankStatement {
  final String bank;
  final List<BankLine> lines;

  const BankStatement({required this.bank, required this.lines});

  /// Saldo antes do primeiro lançamento do extrato.
  double? get startBalance => lines.isEmpty ? null : lines.first.balance - lines.first.amount;

  /// Saldo depois do último lançamento.
  double? get endBalance => lines.isEmpty ? null : lines.last.balance;

  /// Os saldos de um lançamento para o outro fecham (saldo anterior + valor = saldo)?
  /// Se não, falta algum lançamento no arquivo e os saldos por mês não são confiáveis.
  bool get balancesChain {
    for (var i = 1; i < lines.length; i++) {
      if ((lines[i - 1].balance + lines[i].amount - lines[i].balance).abs() > 0.005) return false;
    }
    return true;
  }

  /// Saldo no início de cada mês que o extrato cobre por inteiro desde o dia 1: o saldo logo antes do
  /// primeiro lançamento do mês (ou o saldo do fim do mês anterior, se o mês não teve lançamentos).
  /// O mês do primeiro lançamento fica de fora: o extrato pode ter começado depois do dia 1.
  Map<YearMonth, double> openingBalances() {
    if (lines.isEmpty || !balancesChain) return {};
    final out = <YearMonth, double>{};
    final first = lines.first.month, last = lines.last.month;
    var i = 0;
    var balance = lines.first.balance - lines.first.amount;
    for (var m = first; m <= last; m = m.add(1)) {
      if (m != first) out[m] = _round2(balance);
      while (i < lines.length && lines[i].month == m) {
        balance = lines[i].balance;
        i++;
      }
    }
    return out;
  }
}

double _round2(double v) => (v * 100).roundToDouble() / 100;

// ---------------------------------------------------------------------------
// Santander (CSV)

class SantanderCsvParser {
  static const bank = 'Santander';

  static List<String> _lines(String content) => content.replaceFirst('\uFEFF', '').split(RegExp(r'\r?\n'));

  static String _plain(String s) => s
      .toLowerCase()
      .replaceAll(RegExp('[áàâã]'), 'a')
      .replaceAll(RegExp('[éê]'), 'e')
      .replaceAll('í', 'i')
      .replaceAll(RegExp('[óôõ]'), 'o')
      .replaceAll('ú', 'u')
      .replaceAll('ç', 'c')
      .replaceAll(' ', '');

  static int _headerIndex(List<String> lines) {
    for (var i = 0; i < lines.length && i < 10; i++) {
      if (_plain(lines[i]).startsWith('data;descricao;detalhe;valor;saldo')) return i;
    }
    return -1;
  }

  static bool looksLike(String content) => _headerIndex(_lines(content)) >= 0;

  static BankStatement parse(String content) {
    final lines = _lines(content);
    final header = _headerIndex(lines);
    if (header < 0) {
      throw StatementFormatException(
        'CSV não parece ser extrato do Santander (cabeçalho esperado: Data;Descrição;Detalhe;Valor;Saldo).',
      );
    }
    final out = <BankLine>[];
    for (final raw in lines.skip(header + 1)) {
      final cols = raw.split(';');
      if (cols.length < 5) continue;
      final d = RegExp(r'^(\d{2})/(\d{2})/(\d{4})$').firstMatch(cols[0].trim());
      if (d == null) continue;
      final double amount, balance;
      try {
        amount = parseBrAmount(cols[3]);
        balance = parseBrAmount(cols[4]);
      } catch (_) {
        continue;
      }
      out.add(
        BankLine(
          date: DateTime(int.parse(d.group(3)!), int.parse(d.group(2)!), int.parse(d.group(1)!)),
          type: cols[1].trim(),
          detail: cols[2].trim(),
          amount: amount,
          balance: balance,
        ),
      );
    }
    if (out.isEmpty) throw StatementFormatException('Nenhum lançamento encontrado no extrato.');
    return BankStatement(bank: bank, lines: chronological(out));
  }
}

/// Põe os lançamentos em ordem cronológica. O banco pode listar do mais novo para o mais antigo
/// (Santander) ou ao contrário; dentro do mesmo dia, a ordem certa é a que faz os saldos fecharem.
List<BankLine> chronological(List<BankLine> lines) {
  if (lines.length < 2) return lines;
  int chains(List<BankLine> l) {
    var n = 0;
    for (var i = 1; i < l.length; i++) {
      if ((l[i - 1].balance + l[i].amount - l[i].balance).abs() <= 0.005) n++;
    }
    return n;
  }

  final reversed = lines.reversed.toList();
  final ordered = chains(reversed) > chains(lines) ? reversed : lines;
  // Garante a ordem por data mesmo que o arquivo misture (mantém a ordem do arquivo no mesmo dia).
  final indexed = [for (var i = 0; i < ordered.length; i++) (i, ordered[i])];
  indexed.sort((a, b) {
    final c = a.$2.date.compareTo(b.$2.date);
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  return [for (final e in indexed) e.$2];
}
