# 02 — Modelo de dados (SCHEMA BRIEF) — mobile-app

| Campo | Valor |
|---|---|
| Autor | fft-database-architect (head do domínio de dados; trabalha só com arquivos, sem conexão com banco) |
| Data | 2026-12-08 |
| Versão | **v2**: reconciliada com `03-contrato-api*.md` e `01-arquitetura-e-decisoes.md` (§14). A v1 foi substituída. |
| Ticket | **não informado no dispatch**. O controlador liga este arquivo ao ticket de "modelo de dados" do plano antes do merge (Regra #5). |
| Banco-alvo | PostgreSQL 17 + PostGIS 3.x. Tudo também roda em PG 16; nenhum recurso exclusivo do 17 é usado. |
| Consumidores | worker que escreve as migrations Laravel · `fft-code-reviewer` (régua das migrations) · `fft-security` (matriz e privacidade) · `fft-api-designer` (Resources/contrato) · `fft-dba` (ensaio T1 quando houver PostGIS) |

Idioma: prosa em português; identificadores (tabelas, colunas, enums, constraints) em inglês.

---

## 0. Contexto recebido

**Pedido (resumo do dispatch).** Escrever o modelo de dados completo da API Laravel 12 do app de reencontro de pets: ERD, colunas e tipos exatos, constraints, índices, soft delete, auditoria, enums, máquinas de estado, matriz de autorização, privacidade de localização, armazenamento do matching, plano de migrations e seeders, consultas com o índice de cada uma e perguntas abertas.

**Mensagem do coordenador durante o trabalho.** Reconciliar com `03-contrato-api.md` §5 (nomes assumidos) e com `01` (V1, V3, V4). Preferir os nomes do 03, salvo motivo forte, e registrar cada mapeamento ou divergência. Resposta: §14.

**Arquivos lidos.**
- `docs/palavras-do-founder.md` (DOMÍNIO MÍNIMO e MATCHING são vinculantes)
- `docs/decisoes-provisorias.md`
- `docs/referencias/empet-backend-recon.md`, `docs/referencias/empet-mobile-recon.md`
- `docs/03-contrato-api.md`, `03b-…-pets-registros.md`, `03d-…-recursos.md`; trechos de `03a` e `03c`
- Somente leitura no projeto antigo: `empet-backend/database/migrations/*` (users, characteristics, user_devices, user_notification_settings, password_reset_codes) e o índice de `empet-backend/docs/database-schema.md`

**Premissas (rotuladas).**
- **P1.** Não existe banco em produção. Toda migration roda num banco vazio. Nenhum dado legado do empet é importado: o founder pediu um projeto novo e ninguém pediu importação.
- **P2.** Este documento não cita volume, latência nem tamanho, porque nenhum desses números foi lido. Onde o número importa, ele aparece como "desconhecido", com a leitura que o responderia.
- **P3.** Pela D12, este host não tem `php` nem `psql`. Tudo o que depende de banco fica **NÃO VERIFICADO** até existir um PostGIS (§12).
- **P4.** Schema `public` do PostgreSQL (padrão do Laravel).

---

## 1. Decisão de armazenamento

**O PostgreSQL absorve tudo o que o produto precisa?** Sim.

| Necessidade | Como o PostgreSQL absorve |
|---|---|
| Geolocalização, raio, distância, ordenação por proximidade | PostGIS `geography(Point,4326)` + GiST + `ST_DWithin` / `ST_Distance` / `<->` (exigido pelo founder) |
| Explicação do score por critério | `jsonb` (`matches.score_breakdown`) |
| Conjunto de cores | array `jsonb` com CHECK de vocabulário |
| Notificações in-app | tabela `notifications` do Laravel |
| Fila, cache, locks, rate limit, idempotência HTTP | **Redis** (D7; contrato 03 §1.8). O Redis não guarda nenhum dado de negócio. Se ele cair, perdem-se só os jobs em andamento, e o reprocessamento (§9.6) os recupera. |

Não há segundo motor de banco, então não há alternativa relevante a comparar.

### 1.1 Tabelas de infraestrutura do Laravel

| Tabela padrão | Cria? | Motivo |
|---|---|---|
| `jobs`, `job_batches` | **não** | A fila fica no Redis (D7). Nenhum `Bus::batch` está previsto. |
| `failed_jobs` | **sim** | A D6 manda falhas para `failed_jobs`. A tabela fica no Postgres para ser durável e consultável (`queue:failed`, `queue:retry`). Driver `database-uuids`. |
| `cache`, `cache_locks` | **não** | Cache, locks de `ShouldBeUnique` e rate limiters ficam no Redis. Nos testes, `CACHE_STORE=array`. |
| `sessions` | **não** | API sem sessão (D4). `SESSION_DRIVER=array`. |
| `password_reset_tokens` | **não** | Substituída por `password_reset_codes` (D4). |
| `personal_access_tokens` | **sim** | Sanctum (D4). |
| `notifications` | **sim** | §4.16. |

O worker edita as migrations `0001_01_01_*` geradas pelo Laravel e remove delas `password_reset_tokens`, `sessions`, `jobs`, `job_batches`, `cache` e `cache_locks`.

---

## 2. O modelo

### 2.0 Convenções que valem para todas as tabelas de domínio

**Chave primária**

| Grupo | Tabelas | Tipo da PK | Motivo |
|---|---|---|---|
| ULID (`$table->ulid('id')->primary()` + trait `HasUlids`; no pgsql vira `char(26)`) | `users`, `pets`, `pet_photos`, `pet_reports`, `report_photos`, `sightings`, `sighting_photos`, `matches`, `user_devices` | `char(26)` | Linhas de usuário expostas na API. O contrato 03 §1.3 pede IDs opacos que evitem enumeração. |
| bigint (`$table->id()`) | `breeds`, `characteristics`, `match_actions`, `report_status_changes`, `matching_runs`, `password_reset_codes`, `personal_access_tokens`, `failed_jobs` | bigint | Catálogo, log interno ou stub de pacote. A Resource emite o id do catálogo como string. |
| uuid (padrão do Laravel) | `notifications` | `uuid` | Padrão do framework. |

- O ULID é gerado em PHP **antes** do INSERT. Isso é o que permite usá-lo como semente do jitter (§6).
- Os FKs para tabelas com ULID usam `foreignUlid()` (`char(26)`).
- O Sanctum usa `ulidMorphs('tokenable')`, e a tabela `notifications` usa `notifiable_id char(26)`.

**Demais convenções**

- **Acesso a objeto alheio.** Responde 404, nunca 403, para não revelar que o objeto existe (contrato 03b).
- **Timestamps.** Sempre `timestamptz`, com o app em UTC.
  - Nas tabelas de domínio, `created_at` e `updated_at` são `timestamptz NOT NULL DEFAULT now()` (`timestampTz(...)->useCurrent()`). São NOT NULL porque os jobs de expiração e de lembrete filtram por elas.
  - Nos stubs (Sanctum, `notifications`, `failed_jobs`), a única mudança é `timestamp` → `timestampTz`.
- **Texto.** `text` + CHECK de tamanho. Toda constraint tem nome, porque o teste de contrato (§12.3) confere esse nome.
- **Enums.** Coluna `text` + CHECK nomeado + PHP backed enum (§3).
- **Morph map.** `Relation::enforceMorphMap(['user' => User::class])`, para que `tokenable_type` e `notifiable_type` gravem `'user'`.
- **Dono da linha.** A coluna é `user_id` em `pets`, `pet_reports` e `sightings` (nome do contrato 03b). Isso segue a convenção do Laravel para `belongsTo(User::class)`.
- **Soft delete.** Só onde há motivo (§4.21).

### 2.1 ERD

```mermaid
erDiagram
    users ||--o{ personal_access_tokens : "tokenable (morph user)"
    personal_access_tokens ||--o| user_devices : "1 dispositivo por token"
    users ||--o{ user_devices : has
    users ||--o| password_reset_codes : "fluxo de recuperacao"
    users ||--|| user_notification_settings : has
    users ||--o{ pets : owns
    users ||--o{ pet_reports : reports
    users ||--o{ sightings : reports
    users ||--o{ notifications : "notifiable (morph user)"

    breeds |o--o{ pets : "breed_id + species"
    breeds |o--o{ pet_reports : "breed_id + species"
    characteristics ||--o{ pet_characteristics : catalog
    characteristics ||--o{ report_characteristics : catalog

    pets ||--o{ pet_characteristics : has
    pets ||--o{ pet_photos : has
    pets |o--o{ pet_reports : "lost: pet_id + user_id + species"

    pet_reports ||--o{ report_characteristics : snapshot
    pet_reports ||--o{ report_photos : "apenas found|sighting"
    pet_reports ||--o{ sightings : "apenas kind=lost"
    sightings ||--o| sighting_photos : has
    pet_reports ||--o{ matches : "lado lost"
    pet_reports ||--o{ matches : "lado candidate (found|sighting)"
    matches ||--o{ match_actions : auditoria
    matches |o--o| pet_reports : resolved_match_id
    pet_reports ||--o{ report_status_changes : auditoria
    matches |o--o{ report_status_changes : match_id
    pet_reports ||--o{ matching_runs : execucoes
    pet_reports ||--o{ report_reminders : "lembretes enviados"

    users {
        ulid id PK
        text name
        text email "unico entre nao apagados"
        text password
        timestamptz deleted_at
    }
    personal_access_tokens {
        bigint id PK
        text tokenable_type
        ulid tokenable_id
        varchar token UK
        timestamptz expires_at
    }
    user_devices {
        ulid id PK
        ulid user_id FK
        bigint personal_access_token_id FK,UK
        text platform
        text push_token "unico se nao nulo"
    }
    password_reset_codes {
        bigint id PK
        ulid user_id FK,UK
        text code_hash
        smallint attempts
    }
    user_notification_settings {
        ulid user_id PK,FK
        boolean push_match_found
        boolean nearby_enabled
        smallint nearby_radius_km
        geography home_location
        boolean reminders_enabled
    }
    breeds {
        bigint id PK
        text species
        text slug
        text name
    }
    characteristics {
        bigint id PK
        text slug UK
        text category
        text label
        text species
        boolean is_matchable
    }
    pets {
        ulid id PK
        ulid user_id FK
        text name
        text species
        text breed_status
        bigint breed_id FK
        text sex
        text size
        jsonb colors
        date birth_date
        timestamptz deleted_at
    }
    pet_characteristics {
        ulid pet_id PK,FK
        bigint characteristic_id PK,FK
    }
    pet_photos {
        ulid id PK
        ulid pet_id FK
        smallint position
        text status
    }
    pet_reports {
        ulid id PK
        text kind
        text status
        ulid user_id FK
        ulid pet_id FK
        text species
        text breed_status
        bigint breed_id FK
        text age_group
        geography location "exata, privada"
        geography public_location "aproximada, publica"
        timestamptz occurred_at
        timestamptz refreshed_at
        text resolution
        ulid resolved_match_id FK
        integer matching_version
        timestamptz deleted_at
    }
    report_characteristics {
        ulid pet_report_id PK,FK
        bigint characteristic_id PK,FK
    }
    report_photos {
        ulid id PK
        ulid pet_report_id FK
        smallint position
    }
    sightings {
        ulid id PK
        ulid pet_report_id FK
        ulid user_id FK
        geography location
        timestamptz occurred_at
    }
    sighting_photos {
        ulid id PK
        ulid sighting_id FK
    }
    matches {
        ulid id PK
        ulid lost_report_id FK
        ulid candidate_report_id FK
        text status
        numeric raw_score
        numeric quality_multiplier
        numeric score
        jsonb score_breakdown
        text explanation
        text dismiss_reason
    }
    match_actions {
        bigint id PK
        ulid match_id FK
        text action
        text from_status
        text to_status
        text actor_type
        text reason
    }
    report_status_changes {
        bigint id PK
        ulid pet_report_id FK
        text from_status
        text to_status
        text reason
        ulid match_id FK
    }
    matching_runs {
        bigint id PK
        ulid pet_report_id FK
        integer input_version
        text status
    }
    report_reminders {
        ulid pet_report_id PK,FK
        smallint threshold_days PK
    }
    notifications {
        uuid id PK
        text type
        text notifiable_type
        ulid notifiable_id
        jsonb data
        timestamptz read_at
    }
```

(Na notação Mermaid, `ulid` quer dizer `char(26)`. A tabela `failed_jobs` não tem relação com o domínio e fica fora do diagrama.)

### 2.2 Cardinalidades e `on delete`

| Relação | Cardinalidade | On delete | Motivo |
|---|---|---|---|
| pets → users (`user_id`) | N:1 | RESTRICT | Usuário não é apagado fisicamente: excluir a conta é anonimizar + soft delete (§4.21). |
| pet_reports → users | N:1 | RESTRICT | Mesmo motivo. Os registros servem de evidência para outras pessoas. |
| pet_reports → pets (`pet_id, user_id, species`) | N:1, opcional | RESTRICT, ON UPDATE RESTRICT | FK composta (§4.10). Garante que só se registra como `lost` um pet próprio e que a espécie bate. |
| pets/pet_reports → breeds (`breed_id, species`) | N:1, opcional | RESTRICT | FK composta: a raça pertence à espécie. Raças são desativadas, nunca apagadas. |
| pivôs → dono | N:1 | CASCADE | O pivô não tem sentido sem o pai. |
| pivôs → characteristics | N:1 | RESTRICT | O catálogo é desativado, não apagado. |
| pet_photos / sighting_photos → dono | N:1 | CASCADE | A foto não tem sentido sem o pai. O arquivo é removido por job. |
| report_photos → pet_reports (`pet_report_id, pet_report_kind`) | N:1 | CASCADE; ON UPDATE CASCADE | FK composta. Só `found`/`sighting` têm foto própria (03b §40). O CASCADE propaga a promoção `sighting→found`. |
| sightings → pet_reports (`pet_report_id, pet_report_kind='lost'`) | N:1 | RESTRICT | FK composta: avistamento só existe em registro `lost`. |
| matches → pet_reports (dois lados) | N:1 ×2 | RESTRICT; o lado candidato tem ON UPDATE CASCADE | FKs compostas com `kind` (§4.13). |
| pet_reports.resolved_match_id → matches | N:1, opcional | RESTRICT | Referência circular, adicionada numa migration posterior (§8). |
| match_actions → matches | N:1 | RESTRICT | Auditoria. Match nunca é apagado (D3). |
| report_status_changes → pet_reports / matches | N:1 | RESTRICT | Auditoria. |
| matching_runs → pet_reports | N:1 | RESTRICT | Log operacional. Linhas antigas são podadas (§4.18). |
| report_reminders → pet_reports | N:1 | CASCADE | Marcador técnico de idempotência. |
| user_devices → personal_access_tokens | 1:1 | CASCADE | Logout ou expiração do token desliga o push daquele aparelho sem código extra. |
| user_devices, password_reset_codes, user_notification_settings → users | N:1 / 1:1 | CASCADE | Dados técnicos da conta. |

### 2.3 Desnormalizações

Cada uma tem um motivo e um mecanismo que a mantém consistente.

| Desnormalização | Consulta que atende | Como fica consistente |
|---|---|---|
| Atributos do animal (`species`, `breed_status`, `breed_id`, `sex`, `size`, `colors`, `color_note`) e `report_characteristics` copiados do pet para o registro `lost` | O matching compara registro × registro, sem join com `pets`. | Cópia na criação. Enquanto o registro está aberto, o `PATCH /pets` atualiza a cópia **na mesma transação** e incrementa `matching_version` (03b §25). O `PATCH /reports` não edita atributos de um `lost`. Depois que o registro fecha, a cópia congela de propósito, como histórico. A FK composta impede que a espécie divirja. |
| `pet_reports.status` repete `kind` enquanto o registro está aberto | Vocabulário de estados do founder | `CHECK (status = kind OR status IN ('resolved','cancelled'))`. |
| `matches.lost_report_kind` / `candidate_report_kind`, `sightings.pet_report_kind`, `report_photos.pet_report_kind` | Alvo das FKs compostas que garantem no banco o tipo certo do registro pai | CHECK fixa o valor; ON UPDATE CASCADE onde o tipo pode mudar (`sighting→found`). |
| `pet_reports.public_location`, derivada de `location` | Mapa, lista e distância pública sem expor o ponto exato | Recalculada na mesma instrução que grava `location` (§6). O teste de contrato verifica que a distância entre as duas fica entre 50 e 150 m. |

---

## 3. Enums

### 3.1 Por que `text` + CHECK + PHP backed enum, e não o enum nativo do PG

1. Um valor de enum nativo **não pode ser removido**. Um valor novo (`ALTER TYPE … ADD VALUE`) não pode ser usado na mesma transação, e as migrations do Laravel no pgsql rodam em transação.
2. Trocar um CHECK é barato, transacional e reversível: `DROP CONSTRAINT`, depois `ADD CONSTRAINT … NOT VALID` e `VALIDATE CONSTRAINT`. Exemplo: acrescentar `other` em `species`.
3. No pgsql, o `->enum()` do Blueprint já gera `varchar + check`, mas com nome automático. Aqui o CHECK é escrito à mão para ter **nome estável**.
4. O PHP enum dá o tipo no código, o `label()` em pt-BR (lido por `GET /catalogs`) e a regra `Rule::enum()`. O teste de contrato (§12.3) compara os `cases()` com o CHECK lido em `pg_constraint`, então os dois não divergem.

### 3.2 Valores

| Enum PHP | Coluna(s) | Valores | Nota |
|---|---|---|---|
| `Species` | pets, pet_reports, breeds, characteristics | `dog`, `cat` | **Sem `other` na fase 1.** O contrato 03 Q3 propõe o mesmo. |
| `Sex` | pets, pet_reports | `male`, `female`, `unknown` | |
| `Size` | pets (NOT NULL), pet_reports (NULL em found/sighting) | `small`, `medium`, `large` | Ordinal: `rank()` 1..3 serve à regra "um nível de diferença = 4 pts" (D6). |
| `BreedStatus` | pets, pet_reports | `known`, `mixed`, `unknown` | §3.3 |
| `AgeGroup` | pet_reports | `puppy`, `adult`, `senior`, `unknown` | Em `lost`, calculado de `pets.birth_date` na cópia; sem data, vale `unknown`. |
| `ColorToken` | elementos de `colors` | `black`, `white`, `brown`, `caramel`, `golden`, `gray`, `cream`, `orange`, `brindle`, `spotted`, `tricolor` | §3.4 |
| `ReportKind` | pet_reports.kind (+ colunas `*_kind`) | `lost`, `found`, `sighting` | |
| `ReportStatus` | pet_reports.status, report_status_changes | `lost`, `found`, `sighting`, `resolved`, `cancelled` | Do founder. |
| `Resolution` | pet_reports.resolution | `found_by_owner`, `via_match`, `returned_to_owner`, `handed_to_shelter`, `other` | Combinações por `kind` são fixadas por CHECK (§4.10). |
| `ReportStatusReason` | report_status_changes.reason | `created`, `upgraded_to_found`, `owner_resolved`, `match_confirmed`, `owner_cancelled`, `account_deleted`, `moderation_removed` | |
| `MatchStatus` | matches.status, match_actions | `pending`, `notified`, `confirmed`, `dismissed` | Do founder. |
| `DismissReason` | matches.dismiss_reason | `not_my_pet`, `already_reunited`, `other` (pessoa) · `report_closed`, `other_match_confirmed`, `expired`, `below_threshold` (sistema) | `below_threshold` é **acréscimo** ao contrato (R4). Enums de saída podem ganhar valores (03 §1.1). |
| `MatchAction` | match_actions.action | `created`, `rescored`, `notified`, `confirmed`, `dismissed` | |
| `MatchActionReason` | match_actions.reason | `matcher_created`, `matcher_rescored`, `notification_sent`, `owner_confirmed` + os 7 valores de `DismissReason` | |
| `ActorType` | match_actions, report_status_changes | `user`, `system` | Na API: `user` → `'owner'`. |
| `CharacteristicCategory` | characteristics.category | `coat`, `marking`, `body`, `identification`, `behavior` | Reconciliação com 03d: §14. |
| `PhotoStatus` | *_photos.status | `processing`, `ready`, `failed` | |
| `DevicePlatform` | user_devices.platform | `ios`, `android` | |
| `MatchingRunStatus` | matching_runs.status | `running`, `succeeded`, `failed`, `skipped_stale` | |
| `MatchingRunTrigger` | matching_runs.trigger | `report_created`, `report_updated`, `report_refreshed`, `scheduled_reprocess`, `manual_reprocess` | |

### 3.3 Raça: "sem raça definida / mestiço"

**Decisão (alinhada ao contrato): `breed_status text NOT NULL` (`known|mixed|unknown`) + `breed_id bigint NULL`. Nenhuma linha "SRD" no catálogo.**

| `breed_status` | `breed_id` | Significado | Onde pode aparecer |
|---|---|---|---|
| `known` | obrigatório | raça conhecida | pet, registro |
| `mixed` | opcional (raça predominante: "mestiço de labrador") | SRD / mestiço | pet, registro |
| `unknown` | deve ser NULL | quem achou não sabe | **só** found/sighting (`pets_breed_status_chk` proíbe em pets) |

**Por que não usar uma linha SRD por espécie.** Com uma linha SRD, dois vira-latas teriam o mesmo `breed_id`, e a regra "mesma raça = 15 pts" (D6) daria nota máxima a dois animais que não têm nada em comum. A linha SRD viraria um caso especial no código inteiro. Com `breed_status`, a regra de D6 sai direta:
- ambos `known` com o mesmo id → 15 pts;
- qualquer lado `mixed` ou `unknown` → 8 pts;
- ambos `known` com ids diferentes → −10 pts.

### 3.4 Cor

**Decisão (alinhada ao contrato).**
- `colors jsonb NOT NULL`: array de 1 a 3 tokens de `ColorToken`. Os 11 tokens incluem três padrões de uso comum no Brasil: `brindle` (tigrado), `spotted` (malhado/pintado) e `tricolor`.
- `color_note text NULL`: texto livre, até 120 caracteres.

**Como entra no matching.** O matching compara só `colors`, por Jaccard sobre os tokens (D6). O `color_note` é exibido, nunca pontuado.

**O que fica no catálogo de características.** Os padrões que não estão nos tokens: `tabby` (rajado de gato), `tortoiseshell` (escaminha), `tuxedo` (frajola), `pointed` (tipo siamês), `merle`, além do tipo de pelo. Assim cada padrão vive num só lugar e não é pontuado duas vezes.

**Por que `jsonb` e não `text[]` nem tabela de junção.**
- O cast `'array'` do Eloquent funciona sem código extra, e o CHECK garante formato e vocabulário.
- Uma tabela de junção custaria um join no caminho quente do matching sem ganho de consulta: nenhuma consulta filtra por cor. Por isso também **não há índice em `colors`**.
- O CHECK não impede repetição (`["black","black"]` passa). O contrato exige "tokens distintos", e o FormRequest valida isso.

---

## 4. DDL alvo por tabela

O worker traduz cada bloco numa migration Laravel. Usa o Blueprint onde ele expressa o que está escrito, e `DB::statement` para geography, CHECKs nomeados, índices parciais, FKs compostas, a unique DEFERRABLE e os triggers.

Abreviações nos blocos:
- `TS` = `created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()`
- `ULID` = `char(26)`

### 4.0 Extensão e função auxiliar

```sql
CREATE EXTENSION IF NOT EXISTS postgis;  -- no-op: quem cria é o init script do compose, como superusuário (§8.2)

CREATE FUNCTION forbid_mutation() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'table % is append-only: % refused', TG_TABLE_NAME, TG_OP;
END $$;
```

### 4.1 `users`

```sql
CREATE TABLE users (
  id                char(26) PRIMARY KEY,
  name              text NOT NULL CONSTRAINT users_name_len_chk CHECK (char_length(name) BETWEEN 1 AND 120),
  email             text NOT NULL CONSTRAINT users_email_lower_chk CHECK (email = lower(email)),
  email_verified_at timestamptz NULL,
  password          text NOT NULL,
  TS,
  deleted_at        timestamptz NULL
);
CREATE UNIQUE INDEX users_email_active_uq ON users (email) WHERE deleted_at IS NULL;  -- login e registro
```
- Não há `remember_token`, porque não há sessão.
- A exclusão de conta (`DeleteAccountJob`, 03 §2) faz:
  - `name='Usuário removido'`, `email='deleted+{id}@invalid.local'`, senha aleatória, `deleted_at=now()`;
  - tokens e dispositivos apagados;
  - registros abertos cancelados (`account_deleted`) e matches abertos descartados (`report_closed`);
  - fotos apagadas e pets em soft delete.
- O índice parcial permite criar uma conta nova com o mesmo e-mail.

### 4.2 `personal_access_tokens` (stub do Sanctum)

- Publicar o stub do Sanctum 4. Trocar `morphs('tokenable')` por `ulidMorphs('tokenable')` e `timestamp` por `timestampTz`. Nada mais muda.
- Com o morph map, `tokenable_type = 'user'`.
- O índice em `expires_at` serve o `sanctum:prune-expired` (D7). Se o stub da versão instalada não tiver esse índice, o worker cria `personal_access_tokens_expires_at_idx` e registra no PR.

### 4.3 `user_devices`

```sql
CREATE TABLE user_devices (
  id                        char(26) PRIMARY KEY,
  user_id                   char(26) NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  personal_access_token_id  bigint NOT NULL REFERENCES personal_access_tokens(id) ON DELETE CASCADE,
  platform                  text NOT NULL CONSTRAINT user_devices_platform_chk CHECK (platform IN ('ios','android')),
  device_name               text NULL CONSTRAINT user_devices_name_len_chk CHECK (char_length(device_name) <= 100),
  push_token                text NULL CONSTRAINT user_devices_push_token_len_chk CHECK (char_length(push_token) <= 255),
  app_version               text NULL CONSTRAINT user_devices_app_version_len_chk CHECK (char_length(app_version) <= 40),
  last_seen_at              timestamptz NOT NULL DEFAULT now(),
  TS,
  CONSTRAINT user_devices_token_uq UNIQUE (personal_access_token_id)
);
CREATE UNIQUE INDEX user_devices_push_token_uq ON user_devices (push_token) WHERE push_token IS NOT NULL;
CREATE INDEX user_devices_user_idx ON user_devices (user_id);  -- envio de push: aparelhos de um usuário
```
- Um aparelho corresponde a um token (D4). O `push_token` (o `expoPushToken` da API) nunca volta numa resposta (03d).
- Se o mesmo push token chegar com outro token de acesso (re-login), a mesma transação limpa (`NULL`) o `push_token` da linha antiga e o grava na nova.

### 4.4 `password_reset_codes`

```sql
CREATE TABLE password_reset_codes (
  id                      bigint PRIMARY KEY,
  user_id                 char(26) NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  code_hash               text NOT NULL,
  code_expires_at         timestamptz NOT NULL,
  attempts                smallint NOT NULL DEFAULT 0 CONSTRAINT password_reset_codes_attempts_chk CHECK (attempts BETWEEN 0 AND 5),
  verified_at             timestamptz NULL,
  reset_token_hash        text NULL,
  reset_token_expires_at  timestamptz NULL,
  TS,
  CONSTRAINT password_reset_codes_user_uq UNIQUE (user_id),
  CONSTRAINT password_reset_codes_token_pair_chk CHECK ((reset_token_hash IS NULL) = (reset_token_expires_at IS NULL)),
  CONSTRAINT password_reset_codes_token_after_verify_chk CHECK (reset_token_hash IS NULL OR verified_at IS NOT NULL)
);
```
- Só um fluxo ativo por usuário: um pedido novo substitui a linha (upsert por `user_id`), e a linha é apagada ao concluir.
- E-mail desconhecido não cria linha.
- O CHECK de `attempts` torna impossível uma 6ª tentativa.
- A tabela tem no máximo uma linha por usuário. A poda das expiradas roda junto com o `sanctum:prune-expired`, sem índice próprio.

### 4.5 `user_notification_settings`

As colunas seguem `NotificationSettings` (03d) e as regras de 03a.

```sql
CREATE TABLE user_notification_settings (
  user_id               char(26) PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  push_match_found      boolean NOT NULL DEFAULT true,
  push_match_confirmed  boolean NOT NULL DEFAULT true,
  push_sightings        boolean NOT NULL DEFAULT true,
  push_reminders        boolean NOT NULL DEFAULT true,
  push_lost_nearby      boolean NOT NULL DEFAULT true,
  nearby_enabled        boolean NOT NULL DEFAULT false,
  nearby_radius_km      smallint NOT NULL DEFAULT 5 CONSTRAINT uns_radius_chk CHECK (nearby_radius_km BETWEEN 1 AND 50),
  home_location         geography(Point,4326) NULL,
  reminders_enabled     boolean NOT NULL DEFAULT true,
  TS,
  CONSTRAINT uns_nearby_needs_location_chk CHECK (NOT nearby_enabled OR home_location IS NOT NULL)
);
CREATE INDEX uns_home_location_gist ON user_notification_settings USING gist (home_location) WHERE nearby_enabled;
```
- A linha é criada junto com o usuário. No model: `primaryKey='user_id'`, `incrementing=false`, `keyType='string'`.
- **O que cada opção controla (03a §Notificações):**
  - `push_*` controla só o push. A notificação in-app de `match_found`, `match_confirmed` e `sighting_reported` é sempre gravada.
  - `nearby_enabled` liga ou desliga o alerta de proximidade nos dois canais.
  - `reminders_enabled` liga ou desliga o lembrete nos dois canais.
- O worker confere os padrões contra a tabela de 03a. **Se 03a disser outra coisa, 03a ganha** e este bloco é corrigido.
- `home_location` é privada. Nunca sai em resource de outra pessoa.

### 4.6 `breeds`

```sql
CREATE TABLE breeds (
  id          bigint PRIMARY KEY,
  species     text NOT NULL CONSTRAINT breeds_species_chk CHECK (species IN ('dog','cat')),
  slug        text NOT NULL CONSTRAINT breeds_slug_chk CHECK (slug ~ '^[a-z0-9_]+$'),
  name        text NOT NULL CONSTRAINT breeds_name_len_chk CHECK (char_length(name) BETWEEN 1 AND 80),
  is_active   boolean NOT NULL DEFAULT true,
  sort_order  smallint NOT NULL DEFAULT 0,
  TS,
  CONSTRAINT breeds_species_slug_uq UNIQUE (species, slug),   -- seeder idempotente; seletor por espécie
  CONSTRAINT breeds_id_species_uq UNIQUE (id, species)        -- alvo das FKs compostas
);
```

### 4.7 `characteristics`

```sql
CREATE TABLE characteristics (
  id            bigint PRIMARY KEY,
  slug          text NOT NULL CONSTRAINT characteristics_slug_chk CHECK (slug ~ '^[a-z0-9_]+$'),
  category      text NOT NULL CONSTRAINT characteristics_category_chk CHECK (category IN ('coat','marking','body','identification','behavior')),
  label         text NOT NULL CONSTRAINT characteristics_label_len_chk CHECK (char_length(label) BETWEEN 1 AND 80),
  species       text NULL CONSTRAINT characteristics_species_chk CHECK (species IN ('dog','cat')),  -- NULL = as duas
  is_matchable  boolean NOT NULL DEFAULT true,
  is_active     boolean NOT NULL DEFAULT true,
  sort_order    smallint NOT NULL DEFAULT 0,
  TS,
  CONSTRAINT characteristics_slug_uq UNIQUE (slug)
);
```
- `behavior` tem `is_matchable = false`: "medroso" e "dócil" mudam com o estresse da perda. O Jaccard de D6 usa só as características com `is_matchable`.
- O FormRequest valida se a característica é compatível com a espécie.
- Na API: `slug` vira `key`, e `species NULL` vira `["dog","cat"]` (§14).

### 4.8 `pets`

```sql
CREATE TABLE pets (
  id                    char(26) PRIMARY KEY,
  user_id               char(26) NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
  name                  text NOT NULL CONSTRAINT pets_name_len_chk CHECK (char_length(btrim(name)) BETWEEN 1 AND 60),
  species               text NOT NULL CONSTRAINT pets_species_chk CHECK (species IN ('dog','cat')),
  breed_status          text NOT NULL CONSTRAINT pets_breed_status_chk CHECK (breed_status IN ('known','mixed')),
  breed_id              bigint NULL,
  sex                   text NOT NULL CONSTRAINT pets_sex_chk CHECK (sex IN ('male','female','unknown')),
  size                  text NOT NULL CONSTRAINT pets_size_chk CHECK (size IN ('small','medium','large')),
  colors                jsonb NOT NULL,
  color_note            text NULL CONSTRAINT pets_color_note_len_chk CHECK (char_length(color_note) <= 120),
  birth_date            date NULL,
  birth_date_estimated  boolean NOT NULL DEFAULT false,
  notes                 text NULL CONSTRAINT pets_notes_len_chk CHECK (char_length(notes) <= 1000),
  TS,
  deleted_at            timestamptz NULL,
  CONSTRAINT pets_breed_fk FOREIGN KEY (breed_id, species) REFERENCES breeds (id, species) ON DELETE RESTRICT,
  CONSTRAINT pets_breed_known_chk CHECK (breed_status <> 'known' OR breed_id IS NOT NULL),
  CONSTRAINT pets_colors_chk CHECK (CASE WHEN jsonb_typeof(colors) = 'array'
      THEN jsonb_array_length(colors) BETWEEN 1 AND 3
       AND colors <@ '["black","white","brown","caramel","golden","gray","cream","orange","brindle","spotted","tricolor"]'::jsonb
      ELSE false END),
  CONSTRAINT pets_birth_date_estimated_chk CHECK (birth_date IS NOT NULL OR NOT birth_date_estimated),
  CONSTRAINT pets_id_user_species_uq UNIQUE (id, user_id, species)   -- alvo da FK composta de pet_reports
);
CREATE INDEX pets_user_created_idx ON pets (user_id, created_at DESC) WHERE deleted_at IS NULL;  -- GET /pets
```
- A regra "data de nascimento não pode estar no futuro" fica no FormRequest. Um CHECK com `current_date` não seria imutável.
- `breed_id` não tem índice próprio: o catálogo nunca é apagado e nenhuma consulta filtra por raça.
- **Trocar a espécie** de um pet que tem registro é recusado pela FK composta (ON UPDATE RESTRICT), e a API responde 409. O caso é raro e a saída é cancelar o registro e corrigir o pet. Fica registrado para o `fft-api-designer`.
- Apagar um pet com `lost` aberto dá 409 `pet.has_open_report` (03b §26). A action confere isso sob `lockForUpdate`. Soft delete é um UPDATE, então nenhuma FK protege esse caso.

### 4.9 Fotos: `pet_photos`, `report_photos`, `sighting_photos`

As três tabelas têm a mesma forma, servidas por um único `ProcessPhotoJob` e uma trait `HasPhotos`.

```sql
CREATE TABLE pet_photos (
  id              char(26) PRIMARY KEY,
  pet_id          char(26) NOT NULL REFERENCES pets(id) ON DELETE CASCADE,
  position        smallint NOT NULL CONSTRAINT pet_photos_position_chk CHECK (position BETWEEN 0 AND 4),
  status          text NOT NULL DEFAULT 'processing' CONSTRAINT pet_photos_status_chk CHECK (status IN ('processing','ready','failed')),
  disk            text NOT NULL,
  tmp_path        text NULL,
  path            text NULL,
  thumbnail_path  text NULL,
  width           integer NULL CONSTRAINT pet_photos_width_chk CHECK (width > 0),
  height          integer NULL CONSTRAINT pet_photos_height_chk CHECK (height > 0),
  size_bytes      integer NULL CONSTRAINT pet_photos_size_chk CHECK (size_bytes > 0),
  failure_reason  text NULL CONSTRAINT pet_photos_failure_len_chk CHECK (char_length(failure_reason) <= 500),
  TS,
  CONSTRAINT pet_photos_position_uq UNIQUE (pet_id, position) DEFERRABLE INITIALLY DEFERRED,
  CONSTRAINT pet_photos_ready_chk CHECK (status <> 'ready' OR (path IS NOT NULL AND thumbnail_path IS NOT NULL)),
  CONSTRAINT pet_photos_processing_chk CHECK (status <> 'processing' OR tmp_path IS NOT NULL)
);
```

**`report_photos`.** A mesma forma, com estas diferenças:
- colunas `pet_report_id char(26) NOT NULL` e `pet_report_kind text NOT NULL CONSTRAINT report_photos_kind_chk CHECK (pet_report_kind IN ('found','sighting'))`;
- `CONSTRAINT report_photos_report_fk FOREIGN KEY (pet_report_id, pet_report_kind) REFERENCES pet_reports (id, kind) ON DELETE CASCADE ON UPDATE CASCADE`;
- constraints com nomes `report_photos_*`.

Registros `lost` usam as fotos do pet. O banco recusa `report_photos` num `lost`, e a API responde 409 `report.photos_managed_by_pet` (03b §40).

**`sighting_photos`.** `sighting_id char(26) NOT NULL REFERENCES sightings(id) ON DELETE CASCADE` e `CHECK (position = 0)`: uma foto por avistamento (D2; `photo` em 03d).

Regras comuns:
- **O limite de 5 fotos (D8) é garantido pelo banco:** `position` vai de 0 a 4 e `(dono, position)` é UNIQUE. A unique é **DEFERRABLE INITIALLY DEFERRED** para que a reordenação (`PUT …/photos/order`) e a recompactação depois de um DELETE não colidam no meio da transação.
- A unique `(dono, position)` também serve de índice da FK e da listagem ordenada.
- Não há soft delete. O DELETE apaga a linha, e o `DeletePhotoFilesJob` (`afterCommit`) apaga os arquivos. O `PruneOrphanPhotosJob` (03 §2) apaga arquivos temporários com mais de 24 h que não têm linha.

### 4.10 `pet_reports`

```sql
CREATE TABLE pet_reports (
  id                    char(26) PRIMARY KEY,
  kind                  text NOT NULL CONSTRAINT pet_reports_kind_chk CHECK (kind IN ('lost','found','sighting')),
  status                text NOT NULL CONSTRAINT pet_reports_status_chk CHECK (status IN ('lost','found','sighting','resolved','cancelled')),
  user_id               char(26) NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
  pet_id                char(26) NULL,
  species               text NOT NULL CONSTRAINT pet_reports_species_chk CHECK (species IN ('dog','cat')),
  breed_status          text NOT NULL CONSTRAINT pet_reports_breed_status_chk CHECK (breed_status IN ('known','mixed','unknown')),
  breed_id              bigint NULL,
  sex                   text NOT NULL CONSTRAINT pet_reports_sex_chk CHECK (sex IN ('male','female','unknown')),
  size                  text NULL CONSTRAINT pet_reports_size_chk CHECK (size IN ('small','medium','large')),
  age_group             text NOT NULL DEFAULT 'unknown' CONSTRAINT pet_reports_age_group_chk CHECK (age_group IN ('puppy','adult','senior','unknown')),
  colors                jsonb NOT NULL,
  color_note            text NULL CONSTRAINT pet_reports_color_note_len_chk CHECK (char_length(color_note) <= 120),
  location              geography(Point,4326) NOT NULL,   -- exata; privada (dono + matching)
  public_location       geography(Point,4326) NOT NULL,   -- aproximada; tudo o que é público (§6)
  location_note         text NULL CONSTRAINT pet_reports_location_note_len_chk CHECK (char_length(location_note) <= 160),  -- público
  description           text NULL CONSTRAINT pet_reports_description_len_chk CHECK (char_length(description) <= 2000),
  circumstances         text NULL CONSTRAINT pet_reports_circumstances_len_chk CHECK (char_length(circumstances) <= 1000),
  occurred_at           timestamptz NOT NULL,
  refreshed_at          timestamptz NULL,
  resolution            text NULL,
  resolved_match_id     char(26) NULL,                    -- FK adicionada depois de matches (§8)
  resolved_at           timestamptz NULL,
  cancelled_at          timestamptz NULL,
  matching_version      integer NOT NULL DEFAULT 1 CONSTRAINT pet_reports_matching_version_chk CHECK (matching_version >= 1),
  last_matched_version  integer NULL,
  last_matched_at       timestamptz NULL,
  TS,
  deleted_at            timestamptz NULL,

  CONSTRAINT pet_reports_id_kind_uq UNIQUE (id, kind),            -- alvo das FKs compostas
  CONSTRAINT pet_reports_pet_fk FOREIGN KEY (pet_id, user_id, species)
      REFERENCES pets (id, user_id, species) ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT pet_reports_breed_fk FOREIGN KEY (breed_id, species) REFERENCES breeds (id, species) ON DELETE RESTRICT,

  CONSTRAINT pet_reports_status_kind_chk CHECK (status = kind OR status IN ('resolved','cancelled')),
  CONSTRAINT pet_reports_pet_iff_lost_chk CHECK ((kind = 'lost') = (pet_id IS NOT NULL)),
  CONSTRAINT pet_reports_lost_breed_chk CHECK (kind <> 'lost' OR breed_status <> 'unknown'),
  CONSTRAINT pet_reports_breed_known_chk CHECK (breed_status <> 'known' OR breed_id IS NOT NULL),
  CONSTRAINT pet_reports_breed_unknown_chk CHECK (breed_status <> 'unknown' OR breed_id IS NULL),
  CONSTRAINT pet_reports_lost_size_chk CHECK (kind <> 'lost' OR size IS NOT NULL),
  CONSTRAINT pet_reports_circumstances_lost_chk CHECK (kind = 'lost' OR circumstances IS NULL),
  CONSTRAINT pet_reports_colors_chk CHECK (CASE WHEN jsonb_typeof(colors) = 'array'
      THEN jsonb_array_length(colors) BETWEEN 1 AND 3
       AND colors <@ '["black","white","brown","caramel","golden","gray","cream","orange","brindle","spotted","tricolor"]'::jsonb
      ELSE false END),
  CONSTRAINT pet_reports_resolution_iff_resolved_chk CHECK ((status = 'resolved') = (resolution IS NOT NULL)),
  CONSTRAINT pet_reports_resolution_kind_chk CHECK (resolution IS NULL
      OR (kind = 'lost'  AND resolution IN ('via_match','found_by_owner'))
      OR (kind <> 'lost' AND resolution IN ('via_match','returned_to_owner','handed_to_shelter','other'))),
  CONSTRAINT pet_reports_resolved_at_chk  CHECK ((status = 'resolved')  = (resolved_at IS NOT NULL)),
  CONSTRAINT pet_reports_cancelled_at_chk CHECK ((status = 'cancelled') = (cancelled_at IS NOT NULL)),
  CONSTRAINT pet_reports_resolved_match_chk CHECK ((resolution IS NOT DISTINCT FROM 'via_match') = (resolved_match_id IS NOT NULL)),
  CONSTRAINT pet_reports_occurred_chk CHECK (occurred_at <= created_at + interval '10 minutes'),
  CONSTRAINT pet_reports_refreshed_chk CHECK (refreshed_at IS NULL OR refreshed_at >= occurred_at)
);

-- Um só lost aberto por pet (03b §30: 409 report.already_open_for_pet)
CREATE UNIQUE INDEX pet_reports_one_open_lost_per_pet_uq
  ON pet_reports (pet_id) WHERE status = 'lost' AND deleted_at IS NULL;

-- Mapa e lista próxima (§9.1, §9.2): só o ponto aproximado, só registros abertos
CREATE INDEX pet_reports_public_location_open_gist
  ON pet_reports USING gist (public_location)
  WHERE status IN ('lost','found','sighting') AND deleted_at IS NULL;

-- Busca de candidatos do matching (§9.3): ponto exato, só registros abertos
CREATE INDEX pet_reports_location_open_gist
  ON pet_reports USING gist (location)
  WHERE status IN ('lost','found','sighting') AND deleted_at IS NULL;

-- GET /me/reports + índice da FK user_id
CREATE INDEX pet_reports_user_created_idx ON pet_reports (user_id, created_at DESC);

-- openReport / histórico do pet + índice da FK composta do pet
CREATE INDEX pet_reports_pet_created_idx ON pet_reports (pet_id, created_at DESC) WHERE pet_id IS NOT NULL;

-- Lembretes de perdidos antigos (§9.4): o relógio reinicia com refreshed_at
CREATE INDEX pet_reports_open_lost_clock_idx
  ON pet_reports ((COALESCE(refreshed_at, occurred_at))) WHERE status = 'lost' AND deleted_at IS NULL;

-- Reprocessamento: registros abertos cujo matching está atrasado em relação aos dados (§9.6)
CREATE INDEX pet_reports_rematch_due_idx
  ON pet_reports (updated_at)
  WHERE status IN ('lost','found','sighting') AND deleted_at IS NULL
    AND last_matched_version IS DISTINCT FROM matching_version;
```

Observações:

- **`kind` ao lado de `status`.** Depois de `resolved`/`cancelled`, o `status` perde o tipo do registro. O match precisa saber de que lado está o `lost`, e o `GET /me/reports` lista também os encerrados. `kind` só muda em `upgrade-to-found`.
- **Por que não há índice simples em `status`, `created_at` ou `occurred_at`.**
  - `status` tem 5 valores, e as consultas quentes já passam pelos índices parciais, que embutem o status.
  - Mapa e lista ordenam por `occurred_at` ou por distância **dentro do raio** que o GiST já limitou, então um btree em `occurred_at` não seria escolhido.
  - Cada índice acima atende a uma consulta. Nenhum outro é criado sem EXPLAIN (§12.2).
- `breed_id` e `resolved_match_id` não têm índice: apontam para linhas que nunca são apagadas.
- **`matching_version`.** A action incrementa o valor quando muda `location`, `occurred_at`, os atributos do animal ou as características, e também em `refresh` e em `upgrade-to-found` (03 §2). Mudar só `description`, `location_note` ou `circumstances` não incrementa.
  - O `MatchReportJob(report_id, version)` termina como `skipped_stale` se o registro já estiver numa versão mais nova.
  - Quando o job termina com sucesso, grava `last_matched_version` e `last_matched_at`.
- **`refreshed_at`** ("ainda estou procurando", 03b §36): a mesma transação apaga as linhas de `report_reminders` do registro, para o ciclo de lembretes recomeçar, e incrementa `matching_version`.
- **Sem coluna de idempotência:** o contrato 03 §1.8 guarda a `Idempotency-Key` no Redis com o hash do corpo e repete a resposta original. Isso faz mais do que uma unique no banco faria (§10, R10).

### 4.11 `pet_characteristics` e `report_characteristics`

```sql
CREATE TABLE pet_characteristics (
  pet_id             char(26) NOT NULL REFERENCES pets(id) ON DELETE CASCADE,
  characteristic_id  bigint NOT NULL REFERENCES characteristics(id) ON DELETE RESTRICT,
  created_at         timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT pet_characteristics_pk PRIMARY KEY (pet_id, characteristic_id)
);
CREATE TABLE report_characteristics (
  pet_report_id      char(26) NOT NULL REFERENCES pet_reports(id) ON DELETE CASCADE,
  characteristic_id  bigint NOT NULL REFERENCES characteristics(id) ON DELETE RESTRICT,
  created_at         timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT report_characteristics_pk PRIMARY KEY (pet_report_id, characteristic_id)
);
```
- A PK serve à FK do dono.
- `characteristic_id` não tem índice: nenhuma consulta filtra por característica, e o catálogo nunca é apagado.
- O limite de 0 a 20 itens fica no FormRequest (03b).

### 4.12 `sightings` ("vi ESTE pet perdido", D2)

```sql
CREATE TABLE sightings (
  id               char(26) PRIMARY KEY,
  pet_report_id    char(26) NOT NULL,
  pet_report_kind  text NOT NULL DEFAULT 'lost' CONSTRAINT sightings_report_kind_chk CHECK (pet_report_kind = 'lost'),
  user_id          char(26) NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
  location         geography(Point,4326) NOT NULL,
  occurred_at      timestamptz NOT NULL,             -- seenAt na API
  note             text NULL CONSTRAINT sightings_note_len_chk CHECK (char_length(note) <= 1000),
  hidden_at        timestamptz NULL,                 -- o dono do lost ocultou
  TS,
  deleted_at       timestamptz NULL,                 -- o autor retirou
  CONSTRAINT sightings_report_fk FOREIGN KEY (pet_report_id, pet_report_kind)
      REFERENCES pet_reports (id, kind) ON DELETE RESTRICT,
  CONSTRAINT sightings_occurred_chk CHECK (occurred_at <= created_at + interval '10 minutes')
);
CREATE INDEX sightings_report_occurred_idx ON sightings (pet_report_id, occurred_at DESC) WHERE deleted_at IS NULL;  -- linha do tempo + sightingsCount
CREATE INDEX sightings_user_idx ON sightings (user_id, created_at DESC);                                            -- "meus avistamentos" + FK
CREATE INDEX sightings_location_gist ON sightings USING gist (location);                                            -- D5 (R7)
```
- Para criar um avistamento, o registro precisa ter `status = 'lost'`. A action confere isso sob `FOR SHARE`.
- **Divergência registrada (R7):** o GiST de `sightings.location` não atende a nenhuma consulta da fase 1. Ele existe só para cumprir a D5.

### 4.13 `matches` (armazenamento do matching)

```sql
CREATE TABLE matches (
  id                     char(26) PRIMARY KEY,
  lost_report_id         char(26) NOT NULL,
  lost_report_kind       text NOT NULL DEFAULT 'lost' CONSTRAINT matches_lost_kind_chk CHECK (lost_report_kind = 'lost'),
  candidate_report_id    char(26) NOT NULL,
  candidate_report_kind  text NOT NULL CONSTRAINT matches_candidate_kind_chk CHECK (candidate_report_kind IN ('found','sighting')),
  status                 text NOT NULL DEFAULT 'pending' CONSTRAINT matches_status_chk CHECK (status IN ('pending','notified','confirmed','dismissed')),
  raw_score              numeric(5,2) NOT NULL CONSTRAINT matches_raw_score_chk CHECK (raw_score BETWEEN 0 AND 100),   -- soma dos points, limitada a [0,100]
  quality_multiplier     numeric(3,2) NOT NULL CONSTRAINT matches_quality_chk CHECK (quality_multiplier BETWEEN 0.70 AND 1.00),
  score                  numeric(5,2) NOT NULL CONSTRAINT matches_score_chk CHECK (score BETWEEN 0 AND 100),           -- raw_score × quality_multiplier
  score_breakdown        jsonb NOT NULL CONSTRAINT matches_breakdown_chk CHECK (jsonb_typeof(score_breakdown) = 'object'),
  explanation            text NOT NULL CONSTRAINT matches_explanation_len_chk CHECK (char_length(explanation) BETWEEN 1 AND 500),
  algorithm_version      text NOT NULL CONSTRAINT matches_algo_len_chk CHECK (char_length(algorithm_version) BETWEEN 1 AND 40),
  distance_m             integer NOT NULL CONSTRAINT matches_distance_chk CHECK (distance_m >= 0),  -- exato × exato; só para o score; nunca sai em resource
  scored_at              timestamptz NOT NULL,
  notified_at            timestamptz NULL,
  decided_at             timestamptz NULL,
  decided_by_id          char(26) NULL REFERENCES users(id) ON DELETE RESTRICT,
  dismiss_reason         text NULL CONSTRAINT matches_dismiss_reason_chk CHECK (dismiss_reason IN
      ('not_my_pet','already_reunited','other','report_closed','other_match_confirmed','expired','below_threshold')),
  TS,
  CONSTRAINT matches_lost_fk FOREIGN KEY (lost_report_id, lost_report_kind)
      REFERENCES pet_reports (id, kind) ON DELETE RESTRICT,
  CONSTRAINT matches_candidate_fk FOREIGN KEY (candidate_report_id, candidate_report_kind)
      REFERENCES pet_reports (id, kind) ON DELETE RESTRICT ON UPDATE CASCADE,
  CONSTRAINT matches_pair_uq UNIQUE (lost_report_id, candidate_report_id),   -- deduplicação + árbitro do upsert + índice da FK lost
  CONSTRAINT matches_decided_chk CHECK ((status IN ('confirmed','dismissed')) = (decided_at IS NOT NULL)),
  CONSTRAINT matches_confirmed_by_chk CHECK (status <> 'confirmed' OR decided_by_id IS NOT NULL),
  CONSTRAINT matches_dismiss_reason_iff_chk CHECK ((status = 'dismissed') = (dismiss_reason IS NOT NULL)),
  CONSTRAINT matches_notified_at_chk CHECK (status <> 'notified' OR notified_at IS NOT NULL)
);
CREATE UNIQUE INDEX matches_one_confirmed_per_lost_uq      ON matches (lost_report_id)      WHERE status = 'confirmed';
CREATE UNIQUE INDEX matches_one_confirmed_per_candidate_uq ON matches (candidate_report_id) WHERE status = 'confirmed';
CREATE INDEX matches_lost_status_score_idx ON matches (lost_report_id, status, score DESC);   -- lista do dono do lost (§9.7)
CREATE INDEX matches_candidate_status_idx  ON matches (candidate_report_id, status);          -- encerrar o lado candidato; confirmados que quem achou vê; FK
CREATE INDEX matches_pending_created_idx   ON matches (created_at) WHERE status = 'pending';  -- expiração 30 d (§9.5)
```
- Match nunca tem soft delete nem hard delete (D3). Os estados terminais fazem esse papel.
- `algorithm_version` = `"heuristic-v1+"` seguido dos 8 primeiros caracteres hex do sha256 de `config/matching.php`. Mudar um peso ou o raio muda a versão, e o reprocessamento reescreve os matches abertos de forma rastreável. A API expõe esse valor em `scoreBreakdown.algorithmVersion`.
- O score fica guardado com 2 casas. A API mostra um inteiro (`round(score)`, 03d).

**Formato de `score_breakdown`.** É o `ScoreBreakdown` do contrato (03d) mais um bloco interno `inputs`, que a Resource remove:
```json
{
  "criteria": {
    "distance":        {"points": 19.4, "max": 25, "reason": "Visto a cerca de 2 km"},
    "breed":           {"points": 8,    "max": 15, "reason": "Um dos lados é SRD/mestiço"},
    "size":            {"points": 10,   "max": 10, "reason": "Mesmo porte (médio)"},
    "sex":             {"points": 5,    "max": 10, "reason": "Sexo não informado em um dos lados"},
    "color":           {"points": 10,   "max": 15, "reason": "Cores em comum: caramelo, branco"},
    "characteristics": {"points": 5,    "max": 15, "reason": "Em comum: coleira, orelhas caídas"},
    "time":            {"points": 8.7,  "max": 10, "reason": "2 dias depois"}
  },
  "rawScore": 66.1,
  "quality": {"multiplier": 0.90, "filledFields": 9, "totalFields": 12},
  "algorithmVersion": "heuristic-v1+3fa9c2d1",
  "inputs": {"lost": {"...valores comparados"}, "candidate": {"..."}, "distanceM": 2240}
}
```
- `inputs` guarda os valores comparados **no momento do score**. Assim a explicação continua verdadeira mesmo depois que um registro é editado, e não é preciso auditar edições de atributos (§4.20).
- Os textos em `reason` e em `explanation` arredondam a distância para 0,5 km, com piso "menos de 500 m" (03c). O score usa a distância exata.

### 4.14 `match_actions` (auditoria dos matches; só inserção)

```sql
CREATE TABLE match_actions (
  id             bigint PRIMARY KEY,
  match_id       char(26) NOT NULL REFERENCES matches(id) ON DELETE RESTRICT,
  action         text NOT NULL CONSTRAINT match_actions_action_chk CHECK (action IN ('created','rescored','notified','confirmed','dismissed')),
  from_status    text NULL CONSTRAINT match_actions_from_chk CHECK (from_status IN ('pending','notified','confirmed','dismissed')),
  to_status      text NOT NULL CONSTRAINT match_actions_to_chk CHECK (to_status IN ('pending','notified','confirmed','dismissed')),
  actor_type     text NOT NULL CONSTRAINT match_actions_actor_chk CHECK (actor_type IN ('user','system')),
  actor_user_id  char(26) NULL REFERENCES users(id) ON DELETE RESTRICT,
  reason         text NOT NULL CONSTRAINT match_actions_reason_chk CHECK (reason IN
      ('matcher_created','matcher_rescored','notification_sent','owner_confirmed',
       'not_my_pet','already_reunited','other','report_closed','other_match_confirmed','expired','below_threshold')),
  note           text NULL CONSTRAINT match_actions_note_len_chk CHECK (char_length(note) <= 500),
  score          numeric(5,2) NULL,
  created_at     timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT match_actions_actor_user_chk CHECK ((actor_type = 'user') = (actor_user_id IS NOT NULL)),
  CONSTRAINT match_actions_created_from_chk CHECK ((action = 'created') = (from_status IS NULL))
);
CREATE INDEX match_actions_match_created_idx ON match_actions (match_id, created_at);   -- linha do tempo (GET /matches/{id}) + FK
CREATE TRIGGER match_actions_append_only BEFORE UPDATE OR DELETE ON match_actions
  FOR EACH ROW EXECUTE FUNCTION forbid_mutation();
```
- O model declara `const UPDATED_AT = null`.
- Uma linha `rescored` só é gravada quando o score, a versão ou a explicação mudam de fato. O upsert ignora linhas iguais (§9.3).
- `actor_user_id` não tem índice porque usuários nunca são apagados.

### 4.15 `report_status_changes` (auditoria dos registros; só inserção)

**Decisão: uma tabela tipada por agregado, e não uma tabela de auditoria genérica.** Uma auditoria genérica (estilo `owen-it/laravel-auditing`, com diff em jsonb e `auditable_type`/`auditable_id`) perde as FKs, guarda diffs sem tipo e complica a consulta da linha do tempo. Os dois agregados com estado (registro e match) têm cada um sua tabela, com FK, CHECK e índice.

```sql
CREATE TABLE report_status_changes (
  id             bigint PRIMARY KEY,
  pet_report_id  char(26) NOT NULL REFERENCES pet_reports(id) ON DELETE RESTRICT,
  from_status    text NULL CONSTRAINT rsc_from_chk CHECK (from_status IN ('lost','found','sighting','resolved','cancelled')),
  to_status      text NOT NULL CONSTRAINT rsc_to_chk CHECK (to_status IN ('lost','found','sighting','resolved','cancelled')),
  actor_type     text NOT NULL CONSTRAINT rsc_actor_chk CHECK (actor_type IN ('user','system')),
  actor_user_id  char(26) NULL REFERENCES users(id) ON DELETE RESTRICT,
  reason         text NOT NULL CONSTRAINT rsc_reason_chk CHECK (reason IN
      ('created','upgraded_to_found','owner_resolved','match_confirmed','owner_cancelled','account_deleted','moderation_removed')),
  match_id       char(26) NULL REFERENCES matches(id) ON DELETE RESTRICT,
  note           text NULL CONSTRAINT rsc_note_len_chk CHECK (char_length(note) <= 500),   -- motivo livre do cancel/resolve (03b §33/34)
  created_at     timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT rsc_actor_user_chk CHECK ((actor_type = 'user') = (actor_user_id IS NOT NULL)),
  CONSTRAINT rsc_created_from_chk CHECK ((reason = 'created') = (from_status IS NULL)),
  CONSTRAINT rsc_match_chk CHECK ((reason = 'match_confirmed') = (match_id IS NOT NULL))
);
CREATE INDEX rsc_report_created_idx ON report_status_changes (pet_report_id, created_at);   -- linha do tempo + FK
CREATE TRIGGER report_status_changes_append_only BEFORE UPDATE OR DELETE ON report_status_changes
  FOR EACH ROW EXECUTE FUNCTION forbid_mutation();
```

### 4.16 `notifications` (database notifications do Laravel)

**Decisão: a tabela padrão do Laravel (PK uuid), com `data jsonb` em vez de `text`.**
- O `DatabaseChannel` grava sem código próprio.
- `DatabaseNotification`, `markAsRead`, `unreadNotifications` e a paginação vêm do framework.
- Uma tabela própria exigiria um canal próprio só para ganhar FKs, e uma caixa de notificações que expira não precisa delas.
- O uuid já vem do framework e é o que a API usa (03d).

```sql
CREATE TABLE notifications (
  id               uuid PRIMARY KEY,
  type             text NOT NULL,          -- databaseType(): match_found | match_confirmed | sighting_reported | lost_pet_nearby | lost_report_reminder
  notifiable_type  text NOT NULL,          -- 'user' (morph map)
  notifiable_id    char(26) NOT NULL,
  data             jsonb NOT NULL,
  read_at          timestamptz NULL,
  created_at       timestamptz NULL,
  updated_at       timestamptz NULL
);
CREATE INDEX notifications_notifiable_created_idx ON notifications (notifiable_type, notifiable_id, created_at DESC);  -- lista paginada
CREATE INDEX notifications_unread_idx ON notifications (notifiable_type, notifiable_id) WHERE read_at IS NULL;           -- contador de não lidas
CREATE INDEX notifications_created_idx ON notifications (created_at);                                                   -- expiração (§9.8)
```
- As colunas são declaradas uma a uma, **sem** `$table->morphs()`: o índice que ele cria já é coberto pelo prefixo do primeiro índice acima.
- Cada Notification implementa `databaseType()` com os valores de `NotificationType` (03d).
- Não há FK para `users`: a tabela é polimórfica no desenho do Laravel. O `DeleteAccountJob` limpa as notificações explicitamente.

### 4.17 `report_reminders` (idempotência dos lembretes)

```sql
CREATE TABLE report_reminders (
  pet_report_id    char(26) NOT NULL REFERENCES pet_reports(id) ON DELETE CASCADE,
  threshold_days   smallint NOT NULL CONSTRAINT report_reminders_threshold_chk CHECK (threshold_days BETWEEN 1 AND 365),
  sent_at          timestamptz NOT NULL DEFAULT now(),
  notification_id  uuid NULL,     -- sem FK: notificações expiram; NULL = limiar pulado no catch-up
  CONSTRAINT report_reminders_pk PRIMARY KEY (pet_report_id, threshold_days)
);
```
- O job faz `INSERT … ON CONFLICT DO NOTHING RETURNING` e só notifica, `afterCommit`, quando a linha foi inserida. Assim ele pode rodar duas vezes sem lembrete duplicado.
- **Catch-up:** um registro que já passou de vários limiares recebe **um** lembrete, o do maior limiar. Os limiares menores são gravados com `notification_id NULL`.
- **Refresh:** apaga as linhas do registro, e o ciclo recomeça a contar de `refreshed_at`.
- `nextReminderAt` (03d) é calculado como `COALESCE(refreshed_at, occurred_at) + o menor limiar de config('reminders.days') que ainda não tem linha`.

### 4.18 `matching_runs` (execuções e falhas, D6)

```sql
CREATE TABLE matching_runs (
  id                bigint PRIMARY KEY,
  pet_report_id     char(26) NOT NULL REFERENCES pet_reports(id) ON DELETE RESTRICT,
  input_version     integer NOT NULL,
  trigger           text NOT NULL CONSTRAINT matching_runs_trigger_chk CHECK (trigger IN ('report_created','report_updated','report_refreshed','scheduled_reprocess','manual_reprocess')),
  status            text NOT NULL DEFAULT 'running' CONSTRAINT matching_runs_status_chk CHECK (status IN ('running','succeeded','failed','skipped_stale')),
  algorithm_version text NOT NULL,
  job_uuid          uuid NULL,       -- liga a failed_jobs.uuid
  attempt           smallint NOT NULL DEFAULT 1 CONSTRAINT matching_runs_attempt_chk CHECK (attempt >= 1),
  started_at        timestamptz NOT NULL DEFAULT now(),
  finished_at       timestamptz NULL,
  candidates_count  integer NULL,
  created_count     integer NULL,
  updated_count     integer NULL,
  dismissed_count   integer NULL,
  error_class       text NULL,
  error_message     text NULL CONSTRAINT matching_runs_error_len_chk CHECK (char_length(error_message) <= 2000),
  CONSTRAINT matching_runs_finished_chk CHECK ((status = 'running') = (finished_at IS NULL)),
  CONSTRAINT matching_runs_error_chk CHECK ((status = 'failed') = (error_class IS NOT NULL))
);
CREATE INDEX matching_runs_report_started_idx ON matching_runs (pet_report_id, started_at DESC);  -- matching.status/lastRunAt + FK
CREATE INDEX matching_runs_status_started_idx ON matching_runs (status, started_at);              -- falhas, runs travados, poda
```
- O model declara `$timestamps = false`.
- Um run em `running` há mais de 15 min vira `failed` (`Stalled`).
- Linhas `succeeded` ou `skipped_stale` com mais de 90 dias são podadas. Esta tabela é log operacional; a auditoria fica em `match_actions`.
- **`matching.status` da API** (03d) vem da última linha do registro:
  - `running` → `running`;
  - `failed` → `failed`;
  - versão em dia (`last_matched_version = matching_version`) → `done`;
  - qualquer outro caso → `queued`.
- `lastRunAt` = `last_matched_at`.

### 4.19 `failed_jobs`

O stub padrão do Laravel (uuid unique, connection, queue, payload, exception, failed_at), com `failed_at` como `timestampTz`.

### 4.20 Auditoria mínima: decisão

**Não há colunas `created_by`/`updated_by`.**
- Só o dono escreve no que é seu, e o dono já está na linha (`user_id`).
- O que precisa de trilha é a **mudança de estado**. Ela fica em `report_status_changes` e `match_actions`, que só aceitam inserção (garantido por trigger) e registram quem, quando, de onde, para onde e por quê.
- A edição de atributos não tem histórico de versões. O que depende deles, o score, guarda a própria cópia em `score_breakdown.inputs`, e `matching_version` conta quantas vezes os dados relevantes mudaram.

### 4.21 Soft delete: onde e por quê

| Tabela | Soft delete? | Por quê |
|---|---|---|
| users | **sim** | A exclusão de conta anonimiza e grava `deleted_at`. Registros, matches e auditoria de terceiros apontam para o usuário. |
| pets | **sim** | Registros encerrados continuam apontando para o pet (03b §26). |
| pet_reports | **sim, só moderação e exclusão de conta** | O caminho do usuário é **cancelar**. Na moderação, o registro é cancelado primeiro (`moderation_removed`) e depois recebe `deleted_at`. Para quem não é o dono, um registro com soft delete responde 404 (03b). |
| sightings | **sim** | O autor retira o avistamento; o dono do `lost` só oculta (`hidden_at`). |
| matches | **não** | Os estados terminais substituem a exclusão (D3). |
| match_actions, report_status_changes | **não** | Só inserção; o trigger recusa UPDATE e DELETE. |
| *_photos, pivôs | **não** | Não têm valor histórico; o arquivo é removido por job. |
| notifications | **não** | Expiram por DELETE (D7). |
| breeds, characteristics | **não** | `is_active = false`. |
| tokens, devices, reset codes, settings, matching_runs, report_reminders | **não** | São técnicos ou efêmeros. |

---

## 5. Máquinas de estado

### 5.1 Registro (`pet_reports.status`)

É a mesma tabela de 03b. Transição inválida responde **409** `report.invalid_transition`.

| De | Para | Quem dispara | Pré-condições (sob `FOR UPDATE`) | Efeitos (mesma transação, salvo indicação) |
|---|---|---|---|---|
| — | `lost` | dono do pet | Pet próprio e não apagado. Nenhum `lost` aberto (índice parcial; se houver, 409 `report.already_open_for_pet`). | Cópia dos atributos e características do pet; `public_location` (§6); auditoria `created`. `afterCommit`: `MatchReportJob`, `NotifyNearbyUsersJob`. |
| — | `found` / `sighting` | qualquer autenticado | — | `public_location`; auditoria `created`. `afterCommit`: `MatchReportJob`. |
| `sighting` | `found` | autor | status = `sighting` | `kind` e `status` passam a `found`. Os matches e as fotos acompanham por ON UPDATE CASCADE. `matching_version`+1. Auditoria `upgraded_to_found`. |
| `lost` | `resolved` | dono (`resolve`, `found_by_owner`) | status = `lost` | `resolution`, `resolved_at`. Matches abertos → `dismissed` (`report_closed`, sistema). Auditoria `owner_resolved`. |
| `found` / `sighting` | `resolved` | autor (`resolve`: `returned_to_owner`, `handed_to_shelter` ou `other`) | status aberto | Idem. |
| `lost` + candidato | `resolved` | dono do `lost`, ao **confirmar um match** (§5.2) | os dois registros abertos | Os dois recebem `resolution='via_match'` e `resolved_match_id`. Auditoria `match_confirmed` nos dois. `afterCommit`: `MatchConfirmedNotification` para o autor do candidato. |
| aberto | `cancelled` | autor | status aberto | `cancelled_at`. Matches abertos → `dismissed` (`report_closed`). Auditoria `owner_cancelled`, com `note`. |
| aberto | `cancelled` | sistema | exclusão de conta ou moderação | Idem, com `account_deleted` ou `moderation_removed`. |
| `resolved` / `cancelled` | qualquer | **ninguém** | — | 409. A reabertura em 7 dias é a pergunta aberta de D2 e fica fora da fase 1. |

`refresh` não é transição: o status não muda. Ele grava `refreshed_at`, reinicia os lembretes e faz `matching_version`+1.

### 5.2 Match (`matches.status`)

| De | Para | Quem dispara | Pré-condições | Efeitos |
|---|---|---|---|---|
| — | `pending` | sistema (worker) | score ≥ `threshold`; os dois registros abertos (`FOR SHARE`); no máximo `max_open_per_report` matches abertos | `match_actions` `created` |
| `pending` / `notified` | (o mesmo) | sistema (reprocessamento) | o score, a versão ou a explicação mudaram | Atualiza score, breakdown e explicação; `match_actions` `rescored` |
| `pending` | `notified` | sistema (`MatchFoundNotification`, **uma por execução e por dono de `lost`**, 03 §2) | o `lost` continua aberto | Notificação in-app sempre; push se `push_match_found`; `notified_at`; `match_actions` `notified` em cada match da execução |
| `pending` / `notified` | `confirmed` | **só o dono do `lost`** | os dois registros abertos | §5.1 (os dois resolvidos). Os demais matches abertos **do `lost` e do candidato** → `dismissed` (`other_match_confirmed`, sistema), como em V4. Gravam `decided_at` e `decided_by_id`. `match_actions` `owner_confirmed`. |
| `pending` / `notified` | `dismissed` | dono do `lost` | — | `dismiss_reason` ∈ `not_my_pet`, `already_reunited`, `other`; nota opcional; `decided_at`, `decided_by_id` |
| `pending` / `notified` | `dismissed` | sistema | Registro encerrado (`report_closed`). Outro match confirmado (`other_match_confirmed`). Score abaixo do limiar, ou candidato fora do raio depois de uma edição (`below_threshold`). | `decided_at`; `match_actions` |
| `pending` | `dismissed` | sistema (de hora em hora) | `created_at` há mais de 30 dias | `dismiss_reason='expired'` |
| `confirmed` / `dismissed` | qualquer | **ninguém** | — | 409 `match.invalid_transition`. O upsert do worker não mexe nessas linhas (V1, §9.3). |

**Limitação aceita:** um match descartado por `below_threshold` não volta, mesmo que uma edição posterior faça o score subir. Estados terminais são terminais.

### 5.3 Onde cada regra é garantida

**No banco.**
- CHECKs de valores e de **coerência entre colunas**:
  - no registro: status × kind × resolution × timestamps × resolved_match_id;
  - no match: status × decided_at × dismiss_reason × notified_at.
- Índices únicos parciais: um `lost` aberto por pet; um match confirmado por lado.
- FKs compostas que garantem o tipo de registro em cada ponta.
- Triggers que impedem UPDATE e DELETE nas tabelas de auditoria.

Com isso, o banco torna impossíveis os **estados** inválidos.

**No app.**
- A **legalidade de cada transição** fica em `ReportStateMachine` / `MatchStateMachine` (03b: "única fonte", usada pela Policy e pela Action). A tabela de transições é uma constante (`from → [to]`, com o ator permitido).
- As actions (`TransitionReport`, `ConfirmMatch`, `DismissMatch`) são o único caminho que escreve `status`. `status` fica fora de `$fillable`, e um teste de arquitetura procura `->status =` fora dessas actions.
- **Não há trigger de transição no banco.** Ele duplicaria a tabela em duas linguagens, com risco de as duas divergirem, só para proteger um caminho de escrita que já é único e testado.

**Transação e locks.** A ordem é fixa para evitar deadlock:
1. `SELECT … FROM pet_reports WHERE id = ANY(:ids) ORDER BY id FOR UPDATE`
2. `SELECT … FROM matches WHERE id = :id FOR UPDATE`
3. `SELECT … FROM matches WHERE (lost_report_id = :l OR candidate_report_id = :c) AND status IN ('pending','notified') AND id <> :id ORDER BY id FOR UPDATE`
4. Validar → `UPDATE`s → `INSERT`s de auditoria → `COMMIT`. Notificações e jobs só rodam `afterCommit`.

**O worker** grava cada par numa transação curta:
1. `SELECT id, status, kind FROM pet_reports WHERE id IN (:a,:b) ORDER BY id FOR SHARE`;
2. confere de novo que os dois estão abertos;
3. faz o upsert e o commit.

O `FOR SHARE` conflita com o `FOR UPDATE` de quem confirma ou cancela. Isso fecha a corrida em que o worker criaria um `pending` sobre um registro que acabou de ser resolvido.

---

## 6. Privacidade da localização

Alinhado a V3 (01) e a 03 §1.10.

### 6.1 Decisão: duas colunas gravadas

`location` (exata) e `public_location` (aproximada), ambas `geography(Point,4326) NOT NULL` e cada uma com seu GiST parcial.

O ponto público é gravado, e não calculado na leitura, porque mapa e lista precisam **filtrar e ordenar** por ele usando índice (`ST_DWithin`, `<->`). Um ponto calculado na leitura exigiria um índice de expressão sobre uma função com segredo, o que não é viável. Gravar também garante estabilidade sem depender de recalcular do mesmo jeito.

### 6.2 Jitter estável

1. `seed = HMAC-SHA256(key = config('privacy.location_jitter_key'), msg = 'pet_report:' . id)`. O `id` é o ULID, gerado antes do INSERT. A chave vem de `LOCATION_JITTER_KEY`, separada de `APP_KEY`.
2. `u1` = primeiros 4 bytes / 2³²; `u2` = próximos 4 bytes / 2³².
3. `bearing = 360·u1`; `distance_m = sqrt(50² + u2·(150² − 50²))`. O resultado é uniforme numa **coroa de 50 a 150 m**, então o ponto público nunca coincide com o exato. Isso bate com `precisionMeters: 150` do contrato.
4. `public_location = ST_Project(location, distance_m, radians(bearing))::geography`, calculado no mesmo `INSERT`/`UPDATE` que grava `location`.

**Propriedades.**
- **Estável:** o mesmo registro tem sempre o mesmo deslocamento.
- **Resistente a média:** quando a localização muda, o ponto público se move **pelo mesmo vetor**, então várias edições não revelam o centro. O contrato fala em "determinístico por versão da localização"; esta regra é mais forte e não muda nenhum campo da API (§14, item 9).
- **Rotacionar a chave move todos os pontos.** Uma rotação é uma migração de dados planejada, nunca uma simples troca no `.env`.

`sightings` e `user_notification_settings.home_location` **não têm** ponto público: nunca são mostrados a terceiros.

### 6.3 Regras para o código

1. **Toda consulta pública filtra, ordena e mede distância sobre `public_location`.** Medir a partir de `location`, mesmo com arredondamento, permite **trilateração**: consultar de três pontos diferentes e achar o ponto exato.
2. `location` fica em `$hidden`. As coordenadas exatas só saem pelo scope `withExactCoordinates()`, usado apenas em `ReportOwnerResource` e no recurso `Sighting` (que só o dono do `lost` e o autor recebem).
3. `distanceKm` público = `ST_Distance(public_location, :viewer)`, arredondado a 0,1 km e nunca menor que 0,1 (03 §1.10).
4. `Match.distanceKm` = do ponto exato do `lost` até o ponto público do candidato (03c), calculado na leitura. A coluna `distance_m` (exato × exato) nunca sai na API.
5. A visão pública não expõe dados do autor, `pet_id` (só `pet: {id, name}` em `lost`, conforme o contrato), `location` exata, estado do matching nem contagem de matches.

---

## 7. Matriz de autorização (policies Laravel)

A autorização acontece **na aplicação**. O Laravel conecta com um único papel de banco e não existe identidade por usuário no PostgreSQL, então RLS não teria predicado útil. RLS fica **rejeitado** para este projeto. O que cabe ao banco está em §7.2.

**Legenda:** **A** = qualquer autenticado (dados aproximados) · **D** = dono/autor · **L** = dono do registro `lost` do match · **C** = autor do registro candidato · **P** = sem login · **—** = ninguém via API. Objeto alheio responde 404.

### 7.1 Matriz

| Modelo | list | view | create | update | delete | transições |
|---|---|---|---|---|---|---|
| conta (`/me`) | — | D | P (registro) | D | D (`DELETE /me`) | — |
| breeds, characteristics, `/catalogs` | P | P | — | — | — | — |
| pets | D | D | A | D | D (409 com `lost` aberto) | — |
| pet_photos | D | D; A vê pelo registro `lost` público | D | D (reordenar) | D | — |
| pet_reports abertos e resolvidos | A (mapa e lista: só abertos) | A (aproximado); D vê o ponto exato | A (`lost` só com pet próprio) | D, enquanto aberto | — (moderação via artisan) | D: cancel, resolve, upgrade-to-found, refresh |
| pet_reports cancelados ou com soft delete | — | só D | — | — | — | — |
| `/me/reports` | D (todos os status) | D | — | — | — | — |
| report_photos (`found`/`sighting`) | A com o registro | A com o registro | D, registro aberto | D | D | — |
| sightings | L (do registro) e autor | L e autor; os outros veem só `sightingsCount` | A, num `lost` aberto | autor | autor (soft) | L: ocultar |
| matches | L (todos os status); C (**só `confirmed`**) | L; C se `confirmed` | — (só o worker) | — | — | **só L**: confirm, dismiss |
| match_actions | L (em `GET /matches/{id}`) | L | — | — | — | — |
| report_status_changes | D (linha do tempo do próprio registro) | D | — | — | — | — |
| notifications | o destinatário | o destinatário | — | marcar como lida | o destinatário | — |
| user_notification_settings | — | D | criada no registro | D | — | — |
| user_devices / tokens | D | D | D | D | D (logout) | — |
| matching_runs, failed_jobs | — | — | — | — | — | só artisan |

**Quem achou o animal vê o match?** Só quando ele está **`confirmed`**. Ver `pending` criaria falsa esperança e revelaria a decisão do tutor (03c §69). Como os dois conversam depois disso está em aberto (Q2).

**Leitura sem login: não.** O contrato define `ReportPublic` como a visão de "qualquer usuário autenticado". Esta v2 segue o contrato. A v1 propunha leitura sem login para links compartilhados; a proposta foi retirada, e só o catálogo e o registro de conta ficam sem login.

### 7.2 Banco: papéis e garantias

- **Fase 1: um único papel de aplicação.** Ele é dono do schema e faz migrate e DML, no compose e nos testes. As garantias que não dependem de papel estão no próprio schema: CHECKs, FKs compostas, índices únicos parciais e os triggers de só inserção. Os triggers valem até para o dono, que teria de rodar `ALTER TABLE … DISABLE TRIGGER` para contorná-los.
- **Produção (recomendado, fora da fase 1).** Separar dois papéis:
  - `app_migrator`: dono, faz DDL;
  - `app_runtime`: `SELECT, INSERT, UPDATE, DELETE`; `USAGE, SELECT` nas sequências; **sem** `UPDATE, DELETE` em `match_actions` e `report_status_changes`; sem `TRUNCATE`; sem `CREATE` no schema.

  Leitura de volta esperada para `app_runtime`: `has_table_privilege('app_runtime','match_actions','UPDATE') = false`, `…'DELETE') = false`, `…'INSERT') = true`. Isso fica para o brief de infraestrutura de produção.
- No PG15+, o `PUBLIC` já não tem `CREATE` no schema `public`. Nenhum objeto do projeto concede nada ao `PUBLIC`.

---

## 8. Plano de migrations

### 8.1 Ordem

Nomes no padrão Laravel; `YYYY_MM_DD` é a data em que o worker cria o arquivo.

| # | Arquivo | Conteúdo |
|---|---|---|
| 1 | `0001_01_01_000000_create_users_table.php` (editado) | Só `users` (§4.1), com PK ULID. Remove `password_reset_tokens` e `sessions`. |
| 2 | `0001_01_01_000002_create_failed_jobs_table.php` (renomeado de `create_jobs_table`) | Só `failed_jobs`. Remove `jobs` e `job_batches`. A migration de `cache` é apagada. |
| 3 | `YYYY_MM_DD_000001_enable_postgis_and_helpers.php` | `CREATE EXTENSION IF NOT EXISTS postgis` e a função `forbid_mutation()`. Down: `DROP FUNCTION`. A extensão **não** é removida, porque pertence ao init. |
| 4 | `YYYY_MM_DD_000002_create_personal_access_tokens_table.php` | Stub do Sanctum com `ulidMorphs` (§4.2) |
| 5 | `YYYY_MM_DD_000003_create_user_devices_table.php` | §4.3 |
| 6 | `YYYY_MM_DD_000004_create_password_reset_codes_table.php` | §4.4 |
| 7 | `YYYY_MM_DD_000005_create_user_notification_settings_table.php` | §4.5 |
| 8 | `YYYY_MM_DD_000006_create_breeds_table.php` | §4.6 |
| 9 | `YYYY_MM_DD_000007_create_characteristics_table.php` | §4.7 |
| 10 | `YYYY_MM_DD_000008_create_pets_table.php` | §4.8 |
| 11 | `YYYY_MM_DD_000009_create_pet_characteristics_table.php` | §4.11 |
| 12 | `YYYY_MM_DD_000010_create_pet_photos_table.php` | §4.9 |
| 13 | `YYYY_MM_DD_000011_create_pet_reports_table.php` | §4.10, sem a FK `resolved_match_id` |
| 14 | `YYYY_MM_DD_000012_create_report_characteristics_table.php` | §4.11 |
| 15 | `YYYY_MM_DD_000013_create_report_photos_table.php` | §4.9 |
| 16 | `YYYY_MM_DD_000014_create_sightings_table.php` | §4.12 |
| 17 | `YYYY_MM_DD_000015_create_sighting_photos_table.php` | §4.9 |
| 18 | `YYYY_MM_DD_000016_create_matches_table.php` | §4.13 |
| 19 | `YYYY_MM_DD_000017_add_resolved_match_fk_to_pet_reports.php` | `ALTER TABLE pet_reports ADD CONSTRAINT pet_reports_resolved_match_fk FOREIGN KEY (resolved_match_id) REFERENCES matches(id) ON DELETE RESTRICT`. Down: `DROP CONSTRAINT`. |
| 20 | `YYYY_MM_DD_000018_create_match_actions_table.php` | §4.14, com o trigger |
| 21 | `YYYY_MM_DD_000019_create_report_status_changes_table.php` | §4.15, com o trigger |
| 22 | `YYYY_MM_DD_000020_create_matching_runs_table.php` | §4.18 |
| 23 | `YYYY_MM_DD_000021_create_report_reminders_table.php` | §4.17 |
| 24 | `YYYY_MM_DD_000022_create_notifications_table.php` | §4.16 |

Cada `down()` faz `Schema::dropIfExists` da sua tabela; triggers e índices caem junto. As exceções são a #3 (só a função) e a #19 (só a FK). `migrate:rollback` até o fim deixa o banco vazio, com o PostGIS ainda instalado.

### 8.2 Locks, permissões e janela de reversão

- **Banco vazio, sem dados.** Cada `CREATE` pega ACCESS EXCLUSIVE sobre um objeto novo e vazio. É instantâneo e não bloqueia ninguém, então **nenhuma questão de lock se aplica nesta fase**. Também não há `CONCURRENTLY`, que nem seria possível: no pgsql as migrations do Laravel rodam dentro de uma transação.
- **Migrations futuras sobre tabelas com dados** (fica registrado):
  - índice novo: migration própria, com `$withinTransaction = false` e `CREATE INDEX CONCURRENTLY`;
  - FK nova: `NOT VALID` e depois `VALIDATE`;
  - troca de CHECK de enum: `ADD … NOT VALID`, `VALIDATE` e `DROP` do antigo.

  Cada uma pede um brief novo.
- **Permissões.** O papel que roda as migrations é dono do schema. `CREATE EXTENSION postgis` exige superusuário, então quem cria a extensão é o **script de init do Postgres no compose** (D1, `docker/`), como superusuário, **nos bancos do app e de teste**. A migration #3 é só uma guarda idempotente.
- **Migrations não rodam no boot.** Rodam num passo explícito de release (`php artisan migrate --force`).
- **Janela de reversão.** A cadeia inteira é reversível por `migrate:rollback` **até o primeiro dado real em produção**. Depois disso, qualquer mudança é expand/contract, com brief próprio.
- **Tier.** Tudo é T0/T1 (arquivo e ensaio local). Não existe produção, então não há passo T3/T4.

### 8.3 Seeders

Todos são idempotentes (upsert por slug) e rodam em todo ambiente, porque catálogo é dado de referência.

**`BreedSeeder`**: `(species, slug, name, sort_order)`. **Sem linha SRD** (§3.3).

- **Cães:** `labrador_retriever` Labrador Retriever · `golden_retriever` Golden Retriever · `german_shepherd` Pastor Alemão · `belgian_malinois` Pastor Belga Malinois · `border_collie` Border Collie · `australian_shepherd` Pastor Australiano · `french_bulldog` Bulldog Francês · `english_bulldog` Bulldog Inglês · `poodle` Poodle · `shih_tzu` Shih Tzu · `yorkshire_terrier` Yorkshire Terrier · `lhasa_apso` Lhasa Apso · `maltese` Maltês · `pinscher` Pinscher · `chihuahua` Chihuahua · `dachshund` Dachshund (Salsicha) · `beagle` Beagle · `rottweiler` Rottweiler · `pit_bull` Pit Bull · `american_bully` American Bully · `boxer` Boxer · `pomeranian` Spitz Alemão (Lulu da Pomerânia) · `siberian_husky` Husky Siberiano · `pug` Pug · `schnauzer` Schnauzer · `cocker_spaniel` Cocker Spaniel · `dalmatian` Dálmata · `fila_brasileiro` Fila Brasileiro · `brazilian_terrier` Terrier Brasileiro (Fox Paulistinha) · `great_dane` Dogue Alemão · `akita` Akita · `chow_chow` Chow Chow · `shar_pei` Shar-Pei · `cane_corso` Cane Corso · `jack_russell_terrier` Jack Russell Terrier · `basset_hound` Basset Hound · `weimaraner` Weimaraner · `saint_bernard` São Bernardo · `doberman` Dobermann
- **Gatos:** `siamese` Siamês · `persian` Persa · `maine_coon` Maine Coon · `turkish_angora` Angorá Turco · `sphynx` Sphynx · `ragdoll` Ragdoll · `british_shorthair` British Shorthair · `bengal` Bengal · `himalayan` Himalaio · `exotic_shorthair` Exótico · `russian_blue` Azul Russo · `birman` Sagrado da Birmânia · `scottish_fold` Scottish Fold

**`CharacteristicSeeder`**: `(slug, category, label, species, is_matchable)`. Os padrões `brindle`, `spotted` e `tricolor` **não** entram aqui, porque são tokens de cor (§3.4).

- **`coat`:** `coat_short` Pelo curto · `coat_long` Pelo longo · `coat_curly` Pelo encaracolado · `coat_wire` Pelo duro · `pattern_merle` Merle (dog) · `pattern_tabby` Rajado (cat) · `pattern_tortoiseshell` Escaminha (cat) · `pattern_tuxedo` Frajola (cat) · `pattern_pointed` Pontas escuras, tipo siamês (cat)
- **`marking`:** `white_chest` Mancha branca no peito · `white_paws` Patas brancas · `white_tail_tip` Ponta do rabo branca · `face_blaze` Listra branca no focinho · `eye_patch` Mancha ao redor do olho · `visible_scar` Cicatriz visível
- **`body`:** `heterochromia` Olhos de cores diferentes · `blind_eye` Cego de um olho · `docked_tail` Rabo curto/cortado · `cropped_ears` Orelhas cortadas · `floppy_ears` Orelhas caídas · `erect_ears` Orelhas em pé · `limp` Manca · `missing_limb` Falta uma pata · `grey_muzzle` Focinho grisalho (idoso)
- **`identification`:** `collar` Usa coleira · `id_tag` Plaquinha de identificação · `harness` Usa peitoral · `clothing` Usa roupinha · `microchip` Microchipado · `neutered` Castrado(a)
- **`behavior`** (todos com `is_matchable = false`): `docile` Dócil · `fearful` Medroso · `may_bite` Pode morder · `responds_to_name` Atende pelo nome

### 8.4 Factories e testes

- **Testes sempre em `pgsql` com PostGIS** (D12), nunca em SQLite. Usam `RefreshDatabase` + `$seed = true` com os dois seeders de catálogo.
- **`UserFactory`:** e-mail em minúsculas; `afterCreating` cria `user_notification_settings`.
- **`PetFactory`:** estados `dog()`, `cat()`, `mixed()` (`breed_status='mixed'`, `breed_id NULL`) e `ofBreed(slug)`. A raça sai do catálogo **da mesma espécie**, porque a FK composta recusa outra.
- **`PetReportFactory`:**
  - estados `lost(Pet $pet)` (copia os atributos do pet e usa `user_id = pet.user_id`), `found()`, `sighting()`, `resolved(resolution)`, `cancelled()`, `at(lat, lng)` e `near(GeoPoint, metros, bearing)`;
  - **`public_location` vem sempre do serviço real `LocationJitter`**, para que os testes de privacidade exercitem o código de produção;
  - `LOCATION_JITTER_KEY` é fixa em `.env.testing`.
- **Âncora geográfica das fixtures:** Praça da Sé, São Paulo (−23.5505, −46.6333). É um ponto de teste, não um padrão do produto.
- **`MatchFactory`:** cria o par `lost` × `found`/`sighting` com as factories acima e usa um `score_breakdown` no formato da §4.13.
- **Testes de concorrência** (confirmação × worker; dois `lost` simultâneos para o mesmo pet) precisam de **duas conexões reais** e usam `DatabaseTruncation`. O `TRUNCATE` não dispara os triggers de linha.

---

## 9. Consultas e o índice que atende cada uma

Convenções desta seção:
- `:p` = `ST_SetSRID(ST_MakePoint(:lng, :lat), 4326)::geography`.
- "Abertos" = `status IN ('lost','found','sighting') AND deleted_at IS NULL`, escrito **igual** ao predicado dos índices parciais.

### 9.1 Mapa (`GET /reports/map`: até 300 pontos, sem paginação)

```sql
SELECT id, kind, species, occurred_at,
       ST_Y(public_location::geometry) AS lat, ST_X(public_location::geometry) AS lng
FROM pet_reports
WHERE status IN ('lost','found','sighting') AND deleted_at IS NULL
  AND ST_DWithin(public_location, :p, :radius_m)     -- ou: public_location && ST_MakeEnvelope(:w,:s,:e,:n,4326)::geography
  [AND species = :species] [AND kind = ANY(:kinds)] [AND occurred_at >= :since]
ORDER BY occurred_at DESC, id
LIMIT 301;                                           -- 301 para saber se `truncated`
```

- Índice: `pet_reports_public_location_open_gist`. O operador `&&` e o `ST_DWithin` em geography usam esse GiST.
- A ordenação é um top-N sobre o resultado do GiST.
- A API recusa raio ou diagonal acima de 50 km.

### 9.2 Lista por proximidade (`GET /reports`, paginada)

```sql
SELECT …, ST_Distance(public_location, :p) AS distance_m
FROM pet_reports
WHERE status IN ('lost','found','sighting') AND deleted_at IS NULL
  AND ST_DWithin(public_location, :p, :radius_m)
ORDER BY public_location <-> :p, id
LIMIT :per_page OFFSET :offset;
```

- **KNN em geography.** Desde o PostGIS 2.2 (PG 9.5 ou mais novo), o `<->` entre geographies usa o índice GiST para ordenar, com distância esférica. Para ordenar a lista, isso basta. O valor exibido vem de `ST_Distance` e é arredondado a 0,1 km.
- No T1, o EXPLAIN precisa mostrar o GiST parcial servindo o `<->` (§12.2). Se não servir, a alternativa é `ORDER BY ST_Distance(public_location, :p), id`. Ela é aceitável porque o `ST_DWithin` já limitou o conjunto.
- Desempate por `id`, como pede o contrato.

### 9.3 Candidatos do matching e upsert (worker)

**Novo `lost` L → candidatos `found`/`sighting`:**

```sql
SELECT c.id, c.kind, …, ST_Distance(c.location, :l_location) AS distance_m
FROM pet_reports c
WHERE c.status IN ('found','sighting') AND c.deleted_at IS NULL
  AND c.species = :species
  AND c.user_id <> :user_id
  AND ST_DWithin(c.location, :l_location, :radius_m)
  AND c.occurred_at BETWEEN :l_occurred_at - interval '3 days' AND :l_occurred_at + interval '30 days'
ORDER BY c.id
LIMIT 500;   -- teto de segurança; o corte de 20 abertos vem depois do score
```

**Novo `found`/`sighting` C → candidatos `lost`:** a mesma consulta, com `c.status = 'lost'` e a janela invertida: `c.occurred_at BETWEEN :c_occurred_at - interval '30 days' AND :c_occurred_at + interval '3 days'`.

- Índice: `pet_reports_location_open_gist`, sobre o ponto **exato**, porque o matching é interno.
- `species` tem só 2 valores e é filtrado depois do GiST. Por isso não há índice composto, o que também evita depender de `btree_gist`.

**Upsert idempotente** (V1), um por par, na transação curta da §5.3. O ULID do novo match é gerado em PHP; num conflito, a linha existente mantém o id dela.

```sql
INSERT INTO matches (id, lost_report_id, lost_report_kind, candidate_report_id, candidate_report_kind, status,
                     raw_score, quality_multiplier, score, score_breakdown, explanation, algorithm_version,
                     distance_m, scored_at, created_at, updated_at)
VALUES (:new_ulid, :lost_id, 'lost', :cand_id, :cand_kind, 'pending', :raw, :mult, :score, :breakdown,
        :explanation, :algo, :dist, now(), now(), now())
ON CONFLICT ON CONSTRAINT matches_pair_uq DO UPDATE
SET raw_score = EXCLUDED.raw_score, quality_multiplier = EXCLUDED.quality_multiplier, score = EXCLUDED.score,
    score_breakdown = EXCLUDED.score_breakdown, explanation = EXCLUDED.explanation,
    algorithm_version = EXCLUDED.algorithm_version, distance_m = EXCLUDED.distance_m,
    scored_at = EXCLUDED.scored_at, updated_at = now()
WHERE matches.status IN ('pending','notified')
  AND (matches.score, matches.algorithm_version, matches.explanation)
      IS DISTINCT FROM (EXCLUDED.score, EXCLUDED.algorithm_version, EXCLUDED.explanation)
RETURNING id, (xmax = 0) AS inserted;
```

Como ler o resultado:
- **Nenhuma linha:** o par já foi decidido (`confirmed`/`dismissed`, que nunca volta) ou não mudou.
- **`inserted = true`:** grava `match_actions` `created`.
- **`inserted = false`:** grava `match_actions` `rescored`.

No fim do run:
- os matches abertos do registro que ficaram fora do conjunto acima do limiar viram `dismissed` (`below_threshold`);
- os matches novos são notificados numa única `MatchFoundNotification` por dono de `lost` (`afterCommit`).

### 9.4 Perdidos antigos para lembrete (todo dia às 09:00, America/Sao_Paulo)

```sql
SELECT r.id FROM pet_reports r
WHERE r.status = 'lost' AND r.deleted_at IS NULL
  AND COALESCE(r.refreshed_at, r.occurred_at) <= now() - make_interval(days => :threshold)
  AND NOT EXISTS (SELECT 1 FROM report_reminders rr
                  WHERE rr.pet_report_id = r.id AND rr.threshold_days = :threshold)
ORDER BY r.id
LIMIT 500;
```

- Índices: `pet_reports_open_lost_clock_idx` (índice de expressão, que a consulta precisa escrever igual: `COALESCE(refreshed_at, occurred_at)`) e a PK de `report_reminders`.
- Os limiares rodam do maior para o menor (catch-up, §4.17).
- Só entra quem tem `reminders_enabled`.

### 9.5 Matches `pending` com mais de 30 dias (de hora em hora)

```sql
SELECT id FROM matches
WHERE status = 'pending' AND created_at < now() - interval '30 days'
ORDER BY id
LIMIT 500
FOR UPDATE SKIP LOCKED;
```

- Índice: `matches_pending_created_idx`.
- O `SKIP LOCKED` não espera por um match que o dono está confirmando naquele instante.
- Como a caixa in-app sempre recebe o match, um `pending` antigo indica que a notificação falhou. O job também conta esses casos no log.

### 9.6 Reprocessamento (de hora em hora, e `matches:reprocess {report?}`)

```sql
SELECT id, matching_version FROM pet_reports
WHERE status IN ('lost','found','sighting') AND deleted_at IS NULL
  AND last_matched_version IS DISTINCT FROM matching_version
  AND updated_at < now() - interval '5 minutes'
ORDER BY id
LIMIT 200;
```

- Índice: `pet_reports_rematch_due_idx`.
- Um run que falha não grava `last_matched_version`, então **esta mesma consulta recolhe as falhas**.
- Runs travados saem de `matching_runs_status_started_idx`.

### 9.7 Telas do dono

| Consulta | Índice |
|---|---|
| Matches do meu `lost`: `WHERE lost_report_id = :id AND status IN (…) ORDER BY score DESC, id` | `matches_lost_status_score_idx` |
| `matchCounts` (open / confirmed / dismissed) do registro | o mesmo (lado `lost`) / `matches_candidate_status_idx` (lado candidato) |
| Match confirmado do meu `found`: `WHERE candidate_report_id = :id AND status = 'confirmed'` | `matches_candidate_status_idx` |
| `GET /me/reports`: `WHERE user_id = :u ORDER BY created_at DESC, id` | `pet_reports_user_created_idx` |
| `GET /pets`: `WHERE user_id = :u AND deleted_at IS NULL ORDER BY created_at DESC` | `pets_user_created_idx` |
| `Pet.openReport`: `WHERE pet_id = :id AND status = 'lost' AND deleted_at IS NULL` | `pet_reports_one_open_lost_per_pet_uq` |
| Avistamentos e `sightingsCount`: `WHERE pet_report_id = :id AND deleted_at IS NULL` | `sightings_report_occurred_idx` |
| Linhas do tempo | `rsc_report_created_idx` / `match_actions_match_created_idx` |
| `matching.status` / `lastRunAt` | `matching_runs_report_started_idx` |
| Notificações / não lidas | `notifications_notifiable_created_idx` / `notifications_unread_idx` |

### 9.8 Expiração de notificações (todo dia às 03:00)

```sql
DELETE FROM notifications WHERE id IN (
  SELECT id FROM notifications
  WHERE created_at < now() - interval '180 days'
     OR (read_at IS NOT NULL AND created_at < now() - interval '90 days')
  LIMIT 1000);   -- repete até não restar linha
```

- Índice: `notifications_created_idx`. A varredura de `created_at < now() − 90 d` cobre os dois lados do OR.
- A idade é sempre medida por `created_at` (R9).

### 9.9 Usuários próximos para o alerta de novo `lost`

```sql
SELECT s.user_id
FROM user_notification_settings s
JOIN users u ON u.id = s.user_id AND u.deleted_at IS NULL
WHERE s.nearby_enabled
  AND ST_DWithin(s.home_location, :report_public_location, 50000)                      -- limite fixo: usa o índice
  AND ST_DWithin(s.home_location, :report_public_location, s.nearby_radius_km * 1000)  -- raio de cada usuário
  AND s.user_id <> :reporter_id
ORDER BY s.user_id;   -- chunkById
```

- Índice: `uns_home_location_gist`.
- Um raio que muda de linha para linha não usa o índice sozinho. Por isso entra antes um `ST_DWithin` com o máximo do CHECK (50 km).

---

## 10. Divergências e refinamentos em relação a `decisoes-provisorias.md`

| # | Decisão | O que este brief faz a mais ou diferente | Por quê |
|---|---|---|---|
| R1 | D2 | Coluna **`kind`** ao lado de `status` | Depois de `resolved` ou `cancelled`, o `status` perde o tipo. Igual a 03 §3.1. |
| R2 | D3 | Permite **`pending → confirmed`** | O dono vê o match antes do job de notificação. É simétrico ao `pending → dismissed`, que a D3 já permite. |
| R3 | D3 | Confirmar também descarta os matches abertos **do candidato** | Igual a V4 (01). |
| R4 | D3 | O sistema descarta com `below_threshold` quando o reprocessamento derruba o score; o match não volta | Mantém os abertos coerentes sem criar um estado novo. É um valor a mais em `DismissReason`. |
| R5 | D6 | O `Cache::lock` **por par** (D6, e 03 §2) é redundante | O `ON CONFLICT` + `FOR SHARE` serializa o par no banco e cobre também a corrida com a confirmação, o que um lock no Redis não cobre. Manter `ShouldBeUnique` por registro. O lock por par pode ficar, mas não é ele que garante o resultado. |
| R6 | D6 | `matching_version` / `last_matched_version` + `algorithm_version` com hash da config | Torna o `MatchReportJob(report_id, version)` verificável e faz o reprocessamento recolher as falhas. |
| R7 | D5 | GiST em `sightings.location` sem consulta na fase 1 | Existe só para cumprir a D5. |
| R8 | D10 | Jitter definido: coroa de 50 a 150 m, determinístico por HMAC(id), gravado. Toda distância pública usa `public_location`. | Igual a V3. Sem regra de estabilidade, a média revelaria o ponto; distância pública medida do ponto exato permitiria trilateração. |
| R9 | D7 | A expiração de notificações conta a partir de `created_at`; os lembretes contam a partir de `COALESCE(refreshed_at, occurred_at)`, com catch-up | A D7 não diz a partir de quando conta. |
| R10 | D9 | **Sem** coluna de idempotência no banco (a v1 tinha uma) | O contrato 03 §1.8 guarda a chave no Redis com o hash do corpo e repete a resposta, o que uma unique no banco não faz. Custo aceito: se o Redis for apagado dentro da janela de 24 h, um reenvio pode criar um registro duplicado. |
| R11 | D8 | O limite de 5 fotos é garantido pelo banco (`position` 0..4 + unique deferrable); avistamento tem 1 foto; `report_photos` só em `found`/`sighting` | Evita corrida entre dois uploads simultâneos. |
| R12 | D4 | `user_devices` ligado 1:1 ao token, com CASCADE | Logout ou expiração do token param o push daquele aparelho. |

---

## 11. Perguntas abertas ao founder (só as que importam)

Cada pergunta já tem um valor provisório aplicado. O trabalho segue com ele, e a resposta só troca o valor.

| # | Pergunta | Valor provisório aplicado | O que muda se a resposta for outra |
|---|---|---|---|
| Q1 | Aceitar espécies além de cão e gato na fase 1? | Só `dog` e `cat` (igual a 03 Q3) | Incluir `other` exige trocar 4 CHECKs e criar uma regra de matching sem raça. |
| Q2 | **Depois de confirmar o match, como o tutor e quem achou o animal conversam?** A D10 proíbe contato na fase 1. | Nada é revelado; os dois são avisados da confirmação. | A proposta de 03 Q1 (`contactShare` opt-in no registro `found`/`sighting`) vira a coluna `pet_reports.contact_share text NULL`, só para `kind <> 'lost'`, visível apenas para L. Um chat in-app viraria tabelas `conversations`/`messages`. |
| Q3 | Confirmar resolve **automaticamente** o registro de quem achou (D3). Um tutor de má-fé poderia fechar registros alheios. Exigir o aceite de quem achou? | Segue a D3 (igual a 03 Q2). | Um estado intermediário no candidato, ou a coluna `matches.candidate_accepted_at`. |
| Q4 | LGPD: excluir a conta **anonimiza** (mantém registros e auditoria de que outras pessoas dependem) ou **apaga** tudo? | Anonimiza + soft delete; fotos apagadas (igual a `DeleteAccountJob`, 03 §2). | Apagar de fato exige rever os RESTRICT e a auditoria de só inserção. |

Também em aberto, sem bloquear: o jitter de 150 m é suficiente para um `lost` marcado em casa, num bairro pouco denso? O valor provisório segue a D10.

---

## 12. Ensaio e leitura de volta (para `fft-dba` / worker do backend)

**Estado atual: NÃO VERIFICADO.** Este host não tem PostGIS (D12), e nenhum agente sobe Docker.

### 12.1 T1 (ensaio local, banco descartável)

1. Usar a mesma imagem `postgis/postgis` que o `compose.yaml` fixar. Registrar `SELECT version(), postgis_full_version()`.
2. Rodar `php artisan migrate:fresh --seed` duas vezes seguidas. As contagens de `breeds` e `characteristics` não podem mudar.
3. Rodar `migrate:rollback` até o fim (o banco fica sem tabelas do app, com o PostGIS presente) e depois `migrate` de novo.
4. Rodar a suíte PHPUnit inteira em `pgsql`.

### 12.2 EXPLAIN exigido

Os dados vêm das factories. O tamanho da amostra é escolhido no ensaio e registrado.

Rodar `EXPLAIN (ANALYZE, BUFFERS)` em §9.1, §9.2, §9.3 (nos dois sentidos), §9.4, §9.5, §9.6, §9.8 e §9.9, e mostrar o índice citado em cada uma. Em especial:
- (a) o GiST parcial usado com `status IN ('found','sighting')` e com `status = 'lost'`;
- (b) o `<->` em geography ordenado pelo índice;
- (c) o índice de expressão `COALESCE(refreshed_at, occurred_at)` usado em §9.4.

Um índice que não for usado volta para este brief como achado.

### 12.3 `SchemaContractTest` (o `.verify.sql` deste projeto)

Teste PHPUnit que só lê o catálogo. Ele verifica:
- Todas as tabelas da §8.1 existem. `jobs`, `cache`, `sessions` e `password_reset_tokens` **não** existem.
- Em `geography_columns`, as quatro colunas geography são `Point` com SRID 4326. `pet_reports.location`, `pet_reports.public_location` e `sightings.location` são `NOT NULL`.
- As PKs ULID são `char(26)`.
- Cada constraint nomeada existe com o tipo certo. As três `*_photos_position_uq` são `condeferrable` e `condeferred`.
- Cada índice nomeado existe, com o método e o predicado certos.
- Os dois triggers de só inserção existem e funcionam: `UPDATE` e `DELETE` levantam exceção.
- Para cada enum, os `cases()` do PHP batem com os valores do CHECK correspondente.
- Para N registros, `ST_Distance(location, public_location)` fica entre 50 e 150 m, e recalcular o jitter devolve o mesmo ponto.

### 12.4 Testes de comportamento que provam o desenho

- Dois `lost` simultâneos para o mesmo pet: um passa, o outro dá 409.
- Um match com um `lost` como candidato é rejeitado pela FK composta.
- Uma `report_photos` num `lost` é rejeitada pela FK composta.
- Confirmação concorrente com o worker: nenhum `pending` fica sobre um registro `resolved`.
- Repetir o upsert 2 vezes não muda nada e não grava `rescored`. Um par `dismissed` não volta.
- A 6ª foto é rejeitada. Reordenar 5 fotos dentro de uma transação funciona.
- `upgrade-to-found` propaga `candidate_report_kind` e `pet_report_kind`.

---

## 13. Checklist de aceite do brief

- [x] O "PostgreSQL absorve?" foi respondido primeiro; não há segundo motor.
- [x] O ERD está presente, e toda relação tem cardinalidade e `on delete`.
- [x] Toda desnormalização tem motivo e mecanismo de consistência.
- [x] Todo índice cita a consulta que atende, e toda FK sem índice tem justificativa.
- [x] A matriz de acesso cobre todos os modelos. No banco: RLS rejeitado com motivo, e a separação de papéis para produção está especificada, com a leitura de volta esperada.
- [x] Toda migration tem conteúdo, down, lock (trivial com banco vazio), permissão e asserções de verificação.
- [x] Não há passo T4. A janela de reversão vai até o primeiro dado real.
- [x] O ensaio exige a imagem do compose; tudo segue NÃO VERIFICADO até lá.
- [x] Nenhum número de produção foi citado.
- [x] Os nomes foram reconciliados com o contrato 03 (§14).
- [x] O worker consegue escrever as migrations sem decidir coluna, índice ou constraint.

---

## 14. Reconciliação com 03 (contrato da API) e 01 (arquitetura)

### 14.1 Nomes de 03 §5: adotados ou mapeados

| Nome assumido em 03 | Neste brief | Campo da API |
|---|---|---|
| `pet_reports.kind` | **adotado** (`kind`) | `kind` |
| `pet_reports.status` | adotado | `status` |
| `pet_reports.location` / `public_location` | adotados | `location` (dono: exata; outros: `public_location` como `ApproxPoint`) / `publicLocation` (dono) |
| `pet_reports.occurred_at` | adotado | `occurredAt` |
| `pet_reports.resolution` | adotado | `resolution` |
| `pet_reports.refreshed_at` | **adotado** (novo na v2) | `refreshedAt` |
| `pet_reports.matching_version` | **adotado** (era `match_input_version` na v1); acompanha `last_matched_version` | `matching.status` derivado (§4.18) |
| `pets.breed_status` (`known\|mixed\|unknown`) | **adotado** (substitui o `is_mixed` da v1); também em `pet_reports` | `breedStatus` |
| `pets.colors` | adotado (jsonb) | `colors` |
| `pets.birth_date` + `birth_date_estimated` | adotados | `birthDate`, `birthDateEstimated` |
| `matches.lost_report_id` / `candidate_report_id` | adotados | `lostReport`, `candidateReport` |
| `matches.score` | adotado: `numeric(5,2)` | `score` (inteiro: `round(score)`) |
| `matches.raw_score` | adotado, limitado a [0,100] como em 03d | `scoreBreakdown.rawScore` |
| `matches.quality_multiplier` | **adotado** (era `quality_factor` na v1) | `scoreBreakdown.quality.multiplier` |
| `matches.score_breakdown` | adotado, no formato `ScoreBreakdown` + `inputs` interno | `scoreBreakdown` (sem `inputs`) |
| `matches.explanation` | adotado | `explanation` |
| `match_actions.reason` | adotado | `MatchAction.reason`; `actor_type user` → `actor: 'owner'` |
| `user_devices.personal_access_token_id` | adotado | — |
| IDs em ULID | **adotado** nas tabelas de usuário (§2.0); catálogo e logs internos ficam em bigint | `Id` (string). O id do catálogo sai como string. |
| `pet.user_id`, `report.user_id` (prosa de 03b) | **adotado** (era `owner_id`/`reporter_id` na v1) | `isMine` |

### 14.2 Outros campos do contrato (03d), com a coluna correspondente

| Campo da API | Coluna / origem |
|---|---|
| `animal.ageGroup` | `pet_reports.age_group` (nova na v2) |
| `animal.colorNote` | `color_note` (singular; era `color_notes` na v1) |
| `animal.size` (null em found/sighting) | `pet_reports.size` NULL, com CHECK NOT NULL em `lost` |
| `locationNote`, `circumstances` | `pet_reports.location_note` (≤160, público) e `circumstances` (≤1000, só `lost`) (novas na v2) |
| `sightingsCount`, `matchCounts`, `nextReminderAt`, `isOpen`, `isMine` | calculados (§9.7, §4.17) |
| `Sighting.seenAt` | `sightings.occurred_at` (mantido igual ao de `pet_reports`; a Resource mapeia) |
| `Sighting.photo` | `sighting_photos` (position 0) |
| `Match.dismissReason` | `matches.dismiss_reason` (nova na v2) |
| `Match.distanceKm` | calculado na leitura (exato do `lost` × público do candidato); **não** usa `matches.distance_m` |
| `Match.daysApart` | calculado de `occurred_at` |
| `Characteristic.key` / `species[]` | `characteristics.slug` / `species` (NULL → as duas) |
| `Device.lastSeenAt` | `user_devices.last_seen_at` NOT NULL |
| `NotificationSettings.push.*`, `nearby.*`, `reminders.enabled` | `push_match_found`, `push_match_confirmed`, `push_sightings`, `push_reminders`, `push_lost_nearby`, `nearby_enabled`, `nearby_radius_km`, `home_location`, `reminders_enabled` |
| `Notification.type` | `notifications.type` via `databaseType()` |

### 14.3 Valores alinhados ao contrato

Cada um mudou da v1 para a v2.

- `Size`: `small|medium|large`. A v1 tinha também `giant`, que foi retirado porque o motivo era fraco.
- `ColorToken`: 11 tokens, com `brindle`, `spotted` e `tricolor`. Esses três saíram do catálogo de características.
- `Resolution`: com `handed_to_shelter` e `other` em `found`/`sighting`.
- `DismissReason`: os valores de 03d, mais `below_threshold` (R4).
- Motivo de cancelamento pelo sistema: `account_deleted`.
- Leitura de registros só por usuário autenticado (§7.1). A v1 propunha leitura sem login.
- Idempotência HTTP no Redis (R10).

### 14.4 Divergências que continuam, com motivo (nenhum campo da API muda)

1. **`CharacteristicCategory`.** 03d sugere `accessory|marking|body|behavior`. Este brief usa `coat|marking|body|identification|behavior`:
   - `identification` em vez de `accessory`, porque reúne microchip e castração, que não são acessórios;
   - `coat` para o tipo de pelo e os padrões que não são tokens de cor.

   Para o app, `category` é uma string.
2. **Determinismo do jitter.** 03 §1.10 fala em "determinístico por versão da localização". Este brief usa um deslocamento **por registro** (o mesmo vetor a cada edição), que é mais forte contra média. O campo `location: ApproxPoint` não muda.
3. **Lock por par.** 03 §2 repete o lock por par da D6. Este brief o considera redundante (R5); o contrato não muda.
4. **`matches.distance_m`** guarda a distância exato × exato, usada só pelo score. O `distanceKm` do contrato é calculado na leitura, como 03c define.

### 14.5 Pontos de 01 conferidos

| Ponto de 01 | Situação |
|---|---|
| V1 (upsert `ON CONFLICT … WHERE status IN (pending, notified)`) | Atendido em §9.3. |
| V3 (`public_location` gravado, estável, ~150 m, com GiST próprio; distâncias públicas calculadas a partir dele e arredondadas) | Atendido em §6 e §4.10. |
| V4 (confirmar descarta os matches abertos do candidato) | Atendido em §5.2 (R3). |
| Transições inválidas → 409; um `lost` aberto por pet garantido por índice único parcial | Atendidos em §5.1 e §4.10. |

---

## Log de revisões

| Versão | Data | Mudança |
|---|---|---|
| v1 | 2026-12-08 | Primeira versão (bigint + `public_id`, `type`, `is_mixed`, `giant`, padrões no catálogo, leitura sem login, idempotência no banco). |
| v2 | 2026-12-08 | Reconciliada com 03 e 01 (§14): PKs ULID; `kind`; `matching_version`; `refreshed_at`; `breed_status`; `quality_multiplier`; `dismiss_reason`; `age_group`, `location_note`, `circumstances`; `color_note`; 3 portes; 11 tokens de cor; colunas de notificação de 03d; `user_id`; `report_photos` só em found/sighting por FK composta; idempotência no Redis; leitura só autenticada. Aguarda a auditoria do `fft-security` e a ratificação do founder (Q1–Q4). |
