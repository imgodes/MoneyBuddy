import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../logic/financing.dart';
import '../logic/scenario.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import 'simulator_screen.dart';

/// O que a amortização extra muda no contrato, em uma frase.
String amortizationEffect(ScheduleComparison o) {
  final fewer = o.fewerInstallments;
  final before = o.paymentBefore, after = o.paymentAfter;
  if (after == null) return 'Quita o financiamento em ${o.lastAfter.shortLabel}.';
  if (fewer > 0) return 'Acaba em ${o.lastAfter.shortLabel}, $fewer ${fewer == 1 ? 'parcela' : 'parcelas'} antes.';
  return before == null ? '' : 'A parcela seguinte cai de ${brl(before)} para ${brl(after)}.';
}

/// As parcelas de um financiamento sem e com as amortizações ligadas no "E se...?": do que cada parcela é
/// feita e quanto dela abate a dívida. Os quatro gráficos usam as mesmas escalas, para dar para comparar.
class AmortizationCharts extends StatelessWidget {
  final FinancingChange change;
  const AmortizationCharts({super.key, required this.change});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final maxY = [...change.before, ...change.after].fold(0.0, (m, r) => math.max(m, r.payment));
    final count = math.max(change.before.length, change.after.length);

    Widget panel(bool extra, {required bool parts}) {
      final rows = extra ? change.after : change.before;
      return _Panel(
        title: extra ? 'Com amortização extra' : 'Sem amortização extra',
        rows: rows,
        parts: parts,
        maxY: maxY,
        count: count,
      );
    }

    Widget pair(bool wide, {required bool parts}) => wide
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: panel(false, parts: parts)),
              const SizedBox(width: 32),
              Expanded(child: panel(true, parts: parts)),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [panel(false, parts: parts), const SizedBox(height: 24), panel(true, parts: parts)],
          );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Flexible(
                  child: Text(
                    'Amortizar ${change.name}',
                    style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                const InfoTip(
                  term: 'amortizar',
                  message:
                      'Juros são o custo do empréstimo no mês. Amortização é a parte da parcela que abate a dívida.\n'
                      'O valor extra é pago à parte e não entra nos gráficos: ele aparece no efeito sobre as parcelas '
                      'seguintes.',
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Com ${brl(change.total)} de amortização extra, você deixa de pagar ${brl(change.saved)}. '
              '${amortizationEffect(change)}',
              style: t.bodyMedium?.copyWith(color: muted),
            ),
            const SizedBox(height: 20),
            LayoutBuilder(
              builder: (context, c) {
                final wide = c.maxWidth >= 720;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [pair(wide, parts: true), const SizedBox(height: 28), pair(wide, parts: false)],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  final String title;
  final List<FinancingRow> rows;

  /// true: do que cada parcela é feita (áreas empilhadas); false: a parcela e a amortização, em linhas.
  final bool parts;
  final double maxY;

  /// Número de parcelas do eixo de baixo, igual nos gráficos sem e com a amortização.
  final int count;
  const _Panel({required this.title, required this.rows, required this.parts, required this.maxY, required this.count});

  /// Distância entre os rótulos do eixo: no máximo sete, de preferência em anos fechados.
  int get _step => const [1, 2, 3, 6, 12, 24, 36, 60].firstWhere((s) => count / s <= 7, orElse: () => 120);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final n = rows.length;
    final subtitle = parts ? 'Composição das parcelas ($n)' : 'Parcela e amortização mensal';
    List<FlSpot> spots(double Function(FinancingRow) f) => [for (final r in rows) FlSpot(r.number.toDouble(), f(r))];
    final amortization = GrowthSeries('Amortização mensal', investColor, spots((r) => r.amortization));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
        Text(subtitle, style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
        const SizedBox(height: 12),
        SizedBox(
          height: 240,
          child: Semantics(
            label:
                '$title: $n parcelas, até ${rows.last.month.shortLabel}. '
                'A primeira é de ${brl(rows.first.payment)} e a última, de ${brl(rows.last.payment)}.',
            child: GrowthChart(
              stacked: parts,
              fill: false,
              minX: 1,
              maxX: count.toDouble(),
              maxY: maxY,
              xInterval: _step.toDouble(),
              xLabel: (x) {
                final i = x.round();
                return i == count || i == 1 || (i % _step == 0 && count - i >= _step / 2) ? '$i' : '';
              },
              tooltipTitle: (i) => parts
                  ? 'Parcela ${rows[i].number}, ${rows[i].month.shortLabel}: ${brl(rows[i].payment)}'
                  : 'Parcela ${rows[i].number}, ${rows[i].month.shortLabel}',
              series: parts
                  ? [
                      amortization,
                      GrowthSeries('Juros', expenseColor, spots((r) => r.interest)),
                      if (rows.any((r) => r.fees > 0)) GrowthSeries('Seguros e taxas', scheme.outline, spots((r) => r.fees)),
                    ]
                  : [GrowthSeries('Parcela', scheme.onSurface, spots((r) => r.payment)), amortization],
            ),
          ),
        ),
      ],
    );
  }
}
