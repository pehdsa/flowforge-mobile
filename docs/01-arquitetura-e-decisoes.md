# Arquitetura e decisões do app de reencontro de pets

<!-- plan-name: Arquitetura do app de reencontro de pets: API, PostGIS, filas, scheduler, storage e mobile -->

Fase 1 · entregável 1 (e 3, os arquivos Docker) · 2026-12-08 · status: PROPOSTA, aguarda ratificação.

Fontes: `docs/palavras-do-founder.md` (texto do founder, fonte de verdade), `docs/decisoes-provisorias.md` (D1–D12), `docs/referencias/empet-backend-recon.md`, `docs/referencias/empet-mobile-recon.md`.
Documentos irmãos (escritos em paralelo por outros especialistas): `docs/02-modelo-de-dados.md`, `docs/03-contrato-api.md`.
Arquivos Docker deste entregável: `docker/php/Dockerfile`, `docker/php/entrypoint.sh`, `docker/php/conf.d/*`, `docker/php/php-fpm.d/zz-app.conf`, `docker/nginx/default.conf`, `docker/postgres/init/01-extensions.sql`, `compose.yaml`, `.dockerignore`.

Este documento segue D1–D12. Onde discordo, a divergência está escrita na seção "Divergências em relação a D1–D12", nunca aplicada em silêncio.

---

## 1. Contexto e objetivos

O produto ajuda a reencontrar pets perdidos. Pelo app mobile, a pessoa cadastra seus pets, registra um pet perdido, encontrado ou avistado, vê registros próximos em mapa e lista, recebe possíveis correspondências com explicação, confirma ou descarta, e é lembrada de registros antigos.

Objetivos de arquitetura (derivados das palavras do founder):

| # | Objetivo | Origem |
|---|---|---|
| O1 | API Laravel 12 sem telas web de negócio, autenticação por token | "Backend como API Laravel 12, sem telas web de negócio"; "não crie autenticação web de sessão" |
| O2 | Geografia real: `geography(Point,4326)`, GiST, `ST_DWithin`/`ST_Distance` | "Não simule geolocalização com latitude/longitude soltas" |
| O3 | Nenhuma comparação pesada na requisição HTTP; job idempotente | seção MATCHING |
| O4 | Scheduler só enfileira; timezone explícito | seção SCHEDULE |
| O5 | Fotos com abstração de storage, S3/MinIO opcional, primeira execução sem serviço externo | "sem exigir serviço externo para a primeira execução" |
| O6 | Stack completa em Docker, validada só estaticamente | "NÃO iniciar Docker nesta etapa" |
| O7 | Falhas registradas e reprocessáveis | "permitir reprocessamento seguro e registrar falhas" |
| O8 | Privacidade da casa do dono | D10 |

Fora de escopo da fase 1: reconhecimento de imagem, push real (só `LogPushSender`), painel web administrativo, Horizon, deploy em nuvem.

---

## 2. Visão de componentes

```mermaid
flowchart LR
  subgraph Device["Celular (Expo dev build)"]
    APP["App mobile<br/>Expo Router · TanStack Query<br/>SecureStore (token)"]
  end

  subgraph edge["rede edge (portas publicadas, saída para internet)"]
    NGINX["nginx :8080<br/>nginx-unprivileged 1.28"]
    API["api<br/>php-fpm 8.4 · Laravel 12<br/>Sanctum"]
    WRK["worker<br/>queue:work notifications,default"]
  end

  subgraph data["rede data (internal: sem saída, sem portas)"]
    PG[("PostgreSQL 17<br/>PostGIS 3.5")]
    RD[("Redis 7.4<br/>fila · cache · locks")]
    WM["worker-matching<br/>queue:work matching"]
    SCH["scheduler<br/>schedule:work"]
  end

  VOL[["volume app_storage<br/>disk photos = local"]]
  S3[("MinIO / S3<br/>profile s3, opcional")]

  APP -- "HTTPS JSON /api/v1<br/>Bearer token" --> NGINX
  APP -- "GET /storage/photos/*" --> NGINX
  NGINX -- "FastCGI :9000" --> API
  NGINX -. "somente leitura" .-> VOL
  API --> PG
  API -- "dispatch afterCommit" --> RD
  API --> VOL
  WM --> PG
  WM -- "pop matching / push notifications" --> RD
  WRK --> PG
  WRK -- "pop" --> RD
  WRK --> VOL
  WRK -. "PushSender (Log na fase 1)" .-> PUSH(["Expo Push API<br/>fase posterior"])
  SCH -- "só enfileira" --> RD
  API -. "PHOTOS_DISK=s3" .-> S3
  WRK -. "PHOTOS_DISK=s3" .-> S3
```

| Componente | Imagem / processo | Responsabilidade | Rede |
|---|---|---|---|
| `nginx` | `nginxinc/nginx-unprivileged:1.28-alpine` | Termina HTTP, request id, limite de corpo 48 MB, serve `/storage/` (fotos processadas), repassa o resto a `public/index.php` | edge |
| `api` | `docker/php/Dockerfile` (php-fpm) | Validação, autorização (policies), transações curtas, dispatch de jobs `afterCommit` | edge + data |
| `worker-matching` | mesma imagem, `queue:work --queue=matching` | `MatchReportJob`: busca PostGIS, score, upsert de matches | data |
| `worker` | mesma imagem, `queue:work --queue=notifications,default` | Notificações (database + push), `ProcessPhotoJob`, jobs do scheduler | edge + data |
| `scheduler` | mesma imagem, `schedule:work` | Só enfileira jobs e roda `sanctum:prune-expired` | data |
| `postgres` | `postgis/postgis:17-3.5-alpine` (PostGIS 3.5.7 sobre PG 17.11, lido no registro) | Dados, geografia, `failed_jobs`, `matching_runs` | data |
| `redis` | `redis:7.4-alpine`, AOF, `noeviction`, senha | Fila, cache, locks de `ShouldBeUnique`/`Cache::lock` | data |
| `minio` + `minio-init` | `cgr.dev/chainguard/minio` + `minio-client` (profile `s3`) | Storage S3 local opcional; `minio-init` cria o bucket privado | edge + data |
| `migrate`, `composer` | mesma imagem (profile `tools`) | Comandos avulsos; nada roda migration no boot | data / edge |

Regra das redes: a rede `data` é `internal: true`, então Postgres e Redis não têm porta publicada nem saída para a internet. Para inspecionar o banco, o agente usa `docker compose exec postgres psql`. `worker-matching` e `scheduler` só estão em `data`; o `worker` também está em `edge` porque o futuro sender do Expo Push precisa de saída.

---

## 3. Decisões (estilo ADR)

### ADR-A — Autenticação: Sanctum com tokens pessoais (Passport rejeitado)

Status: aceita (segue D4).

| Critério | Sanctum (personal access tokens) | Passport (OAuth2) |
|---|---|---|
| Cliente-alvo | App próprio (first-party) | Terceiros, SSO, delegação |
| Formato do token | Opaco, SHA-256 no banco | JWT assinado (chaves RSA) + refresh tokens |
| Infra extra | Nenhuma (tabela `personal_access_tokens`) | Servidor OAuth, clients, chaves, rotação |
| Revogação | Apagar a linha; efeito imediato | Revogar access + refresh; JWT pode valer até expirar |
| Por dispositivo | Nome do token = dispositivo; abilities | Possível, mais cerimônia |
| Fluxo de senha no mobile | Login devolve token | Password grant está desaconselhado no OAuth 2.1; o certo seria auth code + PKCE no app |
| Base antiga | Já usava Sanctum v4.3.1 | Não instalado |

Escolha: Sanctum. Consequências:
- `statefulApi()` desligado e nenhum guard web nas rotas de negócio; `SESSION_DRIVER=array` no compose deixa isso explícito.
- Um token por dispositivo; login não revoga os outros (corrige o anti-padrão da base antiga); logout revoga só o token atual; troca de senha via recuperação revoga todos.
- `SANCTUM_EXPIRATION=86400` minutos (60 dias) e `sanctum:prune-expired` diário.
- Se um dia houver cliente de terceiros, Passport entra ao lado, sem migrar os tokens do app.

### ADR-B — PostGIS para toda localização

Status: aceita (segue D5).

Opções: (1) colunas `latitude`/`longitude` `double precision` com fórmula de Haversine; (2) `geometry(Point,4326)`; (3) `geography(Point,4326)`.

Escolha: `geography(Point,4326)`, `NOT NULL` onde o registro exige local, índice GiST em toda coluna geográfica.

Por que não lat/lng soltos: o founder proíbe; e, tecnicamente, Haversine em SQL não usa índice (varredura completa), não trata a curvatura de forma consistente e espalha a regra de distância pelo código. Com `geography`, `ST_DWithin(a, b, metros)` usa o índice GiST e mede em metros sobre o esferoide.

Padrões de consulta (o SQL exato fica com `docs/02-modelo-de-dados.md`):
- Proximidade: `WHERE ST_DWithin(r.location, ST_SetSRID(ST_MakePoint(:lng, :lat), 4326)::geography, :radius_m)`. Atenção: `ST_MakePoint` recebe longitude primeiro.
- Ordenação e saída: `ST_Distance(...)` só no `SELECT`/`ORDER BY`, nunca como filtro (não usa índice).
- Mapa por `bbox`: `ST_MakeEnvelope(minLng, minLat, maxLng, maxLat, 4326)::geography` com `ST_Intersects`, limitado a 300 pontos (D9).
- Coordenadas na saída: `ST_Y(location::geometry)` / `ST_X(location::geometry)` via scope, como na base antiga.

`clickbar/laravel-magellan` vs SQL puro: Magellan dá casts e builders tipados, mas é uma dependência a mais cuja compatibilidade com Laravel 12 precisa ser lida ao vivo quando o backend for construído (D5). SQL puro atrás de um value object `GeoPoint` e de scopes já foi provado na base antiga (470 testes contra PostGIS real). Recomendação da arquitetura: SQL puro + `GeoPoint` como padrão; Magellan só se o worker do backend confirmar suporte a Laravel 12 e ganho real. Em ambos os casos, nenhuma consulta geográfica fora de um scope ou repositório.

Consequências: testes de geografia exigem PostgreSQL/PostGIS (banco `mobileapp_test`, criado em `docker/postgres/init/01-extensions.sql`); sem SQLite em hipótese alguma (D12). `CREATE EXTENSION postgis` exige superusuário; localmente o init script faz isso, em produção gerenciada é um passo de provisionamento.

### ADR-C — Filas no Redis

Status: aceita, com um ajuste em D6 (ver divergência V1).

Opções: driver `database`, Redis com `queue:work`, Redis com Horizon, SQS.

Escolha: Redis (phpredis) com `queue:work` em contêineres separados por perfil de carga.

| Fila | Contêiner | Jobs | `--timeout` | Tentativas / backoff |
|---|---|---|---|---|
| `matching` | `worker-matching` | `MatchReportJob` | 150 s | 3, `[30, 120, 600]` s no job |
| `notifications` | `worker` (prioridade 1) | `NotifyMatchCandidateJob`, notificações `ShouldQueue` | 90 s | 3, `[10, 60, 300]` s |
| `default` | `worker` (prioridade 2) | `ProcessPhotoJob`, `RemindStaleLostReportsJob`, `ReprocessPendingMatchesJob`, `ExpireNotificationsJob` | 90 s | 3, `[10, 60]` s |

Regras:
1. Dispatch sempre `afterCommit` (ou `DB::afterCommit`): o job nunca lê uma linha que ainda não foi gravada.
2. `REDIS_QUEUE_RETRY_AFTER=180` fica acima do maior `--timeout` (150 s); senão o mesmo job roda duas vezes em paralelo.
3. `stop_grace_period` (160 s / 100 s) acima do `--timeout`: o `pcntl` deixa o worker terminar o job atual no `SIGTERM`.
4. Idempotência do matching em três camadas:
   - `MatchReportJob` implementa `ShouldBeUniqueUntilProcessing` (chave = `report_id`): no máximo um job enfileirado por registro; uma alteração durante a execução enfileira uma nova rodada.
   - Middleware `WithoutOverlapping(report_id)` com `releaseAfter`: duas rodadas do mesmo registro nunca executam juntas.
   - O banco é a guarda final: `INSERT ... ON CONFLICT (lost_report_id, candidate_report_id) DO UPDATE ... WHERE matches.status IN ('pending','notified')`. Um par descartado ou confirmado nunca é ressuscitado nem rebaixado. `RETURNING (xmax = 0)` diz se a linha foi inserida, e só então nasce a `match_actions` de criação.
   - O `Cache::lock` por par de D6 fica como proteção extra (barato), mas a correção não depende dele.
5. O job sempre relê o estado atual do registro no banco; o `version` do payload vai para `matching_runs` como auditoria e serve para descartar um job claramente obsoleto.
6. Falhas: `failed_jobs` (driver `database-uuids`, padrão do Laravel 12) + `matching_runs.error`. O método `failed()` do job grava a linha de `matching_runs`. `matches:reprocess {report?}` e `queue:retry` reprocessam com segurança por causa do item 4.
7. Redis com `--maxmemory-policy noeviction`: com memória cheia, gravações falham de forma visível em vez de descartar jobs em silêncio. AOF `everysec`: no pior caso perde-se 1 s de jobs enfileirados num crash do Redis; o `ReprocessPendingMatchesJob` horário cobre esse buraco.

Horizon adiado: o painel do Horizon exige um gate em sessão web, e esta API não tem guard web (ADR-A). Revisitar quando houver mais de um host de worker ou necessidade de métricas por fila. Até lá: `queue:work` por fila, logs estruturados e `matching_runs`.

Consequência: um contêiner a mais (`worker-matching`), em troca de isolamento. Uma rajada de registros não atrasa notificações nem o processamento de fotos. `MATCHING_WORKERS` e `DEFAULT_WORKERS` escalam réplicas.

### ADR-D — Scheduler: só enfileira, timezone explícito

Status: aceita (segue D7).

Escolha: um único contêiner `scheduler` com `php artisan schedule:work`. A aplicação roda em UTC (`date.timezone = UTC` em `zz-app.ini`; `config/app.php` em UTC). Cada evento declara `->timezone(config('app.schedule_timezone'))`, com `SCHEDULE_TIMEZONE=America/Sao_Paulo`. A chave `schedule_timezone` não vem no `config/app.php` do esqueleto; o backend a adiciona (`env('SCHEDULE_TIMEZONE', 'America/Sao_Paulo')`). Todo evento usa `->onOneServer()->withoutOverlapping()` (locks no Redis), o que torna seguro um segundo scheduler por engano.

| Quando (America/Sao_Paulo) | Entrada | Fila do job |
|---|---|---|
| diário 09:00 | `Schedule::job(new RemindStaleLostReportsJob)` | default |
| de hora em hora | `Schedule::job(new ReprocessPendingMatchesJob)` | default (o job, por sua vez, enfileira `MatchReportJob` em `matching`) |
| diário 03:00 | `Schedule::job(new ExpireNotificationsJob)` | default |
| diário 04:00 | `Schedule::command('sanctum:prune-expired --hours=24')` | roda no scheduler; é um `DELETE` indexado e leve |
| a cada 5 min (opcional) | `Schedule::command('queue:monitor redis:matching,redis:notifications,redis:default --max=200')` | roda no scheduler; só lê tamanhos de fila e dispara o evento `QueueBusy` |

Consequências: nada pesado roda no scheduler; se o worker estiver parado, os jobs esperam na fila. São Paulo não tem horário de verão desde 2019, mas o timezone explícito protege contra qualquer mudança futura. Os lembretes têm deduplicação por limiar (7/14/30 dias) gravada no banco, para que um reprocessamento não lembre duas vezes.

### ADR-E — Storage de fotos

Status: aceita, com uma divergência sobre HEIC (V2).

Escolha: um disk Laravel `photos`, com driver escolhido por `PHOTOS_DISK`:
- `local` (padrão): raiz `storage/app/public/photos`, URL `${APP_URL}/storage/photos/...`, servida pelo nginx a partir do volume `app_storage` montado somente leitura. Primeira execução sem serviço externo.
- `s3`: MinIO local (profile `s3`) ou S3 real, com `AWS_ENDPOINT` + `AWS_USE_PATH_STYLE_ENDPOINT=true`. Bucket privado; a API devolve `temporaryUrl` (assinada, 60 min).

Fluxo:
1. `POST` de foto: a FormRequest valida tipo e tamanho (8 MB, até 5 por pet ou registro); o original vai para `storage/app/tmp/{uuid}` (no volume compartilhado, nunca servido pelo nginx); cria `pet_photos` com `status=processing`; commit; `ProcessPhotoJob` com `afterCommit`.
2. `ProcessPhotoJob` (fila `default`, fora de qualquer transação HTTP): decodifica, aplica a orientação EXIF, redimensiona para 1600 px de lado maior, reencoda em JPEG qualidade 82 (o reencode descarta todo EXIF/GPS), gera a miniatura de 400 px, grava no disk `photos` com nome UUID, marca `status=ready`, apaga o original. Falha → `status=failed`, o original fica para retry.
3. Paths UUID, nunca IDs sequenciais: URLs não enumeráveis.

Biblioteca de imagem: `gd` (padrão) vs `imagick`.

| | gd | imagick |
|---|---|---|
| Build no Alpine | Extensão do core, sem PECL | PECL + ImageMagick (~+60 MB), histórico de quebras de build em versões novas do PHP |
| JPEG / PNG / WebP | Sim (`--with-jpeg --with-webp`) | Sim |
| HEIC | Não | Só com `imagemagick-heic` (libheif) |
| Memória | Decodifica tudo em RAM; 8 MB de JPEG ~ 12 MP ~ 48 MB | Mais eficiente com imagens grandes |
| Intervention Image | Driver suportado | Driver suportado |

Escolha: `gd`, porque o app mobile já converte HEIC para JPEG no aparelho (`expo-image-manipulator`, pipeline provado na base antiga) e porque `gd` é a opção mais simples e estável de compilar. `INSTALL_IMAGICK=true` no build adiciona `imagick` e os coders HEIC/WebP sem mudar o código, se o servidor precisar aceitar HEIC de outro cliente. `exif` está instalada para ler a orientação antes do reencode.

Consequências: a base antiga convertia e enviava ao S3 dentro da requisição e da transação (objetos órfãos em rollback); aqui a requisição só grava o original. Um pet aparece com "foto processando" por alguns segundos; o contrato de API precisa expor `status` da foto.

### ADR-F — Notificações

Status: aceita (segue D7).

Escolha: notificações Laravel `ShouldQueue` na fila `notifications`, com dois canais:
- `database`: tabela `notifications` (lista in-app, paginada; marcar como lida).
- `push`: canal próprio que chama a interface `PushSender`. Fase 1: `LogPushSender`, que grava um log estruturado com destino, título e `match_id`. Fase posterior: `ExpoPushSender` (HTTP para a API de push do Expo, com lote, recibos e remoção de token inválido).

`PUSH_DRIVER=log` escolhe a implementação no container de serviços. `user_notification_settings` decide os canais por tipo e por pessoa.

Idempotência: `NotifyMatchCandidateJob` só age se o match estiver `pending`; na mesma transação grava a notificação `database`, muda o match para `notified` e cria a `match_actions` (ator `system`). O push sai depois do commit, com chave de deduplicação `match:{id}:notified`. Entrega de push é "pelo menos uma vez"; a lista in-app é a fonte de verdade.

Consequência: nenhuma chamada externa dentro de requisição HTTP (a base antiga chamava o OneSignal de forma síncrona).

### ADR-G — Stack mobile

Status: aceita (segue D11).

| Opção | A favor | Contra | Evidência na base antiga |
|---|---|---|---|
| Expo + development build (EAS dev client) | Reaproveita stack, camadas e guia; config plugins para mapas, localização, câmera e notificações; SDK fixo, sem depender da versão do Expo Go | Exige gerar o dev client uma vez por mudança nativa | Todas as funções rodaram no SDK 55 sem ejetar |
| Expo Go | Zero build | Trava o SDK na versão do Expo Go da loja; sem módulos nativos fora do pacote; push remoto não funciona no Expo Go para Android desde o SDK 53 | `docs/sdk54-downgrade.md` planejava rebaixar para o SDK 54 por atraso do Expo Go |
| React Native puro (bare) | Controle nativo total | Manter `ios/` e `android/` à mão; nenhuma necessidade nativa justifica | Nenhum módulo nativo próprio na base |
| Flutter | Bom desempenho e UI consistente | Reescrita total; perde o guia, as camadas, `mapApiErrors`, o pipeline de fotos; equipe e base são TypeScript | 0 linhas de Dart |

Escolha: Expo com development build, as bibliotecas de D11, TypeScript strict. Navegação (Expo Router), token no `expo-secure-store`, upload multipart, localização (`expo-location`) e mapa (`react-native-maps`) atendem o founder.

Consequências: `app.config.ts` precisa das strings de permissão (localização, câmera, fotos, notificações), chave do Google Maps para Android e `eas.json` (lacunas da base antiga). As correções obrigatórias de D11 (logout só em 401, erro nunca vira lista vazia, aviso de região padrão, banner offline, nunca dados falsos) são critérios de aceite das issues mobile.

### ADR-H — Privacidade

Status: aceita, com dois reforços sobre D10 (V3).

1. Local público aproximado. O deslocamento de ~150 m precisa ser **determinístico**: calculado uma vez na gravação (coluna `public_location geography(Point,4326)` com GiST, ou HMAC de `report_id` + segredo). Um deslocamento aleatório a cada leitura deixa qualquer pessoa tirar a média de várias leituras e achar o ponto real.
2. Distância para terceiros. `ST_Distance` mostrada a quem não é dono deve partir de `public_location` e ser arredondada (ex.: 100 m). Distância exata a partir do ponto real permite trilateração (três consultas de lugares diferentes revelam a casa). O ponto exato só vale para o dono e para o matching.
3. Fotos sem EXIF/GPS (reencode em ADR-E). Nenhum dado de contato em resources públicos (D10).
4. Logs: nunca gravar token, senha, código de recuperação nem coordenada exata em log. O `LogPushSender` grava `user_id`, não o token do dispositivo.

Consequência: o modelo de dados ganha `public_location` (ou a regra do HMAC) e o contrato da API precisa declarar qual ponto cada resource expõe. Isso é decisão de privacidade; o founder pediu para parar nesses casos, então fica marcado para ratificação.

### ADR-I — Observabilidade mínima

Status: aceita.

| Sinal | Como |
|---|---|
| Logs estruturados | `LOG_CHANNEL=stderr` com `Monolog\Formatter\JsonFormatter`; nginx em JSON (`log_format api_json`) |
| Correlação | nginx reaproveita o `X-Request-Id` do cliente ou gera um, repassa ao PHP e devolve na resposta; um middleware faz `Context::add('request_id', ...)`, e o `Context` do Laravel viaja junto com os jobs enfileirados |
| Matching | Tabela `matching_runs` (report_id, version, started_at, finished_at, candidates, created, updated, error) |
| Falhas de fila | `failed_jobs` + `queue:failed`; `queue:monitor` opcional no scheduler |
| Saúde | `GET /up` (rota padrão do Laravel 12) para a API; `/nginx-health` para o nginx; `cgi-fcgi` em `/fpm-ping` para o php-fpm |

Fora da fase 1: métricas Prometheus, tracing, Sentry.

---

## 4. Sequências

### 4.1 Criar registro de perdido → matching → notificação

```mermaid
sequenceDiagram
  autonumber
  actor Dono
  participant App as App mobile
  participant N as nginx
  participant A as api (Laravel)
  participant DB as Postgres/PostGIS
  participant Q as Redis (filas)
  participant WM as worker-matching
  participant W as worker

  Dono->>App: Reportar perdido (pet, local, data/hora, contexto)
  App->>N: POST /api/v1/reports (Bearer, Idempotency-Key)
  N->>A: FastCGI + X-Request-Id
  A->>A: FormRequest + Policy (pet é do usuário)
  A->>DB: BEGIN; INSERT pet_reports(status=lost, location, public_location); INSERT report_characteristics (cópia do pet); COMMIT
  A-->>Q: afterCommit: MatchReportJob(report_id, version) em "matching"
  A-->>App: 201 + resource (status lost)
  Q->>WM: pop MatchReportJob
  WM->>DB: INSERT matching_runs(started_at)
  WM->>DB: candidatos: mesma espécie, found/sighting abertos, ST_DWithin(raio), janela de tempo
  WM->>WM: score + score_breakdown + explanation (heurística v1)
  loop cada candidato com score >= threshold (máx. 20)
    WM->>DB: INSERT matches ON CONFLICT DO UPDATE WHERE status in (pending, notified) RETURNING inserted
    WM->>DB: se inserido: INSERT match_actions(system, null→pending)
    WM-->>Q: afterCommit: NotifyMatchCandidateJob(match_id) em "notifications"
  end
  WM->>DB: UPDATE matching_runs(finished_at, candidates, created, updated)
  Q->>W: pop NotifyMatchCandidateJob
  W->>DB: BEGIN; match ainda pending? INSERT notifications; UPDATE matches→notified; INSERT match_actions; COMMIT
  W->>W: PushSender (LogPushSender na fase 1)
  App->>N: GET /api/v1/notifications (ao abrir ou em polling)
```

Falha em qualquer passo do worker: retry com backoff; esgotadas as tentativas, `failed()` grava `matching_runs.error` e a linha vai para `failed_jobs`. O `ReprocessPendingMatchesJob` horário reenfileira rodadas que falharam.

### 4.2 Confirmar uma correspondência

```mermaid
sequenceDiagram
  autonumber
  actor Dono
  participant App as App mobile
  participant A as api (Laravel)
  participant DB as Postgres
  participant Q as Redis
  participant W as worker

  Dono->>App: Confirmar match
  App->>A: POST /api/v1/matches/{id}/confirm
  A->>A: Policy: só o dono do registro lost
  A->>DB: BEGIN
  A->>DB: SELECT pet_reports ... WHERE id IN (lost, candidato) ORDER BY id FOR UPDATE
  A->>DB: SELECT matches WHERE id = :id FOR UPDATE
  alt match não está pending/notified, ou algum registro já fechado
    A->>DB: ROLLBACK
    A-->>App: 409 { code: "match.invalid_transition" } (ou 200 se já confirmed pelo mesmo dono)
  else transição válida
    A->>DB: UPDATE matches→confirmed; INSERT match_actions(user)
    A->>DB: UPDATE lost→resolved (resolution=via_match); UPDATE candidato→resolved
    A->>DB: UPDATE outros matches abertos dos dois registros→dismissed; INSERT match_actions(system, reason=superseded)
    A->>DB: COMMIT
    A-->>Q: afterCommit: notificar quem registrou o candidato
    A-->>App: 200 + match confirmado
  end
  Q->>W: pop notificação → database + PushSender
```

O bloqueio em ordem crescente de `id` evita deadlock quando duas confirmações concorrentes tocam os mesmos registros. Nada é apagado (D3).

---

## 5. Divergências em relação a D1–D12

| # | Decisão | O que D diz | O que proponho | Por quê | Muda o produto? |
|---|---|---|---|---|---|
| V1 | D6 | `MatchReportJob` com `ShouldBeUnique` | `ShouldBeUniqueUntilProcessing` + `WithoutOverlapping(report_id)`; `ON CONFLICT ... WHERE status in (pending, notified)` | Com `ShouldBeUnique`, o lock vale até o fim do job: uma edição feita durante a execução tem o dispatch descartado e o resultado fica velho. A cláusula `WHERE` impede ressuscitar um par descartado | Não |
| V2 | D8 | HEIC aceito no servidor | Servidor aceita jpeg/png/webp; o app converte HEIC→JPEG; HEIC no servidor só com `INSTALL_IMAGICK=true` | `gd` não decodifica HEIC; aceitar e falhar no job seria pior | Não (o app já converte) |
| V3 | D10 | "~150 m jitter" | Deslocamento determinístico gravado (`public_location`) e distância para terceiros calculada a partir dele e arredondada | Jitter aleatório se desfaz com média; distância exata permite trilateração | Sim, privacidade: **pede ratificação** |
| V4 | D3 | Confirmar dispensa os outros matches do registro lost | Dispensa também os matches abertos do registro candidato | O candidato vira `resolved` (D2); seus outros pares não fazem mais sentido | Não |
| V5 | D7 | `queue:work` por fila "no contêiner worker" | Dois serviços: `worker-matching` e `worker` (notifications, default) | Isolamento de carga; escala independente | Não |

---

## 6. Arquivos Docker

### 6.1 `docker/php/Dockerfile`

- Base `php:8.4-fpm-alpine`; estágios `composer_bin`, `base`, `dev`, `vendor`, `prod`.
- Extensões: `pdo_pgsql`, `pgsql`, `redis` (PECL 6.2.0, fixada), `gd` (jpeg, webp, freetype), `intl`, `pcntl` (sinais e timeout do `queue:work`), `opcache`, `exif`, `zip`, `bcmath`; `imagick` opcional por build arg. `mbstring`, `pdo`, `fileinfo`, `curl`, `sodium` já vêm na imagem oficial.
- Usuário `app` (UID/GID por build arg `HOST_UID`/`HOST_GID`, padrão 1000); php-fpm escuta em 9000, então o master roda sem root.
- `dev`: `php.ini-development`, composer, opcache revalidando; código vem do bind mount `./backend`.
- `prod`: `php.ini-production`, opcache sem checar timestamps, código e `vendor` embutidos, código pertencente a root e só `storage/` e `bootstrap/cache/` graváveis. `entrypoint.sh` só roda `php artisan optimize` se `APP_OPTIMIZE_ON_BOOT=true`; nunca migration.
- Healthcheck fica no compose, não no Dockerfile, porque a mesma imagem roda api, workers e scheduler.

### 6.2 `compose.yaml`

- Fragmentos `x-php-build`, `x-app-env` (todas as variáveis da aplicação, uma vez só) e `x-php-service`.
- `depends_on` com `condition: service_healthy` em Postgres e Redis; nginx espera o `api` saudável.
- Volumes nomeados `pg_data`, `redis_data`, `app_storage`, `minio_data`; redes `edge` e `data` (`internal: true`), definidas pelo projeto, nada `external`.
- Profile `tools`: `migrate` e `composer`. Profile `s3`: `minio` e `minio-init`.
- `compose.yaml` é a stack de **desenvolvimento** (target `dev` + bind mount). A stack de produção (target `prod`, sem bind mount, TLS na frente) é uma issue própria; ver Riscos.

### 6.3 Imagens e arquiteturas (lidas no registro em 2026-12-08, sem baixar nem iniciar nada)

| Imagem | arm64 | Observação |
|---|---|---|
| `postgis/postgis:17-3.5-alpine` | **Não** (só amd64) | Por isso `platform: linux/amd64` explícito; no Mac Apple Silicon roda emulada. Nativo: `POSTGIS_IMAGE=imresamu/postgis:17-3.5-alpine`, `POSTGIS_PLATFORM=linux/arm64` (multi-arch, mantida por um mantenedor do docker-postgis) |
| `php:8.4-fpm-alpine`, `redis:7.4-alpine`, `nginxinc/nginx-unprivileged:1.28-alpine`, `composer:2` | Sim | Multi-arch oficiais |
| `minio/minio` | — | Repositório no Docker Hub responde "denied"; Quay sem manifesto. MinIO community foi arquivado e só publica código-fonte |
| `cgr.dev/chainguard/minio`, `minio-client` | Sim | Distroless, usuário 65532, entrypoint `/usr/bin/minio` e `/usr/bin/mc`; sem shell, por isso `minio` não tem healthcheck e `minio-init` usa `MC_HOST_local` + `restart: on-failure:10` |

PG 17 em vez de 18: a imagem do PG 18 mudou o layout de `PGDATA` (`/var/lib/postgresql/18/docker`), e a base antiga usava 16; 17 + PostGIS 3.5 é a combinação estável mais recente com a qual temos referência.

### 6.4 Variáveis de ambiente que o compose lê

Todas têm padrão, então o compose valida sem `.env`. O `backend/.env.example` será criado pelo worker do backend com os mesmos nomes. Variáveis do contêiner têm precedência sobre o `backend/.env`.

| Variável | Padrão | Uso |
|---|---|---|
| `APP_NAME`, `APP_ENV`, `APP_DEBUG`, `APP_URL`, `APP_LOCALE` | `mobile-app`, `local`, `true`, `http://localhost:8080`, `pt_BR` | Laravel |
| `APP_KEY` | vazio | **Obrigatória**; sem ela o Laravel recusa requisições |
| `APP_OPTIMIZE_ON_BOOT` | `false` | `php artisan optimize` no boot (só target prod) |
| `LOG_CHANNEL`, `LOG_LEVEL`, `LOG_STDERR_FORMATTER` | `stderr`, `debug`, `Monolog\Formatter\JsonFormatter` | Logs estruturados |
| `DB_DATABASE`, `DB_USERNAME`, `DB_PASSWORD` | `mobileapp` (os três) | Postgres e app |
| `REDIS_PASSWORD` | `mobileapp-redis` | Redis (`requirepass`) e app |
| `REDIS_QUEUE_RETRY_AFTER` | `180` | Maior que o maior `--timeout` |
| `MAIL_MAILER` | `log` | Código de recuperação vai para o log no dev |
| `PHOTOS_DISK` | `local` | `local` ou `s3` |
| `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` | `mobileapp`, `mobileapp-secret` | S3/MinIO; também usuário e senha root do MinIO |
| `AWS_DEFAULT_REGION`, `AWS_BUCKET`, `AWS_ENDPOINT`, `AWS_URL`, `AWS_USE_PATH_STYLE_ENDPOINT` | `us-east-1`, `mobileapp-photos`, `http://minio:9000`, vazio, `true` | S3/MinIO |
| `SANCTUM_EXPIRATION` | `86400` | Minutos (60 dias) |
| `SCHEDULE_TIMEZONE` | `America/Sao_Paulo` | Eventos do scheduler |
| `MATCHING_RADIUS_KM`, `MATCHING_WINDOW_DAYS`, `MATCHING_THRESHOLD`, `MATCHING_MAX_OPEN_PER_REPORT` | `10`, `30`, `45`, `20` | `config/matching.php` (D6) |
| `PUSH_DRIVER` | `log` | `PushSender` |
| `PHP_TARGET`, `PHP_IMAGE`, `HOST_UID`, `HOST_GID`, `INSTALL_IMAGICK` | `dev`, `mobile-app/php`, `1000`, `1000`, `false` | Build da imagem PHP |
| `MATCHING_WORKERS`, `DEFAULT_WORKERS` | `1`, `1` | Réplicas dos workers |
| `APP_BIND`, `APP_PORT` | `0.0.0.0`, `8080` | Porta do nginx (0.0.0.0 para o celular na mesma rede) |
| `POSTGIS_IMAGE`, `POSTGIS_PLATFORM` | `postgis/postgis:17-3.5-alpine`, `linux/amd64` | Troca para imagem arm64 nativa |
| `MINIO_IMAGE`, `MINIO_CLIENT_IMAGE`, `MINIO_BIND`, `MINIO_PORT`, `MINIO_CONSOLE_PORT` | Chainguard `latest`, `127.0.0.1`, `9000`, `9001` | Profile `s3` |

### 6.5 Primeira execução (quando o founder autorizar; um agente executa)

1. Gerar o código do backend em `./backend` (issue da fundação).
2. `docker compose --profile tools run --rm composer install`.
3. Gerar `APP_KEY` (`docker compose run --rm api php artisan key:generate --show`) e gravar no `.env` da raiz.
4. `docker compose --profile tools run --rm migrate`.
5. `docker compose up -d`; conferir `GET http://localhost:8080/up`.
6. Testes: `docker compose run --rm -e DB_DATABASE=mobileapp_test api php artisan test`.

---

## 7. Validação estática

Executado em 2026-12-08, na raiz `/Volumes/trabalho/projetos/mobile-app`, com Docker Compose v2.40.2-desktop.1, host darwin arm64. Nenhum contêiner, build ou serviço foi iniciado.

| Comando | Resultado |
|---|---|
| `docker compose -f compose.yaml config -q` | exit 0, sem avisos |
| `docker compose -f compose.yaml --profile s3 --profile tools config -q` | exit 0, sem avisos |
| `docker compose -f compose.yaml config --services` | `redis`, `postgres`, `worker`, `worker-matching`, `api`, `nginx`, `scheduler` (profiles fora, como esperado) |
| `sh -n docker/php/entrypoint.sh` | ok |
| `docker manifest inspect <imagem>` / `docker buildx imagetools inspect` | Leitura de registro apenas; resultados na tabela 6.3 |

A primeira versão usava `${REDIS_PASSWORD:+...}` e o compose avisava "REDIS_PASSWORD variable is not set". Troquei por senha sempre ligada com padrão; as duas validações passaram sem avisos.

## 8. O que não verificamos

- **Build da imagem PHP**: proibido rodar `docker build` nesta etapa. Não verificado: instalação das extensões, `pecl install redis-6.2.0` e `imagick-3.8.0` no PHP 8.4 Alpine, nomes dos pacotes `imagemagick-heic`/`-jpeg`/`-webp`, `composer dump-autoload` com scripts no estágio `vendor`.
- **nginx**: sem `nginx -t` (não há nginx no host e não podemos iniciar contêiner). `set` + `fastcgi_pass $php_upstream` com `resolver 127.0.0.11` é padrão conhecido, mas não testado aqui.
- **php-fpm**: `access.suppress_path` e o healthcheck `cgi-fcgi` não foram executados.
- **Init do Postgres**: o SQL não rodou; `\connect` e `CREATE DATABASE` fora de transação dependem do `psql` do entrypoint oficial.
- **Volumes**: dono do volume `minio_data` com o usuário 65532 do Chainguard; se `/data` não existir na imagem, o volume nasce como root e o MinIO não grava (correção: montar num diretório do usuário `nonroot` ou rodar `minio-init` como root).
- **Laravel**: não há `php`, `psql` nem `redis-server` neste host (D12). Comportamento de `REDIS_PASSWORD`, `LOG_STDERR_FORMATTER`, `Context` em jobs, `ShouldBeUniqueUntilProcessing` e `ON CONFLICT ... RETURNING (xmax = 0)`: tudo vem de conhecimento das versões, nada executado.
- **Mobile**: afirmação sobre push no Expo Go para Android (SDK 53+) vem de conhecimento prévio e deve ser relida na documentação do Expo quando o app for construído.

## 9. Riscos e lacunas

| # | Risco / lacuna | Impacto | Mitigação |
|---|---|---|---|
| R1 | PostGIS oficial sem arm64 | Banco emulado no Mac, mais lento nos testes | `POSTGIS_IMAGE`/`POSTGIS_PLATFORM` para a imagem multi-arch |
| R2 | MinIO community arquivado; última versão livre tem CVE conhecida | Profile `s3` dependente de rebuild de terceiros | Chainguard com digest fixado antes de uso compartilhado; alternativas SeaweedFS/RustFS; o padrão continua `local` |
| R3 | URL assinada do S3 inclui o host: `http://minio:9000` não abre no celular, e trocar o host invalida a assinatura | Fotos quebradas com `PHOTOS_DISK=s3` em dev | Endpoint com host alcançável pelos dois lados, ou servir fotos pela API; decidir na issue de storage S3 |
| R4 | Trilateração e média de jitter revelam a casa do dono | Privacidade | V3 (ratificação) |
| R5 | `compose.yaml` é só dev; não existe stack de produção | Deploy indefinido | Issue: `compose.prod.yaml` (target `prod`, sem bind mount, TLS, segredos fora do arquivo) |
| R6 | `APP_KEY` vazio por padrão | Stack sobe e responde 500 | Passo 3 da primeira execução; checar na issue da fundação |
| R7 | Postgres local usa superusuário para a app | Privilégio excessivo | Em produção: papel próprio sem superuser; `postgis` criado no provisionamento |
| R8 | Redis cheio com `noeviction` | Dispatch falha com erro | `queue:monitor`, limite de memória dimensionado |
| R9 | Um único scheduler | Se parar, lembretes param | `restart: unless-stopped`; `onOneServer()` permite redundância futura |
| R10 | API publicada em `0.0.0.0:8080` | Qualquer máquina da rede local alcança a API de dev | `APP_BIND=127.0.0.1` quando não houver teste em aparelho físico |
| R11 | Magellan vs SQL puro ainda aberto | Retrabalho se a troca vier tarde | Decidir na primeira issue do backend, com leitura ao vivo da versão |

Fontes externas consultadas em 2026-12-08 sobre o fim das imagens MinIO: [Docker — MinIO End of Life](https://www.docker.com/blog/minio-end-of-life-how-to-stay-patched-and-audit-ready-with-docker-els/), [DEV — MinIO CE in 2026](https://dev.to/rosgluk/minio-ce-in-2026-retired-upstream-source-only-and-what-to-use-1k02), [Chainguard — MinIO containers](https://www.chainguard.dev/unchained/secure-and-free-minio-chainguard-containers), [madewithlove — thanks for all the buckets](https://madewithlove.com/blog/thanks-for-all-the-buckets/).

## 10. Pacote completo (exigido para planos)

| Parte | Entrega | Situação |
|---|---|---|
| Enforcement | Healthchecks + `service_healthy`; `noeviction`; `retry_after` > `timeout`; constraint única de par e `ON CONFLICT ... WHERE`; testes PHPUnit contra PostGIS real | Arquivos Docker escritos; testes nas issues do backend |
| Pacote ACE | Não se aplica: projeto de avaliação, sem skill nova do FlowForge | — |
| Migração de dados existentes | Não se aplica: projeto novo, sem dados; a base antiga é só referência | — |
| Prova no estado real | Subir a stack e rodar os testes contra PostGIS real quando o founder autorizar Docker; até lá, tudo marcado NÃO VERIFICADO (seção 8) | Pendente de autorização |
