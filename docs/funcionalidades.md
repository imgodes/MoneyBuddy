# Funcionalidades do MoneyBuddy

O que cada tela faz, em detalhe. As capturas das telas estão no [README](../README.md).

## Primeiro uso

- **Assistente inicial**: quem abre o app sem nenhum dado escolhe por onde começar. **Começar de hoje** pede o saldo inicial do mês, a renda, os cartões, as contas fixas e as dívidas. **Trazer meses anteriores** começa num mês passado, para importar faturas antigas e ver o saldo de hoje calculado. Cada etapa grava ao continuar, e **Fazer depois** leva direto ao Início.
- **Explorar com dados de exemplo**: abre o app com dados fictícios para conhecer as telas. Um aviso no topo lembra que nada ali é seu, e **Começar com meus dados** apaga o exemplo e volta ao assistente. Se você esconder o aviso, uma marca de dados de exemplo continua à vista.
- **Primeiros passos**: uma lista no Início com o que falta para montar o mês (saldo inicial, renda, contas fixas, cartões, fatura e orçamento). Cada passo se marca sozinho quando o dado existe. Dá para esconder por agora ou marcar **Já conheço tudo**.
- **Balões de ajuda**: na primeira visita a cada tela, um tour curto destaca as partes principais. **Como usar esta tela**, no topo, abre de novo a qualquer hora; em Configurações dá para desligar os balões ou mostrá-los de novo em todas as telas.
- **Ícones ⓘ**: ao lado de alguns termos (Livre para gastar, Saúde financeira, Sobra e Em conta no Futuro), explicam como o valor é calculado ao passar o mouse ou clicar.

## Início

A visão geral do mês selecionado.

O **menu lateral** é dividido em grupos (**Dia a dia**, **Patrimônio** e **Planejamento**), com o botão **Novo** no topo e **Importar dados** e **Configurações** no rodapé. Em janelas médias ele fica estreito, com o nome embaixo de cada ícone; abaixo de 900 px, vira uma barra embaixo com Início, Agenda, Lançamentos e **Mais**, que abre as outras telas. A Agenda mostra quantas contas estão atrasadas ou vencem hoje, e Lançamentos mostra quantos lançamentos do mês estão sem categoria.

O botão **Novo** abre um menu com **Gasto**, **Receita**, **Conta fixa**, **Dívida**, **Investimento** e **Plano de compra**. Gasto e Receita abrem um diálogo rápido: digite o valor e a descrição, toque na categoria (começa na última que você usou; **Sem categoria** também é uma opção), na forma de pagamento e no dia (**Hoje**, **Ontem** ou outra data). No cartão, ele mostra em qual fatura a compra entra e deixa escolher as parcelas: o valor digitado é o total, dividido entre elas. **Salvar e adicionar outro** mantém o diálogo aberto para o próximo. **Mais opções** abre o formulário completo com o que você já digitou.

- **Livre para gastar**: o saldo inicial do mês mais as entradas, menos tudo o que está previsto sair (o maior entre o orçado e o gasto de cada categoria, as parcelas de dívidas do mês e a meta de investimentos). Se você pagou outro valor em uma parcela, vale o valor pago. É o mesmo valor do "Fim do mês previsto". Embaixo, como as entradas do mês se dividem entre fixos, variáveis, dívidas, investimentos e o que sobra. Em mês encerrado, mostra quanto sobrou.
- **Entrou, saiu e na conta agora**: receitas (e resgates das caixinhas), gastos comparados com o orçado e o saldo real, com o saldo previsto para o fim do mês. Toque em **Na conta agora** ou em **Ainda falta sair** para ver o que o previsto ainda conta como saída e tirar o que você não vai mais gastar.
- **Saldo inicial**: quanto havia na conta no início do mês (toque para informar). É o único saldo que você informa: o **Na conta agora**, os meses seguintes e a projeção do Futuro são calculados a partir dele. Se você informar um valor diferente do calculado pelo mês anterior, o app avisa a diferença.
- **Precisa de você**: contas atrasadas ou que vencem nos próximos 7 dias, com o botão **Já paguei** (e **Desfazer**), e os gastos sem categoria, com o botão **Categorizar**. Mostra os cinco primeiros; o resto está na Agenda.
- **Saúde financeira**: nota de 0 a 100 com o próximo passo e o porquê (quanto da renda vai para gastos e dívidas, categorias estouradas, quanto dá para investir).
- **Orçamento do mês** por grupo (fixos, variáveis, dívidas e investimentos), com quanto ainda resta ou quanto passou.
- **Orçamento por categoria**: cada categoria, mais dívidas e investimentos, com o gasto, o orçado que ainda resta e o que passou do orçado. Mostra a de maior peso no mês e a mais estourada, e pode ser ordenado por peso ou por estouro.
- **Para onde vai o dinheiro**: gráfico por categoria.
- **Faturas do mês**, por cartão (com a data de vencimento e, se você paga antes, a data do pagamento). Se o cartão tem um **limite de gasto** (opcional), mostra quanto da fatura já foi desse limite, quanto resta ou quanto passou.
- **Parcelas**: quantas parcelas (compras parceladas e dívidas) caem no mês, quanto da renda elas comprometem, um gráfico de como esse valor cai nos próximos meses e a lista de quando cada uma acaba.

Também tem tema escuro, que acompanha o sistema (ou escolha em Configurações).

## Agenda

Agenda do mês para não esquecer nenhuma conta (e para quem divide as contas da casa acompanhar), ordenada pelo que precisa de atenção primeiro:

- **Grupos por urgência**: vencidas, vencem hoje, próximos 7 dias, mais adiante no mês, a receber e pagas/recebidas. Cada linha diz há quantos dias atrasou ou em quantos dias vence.
- Entram contas fixas, parcelas de boletos, **faturas de cartão** (no dia do vencimento, ou no dia em que você paga, se paga antes) e **parcelas de dívidas**, além dos recebimentos (no dia em que o salário cai).
- Botões **Já paguei** e **Já recebi** em cada linha. O item sai da lista de pendentes e o aviso embaixo permite **desfazer**.
- Filtros **Pendentes**, **Concluídos** e **Tudo**, com a quantidade em cada um, e **Tipo** (faturas, dívidas, contas ou recebimentos).
- Totais de *a pagar em aberto* (com a parte já vencida), *já pagas* e *a receber*.
- **Calendário** ao lado, com um ícone por situação em cada dia. Clique num dia para ver só aquele dia.

## Lançamentos

Três cartões no topo (Receitas, Gastos fixos e Gastos variáveis) com o total de cada um e quanto resta do orçado; clique para trocar. Busca por descrição ou valor. Os lançamentos **sem categoria** ficam no topo com sugestão e categorização em um clique (os outros sem categoria com a mesma descrição vão junto, com **Desfazer**). **Selecionar** marca vários para mudar a categoria ou excluir de uma vez. Cada categoria mostra uma tabela com descrição, forma de pagamento (e de qual fatura), data e valor; nos fixos, vencimento e situação (pago, atrasado, vence hoje). Ao lado, **Onde foi o dinheiro** ordena as categorias pelo que mais pesa. Em Receitas, marque **Já recebi** e veja **O que vem por aí** nos próximos meses.

Receitas, gastos fixos e gastos variáveis do mês, organizados por **categoria** com **orçado x real**:

- **Receitas**: recorrentes ou pontuais, com o dia em que caem na conta e ajuste de valor em um mês específico.
- **Gastos fixos**: recorrentes todo mês (com data de fim opcional), com dia de vencimento e marcação de pago.
- **Gastos variáveis**: à vista ou parcelados, mostrando "parcela 3/10 · faltam 7". Dá para cadastrar um parcelamento que já está em andamento.
- **Cartões de crédito**: cada cartão tem dia de fechamento e de vencimento. A compra entra no **mês em que a fatura vence**; compras a partir do fechamento vão para a fatura seguinte.
  - **Paga a fatura antes de vencer?** Informe o *dia em que você paga* no cartão. Ex.: vence dia 2 e você paga dia 25, quando recebe: a fatura que vence em 02/12 sai das contas de **novembro**, e não de dezembro.
- **Sem categoria**: o que veio da importação de faturas e extratos aparece destacado no topo, com sugestão e categorização em um clique.

## Importar dados

Botão **Importar dados** no menu, para faturas de cartão e extratos da conta. Duas etapas: escolher o arquivo e **revisar e categorizar**. As compras novas e as que já estavam no app vêm em grupos; pagamentos e estornos ficam de fora, recolhidos. A **revisão final** ao lado mostra o total que vai entrar, o que vai acontecer, se bate com o total da fatura, quantas categorias estão preenchidas e o botão **Importar N lançamentos**.

- **Categoria na revisão**: compra com a mesma descrição de outra que você já categorizou vem com a categoria preenchida, e dá para trocar. Escolher a categoria de uma vale para as iguais do arquivo. O que ficar em **Sem categoria** aparece no Início para depois.

- **Nubank**: CSV exportado pelo app (`Nubank_AAAA-MM-DD.csv`; a data do nome é usada como vencimento).
- **Inter**: PDF da fatura. O vencimento e o total são lidos do documento, e o app confere se a soma dos lançamentos bate com o total. Inclui *Pix no crédito* (à vista e parcelado).
- **Itaú**: PDF da fatura, com os lançamentos do titular e dos cartões adicionais, compras internacionais (com o repasse de IOF) e *Pix no crédito*. O ano de cada lançamento vem da data de emissão; as parcelas das próximas faturas não são importadas.
- **Mercado Pago**: PDF da fatura do cartão de crédito, com as compras de cada cartão (físico e virtual) e os encargos da fatura (juros do rotativo, multa, IOF, juros de mora). O vencimento, o fechamento e o total vêm do documento; o ano de cada lançamento vem da data de emissão.
- **Itaú (planilha .xlsx)**: o "Demonstrativo de lançamentos" exportado pelo Itaú, **inclusive da fatura ainda aberta**. Dá para importar várias vezes ao longo do mês e depois a fatura fechada: o que já entrou é reconhecido.
- Pagamentos da fatura e "valor pendente do mês anterior" são ignorados; estornos vêm desmarcados.
- Parcelados entram com as parcelas restantes nos meses seguintes. Reimportar a mesma fatura (ou importar a seguinte) não duplica lançamentos.
- **Mescla com o que já existe**: um lançamento com o mesmo cartão, valor e data (até 3 dias de diferença) que já está no app, lançado à mão ou vindo de outro arquivo da mesma fatura, aparece em *Já estava no app*. Ele não vira outro gasto; o que você já tinha só recebe os dados da fatura e mantém a categoria. Se for mesmo outra compra, é só marcar.
- O que foi importado antes para a mesma fatura e **não aparece mais no arquivo** (compra cancelada, IOF que a planilha mostra por compra e o PDF soma) aparece em **Sumiu desta fatura**, com **Manter** ou **Excluir lançamento** para cada um. Sem decisão, fica no app.

### Extrato da conta (Santander)

No mesmo botão **Importar dados**, escolha o extrato da conta corrente em CSV exportado pelo Santander. O app reconhece o arquivo e abre a revisão do extrato.

- **Importar a partir de**: começa no primeiro mês com saldo inicial informado (ou no mês aberto). O que é de antes fica de fora.
- **Saldo pelo extrato**: o CSV traz o saldo depois de cada lançamento. Daí sai o **saldo inicial** de cada mês que o extrato cobre desde o dia 1, com o botão **Usar este valor** (nada muda sem você escolher). Mostra também o saldo no fim do extrato. Se os saldos do arquivo não fecham de um lançamento para o outro, o app avisa e não sugere.
- **Confirme: parece algo do app**: saída ou entrada com o mesmo valor, ou quase (até R$ 5 ou 15%), de uma conta fixa, fatura, parcela de dívida ou receita do mês. **É essa conta** marca como paga (ou recebida), e o valor do extrato passa a valer naquele mês; **É outro gasto** vira lançamento novo. Sem resposta, não entra. Receita com o valor exato já vem como **É essa receita**.
- **Saídas novas** viram gasto variável, com a categoria escolhida na revisão, no dia em que saíram da conta. **Entradas novas** viram receita avulsa, já recebida.
- **Já estava no app**: gasto lançado à mão (mesmo valor, até 3 dias), conta já marcada como paga ou o que foi importado antes. Reimportar o extrato não duplica.
- **Ficam de fora** (desmarcados): transferência para poupança ou aplicação, resgates, rendimentos, Pix devolvido (junto com o Pix enviado de mesmo valor) e pagamento de fatura, que é importada à parte.

## Dívidas

- **Livre de dívidas em**: quando a última dívida acaba, quanto vai em parcelas no mês (e quanto isso pesa na renda) e quanto **falta pagar** somando todas as parcelas. Com financiamento, esse total inclui os juros previstos, e o **saldo devedor** aparece separado: é quanto custaria quitar agora.
- **Linha do tempo**: uma barra por dívida, do mês escolhido até a última parcela.
- Em cada dívida: parcela mensal, dia de vencimento, em que parcela está, quantas faltam e quando termina.
- A parcela do mês tem **Marcar como paga** (com Desfazer) e mostra se vence em breve ou está atrasada.
- **Paguei outro valor**: registra o valor realmente pago no mês (com desconto, juros ou amortização).
- **E se eu adiantar?**: cria uma simulação de adiantamento em Futuro › E se...?, sem mudar a dívida.
- **Financiamento**: ao cadastrar, escolha **Financiamento** e informe o valor financiado, o sistema (**Price** ou **SAC**), a taxa de juros ao ano ou ao mês e o número de parcelas. Se o contrato tiver, inclua a correção monetária (TR, poupança, IPCA ou outra, sempre como estimativa) e os seguros e taxas. O app calcula cada parcela, os juros e o saldo devedor, e a parcela certa de cada mês entra na Agenda, no Início e no Futuro.
- **Saldo devedor no banco** (opcional): se o saldo do banco for diferente do calculado (você já amortizou ou o índice variou), informe-o com o mês, e as próximas parcelas partem dele. Se a amortização reduziu o prazo, ajuste também o total de parcelas.
- **Ver parcelas**: a tabela do financiamento, com juros, amortização, parcela e saldo de cada mês.
- **Amortizar ou investir?**: abre a comparação do financiamento em Futuro › E se...?.
- As dívidas já quitadas ficam numa lista à parte.

## Investimentos

- Cada investimento com tipo, **rentabilidade esperada**, aporte planejado e aportes reais mês a mês.
- Informe o **saldo do extrato** no fim do mês para ver o **rendimento real** em R$ e %, inclusive o do último mês.
- **Patrimônio investido** com o rendimento em R$ e %, sobre o total aportado, e uma barra com a divisão entre os investimentos (as caixinhas de planos em verde).
- **Aportes do mês**: quanto já foi aportado da meta, e onde falta, com **Registrar aporte**.
- **Informar saldos**: o saldo do extrato de todos os investimentos de uma vez.
- Tabela com taxa ao ano, situação do mês (aportou, falta aportar, resgate), saldo e quanto já rendeu. A etiqueta da caixinha leva ao plano.

## Planos de compra

- Planeje uma compra grande (viagem, notebook, sofá) com valor, data prevista, **à vista ou parcelado** e o cartão.
- **Caixinha** opcional: um investimento (CDB, Tesouro...) onde você junta o dinheiro antes. O app calcula o
  **aporte mensal necessário**, já considerando o rendimento, e ele vira a meta de aporte da caixinha.
- **Quanto pesa no orçamento**: as parcelas entram na categoria *Compras planejadas* nos meses em que a fatura vence.
  O que estiver guardado na caixinha paga uma parte **proporcional de cada parcela** (resgate), e só o resto pesa.
- Cada plano mostra as **etapas**: juntando na caixinha, comprar, pagando as parcelas e quitado.
- No topo, o total dos planos ativos, quanto está guardado nas caixinhas e quanto os planos pesam no orçamento do mês.
- Plano sem caixinha tem o botão **Criar caixinha**.
- **Marcar como comprado** registra o gasto parcelado e os resgates; dá para desfazer.
- Ao **importar a fatura**, a parcela da compra é reconhecida e **vinculada ao plano**, sem lançamento duplicado.

- **Posso comprar?** abre dentro do cartão do plano (o próximo a comprar já vem aberto) e compara as formas de pagar: à vista, juntar na caixinha, parcelar em 3, 6, 10 ou 12 vezes.
  Mostra quanto sai por mês, por quanto tempo, quanto sai do seu bolso (descontado o rendimento) e o mês mais
  apertado, avisando quando a compra deixa algum mês no vermelho.
- **Usar esta opção** troca a forma de pagar do plano: mostra o antes e o depois, pede confirmação e dá para desfazer. Escolher uma opção com caixinha cria a caixinha; deixar de usá-la mantém o dinheiro em Investimentos, sem aporte planejado.
- **Ver cronograma** abre o plano com o cronograma mês a mês: aporte na caixinha, parcela, quanto a caixinha paga e quanto pesa no orçamento.

## Futuro

- **Quando o orçamento alivia**: os meses em que parcelas e dívidas terminam e quanto isso libera por mês.
- **Quanto vou ter em 10 anos?**: juros compostos a partir da sua carteira, com atalho para o simulador completo e para **Independência financeira**.

### E se...?

Na mesma tela, para testar decisões antes de tomá-las. O cartão avisa quando algum mês fecha no vermelho e quanto falta. Os ajustes partem de tudo o que já está no orçamento:

- **Mudar salário**: aumento (ou redução) em % ou em R$ a partir de um mês.
- **Receita extra**: um valor que entra uma vez só, na data que você escolher, como o 13º ou a PLR.
- **Nova parcela**: X reais em Y vezes a partir de um mês.
- **Investir mais**: aporte extra por mês, com a rentabilidade que você informar.
- **Adiantar parcelas**: cada compra parcelada ou dívida em andamento tem um botão **Adiantar**. Você informa quantas parcelas e quanto fica cada uma paga antes, e vê a economia e os meses que ficam livres. Em Dívidas, **E se eu adiantar?** abre o mesmo ajuste.
- **Amortizar ou investir**: para um financiamento, compara usar um dinheiro extra para amortizar ou para investir. Informe quanto você tem, se é uma vez só ou se repete, e se a amortização reduz o **prazo** ou a **parcela**. O app mostra quanto você deixa de pagar e quanto o mesmo dinheiro renderia até o fim original do financiamento, já sem o imposto sobre o ganho (começa em 15% e dá para mudar). A opção escolhida entra nos gráficos e na tabela. A conta de amortizar não inclui o que você faria com as parcelas que deixa de pagar.

Cada ajuste pode ser editado, ligado e desligado, e muda na hora os gráficos e a tabela.

**Amortizar (nome do financiamento)**: aparece quando há uma amortização ligada, com quatro gráficos lado a lado, **sem** e **com** a amortização extra: do que cada parcela é feita (amortização, juros e, se houver, seguros e taxas) e quanto da parcela abate a dívida. Todos usam a mesma escala, para ver quanto antes o financiamento acaba. O valor extra é pago à parte e não entra nos gráficos.

**Projeção dos investimentos**: gráfico em 1, 2, 5 ou 10 anos, já com o cenário, com o **Total aportado** (o que você já colocou nos investimentos mais os próximos aportes, menos os resgates) e o **Total bruto** (o mesmo dinheiro com a rentabilidade esperada, sem descontar imposto nem inflação). Acima, quanto é juros e, com um cenário ligado, a diferença no total bruto.

**Mês a mês**: gráfico com os valores de cada mês, sem somar os anteriores, para ver em que época sobra ou falta dinheiro:

- **Receita**: só as receitas daquele mês.
- **Gastos**: fixos, variáveis e dívidas, sem os investimentos.
- **Investimentos**: os aportes do mês.
- **Sobras**: receita menos gastos e investimentos. Num mês com resgate de investimento, ele entra na sobra (o balão avisa), porque o dinheiro volta para a conta.

Acima do gráfico, o mês com mais folga e o mais apertado. Passe o mouse para ver os valores de um mês e quanto o cenário mudou a sobra.

A tabela mês a mês mostra quanto entra, sai (passe o mouse para ver fixos, variáveis, dívidas e aportes), sobra e fica em conta, já com o cenário. Com um ajuste ligado, a coluna **Mudança no cenário** traz a diferença da sobra para a projeção atual. Acima da tabela, o resumo de como o período termina. A projeção parte do saldo inicial deste mês, o mesmo do Início. Nada do simulador altera seus lançamentos.

## Simuladores

- **Juros compostos**: quanto você terá em X anos com valor inicial, aporte mensal e rentabilidade, com opção de descontar a inflação.
- **Independência financeira**: quanto precisa ter investido, e aportar por mês, para viver de renda na idade que você escolher.

## Configurações

Uma página só, com um menu lateral para pular entre as seções (em janela estreita, uma embaixo da outra).

- **Categorias e orçamento**: o orçamento mensal de cada categoria se edita **direto na lista** e salva ao sair do campo, com **Desfazer** (os meses com valor próprio continuam como estão). Mostra o total por grupo e quanto da renda sobra para dívidas e investimentos. Categorias personalizáveis por grupo, com cor e ordem arrastável; *Compras planejadas* vem dos seus planos.
- **Cartões** com dia de fechamento e de vencimento e, opcionalmente, o dia em que você paga e um limite de gasto por fatura, com quanto a fatura do mês já usou.
- **Aparência e dados**: tema **Sistema, Claro ou Escuro**, a lista **Primeiros passos** do Início, os **balões de ajuda** (ligar, desligar e mostrar de novo em todas as telas; "Como usar esta tela" abre a qualquer hora), inflação usada nos simuladores, backup e apagar todos os dados.
- **Backup**: **Salvar backup** grava um arquivo onde você escolher. **Restaurar backup** lê o arquivo (ou um texto colado), mostra a data e o que ele tem e só então troca os dados, com a opção de salvar antes uma cópia dos atuais e de desfazer logo depois. **Copiar como texto** continua disponível; esse texto tem todos os seus dados.
- **Atualizações**: o app verifica novas versões no GitHub e se atualiza sozinho (ver [Download](../README.md#download)).

Os dados ficam salvos **só no seu computador** (shared_preferences); nada é enviado para servidores.
