# Handoff — nova sessão do FlowForge

Data: 2026-12-08  
Projeto: `mobile-app`  
Pasta: `/Volumes/trabalho/projetos/mobile-app`  
FlowForge observado: `1.3.13 (4290568f327d)`

## Objetivo

Continuar a avaliação do FlowForge para o projeto de reencontro de pets, mas em uma sessão nova, visível e controlada. O objetivo desta etapa é medir a execução de workers, o paralelismo, o tempo de entrega, a recuperação de contexto e o consumo de tokens.

## Estado no momento do handoff

- A sessão anterior foi pausada e não deve receber novos dispatches.
- O cockpit mostra os executores `#5` e `#7`; o `#7` aparece como `starting`/`trabalhando` há cerca de 20 minutos.
- O processo real correspondente ao worker não foi encontrado; tratar o registro como estado possivelmente fantasma até nova verificação.
- O ACE informou que não conseguiu parar os workers porque as ferramentas MCP de controle ficaram desatualizadas após a atualização para a versão 1.3.13.
- A Fleet mostrou o registro, mas não ofereceu uma ação de parada utilizável.
- A Atividade registrou que o ACE “retomou de onde paramos”, executou quatro comandos e detectou tarefas órfãs sem registro de conclusão.
- Não iniciar worker, revisão, merge ou sprint a partir deste estado restaurado.

### Reprodução do handoff

Após fechar a janela pela interface (`Arquivo > Fechar Janela`) e reabrir o Desktop, o projeto `mobile-app` voltou a mostrar imediatamente o transcript antigo e os workers #5/#7. O rodapé informou `nenhum executor estava rodando` e `last exit: signal:SIGTERM`, enquanto o ACE aparecia como `acordando...`. A reprodução ocorreu em uma nova abertura visível e foi encerrada sem qualquer novo dispatch. Portanto, reabrir o mesmo projeto não é suficiente para obter uma sessão limpa; a próxima tentativa deve usar um identificador de sessão/projeto realmente novo ou aguardar correção do mecanismo de restauração.

## Resultado da tentativa de isolamento

Foi criada a cópia `/Volumes/trabalho/projetos/mobile-app-flowforge-clean`, com Git local, sem o `.git` original, e remote `https://github.com/pehdsa/flowforge-mobile.git`. A branch `codex/flowforge-mobile` foi publicada; `main` foi corretamente bloqueada pela regra de proteção de branch. O novo projeto recebeu repo-id `7afe8176797a` e a permissão de confiança do Claude.

O FlowForge depois acusou que a raiz já estava registrada sob outro repo-id ao tentar usá-la como pasta global de tarefas. A recuperação destrutiva sugerida não foi executada. A tentativa de escolher uma pasta vazia separada criou um projeto auxiliar e, ao voltar ao projeto de código, deixou o terminal vazio, sem ACE. Não iniciar workers até a inicialização do painel ACE ficar visível e confirmada.

## Evidências já produzidas

Leia antes de agir:

1. `docs/avaliacao/registro-mobile-app.md` — log, custos, tempos e achados;
2. `docs/avaliacao/despacho-fase-1.md` — tickets, dispatches, merges e pausa;
3. `docs/avaliacao/decisoes-founder-2026-12-08.md` — decisões do fundador;
4. `docs/04-plano-fase-1.md` — plano ratificado;
5. `docs/03-contrato-api.md` e documentos relacionados — contrato já especificado.

## Limites da nova sessão

- Usar somente uma janela visível do FlowForge Desktop.
- Não abrir TUI, terminal, ACE ou worker em segundo plano.
- Não assumir que um worker listado no cockpit está realmente executando.
- Não retomar automaticamente o trabalho anterior.
- Não iniciar nenhum worker até a sessão confirmar este handoff e o usuário autorizar o dispatch.
- Não criar PR, fazer merge, instalar dependência ou iniciar Docker/simulador sem pedido explícito durante o teste.
- Se o FlowForge restaurar novamente os registros #5/#7 ou qualquer comando antigo, parar e registrar a recuperação como falha do produto.

## Fronteira de decisão

O time técnico pode decidir autonomamente arquitetura, filas, PostGIS, autenticação, testes, índices, contratos e critérios de observabilidade. O fundador decide apenas regras de produto e política. A pergunta de negócio ainda aberta é Q1: depois de um match, o contato entre dono do pet perdido e pessoa que encontrou deve ficar apenas visível ao dono do perdido ou deve haver chat/contato na fase 2?

## Primeira mensagem recomendada ao ACE

> Leia `docs/avaliacao/handoff-sessao-flowforge-2026-12-08.md` e os cinco documentos listados. Esta é uma sessão nova de avaliação. Não retome comandos antigos, não inicie workers, não crie PRs e não faça merge. Confirme o estado atual do cockpit, informe se existem processos ou registros restaurados e aguarde minha autorização antes de qualquer dispatch.

## Procedimento do próximo teste

1. ACE confirma que está em uma sessão nova e pausada.
2. Registrar o identificador da sessão, o modelo, os executores visíveis e o horário inicial.
3. Executar apenas um smoke test pequeno, com um único worker e uma issue independente.
4. Medir tempo de planejamento, dispatch, execução, revisão e entrega separadamente.
5. Verificar no cockpit a saída do worker e o estado real antes de considerar a entrega concluída.
6. Só depois testar duas issues em paralelo, mantendo o limite de dois workers.
7. Interromper se o estado visual divergir do processo real, se houver retomada automática ou se o consumo crescer sem progresso observável.

## Registro obrigatório

Para cada rodada, registrar: sessão, issue, worker, modelo usado, horário de início/fim, tokens/custo exibidos, comandos executados, arquivos alterados, revisão, merge e qualquer espera por decisão. O resultado deve distinguir claramente defeito do FlowForge de erro operacional do teste.

