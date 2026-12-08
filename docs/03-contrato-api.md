# 03 — Contrato da API (v1)

Status: PROPOSTA para ratificação do plano (2026-12-08). Autor: especialista de contrato de API.
Fontes vinculantes: `docs/palavras-do-founder.md` (texto do founder) e `docs/decisoes-provisorias.md` (D1–D12).
Referências somente leitura: `docs/referencias/empet-backend-recon.md`, `docs/referencias/empet-mobile-recon.md`.

Este contrato é o "parafuso" entre o backend Laravel 12 e o app Expo. O backend implementa exatamente estes formatos; o app tipa exatamente estes formatos. Qualquer mudança passa por aqui primeiro.

## Mapa dos arquivos (Rule #24: cada arquivo < 700 linhas)

| Arquivo | Conteúdo |
|---|---|
| `03-contrato-api.md` (este) | Convenções, envelopes, erros, paginação, idempotência, limites, geografia, datas, jobs, divergências, perguntas abertas |
| `03a-contrato-api-conta.md` | Auth, perfil e exclusão de conta, dispositivos, catálogos, notificações, preferências de notificação |
| `03b-contrato-api-pets-registros.md` | Pets, fotos, registros (`reports`): criação, leitura pública/dono, edição, transições, listas próximas e mapa |
| `03c-contrato-api-avistamentos-matches.md` | Avistamentos de um registro perdido ("vi esse pet") e correspondências (`matches`) |
| `03d-contrato-api-recursos.md` | Formatos dos recursos (interfaces estilo TypeScript) |
| `03e-contrato-api-testes.md` | Testes de contrato (Feature) por endpoint, para virar critério de aceite |

Total: 49 endpoints (21 em 03a, 21 em 03b, 7 em 03c).

---

## 1. Convenções

### 1.1 Base, transporte e versão
- Base: `/api/v1`. Só HTTPS fora do ambiente local.
- Toda resposta é `application/json; charset=utf-8`, inclusive erros 404/405/500 (o handler de exceções força JSON em `api/*`, mesmo sem `Accept`).
- O app envia `Accept: application/json` sempre.
- Versão no caminho. Evolução da v1 é **só aditiva**: campo novo pode aparecer; campo existente não muda de tipo nem de significado, e não some. Uma quebra exige `/api/v2` com período de convivência (mínimo 90 dias, cabeçalhos `Deprecation` e `Sunset` na v1).
- O app deve ignorar campos desconhecidos e tratar valores de enum desconhecidos como "outro" (o backend pode adicionar valores em enums de saída; nunca remove).

### 1.2 Autenticação (D4)
- `Authorization: Bearer <token>` — token pessoal do Sanctum, um por dispositivo (`deviceName`).
- Sem cookie, sem sessão, sem CSRF. `statefulApi()` desligado.
- Rotas públicas (sem token): `POST /auth/register`, `POST /auth/login`, `POST /auth/forgot-password`, `POST /auth/verify-reset-code`, `POST /auth/reset-password`, `GET /catalogs`, `GET /breeds`, `GET /characteristics`. **Todo o resto exige token**, inclusive mapa e lista próximos (decisão: dificulta raspagem dos registros e coerente com D10).
- Token expira em 60 dias (`expiresAt` volta no login). Expirado → 401 `auth.token_expired`; ausente/inválido/revogado → 401 `auth.unauthenticated`. O app só faz logout local num 401 (D11).

### 1.3 Nomes de campos
- **Corpo JSON (entrada e saída): camelCase.** Ex.: `occurredAt`, `characteristicIds`, `radiusKm`.
- **Query string: snake_case**, como em D9 (`per_page`, `radius_km`, `occurred_from`). Motivo: convenção de URL e o que o app antigo já monta.
- As chaves de `errors` no 422 são **exatamente o nome do campo enviado** (camelCase no corpo, snake_case na query, notação de ponto para aninhados: `location.latitude`, `photos.2`). O `mapApiErrors` do app mapeia direto no campo do formulário.
- Valores de enum: snake_case minúsculo (`lost`, `found_by_owner`, `match_found`).
- IDs: **strings opacas** (ULID proposto, ex. `01JF3Q8Z5K...`). O app nunca faz conta com ID. ULID evita enumeração de registros e de usuários. *Reconciliar com 02.*

### 1.4 Envelopes
Recurso único:
```json
{ "data": { "id": "01JF...", "...": "..." } }
```
Lista paginada (`Paginated<T>`, meta em camelCase — difere do app antigo, que lia snake_case):
```json
{
  "data": [ { "...": "..." } ],
  "meta": { "currentPage": 2, "perPage": 15, "lastPage": 7, "total": 98, "from": 16, "to": 30 },
  "links": { "first": "…?page=1", "prev": "…?page=1", "next": "…?page=3", "last": "…?page=7" }
}
```
- Implementação: uma `ResourceCollection` base que sobrescreve `paginationInformation()` para emitir camelCase. Os `links` preservam a query original (filtros incluídos).
- Lista não paginada (catálogos, mapa): `{ "data": [...], "meta": {...opcional} }`.
- Criação: `201 Created` + cabeçalho `Location` + `{ data }`.
- Ação sem corpo de retorno útil: `204 No Content`.
- Ação de estado (`/cancel`, `/resolve`, `/confirm`, …): `200` com o recurso atualizado.
- Ações de transição usam `POST /recurso/{id}/<verbo>`. Edição de campos usa `PATCH` parcial. Não há `PUT` de substituição total, exceto reordenação de fotos.

### 1.5 Formato de erro (`ApiError`)
```json
{
  "message": "Os dados enviados são inválidos.",
  "code": "validation.failed",
  "errors": { "location.latitude": ["A latitude deve estar entre -90 e 90."] }
}
```
- `message`: texto pt-BR pronto para toast.
- `code`: string estável; o app decide comportamento **pelo `code`**, nunca pelo texto.
- `errors`: só em `validation.failed` (e em `auth.invalid_credentials`, que devolve `errors.email`).
- Opcional `meta` em códigos específicos (ex.: `report.already_open_for_pet` traz `meta.reportId`; `rate_limited` traz `meta.retryAfter`).
- Em produção nunca há `exception`, `file`, `trace` nem SQL no corpo.

### 1.6 Catálogo de códigos de erro

| HTTP | `code` | Quando |
|---|---|---|
| 400 | `request.malformed` | JSON inválido, multipart corrompido |
| 401 | `auth.unauthenticated` | Sem token, token inválido ou revogado, usuário excluído |
| 401 | `auth.token_expired` | Token Sanctum vencido (`expires_at` no passado) |
| 403 | `forbidden` | Policy nega (recurso de outra pessoa que existe e é visível) |
| 403 | `match.not_owner` | Ação ou leitura de match por quem não é dono do registro perdido (nem dono do candidato com match confirmado) |
| 404 | `not_found` | Recurso inexistente, excluído, ou invisível para quem pede (ex.: registro cancelado de outra pessoa) |
| 405 | `method_not_allowed` | Método errado |
| 409 | `report.invalid_transition` | Transição de estado não permitida pela máquina de D2 |
| 409 | `report.not_editable` | `PATCH` em registro `resolved`/`cancelled` |
| 409 | `report.already_open_for_pet` | Já existe registro `lost` aberto para o pet (`meta.reportId`) |
| 409 | `report.not_accepting_sightings` | Avistamento em registro que não está `lost` |
| 409 | `report.photos_managed_by_pet` | Gestão de fotos em registro `lost` (as fotos são as do pet) |
| 409 | `pet.has_open_report` | Excluir pet com registro `lost` aberto |
| 409 | `match.invalid_transition` | Confirmar/descartar match já `confirmed`/`dismissed` |
| 409 | `match.candidate_closed` | Confirmar match cujo registro candidato já foi resolvido/cancelado |
| 409 | `idempotency.in_progress` | Mesma `Idempotency-Key` ainda em processamento |
| 413 | `request.too_large` | Corpo acima do limite do servidor (antes da validação) |
| 422 | `validation.failed` | Falha de validação (com `errors`) |
| 422 | `auth.invalid_credentials` | Login com e-mail/senha errados (422, **não** 401, para o interceptor do app não confundir com sessão perdida) |
| 422 | `auth.current_password_invalid` | Troca de senha / exclusão de conta com senha atual errada |
| 422 | `auth.reset_code_invalid` | Código de recuperação errado (conta tentativa) |
| 422 | `auth.reset_code_expired` | Código vencido (15 min) ou tentativas esgotadas (5) — pedir novo |
| 422 | `auth.reset_token_invalid` | `resetToken` errado, usado ou vencido |
| 422 | `photo.limit_reached` | Passaria de 5 fotos no pet/registro |
| 422 | `sighting.own_report` | Dono tentando registrar avistamento no próprio registro |
| 422 | `idempotency.key_reused` | Mesma `Idempotency-Key` com corpo diferente |
| 429 | `rate_limited` | Limite de taxa (com `Retry-After` e `meta.retryAfter` em segundos) |
| 500 | `server.error` | Erro inesperado (registrado no log com `requestId`) |
| 503 | `server.unavailable` | Manutenção / dependência fora (DB, Redis) |

- Todo erro traz o cabeçalho `X-Request-Id` (também em sucesso), para correlacionar com o log.
- Regra de privacidade: quando a simples existência do recurso não deve vazar, a resposta é 404 e não 403 (registro cancelado alheio, avistamento alheio, pet alheio). `match.not_owner` é 403 porque o ID do match só chega por notificação/listagem do próprio usuário.

### 1.7 Paginação e ordenação
- `page` ≥ 1 (padrão 1); `per_page` inteiro 1..50 (padrão 15). Fora da faixa → 422 `validation.failed` em `per_page` (não é "grampeado" em silêncio).
- `sort`: lista branca **por endpoint**; prefixo `-` = decrescente. Valor fora da lista → 422 em `sort`. Nunca vira nome de coluna sem passar pela lista (corrige o SQL error do projeto antigo).
- Desempate sempre por `id` para paginação estável.
- `page` além da última → 200 com `data: []` (não é erro).

### 1.8 Idempotência (D9)
- Cabeçalho opcional `Idempotency-Key` (UUID v4 ou ULID, 16–64 caracteres) em: `POST /reports`, `POST /reports/{report}/sightings`, `POST /pets`.
- Escopo: (usuário, rota, chave), guardado 24 h no Redis com o hash do corpo (campos + hash dos arquivos).
- Mesma chave + mesmo corpo → devolve a resposta original (mesmo status e corpo) com `Idempotent-Replayed: true`. Nenhum job é despachado de novo.
- Mesma chave + corpo diferente → 422 `idempotency.key_reused`.
- Chave em processamento (requisição concorrente) → 409 `idempotency.in_progress`; o app tenta de novo após 1–2 s.
- Erros 4xx não são memorizados (o usuário corrige e reenvia com a mesma chave); 5xx também não.
- O app gera a chave quando o usuário toca "Publicar" e a reutiliza em toda nova tentativa daquele envio.

### 1.9 Limites de taxa (D4 + propostos)

| Limitador | Limite | Chave |
|---|---|---|
| `login` | 10/min | e-mail + IP |
| `register` | 5/min | IP |
| `forgot-password` | 3 / 15 min | e-mail (e 20/h por IP) |
| `verify-reset-code` | 10 / 15 min | e-mail (além das 5 tentativas por código) |
| `reset-password` | 5 / 15 min | e-mail |
| `api` (padrão autenticado) | 120/min | usuário |
| `geo-read` (lista próxima, mapa) | 60/min | usuário |
| `report-create` | 10/h | usuário |
| `sighting-create` | 20/h | usuário |
| `photo-upload` | 30/h | usuário |

- Cabeçalhos `X-RateLimit-Limit` e `X-RateLimit-Remaining` em toda resposta limitada; `Retry-After` no 429.
- Os limites são valores provisórios em `config/ratelimits.php` (ou `AppServiceProvider`), não números soltos nas rotas.

### 1.10 Localização (D5)
- Entrada e saída: `GeoPoint = { "latitude": number, "longitude": number }`.
- Validação: `latitude` numérica em [-90, 90]; `longitude` numérica em [-180, 180]; até 7 casas decimais (excedente é arredondado); `(0, 0)` é recusado (`validation.failed`, "localização inválida") porque é o valor de GPS não resolvido.
- Query string do mapa/lista: `lat`, `lng` (mesmas faixas), `radius_km` (decimal 0,5..50, padrão 10), ou `bbox=minLng,minLat,maxLng,maxLat`.
- Persistência: `geography(Point,4326)` (`ST_MakePoint(lng, lat)` — atenção à ordem), nunca lat/lng soltos.
- **Localização pública (D10).** Cada registro tem um segundo ponto, `public_location`, calculado **uma vez na gravação** (deslocamento aleatório de até ~150 m, determinístico por versão da localização) e indexado com GiST. Leituras públicas, filtro de raio, ordenação por distância e `distanceKm` usam **sempre** o ponto público. Gerar o ruído por requisição permitiria tirar a média de várias leituras e achar o ponto exato. *Reconciliar com 02: coluna `public_location`.*
- `distanceKm` sai arredondado para 0,1 km e nunca menor que 0,1.
- Saída pública inclui `precisionMeters: 150` para o app desenhar um círculo em vez de um alfinete preciso.

### 1.11 Datas e horas
- Saída: ISO-8601 em UTC com offset explícito, sem micros: `2026-12-08T14:30:00+00:00` (`CarbonInterface::toIso8601String()`). Nunca o formato padrão do Laravel com microssegundos.
- Entrada: ISO-8601 com offset obrigatório (`2026-12-08T11:30:00-03:00` ou `...Z`). Sem offset → 422. O backend converte para UTC.
- Datas sem hora (`birthDate`): `YYYY-MM-DD`.
- `occurredAt` não pode estar no futuro (tolerância de 5 min de relógio) nem antes de 365 dias atrás.
- O app exibe no fuso do aparelho em pt-BR.

### 1.12 Idioma
- Mensagens sempre em pt-BR (`APP_LOCALE=pt_BR`). `Accept-Language` é ignorado na v1. Rótulos de enum vêm de `GET /catalogs` em pt-BR.

### 1.13 Uploads
- `multipart/form-data`. Campo de arquivos: `photos[]` (registro/pet) ou `photo` (avistamento).
- Por arquivo: até 8 MB, `jpeg|png|webp|heic|heif` (validado por conteúdo, não só extensão). Até 5 fotos por pet ou registro (D8). O app ainda comprime para ~2 MB/1600 px antes de enviar (recon mobile).
- Em multipart, campos aninhados seguem a notação do Laravel: `location[latitude]`, `characteristicIds[]`, `colors[]`.
- A requisição só valida e grava o original num caminho temporário do disco `photos`. A foto nasce com `status: "processing"`, `url: null`. O `ProcessPhotoJob` gera JPEG 1600 px sem EXIF/GPS e miniatura 400 px e muda para `ready` (ou `failed`). Fotos temporárias órfãs (transação desfeita) são removidas pela limpeza diária (ver §2).
- URLs de foto: absolutas. Com disco `s3`, URL temporária assinada (validade 60 min); com disco `local`, URL pública do disco `public`.

---

## 2. Tabela de despacho de jobs

Nenhum trabalho pesado na requisição HTTP: a requisição valida, grava e despacha **depois do commit** (`afterCommit`). Matching, processamento de imagem e envio de notificação rodam no worker.

| Endpoint / gatilho | Job (fila) | Observação |
|---|---|---|
| `POST /reports` (qualquer tipo) | `MatchReportJob(reportId, version)` (`matching`) | `ShouldBeUnique` por registro; upsert no par; lock por par (D6) |
| `POST /reports` com `kind=lost` | `NotifyNearbyUsersJob(reportId)` (`notifications`) | Em lotes (`chunkById`); só usuários com alerta de proximidade ligado e `homeLocation` no raio deles |
| `PATCH /reports/{id}` mudando localização, `occurredAt` ou atributos | `MatchReportJob(reportId, version+1)` (`matching`) | Mudança só de `description`/`locationNote` não reprocessa |
| `POST /reports/{id}/refresh` | `MatchReportJob(reportId, version+1)` (`matching`) | "Ainda procurando": renova e reprocessa |
| `POST /reports/{id}/upgrade-to-found` | `MatchReportJob(reportId, version+1)` (`matching`) | Matches existentes são mantidos |
| `PATCH /pets/{id}` em pet com registro `lost` aberto (atributos) | `MatchReportJob(openReportId, version+1)` (`matching`) | Ressincroniza o snapshot do registro na mesma transação |
| `POST /reports`, `POST /pets` com fotos; `POST …/photos`; `POST …/sightings` com foto | `ProcessPhotoJob(photoId)` (`default`) | Um job por foto |
| `MatchReportJob` cria/atualiza matches | `MatchFoundNotification` (`notifications`) | Uma notificação por execução, para o dono do `lost`; marca `pending → notified` |
| `POST /matches/{id}/confirm` | `MatchConfirmedNotification` (`notifications`) | Para o dono do registro candidato |
| `POST /reports/{id}/sightings` | `SightingReportedNotification` (`notifications`) | Para o dono do registro `lost` |
| `DELETE /me` | `DeleteAccountJob(userId)` (`default`) | Encerra registros, descarta matches, remove fotos e anonimiza (ver 03a) |
| `POST /reports/{id}/cancel` / `resolve`, `confirm` | — (síncrono, transação curta) | Encerrar matches abertos é um `UPDATE` em lote + linhas em `match_actions` |
| Agendador (D7) | `RemindStaleLostReportsJob`, `ReprocessPendingMatchesJob`, `ExpireNotificationsJob`, `sanctum:prune-expired` | Agendador só enfileira |
| Agendador (proposto) | `PruneOrphanPhotosJob` diário 03:30 | Apaga temporários > 24 h sem linha no banco. **Adição a D7.** |

Regras de contrato para os jobs:
- Matching é **eventual**: `POST /reports` responde antes de existir qualquer match. O recurso do dono expõe `matching.status` (`queued|running|done|failed`) e `matching.lastRunAt` para o app mostrar "procurando correspondências".
- O app nunca recalcula score.
- Push usa `PushSender` (`LogPushSender` na fase 1, D7): o contrato do payload (03a §Notificações) já vale para quando o envio real chegar.

---

## 3. Divergências em relação a `decisoes-provisorias.md`

Registradas aqui conforme o próprio arquivo pede; nenhuma é aplicada em silêncio.

1. **D2 — `kind` além de `status`.** Quando o registro vira `resolved`/`cancelled`, o `status` perde se ele era perdido, encontrado ou avistamento. O contrato expõe `kind` (`lost|found|sighting`, mutável só por `upgrade-to-found`) e `status` (`lost|found|sighting|resolved|cancelled`). O banco precisa guardar o tipo. *Reconciliar com 02.*
2. **D2 — HTTP das transições.** D2 diz "409/422". O contrato fixa **409** `report.invalid_transition` (conflito com o estado atual), e 422 só para validação de campos.
3. **D3/D10 — Contato após o match.** D3 resolve os dois registros ao confirmar; D10 diz que o contato acontece "pelo app" depois da confirmação, mas a fase 1 não tem mensagem nem telefone. Sem canal, um tutor que reconhece o pet num registro `found` não consegue falar com quem está com ele. O contrato **não inventa** dado de contato; fica como pergunta aberta Q1, com proposta.
4. **D10 — ruído fixo e não por requisição.** D10 fala em "~150 m de jitter". O contrato exige que o ponto público seja **gravado** (coluna própria) e que distância e raio usem esse ponto, senão o ruído se anula por média.
5. **D7 — `PruneOrphanPhotosJob` e `DeleteAccountJob`.** Dois jobs a mais: limpeza de temporários de foto e exclusão de conta (exigida pela LGPD e pela App Store, regra 5.1.1(v)).
6. **D9 — query em snake_case, corpo em camelCase.** D9 diz "Resources are camelCase"; o contrato estende o camelCase às **entradas** JSON (para o 422 casar com os campos do formulário) e mantém a query string em snake_case.
7. **D4 — troca de senha.** D4 só fala do reset. O contrato define: trocar a senha revoga **os outros** tokens e mantém o atual.

---

## 4. Perguntas abertas (só as materiais)

- **Q1 (privacidade — precisa do founder).** Como tutor e quem achou o animal se falam antes de "confirmar"? Proposta: no registro `found`/`sighting`, um campo opcional `contactShare` (telefone ou texto livre, opt-in explícito de quem achou), mostrado **somente** ao dono de um registro `lost` que tenha match com aquele registro, e nunca na visão pública. Alternativa: chat no app (fase 2). Até decidir, o contrato da fase 1 não expõe contato e a confirmação continua resolvendo os dois registros (D3).
- **Q2.** Confirmar = "é o meu pet e já está comigo" (resolve tudo, D3) ou "é o meu pet" (resolve só depois)? O contrato segue D3; se Q1 escolher um passo de contato, talvez seja preciso um estado intermediário no match (mudança de modelo).
- **Q3.** Espécies da v1: `dog | cat` (como o antigo). Incluir `other` exige tratar raça e matching para "outros". Proposta: só `dog | cat` na v1. *Reconciliar com 02.*
- **Q4.** Registros `resolved` aparecem na lista/mapa públicos? Proposta: não aparecem em lista/mapa; continuam acessíveis por ID (link de notificação) com `status: resolved`. Registros `cancelled` dão 404 para quem não é dono.

## 5. Nomes assumidos (reconciliar com 02)

`docs/02-modelo-de-dados.md` não existia quando este contrato foi escrito. Nomes assumidos para o banco: `pet_reports.kind`, `pet_reports.status`, `pet_reports.location` e `pet_reports.public_location` (geography), `pet_reports.occurred_at`, `pet_reports.resolution`, `pet_reports.refreshed_at`, `pet_reports.matching_version`, `pets.breed_status` (`known|mixed|unknown`), `pets.colors` (array/jsonb de tokens), `pets.birth_date` + `pets.birth_date_estimated`, `matches.lost_report_id` + `matches.candidate_report_id`, `matches.score`, `matches.raw_score`, `matches.quality_multiplier`, `matches.score_breakdown` (jsonb), `matches.explanation`, `match_actions.reason`, `user_devices.personal_access_token_id`, IDs em ULID. Onde 02 escolher outro nome de coluna, o **campo da API não muda**; a Resource faz o mapeamento.
