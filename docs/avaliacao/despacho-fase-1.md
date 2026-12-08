# Despacho da fase 1 — registro do controlador

2026-12-08, ACE.

- Tickets do plano ratificado (docs/04-plano-fase-1.md) já existiam: épico #3, P0 #4 … E1 #21 (trilha em documentation/trail/work-nodes.toml). Nenhum ticket novo criado.
- Primeira tentativa de worker (#4) recusada: faltava `.flowforge/config.json` com `trackingSystem.repository`. Criado com `pehdsa/mobile-app` (provider github), no formato de outros projetos FlowForge desta máquina.
- Worker P0 (#4) iniciado às 16:15Z, base `feature/bootstrap-mobile-app`, briefing: decisões provisórias aceitas, sem Docker/simulador/serviço externo, testes sem PHP/Postgres = NÃO VERIFICADO, auto-merge ON.
- Decisão do founder neste turno: auto-merge autorizado sobrepõe a linha "Merge: nunca automático" do plano.
- Próximo: quando #4 fizer merge, abrir B1 (#5) na vaga 1 e D1 (#6) na vaga 2 (teto = 2). Depois seguir as trilhas da seção "Ondas" do plano.
- 16:2xZ: PR #22 (P0) GOLDEN em 67e7f4b, mergeada por `flowforge merge` (auto-merge autorizado); #4 fechado. Ramo local `rescue/4-20261208T161548Z` guarda só hooks instalados pelo FlowForge — não publicado.
- Onda 2 iniciada: B1 (#5, vaga backend) e D1 (#6, vaga mobile/design), base `feature/bootstrap-mobile-app`.
- PR #23 (D1) GOLDEN em be75adc após 3 rodadas (achados MINOR de redação), mergeada; #6 fechado.
- Revisor pausado no host até 18:10Z (limite de 5 h da conta).
- Decisões do founder registradas em docs/avaliacao/decisoes-founder-2026-12-08.md.
- M1 (#7) iniciado na vaga mobile.
- PAUSA (founder): parar todos os workers e não iniciar novos até confirmação do founder nesta sessão. Temporizador de revisão cancelado. stop_worker recusado (MCP desatualizado: FlowForge 1.3.13 instalado após o início da sessão; o CLI não tem verbo de stop). Workers #5 (PR #24) e #7 (PR #25) seguem estacionados em revisão, ociosos. Nenhum autofire foi iniciado por ACE.
