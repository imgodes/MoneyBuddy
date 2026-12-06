import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../services/update_service.dart';

/// Pergunta e inicia a atualização automática (baixa, instala e reabre o app).
Future<void> startSelfUpdate(BuildContext context) async {
  final u = context.read<UpdateService>();
  final state = context.read<AppState>();
  final v = u.latest?.version;
  if (v == null) return;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text('Atualizar para a versão $v'),
      content: Text(
        'O MoneyBuddy vai baixar a nova versão, fechar e abrir de novo já atualizado. '
        'Seus dados são mantidos.'
        '${u.os == 'linux' ? '\n\nO sistema vai pedir sua senha para instalar o pacote.' : ''}',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Agora não')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Atualizar')),
      ],
    ),
  );
  if (ok != true) return;
  await u.installUpdate(beforeRestart: state.flush);
}

String installPhaseText(UpdateService u) => switch (u.phase) {
      InstallPhase.downloading =>
        'Baixando a versão ${u.latest?.version}${u.progress == null ? '...' : ' · ${(u.progress! * 100).round()}%'}',
      InstallPhase.verifying => 'Conferindo o arquivo baixado...',
      InstallPhase.installing => 'Instalando... o MoneyBuddy vai reabrir em instantes.',
      InstallPhase.failed => 'Não foi possível atualizar: ${u.installError}',
      InstallPhase.none => '',
    };
