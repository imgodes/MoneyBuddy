import 'dart:math' as math;

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

/// Pontos das telas que os balões destacam. Cada chave marca um único widget (via [KeyedSubtree]).
abstract final class TourKeys {
  static final homeFree = GlobalKey(debugLabel: 'tour-home-free');
  static final homeFlow = GlobalKey(debugLabel: 'tour-home-flow');
  static final homeNeeds = GlobalKey(debugLabel: 'tour-home-needs');
  static final agendaSummary = GlobalKey(debugLabel: 'tour-agenda-summary');
  static final agendaFilters = GlobalKey(debugLabel: 'tour-agenda-filters');
  static final agendaCalendar = GlobalKey(debugLabel: 'tour-agenda-calendar');
  static final entriesTabs = GlobalKey(debugLabel: 'tour-entries-tabs');
  static final entriesToolbar = GlobalKey(debugLabel: 'tour-entries-toolbar');
  static final debtsOverview = GlobalKey(debugLabel: 'tour-debts-overview');
  static final investWealth = GlobalKey(debugLabel: 'tour-invest-wealth');
  static final investDeposits = GlobalKey(debugLabel: 'tour-invest-deposits');
  static final futureMonthly = GlobalKey(debugLabel: 'tour-future-monthly');
  static final futureWhatIf = GlobalKey(debugLabel: 'tour-future-whatif');
  static final plansOpen = GlobalKey(debugLabel: 'tour-plans-open');
}

class TourStep {
  final GlobalKey target;
  final String title;
  final String text;
  const TourStep(this.target, this.title, this.text);
}

/// Tour de cada aba do app, na ordem do menu (Início, Agenda, Lançamentos, Dívidas, Investimentos, Futuro, Planos).
/// Passos cujo alvo não está na tela (por exemplo, sem dados) ficam de fora.
final tours = <(String, List<TourStep>)>[
  (
    'inicio',
    [
      TourStep(
        TourKeys.homeFree,
        'Quanto dá para gastar',
        'É o que sobra até o fim do mês depois de pagar o previsto e guardar a meta de investimentos.',
      ),
      TourStep(
        TourKeys.homeFlow,
        'Entrou, saiu e na conta agora',
        '"Na conta agora" parte do saldo inicial do mês. Toque em Saldo inicial para informar quanto havia no dia 1º.',
      ),
      TourStep(
        TourKeys.homeNeeds,
        'O que precisa de você',
        'Contas vencidas ou da semana e gastos sem categoria. Resolva daqui mesmo, com Já paguei.',
      ),
    ],
  ),
  (
    'agenda',
    [
      TourStep(
        TourKeys.agendaSummary,
        'O mês em três números',
        'O que falta pagar (com a parte vencida em vermelho), o que já foi pago e o que vai entrar. '
            'Os números mudam conforme você marca as contas.',
      ),
      TourStep(
        TourKeys.agendaFilters,
        'Escolha o que ver',
        'Pendentes mostra só o que falta resolver e Concluídos, o que já foi pago ou recebido. '
            'Em Tipo, veja só faturas, dívidas, contas ou recebimentos.',
      ),
      TourStep(
        TourKeys.agendaCalendar,
        'O mês, dia a dia',
        'Cada ícone mostra a situação das contas do dia. Toque num dia para ver só o que vence nele.',
      ),
    ],
  ),
  (
    'lancamentos',
    [
      TourStep(
        TourKeys.entriesTabs,
        'Receitas, fixos e variáveis',
        'Cada cartão abre um grupo, com o total do mês e o orçado. Gastos variáveis abre primeiro.',
      ),
      TourStep(
        TourKeys.entriesToolbar,
        'Buscar e adicionar',
        'Busque por descrição ou valor. O botão ao lado adiciona no grupo aberto, e Selecionar '
            'categoriza ou exclui vários de uma vez.',
      ),
    ],
  ),
  (
    'dividas',
    [
      TourStep(
        TourKeys.debtsOverview,
        'Quando você fica livre',
        'O mês da última parcela e quanto todas as dívidas somam por mês. Em cada dívida, '
            'simule adiantar parcelas ou, no financiamento, amortizar.',
      ),
    ],
  ),
  (
    'investimentos',
    [
      TourStep(
        TourKeys.investWealth,
        'Quanto você tem',
        'O patrimônio investido, quanto já rendeu e a divisão entre os investimentos. '
            'Informe o saldo do extrato para ver o rendimento real.',
      ),
      TourStep(
        TourKeys.investDeposits,
        'Aporte do mês',
        'Quanto falta aportar para a meta do mês. Registre o aporte quando fizer.',
      ),
    ],
  ),
  (
    'futuro',
    [
      TourStep(
        TourKeys.futureWhatIf,
        'E se...?',
        'Experimente mudar o salário, uma receita extra como o 13º, uma parcela nova, um aporte maior '
            'ou amortizar o financiamento, e veja o efeito nos investimentos e mês a mês. '
            'Nada disso altera os seus dados.',
      ),
      TourStep(
        TourKeys.futureMonthly,
        'Mês a mês',
        'A receita, os gastos, os investimentos e o que sobra em cada mês. '
            'Aumente o período para ver em que época sobra ou falta dinheiro.',
      ),
    ],
  ),
  (
    'planos',
    [
      TourStep(
        TourKeys.plansOpen,
        'Posso comprar?',
        'Cada plano mostra a etapa (juntando, comprar, pagando) e compara à vista, parcelado ou com a caixinha.',
      ),
    ],
  ),
];

/// Camada do tour: escurece a tela, recorta um destaque em volta do alvo e mostra o balão ao lado.
/// [onDone] recebe true quando a pessoa pulou o tour antes do fim.
class TourLayer extends StatefulWidget {
  final List<TourStep> steps;
  final ValueChanged<bool> onDone;
  const TourLayer({super.key, required this.steps, required this.onDone});

  @override
  State<TourLayer> createState() => _TourLayerState();
}

class _TourLayerState extends State<TourLayer> {
  int _i = 0;
  Rect? _rect;

  @override
  void initState() {
    super.initState();
    _show(0);
  }

  @override
  void didUpdateWidget(TourLayer old) {
    super.didUpdateWidget(old);
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  /// Rola até o alvo do passo [i] e mede onde ele ficou.
  Future<void> _show(int i) async {
    setState(() => _i = i);
    final ctx = widget.steps[i].target.currentContext;
    if (ctx != null && ctx.mounted) {
      await Scrollable.ensureVisible(ctx, alignment: 0.05, duration: const Duration(milliseconds: 250));
    }
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  void _measure() {
    if (!mounted) return;
    final me = context.findRenderObject() as RenderBox?;
    final target = widget.steps[_i].target.currentContext?.findRenderObject() as RenderBox?;
    Rect? r;
    if (me != null && target != null && target.attached && target.hasSize) {
      r = target.localToGlobal(Offset.zero, ancestor: me) & target.size;
    }
    if (r != _rect) setState(() => _rect = r);
  }

  void _next() => _i == widget.steps.length - 1 ? widget.onDone(false) : _show(_i + 1);

  @override
  Widget build(BuildContext context) {
    final step = widget.steps[_i];
    final n = widget.steps.length;
    final last = _i == n - 1;
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;

    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => widget.onDone(true)},
      child: LayoutBuilder(
        builder: (context, c) {
          final size = c.biggest;
          final hole = _rect?.inflate(6).intersect(Offset.zero & size);
          final w = math.min(340.0, size.width - 32);
          final balloon = Semantics(
            scopesRoute: true,
            namesRoute: true,
            explicitChildNodes: true,
            label: step.title,
            child: Material(
              elevation: 8,
              color: scheme.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(16),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${_i + 1} de $n', style: t.labelSmall?.copyWith(color: scheme.primary)),
                    const SizedBox(height: 4),
                    Text(step.title, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Text(step.text, style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
                    ),
                    const SizedBox(height: 8),
                    // Lado a lado se couber; senão, um embaixo do outro (fontes grandes, janela estreita).
                    SizedBox(
                      width: double.infinity,
                      child: OverflowBar(
                        alignment: MainAxisAlignment.spaceBetween,
                        overflowAlignment: OverflowBarAlignment.end,
                        children: [
                          if (n == 1)
                            const SizedBox.shrink()
                          else if (_i == 0)
                            TextButton(onPressed: () => widget.onDone(true), child: const Text('Pular tour'))
                          else
                            TextButton(onPressed: () => _show(_i - 1), child: const Text('Voltar')),
                          FilledButton(autofocus: true, onPressed: _next, child: Text(last ? 'Entendi' : 'Próximo')),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );

          // Balão abaixo do alvo se couber; senão acima; senão ao lado; senão no rodapé, por cima do alvo.
          // Sem alvo medido, no centro.
          const room = 240.0; // altura aproximada do balão com folga
          final Widget placed;
          if (hole == null) {
            placed = Center(child: SizedBox(width: w, child: balloon));
          } else {
            final left = hole.left.clamp(16.0, math.max(16.0, size.width - w - 16)).toDouble();
            final sideTop = hole.top.clamp(16.0, math.max(16.0, size.height - room)).toDouble();
            if (size.height - hole.bottom >= room) {
              placed = Positioned(left: left, width: w, top: hole.bottom + 12, child: balloon);
            } else if (hole.top >= room) {
              placed = Positioned(left: left, width: w, bottom: size.height - hole.top + 12, child: balloon);
            } else if (size.width - hole.right >= w + 28) {
              placed = Positioned(left: hole.right + 12, width: w, top: sideTop, child: balloon);
            } else if (hole.left >= w + 28) {
              placed = Positioned(left: hole.left - w - 12, width: w, top: sideTop, child: balloon);
            } else {
              placed = Positioned(left: (size.width - w) / 2, width: w, bottom: 16, child: balloon);
            }
          }

          return Stack(
            children: [
              // Bloqueia o resto da tela enquanto o tour está aberto.
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {},
                  child: CustomPaint(painter: _ScrimPainter(hole, scheme.primaryContainer)),
                ),
              ),
              placed,
            ],
          );
        },
      ),
    );
  }
}

class _ScrimPainter extends CustomPainter {
  final Rect? hole;
  final Color ring;
  _ScrimPainter(this.hole, this.ring);

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size);
    final rr = hole == null ? null : RRect.fromRectAndRadius(hole!, const Radius.circular(16));
    if (rr != null) path.addRRect(rr);
    canvas.drawPath(path, Paint()..color = Colors.black.withValues(alpha: 0.45));
    if (rr != null) {
      canvas.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = ring,
      );
    }
  }

  @override
  bool shouldRepaint(_ScrimPainter old) => old.hole != hole || old.ring != ring;
}
