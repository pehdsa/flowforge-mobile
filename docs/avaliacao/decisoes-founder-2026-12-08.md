# Decisões do founder — 2026-12-08 (provisórias, projeto de teste)

Registradas por ACE a partir das palavras do founder no cockpit. Substituem as linhas correspondentes de `docs/decisoes-provisorias.md` (D10, D12) e de `docs/04-plano-fase-1.md` (gargalos 1 e 3, Q1, A1, A2) até que uma PR as incorpore nesses arquivos.

1. **Repositório.** O repositório privado `pehdsa/mobile-app` já existe e é o único usado. Nenhum outro repositório é criado.
2. **PHP.** Usar o PHP já instalado pelo Homebrew (`/opt/homebrew/bin/php`, PHP 8.3.37). Não instalar nada novo. Observação do ACE: `composer` não está instalado; portanto, o que depende de `composer install` (PHPUnit, Pint, PHPStan via vendor) continua NÃO VERIFICADO, com esse motivo. `php -l` (lint de sintaxe) pode rodar.
3. **Sem Docker, simuladores ou serviços externos.** Mantido. Sem Postgres/PostGIS no host: testes Feature/PostGIS continuam NÃO VERIFICADOS, nunca trocados por SQLite.
4. **Q1 — contato após o match.** O contato fica opcional (`contactShare` no registro de encontrado/avistado) e é visível **somente** para o dono do pet perdido, depois do match confirmado. Sem chat nesta fase.
5. **Merge.** Auto-merge autorizado (sobrepõe "Merge: nunca automático" do plano).

Quem incorpora: o worker do B2 (#8) atualiza `docs/decisoes-provisorias.md` (D10, D12) e as linhas Q1/A1/A2 e gargalos 1 e 3 de `docs/04-plano-fase-1.md` na mesma PR. O contrato `docs/03b`/`03c` recebe `contactShare` no B5 (#11), se ainda não tiver.
