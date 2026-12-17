import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../logic/first_steps.dart';
import '../theme.dart';
import '../utils/month.dart';
import 'import_screen.dart';
import 'settings_screen.dart';

/// Título, explicação e botão de cada passo, na ordem de [firstStepIds].
const _texts = <String, (String, String, String)>{
  'saldo': ('Informar o saldo inicial do mês', 'Quanto havia na conta no dia 1º', 'Informar'),
  'renda': ('Cadastrar a renda', 'Salário e outras entradas do mês', 'Cadastrar'),
  'fixas': ('Marcar as contas fixas', 'Aluguel, energia, internet...', 'Cadastrar'),
  'cartoes': ('Cadastrar os cartões de crédito', 'Para saber em qual fatura cada compra cai', 'Cadastrar'),
  'fatura': ('Importar a fatura do cartão', 'Traz as compras e as parcelas que faltam', 'Importar'),
  'orcamento': ('Definir o orçamento de gastos variáveis', 'Mercado, restaurantes, transporte...', 'Definir'),
};

/// Lista "Primeiros passos" no topo do Início. Some de vez com "Já conheço tudo" ou ao fechar depois de concluir.
class FirstStepsCard extends StatelessWidget {
  final ValueChanged<int> onNavigate;
  final VoidCallback onEditCash;
  const FirstStepsCard({super.key, required this.onNavigate, required this.onEditCash});

  Future<void> _openImport(BuildContext context) async {
    final msg = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const ImportScreen()));
    if (!context.mounted || msg == null) return;
    onNavigate(2);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  void _openSettings(BuildContext context, int section) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => SettingsScreen(initialSection: section)));

  void _act(BuildContext context, String id) => switch (id) {
    'saldo' => onEditCash(),
    'renda' || 'fixas' => onNavigate(2),
    'cartoes' => _openSettings(context, 1),
    'fatura' => _openImport(context),
    _ => _openSettings(context, 0),
  };

  void _dismiss(BuildContext context, AppState s) {
    final st = s.data.settings;
    final (hidden, tipsOff) = (st.firstStepsHidden, st.tipsOff);
    s.updateFirstSteps(done: true, hidden: false, tipsOff: true);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Primeiros passos concluídos e balões de ajuda desligados. Para rever, vá em Configurações.'),
        persist: false,
        action: SnackBarAction(
          label: 'Desfazer',
          onPressed: () => s.updateFirstSteps(done: false, hidden: hidden, tipsOff: tipsOff),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final st = s.data.settings;
    if (st.firstStepsDone) return const SizedBox.shrink();
    final steps = firstSteps(s.data, s.calc, YearMonth.now());
    final done = steps.where((x) => x.done).length;
    final doneLabel = '$done de ${steps.length} feitos';
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;

    if (st.firstStepsHidden) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Icon(Icons.checklist, size: 18, color: scheme.onSurfaceVariant),
            Text('Primeiros passos escondidos · $doneLabel', style: TextStyle(color: scheme.onSurfaceVariant)),
            TextButton(onPressed: () => s.updateFirstSteps(hidden: false), child: const Text('Mostrar de novo')),
          ],
        ),
      );
    }

    final allDone = done == steps.length;
    final anyAuto = steps.any((x) => x.auto);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: scheme.primaryContainer),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 16,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircleAvatar(
                        radius: 22,
                        backgroundColor: scheme.primaryContainer,
                        child: Icon(Icons.checklist, color: scheme.onPrimaryContainer),
                      ),
                      const SizedBox(width: 12),
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Primeiros passos', style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                            Text(
                              anyAuto ? 'Marcamos o que você já tem no app · $doneLabel' : doneLabel,
                              style: TextStyle(color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    children: [
                      SizedBox(
                        width: 160,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: done / steps.length,
                            minHeight: 8,
                            semanticsLabel: 'Primeiros passos',
                          ),
                        ),
                      ),
                      TextButton(onPressed: () => s.updateFirstSteps(hidden: true), child: const Text('Esconder por agora')),
                      OutlinedButton.icon(
                        onPressed: () => _dismiss(context, s),
                        icon: const Icon(Icons.done_all, size: 18),
                        label: const Text('Já conheço tudo'),
                      ),
                    ],
                  ),
                ],
              ),
              if (allDone) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  decoration: BoxDecoration(color: incomeColor.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
                  child: Row(
                    children: [
                      const Icon(Icons.celebration, color: incomeColor),
                      const SizedBox(width: 12),
                      const Expanded(child: Text('Tudo certo! Seu mês está completo. Ao fechar, esta lista não volta.')),
                      FilledButton(
                        onPressed: () => s.updateFirstSteps(done: true, hidden: false),
                        child: const Text('Fechar lista'),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 8),
              LayoutBuilder(
                builder: (context, c) {
                  final cols = (c.maxWidth / 320).floor().clamp(1, 3);
                  final w = (c.maxWidth - (cols - 1) * 24) / cols;
                  return Wrap(
                    spacing: 24,
                    children: [
                      for (final step in steps)
                        SizedBox(
                          width: w,
                          child: _StepTile(step: step, onAction: () => _act(context, step.id)),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StepTile extends StatelessWidget {
  final FirstStep step;
  final VoidCallback onAction;
  const _StepTile({required this.step, required this.onAction});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final scheme = Theme.of(context).colorScheme;
    final (title, hint, action) = _texts[step.id]!;
    final Widget mark;
    if (step.auto) {
      mark = Tooltip(
        message: 'Feito: já está nos seus dados',
        child: CircleAvatar(
          radius: 16,
          backgroundColor: scheme.primary,
          child: Icon(Icons.check, size: 18, color: scheme.onPrimary),
        ),
      );
    } else {
      mark = IconButton(
        tooltip: step.checked ? 'Desmarcar: $title' : 'Marcar como feito: $title',
        onPressed: () => s.setFirstStepChecked(step.id, !step.checked),
        icon: Icon(step.checked ? Icons.check_circle : Icons.radio_button_unchecked),
        color: step.checked ? scheme.primary : scheme.outline,
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5))),
      ),
      child: Row(
        children: [
          SizedBox(width: 40, child: Center(child: mark)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.w500,
                    color: step.done ? scheme.onSurfaceVariant : null,
                    decoration: step.done ? TextDecoration.lineThrough : null,
                  ),
                ),
                Text(
                  step.fromData ?? hint,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          if (!step.done) ...[const SizedBox(width: 8), OutlinedButton(onPressed: onAction, child: Text(action))],
        ],
      ),
    );
  }
}
