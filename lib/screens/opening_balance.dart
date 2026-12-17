import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../data/app_state.dart';
import '../utils/format.dart';
import '../utils/month.dart';
import '../widgets/common.dart';

/// Edita o saldo inicial de [ym]: o único saldo que a pessoa informa. "Na conta agora", os meses seguintes
/// e a projeção do Futuro são calculados a partir dele. Se o valor informado difere do calculado pelo mês
/// anterior, avisa a diferença (com desfazer).
Future<void> editOpeningBalance(BuildContext context, AppState s, YearMonth ym) async {
  final informed = s.data.openingBalances[ym.key];
  final calculated = s.calc.calculatedOpening(ym);
  final prevName = DateFormat('MMMM', 'pt_BR').format(ym.add(-1).firstDay);
  final v = await askMoney(
    context,
    'Saldo inicial de ${ym.label}',
    initial: s.calc.openingBalance(ym),
    allowNegative: true,
    message:
        'Quanto havia na conta corrente no primeiro dia do mês, antes de entrar o salário e de pagar as contas.\n'
        'Os meses seguintes e a projeção do Futuro são calculados a partir dele.'
        '${calculated == null ? '' : '\nCalculado por $prevName: ${brl(calculated)}. Se informar outro valor, ele passa a valer.'}',
    extraAction: informed == null
        ? null
        : Builder(
            builder: (c) => TextButton(
              onPressed: () => Navigator.pop(c, double.nan),
              child: Text(calculated == null ? 'Remover' : 'Usar o calculado'),
            ),
          ),
  );
  if (v == null) return;
  final value = v.isNaN ? null : v;
  s.setOpeningBalance(ym, value);
  if (value == null || calculated == null || (value - calculated).abs() < 0.005 || !context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      duration: const Duration(seconds: 8),
      content: Text(
        'O calculado era ${brl(calculated)}. A diferença de ${brl((value - calculated).abs())} '
        'pode ser algo que não foi lançado em $prevName.',
      ),
      persist: false,
      action: SnackBarAction(label: 'Desfazer', onPressed: () => s.setOpeningBalance(ym, informed)),
    ),
  );
}
