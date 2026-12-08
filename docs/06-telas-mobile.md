# 06 — Telas do app mobile (DESIGN BRIEF + SCREEN SPEC)

Status: PROPOSTA para ratificação junto com `docs/04-plano-fase-1.md` (2026-12-08). Autor: `fft-design-architect` (brief + spec numa só peça, a pedido; a profundidade dos leaves está incluída aqui).
Fontes vinculantes: `docs/palavras-do-founder.md` (seção MOBILE), `docs/decisoes-provisorias.md` (D10, D11), `docs/04-plano-fase-1.md` (M1–M6), `docs/03-contrato-api.md` + 03a–03d (endpoints numerados 1–49), `docs/02-modelo-de-dados.md` (§3.3 raça, §3.4 cor, §5 máquinas de estado), `docs/referencias/empet-mobile-recon.md`.

Regra de precedência: **03 decide campo, código de erro e regra de validação; este documento decide tela, texto, estado e navegação.** Se uma tela precisar de um campo que 03 não tem, a mudança vai primeiro para 03 (regra "Contrato" do plano 04). Prosa em pt-BR; rotas, componentes e identificadores em inglês.

Roteamento de design: app Expo único para iOS e Android. Leaf de convenção Apple: `fft-apple-designer`; leaf Android (interino): `fft-designer`. Nesta entrega, a pedido do controller, nenhum leaf foi despachado; a especificação abaixo já desce ao nível de tela que eles produziriam. Implementação: `fft-frontend` (M1–M6). Passeio do caminho da pessoa: `fft-ux-reviewer`, sobre capturas, em cada PR de tela (ver §0.3).

---

## 0. Brief (as quatro partes)

### 0.1 Diretrizes que governam este trabalho (checklist)

Ponteiros (verificar a versão vigente na hora da implementação; nenhum trecho é copiado aqui):
- Apple Human Interface Guidelines — https://developer.apple.com/design/human-interface-guidelines (tab bars, sheets, alerts, Dynamic Type, VoiceOver, maps, permission requests).
- Material 3 — https://m3.material.io (navigation bar, FAB, bottom sheets, dialogs, snackbars, chips, acessibilidade de alvo de toque).
- WCAG 2.2 — https://www.w3.org/TR/WCAG22/ (AA é o piso). Critérios usados abaixo: 1.1.1 conteúdo não textual; 1.3.1 informação e relações; 1.4.1 uso de cor; 1.4.3 contraste mínimo (4,5:1 texto, 3:1 texto grande); 1.4.4 redimensionar texto; 1.4.11 contraste não textual (3:1); 2.5.7 movimentos de arrastar (novo na 2.2); 2.5.8 tamanho de alvo mínimo (novo na 2.2, 24×24); 3.3.1 identificação de erro; 3.3.3 sugestão de erro; 3.3.7 entrada redundante; 3.3.8 autenticação acessível (mínimo); 4.1.2 nome, função, valor; 4.1.3 mensagens de status.
- Português do Brasil: todo texto visível em pt-BR; datas `dd/MM/yyyy` e `HH:mm` no fuso do aparelho (03 §1.11); números com vírgula decimal (`1,2 km`); rótulos de enum vindos de `GET /catalogs` (endpoint 13), nunca traduzidos no app.

As regras que importam neste app (cada uma é um item de aceite):

| # | Regra | Origem |
|---|---|---|
| G1 | Alvo de toque ≥ 44×44 pt no iOS e ≥ 48×48 dp no Android (o app usa **48** nos dois, token `size-touch`). Ícone menor ganha `hitSlop` até 48. Isso cobre com folga o piso AA de 24×24. | HIG, Material 3, WCAG 2.5.8 |
| G2 | Fonte do sistema (SF Pro / Roboto) com `allowFontScaling` ligado. Layout aguenta 200% sem cortar texto nem botão; só rótulo da tab bar e texto de marcador de mapa têm `maxFontSizeMultiplier={1.3}`. | HIG Dynamic Type, WCAG 1.4.4 |
| G3 | Status de registro **nunca só por cor**: sempre glifo + rótulo em texto (badge) ou glifo + `accessibilityLabel` (marcador). | WCAG 1.4.1 |
| G4 | Todo marcador de mapa, cluster, foto de carrossel e botão só-ícone tem `accessibilityLabel` em pt-BR (texto definido por tela). Carrossel de fotos: `accessibilityRole="adjustable"` com `accessibilityActions` increment/decrement e rótulo "Foto 2 de 4 de Rex". | WCAG 1.1.1, 4.1.2 |
| G5 | Nenhuma função depende de arrastar: mapa tem botões +/−, "Minha localização", "Buscar nesta área" e o modo lista como alternativa completa; reordenar foto usa "Tornar capa"/"Mover para a esquerda/direita"; nenhum slider (raio é escolhido por chips). | WCAG 2.5.7 |
| G6 | Código de recuperação aceita colar e autopreenchimento (`textContentType="oneTimeCode"`, `autoComplete="one-time-code"`); senha aceita gerenciador de senhas (`textContentType="password"/"newPassword"`). | WCAG 3.3.8 |
| G7 | Mudança de estado assíncrona (enviado, erro, offline, foto pronta) é anunciada ao leitor de tela (`AccessibilityInfo.announceForAccessibility` ou `accessibilityLiveRegion="polite"` no Android). | WCAG 4.1.3 |
| G8 | Contraste: texto ≥ 4,5:1; borda/ícone de controle e marcador ≥ 3:1 contra o fundo. Valores medidos na §3. | WCAG 1.4.3, 1.4.11 |
| G9 | Erro de campo aparece junto ao campo, em texto, e o primeiro campo com erro recebe foco após o envio. | WCAG 3.3.1, 3.3.3 |
| G10 | Navegação nativa por plataforma: header com voltar à esquerda no iOS e voltar do sistema no Android; alertas destrutivos com `Alert.alert` (nativo nas duas plataformas, botão destrutivo `style: 'destructive'` no iOS). | HIG, Material 3 |
| G11 | **Nunca dado fictício** quando a API falha; erro nunca aparece como vazio; localização padrão nunca é usada sem um indicador visível. | Founder, D11 |

### 0.2 Direção de composição (resumo; o detalhe está nas §2–§6)
- Quatro abas: **Início**, **Meus pets**, **Notificações**, **Ajustes**. "Reportar" é um **FAB estendido** no Início (Material) que abre uma folha de ações com três escolhas; no iOS a mesma peça aparece como botão flutuante com rótulo, acima da tab bar. Não há aba central de ação: a tab bar do HIG é navegação, não comando. "Reportar perdido" também vive no detalhe do pet (o caminho mais curto do tutor).
- Início é **um mapa e uma lista do mesmo conjunto**, com alternância no topo. A lista é o modo padrão quando o leitor de tela está ligado.
- Formulário longo (pet, registro) é **dividido em passos curtos** com rotas próprias, para o voltar do sistema voltar um passo.
- Tudo que é público mostra a **área aproximada** (círculo), nunca o ponto exato (D10).
- Reaproveita do app antigo: camadas (types → query-keys → api → hook → schema → tela), `mapApiErrors`, guarda por `useSegments`, pipeline de foto, construtor multipart, seletor de local com alfinete fixo no centro, `notification-route.ts`. Evita: logout em qualquer erro de boot, erro como vazio, região padrão silenciosa, `Image` puro (usa `expo-image`), `tracksViewChanges` ligado, casts `as never`.

### 0.3 Barra de aceite (GOLDEN para cada PR M1–M6)
1. Cada tela de dados renderiza os estados da sua tabela (§5) e cada estado tem um teste RNTL (§7).
2. Nenhum caminho de erro (rede, 5xx, 503, timeout) renderiza `Empty`; um teste prova isso por tela de lista.
3. G1–G11 conferidos: lista de alvos < 48 vazia (inspeção do código: nenhum `Pressable` sem `min-h-touch`/`hitSlop`); todos os marcadores e botões só-ícone com `accessibilityLabel`.
4. Cópias da tela iguais às desta spec, ou a mudança registrada aqui no mesmo diff.
5. Caminho da pessoa (§0.4): capturas de cada passo e de cada estado sem saída na cabeça da PR, e o PASS de `fft-ux-reviewer` registrado nessa cabeça. **Prova em estado real:** o passeio em aparelho fica NÃO VERIFICADO até o founder autorizar simulador ou build de desenvolvimento (plano 04, "Real-state proof"); até lá as capturas vêm de testes RNTL com `toJSON()`/snapshots de texto, e a PR diz isso.
6. `lint`, `typecheck`, `test`, `build:check` verdes.

### 0.4 O caminho da pessoa

Três caminhos cobrem o produto. Coluna "hoje" não se aplica: o app é novo.

**Caminho A — tutor que perdeu o pet (o principal)**

| # | A pessoa está em | Vê | Toca | Alternativa |
|---|---|---|---|---|
| A1 | Boas-vindas | "Ajude pets perdidos a voltar para casa" | **Criar conta** | Entrar |
| A2 | Cadastro | nome, e-mail, senha, aceite | **Criar conta** | Já tenho conta |
| A3 | Início (pedido de localização) | explicação + "Permitir localização" | **Permitir** | Agora não → `LocationDenied` |
| A4 | Meus pets (vazio) | "Você ainda não cadastrou nenhum pet" | **Cadastrar pet** | voltar ao Início |
| A5 | Cadastro do pet (4 passos) | dados, aparência, fotos, revisão | **Salvar pet** | voltar um passo |
| A6 | Detalhe do pet | fotos, dados | **Reportar como perdido** | Editar |
| A7 | Reportar perdido (3 passos) | onde, quando/contexto, revisão | **Publicar** | voltar um passo |
| A8 | Publicado | "Estamos procurando correspondências" | **Ver registro** | Ir para o início |
| A9 | Notificação "Possível correspondência para Rex" | push ou aba Notificações | **toque na notificação** | — |
| A10 | Detalhe da correspondência | fotos lado a lado, nota, motivos | **É o meu pet** → diálogo → **Confirmar** | Não é o meu pet (com motivo) |
| A11 | Registro resolvido | "Rex foi marcado como encontrado" | **OK** | — |
| A12 (alternativo) | Detalhe do registro | — | **Marcar como encontrado** | Cancelar registro |

**Caminho B — quem encontrou ou viu um animal**

| # | Está em | Vê | Toca | Alternativa |
|---|---|---|---|---|
| B1 | Início | FAB "Reportar" | **Reportar** → "Encontrei um animal" ou "Vi um animal na rua" | "Perdi meu pet" |
| B2–B6 | Fluxo encontrado/avistado | onde, quando, animal, fotos, revisão | **Publicar** | voltar um passo |
| B7 | Publicado | "Avisaremos o tutor se houver correspondência" | **Ver registro** | Ir para o início |
| B8 | Meus pets ▸ Registros ▸ registro | estado, ações | **Peguei o animal** (avistado→encontrado) ou **O animal voltou / foi entregue** | Cancelar |
| B9 | Notificação "O tutor confirmou" | registro resolvido | **Ver registro** | — |

**Caminho C — quem reconhece um perdido na rua**: Início → toca o registro → **Vi esse pet** → onde e quando (+ foto, nota) → **Enviar** → "O tutor foi avisado".

**Tabela de estados sem saída (cada um com um caminho para frente e um para trás)**

| Estado | Para frente | Para trás |
|---|---|---|
| Localização negada | Abrir Ajustes do aparelho; Escolher uma área no mapa | Ver lista da área escolhida antes |
| Sem conexão no boot com sessão | dados em cache (se houver) + "Tentar de novo" | — (sessão mantida) |
| Erro de API em qualquer lista | Tentar de novo | aba anterior / voltar |
| Pet já tem registro aberto (409 `report.already_open_for_pet`) | Ver registro aberto (`meta.reportId`) | voltar ao pet |
| Excluir pet com registro aberto (409 `pet.has_open_report`) | Ver registro para encerrar | Cancelar |
| Match: candidato encerrado (409 `match.candidate_closed`) | Ver outras correspondências | voltar |
| Sessão expirada (401) | Entrar de novo (volta à rota pedida depois) | Boas-vindas |
| Código de recuperação vencido/esgotado | Pedir novo código | voltar ao e-mail |
| Foto falhou no processamento | Remover e enviar de novo | manter as outras |
| Mapa truncado (300 pontos) | Aproximar o mapa; ver em lista | — |
| Área grande demais (bbox > 100 km) | Aproximar o mapa | ver em lista |
| **Após confirmar match: como falar com quem achou?** | **sem caminho na fase 1** — ver Q1 (§8). A tela de sucesso diz isso honestamente. | — |

---

## 1. Diretrizes aplicadas a um app Expo multiplataforma (decisões)

| Tema | iOS | Android | Decisão no app |
|---|---|---|---|
| Ação principal | botão no conteúdo/toolbar | FAB | FAB estendido com rótulo "Reportar" nos dois (o rótulo resolve a ambiguidade do ícone no iOS) |
| Folhas | sheet com detents | bottom sheet modal | `@gorhom/bottom-sheet` `BottomSheetModal` nos dois; filtros como rota `formSheet` (Expo Router `presentation: 'formSheet'`) |
| Confirmação destrutiva | `Alert` com botão destrutivo | dialog M3 | `Alert.alert` nativo; texto diz o efeito, não "Tem certeza?" |
| Feedback breve | HUD/banner | snackbar | `Toast` próprio (§4.7), sempre anunciado |
| Voltar | swipe + botão | botão do sistema | Stack nativo; formulários sujos pedem confirmação ao sair ("Descartar alterações?") |
| Seletor de data/hora | `@react-native-community/datetimepicker` inline/compact | diálogo | componente `DateTimeField` que usa o nativo de cada um |
| Tema | — | — | Fase 1 só claro (`userInterfaceStyle: "light"`); escuro é Q-D2 |

## 2. Mapa de navegação (Expo Router)

```
mobile/src/app/
  _layout.tsx                    Providers (QueryClient, SafeArea, GestureHandler, BottomSheetModalProvider), <AuthGate/>, <OfflineBanner/>, <ToastHost/>
  index.tsx                      Redirect: sessão → /(app)/(tabs) ; sem sessão → /(auth)/welcome
  (auth)/
    _layout.tsx                  Stack; se há sessão → Redirect para /(app)/(tabs)
    welcome.tsx                  M2
    login.tsx                    M2
    register.tsx                 M2
    forgot-password/
      _layout.tsx                ResetFlowProvider (email, resetToken em memória; nunca em disco)
      index.tsx                  M2 passo 1: e-mail
      code.tsx                   M2 passo 2: código
      new-password.tsx           M2 passo 3: nova senha
  (app)/
    _layout.tsx                  Stack; sem sessão → Redirect /(auth)/welcome
    (tabs)/
      _layout.tsx                Tabs: index "Início" · pets "Meus pets" · notifications "Notificações" (badge) · settings "Ajustes"
      index.tsx                  M3 Início (mapa/lista + FAB Reportar)
      pets.tsx                   M4 Meus pets (segmento "Pets" M4 | "Registros" M6)
      notifications.tsx          M6
      settings.tsx               M2 (mínimo: Sair) → M6 (completo)
    filters.tsx                  M3 formSheet
    location-picker.tsx          M3 modal (usado por M3 "escolher área", M5, M6)
    pets/new/_layout.tsx         M4 PetFormProvider (RHF) — passos: index (dados), appearance, photos, review
    pets/[petId]/index.tsx       M4 detalhe do pet
    pets/[petId]/edit.tsx        M4 edição (uma tela com seções; fotos com ações imediatas)
    reports/new/lost/[petId]/_layout.tsx   M5 ReportDraftProvider (RHF + idempotencyKey)
      index.tsx (onde) · details.tsx (quando e contexto) · review.tsx
    reports/new/found/_layout.tsx          M5 ReportDraftProvider
      index.tsx (tipo) · where.tsx · when.tsx · animal.tsx · photos.tsx · review.tsx
    reports/new/success.tsx      M5 ?reportId&kind
    reports/[reportId]/index.tsx M6 detalhe (visão dono × pública)
    reports/[reportId]/edit.tsx  M6
    reports/[reportId]/resolve.tsx   M6 modal "Marcar como encontrado"/"O animal voltou"
    reports/[reportId]/matches.tsx   M6
    reports/[reportId]/sightings/index.tsx  M6
    reports/[reportId]/sightings/new.tsx    M6 "Vi esse pet"
    matches/[matchId]/index.tsx  M6
    matches/[matchId]/dismiss.tsx    M6 modal
    settings/notifications.tsx   M6
    settings/account.tsx         M6
    settings/change-password.tsx M6
    settings/delete-account.tsx  M6
    settings/privacy.tsx         M6 (texto estático: localização aproximada, fotos sem GPS)
```

Rotas tipadas (`experiments.typedRoutes`), sem `as never`. Um link entre issues (ex.: o sucesso de M5 apontando para o detalhe de M6) é adicionado pela issue posterior.

**Regras do `AuthGate`** (M1, testadas em §7):
1. Boot: lê o token do SecureStore (`auth_token`) e o `expiresAt`. Sem token → `(auth)/welcome`. Com token → entra direto em `(app)` (otimista) e chama `GET /me` (7) em segundo plano.
2. `GET /me` com falha de rede, timeout, 5xx ou 503 → **mantém a sessão**, mostra `OfflineBanner`/`ErrorState` nas telas; nunca limpa o token.
3. Qualquer 401 (`auth.unauthenticated` ou `auth.token_expired`) em qualquer chamada → limpa SecureStore e cache do Query, vai para `(auth)/login` com aviso "Sua sessão expirou. Entre de novo." e guarda a rota pedida (`pendingHref`) para voltar depois do login. 422 `auth.invalid_credentials` **não** é 401 e não desloga.
4. `expiresAt` já vencido no boot → trata como 401 sem chamar a API.
5. Deep link ou toque em notificação sem sessão → guarda `pendingHref`, mostra login, segue para o alvo depois.
6. Logout (3): chama a API; mesmo se falhar por rede, limpa o local e avisa "Você saiu deste aparelho." O dispositivo de push é removido pelo backend.

## 3. Tokens de design (mínimos, NativeWind)

Paleta **provisória**: a identidade de marca é do `fft-brand-architect` e pode trocar `primary`. Os papéis e os pares de contraste ficam. Contrastes medidos (fórmula WCAG de luminância relativa) com os hex abaixo.

**Cores de papel** (`tailwind.config.ts` → `theme.extend.colors`):

| Token | Hex | Uso | Contraste medido |
|---|---|---|---|
| `primary` | `#0E7C66` | botões primários, links, seleção | branco sobre ele 5,13:1 |
| `primary-tint` | `#E6F4F1` | fundo de chip selecionado | `primary` sobre ele 4,54:1 |
| `ink` | `#101828` | texto principal | 17,75:1 no branco |
| `ink-muted` | `#475467` | texto secundário | 7,69:1 |
| `ink-subtle` | `#667085` | dica, placeholder, metadado | 4,97:1 |
| `line` | `#D0D5DD` | divisória decorativa (não é borda de controle) | — |
| `line-strong` | `#667085` | borda de campo e de chip (contraste não textual) | 4,97:1 |
| `surface` / `canvas` | `#FFFFFF` / `#F9FAFB` | cartão / fundo de tela | — |
| `danger` | `#B42318` | erro, ação destrutiva | 6,57:1 |
| `warning-ink` / `warning-tint` | `#93370D` / `#FFFAEB` | aviso de área escolhida | 7,21:1 |
| `offline` | `#344054` | faixa "Sem conexão" (texto branco) | 10,46:1 |

**Cores de status do registro** — sempre em par com glifo e rótulo (G3). Glifos do conjunto `lucide-react-native` (reaproveitado do app antigo; entra em M1).

| Status | Token | Hex (sólido / tint) | Glifo | Rótulo | Contraste (branco/sólido · sólido/tint · sólido/mapa `#E8EAED`) |
|---|---|---|---|---|---|
| `lost` | `status-lost` | `#B42318` / `#FEF3F2` | `search` | Perdido | 6,57 · 6,05 · 5,45 |
| `found` | `status-found` | `#067647` / `#ECFDF3` | `hand-heart` | Encontrado | 5,69 · 5,40 · 4,72 |
| `sighting` | `status-sighting` | `#B54708` / `#FFFAEB` | `eye` | Avistado | 5,43 · 5,20 · 4,50 |
| `resolved` | `status-resolved` | `#1849A9` / `#EFF8FF` | `circle-check` | Resolvido | 8,19 · 7,62 · 6,79 |
| `cancelled` | `status-cancelled` | `#475467` / `#F2F4F7` | `circle-x` | Cancelado | 7,69 · 6,98 · 6,38 |

`StatusBadge` = tint de fundo + glifo e rótulo na cor sólida (texto 13/18 semibold). `ReportMarker` = círculo sólido com glifo branco e borda branca de 2 pt (separa do mapa escuro ou satélite). O rótulo do status vem de `catalogs.reportStatuses`; o glifo e a cor vêm de um mapa local `reportStatusVisual` com caso `unknown` (enum novo → glifo `circle-help`, cor `cancelled`, rótulo do catálogo).

**Tipografia** (fonte do sistema; tamanhos em pt/sp, escalam com o sistema):

| Token | Tamanho/altura | Peso | Uso |
|---|---|---|---|
| `text-display` | 28/34 | bold | título de boas-vindas, sucesso |
| `text-title` | 22/28 | semibold | título de tela grande |
| `text-headline` | 17/24 | semibold | título de seção, nome em cartão |
| `text-body` | 16/24 | regular | corpo, campos |
| `text-callout` | 15/20 | regular | descrição em cartão |
| `text-caption` | 13/18 | regular/semibold | metadado, badge |
| `text-micro` | 11/13 | semibold | só rótulo de tab bar e contagem de cluster |

**Espaçamento** (grade de 4): `space-1`=4, `space-2`=8, `space-3`=12, `space-4`=16 (margem lateral padrão), `space-5`=20, `space-6`=24 (entre seções), `space-8`=32, `space-10`=40. **Tamanhos:** `size-touch`=48 (alvo mínimo), `size-avatar`=56, `size-thumb`=72, `size-marker`=36 (o alvo do marcador é 48 com `hitSlop`). **Raio:** `radius-sm`=6 (chip, badge), `radius-md`=10 (campo, botão), `radius-lg`=16 (cartão, folha), `radius-full` (FAB, avatar).

## 4. Componentes de estado compartilhados (M1)

Todos em `mobile/src/components/state/`. Uma tela de dados escolhe o estado por um único helper `resolveQueryState(query, { isOnline })` que devolve `loading | empty | error | offline | success`; **erro tem prioridade sobre vazio** e é decidido por `query.isError`, nunca por `data.length === 0`.

| Componente | Quando | O que mostra | Regras |
|---|---|---|---|
| `Loading` | primeira carga | **Skeleton** quando a forma do conteúdo é conhecida (lista, detalhe, cartão); **spinner** só em ação dentro de botão, em envio e em tela sem forma conhecida. Nada aparece nos primeiros 300 ms (evita piscar). | `accessibilityLabel="Carregando"`; skeleton sem animação quando "reduzir movimento" está ligado |
| `Empty` | resposta 200 com lista vazia | ícone, título, texto curto e **uma ação** (ex.: "Cadastrar pet") | nunca recebe erro; prop `action` obrigatória exceto onde a spec diz "sem ação" |
| `ErrorState` | erro de rede, timeout, 5xx, 503, 403, 404 | mensagem do `ApiError.message` (pt-BR) ou da tabela abaixo + **Tentar de novo** | mostra `X-Request-Id` em `text-caption` ("Código: …") para suporte; 404 usa `NotFound` (variante sem retry, com "Voltar") |
| `OfflineBanner` | `onlineManager` = offline | faixa `offline` no topo: "Sem conexão. Mostrando o que já foi carregado." (com dados) ou "Sem conexão." | anunciada ao entrar e ao sair ("Conexão restabelecida"); com conexão de volta, queries ativas refazem |
| `LocationDenied` | permissão negada, serviço de localização desligado, ou posição não obtida em 10 s | explicação + **Abrir Ajustes** (`Linking.openSettings()`) + **Escolher uma área no mapa** (abre `location-picker`) | se o SO ainda permite perguntar (`canAskAgain`), o primeiro botão é **Permitir localização** |
| `ChosenAreaChip` | toda tela que usa a área escolhida no lugar da posição real | chip `warning` persistente: "Área escolhida — não é sua localização" + "Trocar" | nunca some enquanto a posição real não for usada |
| `PhotoTile` | toda foto em formulário/detalhe | estados `local`, `uploading` (progresso), `processing` ("Processando foto…"), `ready`, `failed` ("Não deu para processar. Remova e envie de novo.") | rótulo de acessibilidade inclui o estado |
| `Toast` | só sucesso breve ou falha de ação em segundo plano que não bloqueia (ex.: marcar notificação como lida) | texto curto, ≥ 4 s, anunciado | erro que exige ação da pessoa **nunca** é só toast |
| `InlineError` | erro de campo (422) e erro de envio de formulário (409, 429, 5xx no submit) | texto `danger` junto ao campo; erro de envio em faixa no topo do formulário, fixa até a próxima tentativa | foco no primeiro campo com erro (G9) |

**Mapa erro → UI** (`mobile/src/services/api/error-ui.ts`, por `code`):

| HTTP / code | UI |
|---|---|
| rede/timeout (15 s) | offline → `OfflineBanner`; online → `ErrorState` "Não foi possível conectar. Verifique sua internet e tente de novo." |
| 401 | `AuthGate` regra 3 |
| 403 `forbidden` / `match.not_owner` | `ErrorState` "Você não tem acesso a este conteúdo." (sem retry, com Voltar) |
| 404 | `NotFound` "Este registro não está mais disponível." |
| 409 (qualquer) | mensagem específica da tela (§5); se não houver, `ApiError.message` em `InlineError` + refetch do recurso |
| 413 `request.too_large` | "As fotos ficaram grandes demais. Remova alguma e tente de novo." |
| 422 `validation.failed` | `mapApiErrors` → campos; chaves sem campo na tela → faixa do formulário |
| 429 | "Muitas tentativas. Tente de novo em {n} s." com contagem regressiva de `meta.retryAfter`; botão desabilitado até zerar |
| 500 / 503 | `ErrorState` "Algo deu errado do nosso lado. Tente de novo em instantes." |

**Regra offline para ações:** sem conexão, botões que enviam ficam desabilitados com o motivo visível abaixo ("Você está sem conexão. Conecte-se para publicar."). Não há fila de envio offline na fase 1; o rascunho de formulário fica em memória enquanto a tela estiver aberta. Não há cache persistido em disco na fase 1: num boot offline, telas de dados mostram `ErrorState` variante offline ("Sem conexão. Conecte-se para ver os registros.") — nunca `Empty`.

## 5. Telas

Convenção das tabelas de estado: **L** loading · **V** vazio · **E** erro · **O** offline · **P** permissão de localização negada · **S** sucesso. "—" = não se aplica.

### 5.1 Boas-vindas — M2 — `/(auth)/welcome`
- **Propósito:** apresentar o app e levar a criar conta ou entrar. **Dados:** nenhum.
```
┌──────────────────────────────┐
│        [ilustração pet]      │
│ Ajude pets perdidos a        │
│ voltar para casa             │  text-display
│ Cadastre seus pets, avise    │
│ quando um se perder e veja   │
│ animais encontrados perto.   │
│ [ Criar conta ]  primário    │
│ [ Entrar ]       secundário  │
└──────────────────────────────┘
```
- **Estados:** S apenas. Sem conexão: `OfflineBanner` aparece; botões continuam (as próximas telas tratam).
- **A11y:** ilustração `accessible={false}` (decorativa); título com `accessibilityRole="header"`.

### 5.2 Entrar — M2 — `/(auth)/login`
- **Escreve:** `POST /auth/login` (2) com `deviceName` (= `Device.deviceName` do `expo-device`, adicionado em M1; fallback "iPhone"/"Android").
- **Campos:** `email` (obrig., formato e-mail, `keyboardType="email-address"`, `autoCapitalize="none"`, `autoComplete="email"`), `password` (obrig., `secureTextEntry`, botão mostrar/ocultar com rótulo "Mostrar senha").
```
│ Entrar                       │
│ E-mail     [              ]  │
│ Senha      [          ][👁]  │
│            Esqueci a senha → │
│ [ Entrar ]                   │
│ Não tem conta? Criar conta   │
```
- **Ações:** Entrar → sessão gravada no SecureStore → `pendingHref` ou Início.

| Estado | O que a pessoa vê |
|---|---|
| L | botão "Entrar" com spinner, campos desabilitados |
| E | 422 `auth.invalid_credentials`: "E-mail ou senha incorretos." sob o e-mail (do `errors.email`); 429: contagem regressiva; 5xx: faixa "Algo deu errado…" com o botão reativado |
| O | botão desabilitado + "Você está sem conexão." |
| S | navega; toast nenhum |

### 5.3 Criar conta — M2 — `/(auth)/register`
- **Escreve:** `POST /auth/register` (1). Entra logado ao terminar.
- **Campos (espelham 03a §1):** `name` 2..120 (trim) · `email` RFC ≤190, minúsculo antes de enviar · `password` ≥8 com ao menos 1 letra e 1 número · `passwordConfirmation` igual · aceite de termos e privacidade (checkbox obrigatório; ao marcar grava `acceptedTermsAt = new Date().toISOString()`; links "Termos" e "Privacidade" abrem `settings/privacy`). Regra de senha mostrada como dica antes do erro: "Mínimo de 8 caracteres, com letras e números."
- **Estados:** como Entrar; 422 em `email` ("Este e-mail já está em uso." vem do backend) no campo. S → Início, passo A3 (pedido de localização).
- **A11y:** checkbox com `accessibilityRole="checkbox"` e `accessibilityState={{checked}}`; o texto do aceite é o rótulo.

### 5.4 Recuperar acesso — M2 — `/(auth)/forgot-password/{index,code,new-password}`
- **Passo 1 (e-mail):** `POST /auth/forgot-password` (4). Resposta 202 sempre → passo 2 com "Se o e-mail estiver cadastrado, enviamos um código de 6 dígitos. Ele vale por 15 minutos."
- **Passo 2 (código):** `POST /auth/verify-reset-code` (5). Um campo único de 6 dígitos (`keyboardType="number-pad"`, G6), não seis caixas. "Reenviar código" desabilitado por 60 s com contagem; 429 mostra o tempo do `retryAfter`. Erros: `auth.reset_code_invalid` → "Código incorreto. Restam {attemptsLeft} tentativas."; `auth.reset_code_expired` → "Este código venceu ou as tentativas acabaram." + **Pedir novo código** (volta ao passo 1 com o e-mail preenchido, WCAG 3.3.7).
- **Passo 3 (nova senha):** `POST /auth/reset-password` (6) com `email`, `resetToken`, `password`, `passwordConfirmation`. 204 → login com toast "Senha alterada. Entre com a nova senha." `auth.reset_token_invalid` → "O tempo para trocar a senha acabou. Peça um novo código." + volta ao passo 1.
- `resetToken` vive só em memória (`ResetFlowProvider`); sair do fluxo apaga.

| Estado | Passo 1 | Passo 2 | Passo 3 |
|---|---|---|---|
| L | spinner no botão "Enviar código" | spinner em "Confirmar" | spinner em "Salvar senha" |
| E | 422 no campo; 429 contagem | mensagens acima | 422 nos campos; token inválido acima |
| O | botão desabilitado + motivo | idem | idem |
| S | passo 2 | passo 3 | login |

### 5.5 Início — M3 — `/(app)/(tabs)/index`
- **Propósito:** ver registros abertos perto, no mapa ou em lista, e reportar.
- **Lê:** `GET /reports/map` (39) com `bbox` da região visível; `GET /reports` (38) com `lat`,`lng` = centro da região e `radius_km` (ver abaixo), `useInfiniteQuery` `per_page=15`; `GET /catalogs` (13) para rótulos e `limits`. Filtros da §5.6 vão nos dois.
- **Centro da busca:** posição real (expo-location, `Accuracy.Balanced`) **ou** a área escolhida pela pessoa (persistida no Zustand com `persist` em AsyncStorage). Nunca um padrão silencioso (G11).
- **Raio a partir do zoom:** no mapa, `radius_km` da lista = metade da diagonal da região visível, limitado a 0,5..50 (`limits.maxRadiusKm`). Se a diagonal passar de 100 km, a busca não é feita e aparece "Aproxime o mapa para buscar." Com filtro de raio aplicado na lista, ao voltar ao mapa a região é ajustada para caber o círculo.
- **"Buscar nesta área":** depois que a pessoa move o mapa, aparece o botão flutuante "Buscar nesta área"; só ele dispara nova busca (evita gastar o limite `geo-read` 60/min e mantém mapa e lista coerentes). Primeira carga e "Minha localização" buscam sozinhos.
```
┌──────────────────────────────┐
│ [Mapa | Lista]    [Filtros•2]│  segment + botão (badge = nº de filtros ativos)
│ (◎ Perto de você) ou         │
│ (⚠ Área escolhida — não é    │
│    sua localização · Trocar) │
│ ┌──────────── mapa ────────┐ │
│ │   ●🔍  ●👁   (12)        │ │  marcadores + clusters
│ │      [Buscar nesta área] │ │
│ │                  [+] [−] │ │
│ │                  [◎]     │ │  minha localização
│ └──────────────────────────┘ │
│ ┌ prévia ao tocar marcador ┐ │
│ │[foto] ⓘPerdido · Rex     │ │
│ │ Cão · médio · há 2 dias  │ │
│ │ [Ver detalhes]           │ │
│ └──────────────────────────┘ │
│               (+ Reportar)   │  FAB estendido
└──────────────────────────────┘
Lista: cartão = [thumb 72] badge de status · título · "Cão · médio · caramelo" · "a 1,2 km · há 2 dias" · locationNote
```
- **Título do cartão:** `lost` → nome do pet ("Rex"); `found`/`sighting` → "{espécie} {encontrado|avistado}" ("Cão encontrado"). Registro meu (`isMine`) ganha selo "Seu registro".
- **FAB "Reportar"** abre folha: "Perdi meu pet" (→ escolher pet: se 0 pets, "Cadastre o pet primeiro" → `pets/new`; se 1, direto; se vários, lista) · "Encontrei um animal" (→ `reports/new/found` com `kind=found`) · "Vi um animal na rua" (`kind=sighting`).
- **Pedido de localização (primeira vez):** antes do diálogo do SO, um cartão explica "Para mostrar animais perto de você, usamos sua localização só enquanto o app está aberto." · **Permitir localização** · Agora não.

| Estado | Mapa | Lista |
|---|---|---|
| L | mapa visível com indicador "Buscando…" no topo; marcadores anteriores ficam esmaecidos | 4 cartões skeleton |
| V | mapa sem marcadores + cartão "Nenhum registro aberto nesta área nos filtros atuais." · **Ampliar área** (raio×2) · Limpar filtros | mesmo texto e ações em `Empty` |
| E | marcadores anteriores somem; cartão `ErrorState` sobre o mapa "Não foi possível carregar os registros." · Tentar de novo | `ErrorState` (nunca `Empty`) |
| O | `OfflineBanner`; mapa mostra o que já veio (se veio) com "Dados de {HH:mm}"; "Buscar nesta área" desabilitado | idem com lista em cache, ou `ErrorState` offline |
| P | sem área escolhida: tela inteira `LocationDenied` (sem mapa de fundo falso). Com área escolhida: funciona normal com `ChosenAreaChip` fixo | idem |
| truncado | `meta.truncated` → faixa "Mostrando 300 registros. Aproxime o mapa para ver todos." · Ver em lista | — |
| S | marcadores + clusters | lista paginada; rodapé "Carregando mais…" e, no fim, "Fim da lista" |

- **A11y:** com leitor de tela ligado (`AccessibilityInfo.isScreenReaderEnabled`), Início abre em **Lista**. Marcador: "{Rótulo do status}, {título}, há {tempo}" (ex.: "Perdido, Rex, há 2 dias"). Cluster: "{n} registros. Toque para aproximar." FAB: "Reportar um pet perdido, encontrado ou avistado". Segmento Mapa/Lista com `accessibilityRole="tab"` e estado selecionado.
- **Cópia-chave:** "Perto de você" · "Área escolhida — não é sua localização" · "Buscar nesta área" · "Aproxime o mapa para buscar." · "Nenhum registro aberto nesta área nos filtros atuais."

### 5.6 Filtros — M3 — `/(app)/filters` (formSheet)
- **Estado:** Zustand `useHomeFilters` (não persistido entre sessões, exceto raio). Aplica ao mapa e à lista.

| Filtro | Controle | Valores | Padrão | Parâmetro |
|---|---|---|---|---|
| Raio | chips de escolha única | 1, 2, 5, 10, 25, 50 km | 10 (`limits.defaultRadiusKm`) | `radius_km` (lista; mapa ajusta a região) |
| Status | chips múltiplos (glifo + rótulo) | Perdido, Encontrado, Avistado; ao menos 1 | os três | `status` |
| Espécie | segmento | Todas, Cão, Gato | Todas | `species` |
| Porte | chips múltiplos | Pequeno, Médio, Grande | nenhum (= todos) | `size` |
| Período | chips de escolha única | Últimas 24 h, 7 dias, 30 dias, 90 dias, Qualquer data | 30 dias | `occurred_from` (agora − período; "Qualquer" = 365 dias) |

- Rodapé fixo: **Limpar** · **Aplicar filtros** (sem contagem prévia de resultados: ela exigiria outra chamada). Desmarcar o último status mostra "Escolha ao menos um tipo." e desabilita Aplicar.
- **Estados:** sem dados remotos (rótulos vêm do catálogo em cache; sem catálogo → `ErrorState` "Não foi possível carregar as opções." · Tentar de novo).
- **A11y:** cada grupo com `accessibilityRole="radiogroup"` ou lista de `checkbox`; título de grupo como header.

### 5.7 Seletor de local — M3 (reusado em M5/M6) — `/(app)/location-picker`
- Alfinete fixo no centro (padrão do app antigo); a pessoa move o mapa **ou toca** num ponto (o mapa centraliza no toque — G5) **ou** usa "Minha localização". Botões +/−.
- Região inicial: posição real; senão a área escolhida; senão visão do Brasil com instrução "Aproxime e posicione o alfinete no local." **Confirmar** fica desabilitado até `latitudeDelta ≤ 0,05` com "Aproxime mais para marcar com precisão."
- Parâmetro `purpose`: `home-area` ("Escolher área de busca"), `report-lost` ("Onde ele foi visto pela última vez?"), `report-found` ("Onde você encontrou/viu o animal?"), `sighting` ("Onde você viu este pet?"), `notify-home` ("Perto de onde você mora"). O resultado volta por um store (`useLocationPickerResult`), não por parâmetro de rota.
- Aviso de privacidade conforme `purpose`: report → "Os outros veem só uma área aproximada (cerca de 150 m), nunca o ponto exato."; sighting → "Este ponto exato vai para o tutor. Marque onde viu o animal, não um endereço de casa."; notify-home → "Basta marcar perto de casa; não precisa ser o endereço."
- A11y: alfinete com rótulo "Local marcado: centro do mapa"; ao confirmar, anuncia "Local marcado".

### 5.8 Meus pets — M4 (segmento Registros: M6) — `/(app)/(tabs)/pets`
- **Lê:** `GET /pets` (22), `sort=-createdAt`, infinito. Segmento **Registros**: `GET /me/reports` (37) com chips de status (Abertos · Resolvidos · Cancelados).
```
│ Meus pets          [+ Novo]  │
│ [Pets | Registros]           │
│ [foto] Rex                   │
│        Cão · SRD · médio     │
│        ⓘ Perdido desde 06/12 │  quando openReport ≠ null
```
- Toque no cartão → `pets/[petId]`. Cartão de registro → `reports/[reportId]` com badge, título e "{matchCounts.open} correspondências novas".

| Estado | Pets | Registros |
|---|---|---|
| L | 3 skeletons | 3 skeletons |
| V | "Você ainda não cadastrou nenhum pet." · **Cadastrar pet** | "Você não tem registros {abertos}." · **Reportar** (abre a folha do FAB) |
| E | `ErrorState` | `ErrorState` |
| O | banner + cache ou `ErrorState` offline; "+ Novo" desabilitado | idem |
| S | lista | lista |

### 5.9 Cadastrar / editar pet — M4 — `/(app)/pets/new/*` e `/(app)/pets/[petId]/edit`
- **Escreve:** criação `POST /pets` (23) multipart com `photos[]` e `Idempotency-Key`; edição `PATCH /pets/{pet}` (25) sem fotos; fotos na edição: `POST /pets/{pet}/photos` (27), `DELETE …/photos/{photo}` (28), `PUT …/photos/order` (29), cada uma **imediata**. **Lê:** `GET /catalogs` (13), `GET /breeds?species=` (14, com `search` ≥ 2 caracteres), `GET /characteristics?species=` (15).
- **Passos da criação:** 1 Dados · 2 Aparência · 3 Fotos · 4 Revisão. Indicador "Passo 2 de 4" em texto. A edição é uma tela única com as mesmas seções.

| Campo | Controle | Validação (Zod, espelha 03b) | Cópia |
|---|---|---|---|
| `name` | texto | obrig., 1..60, trim | "Nome" |
| `species` | segmento Cão/Gato | obrig. | "Espécie". Trocar a espécie limpa `breedId` e as características incompatíveis e avisa "Raça e características foram limpas porque a espécie mudou." |
| `breedStatus` | segmento | obrig.; `known` ou `mixed` (pet não aceita `unknown`, 02 §3.3) | "Raça definida" / "Sem raça definida (SRD/mestiço)" |
| `breedId` | lista pesquisável (folha) | obrig. se `known`; opcional se `mixed` ("Raça predominante (opcional)") | "Raça" |
| `sex` | segmento | obrig.: Macho, Fêmea, Não sei | "Sexo" |
| `size` | segmento | obrig. no pet: Pequeno, Médio, Grande | "Porte" |
| `colors` | chips múltiplos com amostra + nome | 1..3, distintos; o 4º toque mostra "Escolha até 3 cores." | "Cores (até 3)" |
| `colorNote` | texto | ≤ 120 | "Detalhe da cor (opcional)" ex.: "mancha branca no peito" |
| `birthDate` | `DateTimeField` modo data | opcional; não futura | "Data de nascimento (opcional)" |
| `birthDateEstimated` | switch | só habilita com `birthDate` (CHECK 02) | "É uma data aproximada" |
| `characteristicIds` | chips agrupados por `category` (string vinda da API) | 0..20, da espécie | "Características (opcional)" |
| `notes` | texto multilinha | ≤ 1000, contador | "Observações (opcional)" |
| `photos[]` | `PhotoPicker` | 0..`limits.maxPhotos` (5) | "Fotos (até 5). A primeira é a capa." |

- **Pipeline de foto (`PhotoPicker`, reusado em M5/M6):** escolha "Tirar foto" (câmera, `expo-image-picker`) ou "Escolher da galeria" (seleção múltipla até o que falta para 5). Cada imagem passa por `expo-image-manipulator`: lado maior 1600 px, saída **JPEG** (converte HEIC/HEIF/PNG/WebP), compressão 0,8 e, se passar de 2 MB, 0,6; a saída não leva EXIF. Arquivo final acima de `limits.maxPhotoBytes` → "Esta foto é grande demais mesmo depois de reduzida." Câmera ou galeria negada → folha "Permita o acesso à câmera/às fotos nos Ajustes" · **Abrir Ajustes** · Cancelar.
- Foto devolvida com `status: processing` → `PhotoTile` "Processando foto…"; a tela refaz `GET /pets/{pet}` a cada 5 s enquanto houver foto `processing` (até 2 min; depois "Ainda processando. Atualize mais tarde."). `failed` → estado de falha com **Remover**.
- **Reordenar sem arrastar:** menu da foto (toque longo ou botão "⋯" de 48 pt): Tornar capa · Mover para a esquerda · Mover para a direita · Remover (confirmação "Remover esta foto?"). Também `accessibilityActions` com os mesmos nomes.
- **Pet com registro perdido aberto** (edição): faixa "Rex está perdido. Mudar espécie, raça, porte, sexo, cores ou características atualiza o registro e refaz a busca por correspondências."
- **Sair com alterações:** "Descartar alterações?" · Descartar (destrutivo) · Continuar editando.

| Estado | O que a pessoa vê |
|---|---|
| L (catálogos/edição) | skeleton dos campos |
| E (catálogos) | `ErrorState` "Não foi possível carregar as opções do formulário." · Tentar de novo (o formulário não abre com listas vazias) |
| E (envio) | 422 nos campos com foco no primeiro; `photo.limit_reached` → "Você já tem 5 fotos."; 413 e 5xx na faixa do topo; rascunho preservado |
| O | banner; Salvar desabilitado com o motivo; campos editáveis |
| S | criação → `pets/[petId]` com toast "Pet cadastrado."; edição → volta com toast "Alterações salvas." |

- **A11y:** amostras de cor `accessible={false}` (o nome é o rótulo); contador de caracteres anunciado só ao passar de 90%.

### 5.10 Detalhe do pet — M4 (botão de reportar ligado em M5) — `/(app)/pets/[petId]`
- **Lê:** `GET /pets/{pet}` (24). **Escreve:** `DELETE /pets/{pet}` (26).
```
│ ‹ Meus pets            ⋯     │  menu: Editar · Excluir pet
│ [ carrossel de fotos 1/3 ]   │
│ Rex                          │
│ Cão · SRD · Macho · Médio    │
│ Cores: caramelo, branco      │
│ Nascimento: 03/2021 (aprox.) │
│ Características: chips       │
│ Observações                  │
│ ┌ sem registro aberto ─────┐ │
│ │ [ Reportar como perdido ]│ │  danger-outline
│ └──────────────────────────┘ │
│ ┌ com registro aberto ─────┐ │
│ │ ⓘ Perdido desde 06/12    │ │
│ │ [ Ver registro ]         │ │
│ └──────────────────────────┘ │
```
- **Excluir:** "Excluir Rex? Os registros já encerrados continuam no histórico." · Excluir (destrutivo). 409 `pet.has_open_report` → "Rex tem um registro de perdido aberto. Encerre o registro antes de excluir." · **Ver registro** (`meta.reportId`).
- **Estados:** L skeleton · E `ErrorState` · 404 `NotFound` "Este pet não existe mais." · O banner + cache; ações desabilitadas · S como acima. Sem fotos: placeholder da espécie com rótulo "Sem fotos" + "Adicionar fotos".

### 5.11 Reportar perdido — M5 — `/(app)/reports/new/lost/[petId]/{index,details,review}`
- **Escreve:** `POST /reports` (30) JSON, `kind=lost`, `petId`, `occurredAt`, `location`, `locationNote`, `description`, `circumstances`, `characteristicIds`. `Idempotency-Key` gerada **ao tocar Publicar** e reutilizada em toda nova tentativa desse envio (03 §1.8). Lê `GET /pets/{pet}` (24) para pré-preencher.
- **Passo 1 — Onde:** `location-picker` embutido (`purpose=report-lost`). `locationNote` (≤ 160) com aviso: "Este texto é público. Não escreva seu endereço."
- **Passo 2 — Quando e contexto:** `occurredAt` (data e hora; padrão agora; não futuro; não antes de 365 dias: "A data precisa estar nos últimos 12 meses."), `circumstances` (≤ 1000, "Como ele se perdeu? (opcional)" ex.: "fugiu durante os fogos"), `description` (≤ 2000), `characteristicIds` pré-marcadas do pet e editáveis. Espécie, raça, porte, sexo e cores aparecem como resumo **somente leitura** ("vêm do cadastro de Rex · Editar pet").
- **Passo 3 — Revisão:** resumo com foto de capa, mapa pequeno com o **círculo** "Assim os outros veem o local", e **Publicar**.

| Estado | O que a pessoa vê |
|---|---|
| L | Publicar com spinner; passos bloqueados |
| E | 409 `report.already_open_for_pet` → "Rex já tem um registro de perdido aberto." · **Ver registro**; 409 `idempotency.in_progress` → nova tentativa automática após 2 s (invisível até 3 tentativas, depois faixa de erro); 422 → volta ao passo do campo; 429 contagem; 5xx faixa + Tentar de novo (mesma chave) |
| O | Publicar desabilitado: "Você está sem conexão. Conecte-se para publicar." |
| P | o picker abre na área escolhida ou na visão do Brasil (§5.7); nunca bloqueia o fluxo |
| S | `reports/new/success` |

### 5.12 Reportar encontrado ou avistado — M5 — `/(app)/reports/new/found/{index,where,when,animal,photos,review}`
- **Escreve:** `POST /reports` (30), multipart quando há fotos, `kind` ∈ `found|sighting`, `Idempotency-Key` como em 5.11. Lê catálogos (13), raças (14), características (15).
- **Passo 0 — Tipo:** "Estou com o animal" (`found`) · "Vi o animal na rua e não estou com ele" (`sighting`). Pré-selecionado se veio do FAB.
- **Passo 1 — Onde** (`purpose=report-found`) + `locationNote`. **Passo 2 — Quando:** `occurredAt` + `description`.
- **Passo 3 — Animal:** mesmos controles do pet com estas diferenças: `breedStatus` aceita **Não sei** (`unknown`, padrão) e então esconde a raça; `size` opcional ("Não sei" = não enviar); `sex` padrão "Não sei"; `colors` 1..3 obrigatórias; `ageGroup` (Filhote, Adulto, Idoso, Não sei; padrão Não sei); `characteristicIds` 0..20.
- **Passo 4 — Fotos:** `PhotoPicker` 0..5. Com 0 fotos, ao avançar: "Publicar sem foto? Fotos ajudam muito o tutor a reconhecer o animal." · Adicionar foto · Continuar sem foto.
- **Passo 5 — Revisão** com o círculo aproximado e, **somente se `features.contactShare` estiver ligado** (desligado por padrão até a decisão Q1 do founder): "Compartilhar um contato com o tutor (opcional)" — switch + campo de texto ≤ 120, com a explicação "Só o tutor de um pet perdido com correspondência a este registro verá. Nunca aparece para o público." Com a flag desligada, a revisão diz: "Se o tutor confirmar que é o pet dele, vocês dois serão avisados."
- **Estados:** como 5.11 (sem o 409 de pet). S → `reports/new/success`.

### 5.13 Publicado — M5 — `/(app)/reports/new/success?reportId&kind`
- `lost`: "Registro publicado. Estamos procurando correspondências e avisaremos você." `found`/`sighting`: "Registro publicado. Se o tutor encontrar uma correspondência, você será avisado quando ele confirmar." Ações: **Ver registro** (M6) · Ir para o início. Anuncia o título ao abrir. Voltar do sistema vai para o Início (o fluxo é removido da pilha com `router.dismissTo`).

### 5.14 Detalhe do registro — M6 — `/(app)/reports/[reportId]`
- **Lê:** `GET /reports/{report}` (31) → `ReportOwner` se `isMine`, senão `ReportPublic`. **Escreve:** `cancel` (33), `upgrade-to-found` (35), `refresh` (36); `resolve` (34) via 5.17.
```
Visão pública                         Visão do dono
│ ‹       [Compartilhar]  │           │ ‹                  ⋯ │ Editar · Cancelar registro
│ [carrossel de fotos]    │           │ [carrossel]           │
│ ⓘ Perdido · Rex         │           │ ⓘ Perdido · Rex       │
│ Cão · SRD · médio · M   │           │ ⟳ Procurando corresp. │ matching.status
│ Visto pela última vez   │           │ [Correspondências: 3 novas →]
│ há 2 dias, 06/12 21:10  │           │ [Avistamentos: 2 →]   │ só lost
│ "perto da praça"        │           │ Mapa: alfinete exato  │
│ (mapa: círculo ~150 m)  │           │ [Ver como os outros veem] alterna para o círculo
│ Contexto / descrição    │           │ [Marcar como encontrado]   lost
│ 3 pessoas viram este pet│           │ [Peguei o animal]          sighting
│ [ Vi esse pet ]         │           │ [O animal voltou / foi entregue] found|sighting
                                      │ [Ainda estou procurando]   lost, quando lembrete
```
- **Visão pública:** nunca alfinete; `Circle` com raio `location.precisionMeters` e legenda "Área aproximada". "Vi esse pet" só se `kind=lost`, `isOpen` e `!isMine`. Em `found`/`sighting` públicos: dica "É o seu pet? Registre-o como perdido: o app compara os registros e avisa você." · **Reportar meu pet perdido**. Sem contato, sem autor (D10).
- **Visão do dono — `matching.status`:** `queued`/`running` → "Procurando correspondências…" (spinner pequeno, anunciado uma vez); `done` → "Busca feita {lastRunAt relativo}"; `failed` → "A busca falhou. Vamos tentar de novo automaticamente." (sem botão: o reprocessamento é do scheduler). Atualiza ao focar a tela e a cada 10 s enquanto `queued`/`running` (até 2 min).
- **Ainda estou procurando** (`refresh`): aparece se `nextReminderAt` passou ou se veio da notificação com `action=refresh`. Sucesso: toast "Registro renovado. Refizemos a busca." 429 → "Você já renovou hoje. Tente de novo amanhã."
- **Peguei o animal:** "Você está com o animal agora? O registro passa de Avistado para Encontrado." · Confirmar.
- **Cancelar registro:** "Cancelar o registro de Rex? Ele sai do mapa e as correspondências abertas serão descartadas. Isso não pode ser desfeito." · Cancelar registro (destrutivo) · Voltar. Campo de motivo opcional na folha.
- **Registro encerrado:** faixa com badge Resolvido/Cancelado + motivo legível (`resolution` do catálogo) e data; ações somem; Avistamentos e Correspondências continuam acessíveis (histórico).
- **409 em ações:** `report.invalid_transition`/`report.not_editable` → "Este registro já foi encerrado." + refetch.

| Estado | O que a pessoa vê |
|---|---|
| L | skeleton (carrossel, título, 3 linhas) |
| E | `ErrorState`; 404 → `NotFound` "Este registro não está mais disponível." |
| O | banner + cache; todas as ações desabilitadas com motivo |
| S | como acima |

- **A11y:** círculo do mapa com rótulo "Área aproximada de onde Rex foi visto, cerca de 150 metros"; o mapa inteiro é um elemento (não navega por dentro); "3 pessoas viram este pet" é texto, não só ícone.

### 5.15 Editar registro — M6 — `/(app)/reports/[reportId]/edit`
- `PATCH /reports/{report}` (32): `occurredAt`, `location`, `locationNote`, `description`; `lost` + `circumstances`, `characteristicIds`; `found`/`sighting` + atributos do animal e `ageGroup`. Fotos de `found`/`sighting`: 40–42 (imediatas, mesmo `PhotoPicker`); `lost` mostra "As fotos são as do cadastro de Rex · Editar pet". Aviso quando mudar local, data ou atributos: "Vamos refazer a busca por correspondências." 409 `report.not_editable` → "Este registro foi encerrado e não pode mais ser editado." Estados como 5.9.

### 5.16 Avistamentos ("Vi esse pet") — M6 — `/(app)/reports/[reportId]/sightings/{index,new}`
- **Lista** `GET /reports/{report}/sightings` (44): dono vê todos (linha do tempo: hora, mini-mapa com **ponto exato**, nota, foto, "visto por {displayName}"); outra pessoa vê só os seus, com **Excluir** (`DELETE`, 45; "Excluir seu avistamento?"). V: dono "Ninguém registrou um avistamento ainda."; outros "Você não registrou avistamentos deste pet." (sem ação). E/O/L como padrão.
- **Novo** `POST /reports/{report}/sightings` (43): `seenAt` (obrig., não futuro, não antes de `occurredAt` − 1 dia: "A data precisa ser depois de quando o pet se perdeu."), `location` (`purpose=sighting`), `note` ≤ 500, `photo` (1, opcional), `Idempotency-Key`. 409 `report.not_accepting_sightings` → "Este pet não está mais perdido. Obrigado por ajudar!"; 422 `sighting.own_report` não deve ocorrer (botão escondido), mas mostra a mensagem do backend. S → volta ao detalhe com toast "Obrigado! O tutor foi avisado."

### 5.17 Marcar como encontrado / encerrar — M6 — `/(app)/reports/[reportId]/resolve` (modal)
- `POST /reports/{report}/resolve` (34). `lost`: um passo, `resolution=found_by_owner`: "Rex voltou para casa?" + nota opcional (≤ 500) + aviso "As correspondências abertas serão descartadas." · **Sim, Rex voltou** · Voltar. `found`/`sighting`: escolha obrigatória "Devolvi ao tutor" (`returned_to_owner`) · "Entreguei a um abrigo ou ONG" (`handed_to_shelter`) · "Outro" (`other`, nota recomendada).
- S: volta ao detalhe com faixa Resolvido e anúncio "Registro encerrado." 409 → "Este registro já foi encerrado." E/O como formulário.

### 5.18 Correspondências de um registro — M6 — `/(app)/reports/[reportId]/matches`
- `GET /reports/{report}/matches` (46), abas **Novas** (`status=pending,notified`, `sort=-score`) · **Confirmadas** · **Descartadas**. Dono de `found`/`sighting` só vê Confirmadas (as abas não aparecem).
- Cabeçalho fixo: "A semelhança é calculada por regras (espécie, raça, porte, sexo, cor, características, distância e data). Não é reconhecimento por foto."
- Cartão: foto do candidato · badge do tipo (Encontrado/Avistado) · **"Semelhança 72 de 100 · alta"** (faixa em texto: ≥ 75 alta, 60–74 média, < 60 baixa; barra só como reforço) · `explanation` (2 linhas) · "a ~1,5 km · {daysApart} dias depois".

| Estado | O que a pessoa vê |
|---|---|
| L | 3 skeletons |
| V | Novas: com `matching.status` `queued`/`running` "Ainda estamos procurando. Avisaremos você." ; `done` "Nenhuma correspondência por enquanto. Avisaremos quando aparecer." (sem ação); Confirmadas/Descartadas: "Nada aqui." |
| E | `ErrorState`; 403 `match.not_owner` → `ErrorState` sem retry |
| O | banner + cache |
| S | lista |

### 5.19 Detalhe da correspondência — M6 — `/(app)/matches/[matchId]` (+ `dismiss` modal)
- `GET /matches/{match}` (47); `POST …/confirm` (48); `POST …/dismiss` (49).
```
│ ‹ Correspondência             │
│ [Seu pet]      [Encontrado]   │  duas fotos lado a lado; toque abre o carrossel de cada lado
│  Rex            Cão, médio    │
│ Semelhança 72 de 100 · alta   │
│ "Mesma espécie e porte; cor   │
│  parecida (caramelo); visto a │
│  1,5 km, 2 dias depois"       │
│ Por que é parecido            │
│ ✓ Distância   18 de 25  "a ~1,5 km"
│ ✓ Porte       10 de 10  "Mesmo porte (médio)"
│ ✕ Sexo       −15 de 10  "Sexo diferente" (penalidade)
│ …(7 critérios)                │
│ Dados completos: 8 de 10 campos (ajuste ×0,94)
│ Mapa: círculo do candidato    │
│ Visto em 08/12 às 14:00       │
│ [ É o meu pet ]   primário    │
│ [ Não é o meu pet ]           │
```
- **Detalhamento:** uma linha por `Criterion`, na ordem distância, raça, porte, sexo, cor, características, tempo; rótulos pt-BR locais (`criterionLabel`). Pontos negativos mostram "−15" + a palavra "penalidade" + glifo `circle-x` (G3). `reason` vem do backend como está. Distância `distanceKm` com "~" e uma casa (`~1,5 km`). Rodapé: "Versão do cálculo: {algorithmVersion}" em `text-caption`.
- **Confirmar (destrutivo em efeito):** `Alert` — título "Confirmar que é o Rex?" · texto "Isso marca o registro de perdido do Rex e o registro de quem o encontrou como resolvidos. As outras correspondências abertas dos dois registros serão descartadas. Não dá para desfazer." · **Confirmar, é o Rex** · Voltar. S: tela de resultado "Que bom! Rex foi marcado como encontrado." + (flag Q1 desligada) "Quem encontrou será avisado da confirmação. Nesta versão, o app ainda não troca contatos entre vocês." · Ver registro.
- **Descartar** (`dismiss`): motivo obrigatório — "Não é o meu pet" (`not_my_pet`), "Já reencontrei meu pet" (`already_reunited`), "Outro motivo" (`other`, nota obrigatória ≤ 500: "Conte o motivo."). Texto: "Descartar não encerra nenhum registro e quem publicou não é avisado." S: volta para a lista, toast "Correspondência descartada."
- **Erros:** 409 `match.invalid_transition` → "Esta correspondência já foi decidida." + refetch; 409 `match.candidate_closed` → "Quem publicou já encerrou o registro. A correspondência foi descartada." · Ver outras correspondências; 409 `report.invalid_transition` → "Seu registro já foi encerrado."
- **Perspectiva `candidate_owner`:** somente leitura, "O tutor confirmou que este é o pet dele." sem botões.
- **Estados:** L skeleton · E/403/404 como padrão · O banner + botões desabilitados · S acima.
- **A11y:** cada linha do detalhamento é um elemento: "Porte: 10 de 10 pontos. Mesmo porte, médio." As duas fotos: "Foto do seu pet, Rex" / "Foto do animal encontrado".

### 5.20 Notificações — M6 — `/(app)/(tabs)/notifications`
- `GET /me/notifications` (16) infinito; filtro "Só não lidas" (`unread=true`); `POST …/{id}/read` (18) ao tocar; "Marcar todas como lidas" (19). Badge da aba: `GET /me/notifications/unread-count` (17) ao focar o app e a cada 60 s em primeiro plano.
- Item: ícone do tipo + título + corpo + tempo relativo + marca "Não lida" (ponto **e** texto acessível).
- **Rota por `target.screen`** (`notification-route.ts`):

| `screen` | Rota | Observação |
|---|---|---|
| `match` | `/matches/[matchId]` | |
| `report_matches` | `/reports/[reportId]/matches` | |
| `report` | `/reports/[reportId]` | `params.action=refresh` abre com o cartão "Ainda estou procurando" em destaque |
| `report_sightings` | `/reports/[reportId]/sightings` | |
| desconhecido | fica na lista + toast "Abra a versão mais nova do app para ver este aviso." | nunca quebra |

- Toque em push (`expo-notifications` `addNotificationResponseReceivedListener` e `getLastNotificationResponseAsync` no boot frio) usa a mesma tabela.
- **Estados:** L skeletons · V "Nenhuma notificação por enquanto." (sem ação) · E `ErrorState` · O banner + cache · S lista. Falha ao marcar como lida → toast (não bloqueia; a navegação segue).

### 5.21 Ajustes — M2 (Sair) → M6 — `/(app)/(tabs)/settings`
Seções: **Conta** (Perfil e senha → `settings/account`), **Notificações** (→ `settings/notifications`), **Privacidade** (→ `settings/privacy`: "Sua localização exata nunca é mostrada; os outros veem uma área de cerca de 150 m. As fotos perdem os dados de localização ao serem enviadas."), **Sobre** (versão do app), **Sair** ("Sair desta conta neste aparelho?" · Sair · Cancelar), **Excluir conta** (texto `danger` → `settings/delete-account`).

### 5.22 Configurações de notificação — M6 — `/(app)/settings/notifications`
- `GET`/`PATCH /me/notification-settings` (20, 21); `POST /me/devices` (11) e `DELETE /me/devices/{id}` (12).
- **Permissão do aparelho:** linha de estado no topo — concedida: "Notificações ativadas neste aparelho"; não pedida: **Ativar notificações** (pede ao SO e, se concedida, registra o token Expo com 11); negada: "Notificações desativadas nos ajustes do aparelho." · Abrir Ajustes. Com a permissão negada os switches de push ficam visíveis mas marcados "Sem efeito até você ativar no aparelho".
- **Switches (salvam na hora, otimista; erro → volta o switch + `InlineError` na linha):** Possíveis correspondências (`push.matchFound`), Correspondência confirmada (`push.matchConfirmed`), Avistamentos do meu pet (`push.sightings`), Lembretes (`push.reminders`), Pets perdidos perto de casa (`push.lostPetsNearby`). Nota fixa: "Os avisos dos seus próprios registros continuam na aba Notificações mesmo com o push desligado."
- **Alerta perto de casa:** `nearby.enabled` exige ponto: ligar sem `homeLocation` abre `location-picker` (`purpose=notify-home`); cancelar o picker volta o switch. Raio por chips 1, 2, 5, 10, 25, 50 km (`nearby.radiusKm`). "Remover local" envia `homeLocation: null` (desliga o alerta) com confirmação.
- **Lembretes:** `reminders.enabled` + texto somente leitura "Lembraremos você com {days} dias de pet perdido." (ex.: "7, 14 e 30").
- **Estados:** L skeleton · E `ErrorState` (nenhum switch aparece com valor inventado) · O banner + switches desabilitados · S.

### 5.23 Conta, trocar senha, excluir conta — M6 — `/(app)/settings/{account,change-password,delete-account}`
- **Conta:** `GET /me` (7), `PATCH /me` (8) `name` 2..120; e-mail somente leitura ("Para trocar o e-mail, fale com o suporte." — fora da fase 1).
- **Trocar senha:** `PUT /me/password` (9): `currentPassword`, `password`, `passwordConfirmation` (regras do cadastro + diferente da atual). `auth.current_password_invalid` → "Senha atual incorreta." no campo. S: toast "Senha alterada. Os outros aparelhos foram desconectados."
- **Excluir conta:** `DELETE /me` (10). Tela explica: "Seus registros abertos serão cancelados e as fotos dos seus pets apagadas. Os avistamentos que você fez continuam, sem seu nome. Isso não pode ser desfeito." Campos: `password` (obrig.), `reason` (≤ 500, opcional). Botão **Excluir minha conta** (`danger`) → `Alert` final "Excluir sua conta agora?" · Excluir (destrutivo). S (202): limpa a sessão local e vai a Boas-vindas com "Sua conta foi excluída." Erro de senha no campo.
- **Estados das três:** L spinner no botão · E campo/faixa · O botão desabilitado com motivo · S como acima.

## 6. Mapa: especificidades

- **Biblioteca:** `react-native-maps` (Apple Maps no iOS, Google no Android; a chave do Google vai no `app.config.ts`, M1). Clustering com `supercluster` em `useMemo` sobre os `MapPoint` da resposta (no máximo 300; nenhum pacote de cluster que crie marcadores nativos extras).
- **Marcador:** `ReportMarker` = `size-marker` 36 pt, círculo na cor `status-*` (do `kind`; no mapa só há abertos), glifo branco do status, borda branca 2 pt; `isMine` acrescenta anel externo `ink` de 2 pt e o rótulo "Seu registro". Sem miniatura no marcador (a foto vai na prévia) — por isso **`tracksViewChanges={false}` sempre**. Alvo de toque 48 pt via área transparente.
- **Cluster:** círculo `ink-muted` com a contagem em `text-micro` branca; tamanho 40/48/56 conforme a contagem (<10, <100, ≥100). Toque → `animateToRegion` na região de expansão do cluster. Sem cor de status (um cluster mistura status) — a composição vai no rótulo: "12 registros: 8 perdidos, 3 encontrados, 1 avistado. Toque para aproximar."
- **Área aproximada:** o ponto de `MapPoint` já é o público. No detalhe público (§5.14) e no match (§5.19) desenha-se `Circle` de `precisionMeters` (150 m) com preenchimento `status-*` a 15% e borda sólida 2 pt, **sem** alfinete. No mapa do Início, quando o zoom deixa 150 m maior que 48 pt na tela, o marcador ganha o círculo atrás de si e a prévia diz "Área aproximada".
- **Visão do dono:** alfinete exato + alternância "Ver como os outros veem" (troca para o círculo).
- **Desempenho:** `tracksViewChanges={false}`; marcadores memoizados por `id`; nova busca só por "Buscar nesta área", primeira carga, filtro aplicado ou "Minha localização"; `onRegionChangeComplete` só atualiza o estado do botão (debounce 300 ms); a lista não refaz ao mexer no mapa. `staleTime` de 30 s para as duas queries.
- **Sem localização padrão sem indicador:** nenhuma região é carregada até haver posição real ou área escolhida. O único mapa mostrado sem nenhuma das duas é o `location-picker` em visão do Brasil, com a instrução de posicionar.
- **Acessibilidade do mapa:** botões +/−, "Minha localização" ("Centralizar na minha localização") e "Buscar nesta área" com 48 pt; o modo lista é a alternativa equivalente completa (G5).

## 7. Testes por issue (jest-expo + RNTL)

Regras: chamadas de API mockadas **explicitamente** por teste (MSW ou mock do módulo `api`), nunca um "modo demo" no app; cada teste de estado usa `screen.getByText`/`getByLabelText` com a cópia desta spec.

| Issue | Testes obrigatórios |
|---|---|
| M1 | `AuthGate`: sem token → `/(auth)/welcome`; com token → `(tabs)`; `GET /me` com rede falha/500 → **continua logado**; 401 em qualquer chamada → token limpo + login com "Sua sessão expirou"; `expiresAt` vencido → login sem chamar a API; 422 `auth.invalid_credentials` não desloga. `resolveQueryState`: erro com `data` vazio → `error` (nunca `empty`); offline → `offline`. `ErrorState` mostra `message` e "Tentar de novo" chama `refetch`. `OfflineBanner` aparece/some com `onlineManager` e anuncia. `error-ui` mapeia 403/404/409/413/429/5xx. Tokens: teste de snapshot do mapa `reportStatusVisual` (glifo + rótulo presentes para os 5 status e para `unknown`). |
| M2 | Validação Zod de cada campo de login, cadastro e as 3 etapas de recuperação (casos-limite: nome 1 e 121 chars, senha sem número, confirmação diferente, código com 5 dígitos); 422 do backend mapeado no campo; `auth.reset_code_invalid` mostra `attemptsLeft`; `auth.reset_code_expired` volta ao passo 1 com e-mail preenchido; reset 204 → login com toast; login com `pendingHref` vai ao alvo; Sair limpa a sessão mesmo com falha de rede; campo de código com `textContentType="oneTimeCode"`. |
| M3 | Início: L, V (com "Ampliar área"), E (`ErrorState`, **não** `Empty`, no mapa e na lista), O, P (sem área → `LocationDenied` sem mapa; com área → `ChosenAreaChip` visível), truncado (faixa de 300), bbox > 100 km → "Aproxime o mapa para buscar" e **nenhuma** chamada; "Buscar nesta área" só aparece após mover e é a única que refaz; leitor de tela ligado → abre em Lista; marcadores com `accessibilityLabel` e `tracksViewChanges={false}`; filtros geram os parâmetros certos (`status`, `species`, `size`, `occurred_from`, `radius_km`) e "Aplicar" desabilita sem status; picker desabilita Confirmar com zoom aberto. |
| M4 | Lista de pets: L/V/E/O/S; formulário: validação de cada campo (breed obrigatório com `known`, opcional com `mixed`, `unknown` indisponível; cores 1..3; `birthDateEstimated` exige data; notas ≤ 1000); trocar espécie limpa raça e características; pipeline de foto com `expo-image-manipulator` mockado **explicitamente** (HEIC → JPEG, 1600 px, recompressão > 2 MB); limite de 5; câmera negada → folha "Abrir Ajustes"; `PhotoTile` em `processing`/`failed`; reordenar por ações de acessibilidade; excluir pet com 409 `pet.has_open_report` → "Ver registro"; catálogo com erro → `ErrorState`, não formulário vazio. |
| M5 | Validação de cada passo (perdido e encontrado/avistado; `occurredAt` futuro e > 365 dias; cores; `unknown` permitido só aqui); **mesma `Idempotency-Key` em duas tentativas** do mesmo envio e chave nova num novo envio; offline → Publicar desabilitado com o motivo; 409 `report.already_open_for_pet` → "Ver registro" com `meta.reportId`; 0 fotos → pergunta "Publicar sem foto?"; com `features.contactShare` desligada o campo de contato **não** renderiza; revisão mostra o círculo, não alfinete; sucesso remove o fluxo da pilha. |
| M6 | Detalhe: visão pública **sem** alfinete e sem ações do dono; visão do dono com `matching.status` nos 4 valores; "Vi esse pet" só em `lost` aberto e não meu; cancelar/resolver/upgrade/refresh com diálogo e 409 tratado; matches: abas, faixa de semelhança em texto, linha de penalidade com a palavra "penalidade", confirmar abre diálogo com o texto dos dois registros resolvidos, 409 `match.candidate_closed` e `match.invalid_transition` tratados, descartar exige nota com `other`; perspectiva `candidate_owner` sem botões; notificações: cada `target.screen` → rota certa, `screen` desconhecido não quebra, marcar como lida; configurações: switch volta em erro, `nearby` sem ponto abre o picker, permissão negada mostra "Abrir Ajustes"; excluir conta exige senha e limpa a sessão; todas as listas M6 com teste E ≠ V. |

## 8. Perguntas de design em aberto (só as materiais)

| # | Pergunta | Valor provisório | Muda o produto? |
|---|---|---|---|
| Q1 (= 03 Q1 / 02 Q2) | Como tutor e quem encontrou se falam? Sem canal, o caminho A termina em "o app ainda não troca contatos" — um beco sem saída real para o objetivo do produto (reencontro). | `contactShare` especificado na §5.12 atrás da flag `features.contactShare`, **desligada**; a tela de sucesso do match diz a verdade. | **Sim (privacidade).** Decisão do founder. |
| Q-D1 | Confirmar resolve também o registro de quem achou (D3; 02 Q3 sobre má-fé). A cópia do diálogo assume D3. | Segue D3. | Se mudar, o diálogo e a tela de sucesso mudam, e aparece um estado "aguardando quem encontrou". |
| Q-D2 | Tema escuro na fase 1? | Só claro; tokens já nomeados por papel para permitir escuro depois. | Não. |
| Q-D3 | Paleta e ícone do produto. | Paleta provisória da §3 (contrastes medidos); `fft-brand-architect` define a marca e pode trocar `primary` sem mexer nos tokens de status. | Não. |
| Q-D4 | Faixas de semelhança (alta ≥ 75, média 60–74, baixa < 60) com limiar do matching 45. | Aplicado. | Não; é texto, ajustável sem mudar API. |
| Q-D5 | "Vi esse pet" envia o ponto **exato** ao tutor (03c). Quem registra é avisado no picker. Suficiente? | Aviso aplicado (§5.7). | Privacidade de quem ajuda; baixo risco. |

---

Rastreio: telas e estados pedidos pelo founder ("welcome/login/register/recuperação; home com mapa e lista; filtros; meus pets; cadastrar/editar pet e fotos; reportar perdido; reportar encontrado/avistamento; detalhe do registro, matches e ações; notificações e configurações"; "loading, vazio, erro, offline e permissão de localização negada"; "Não use dados fictícios silenciosamente") → §5.1–§5.23, §4, G11, §7.
