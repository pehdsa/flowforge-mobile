# 03b — Contrato da API: pets, fotos e registros

Parte de `03-contrato-api.md`. Formatos dos recursos: `03d-contrato-api-recursos.md`. Erros comuns a todo endpoint autenticado (`auth.unauthenticated`, `auth.token_expired`, `rate_limited`, `server.error`) não são repetidos.

---

## Atributos do animal (compartilhados por pet e por registro `found`/`sighting`)

| Campo | Tipo | Obrig. | Validação |
|---|---|---|---|
| `species` | enum | sim | `dog` \| `cat` |
| `breedStatus` | enum | sim | `known` \| `mixed` (SRD/mestiço) \| `unknown` |
| `breedId` | id \| null | se `breedStatus=known` | raça existente **da mesma espécie**; com `mixed` é opcional (raça predominante); com `unknown` deve ser `null` |
| `size` | enum | sim no pet; opcional no registro | `small` \| `medium` \| `large` |
| `sex` | enum | sim | `male` \| `female` \| `unknown` |
| `colors` | enum[] | sim | 1..3 tokens distintos do catálogo `colors` |
| `colorNote` | string | não | ≤ 120 (ex.: "mancha branca no peito") |
| `characteristicIds` | id[] | não | 0..20 distintos, existentes, compatíveis com a espécie |

---

## Pets (só o dono)

Policy `PetPolicy`: `view/update/delete` só se `pet.user_id = me`. Pet alheio → **404** (não revela existência). Pets são soft-deleted.

### 22. `GET /pets`
- Lista os pets do usuário. **Query:** `page`, `per_page`, `sort` ∈ {`name`, `-createdAt` (padrão), `createdAt`}.
- **Resposta 200:** `Paginated<Pet>`.

### 23. `POST /pets`
- **Content-Type:** `application/json`, ou `multipart/form-data` se vier com fotos. `Idempotency-Key` opcional.
- **Corpo:** atributos do animal (tabela acima) + `name` (string 1..60, obrig.), `birthDate` (`YYYY-MM-DD`, não futura, opcional), `birthDateEstimated` (bool, padrão `false`), `notes` (string ≤ 1000, opcional), `photos[]` (0..5 arquivos, §1.13).
- **Resposta 201:** `{ data: Pet }`; fotos enviadas voltam com `status: "processing"`.
- **Erros:** 422 `validation.failed`; 413.
- **Jobs:** `ProcessPhotoJob` por foto.

### 24. `GET /pets/{pet}`
- **Resposta 200:** `{ data: Pet }` (inclui `openReport` resumido se houver `lost` aberto). **Erros:** 404.

### 25. `PATCH /pets/{pet}`
- **Corpo:** qualquer campo do `POST` exceto `photos` (fotos têm endpoints próprios). Parcial.
- Se o pet tem registro `lost` aberto e mudou `species`, `breedStatus`, `breedId`, `size`, `sex`, `colors` ou `characteristicIds`, a **mesma transação** atualiza o snapshot do registro e incrementa sua versão de matching.
- **Resposta 200:** `{ data: Pet }`. **Erros:** 404; 422.
- **Jobs:** `MatchReportJob` do registro aberto, se o snapshot mudou.

### 26. `DELETE /pets/{pet}`
- **Resposta 204** (soft delete). **Erros:** 404; 409 `pet.has_open_report` (`meta.reportId`) — primeiro cancelar ou resolver o registro. Registros encerrados continuam apontando para o pet excluído (histórico).

### 27. `POST /pets/{pet}/photos`
- **multipart:** `photos[]` (1..5 arquivos). Limitador `photo-upload`.
- **Resposta 201:** `{ data: PetPhoto[] }` — as novas, `processing`, posições depois da última.
- **Erros:** 404; 422 `photo.limit_reached` (total passaria de 5; nada é gravado); 422 `validation.failed` (`photos.2`: tipo/tamanho); 413.
- **Jobs:** `ProcessPhotoJob` por foto.

### 28. `DELETE /pets/{pet}/photos/{photo}`
- **Resposta 204.** Apaga a linha e os arquivos (o arquivo é removido depois do commit). Posições são recompactadas. Foto de outro pet → 404.

### 29. `PUT /pets/{pet}/photos/order`
- **Corpo:** `photoIds` (id[], obrig.) — **todas** as fotos do pet, cada uma uma vez, na nova ordem. A primeira é a capa.
- **Resposta 200:** `{ data: PetPhoto[] }`. **Erros:** 404; 422 (faltando, sobrando ou repetida).

---

## Registros (`reports`)

Modelo (D2 + divergência 1 em 03): `kind` ∈ `lost|found|sighting`; `status` ∈ `lost|found|sighting|resolved|cancelled`. Enquanto aberto, `status = kind`.

Máquina de estados (única fonte; `ReportStateMachine` no domínio, usada pela Policy e pela Action):

| De | Ação | Para | Quem |
|---|---|---|---|
| `lost` | `resolve` (`found_by_owner`) | `resolved` | dono |
| `lost` / `found` / `sighting` | `confirm` de um match | `resolved` (`via_match`) | sistema, ao confirmar |
| `found` / `sighting` | `resolve` (`returned_to_owner`, `handed_to_shelter`, `other`) | `resolved` | dono |
| `lost` / `found` / `sighting` | `cancel` | `cancelled` | dono, ou sistema (`account_deleted`) |
| `sighting` | `upgrade-to-found` | `found` | dono |
| qualquer outra | — | — | 409 `report.invalid_transition` |

Ao encerrar (`resolved`/`cancelled`): matches abertos (`pending`/`notified`) do registro, dos dois lados, viram `dismissed` com `match_actions` (ator `system`, motivo `report_closed`), na mesma transação.

Visibilidade (`ReportPolicy::view`):
- Dono: sempre (inclusive `cancelled`), visão `ReportOwner`.
- Outros: `lost|found|sighting|resolved` em visão `ReportPublic`; `cancelled` ou soft-deleted → 404.

### 30. `POST /reports`
- **Content-Type:** JSON, ou multipart quando há fotos. `Idempotency-Key` opcional (§1.8). Limitador `report-create`.
- **Corpo comum:**

| Campo | Tipo | Obrig. | Validação |
|---|---|---|---|
| `kind` | enum | sim | `lost` \| `found` \| `sighting` |
| `occurredAt` | datetime | sim | §1.11 (não futuro, ≤ 365 dias) |
| `location` | GeoPoint | sim | §1.10 |
| `locationNote` | string | não | ≤ 160 (ex.: "perto da praça"). **É público** — o app avisa para não pôr endereço |
| `description` | string | não | ≤ 2000 |

- **Só `kind=lost`:** `petId` (obrig., pet do próprio usuário, não excluído — pet alheio ou inexistente dá 422 em `petId`, sem revelar existência), `circumstances` (string ≤ 1000, opcional: "fugiu durante fogos"), `characteristicIds` (opcional; se ausente, copia do pet). Espécie, raça, porte, sexo e cores **vêm do pet** (snapshot). Fotos: as do pet; `photos[]` aqui → 422.
- **Só `found`/`sighting`:** atributos do animal (tabela do topo; `size` opcional), `ageGroup` (enum, padrão `unknown`), `photos[]` (0..5; o app recomenda ≥ 1).
- **Regras:** um único `lost` aberto por pet — garantido por **índice único parcial** no banco (`WHERE status = 'lost' AND deleted_at IS NULL`), não só no FormRequest. Violação → 409 `report.already_open_for_pet` com `meta.reportId`.
- **Resposta 201:** `{ data: ReportOwner }` + `Location: /api/v1/reports/{id}`; `matching.status = "queued"`.
- **Erros:** 409 `report.already_open_for_pet`; 409 `idempotency.in_progress`; 422 `validation.failed`; 422 `idempotency.key_reused`; 413.
- **Jobs:** `MatchReportJob`; `ProcessPhotoJob` por foto; `NotifyNearbyUsersJob` se `lost`.

### 31. `GET /reports/{report}`
- **Resposta 200:** `{ data: ReportOwner }` se `report.user_id = me`; senão `{ data: ReportPublic }`: localização aproximada, sem contato e sem dados do autor. `circumstances` e `locationNote` **são** públicos (ajudam quem procura); a localização exata, o estado do `matching` e as contagens de match ficam só na visão do dono.
- **Erros:** 404 (inexistente, cancelado alheio, excluído).

### 32. `PATCH /reports/{report}`
- **Policy:** dono; status aberto (`lost|found|sighting`), senão 409 `report.not_editable`.
- **Corpo (parcial):** `occurredAt`, `location`, `locationNote`, `description`; `lost`: `circumstances`, `characteristicIds`; `found`/`sighting`: atributos do animal e `ageGroup`. `kind`, `petId` e `status` **não** são editáveis (→ 422 em campo proibido).
- **Resposta 200:** `{ data: ReportOwner }`.
- **Erros:** 403 `forbidden` (registro visível de outra pessoa); 404; 409 `report.not_editable`; 422.
- **Jobs:** `MatchReportJob(version+1)` se mudou `location`, `occurredAt`, atributos ou características. A nova localização regrava também o ponto público.

### 33. `POST /reports/{report}/cancel`
- **Policy:** dono. **Corpo:** `reason` (string ≤ 500, opcional).
- **Resposta 200:** `{ data: ReportOwner }` com `status: "cancelled"`.
- **Erros:** 403; 404; 409 `report.invalid_transition` (já encerrado).

### 34. `POST /reports/{report}/resolve`
- "Marcar o pet como encontrado" (`lost`) ou "o animal voltou / foi entregue" (`found`/`sighting`).
- **Policy:** dono. **Corpo:** `resolution` (obrig.): `lost` aceita só `found_by_owner`; `found`/`sighting` aceitam `returned_to_owner` \| `handed_to_shelter` \| `other`. `via_match` nunca é aceito aqui (só o sistema grava). `note` (string ≤ 500, opcional).
- **Resposta 200:** `{ data: ReportOwner }` com `status: "resolved"`, `resolution`, `resolvedAt`.
- **Erros:** 403; 404; 409 `report.invalid_transition`; 422 (`resolution` incompatível com o `kind`).

### 35. `POST /reports/{report}/upgrade-to-found`
- "Peguei o animal": `sighting → found` (D2, provisório). **Policy:** dono. **Corpo:** vazio.
- **Resposta 200:** `{ data: ReportOwner }` com `kind: "found"`, `status: "found"`. Matches existentes continuam.
- **Erros:** 403; 404; 409 `report.invalid_transition` (não é `sighting` aberto).
- **Jobs:** `MatchReportJob(version+1)`.

### 36. `POST /reports/{report}/refresh`
- "Ainda estou procurando" — resposta ao lembrete. **Policy:** dono; status aberto.
- **Resposta 200:** `{ data: ReportOwner }` com `refreshedAt` atualizado. Limite: 1 por registro a cada 24 h (segunda chamada → 429 `rate_limited`).
- **Erros:** 403; 404; 409 `report.not_editable`.
- **Jobs:** `MatchReportJob(version+1)`.

### 37. `GET /me/reports`
- Registros do próprio usuário, todos os estados.
- **Query:** `kind` (lista separada por vírgula), `status` (lista), `page`, `per_page`, `sort` ∈ {`-createdAt` (padrão), `createdAt`, `-occurredAt`, `occurredAt`}.
- **Resposta 200:** `Paginated<ReportOwner>` (sem `matches`; com `matchCounts`).

### 38. `GET /reports` — lista próxima (paginada)
- Limitador `geo-read`. Endpoint **separado** do mapa (recon mobile).
- **Query:**

| Parâmetro | Tipo | Obrig. | Regra |
|---|---|---|---|
| `lat`, `lng` | number | sim | §1.10 (posição do usuário ou centro escolhido) |
| `radius_km` | number | não | 0,5..50, padrão 10 |
| `status` | lista | não | subconjunto de `lost,found,sighting`; padrão os três (abertos). `resolved`/`cancelled` → 422 (Q4) |
| `species` | enum | não | |
| `size` | lista | não | |
| `occurred_from`, `occurred_to` | datetime | não | §1.11; `from ≤ to`; janela ≤ 365 dias |
| `sort` | enum | não | `distance` (padrão) \| `-occurredAt` (recentes) |
| `page`, `per_page` | int | não | §1.7 |

- Consulta: `ST_DWithin(public_location, ST_MakePoint(lng,lat)::geography, radius_km*1000)`, distância por `ST_Distance` no ponto público; desempate por `id`.
- Inclui os registros do próprio usuário (com `isMine: true`).
- **Resposta 200:** `Paginated<ReportPublic>` com `distanceKm` em cada item e `meta.center` + `meta.radiusKm` ecoados.
- **Erros:** 422 (falta `lat`/`lng`, raio fora, `sort` fora da lista, datas invertidas).

### 39. `GET /reports/map` — pontos do mapa
- Rota declarada **antes** de `/reports/{report}`. Limitador `geo-read`. Sem paginação (D9).
- **Query:** **ou** `bbox=minLng,minLat,maxLng,maxLat` (diagonal ≤ 100 km; `minLat < maxLat`; bbox que cruza o antimeridiano → 422), **ou** `lat`, `lng`, `radius_km` (≤ 50). Os dois juntos → 422. Filtros: `status`, `species`, `size`, `occurred_from`, `occurred_to` (como no 38).
- Consulta: `public_location && ST_MakeEnvelope(...)::geography` (bbox) ou `ST_DWithin` (raio); ordem `-occurredAt`; `LIMIT 301` para saber se cortou.
- **Resposta 200:**
```json
{
  "data": [ { "id": "01JF…", "kind": "lost", "species": "dog", "location": { "latitude": -20.4632, "longitude": -54.6158 }, "occurredAt": "2026-12-06T21:10:00+00:00", "thumbnailUrl": "https://…", "isMine": false } ],
  "meta": { "count": 300, "limit": 300, "truncated": true }
}
```
- `truncated: true` → o app mostra "aproxime o mapa para ver todos". `location` é o ponto público. Sem nome, descrição nem distância (payload mínimo).
- **Erros:** 422.

### 40. `POST /reports/{report}/photos`
- **Policy:** dono; registro aberto; `kind` ≠ `lost` (→ 409 `report.photos_managed_by_pet`). Limitador `photo-upload`.
- **multipart:** `photos[]` (1..5). **Resposta 201:** `{ data: ReportPhoto[] }`.
- **Erros:** 403; 404; 409 `report.not_editable`; 409 `report.photos_managed_by_pet`; 422 `photo.limit_reached`; 422; 413.
- **Jobs:** `ProcessPhotoJob` por foto. Fotos não entram no score v1 (D6), então não reprocessa matching.

### 41. `DELETE /reports/{report}/photos/{photo}`
- Mesmas policies do 40. **Resposta 204.**

### 42. `PUT /reports/{report}/photos/order`
- Mesmas policies do 40. **Corpo:** `photoIds` (todas, nova ordem). **Resposta 200:** `{ data: ReportPhoto[] }`.

---

Endpoints neste arquivo: 21 (22–42).
