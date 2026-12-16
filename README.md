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

## Funcionalidades

> As telas abaixo usam **dados fictícios**.

### Início

![Início](docs/screenshots/resumo.png)

A visão geral do mês selecionado. O menu lateral é dividido em grupos (**Dia a dia**, **Patrimônio** e **Planejamento**), com o botão **Novo lançamento** no topo e **Importar fatura** e **Configurações** no rodapé. A Agenda mostra quantas contas estão atrasadas ou vencem hoje, e Lançamentos mostra quantos lançamentos do mês estão sem categoria.

- **Livre para gastar**: o que sobra no mês depois de tudo o que está previsto sair (o maior entre o orçado e o gasto de cada categoria, as dívidas e a meta de investimentos), com o valor por dia até o fim do mês. Embaixo, como as entradas do mês se dividem entre fixos, variáveis, dívidas, investimentos e o que sobra. Em mês encerrado, mostra quanto sobrou.
- **Entrou, saiu e na conta agora**: receitas (e resgates das caixinhas), gastos comparados com o orçado e o saldo real, com o saldo previsto para o fim do mês. Toque em **Na conta agora** ou em **Ainda falta sair** para ver o que o previsto ainda conta como saída e tirar o que você não vai mais gastar.
- **Saldo inicial**: quanto havia na conta no início do mês (toque para informar). Os meses seguintes são calculados sozinhos a partir dele.
- **Precisa de você**: contas atrasadas ou que vencem nos próximos 7 dias, com o botão **Paguei** (e **Desfazer**), e os lançamentos sem categoria, com o botão **Categorizar**.
- **Saúde financeira**: nota de 0 a 100 com dicas (quanto da renda vai para gastos e dívidas, categorias estouradas, quanto dá para investir).
- **Orçamento do mês** por grupo (fixos, variáveis, dívidas e investimentos), com quanto ainda resta ou quanto passou.
- **Orçamento por categoria**: cada categoria, mais dívidas e investimentos, com o gasto, o orçado que ainda resta e o que passou do orçado. Mostra a de maior peso no mês e a mais estourada, e pode ser ordenado por peso ou por estouro.
- **Para onde vai o dinheiro**: gráfico por categoria.
- **Faturas do mês**, por cartão (com a data de vencimento e, se você paga antes, a data do pagamento). Se o cartão tem um **limite de gasto** (opcional), mostra quanto da fatura já foi desse limite, quanto resta ou quanto passou.
- **Parcelas**: quantas parcelas (compras parceladas e dívidas) caem no mês, quanto da renda elas comprometem, um gráfico de como esse valor cai nos próximos meses e a lista de quando cada uma acaba.

![Orçamento por categoria e parcelas do mês](docs/screenshots/resumo-categorias.png)

![Parcelas do mês](docs/screenshots/resumo-parcelas.png)

Também tem tema escuro, que acompanha o sistema:

![Início no tema escuro](docs/screenshots/resumo-escuro.png)

### Agenda

![Agenda](docs/screenshots/vencimentos.png)

Agenda do mês para não esquecer nenhuma conta (e para quem divide as contas da casa acompanhar):

- **Calendário** com o total a pagar em cada dia e um ponto colorido por status: atrasado, vence em breve, a pagar, pago e receita.
- **Lista por dia** com contas fixas, parcelas de boletos, **faturas de cartão** (no dia do vencimento, ou no dia em que você paga, se paga antes) e **parcelas de dívidas**, além dos recebimentos (no dia em que o salário cai).
- Marque como **pago** ou **recebido** com um clique. Clique num dia do calendário para ver só aquele dia.
- Filtros **Tudo**, **Só contas** e **Pendentes**, e totais de *a pagar*, *já pago*, *atrasado* e *a receber*.

### Lançamentos

![Lançamentos](docs/screenshots/lancamentos.png)

Receitas, gastos fixos e gastos variáveis do mês, organizados por **categoria** com **orçado x real**:

- **Receitas**: recorrentes ou pontuais, com o dia em que caem na conta e ajuste de valor em um mês específico.
- **Gastos fixos**: recorrentes todo mês (com data de fim opcional), com dia de vencimento e marcação de pago.
- **Gastos variáveis**: à vista ou parcelados, mostrando "parcela 3/10 · faltam 7". Dá para cadastrar um parcelamento que já está em andamento.
- **Cartões de crédito**: cada cartão tem dia de fechamento e de vencimento. A compra entra no **mês em que a fatura vence**; compras a partir do fechamento vão para a fatura seguinte.
  - **Paga a fatura antes de vencer?** Informe o *dia em que você paga* no cartão. Ex.: vence dia 2 e você paga dia 25, quando recebe: a fatura que vence em 02/12 sai das contas de **novembro**, e não de dezembro.
- **Sem categoria**: o que veio da importação de faturas aparece destacado no topo. Clique para escolher a categoria, e aplique a mesma categoria a todos com a mesma descrição.

### Importar fatura

![Importar fatura](docs/screenshots/importar.png)

Botão **Importar fatura** no topo do app:

- **Nubank**: CSV exportado pelo app (`Nubank_AAAA-MM-DD.csv`; a data do nome é usada como vencimento).
- **Inter**: PDF da fatura. O vencimento e o total são lidos do documento, e o app confere se a soma dos lançamentos bate com o total. Inclui *Pix no crédito* (à vista e parcelado).
- **Itaú**: PDF da fatura, com os lançamentos do titular e dos cartões adicionais, compras internacionais (com o repasse de IOF) e *Pix no crédito*. O ano de cada lançamento vem da data de emissão; as parcelas das próximas faturas não são importadas.
- **Itaú (planilha .xlsx)**: o "Demonstrativo de lançamentos" exportado pelo Itaú, **inclusive da fatura ainda aberta**. Dá para importar várias vezes ao longo do mês e depois a fatura fechada: o que já entrou é reconhecido.
- Tudo entra em **Sem categoria** para você categorizar depois.
- Pagamentos da fatura e "valor pendente do mês anterior" são ignorados; estornos vêm desmarcados.
- Parcelados entram com as parcelas restantes nos meses seguintes. Reimportar a mesma fatura (ou importar a seguinte) não duplica lançamentos.
- **Mescla com o que já existe**: um lançamento com o mesmo cartão, valor e data (até 3 dias de diferença) que já está no app, lançado à mão ou vindo de outro arquivo da mesma fatura, aparece como *Já lançado*. Ele não vira outro gasto; o que você já tinha só recebe os dados da fatura e mantém a categoria. Se for mesmo outra compra, é só marcar.
- O que foi importado antes para a mesma fatura e **não aparece mais no arquivo** (compra cancelada, IOF que a planilha mostra por compra e o PDF soma) é listado à parte, para você decidir se exclui.

### Dívidas

![Dívidas](docs/screenshots/dividas.png)

- Parcela mensal, dia de vencimento, quantas já foram pagas e quantas faltam.
- **Saldo devedor** restante e mês em que cada dívida termina.
- **Livre de dívidas em**: quando a última dívida acaba.
- Registro do valor realmente pago em cada mês (quando paga com desconto ou juros).

### Investimentos

![Investimentos](docs/screenshots/investimentos.png)

- Cada investimento com tipo, **rentabilidade esperada**, aporte planejado e aportes reais mês a mês.
- Informe o **saldo do extrato** no fim do mês para ver o **rendimento real** em R$ e %, inclusive o do último mês.
- Totais de patrimônio investido, total aportado, rendimento acumulado e meta de aporte do mês.

### Planos de compra

![Planos de compra](docs/screenshots/planos.png)

- Planeje uma compra grande (viagem, notebook, sofá) com valor, data prevista, **à vista ou parcelado** e o cartão.
- **Caixinha** opcional: um investimento (CDB, Tesouro...) onde você junta o dinheiro antes. O app calcula o
  **aporte mensal necessário**, já considerando o rendimento, e ele vira a meta de aporte da caixinha.
- **Quanto pesa no orçamento**: as parcelas entram na categoria *Compras planejadas* nos meses em que a fatura vence.
  O que estiver guardado na caixinha paga uma parte **proporcional de cada parcela** (resgate), e só o resto pesa.
- **Marcar como comprado** registra o gasto parcelado e os resgates; dá para desfazer.
- Ao **importar a fatura**, a parcela da compra é reconhecida e **vinculada ao plano**, sem lançamento duplicado.

![Posso comprar?](docs/screenshots/plano-posso-comprar.png)

- **Posso comprar?** compara as formas de pagar: à vista, juntar na caixinha, parcelar em 3, 6, 10 ou 12 vezes.
  Mostra quanto sai por mês, por quanto tempo, quanto sai do seu bolso (descontado o rendimento) e o mês mais
  apertado, avisando quando a compra deixa algum mês no vermelho.
- **Cronograma** mês a mês: aporte na caixinha, parcela, quanto a caixinha paga e quanto pesa no orçamento.

### Futuro

![Futuro](docs/screenshots/futuro.png)

- Projeção de **caixa**, **investimentos** e **patrimônio** de 12 meses a 10 anos, a partir do saldo em conta de hoje.
- Tabela **mês a mês** com receitas, fixos, variáveis, dívidas, aportes e sobra.
- **Alívios no orçamento**: os meses em que parcelas e dívidas terminam e quanto isso libera por mês.

#### Simulador: e se...?

![Simulador de cenários](docs/screenshots/futuro-simulador.png)

Uma aba da tela Futuro para testar decisões antes de tomá-las. Ela parte de tudo o que já está no orçamento e compara a projeção atual com o cenário montado:

- **Mudar salário**: aumento (ou redução) em % ou em R$ a partir de um mês.
- **Nova parcela**: X reais em Y vezes a partir de um mês.
- **Investir mais**: aporte extra por mês, com a rentabilidade que você informar.
- **Adiantar parcelas**: cada compra parcelada ou dívida em andamento tem um botão **Adiantar**. Você informa quantas parcelas e quanto fica cada uma paga antes, e vê a economia e os meses que ficam livres.

![Adiantar parcelas](docs/screenshots/futuro-adiantar.png)

Cada ajuste pode ser editado, ligado e desligado. O resultado mostra a sobra média por mês, o caixa e o patrimônio no fim do período e o mês mais apertado, sempre comparados com a projeção atual, além do gráfico e da tabela mês a mês. Nada do simulador altera seus lançamentos.

### Simuladores

![Simuladores](docs/screenshots/simulador.png)

- **Juros compostos**: quanto você terá em X anos com valor inicial, aporte mensal e rentabilidade, com opção de descontar a inflação.
- **Independência financeira**: quanto precisa ter investido, e aportar por mês, para viver de renda na idade que você escolher.

### Configurações

![Configurações](docs/screenshots/configuracoes.png)

- **Categorias** personalizáveis por grupo (fixos e variáveis), com cor, orçamento mensal (e ajuste por mês) e ordem arrastável.
- **Cartões** com dia de fechamento e de vencimento e, opcionalmente, o dia em que você paga e um limite de gasto por fatura.
- **Geral e backup**: inflação usada nos simuladores, ano de nascimento, exportar e restaurar os dados em JSON.
- **Atualizações**: o app verifica novas versões no GitHub e se atualiza sozinho (ver [Download](#download)).

Os dados ficam salvos **só no seu computador** (shared_preferences); nada é enviado para servidores.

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
- `lib/import/` – leitura das faturas (Nubank CSV, Inter e Itaú PDF, Itaú .xlsx) e regras de importação e mesclagem
- `packaging/` – scripts dos instaladores (DMG, Inno Setup, .deb)
- `lib/screens/` – telas

## Fase 2 (planejado)

- Integração com a B3 para importar posição de investimentos.
- Importação de faturas de outros bancos (hoje: Nubank, Inter e Itaú).
