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

## Telas

> As telas abaixo usam **dados fictícios**. O que cada uma faz, em detalhe: [docs/funcionalidades.md](docs/funcionalidades.md).

Ao abrir pela primeira vez, um assistente ajuda a começar (ou a explorar com dados de exemplo), e cada tela tem um tour curto em **Como usar esta tela**. Os dados ficam **só no seu computador**; nada é enviado para servidores.

### Início

![Início](docs/screenshots/resumo.png)

### Agenda

![Agenda](docs/screenshots/vencimentos.png)

### Lançamentos

![Lançamentos](docs/screenshots/lancamentos.png)

### Importar fatura

![Importar fatura](docs/screenshots/importar.png)

### Dívidas

![Dívidas](docs/screenshots/dividas.png)

### Investimentos

![Investimentos](docs/screenshots/investimentos.png)

### Planos de compra

![Planos de compra](docs/screenshots/planos.png)

### Futuro

![Futuro](docs/screenshots/futuro.png)

### Configurações

![Configurações](docs/screenshots/configuracoes.png)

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

Imagens do README (geradas com dados fictícios, a partir das telas reais do app):

```bash
flutter test tool/screenshots/readme_screenshots_test.dart
```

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
- `lib/logic/plans.dart` – planos de compra: caixinha, abatimento das parcelas e comparação de cenários
- `lib/logic/installments.dart` – parcelas do mês: peso na renda, linha do tempo e quando cada uma acaba
- `lib/logic/scenario.dart` – simulador "e se...?": ajustes aplicados sobre uma cópia dos dados e comparação das projeções
- `lib/data/app_state.dart` – estado global e persistência
- `lib/services/update_service.dart` – verificação de atualizações via GitHub Releases
- `lib/services/self_updater.dart` – download verificado e instalação automática por sistema
- `lib/services/mac_migration.dart` – cópia única dos dados da antiga sandbox do macOS (até a 1.1)
- `lib/import/` – leitura das faturas (Nubank CSV, Inter, Itaú e Mercado Pago PDF, Itaú .xlsx, extrato Santander CSV) e regras de importação e mesclagem
- `packaging/` – scripts dos instaladores (DMG, Inno Setup, .deb)
- `lib/screens/` – telas

## Fase 2 (planejado)

- Integração com a B3 para importar posição de investimentos.
- Importação de faturas de outros bancos (hoje: Nubank, Inter, Itaú e Mercado Pago).
