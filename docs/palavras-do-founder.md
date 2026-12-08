# Founder's words — mobile-app (verbatim, 2026-12-08 ~14:30Z)

Source: the founder's message to ACE on the cockpit rail, 2026-12-08. This is the exact text and stays in Portuguese, as written. Plans are read against this file.

---

Estamos iniciando um projeto de avaliação mais complexo chamado "mobile-app". Este é um projeto NOVO em /Volumes/trabalho/projetos/mobile-app. Não altere, não faça commits e não crie branches nos projetos de referência.

Use como referência somente leitura:
- Backend antigo: /Volumes/trabalho/projetos/empet-backend
- Mobile antigo: /Volumes/trabalho/projetos/empet-mobile

Primeiro leia os READMEs, CLAUDE.md, documentação de arquitetura, schema, matching, filas/schedule, docker-compose, rotas, migrations, testes e o expo-frontend-guide desses dois projetos. Compare o que já existe com o que esta especificação precisa. Registre as conclusões em documentos do projeto novo.

OBJETIVO DO PRODUTO
Criar uma aplicação para reencontro de pets perdidos. O usuário usa um app mobile para:
1. Criar conta, entrar, sair e recuperar acesso.
2. Cadastrar seus pets: nome, espécie, raça ou sem raça definida/mestiço, sexo, porte, cor, idade/data de nascimento, características pré-definidas, observações e uma ou mais fotos.
3. Registrar um pet perdido, informando localização, data/hora, contexto e características.
4. Registrar um pet encontrado/avistado na rua, com localização, data/hora, fotos e características.
5. Ver no mapa e em lista os registros próximos.
6. Receber possíveis correspondências entre um pet perdido e um pet encontrado/avistado, com explicação do motivo da semelhança.
7. Confirmar ou descartar uma correspondência, marcar o pet como encontrado e receber notificações.
8. Atualizar um registro antigo e ser lembrado quando um pet estiver perdido há muito tempo.

ARQUITETURA OBRIGATÓRIA PARA O TESTE
- Backend como API Laravel 12, sem telas web de negócio.
- Banco PostgreSQL com PostGIS. Use geography(Point, 4326), índice GiST e consultas ST_DWithin/ST_Distance ou equivalente correto. Não simule geolocalização com latitude/longitude soltas.
- Redis para fila, cache e suporte aos workers.
- Criar Dockerfiles e YAMLs/compose completos para PostgreSQL+PostGIS, Redis, API Laravel, worker de fila e scheduler. NÃO iniciar Docker nesta etapa; apenas criar e validar os arquivos estaticamente.
- Para autenticação mobile, avaliar Sanctum com tokens para API e comparar brevemente com Passport. Escolha uma solução, justifique em docs e implemente de forma coerente; não crie autenticação web de sessão.
- Fotos devem ter abstração de storage e configuração para S3/MinIO, mas sem exigir serviço externo para a primeira execução.
- O mobile pode usar Expo/React Native se continuar sendo a melhor escolha; avalie a base antiga e justifique a escolha. Deve usar navegação, armazenamento seguro do token, upload de imagens, localização e mapa.

DOMÍNIO MÍNIMO
users, pets, breeds, pet_characteristics, pet_photos, pet_reports, report_characteristics, sightings, matches, match_actions, notifications, user_notification_settings.
Defina estados e transições explícitos: lost, found, sighting, resolved, cancelled; match pending, notified, confirmed, dismissed.
Use autorização por usuário/política: cada pessoa só edita seus próprios pets e registros, salvo ações explicitamente públicas. Inclua soft delete quando fizer sentido, timestamps, auditoria mínima e paginação.

MATCHING
Quando entrar um novo registro, não faça comparação pesada na requisição HTTP. Dispare um job idempotente.
O worker deve buscar candidatos num raio configurável com PostGIS; comparar espécie, raça, porte, sexo, cor e características; considerar proximidade, janela de tempo e qualidade dos dados; gerar score e explicação legível; evitar duplicidade; criar notificações; permitir reprocessamento seguro e registrar falhas.
Defina uma primeira fórmula transparente e documente que é heurística, não reconhecimento facial. Fotos podem ser evidência visual futura, mas não invente IA de visão nesta primeira versão sem dependência e plano de teste claros.

SCHEDULE
Crie scheduler Laravel com lembretes configuráveis para registros perdidos antigos, limpeza/reprocessamento de matches pendentes e expiração de notificações. Use timezone explícito. O scheduler apenas enfileira jobs; o pesado fica no worker.

MOBILE
Defina telas para welcome/login/register/recuperação; home com mapa e lista; filtros; meus pets; cadastrar/editar pet e fotos; reportar perdido; reportar encontrado/avistamento; detalhe do registro, matches e ações; notificações e configurações.
Inclua loading, vazio, erro, offline e permissão de localização negada. Não use dados fictícios silenciosamente quando a API estiver indisponível.

ENTREGÁVEIS DA PRIMEIRA FASE
1. Documento de arquitetura e decisões, incluindo Sanctum vs Passport, PostGIS, filas, scheduler, storage e escolha do stack mobile.
2. Modelo de dados, migrations, enums, policies, API resources e contrato de endpoints.
3. Dockerfiles e YAMLs/compose sem iniciar Docker.
4. Plano dividido em issues dependentes, com critérios de aceite, riscos e quais podem rodar em paralelo.
5. Criar fundação inicial do backend e mobile apenas depois de registrar o plano.
6. Criar testes desde o começo: PHPUnit/Feature para API, autorização, PostGIS/matching e jobs; testes mobile para navegação, estados e validação; lint/typecheck/build.
7. Para testes que exigem PostgreSQL/PostGIS, não trocar silenciosamente para SQLite. Se não puder executar o banco, marque como não verificado e explique.

REGRAS DO TESTE FLOWFORGE
- Não iniciar Docker, simuladores ou serviços externos automaticamente.
- Não fazer merge automático.
- Não tocar nos dois projetos antigos.
- Não ficar bloqueado por perguntas triviais: proponha valores provisórios explícitos, registre-os e continue. Pare somente se houver decisão de segurança, privacidade ou modelo de dados que mude materialmente o produto.
- Mostre no Ace o plano, workers, dependências, estimativa e gargalos.
- Ao final de cada fase, informe testes executados, não executados, tempo por worker e retrabalho.
- Trate este como teste da ferramenta: queremos observar qualidade das specs, paralelismo, handoff, filas e demoras.
