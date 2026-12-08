# 03a — Contrato da API: conta, dispositivos, catálogos e notificações

Parte de `03-contrato-api.md` (convenções, erros e limites estão lá). Formatos dos recursos: `03d-contrato-api-recursos.md`.

Formato de cada endpoint: **Auth** · **Policy** · **Requisição** · **Resposta** · **Erros** (além de `auth.unauthenticated`, `auth.token_expired`, `rate_limited`, `server.error`, que valem para todos os autenticados) · **Jobs**.

---

## Auth

### 1. `POST /auth/register`
- **Auth:** pública. Limitador `register`.
- **Corpo:**

| Campo | Tipo | Obrig. | Validação |
|---|---|---|---|
| `name` | string | sim | 2..120, trim |
| `email` | string | sim | e-mail RFC, ≤ 190, minúsculo, único entre usuários **não excluídos** |
| `password` | string | sim | ≥ 8, ao menos 1 letra e 1 número, `Password::uncompromised()` desligado em teste |
| `passwordConfirmation` | string | sim | igual a `password` |
| `deviceName` | string | sim | 1..100 (ex.: "iPhone de Ana") |
| `acceptedTermsAt` | datetime | sim | ISO-8601; registra o aceite de termos/privacidade (LGPD) |

- **Resposta 201:** `{ data: AuthSession }` — `{ user: User, token: { accessToken, tokenType: "Bearer", expiresAt } }`. Já entra logado.
- **Erros:** 422 `validation.failed` (e-mail já usado cai em `errors.email`).
- **Jobs:** nenhum. Verificação de e-mail fica fora da fase 1 (provisório; recuperação por código já prova a posse do e-mail quando necessário).

### 2. `POST /auth/login`
- **Auth:** pública. Limitador `login`.
- **Corpo:** `email` (string, obrig.), `password` (string, obrig.), `deviceName` (string 1..100, obrig.).
- **Resposta 200:** `{ data: AuthSession }`. Cria **um token novo** com nome `deviceName` e validade 60 dias; **não** revoga tokens de outros dispositivos (D4).
- **Erros:** 422 `auth.invalid_credentials` com `errors.email: ["E-mail ou senha incorretos."]` (mesma mensagem para e-mail inexistente — sem enumeração); 422 `validation.failed`.

### 3. `POST /auth/logout`
- **Auth:** token. **Policy:** o próprio token.
- **Corpo:** vazio.
- **Resposta 204.** Revoga só o token atual e apaga os dispositivos de push ligados a ele (`user_devices.personal_access_token_id`).
- **Erros:** só os comuns.

### 4. `POST /auth/forgot-password`
- **Auth:** pública. Limitador `forgot-password`.
- **Corpo:** `email` (string, obrig., formato de e-mail).
- **Resposta 202:** `{ message: "Se o e-mail estiver cadastrado, enviaremos um código." }` — **sempre**, exista o e-mail ou não.
- Efeito: gera código de 6 dígitos (hash, 15 min, 5 tentativas), invalidando o código anterior. E-mail enviado por notificação enfileirada (`notifications`); na fase 1 o mailer é `log`.
- **Erros:** 422 `validation.failed`; 429.
- **Jobs:** `ResetCodeNotification` (fila `notifications`).

### 5. `POST /auth/verify-reset-code`
- **Auth:** pública. Limitador `verify-reset-code`.
- **Corpo:** `email` (obrig.), `code` (string de 6 dígitos, obrig.).
- **Resposta 200:** `{ data: { resetToken: string, expiresAt: datetime } }` — token de uso único, 10 min, guardado como hash.
- **Erros:** 422 `auth.reset_code_invalid` (conta 1 tentativa; `meta.attemptsLeft`); 422 `auth.reset_code_expired` (vencido, já usado ou 5 tentativas esgotadas); 422 `validation.failed`. E-mail inexistente responde `auth.reset_code_invalid` (sem enumeração).

### 6. `POST /auth/reset-password`
- **Auth:** pública. Limitador `reset-password`.
- **Corpo:** `email`, `resetToken`, `password`, `passwordConfirmation` (mesmas regras do cadastro).
- **Resposta 204.** Troca a senha, **revoga todos os tokens** e apaga todos os dispositivos de push do usuário (D4). O app volta ao login.
- **Erros:** 422 `auth.reset_token_invalid`; 422 `validation.failed`.

## Perfil e conta

### 7. `GET /me`
- **Auth:** token. **Resposta 200:** `{ data: User }` (inclui `email`; único lugar onde o e-mail aparece).

### 8. `PATCH /me`
- **Auth:** token. **Corpo:** `name` (string 2..120, opcional). Trocar e-mail fica fora da fase 1.
- **Resposta 200:** `{ data: User }`. **Erros:** 422.

### 9. `PUT /me/password`
- **Auth:** token.
- **Corpo:** `currentPassword` (obrig.), `password`, `passwordConfirmation` (regras do cadastro; diferente da atual).
- **Resposta 204.** Revoga **os outros** tokens do usuário e os dispositivos ligados a eles; mantém o token atual.
- **Erros:** 422 `auth.current_password_invalid`; 422 `validation.failed`.

### 10. `DELETE /me` — exclusão de conta (fase 1)
- Motivo: direito de eliminação da LGPD (art. 18, VI) e exigência da App Store (5.1.1(v)) para apps com cadastro. Entra na fase 1.
- **Auth:** token. **Corpo:** `password` (obrig.), `reason` (string ≤ 500, opcional).
- **Resposta 202:** `{ message: "Sua conta foi excluída." }`.
- Efeito síncrono (transação curta): `users.deleted_at` (soft delete), revoga todos os tokens, apaga dispositivos. Despacha `DeleteAccountJob`.
- `DeleteAccountJob` (fila `default`, idempotente): registros abertos → `cancelled` (ator `system`, motivo `account_deleted`); matches abertos dos dois lados → `dismissed` (motivo `report_closed`) com `match_actions`; apaga arquivos de fotos de pets e registros; anonimiza nome/e-mail (`deleted-<ulid>@invalid`) após 30 dias de carência — valor provisório. Avistamentos feitos pela pessoa ficam, sem autor (`reporter: null`).
- **Erros:** 422 `auth.current_password_invalid`.

## Dispositivos (push)

### 11. `POST /me/devices`
- **Auth:** token. Registra ou atualiza o token de push Expo do aparelho atual.
- **Corpo:**

| Campo | Tipo | Obrig. | Validação |
|---|---|---|---|
| `expoPushToken` | string | sim | regex `^Expo(nent)?PushToken\[[A-Za-z0-9_-]+\]$`, ≤ 255 |
| `platform` | enum | sim | `ios` \| `android` |
| `appVersion` | string | não | ≤ 30 |
| `locale` | string | não | ≤ 10 (reservado; mensagens seguem pt-BR) |

- Upsert por `expoPushToken`: se o token já existia em outro usuário/aparelho, é **transferido** para o usuário e o token Sanctum atuais.
- **Resposta 201** (novo) ou **200** (já existia): `{ data: Device }`.
- **Erros:** 422 `validation.failed`.

### 12. `DELETE /me/devices/{device}`
- **Auth:** token. **Policy:** `device.user_id = me`, senão 404.
- **Resposta 204.** Usado quando a pessoa desliga push no aparelho. O logout já apaga o dispositivo do token atual.

## Catálogos

Públicos, cacheáveis: `Cache-Control: public, max-age=3600` + `ETag` (o app usa `If-None-Match` → 304). Rótulos em pt-BR. Nenhum é paginado.

### 13. `GET /catalogs`
- **Resposta 200:** `{ data: Catalogs }` — cada enum como lista `{ value, label }`:
  - `species` (`dog`, `cat`), `sizes` (`small`, `medium`, `large`), `sexes` (`male`, `female`, `unknown`), `breedStatuses` (`known`, `mixed`, `unknown`), `ageGroups` (`puppy`, `adult`, `senior`, `unknown`), `colors` (tokens: `black`, `white`, `brown`, `caramel`, `golden`, `gray`, `cream`, `orange`, `brindle`, `spotted`, `tricolor` — lista provisória, *reconciliar com 02*), `reportKinds`, `reportStatuses`, `resolutions`, `matchStatuses`, `dismissReasons`, `notificationTypes`.
  - `limits`: `{ maxPhotos: 5, maxPhotoBytes: 8388608, maxRadiusKm: 50, defaultRadiusKm: 10, mapMaxPoints: 300, perPageMax: 50 }` — o app lê os limites daqui em vez de fixá-los.

### 14. `GET /breeds`
- **Query:** `species` (obrig., enum de espécie), `search` (opcional, ≥ 2 caracteres, busca sem acento e sem caixa).
- **Resposta 200:** `{ data: Breed[] }` ordenado por `name`. Lista completa da espécie (centenas, não milhares), sem paginação.
- **Erros:** 422 (espécie ausente ou inválida).

### 15. `GET /characteristics`
- **Query:** `species` (opcional; sem ela, todas).
- **Resposta 200:** `{ data: Characteristic[] }` ordenado por `category`, depois `label`. Ex.: `{ id, key: "collar", label: "Usa coleira", category: "accessory", species: ["dog","cat"] }`.

## Notificações (in-app)

Leitura e marcação só das notificações do próprio usuário (tabela `notifications` do Laravel, notifiable = usuário). Notificação alheia → 404.

### 16. `GET /me/notifications`
- **Auth:** token.
- **Query:** `unread` (bool, opcional), `type` (enum de tipo, opcional), `page`, `per_page`. Ordem fixa `-createdAt` (sem `sort`).
- **Resposta 200:** `Paginated<Notification>`.

### 17. `GET /me/notifications/unread-count`
- **Resposta 200:** `{ data: { count: number } }`. Rota declarada **antes** de `/me/notifications/{notification}` para não ser capturada pelo parâmetro.

### 18. `POST /me/notifications/{notification}/read`
- **Resposta 200:** `{ data: Notification }` com `readAt` preenchido. Idempotente (já lida mantém o `readAt` original). Alheia → 404.

### 19. `POST /me/notifications/read-all`
- **Resposta 200:** `{ data: { updated: number } }`.

### Catálogo de tipos de notificação

O mesmo payload vale para o canal `database` (in-app) e para o push (campo `data` da mensagem Expo, com `title` e `body` no topo). `target` é **lógico**: o app traduz `screen` para a rota Expo Router em `notification-route.ts`, para o backend não depender da árvore de telas.

| `type` | Para quem | Quando | `data` (camelCase) | `target` |
|---|---|---|---|---|
| `match_found` | dono do `lost` | `MatchReportJob` criou/subiu ≥ 1 match acima do limiar numa execução | `lostReportId`, `petName`, `newMatchesCount`, `topMatchId`, `topScore` | `newMatchesCount = 1` → `{ screen: "match", params: { matchId } }`; senão `{ screen: "report_matches", params: { reportId } }` |
| `match_confirmed` | dono do registro candidato | dono do `lost` confirmou | `matchId`, `candidateReportId`, `petName` | `{ screen: "report", params: { reportId: candidateReportId } }` |
| `sighting_reported` | dono do `lost` | alguém registrou "vi esse pet" | `reportId`, `sightingId`, `petName`, `seenAt` | `{ screen: "report_sightings", params: { reportId } }` |
| `lost_pet_nearby` | quem tem alerta de proximidade ligado e `homeLocation` no raio | registro `lost` novo | `reportId`, `species`, `petName`, `distanceKm` (do ponto público) | `{ screen: "report", params: { reportId } }` |
| `lost_report_reminder` | dono do `lost` | 7, 14 e 30 dias perdido (D7), uma vez por limiar | `reportId`, `petName`, `daysLost` | `{ screen: "report", params: { reportId, action: "refresh" } }` |

- `title`/`body` são gerados no backend em pt-BR (ex.: "Possível correspondência para Rex", "Encontramos 2 registros parecidos com o Rex.").
- Push nunca leva localização, telefone, e-mail nem foto.
- Uma execução de matching gera **no máximo uma** `match_found` por registro (agrupada), para não inundar o tutor.
- `ExpireNotificationsJob` (D7) apaga lidas > 90 dias e não lidas > 180 dias.

## Preferências de notificação

### 20. `GET /me/notification-settings`
- **Resposta 200:** `{ data: NotificationSettings }`. Se não existir linha, devolve os padrões (e cria na primeira leitura).

### 21. `PATCH /me/notification-settings`
- **Auth:** token. Atualização parcial.
- **Corpo:**

| Campo | Tipo | Validação | Padrão |
|---|---|---|---|
| `push.matchFound` | bool | — | `true` |
| `push.matchConfirmed` | bool | — | `true` |
| `push.sightings` | bool | — | `true` |
| `push.reminders` | bool | — | `true` |
| `push.lostPetsNearby` | bool | — | `true` |
| `nearby.enabled` | bool | `true` exige `homeLocation` gravado ou enviado junto | `false` |
| `nearby.radiusKm` | number | 1..50 | `5` |
| `nearby.homeLocation` | GeoPoint \| null | §1.10; `null` apaga e desliga `nearby.enabled` | `null` |
| `reminders.enabled` | bool | desliga também o lembrete in-app | `true` |

- Regras: as flags `push.*` controlam só o push; a notificação in-app de `match_found`, `match_confirmed` e `sighting_reported` é **sempre** gravada (são do próprio registro da pessoa). `lost_pet_nearby` só existe (em qualquer canal) com `nearby.enabled`. `lost_report_reminder` só existe com `reminders.enabled`.
- `homeLocation` é exata, privada, nunca sai em outro recurso; é usada só por `NotifyNearbyUsersJob` (`ST_DWithin`). Proposta de minimização: o app sugere marcar "perto de casa", não o endereço exato.
- **Resposta 200:** `{ data: NotificationSettings }`. **Erros:** 422.

---

Endpoints neste arquivo: 21 (1–21).
