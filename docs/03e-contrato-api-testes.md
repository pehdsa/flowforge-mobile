# 03e — Testes de contrato da API (Feature, PHPUnit)

Parte de `03-contrato-api.md`. Cada linha vira critério de aceite da issue que implementa o endpoint. Os testes rodam contra **PostgreSQL + PostGIS reais** (`DB_CONNECTION=pgsql`); nunca SQLite. Sem banco disponível, o resultado é declarado **NÃO VERIFICADO** com o motivo (D12). Filas em `Queue::fake()` nos testes de endpoint (afirmam o despacho), e jobs testados em classes próprias.

Convenções:
- `tests/Feature/Api/V1/<Área>/<Endpoint>Test.php`.
- Asserções de formato usam `assertExactJsonStructure` (ou um helper `assertResourceShape`) para o recurso **inteiro**, não só uma chave — é o que pega vazamento de campo.
- Cada erro afirma status **e** `code`.
- Fábricas com estados nomeados (`lost()`, `found()`, `sighting()`, `resolved()`, `cancelled()`).

## T0 — Transversais (um arquivo cada)

| ID | Teste |
|---|---|
| T0.1 | Rota autenticada sem token → 401 `auth.unauthenticated`; token revogado → 401 `auth.unauthenticated`; token vencido → 401 `auth.token_expired` |
| T0.2 | 404, 405 e 500 em `/api/v1/*` respondem JSON `ApiError` mesmo sem `Accept`; 500 sem `trace`/`file` com `APP_DEBUG=false` |
| T0.3 | 422 traz `code: validation.failed` e chaves de `errors` em camelCase/ponto (`location.latitude`, `photos.1`) |
| T0.4 | Paginação: `per_page=0` e `51` → 422; `per_page=50` → 200; `meta` em camelCase com as 6 chaves; `links.next` preserva filtros |
| T0.5 | `sort` fora da lista branca → 422 em `sort` (em cada endpoint com `sort`) |
| T0.6 | Datas de saída casam `/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\+00:00$/`; entrada sem offset → 422 |
| T0.7 | `GeoPoint` inválido: lat 91, lng −181, `(0,0)`, string → 422 |
| T0.8 | Rate limit: 11º login no minuto → 429 `rate_limited` com `Retry-After` |
| T0.9 | `X-Request-Id` presente em sucesso e erro |
| T0.10 | Nenhuma rota de negócio em `routes/web.php`; `statefulApi` desligado (teste lê a lista de rotas) |

## T1 — Auth e conta (1–10)

| ID | Endpoint | Teste |
|---|---|---|
| T1.1 | register | 201 com `AuthSession`; token funciona em `GET /me`; e-mail duplicado → 422 `errors.email`; senha fraca e confirmação diferente → 422 |
| T1.2 | register | e-mail de conta **excluída** pode ser reutilizado (unicidade ignora soft-deleted) |
| T1.3 | login | 200; credencial errada → 422 `auth.invalid_credentials` (não 401) com a mesma mensagem para e-mail inexistente |
| T1.4 | login | login no aparelho B **não** revoga o token do aparelho A; token tem nome `deviceName` e `expires_at` = +60 dias |
| T1.5 | logout | 204; token atual revogado; token de outro aparelho segue válido; device ligado ao token apagado |
| T1.6 | forgot-password | 202 com a mesma resposta para e-mail existente e inexistente; notificação enfileirada só no existente; código guardado como hash |
| T1.7 | verify-reset-code | código certo → `resetToken`; errado → `auth.reset_code_invalid` com `attemptsLeft` decrescendo; 6ª tentativa → `auth.reset_code_expired`; código de 16 min → `auth.reset_code_expired` |
| T1.8 | reset-password | 204; **todos** os tokens e devices revogados; `resetToken` reutilizado → `auth.reset_token_invalid` |
| T1.9 | me / PATCH me | 200 com `User`; `PATCH` muda só `name` |
| T1.10 | PUT me/password | senha atual errada → `auth.current_password_invalid`; sucesso revoga os outros tokens e mantém o atual |
| T1.11 | DELETE me | senha errada → 422; sucesso → 202, token atual deixa de valer, `DeleteAccountJob` despachado |
| T1.12 | DeleteAccountJob | registros abertos → `cancelled`; matches abertos → `dismissed` com `match_actions`; rodar duas vezes não falha (idempotente) |

## T2 — Dispositivos, catálogos, notificações (11–21)

| ID | Endpoint | Teste |
|---|---|---|
| T2.1 | POST devices | 201 novo; 200 no mesmo token; token de outro usuário é transferido; formato inválido → 422; resposta não contém `expoPushToken` |
| T2.2 | DELETE devices | device de outro usuário → 404 |
| T2.3 | catalogs | público (sem token) 200; `ETag` + `If-None-Match` → 304; `limits` presentes |
| T2.4 | breeds | sem `species` → 422; filtra por espécie; `search` ignora acento |
| T2.5 | notifications | lista só as do usuário; `unread=true` filtra; ordem `-createdAt` |
| T2.6 | unread-count | conta só não lidas do usuário; rota não é capturada por `{notification}` |
| T2.7 | read / read-all | notificação alheia → 404; `read` idempotente (mantém `readAt`); `read-all` devolve `updated` |
| T2.8 | notification-settings | GET sem linha devolve padrões; `nearby.enabled=true` sem `homeLocation` → 422; `radiusKm` 0 e 51 → 422; `homeLocation: null` desliga `nearby.enabled` |
| T2.9 | Notification payload | cada um dos 5 tipos: `title`/`body` pt-BR, `data` camelCase, `target.screen` no enum; push sem localização/contato |

## T3 — Pets e fotos (22–29)

| ID | Endpoint | Teste |
|---|---|---|
| T3.1 | GET pets | só os pets do usuário; paginado |
| T3.2 | POST pets | 201 JSON; 201 multipart com 2 fotos `processing` e 2 `ProcessPhotoJob` despachados; `breedStatus=known` sem `breedId` → 422; raça de outra espécie → 422; `unknown` com `breedId` → 422; 4 cores → 422 |
| T3.3 | GET/PATCH/DELETE pet | pet alheio → **404** (não 403) nas três |
| T3.4 | PATCH pet | com `lost` aberto e mudança de `size`: snapshot do registro atualizado e `MatchReportJob` despachado; mudança só de `notes` não despacha |
| T3.5 | DELETE pet | com `lost` aberto → 409 `pet.has_open_report` + `meta.reportId`; sem → 204 e soft delete |
| T3.6 | POST photos | 6ª foto → 422 `photo.limit_reached` e nada gravado; 9 MB → 422 `photos.0`; arquivo `.jpg` que é PDF → 422 |
| T3.7 | order | lista incompleta/repetida/de outro pet → 422; ordem aplicada |
| T3.8 | HTTP sem trabalho pesado | upload não chama o processador de imagem na requisição (fake do processador afirma zero chamadas) |

## T4 — Registros (30–42)

| ID | Endpoint | Teste |
|---|---|---|
| T4.1 | POST lost | 201 `ReportOwner`; snapshot copiado do pet; `matching.status=queued`; `MatchReportJob` e `NotifyNearbyUsersJob` despachados **após commit** |
| T4.2 | POST lost | pet alheio → 422 em `petId`; segundo `lost` do mesmo pet → 409 `report.already_open_for_pet`; duas requisições concorrentes → uma 201 e uma 409 (índice parcial, não só FormRequest) |
| T4.3 | POST found/sighting | 201 com fotos; sem `species` → 422; `photos[]` em `lost` → 422 |
| T4.4 | POST validação | `occurredAt` futuro (+10 min) e de 366 dias → 422 |
| T4.5 | Idempotency-Key | repetição com mesmo corpo → mesma resposta, `Idempotent-Replayed: true`, **um** registro e **um** job; corpo diferente → 422 `idempotency.key_reused` |
| T4.6 | GET report (privacidade) | não-dono recebe **exatamente** as chaves de `ReportPublic`: sem `matching`, `matchCounts`, `publicLocation`, `nextReminderAt`; `location.precisionMeters = 150`; nenhuma chave com e-mail/telefone/autor |
| T4.7 | GET report (privacidade) | ponto público ≠ exato, distância entre eles ≤ 200 m, e **igual em duas leituras seguidas** (gravado, não sorteado) |
| T4.8 | GET report | `cancelled` alheio → 404; `cancelled` próprio → 200; `resolved` alheio → 200 |
| T4.9 | PATCH | não-dono → 403; `resolved` → 409 `report.not_editable`; `kind`/`petId` no corpo → 422; mudar `location` despacha `MatchReportJob` e regrava o ponto público; mudar só `description` não despacha |
| T4.10 | cancel / resolve | todas as transições válidas de D2 → 200; cada inválida (ex.: `resolved→cancelled`, `cancelled→resolved`) → 409 `report.invalid_transition`; `resolve` de `lost` com `returned_to_owner` → 422; `via_match` → 422 |
| T4.11 | encerramento | ao cancelar/resolver, matches abertos dos dois lados → `dismissed` (`report_closed`) com `match_actions` de ator `system`; nenhum match apagado |
| T4.12 | upgrade-to-found | `sighting` → `found`; em `lost`/`found` → 409; despacha `MatchReportJob` |
| T4.13 | refresh | atualiza `refreshedAt`; segunda vez em 24 h → 429 |
| T4.14 | GET me/reports | só os do usuário, inclusive encerrados; filtro por `kind`/`status` |
| T4.15 | GET reports (PostGIS) | registro a 9 km entra com `radius_km=10` e a 11 km não; ordenação por distância correta; `distanceKm` arredondado a 0,1; filtros `species`, `size`, `occurred_from/to`; encerrados e cancelados nunca aparecem; `status=resolved` → 422 |
| T4.16 | GET reports | sem `lat` → 422; `radius_km=51` → 422; consultas não crescem com o número de itens (sem N+1) |
| T4.17 | GET reports/map | `bbox` e `lat/lng/radius_km` → 200; os dois juntos → 422; bbox com diagonal > 100 km → 422; com 305 registros → 300 itens e `truncated: true`; item tem **só** as chaves de `MapPoint` |
| T4.18 | Plano de consulta | `EXPLAIN` da lista próxima e do mapa usa o índice GiST de `public_location` (teste marcado `@group postgis`) |
| T4.19 | report photos | em `lost` → 409 `report.photos_managed_by_pet`; em registro encerrado → 409 `report.not_editable`; limite 5 |

## T5 — Avistamentos (43–45)

| ID | Endpoint | Teste |
|---|---|---|
| T5.1 | POST sighting | 201; `SightingReportedNotification` enfileirada para o dono; dono → 422 `sighting.own_report`; registro `found`/`resolved` → 409 `report.not_accepting_sightings`; `cancelled` alheio → 404 |
| T5.2 | GET sightings | dono vê todos com `reporter.displayName` e local exato; terceiro vê só os próprios; ninguém vê e-mail do autor |
| T5.3 | DELETE sighting | autor → 204; dono do registro e terceiros → 404 |

## T6 — Matches (46–49)

| ID | Endpoint | Teste |
|---|---|---|
| T6.1 | GET report matches | dono do `lost` vê todos os estados com filtro `status`; padrão = `pending,notified`; ordem `-score` |
| T6.2 | GET report matches | dono do candidato vê **só** `confirmed`; terceiro → 403 `match.not_owner` |
| T6.3 | GET match | `scoreBreakdown.criteria` tem os 7 critérios com `points`, `max`, `reason`; `max` soma 100; `quality.multiplier` em [0.7, 1]; `explanation` não vazia; `candidateReport` é `ReportPublic` (sem local exato) |
| T6.4 | GET match | terceiro → 403 `match.not_owner`; dono do candidato com match `pending` → 403 |
| T6.5 | confirm | 200; match `confirmed`; os dois registros `resolved`/`via_match`; outros abertos do `lost` → `dismissed` (`other_match_confirmed`); outros do candidato → `dismissed` (`report_closed`); `match_actions` gravadas; `MatchConfirmedNotification` após commit |
| T6.6 | confirm | não-dono → 403 `match.not_owner`; já decidido → 409 `match.invalid_transition`; candidato encerrado → 409 `match.candidate_closed` |
| T6.7 | confirm concorrente | duas confirmações de matches diferentes do mesmo `lost` em paralelo → uma 200 e uma 409; estado final consistente (teste com duas conexões, `@group postgis`) |
| T6.8 | dismiss | 200 com `reason`; `other` sem `note` → 422; não encerra registro; dono do candidato não notificado |
| T6.9 | reprocessamento | rodar `MatchReportJob` de novo não ressuscita `dismissed`/`confirmed` e não duplica par (upsert) |

## Testes de jobs ligados ao contrato (não são de endpoint, mas o contrato depende deles)

| ID | Job | Teste |
|---|---|---|
| J1 | `MatchReportJob` | cria matches acima do limiar (45), só mesma espécie, só no raio (PostGIS), máximo 20 abertos; idempotente; grava `matching_runs`; falha registrada |
| J2 | `MatchReportJob` | gera **uma** `match_found` por execução, marca `pending → notified` |
| J3 | `ProcessPhotoJob` | saída JPEG ≤ 1600 px, sem EXIF/GPS, miniatura 400 px, `status=ready`; arquivo corrompido → `failed` |
| J4 | `NotifyNearbyUsersJob` | notifica só quem tem `nearby.enabled` e `homeLocation` no raio; não notifica o próprio dono |
| J5 | `RemindStaleLostReportsJob` | um lembrete por limiar (7/14/30); respeita `reminders.enabled`; não lembra registro encerrado |

Total: 70 testes de contrato (T0–T6) + 5 de jobs.
