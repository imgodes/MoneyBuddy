import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../logic/finance.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/month.dart';
import '../widgets/common.dart';

class SimulatorScreen extends StatelessWidget {
  final int initialTab;
  const SimulatorScreen({super.key, this.initialTab = 0});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      initialIndex: initialTab,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Simuladores'),
          bottom: const TabBar(tabs: [Tab(text: 'Juros compostos'), Tab(text: 'Independência financeira')]),
        ),
        body: const TabBarView(children: [_CompoundTab(), _IndependenceTab()]),
      ),
    );
  }
}

/// Valores iniciais a partir da carteira cadastrada.
/// Carteira de hoje: valor, aporte mensal planejado e rentabilidade média ponderada (padrão do simulador).
class Portfolio {
  final double value, monthly, rate;
  Portfolio(this.value, this.monthly, this.rate);

  factory Portfolio.of(AppState s) {
    final ym = YearMonth.now();
    var value = 0.0, monthly = 0.0, weighted = 0.0;
    for (final i in s.data.investments) {
      final v = performanceOf(i, ym).currentValue;
      value += v;
      monthly += i.plannedMonthlyContribution;
      weighted += v * i.expectedAnnualRate;
    }
    final rate = value > 0 ? weighted / value : 0.12;
    return Portfolio(value, monthly, rate);
  }
}

String _rateText(double r) => (r * 100).toStringAsFixed(2).replaceAll('.', ',');

class _CompoundTab extends StatefulWidget {
  const _CompoundTab();

  @override
  State<_CompoundTab> createState() => _CompoundTabState();
}

class _CompoundTabState extends State<_CompoundTab> {
  late final _p = Portfolio.of(context.read<AppState>());
  late final _initial = TextEditingController(text: moneyInput(_p.value));
  late final _monthly = TextEditingController(text: moneyInput(_p.monthly));
  late final _rate = TextEditingController(text: _rateText(_p.rate));
  double _years = 10;
  bool _real = false;

  @override
  void initState() {
    super.initState();
    for (final c in [_initial, _monthly, _rate]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  Widget build(BuildContext context) {
    final inflation = context.read<AppState>().data.settings.inflationRate;
    final initial = parseMoney(_initial.text) ?? 0;
    final monthly = parseMoney(_monthly.text) ?? 0;
    final nominal = (parseMoney(_rate.text) ?? 0) / 100;
    final rate = _real ? realRate(nominal, inflation) : nominal;
    final months = (_years * 12).round();
    final series = compoundSeries(initial: initial, monthlyContribution: monthly, annualRate: rate, months: months);
    final total = series.last;
    final invested = initial + monthly * months;
    final passive = total * monthlyRate(rate);

    final inputs = SectionCard(
      title: 'Parâmetros',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        MoneyField(controller: _initial, label: 'Valor inicial', required: false),
        const SizedBox(height: 12),
        MoneyField(controller: _monthly, label: 'Aporte mensal', required: false),
        const SizedBox(height: 12),
        TextField(
          controller: _rate,
          decoration: const InputDecoration(labelText: 'Rentabilidade', suffixText: '% ao ano'),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
        ),
        const SizedBox(height: 12),
        Text('Prazo: ${_years.round()} anos'),
        Slider(value: _years, min: 1, max: 50, divisions: 49, label: '${_years.round()}', onChanged: (v) => setState(() => _years = v)),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Descontar inflação'),
          subtitle: Text('Mostra em dinheiro de hoje (inflação de ${pct(inflation)} a.a.)'),
          value: _real,
          onChanged: (v) => setState(() => _real = v),
        ),
      ]),
    );

    final results = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TileGrid(minTileWidth: 180, children: [
        StatTile(label: 'Em ${_years.round()} anos você terá', value: total, color: investColor),
        StatTile(label: 'Total aportado', value: invested),
        StatTile(label: 'Juros ganhos', value: total - invested, color: incomeColor),
        StatTile(label: 'Renda passiva mensal', value: passive, subtitle: 'Rendimento de 1 mês sobre o total'),
      ]),
      const SizedBox(height: 16),
      SectionCard(
        title: 'Evolução',
        child: SizedBox(
          height: 300,
          child: _GrowthChart(
            xLabel: (x) => '${x.round()}a',
            series: [
              _Series('Patrimônio', investColor, [for (var y = 0; y <= _years.round(); y++) FlSpot(y.toDouble(), series[y * 12])]),
              _Series('Aportado', Colors.grey, [for (var y = 0; y <= _years.round(); y++) FlSpot(y.toDouble(), initial + monthly * y * 12)]),
            ],
          ),
        ),
      ),
    ]);

    return _ResponsiveSplit(left: inputs, right: results);
  }
}

class _IndependenceTab extends StatefulWidget {
  const _IndependenceTab();

  @override
  State<_IndependenceTab> createState() => _IndependenceTabState();
}

class _IndependenceTabState extends State<_IndependenceTab> {
  late final AppState _s = context.read<AppState>();
  late final _p = Portfolio.of(_s);
  late double _age = (_s.data.settings.birthYear == null ? 30 : DateTime.now().year - _s.data.settings.birthYear!).toDouble().clamp(16, 80);
  late double _retire = math.max(60, _age + 1);
  double _income = 6000;
  double _other = 0;
  late double _monthly = (_p.monthly / 100).round() * 100.0;
  // Padrão conservador: no máximo 6% a.a. acima da inflação.
  late double _rate = realRate(_p.rate, _s.data.settings.inflationRate).clamp(0.0, 0.06);
  double _lifeExpectancy = 90;

  @override
  Widget build(BuildContext context) {
    final monthsToRetire = ((_retire - _age) * 12).round();
    final monthsRetired = ((_lifeExpectancy - _retire) * 12).round();
    final needIncome = math.max(0.0, _income - _other);
    final capitalNeeded = presentValueAnnuity(needIncome, _rate, monthsRetired);
    final projected = futureValue(initial: _p.value, monthlyContribution: _monthly, annualRate: _rate, months: monthsToRetire);
    final required = requiredMonthlyContribution(target: capitalNeeded, initial: _p.value, annualRate: _rate, months: monthsToRetire);
    final r = monthlyRate(_rate);

    // Séries anuais por idade.
    List<FlSpot> path(double pmt) {
      final out = <FlSpot>[];
      var v = _p.value;
      for (var m = 0; m <= monthsToRetire + monthsRetired; m++) {
        if (m % 12 == 0) out.add(FlSpot(_age + m / 12, math.max(0, v)));
        v = m < monthsToRetire ? v * (1 + r) + pmt : v * (1 + r) - needIncome;
        if (v < 0) v = 0;
      }
      return out;
    }

    final ok = projected >= capitalNeeded;
    final inputs = SectionCard(
      title: 'Seus objetivos (em dinheiro de hoje)',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _SliderRow('Idade atual', '${_age.round()} anos', _age, 16, 80, 64, (v) {
          setState(() {
            _age = v;
            if (_retire <= v) _retire = v + 1;
          });
          _s.updateSettings(birthYear: DateTime.now().year - v.round());
        }),
        _SliderRow('Idade para se aposentar', '${_retire.round()} anos', _retire, 30, 85, 55,
            (v) => setState(() => _retire = math.max(v, _age + 1))),
        _SliderRow('Renda mensal desejada', brl(_income), _income, 0, 50000, 100, (v) => setState(() => _income = v)),
        _SliderRow('Outras fontes de renda (INSS, aluguéis...)', brl(_other), _other, 0, 20000, 80, (v) => setState(() => _other = v)),
        _SliderRow('Investimento mensal', brl(_monthly), _monthly, 0, 30000, 300, (v) => setState(() => _monthly = v)),
        _SliderRow('Rentabilidade real (acima da inflação)', '${_rateText(_rate)}% a.a.', _rate, 0, 0.15, 60,
            (v) => setState(() => _rate = v)),
        _SliderRow('Expectativa de vida', '${_lifeExpectancy.round()} anos', _lifeExpectancy, 70, 110, 40,
            (v) => setState(() => _lifeExpectancy = math.max(v, _retire + 1))),
        const SizedBox(height: 8),
        Text('Patrimônio inicial considerado: ${brl(_p.value)} (seus investimentos cadastrados).',
            style: Theme.of(context).textTheme.bodySmall),
      ]),
    );

    final results = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: (ok ? incomeColor : debtColor).withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(children: [
          Icon(ok ? Icons.beach_access : Icons.flag_outlined, color: ok ? incomeColor : debtColor, size: 32),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              ok
                  ? 'No ritmo atual você chega aos ${_retire.round()} anos com ${brl(projected)} — acima dos ${brl(capitalNeeded)} necessários. 🎉'
                  : 'Você precisa investir ${brl(required)}/mês para se aposentar aos ${_retire.round()} anos '
                      'com ${brl(capitalNeeded)} acumulados.',
              style: const TextStyle(fontSize: 15),
            ),
          ),
        ]),
      ),
      const SizedBox(height: 16),
      TileGrid(minTileWidth: 180, children: [
        StatTile(label: 'Patrimônio necessário', value: capitalNeeded, color: brandColor, subtitle: 'Para render ${brl(needIncome)}/mês até ${_lifeExpectancy.round()} anos'),
        StatTile(label: 'Você terá aos ${_retire.round()}', value: projected, color: investColor),
        StatTile(label: 'Aporte mensal necessário', value: required, color: ok ? incomeColor : debtColor),
      ]),
      const SizedBox(height: 16),
      SectionCard(
        title: 'Projeção por idade',
        child: SizedBox(
          height: 320,
          child: _GrowthChart(
            xLabel: (x) => '${x.round()}',
            series: [
              _Series('Patrimônio projetado', investColor, path(_monthly)),
              _Series('Aposentadoria ideal', debtColor, path(required)),
            ],
          ),
        ),
      ),
    ]);

    return _ResponsiveSplit(left: inputs, right: results);
  }
}

class _SliderRow extends StatelessWidget {
  final String label, valueText;
  final double value, min, max;
  final int divisions;
  final ValueChanged<double> onChanged;
  const _SliderRow(this.label, this.valueText, this.value, this.min, this.max, this.divisions, this.onChanged);

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Text(label)),
        Text(valueText, style: const TextStyle(fontWeight: FontWeight.w600)),
      ]),
      Slider(value: value.clamp(min, max), min: min, max: max, divisions: divisions, onChanged: onChanged),
    ]);
  }
}

class _ResponsiveSplit extends StatelessWidget {
  final Widget left, right;
  const _ResponsiveSplit({required this.left, required this.right});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth > 900;
      return SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: wide
            ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 380, child: left),
                const SizedBox(width: 16),
                Expanded(child: right),
              ])
            : Column(children: [left, const SizedBox(height: 16), right]),
      );
    });
  }
}

class _Series {
  final String name;
  final Color color;
  final List<FlSpot> spots;
  _Series(this.name, this.color, this.spots);
}

class _GrowthChart extends StatelessWidget {
  final List<_Series> series;
  final String Function(double) xLabel;
  const _GrowthChart({required this.series, required this.xLabel});

  @override
  Widget build(BuildContext context) {
    final maxY = series.expand((s) => s.spots).fold(0.0, (m, p) => math.max(m, p.y));
    final minY = series.expand((s) => s.spots).fold(0.0, (m, p) => math.min(m, p.y));
    final grid = Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.4);
    return Column(children: [
      Wrap(spacing: 16, children: [
        for (final s in series)
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 12, height: 3, color: s.color),
            const SizedBox(width: 6),
            Text(s.name, style: Theme.of(context).textTheme.bodySmall),
          ]),
      ]),
      const SizedBox(height: 12),
      Expanded(
        child: LineChart(LineChartData(
          minY: minY < 0 ? minY * 1.08 : 0,
          maxY: maxY <= 0 ? 1 : maxY * 1.08,
          gridData: FlGridData(drawVerticalLine: false, getDrawingHorizontalLine: (_) => FlLine(color: grid, strokeWidth: 1)),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(),
            rightTitles: const AxisTitles(),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 64,
                getTitlesWidget: (v, m) => (v == m.max || v == m.min && v != 0) ? const SizedBox() : Text(brlCompact(v), style: const TextStyle(fontSize: 10)),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 24,
                // Só nos valores inteiros, para não repetir o rótulo (ex.: "1a" em 0,5 e 1,0).
                getTitlesWidget: (v, m) => (v - v.roundToDouble()).abs() > 1e-6
                    ? const SizedBox()
                    : Text(xLabel(v), style: const TextStyle(fontSize: 10)),
              ),
            ),
          ),
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              getTooltipItems: (spots) => [
                for (final s in spots)
                  LineTooltipItem('${series[s.barIndex].name}\n${brl(s.y)}', TextStyle(color: series[s.barIndex].color, fontSize: 12)),
              ],
            ),
          ),
          lineBarsData: [
            for (final s in series)
              LineChartBarData(
                spots: s.spots,
                color: s.color,
                barWidth: 2.5,
                dotData: const FlDotData(show: false),
                belowBarData: BarAreaData(show: true, color: s.color.withValues(alpha: 0.08)),
              ),
          ],
        )),
      ),
    ]);
  }
}

/// Reaproveitado pela tela de projeção.
class GrowthChart extends StatelessWidget {
  final List<(String, Color, List<FlSpot>)> series;
  final String Function(double) xLabel;
  const GrowthChart({super.key, required this.series, required this.xLabel});

  @override
  Widget build(BuildContext context) =>
      _GrowthChart(series: [for (final s in series) _Series(s.$1, s.$2, s.$3)], xLabel: xLabel);
}
