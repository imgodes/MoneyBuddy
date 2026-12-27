import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/month.dart';

/// Seletor "< Dezembro de 2026 >" ligado ao mês global. Clicar no mês abre a escolha; fora do mês de hoje,
/// "voltar para hoje" aparece embaixo.
class MonthSelector extends StatelessWidget {
  const MonthSelector({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final scheme = Theme.of(context).colorScheme;
    final isCurrent = s.selectedMonth == YearMonth.now();
    Widget arrow(IconData icon, int delta, String tip) => IconButton(
      icon: Icon(icon, size: 20),
      visualDensity: VisualDensity.compact,
      onPressed: () => s.shiftMonth(delta),
      tooltip: tip,
    );
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          arrow(Icons.chevron_left, -1, 'Mês anterior'),
          Column(mainAxisSize: MainAxisSize.min, children: [
            Tooltip(
              message: 'Escolher o mês',
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () async {
                  final m = await pickMonth(context, s.selectedMonth);
                  if (m != null) s.setMonth(m);
                },
                child: Padding(
                  padding: EdgeInsets.fromLTRB(8, isCurrent ? 10 : 4, 8, isCurrent ? 10 : 0),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.calendar_today_outlined, size: 16, color: scheme.primary),
                    const SizedBox(width: 8),
                    Text(s.selectedMonth.label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                  ]),
                ),
              ),
            ),
            if (!isCurrent)
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () => s.setMonth(YearMonth.now()),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(6, 0, 6, 4),
                  child: Text('voltar para hoje', style: TextStyle(fontSize: 12, color: scheme.primary)),
                ),
              ),
          ]),
          arrow(Icons.chevron_right, 1, 'Próximo mês'),
        ]),
      ),
    );
  }
}

/// Etiqueta de status: fundo suave da cor, texto no tom legível e, de preferência, um ícone.
class Pill extends StatelessWidget {
  final String text;
  final Color color;
  final IconData? icon;
  const Pill(this.text, {super.key, required this.color, this.icon});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(color: color.soft(context), borderRadius: BorderRadius.circular(999)),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      if (icon != null) ...[Icon(icon, size: 14, color: color.ink(context)), const SizedBox(width: 6)],
      Flexible(
        child: Text(
          text,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: color.ink(context), fontWeight: FontWeight.w600),
        ),
      ),
    ]),
  );
}

/// Ícone num quadrado (ou círculo) com o fundo suave da cor.
class IconBadge extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;
  final bool round;
  const IconBadge(this.icon, {super.key, required this.color, this.size = 40, this.round = false});

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: color.soft(context),
      borderRadius: BorderRadius.circular(round ? size / 2 : size * 0.3),
    ),
    child: Icon(icon, size: size * 0.5, color: color.ink(context)),
  );
}

/// Número de destaque no topo de uma tela: ícone, rótulo, valor e uma linha de detalhe.
class SummaryCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final double value;
  final String note;

  /// Parte da linha de detalhe que pede atenção, na cor [highlightColor] (padrão: [color]).
  final String? highlight;
  final Color? highlightColor;
  const SummaryCard({
    super.key,
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
    required this.note,
    this.highlight,
    this.highlightColor,
  });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          IconBadge(icon, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: t.bodySmall?.copyWith(color: muted, fontWeight: FontWeight.w600)),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(brl(value), style: t.headlineSmall?.copyWith(fontSize: 23, fontWeight: FontWeight.w700)),
              ),
              Text.rich(
                TextSpan(
                  text: highlight == null || note.isEmpty ? note : '$note · ',
                  children: [
                    if (highlight != null)
                      TextSpan(
                        text: highlight,
                        style: TextStyle(color: (highlightColor ?? color).ink(context), fontWeight: FontWeight.w600),
                      ),
                  ],
                ),
                style: t.bodySmall?.copyWith(color: muted),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Ícone ⓘ ao lado de um termo. A explicação aparece ao passar o mouse, ao chegar pelo teclado (Tab)
/// ou ao clicar, sem abrir janela nem tirar a pessoa do que está fazendo.
class InfoTip extends StatefulWidget {
  /// O termo explicado, para o leitor de tela ("O que é Livre para gastar?").
  final String term;
  final String message;
  final double size;
  const InfoTip({super.key, required this.term, required this.message, this.size = 18});

  @override
  State<InfoTip> createState() => _InfoTipState();
}

class _InfoTipState extends State<InfoTip> {
  final _tip = GlobalKey<TooltipState>();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      key: _tip,
      message: widget.message,
      triggerMode: TooltipTriggerMode.manual,
      showOnFocus: true,
      excludeFromSemantics: true,
      waitDuration: const Duration(milliseconds: 250),
      showDuration: const Duration(seconds: 10),
      constraints: const BoxConstraints(maxWidth: 320),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Semantics(
        button: true,
        label: 'O que é ${widget.term}?',
        hint: widget.message,
        child: InkResponse(
          radius: widget.size,
          onTap: () => _tip.currentState?.ensureTooltipVisible(),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Icon(Icons.info_outline, size: widget.size, color: scheme.onSurfaceVariant),
          ),
        ),
      ),
    );
  }
}

class SectionCard extends StatelessWidget {
  final String? title;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;
  final EdgeInsetsGeometry padding;

  const SectionCard({
    super.key,
    this.title,
    this.subtitle,
    this.trailing,
    required this.child,
    this.padding = const EdgeInsets.all(20),
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: padding,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (title != null) ...[
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title!, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                    ),
                ]),
              ),
              ?trailing,
            ]),
            const SizedBox(height: 12),
          ],
          child,
        ]),
      ),
    );
  }
}

class StatTile extends StatelessWidget {
  final String label;
  final double value;
  final Color? color;
  final String? subtitle;
  final IconData? icon;
  final VoidCallback? onTap;

  /// Ícone no canto quando o tile é tocável (padrão: lápis de editar).
  final IconData actionIcon;

  const StatTile({
    super.key,
    required this.label,
    required this.value,
    this.color,
    this.subtitle,
    this.icon,
    this.onTap,
    this.actionIcon = Icons.edit_outlined,
  });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              if (icon != null) ...[Icon(icon, size: 16, color: color?.ink(context)), const SizedBox(width: 6)],
              Expanded(child: Text(label, style: t.bodySmall, overflow: TextOverflow.ellipsis)),
              if (onTap != null) Icon(actionIcon, size: 14, color: t.bodySmall?.color),
            ]),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(brl(value), style: t.titleLarge?.copyWith(color: color?.ink(context), fontWeight: FontWeight.w600)),
            ),
            const SizedBox(height: 2),
            // Espaço de duas linhas sempre reservado, para os tiles do grid terem a mesma altura.
            Stack(children: [
              Text(' \n ', style: t.bodySmall),
              if (subtitle != null)
                Text(
                  subtitle!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// Grid responsivo de tiles.
class TileGrid extends StatelessWidget {
  final List<Widget> children;
  final double minTileWidth;
  const TileGrid({super.key, required this.children, this.minTileWidth = 170});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final cols = (c.maxWidth / minTileWidth).floor().clamp(1, children.length);
      const gap = 12.0;
      final w = (c.maxWidth - gap * (cols - 1)) / cols;
      // Linhas com altura igual: cada tile estica até o mais alto da linha.
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (var i = 0; i < children.length; i += cols) ...[
          if (i > 0) const SizedBox(height: gap),
          IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (var j = i; j < i + cols && j < children.length; j++) ...[
                if (j > i) const SizedBox(width: gap),
                SizedBox(width: w, child: children[j]),
              ],
            ]),
          ),
        ],
      ]);
    });
  }
}

/// Itens lado a lado em colunas iguais: três na janela larga, uma na estreita.
/// Diferente do [TileGrid], poucos itens não esticam para ocupar a linha toda.
class EvenColumns extends StatelessWidget {
  final List<Widget> children;
  const EvenColumns({super.key, required this.children});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      const gap = 24.0;
      final cols = (c.maxWidth / 320).floor().clamp(1, 3);
      final w = (c.maxWidth - gap * (cols - 1)) / cols;
      return Wrap(
        spacing: gap,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [for (final x in children) SizedBox(width: w, child: x)],
      );
    },
  );
}

/// Barra "orçado x real": Mês R$X (Restam R$Y) — Meta R$Z.
class BudgetBar extends StatelessWidget {
  final double actual;
  final double budget;
  final Color color;
  final bool compact;

  const BudgetBar({super.key, required this.actual, required this.budget, required this.color, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme.bodySmall;
    final over = budget > 0 && actual > budget;
    final ratio = budget > 0 ? (actual / budget).clamp(0.0, 1.0) : (actual > 0 ? 1.0 : 0.0);
    final barColor = over ? expenseColor : color;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: LinearProgressIndicator(
          value: ratio,
          minHeight: compact ? 5 : 7,
          color: barColor,
          backgroundColor: barColor.withValues(alpha: 0.12),
        ),
      ),
      const SizedBox(height: 4),
      Row(children: [
        Expanded(
          child: Text.rich(
            TextSpan(children: [
              TextSpan(text: 'Real: ${brl(actual)}'),
              if (budget > 0)
                TextSpan(
                  text: over ? '  (estourou ${brl(actual - budget)})' : '  (restam ${brl(budget - actual)})',
                  style: TextStyle(color: over ? expenseColor.ink(context) : null),
                ),
            ]),
            style: t,
          ),
        ),
        Text(budget > 0 ? 'Orçado: ${brl(budget)}' : 'Sem orçamento', style: t?.copyWith(color: brandColor.ink(context))),
      ]),
    ]);
  }
}

class MoneyField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final bool required;
  final String? helper;
  final bool autofocus;
  final bool allowNegative;

  /// Não aceita zero.
  final bool positive;

  const MoneyField({
    super.key,
    required this.controller,
    required this.label,
    this.required = true,
    this.helper,
    this.autofocus = false,
    this.allowNegative = false,
    this.positive = false,
  });

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      autofocus: autofocus,
      decoration: InputDecoration(labelText: label, prefixText: 'R\$ ', helperText: helper),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(allowNegative ? r'[0-9.,\-]' : r'[0-9.,]'))],
      validator: (v) {
        if (!required && (v == null || v.trim().isEmpty)) return null;
        final p = parseMoney(v ?? '');
        if (p == null || (positive && p == 0)) return 'Informe um valor';
        if (p < 0 && !allowNegative) return 'Valor inválido';
        return null;
      },
    );
  }
}

/// Campo de porcentagem: mostra "11,5"; use [ratioOf] para ler como fração (0.115).
class PercentField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String suffix;
  final double max;
  final String? helper;
  final ValueChanged<String>? onChanged;

  const PercentField({
    super.key,
    required this.controller,
    required this.label,
    this.suffix = '%',
    this.max = 100,
    this.helper,
    this.onChanged,
  });

  static double? ratioOf(TextEditingController c) {
    final v = parseMoney(c.text);
    return v == null ? null : v / 100;
  }

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    decoration: InputDecoration(labelText: label, suffixText: suffix, helperText: helper, helperMaxLines: 2),
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
    onChanged: onChanged,
    validator: (v) {
      final p = parseMoney(v ?? '');
      if (p == null) return 'Informe a taxa';
      if (p > max) return 'Máximo ${percentInput(max / 100)}%';
      return null;
    },
  );
}

class IntField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final int min;
  final int? max;
  final String? helper;
  final ValueChanged<String>? onChanged;

  const IntField({super.key, required this.controller, required this.label, this.min = 1, this.max, this.helper, this.onChanged});

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      decoration: InputDecoration(labelText: label, helperText: helper),
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      onChanged: onChanged,
      validator: (v) {
        final n = int.tryParse(v ?? '');
        if (n == null) return 'Obrigatório';
        if (n < min) return 'Mínimo $min';
        if (max != null && n > max!) return 'Máximo $max';
        return null;
      },
    );
  }
}

Future<bool> confirmDialog(BuildContext context, String title, String message, {String confirm = 'Excluir'}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(confirm)),
      ],
    ),
  );
  return r ?? false;
}

/// Diálogo simples para digitar um valor em R$.
Future<double?> askMoney(BuildContext context, String title,
    {double? initial, String? message, bool allowNegative = false, Widget? extraAction}) async {
  final ctrl = TextEditingController(text: initial == null ? '' : moneyInput(initial));
  final key = GlobalKey<FormState>();
  return showDialog<double>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Form(
        key: key,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (message != null) ...[Text(message), const SizedBox(height: 12)],
          MoneyField(controller: ctrl, label: 'Valor', autofocus: true, allowNegative: allowNegative),
        ]),
      ),
      actions: [
        ?extraAction,
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
        FilledButton(
          onPressed: () {
            if (key.currentState!.validate()) Navigator.pop(c, parseMoney(ctrl.text));
          },
          child: const Text('Salvar'),
        ),
      ],
    ),
  );
}

/// Margem das telas: menor na janela estreita, para sobrar lugar para o conteúdo. Embaixo, com a barra de
/// navegação (menos de 900 px), sobra espaço para o botão flutuante não cobrir o último item.
EdgeInsets pagePadding(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width;
  final side = width < 600 ? 16.0 : 24.0;
  return EdgeInsets.fromLTRB(side, 4, side, width < 900 ? 96 : 32);
}

/// Diálogo simples para digitar uma porcentagem. Recebe e devolve como fração (0.045 = 4,5%).
Future<double?> askPercent(BuildContext context, String title, {double? initial, double max = 100}) {
  final ctrl = TextEditingController(text: initial == null ? '' : percentInput(initial));
  final key = GlobalKey<FormState>();
  return showDialog<double>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Form(
        key: key,
        child: PercentField(controller: ctrl, label: 'Taxa por ano', max: max),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
        FilledButton(
          onPressed: () {
            if (key.currentState!.validate()) Navigator.pop(c, PercentField.ratioOf(ctrl));
          },
          child: const Text('Salvar'),
        ),
      ],
    ),
  );
}

/// Abre um formulário como bottom sheet (mobile) ou diálogo (telas largas).
Future<T?> showFormSheet<T>(BuildContext context, Widget child) {
  final wide = MediaQuery.sizeOf(context).width > 700;
  if (wide) {
    return showDialog<T>(
      context: context,
      builder: (c) => Dialog(
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560, maxHeight: 760), child: child),
      ),
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (c) => Padding(padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom), child: child),
  );
}

/// Estrutura padrão de formulário com título, conteúdo rolável e botões.
class FormScaffold extends StatelessWidget {
  final String title;
  final GlobalKey<FormState> formKey;
  final List<Widget> children;
  final VoidCallback onSave;
  final VoidCallback? onDelete;

  const FormScaffold({
    super.key,
    required this.title,
    required this.formKey,
    required this.children,
    required this.onSave,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Form(
      key: formKey,
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 12, 4),
          child: Row(children: [
            Expanded(child: Text(title, style: Theme.of(context).textTheme.titleLarge)),
            if (onDelete != null)
              IconButton(onPressed: onDelete, icon: const Icon(Icons.delete_outline), tooltip: 'Excluir'),
          ]),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _spaced(children)),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
            const SizedBox(width: 8),
            FilledButton(onPressed: onSave, child: const Text('Salvar')),
          ]),
        ),
      ]),
    );
  }

  static List<Widget> _spaced(List<Widget> ws) => [
        for (var i = 0; i < ws.length; i++) ...[if (i > 0) const SizedBox(height: 14), ws[i]],
      ];
}

/// Seleção de mês (ano/mês) via diálogo.
Future<YearMonth?> pickMonth(BuildContext context, YearMonth initial, {String? title}) async {
  var year = initial.year;
  return showDialog<YearMonth>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: Text(title ?? 'Escolha o mês'),
        content: SizedBox(
          width: 320,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              IconButton(onPressed: () => set(() => year--), icon: const Icon(Icons.chevron_left)),
              Text('$year', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
              IconButton(onPressed: () => set(() => year++), icon: const Icon(Icons.chevron_right)),
            ]),
            GridView.count(
              shrinkWrap: true,
              crossAxisCount: 4,
              childAspectRatio: 1.6,
              children: [
                for (var m = 1; m <= 12; m++)
                  Padding(
                    padding: const EdgeInsets.all(3),
                    child: YearMonth(year, m) == initial
                        ? FilledButton(
                            style: ButtonStyle(padding: WidgetStateProperty.all(EdgeInsets.zero)),
                            onPressed: () => Navigator.pop(c, YearMonth(year, m)),
                            child: Text(YearMonth(year, m).shortLabel.split('/').first),
                          )
                        : OutlinedButton(
                            style: ButtonStyle(padding: WidgetStateProperty.all(EdgeInsets.zero)),
                            onPressed: () => Navigator.pop(c, YearMonth(year, m)),
                            child: Text(YearMonth(year, m).shortLabel.split('/').first),
                          ),
                  ),
              ],
            ),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar'))],
      ),
    ),
  );
}

/// Tela ou lista vazia. Com [title], é o estado vazio que ensina: ícone na cor da tela ([tint]), título,
/// para que serve a tela ([message]) e a primeira ação ([action], de preferência um FilledButton) com uma
/// alternativa ([secondary]). Sem [title], é o aviso simples e cinza (busca sem resultado, dia sem contas).
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String message;
  final Widget? action;
  final String? title;
  final Color? tint;
  final Widget? secondary;
  const EmptyState({
    super.key,
    required this.icon,
    required this.message,
    this.action,
    this.title,
    this.tint,
    this.secondary,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (title == null) {
      final c = scheme.onSurfaceVariant;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
        child: Column(children: [
          Icon(icon, size: 40, color: c),
          const SizedBox(height: 8),
          Text(message, textAlign: TextAlign.center, style: TextStyle(color: c)),
          if (action != null) ...[const SizedBox(height: 12), action!],
        ]),
      );
    }
    final t = Theme.of(context).textTheme;
    final ink = (tint ?? scheme.primary).ink(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(color: ink.withValues(alpha: 0.14), shape: BoxShape.circle),
              child: Icon(icon, size: 32, color: ink),
            ),
            const SizedBox(height: 12),
            Text(title!, textAlign: TextAlign.center, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Text(message, textAlign: TextAlign.center, style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
            if (action != null || secondary != null) ...[
              const SizedBox(height: 16),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [?action, ?secondary],
              ),
            ],
          ]),
        ),
      ),
    );
  }
}

/// Campo de data que abre o calendário.
class DateField extends StatelessWidget {
  final String label;
  final DateTime date;
  final ValueChanged<DateTime> onChanged;

  /// Primeira data que dá para escolher (padrão: 2000).
  final DateTime? first;
  const DateField({super.key, required this.label, required this.date, required this.onChanged, this.first});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () async {
        final d = await showDatePicker(
          context: context,
          initialDate: date,
          // O calendário não abre se a data atual ficar antes da primeira.
          firstDate: first == null ? DateTime(2000) : (date.isBefore(first!) ? date : first!),
          lastDate: DateTime(2100),
        );
        if (d != null) onChanged(d);
      },
      child: InputDecorator(
        decoration: InputDecoration(labelText: label, suffixIcon: const Icon(Icons.calendar_today, size: 18)),
        child: Text(dateBr(date)),
      ),
    );
  }
}
