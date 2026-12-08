# 03c — Contrato da API: avistamentos e correspondências

Parte de `03-contrato-api.md`. Formatos dos recursos: `03d-contrato-api-recursos.md`. Erros comuns (`auth.unauthenticated`, `auth.token_expired`, `rate_limited`, `server.error`) não são repetidos.

---

## Avistamentos de um registro perdido ("vi esse pet")

Um `Sighting` (D2) é ligado a **um** registro `lost`: local, hora, nota e até uma foto. Não entra no matching; alimenta a linha do tempo do tutor e gera notificação. É diferente de um registro `kind=sighting` (animal solto, sem dono conhecido), que vai para o mapa e para o matching.

Visibilidade (`SightingPolicy`):
- Dono do registro `lost`: vê todos, com localização **exata** e `reporter.displayName` (primeiro nome).
- Autor do avistamento: vê os seus, com localização exata.
- Demais: não veem avistamentos; a visão pública do registro só mostra `sightingsCount`.
- Quem registra é avisado no app de que o local exato vai para o tutor (é o local onde viu o animal, não o endereço de casa).

### 43. `POST /reports/{report}/sightings`
- **Auth:** token. Limitador `sighting-create`. `Idempotency-Key` opcional.
- **Policy:** registro visível; `status = lost` (senão 409 `report.not_accepting_sightings`); autor ≠ dono (senão 422 `sighting.own_report`).
- **Content-Type:** JSON, ou multipart com foto.
- **Corpo:**

| Campo | Tipo | Obrig. | Validação |
|---|---|---|---|
| `seenAt` | datetime | sim | §1.11; não futuro; não antes do `occurredAt` do registro − 1 dia |
| `location` | GeoPoint | sim | §1.10 |
| `note` | string | não | ≤ 500 ("indo em direção ao parque") |
| `photo` | arquivo | não | 1 foto, §1.13 |

- **Resposta 201:** `{ data: Sighting }` (visão do autor).
- **Erros:** 404 (registro invisível); 409 `report.not_accepting_sightings`; 409 `idempotency.in_progress`; 422 `sighting.own_report`; 422 `validation.failed`; 422 `idempotency.key_reused`; 413.
- **Jobs:** `SightingReportedNotification` (para o dono, `notifications`); `ProcessPhotoJob` se houver foto.

### 44. `GET /reports/{report}/sightings`
- **Auth:** token. **Policy:** registro visível para quem pede.
- **Query:** `page`, `per_page`, `sort` ∈ {`-seenAt` (padrão), `seenAt`}.
- **Resposta 200:** `Paginated<Sighting>` — dono recebe todos; outra pessoa recebe **só os próprios** (lista vazia se não tiver nenhum; nunca 403, para o app usar a mesma tela).
- Vale também para registros encerrados (histórico do tutor).
- **Erros:** 404.

### 45. `DELETE /reports/{report}/sightings/{sighting}`
- **Policy:** só o autor (soft delete). Dono do registro não apaga avistamento alheio na fase 1. Avistamento de outra pessoa → 404.
- **Resposta 204.**

---

## Correspondências (`matches`)

Um match liga sempre um registro `lost` (`lostReport`) a um `found` ou `sighting` (`candidateReport`), par único (D2). O worker cria e atualiza; pessoas só confirmam ou descartam.

Estados (D3) e quem muda:

| De | Para | Quem | `match_actions.reason` |
|---|---|---|---|
| — | `pending` | worker (`MatchReportJob`) | `created` |
| `pending` | `notified` | job de notificação | `notified` |
| `pending` / `notified` | `confirmed` | dono do `lost` | — |
| `pending` / `notified` | `dismissed` | dono do `lost` | `not_my_pet` \| `already_reunited` \| `other` |
| `pending` / `notified` | `dismissed` | sistema | `report_closed` \| `other_match_confirmed` \| `expired` (30 dias, D7) |
| `confirmed` / `dismissed` | qualquer | — | 409 `match.invalid_transition` |

Regras do contrato para o worker (visíveis ao app):
- **Reprocessar nunca ressuscita** um match `dismissed` ou `confirmed`: o upsert no par só atualiza score/breakdown/explicação de matches `pending`/`notified`.
- Um reprocessamento que baixa o score de um match aberto abaixo do limiar **mantém** o match e atualiza o score (o app mostra o score atual); só a regra de 30 dias o expira. *Provisório.*
- Máximo de 20 abertos por registro (D6): o 21º só entra se tiver score maior que o menor aberto, que vira `dismissed` (`expired`).

Visibilidade (decisão de privacidade, `MatchPolicy`):
- **Dono do `lost`:** vê todos os matches do seu registro, em qualquer estado; confirma e descarta.
- **Dono do candidato (`found`/`sighting`):** só vê matches **`confirmed`** do seu registro (recebe `match_confirmed`). Antes disso não vê nada: evita expor a avaliação do tutor e criar falsa expectativa. O registro `lost` já é público, então quem achou o animal pode procurá-lo na lista normalmente.
- **Demais:** 403 `match.not_owner`.
- Ninguém recebe, por match, a localização exata do outro lado, nem contato (Q1 em 03).

Distâncias no match: `distanceKm` = distância entre o ponto **exato** do `lost` (do próprio tutor) e o ponto **público** do candidato, arredondada a 0,1 km. Os textos de `scoreBreakdown.*.reason` e `explanation` arredondam distâncias a 0,5 km. O score em si usa os pontos exatos (só no worker).

### 46. `GET /reports/{report}/matches`
- **Auth:** token.
- **Policy:** dono do registro. Se `kind=lost`: todos os estados. Se `kind ∈ {found, sighting}`: só `confirmed`. Registro de outra pessoa (visível) → 403 `match.not_owner`; invisível → 404.
- **Query:** `status` (lista; padrão `pending,notified` = "novos"; o app usa abas Novos / Confirmados / Descartados), `page`, `per_page`, `sort` ∈ {`-score` (padrão), `-createdAt`}.
- **Resposta 200:** `Paginated<Match>` (item com `candidateReport` resumido, sem `actions`).
- **Erros:** 403 `match.not_owner`; 404; 422 (`status`/`sort` inválidos).

### 47. `GET /matches/{match}`
- **Policy:** dono do `lost`, ou dono do candidato com match `confirmed`; senão 403 `match.not_owner`. Match inexistente → 404.
- **Resposta 200:** `{ data: Match }` com `scoreBreakdown`, `explanation`, `lostReport` e `candidateReport` em visão pública (o tutor vê o próprio `lostReport` sem precisar da visão de dono aqui), `distanceKm`, `actions` (histórico de `match_actions`, sem identificar outras pessoas: ator `owner` \| `system`) e `perspective` (`lost_owner` \| `candidate_owner`).

### 48. `POST /matches/{match}/confirm`
- **Policy:** dono do `lost`; senão 403 `match.not_owner`.
- **Corpo:** vazio.
- **Efeito (uma transação, `SELECT … FOR UPDATE` no match e nos dois registros, sempre na mesma ordem de ID para não haver deadlock):**
  1. match → `confirmed` (`decidedAt`), linha em `match_actions`;
  2. `lostReport` e `candidateReport` → `resolved`, `resolution = via_match`;
  3. outros matches abertos do `lost` → `dismissed` (`other_match_confirmed`);
  4. outros matches abertos do candidato (com outros `lost`) → `dismissed` (`report_closed`).
- **Resposta 200:** `{ data: Match }`.
- **Erros:** 403 `match.not_owner`; 404; 409 `match.invalid_transition` (já decidido — inclusive a segunda de duas confirmações concorrentes); 409 `match.candidate_closed` (candidato já `resolved`/`cancelled`; o match vira `dismissed`/`report_closed` na mesma chamada); 409 `report.invalid_transition` (o `lost` já não está aberto).
- **Jobs:** `MatchConfirmedNotification` para o dono do candidato (depois do commit).

### 49. `POST /matches/{match}/dismiss`
- **Policy:** dono do `lost`; senão 403 `match.not_owner`.
- **Corpo:** `reason` (obrig.): `not_my_pet` \| `already_reunited` \| `other`; `note` (string ≤ 500; obrig. quando `reason = other`).
- **Resposta 200:** `{ data: Match }` com `status: "dismissed"`.
- Descartar **não** encerra nenhum registro. O dono do candidato não é avisado.
- **Erros:** 403 `match.not_owner`; 404; 409 `match.invalid_transition`; 422.

---

Endpoints neste arquivo: 7 (43–49).
