# Comparação: o que os projetos antigos já têm × o que a especificação nova pede

Fontes: `docs/referencias/empet-backend-recon.md` e `docs/referencias/empet-mobile-recon.md`, levantados em 2026-12-08 só com leitura. A especificação é a de `docs/palavras-do-founder.md`. As decisões que esta comparação gera estão em `docs/decisoes-provisorias.md`.

## Veredito curto
Os projetos antigos (emPet) cobrem uns **60% do domínio**, e acertam o essencial de geolocalização: geography(Point,4326), índice GiST e ST_DWithin. Mesmo assim, **não são reaproveitados como código**, por três motivos:
1. **Modelo de dados diferente.** A especificação pede um registro com os estados `lost/found/sighting/resolved/cancelled`, além de `report_characteristics`, `match_actions` e o estado `notified`. O emPet divide os avistamentos em duas tabelas e apaga matches sem deixar trilha.
2. **Requisitos não funcionais que o emPet viola:**
   - trabalho pesado (imagem e notificação) dentro da requisição HTTP;
   - scheduler vazio;
   - autenticação web de sessão ligada;
   - testes de matching fim a fim ausentes;
   - app mobile sem nenhum teste.
3. **O teste avalia a ferramenta.** Construir do zero, com issues dependentes, é o que queremos observar.

O que se aproveita são **padrões e lições**, listados abaixo.

## Backend: requisito × emPet

| Requisito da especificação | emPet | Novo projeto |
|---|---|---|
| Laravel 12, só API | 12.54.1, mas com painel Inertia e sessão web | só API, sem rotas web de negócio |
| PostGIS geography + GiST + ST_DWithin/ST_Distance | ✅ (SQL cru) | manter; avaliar magellan (D5) |
| Localização obrigatória | ❌ `pet_reports.location` aceita nulo | NOT NULL |
| Redis para fila, cache e locks | parcial (os defaults do config são `database`) | Redis em tudo, filas nomeadas |
| Dockerfiles e compose completos | parcial: `artisan serve`, rede externa, migrate no boot | php-fpm + nginx, rede interna, migrate como serviço manual |
| Sanctum × Passport | Sanctum; o login revoga todos os tokens; o token não expira | Sanctum, um token por aparelho, expira em 60 dias (D4) |
| Recuperar acesso | ✅ código de 6 dígitos com hash e limite de tentativas | reaproveitar o padrão |
| Storage S3/MinIO sem exigir serviço externo | ❌ exige MinIO | disco `photos`, local por padrão, S3 opcional (D8) |
| Imagem fora da requisição | ❌ dentro da requisição e da transação | `ProcessPhotoJob` e remoção do EXIF |
| Estados lost/found/sighting/resolved/cancelled | ❌ só LOST/FOUND/CANCELLED | máquina de estados explícita (D2) |
| Match pending/notified/confirmed/dismissed | ❌ sem `notified` | D3 |
| `match_actions` (auditoria) | ❌ apaga dismissed e pending | trilha completa, sem apagar nada |
| `report_characteristics` | ❌ | snapshot por registro |
| Matching em job idempotente | parcial: lock por entidade, corrida no par, sem upsert | lock por par + upsert + `ShouldBeUnique` (D6) |
| Score com explicação legível | ❌ o detalhamento é descartado; só há o resumo da IA | `score_breakdown` + `explanation` persistidos |
| Janela de tempo e qualidade dos dados no score | ❌ | incluídas (D6) |
| Registro de falhas e reprocessamento | parcial: só reprocessa a IA | `matching_runs` + `matches:reprocess` |
| Heurística, não IA de visão | o emPet tem IA opcional (OpenAI) | v1 sem IA; interface preparada (D6) |
| Notificações | database + OneSignal síncrono | fila `notifications`, `PushSender` (D7) |
| Scheduler com lembretes, limpeza e expiração | ❌ nenhuma tarefa | 4 entradas, fuso explícito (D7) |
| Autorização por política | ✅ Policies | manter, com matriz documentada |
| Paginação | parcial: `per_page` sem teto, `sort` livre | teto de 50 e `sort` só com colunas permitidas (D9) |
| Soft delete, timestamps, auditoria mínima | soft delete sim; auditoria só do admin | soft delete + trilha de estados |
| Testes com PostGIS real | ✅ 470 testes, banco PostGIS | manter o padrão, nunca SQLite (D12) |
| Testes de jobs e matching | parcial | testes fim a fim de matching e concorrência |

## Mobile: requisito × emPet

| Requisito | emPet | Novo projeto |
|---|---|---|
| Stack Expo/RN | SDK 55 com Expo Go | Expo com build de desenvolvimento (EAS) (D11) |
| Navegação | Expo Router com rotas tipadas | manter, sem os 23 casts `as never` |
| Token em armazenamento seguro | SecureStore | manter; deslogar só com 401 |
| Upload de imagem | pipeline bom (HEIC → JPEG, resize, EXIF) | reaproveitar o padrão e incluir câmera |
| Localização e mapa | react-native-maps, debounce, raio pelo zoom | manter, com cluster e aviso quando a região é a padrão |
| Telas: auth, recuperação, home mapa+lista, meus pets, pet+fotos, perdido, avistamento, matches | existem | refazer seguindo o contrato novo |
| Filtros | parcial (espécie e porte) | raio, status, espécie, porte, período |
| Detalhe com matches e ações | parcial (espalhado) | uma tela do registro com matches e ações |
| Notificações e configurações | lista in-app; sem push | lista, registro do token push e configurações |
| Estados loading, vazio, erro, offline, permissão negada | erro aparece como vazio; sem offline | os cinco estados em toda tela de dados |
| Nunca dados falsos em silêncio | sem mocks, mas usa a localização padrão sem avisar | aviso visível; erro aparece como erro |
| Testes de navegação, estados e validação | ❌ nenhum | jest-expo + RNTL desde a fundação |
| lint, typecheck, build | só lint | lint, typecheck, test e `expo export` |

## Lições levadas para o plano
1. Cada efeito colateral pesado vira job: imagem, notificação e matching.
2. Nada de apagar histórico de match; tudo passa por `match_actions`.
3. As invariantes ficam no banco: índice único parcial, NOT NULL, CHECK.
4. O detalhamento do score é persistido e devolvido pela API. O app não recalcula nada.
5. O app trata erro, vazio e offline como estados diferentes.
6. A documentação acompanha o código: cada issue atualiza a doc que toca.
