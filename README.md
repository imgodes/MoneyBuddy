# MoneyBuddy

<img src="assets/icon/icon.png" width="96" align="right" alt="MoneyBuddy">

App desktop (Windows, Linux e macOS) em Flutter para substituir planilhas de finanças pessoais.

## Download

Baixe o instalador da [última versão](https://github.com/imgodes/MoneyBuddy/releases/latest):

| Sistema | Arquivo | Como instalar |
|---|---|---|
| macOS (Intel e Apple Silicon) | `MoneyBuddy-X.Y.Z-macos.dmg` | Abra o `.dmg` e arraste para *Aplicativos*. Na 1ª vez: botão direito › **Abrir**. |
| Windows 10/11 | `MoneyBuddy-X.Y.Z-windows-setup.exe` | Execute o instalador (não precisa de administrador). |
| Linux (Debian/Ubuntu) | `moneybuddy_X.Y.Z_amd64.deb` | `sudo apt install ./moneybuddy_X.Y.Z_amd64.deb` |

> O app ainda não é assinado digitalmente, então macOS e Windows mostram um aviso na primeira execução.
> No macOS, se aparecer "está danificado": `xattr -dr com.apple.quarantine /Applications/MoneyBuddy.app`

O app verifica novas versões no GitHub e se atualiza sozinho: clique em **Atualizar agora**, ele baixa, confere o checksum (SHA-256), instala e reabre. No Linux o sistema pede a senha para instalar o `.deb`; no macOS o app precisa estar na pasta *Aplicativos*.

## Funcionalidades (Fase 1)

- **Vencimentos**: calendário do mês com contas fixas, faturas de cartão, parcelas de dívidas e recebimentos, cada um com status (a pagar, vence em breve, atrasado, pago). Marque como pago com um clique; o Resumo mostra os próximos 7 dias.
- **Resumo do mês**: receitas, gastos, dívidas, aportes e saldo previsto; nota de *saúde financeira* com dicas; gráfico por categoria; faturas de cartão que vencem no mês.
- **Lançamentos** com **orçado x real** por categoria personalizável:
  - **Receitas** (recorrentes ou pontuais, com dia do recebimento e ajuste por mês).
  - **Gastos fixos**: recorrentes todo mês (com data de fim opcional), marcação de pago e ajuste de valor em um mês.
  - **Gastos variáveis**: à vista ou parcelados, mostrando "parcela 3/10 · faltam 7". Dá para cadastrar um parcelamento que já está em andamento.
- **Cartões de crédito**: dia de fechamento e de vencimento. Toda compra no cartão entra no **mês do vencimento da fatura** (compras a partir do fechamento vão para a fatura seguinte).
- **Dívidas**: parcela mensal, quantas faltam, quando termina, saldo devedor, data em que fica livre de dívidas.
- **Investimentos**: aportes e saldos mês a mês, rendimento real (R$ e %), rendimento do último mês, projeção em X anos.
- **Futuro**: projeção de caixa, investimentos e patrimônio para 1 a 10 anos, mais os meses em que parcelas e dívidas terminam.
- **Simuladores**: juros compostos (com ou sem inflação) e independência financeira.
- **Importar fatura** (botão *Importar fatura* no topo):
  - **Nubank**: CSV exportado pelo app (`Nubank_AAAA-MM-DD.csv`; a data do nome é usada como vencimento).
  - **Inter**: PDF da fatura (vencimento e total lidos do documento; o app confere se a soma bate).
  - Tudo entra em **Sem categoria**. Toque no lançamento para categorizar; dá para aplicar a mesma categoria a todos com a mesma descrição.
  - Pagamentos da fatura e "valor pendente do mês anterior" são ignorados; estornos ficam desmarcados.
  - Parcelados entram com as parcelas restantes nos meses seguintes, e reimportar (ou importar a fatura seguinte) não duplica.
- **Backup**: exportar/restaurar JSON em Configurações › Geral e backup.

Os dados ficam salvos localmente (shared_preferences).

## Rodando

```bash
flutter pub get
flutter run -d macos     # ou: -d windows / -d linux
```

Build de distribuição (cada build precisa ser feito no próprio sistema operacional):

```bash
flutter build macos
flutter build windows
flutter build linux
```

Testes: `flutter test`

## Publicando uma nova versão

1. Atualize `version:` no `pubspec.yaml` (opcional — o CI usa a versão da tag).
2. Crie e envie a tag:

```bash
git tag v1.2.0 && git push origin v1.2.0
```

O workflow [`release.yml`](.github/workflows/release.yml) roda os testes, gera `.dmg`, `-setup.exe` e `.deb` e publica tudo em *Releases*.

Ícone: edite `assets/icon/source.png` e rode `dart run tool/make_icons.dart && dart run flutter_launcher_icons`.

## Estrutura

- `lib/models/` – modelos e serialização JSON
- `lib/logic/billing.dart` – regra do cartão (mês de cobrança) e parcelas
- `lib/logic/finance.dart` – resumo mensal, projeção e matemática de investimentos
- `lib/data/app_state.dart` – estado global e persistência
- `lib/services/update_service.dart` – verificação de atualizações via GitHub Releases
- `lib/services/self_updater.dart` – download verificado e instalação automática por sistema
- `lib/services/mac_migration.dart` – cópia única dos dados da antiga sandbox do macOS (até a 1.1)
- `lib/import/` – leitura das faturas (Nubank CSV, Inter PDF) e regras de importação
- `packaging/` – scripts dos instaladores (DMG, Inno Setup, .deb)
- `lib/screens/` – telas

## Fase 2 (planejado)

- Integração com a B3 para importar posição de investimentos.
- Importação de faturas de cartão (por banco).
