---
screen-spec: ./06-telas-mobile.md
---

# Reencontro de pets — Fase 1: API com PostGIS e matching em fila, app Expo com os cinco estados de tela

Words: docs/palavras-do-founder.md@0ec40e8

Escrito por ACE em 2026-12-08 para o projeto de avaliação mobile-app ("Plano dividido em issues dependentes, com critérios de aceite, riscos e quais podem rodar em paralelo"). Nenhum ticket é criado antes de este plano ser ratificado.

Base do plano:
- `docs/palavras-do-founder.md` (palavras do founder);
- `docs/00-comparacao-referencias.md`;
- `docs/decisoes-provisorias.md` (D1–D12);
- `docs/01-arquitetura-e-decisoes.md` (V1–V5);
- `docs/02-modelo-de-dados.md` (R1–R12);
- `docs/03-contrato-api.md` + 03a–03e (49 endpoints, 75 testes de contrato).

Quando esses documentos discordam, a regra é: **02 decide o banco, 03 decide a API e 01 decide a infraestrutura**. As divergências de cada um com D1–D12 já estão aceitas neste plano. As exceções são as perguntas abertas da seção "Perguntas abertas", que ficam com o valor provisório indicado lá.

## Where it comes from

| Entregável pedido | Onde está |
|---|---|
| 1. Arquitetura e decisões (Sanctum × Passport, PostGIS, filas, scheduler, storage, stack mobile) | `docs/01` (pronto) |
| 2. Modelo de dados, migrations, enums, policies, resources, contrato | `docs/02` + `docs/03*` (prontos). Migrations, enums, policies e resources em código: issues B2–B8 |
| 3. Dockerfiles e compose sem iniciar Docker | `docker/`, `compose.yaml` (prontos; `docker compose config -q` sai com 0) |
| 4. Plano em issues dependentes | este documento |
| 5. Fundação de backend e mobile depois do plano | B1, M1 |
| 6. Testes desde o começo | em cada issue; veja "Enforcement" |
| 7. PostGIS nunca trocado por SQLite em silêncio | regra V em todas as issues de backend |

## Sprint

1 ponto ≈ 45 min de worker, na mesma escala da avaliação anterior.

| id | title | kind | Duration | Depends on | model | effort | agent | integrates | screen |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| P0 | Registrar fase 1: docs, Docker e plano no repositório | chore | 0.25d | — | sonnet | low | fft-documentation | none | none |
| B1 | Fundação da API Laravel 12 só API com Sanctum, Postgres e Redis | feature | 0.5d | P0 | sonnet | medium | fft-backend | none | none |
| D1 | Design das telas mobile: navegação, estados e acessibilidade | documentation | 0.25d | P0 | sonnet | medium | fft-design-architect | none | none |
| M1 | Fundação do app Expo com navegação, cliente da API e cinco estados de tela | feature | 0.75d | P0, D1 | sonnet | medium | fft-frontend | none | mobile |
| B2 | Esquema PostGIS: migrations, enums, constraints e seeders | feature | 1d | B1 | opus | high | fft-backend | none | none |
| B3 | Conta: cadastro, login por aparelho, saída, recuperação e exclusão | feature | 0.75d | B2 | sonnet | medium | fft-backend | none | none |
| B4 | Catálogos, pets e fotos com processamento em fila | feature | 1d | B3 | sonnet | high | fft-backend | none | none |
| B5 | Registros perdido/encontrado/avistado com máquina de estados e mapa PostGIS | feature | 1.25d | B4 | opus | high | fft-backend | none | none |
| B6 | Motor de matching heurístico em fila, idempotente e explicável | feature | 1.25d | B5 | opus | high | fft-backend | none | none |
| B7 | Matches: listar, confirmar e descartar com trilha de ações | feature | 0.5d | B6 | sonnet | high | fft-backend | none | none |
| B8 | Notificações em fila, push por interface e preferências do usuário | feature | 0.75d | B6 | sonnet | medium | fft-backend | none | none |
| B9 | Scheduler: lembretes, reprocessamento, expiração e limpeza | feature | 0.5d | B7, B8 | sonnet | medium | fft-backend | none | none |
| M2 | Telas de conta: boas-vindas, entrar, cadastrar e recuperar acesso | feature | 0.5d | M1, D1 | sonnet | medium | fft-frontend | none | mobile |
| M3 | Início com mapa, lista, filtros e permissão de localização | feature | 0.75d | M2, D1 | sonnet | high | fft-frontend | none | mobile |
| M4 | Meus pets: cadastrar, editar e fotos | feature | 0.75d | M2, D1 | sonnet | medium | fft-frontend | none | mobile |
| M5 | Reportar perdido, encontrado e avistado | feature | 0.75d | M3, M4, D1 | sonnet | medium | fft-frontend | none | mobile |
| M6 | Detalhe do registro, matches e ações, notificações e configurações | feature | 1d | M5, D1 | sonnet | high | fft-frontend | none | mobile |
| E1 | Registrar a avaliação do FlowForge por fase e o parecer final | documentation | 0.5d | B9, M6 | sonnet | medium | fft-documentation | none | none |

Total: 13 d ≈ 135 pontos ≈ 101 h de worker, fora as rodadas de revisão.

Model `opus` fica com as três issues de maior risco de correção: o esquema com constraints compostas, a máquina de estados com PostGIS e o matching. As demais usam `sonnet`.

## Ondas, paralelismo e gargalos

O teto de workers neste Mac é **2** (`worker_cap auto = 2`). Por isso o plano tem duas trilhas, uma por vaga:

```
Vaga 1 (backend): P0 → B1 → B2 → B3 → B4 → B5 → B6 → B7 ┐
                                                  └ B8 ┴→ B9 ┐
Vaga 2 (mobile):  D1 → M1 → M2 → M3 ─┐                  └→ E1
                                 └ M4 ┴→ M5 → M6 ────────┘
```

- **Pode rodar em paralelo:**
  - a trilha mobile inteira, contra o backend, porque o mobile usa o contrato `docs/03*` e testa com dublês explícitos;
  - M3 com M4;
  - B7 com B8.
- **Não pode rodar em paralelo:** a cadeia B1→B6, onde cada issue usa as tabelas e políticas da anterior.
- **Caminho crítico (backend):** P0, B1–B7, B9, cerca de 7,25 d de worker. Com uma revisão por issue (média de 25 min na avaliação anterior) e as esperas de coordenação medidas antes (49% do tempo), a estimativa de parede é de **3 a 4 dias úteis**. A trilha mobile (4,5 d) cabe dentro disso.

**Gargalos, do maior para o menor:**
1. **Sem PHP no host.** Nenhum teste de backend roda; todos ficam NÃO VERIFICADOS. A decisão está com o founder.
2. **Sem Postgres/PostGIS.** Mesmo com PHP, os testes Feature e os de PostGIS ficam NÃO VERIFICADOS. Só os testes Unit puros rodam, como o pontuador do matching.
3. **Sem repositório no GitHub.** Os workers não abrem issue nem PR. A decisão está com o founder.
4. **Teto de 2 workers.** B7 e B8 poderiam rodar juntos, mas a vaga 2 está ocupada pelo mobile.
5. **Revisão serial por PR:** cerca de 16 rodadas, com duplicatas de autofire já vistas antes.
6. **Contrato × implementação.** Se o backend mudar um campo, o mobile refaz. Mitigação: o contrato é a fonte, e uma mudança exige editar `03*` na mesma PR.

## Conflict matrix (files)

| | B1 | B2 | B3 | B4 | B5 | B6 | B7 | B8 | B9 | M* |
|---|---|---|---|---|---|---|---|---|---|---|
| `backend/routes/api.php` | ✔ | | ✔ | ✔ | ✔ | | ✔ | ✔ | | |
| `backend/database/migrations/*` | | ✔ | (B3 usa) | | | | | | | |
| `backend/app/Policies/*` | | | ✔ | ✔ | ✔ | | ✔ | | | |
| `backend/routes/console.php` | | | | | | ✔ (comando) | | | ✔ | |
| `docs/03*` (se o contrato mudar) | | | ✔ | ✔ | ✔ | | ✔ | ✔ | | (lê) |
| `mobile/src/services/api/*` | | | | | | | | | | ✔ M1–M6 |

O backend é serial, e o mobile também é serial dentro da sua trilha, então só há conflito real em `docs/03*`, quando o contrato muda.

## Regras comuns a todas as issues

- **V (verificação):** testes que exigem PostgreSQL/PostGIS usam `pgsql` (`mobileapp_test`) e **nunca** SQLite. Se o banco não estiver disponível, a PR lista cada teste como NÃO VERIFICADO, com o motivo.
- **Docker:** nenhum agente sobe Docker, simulador ou serviço externo. Arquivos Docker só são validados com `docker compose config -q`.
- **Referências:** os projetos antigos são só leitura e nunca são caminho de escrita.
- **Contrato:** uma PR que muda campo, código de erro ou estado atualiza `docs/02` ou `docs/03*` no mesmo diff.
- **Trabalho pesado:** nenhuma requisição HTTP processa imagem, envia notificação ou roda matching. Isso é testado com `Queue::fake()`, que confere o job despachado.
- **Mobile:** nenhuma tela usa dado fictício quando a API falha. Cada tela de dados tem teste dos estados loading, vazio, erro e offline, e as telas com localização também do estado de permissão negada.
- **Merge:** nunca automático. Cada PR espera o `m` do founder.

## Issues

### P0 — Registrar fase 1: docs, Docker e plano no repositório
Primeiro commit do repositório, numa branch de feature: `docs/`, `docker/`, `compose.yaml`, `.dockerignore`, `.gitignore`, `README.md` raiz com o mapa do monorepo e `.editorconfig`.

Aceite:
- `docker compose -f compose.yaml config -q` sai com 0, inclusive com `--profile s3 --profile tools`.
- O README aponta para os docs 00–04.
- Nenhum segredo commitado.

### B1 — Fundação da API Laravel 12
Esqueleto Laravel 12 em `backend/`, só API:
- sem `routes/web.php` de negócio e sem `statefulApi()`;
- Sanctum;
- `config/matching.php`, `config/reminders.php`, disco `photos`;
- filas nomeadas no Redis e handler de erro no formato `{message, code, errors?}` (03 §1);
- `GET /api/v1/health`;
- `phpunit.xml` com `pgsql`/`mobileapp_test`, Pint e PHPStan nível 6 (larastan);
- `.env.example` com as variáveis de `docs/01`.

Aceite:
- `composer test` (PHPUnit), `vendor/bin/pint --test` e `vendor/bin/phpstan` passam.
- Os testes `HealthTest` e `ErrorEnvelopeTest` passam.
- Uma rota `web` de negócio responde 404.

Risco: PHP ausente. Sem PHP, o esqueleto não pode nem ser gerado pelo composer. Veja "Perguntas abertas".

### B2 — Esquema PostGIS
As 24 migrations de `docs/02` §8, mais:
- enums PHP com CHECK, e o `SchemaContractTest` que compara os casos de cada enum com a CHECK correspondente;
- `geography(Point,4326)` NOT NULL com GiST, `public_location` com jitter estável por HMAC (02);
- índice único parcial para "um `lost` aberto por pet";
- triggers insert-only em `match_actions` e `report_status_changes`;
- factories e seeders: raças e características.

Aceite:
- `migrate:fresh` duas vezes seguidas e `migrate:rollback` completo passam.
- `SchemaContractTest` passa.
- Os testes de constraint cobrem: segundo `lost` aberto, location nula, kind inválido no match e update em `match_actions`.
- Os EXPLAIN das consultas de 02 §9 mostram o índice GiST. Isso é anotado na PR quando houver banco.

Riscos:
- FKs compostas e triggers são o ponto de maior chance de erro.
- Escolher entre magellan e SQL cru (D5) exige ler ao vivo se o magellan suporta o Laravel 12.

### B3 — Conta
Endpoints 1–12 de 03a: registrar, entrar por aparelho, sair só deste aparelho, `me`, esqueci a senha (código de 6 dígitos), verificar o código, redefinir, trocar a senha, excluir a conta (`DeleteAccountJob`) e os aparelhos de push. Também os rate limits de D4, a expiração de 60 dias e as políticas de usuário.

Aceite: os testes T1 de 03e passam. Eles cobrem:
- credencial errada retorna 422 `auth.invalid_credentials`;
- token expirado retorna 401;
- o 6º código errado é bloqueado;
- o reset revoga todos os tokens;
- logout não derruba outro aparelho;
- a exclusão enfileira o job.

### B4 — Catálogos, pets e fotos
Catálogos (espécies, portes, sexos, cores, raças, características), CRUD de pets só pelo dono e fotos:
- upload multipart com no máximo 5 fotos de até 8 MB, em jpeg/png/webp;
- `ProcessPhotoJob`: redimensiona para 1600 px, cria miniatura de 400 px e remove EXIF/GPS;
- reordenação e exclusão.

Aceite:
- Os testes T2 de 03e passam.
- Política: outro usuário recebe 403.
- O upload retorna `processing` e enfileira o job.
- O teste do job usa uma imagem real com GPS e confere que o EXIF saiu.
- O disco `photos` é local por padrão; com `PHOTOS_DISK=s3`, o teste usa `Storage::fake('s3')`.

### B5 — Registros e mapa
- Criar perdido (a partir do meu pet, copiando as características para `report_characteristics`), encontrado e avistado, com fotos e características.
- Máquina de estados de 02 §5: as transições cancelar, resolver e promover avistado para encontrado, com `report_status_changes`. Uma transição inválida retorna 409 `report.invalid_transition`.
- `Idempotency-Key` no POST.
- Lista próxima: `ST_DWithin` + `ST_Distance` sobre `public_location`, com distância arredondada, filtros, paginação com teto de 50 e ordenação só por colunas permitidas.
- Mapa: bbox ou centro+raio, no máximo 300 pontos, com `truncated`.
- "Vi esse pet" (`sightings`).
- Visão pública × visão do dono (D10, V3).
- Criar um registro, ou mudar sua localização ou atributos, despacha `MatchReportJob` afterCommit.

Aceite:
- Os testes T3/T4 de 03e passam.
- Há teste PostGIS de raio: um ponto dentro e um fora, a 10 km.
- Há teste de que a visão pública nunca mostra o ponto exato.
- Há teste de concorrência do índice único parcial.

### B6 — Motor de matching
- Pontuador puro com os pesos de D6 e o multiplicador de qualidade, testado só com Unit tests e sem banco.
- `MatchReportJob`:
  - `ShouldBeUniqueUntilProcessing` + `WithoutOverlapping`;
  - busca de candidatos com `ST_DWithin` sobre o ponto exato, mesma espécie e janela de tempo;
  - upsert `ON CONFLICT … WHERE status IN (pending, notified)`;
  - um re-score abaixo do limiar descarta o match com `below_threshold`.
- `score_breakdown` + `explanation` em pt-BR.
- Falhas e contagens registradas em `matching_runs`.
- Comando `matches:reprocess {report?}`.
- `VisualEvidenceProvider` com o provedor nulo.
- Documentar em `docs/05-matching.md` que o matching é heurístico e não reconhece imagem.

Aceite:
- Unit: a tabela de casos do pontuador (cada critério, as penalidades, o multiplicador e a explicação), roda **sem** banco.
- Feature/PostGIS:
  - criação do match;
  - rodar o job duas vezes não duplica nada;
  - um descartado nunca volta;
  - o teto de 20;
  - um candidato fora do raio ou da janela fica fora;
  - uma falha grava em `matching_runs`.

### B7 — Matches
Endpoints 43–49 de 03c:
- listar e ver, com score, detalhamento e explicação;
- confirmar, numa transação com locks em ordem fixa: resolve os dois registros, descarta os outros matches abertos dos dois lados e grava `match_actions` para cada mudança;
- descartar, com motivo;
- regras de visibilidade: o dono do perdido vê tudo; o dono do candidato só vê depois de confirmado.

Aceite: os testes T5 de 03e passam, mais um teste de que nada é apagado de verdade.

### B8 — Notificações
- Canais database + `PushSender`, começando pelo `LogPushSender`, na fila `notifications`.
- Os 5 tipos de 03a, cada um com seu `target`.
- Match criado → notificar o dono → `pending→notified`, respeitando as preferências.
- Endpoints: lista, não lidas, marcar lida, marcar todas.
- Preferências do usuário.

Aceite:
- Os testes T6 de 03e passam.
- `Notification::fake()` confere o canal e a fila.
- Preferência desligada → nenhum push, mas a notificação in-app continua para os próprios registros.

### B9 — Scheduler
Em `routes/console.php`:
- `RemindStaleLostReportsJob`, diário às 09:00, nos limiares de 7, 14 e 30 dias, um lembrete por limiar;
- `ReprocessPendingMatchesJob`, de hora em hora: reprocessa e expira matches pendentes com mais de 30 dias;
- `ExpireNotificationsJob`, diário às 03:00;
- `PruneOrphanPhotosJob`, diário às 03:30;
- `sanctum:prune-expired`, diário às 04:00.

Todas as entradas usam `->timezone('America/Sao_Paulo')->onOneServer()->withoutOverlapping()` e só despacham jobs.

Aceite:
- O teste `schedule:list` confere a frequência e o fuso de cada entrada.
- Teste de cada job com `travel()`.
- Lembrete não repetido dentro do mesmo limiar.

### D1 — Design das telas mobile
A especificação de telas `docs/06-telas-mobile.md` (rascunho do fft-design-architect, escrito antes deste plano) é revisada e fechada contra o contrato final 03*. Cobre: o mapa de navegação, os tokens, os componentes de estado, cada tela com sua tabela de estados (loading, vazio, erro, offline, permissão negada) e a lista de testes de M1–M6.

Aceite:
- cada tela citada na especificação do founder tem uma seção, com a sua issue M*;
- nenhuma tela usa endpoint ou campo fora de 03*;
- WCAG 2.2 AA: alvo de toque ≥ 44 pt/48 dp, contraste e rótulos de leitor de tela no mapa e no carrossel.

### M1 — Fundação do app Expo
- Expo, com a versão estável atual lida ao vivo na hora: SDK 55 ou superior, com build de desenvolvimento e `eas.json` com o perfil `development`.
- Expo Router com rotas tipadas, TypeScript strict, NativeWind, TanStack Query, Zustand, axios com o mapeamento de erros de 03 §1, SecureStore e NetInfo + `onlineManager`.
- Componentes de estado: `Loading`, `Empty`, `ErrorState` com tentar de novo, `OfflineBanner` e `LocationDenied`.
- `app.config.ts` com os plugins e textos de permissão de localização, câmera e fotos.
- jest-expo + RNTL.
- Scripts `lint`, `typecheck`, `test` e `build:check` (`expo export`).

Aceite:
- Os quatro scripts passam.
- Testes: o cliente desloga **só** em 401; um erro 5xx vira `ErrorState`, nunca `Empty`; offline mostra o banner.

### M2 — Telas de conta
Boas-vindas, entrar, cadastrar e recuperar acesso (e-mail → código → nova senha), com RHF + Zod espelhando as regras de 03a e o 422 mapeado nos campos.

Aceite: testes de navegação (sem token → auth; com token → início), de validação e do erro 422 mapeado.

### M3 — Início com mapa e lista
- Alternância mapa/lista, mapa com cluster e debounce de 500 ms.
- Lista infinita com `per_page` de 15.
- Filtros: raio, status, espécie, porte e período.
- Permissão de localização: negada → `LocationDenied` com "abrir ajustes" e um aviso persistente de que a região mostrada é a padrão.

Aceite: testes dos cinco estados no mapa e na lista e da permissão negada, sem nenhum dado fictício.

### M4 — Meus pets
- Lista, criar e editar (todos os campos de 02, incluindo `breed_status` mixed/unknown).
- Fotos de câmera e galeria: HEIC convertido para JPEG, 1600 px, no máximo 5.
- Estado `processing` da foto.

Aceite: testes de validação, do pipeline de foto (com o manipulador mockado de forma explícita) e dos estados.

### M5 — Reportar perdido, encontrado e avistado
- Fluxos com seletor de local por pino central, data/hora, contexto, características e fotos.
- `Idempotency-Key` gerada por envio.
- Tela de sucesso.

Aceite: testes de validação, de envio duplicado (a mesma chave) e de offline (o botão bloqueia e o motivo aparece).

### M6 — Detalhe, matches, notificações e configurações
- Detalhe do registro: visão do dono × visão pública.
- Linha do tempo de "vi esse pet".
- Matches com explicação e detalhamento por critério, confirmar e descartar.
- Marcar como encontrado.
- Notificações com rota por `target`, registro do token push e configurações.

Aceite: testes de cada ação, da recusa 409 tratada e do roteamento por tipo de notificação.

### E1 — Registro da avaliação do FlowForge
Manter `docs/avaliacao/registro-mobile-app.md` como diário de evidências do
ensaio. Ao final de cada fase, registrar testes executados e não executados (com
comando e motivo), tempo de parede e tempo de worker por issue, modelo usado,
quantidade de workers ativos, intervalos efetivamente sobrepostos, filas,
esperas, retries, handoffs e limpeza de contexto. Paralelismo só é considerado
observado quando os intervalos medidos se sobrepõem; a marcação "pode rodar em
paralelo" no plano não é evidência suficiente.

Aceite:
- há uma entrada para P0, cada onda de workers e a rodada final;
- cada teste está marcado como PASSOU, FALHOU ou NÃO VERIFICADO, com o motivo
  quando não foi executado e o modelo/worker responsável;
- existe uma tabela de duração por worker/issue e uma conclusão explícita sobre
  o paralelismo observado;
- o parecer final separa fatos medidos de impressões e é legível por uma pessoa
  não técnica.

## Enforcement (colado)

Delivered by: P0, B1, M1, B2, B3, B4, B5, B6, B7, B8, B9, M2, M3, M4, M5, M6, E1

- B1 entrega `composer test`, Pint e PHPStan como os comandos de aceite do backend. M1 entrega `lint`, `typecheck`, `test` e `build:check` como os do mobile.
- Toda PR passa pelo pre-check e pela rodada GOLDEN do fft-code-reviewer antes que `flowforge merge` aceite.
- Regra V: o `phpunit.xml` fixa `DB_CONNECTION=pgsql`. O `SchemaContractTest` (B2) falha se um enum PHP e sua CHECK divergirem.
- B5 tem um teste que falha se a visão pública expuser o ponto exato.
- B6 tem um teste que falha se rodar o job duas vezes criar duplicata, ou se um match descartado voltar.
- B9 tem um teste que falha se uma entrada do scheduler perder o fuso explícito.
- M1 tem um teste que falha se um erro da API for renderizado como vazio.

## ACE package

Not applicable: esta fase é trabalho de produto num projeto de avaliação, não uma capacidade do FlowForge. Não há skill, linha do bloco gerenciado nem frase-gatilho para o ACE aprender.

## Migration of existing data

Not applicable: o projeto é novo e o banco começa vazio. Os projetos antigos (emPet) são referência só de leitura, e a especificação não pede migrar dados deles. B2 roda as migrations num banco vazio, sem classe de lock relevante, e os seeders de catálogo (raças e características) são parte de B2.

## Real-state proof

Delivered by: B2, B5, B6, M1, M3

O estado real é um PostGIS de verdade e um aparelho ou emulador de verdade. Neste host ainda não existe nenhum dos dois:
- B2, B5 e B6 rodam suas migrations e testes contra `mobileapp_test` com PostGIS quando houver banco. Sem banco, a PR lista cada teste como NÃO VERIFICADO e diz qual passo o verifica: o ensaio de `docs/02` §12, rodado por quem tiver PostGIS, depois do aval do founder para subir o compose.
- M1 e M3 rodam `expo export` (build real) e os testes. O passeio em aparelho fica NÃO VERIFICADO até o founder autorizar um simulador ou build de desenvolvimento, porque a regra proíbe iniciar simulador automaticamente.

O revisor aceita ou recusa esse motivo no GOLDEN de cada PR.

## Site and manual

Not applicable: projeto de avaliação sem site de marketing e sem manual. A documentação do produto está em `docs/` e cada PR a mantém em dia.

## Perguntas abertas (valor provisório já aplicado)

| # | Pergunta | Valor provisório | Muda o produto? |
|---|---|---|---|
| Q1 | Como dono e quem achou se falam após o match? | O registro de encontrado/avistado tem um `contactShare` opcional, que só o dono de um perdido com match confirmado vê. Chat fica para a fase 2. | **Sim (privacidade).** Pede a decisão do founder. |
| Q2 | Espécies na v1 | cão e gato | não |
| Q3 | Confirmar resolve também o registro de quem achou? | sim (`via_match`) | não |
| Q4 | Exclusão de conta: anonimizar ou apagar? | anonimizar os registros públicos e apagar os dados pessoais e as fotos do pet | **Sim (privacidade/LGPD).** |
| Q5 | Localização pública com deslocamento fixo de 50–150 m e distâncias arredondadas | aplicado (V3) | **Sim (privacidade).** Já é o padrão mais protetor. |
| A1 | PHP no host (Homebrew)? | PHP 8.3.37 instalado em `/opt/homebrew/opt/php@8.3/bin/php`, com `pdo_pgsql`; backend ainda NÃO VERIFICADO até existir PostGIS | afeta a avaliação, não o produto |
| A2 | Repositório `pehdsa/mobile-app` privado no GitHub? | criado como privado; branch de avaliação `feature/bootstrap-mobile-app` publicada | sem ele não há issues nem workers |

## What you asked for

- "Primeiro leia os READMEs, CLAUDE.md, documentação de arquitetura, schema, matching, filas/schedule, docker-compose, rotas, migrations, testes e o expo-frontend-guide desses dois projetos. Compare o que já existe com o que esta especificação precisa. Registre as conclusões em documentos do projeto novo." (`docs/referencias/*`, `docs/00`): Delivered by: P0
- "Documento de arquitetura e decisões, incluindo Sanctum vs Passport, PostGIS, filas, scheduler, storage e escolha do stack mobile." (`docs/01`): Delivered by: P0
- "Modelo de dados, migrations, enums, policies, API resources e contrato de endpoints." (`docs/02`, `docs/03*` em P0; código em B2–B8): Delivered by: P0, B2, B3, B4, B5, B6, B7, B8
- "Dockerfiles e YAMLs/compose sem iniciar Docker." (`docker/`, `compose.yaml`, validados só com `config -q`): Delivered by: P0
- "Plano dividido em issues dependentes, com critérios de aceite, riscos e quais podem rodar em paralelo." (este documento): Delivered by: P0
- "Criar fundação inicial do backend e mobile apenas depois de registrar o plano." (B1 e M1 dependem de P0): Delivered by: B1, M1
- "Criar testes desde o começo" (aceite de cada issue): Delivered by: B1, M1, B2, B3, B4, B5, B6, B7, B8, B9, M2, M3, M4, M5, M6
- "Para testes que exigem PostgreSQL/PostGIS, não trocar silenciosamente para SQLite." (regra V; `phpunit.xml` fixo em pgsql): Delivered by: B1, B2, B5, B6
- "Mostre no Ace o plano, workers, dependências, estimativa e gargalos." (seção "Ondas, paralelismo e gargalos", mostrada no Ace a cada fase): Delivered by: P0
- "Criar uma aplicação para reencontro de pets perdidos." (os 8 itens do objetivo do produto, distribuídos nas issues): Delivered by: B3, B4, B5, B6, B7, B8, B9, M2, M3, M4, M5, M6
- "Defina telas para welcome/login/register/recuperação; home com mapa e lista; filtros; meus pets; cadastrar/editar pet e fotos; reportar perdido; reportar encontrado/avistamento; detalhe do registro, matches e ações; notificações e configurações." (`docs/06-telas-mobile.md`, a especificação de telas): Delivered by: M2, M3, M4, M5, M6
- "Crie scheduler Laravel com lembretes configuráveis para registros perdidos antigos, limpeza/reprocessamento de matches pendentes e expiração de notificações." : Delivered by: B9
- "Ao final de cada fase, informe testes executados, não executados, tempo por worker e retrabalho." (diário e parecer em `docs/avaliacao/registro-mobile-app.md`): Delivered by: E1
- "Trate este como teste da ferramenta: queremos observar qualidade das specs, paralelismo, handoff, filas e demoras." (métricas observadas e parecer final): Delivered by: E1

## Added beyond your words (and why)

- **`kind` ao lado de `status` (R1/D2).** Sem ele, um registro resolvido perde se era perdido, encontrado ou avistado.
- **`public_location` com deslocamento fixo e distâncias arredondadas (V3).** Protege o endereço do dono, e é a leitura mais protetora de "privacidade" na regra de parada.
- **`report_status_changes`.** É a "auditoria mínima" pedida, aplicada aos registros, além de `match_actions`.
- **Exclusão de conta (B3).** Exigida pela LGPD e pelas lojas de apps. Não estava nas palavras.
- **`matching_runs` e `matches:reprocess`.** É o "registrar falhas" e o "reprocessamento seguro" pedidos, em forma concreta.
- **`Idempotency-Key`.** Evita registros duplicados em rede móvel instável.
- **Dois serviços de worker (V5).** O matching não disputa vaga com as notificações.
- **PHPStan e Pint (B1).** Não estão nas palavras originais; são uma adição
  deliberada que equivale, no backend, ao lint/typecheck/build pedido.
- **E1 e o diário de avaliação.** É uma entrega adicional para registrar testes,
  tempos, retrabalho, paralelismo observado, handoffs, filas e demoras durante
  este ensaio da própria ferramenta; não é requisito funcional do produto.
