# Especificação técnica — Pedidos em Campo

App Flutter offline-first para vendedores registrarem pedidos de venda em campo. O vendedor consulta, cria e edita pedidos sem internet, e o app sincroniza sozinho quando a conexão volta.

- Stack: Flutter, Riverpod (estado e injeção de dependência) e SQLite (via drift).
- API: contrato completo em [`docs/openapi.json`](openapi.json) (OpenAPI 3.0).
- Design: [`docs/design/DESIGN.md`](design/DESIGN.md).

## 1. Requisitos

| # | Requisito | Como o app atende |
| --- | --- | --- |
| R1 | Login com token e API key guardados com segurança | Tela de login (`POST /auth/login`). Token, `expires_at` e API key no `flutter_secure_storage`. A chave vem só do `.env` (`--dart-define-from-file=.env`, fora do Git): no primeiro uso, ou quando o `.env` muda, o app a copia para o secure storage. Não há tela para configurar a chave. Interceptor do Dio injeta `X-Api-Key` e `Authorization: Bearer`. |
| R2 | 401 leva ao login sem perder dados nem a fila | O interceptor trata o 401: apaga só o token, pausa a fila e redireciona ao login com o aviso de sessão expirada. Banco e fila ficam intactos; a fila retoma após o login. |
| R3 | Lista paginada com scroll infinito e estados de carregando, erro e vazio | `OrdersListNotifier` controla página, `hasMore` (por `meta.last_page`) e carregamento extra. Skeleton na primeira carga, erro com "Tentar de novo" (tela cheia e rodapé), vazio com CTA e pull-to-refresh. |
| R4 | Criar, editar e mudar status do pedido (cliente, itens, observação) | Formulário com cliente (busca no cache), itens (quantidade 1–9999, até 100 itens) e observação (até 1000 caracteres). Ações "Enviar" (`draft → sent`) e "Faturar" (`sent → invoiced`, só admin). Edição só em rascunho. |
| R5 | Funciona offline: lista lida do SQLite, criação e edição salvas localmente | O repositório grava primeiro no SQLite com `sync_status = pending` e enfileira a operação. A UI observa o banco por stream e nunca espera a rede. |
| R6 | Fila enviada automaticamente quando a conexão volta | Tabela `sync_queue` processada em ordem pelo `SyncEngine`. |
| R7 | Indicador por pedido: sincronizado, pendente ou conflito | Coluna `sync_status` exibida como badge (ícone + texto) no card e no detalhe, mais um contador de pendências no topo. |
| R8 | Conflito (409) com "manter a minha" ou "usar a do servidor" | O app guarda o snapshot do servidor e mostra as duas versões lado a lado. |
| R9 | Riverpod para estado e injeção de dependência | Riverpod 3 com `Notifier`/`AsyncNotifier`; providers para Dio, banco, repositórios, `SyncEngine` e conectividade, substituíveis em teste. |
| R10 | Banco local com ao menos 2 versões de migration | drift com `schemaVersion = 2` (seção 5). |
| R11 | Testes de pelo menos 1 Notifier e 1 Repository | Seção 8. |
| R12 | README com como rodar, arquitetura e decisões | `README.md` na raiz. |

## 2. Regras da API que afetam o app

1. **API key única:** emitida uma vez por candidato, válida por 5 dias. Pedir de novo devolve a mesma chave enquanto ativa; depois de vencida a rota responde 409 (E22) e não gera outra.
2. **Sem uuid do cliente nem idempotência no `POST /orders`:** pedido criado offline usa um `local_id` próprio; o `server_uuid` só existe depois da sincronização.
3. **Lock otimista:** `PUT`, `DELETE` e `PATCH /status` exigem a `version` lida do servidor.
4. **409 tem duas causas:** E35 (versão desatualizada) e E34 (o status não permite a operação ou a transição é proibida).
5. **Token de 6 horas, sem renovação.**
6. **401 tem duas causas:** E16 (API key inválida) e E29 (token inválido). O corpo não traz o código, então a rota decide: `/candidate/*` usa só a chave (E16) e `/orders` e `/auth/me` usam só o token (E29). No login, E16 e E27 (e-mail ou senha) são separados com uma chamada a `GET /candidate`.
7. **Itens só no detalhe:** `GET /orders` traz o resumo com o total; os itens vêm em `GET /orders/{uuid}`. Para editar offline, o detalhe precisa estar em cache.
8. **Preço:** gravado na criação e recalculado no `PUT` com o preço atual. Valores chegam como texto (`"18.90"`); no app, sempre em centavos inteiros.
9. **Status:** `draft → sent` pelo dono ou admin; `sent → invoiced` só pelo admin (vendedor recebe 403 E36). Só rascunho pode ser editado ou excluído.
10. **Visibilidade:** vendedor vê só os próprios pedidos; admin vê todos.
11. **Catálogo:** clientes e produtos usam só a `X-Api-Key`, com paginação e busca. Produto excluído não entra em pedidos novos (422 na sincronização).
12. **Limites:** login 10/min por chave e e-mail; criação de pedido 60/min; emissão de chave 5/min por IP. `per_page` até 100 (padrão 15).
13. **Sem recuperação de senha:** "Esqueceu a senha?" apenas orienta a falar com o administrador.

## 3. Endpoints usados (prefixo `/api/v1`)

| Método e rota | Uso |
| --- | --- |
| `POST /auth/login` | Login: devolve `access_token`, `expires_at` e o usuário |
| `GET /auth/me` | Checagem leve de conectividade e sessão |
| `POST /auth/logout` | Sair |
| `GET /candidate` | Conferir a API key quando o login responde 401 |
| `GET /candidate/customers` | Catálogo de clientes (cache) |
| `GET /candidate/products` | Catálogo de produtos (cache) |
| `GET /orders?page&per_page&status&customer_uuid` | Lista paginada (`data` + `meta`) |
| `GET /orders/{uuid}` | Detalhe com itens |
| `POST /orders` | Criar: `customer_uuid`, `notes`, `items[{product_uuid, quantity}]` |
| `PUT /orders/{uuid}` | Editar: mesmos campos + `version` |
| `PATCH /orders/{uuid}/status` | Mudar status: `status` + `version` |
| `DELETE /orders/{uuid}` | Excluir rascunho: `version` (extra, fora dos requisitos) |

Rotas `/candidate/*` de cadastro (usuários, clientes, produtos) e `POST /candidate/key` servem só para preparar os dados de teste.

## 4. Arquitetura

- Organização por feature, com três camadas: apresentação (widgets + Notifiers), domínio (entidades e regras de status e de conflito) e dados (API, banco e repositórios).
- **O SQLite é a única fonte de leitura da UI.** Repositórios gravam no banco e enfileiram; o `SyncEngine` envia a fila; ao buscar páginas online, os repositórios fazem upsert no banco.

```
lib/
  main.dart
  app/            app.dart, router.dart (redirect por sessão), splash_page.dart, theme/, widgets/
  core/
    network/      dio_provider, interceptors (api key, bearer, 401), auth_events, api_exception
    storage/      secure_storage, api_key_store, auth_token_store
    database/     app_database (drift), tables/, app_database.steps.dart (passos da migration)
    sync/         sync_engine, sync_notifier (gatilhos), sync_queue_dao, sync_pause, connectivity
    utils/        money (centavos), formatters pt_BR, text_search, clock
  features/
    auth/         data/ domain/ presentation/
    catalog/      clientes e produtos (cache + busca)
    orders/       data/ domain/ presentation/ (lista, detalhe, formulário, conflito)
test/
```

Pacotes: `flutter_riverpod` 3.x, `drift` + `drift_flutter` (dev: `drift_dev`, `build_runner`), `dio`, `flutter_secure_storage`, `connectivity_plus`, `go_router`, `uuid`, `intl`, `material_ui` (widgets do Material), `mocktail` e `fake_async` (testes). Fonte Manrope empacotada nos assets.

## 5. Banco local e migrations

| Tabela | Colunas principais | Versão |
| --- | --- | --- |
| `orders` | `local_id` (PK, uuid do app), `server_uuid` (único por dono, nulo até sincronizar), `owner_user_uuid`, `status`, `customer_uuid`, `customer_name`, `customer_document`, `seller_uuid`, `seller_name`, `notes`, `total_cents`, `version`, `created_at`, `updated_at`, `items_loaded` | v1 |
| `order_items` | `id`, `order_local_id` (FK), `product_uuid`, `product_name`, `quantity`, `unit_price_cents`, `total_cents`, `position` | v1 |
| `customers` | `uuid`, `name`, `document`, `city`, `state`, `phone`, `cached_at` | v1 |
| `products` | `uuid`, `sku`, `name`, `unit`, `price_cents`, `active`, `cached_at` | v1 |
| `orders` (novas colunas) | `sync_status` (synced, pending, conflict), `conflict_reason`, `conflict_server_json`, `last_error` | v2 |
| `sync_queue` | `id`, `order_local_id`, `user_uuid`, `operation` (create, update, change_status, delete), `payload_json`, `attempts`, `next_attempt_at`, `last_error`, `created_at` | v2 |

A v1 é o cache de consulta; a v2 adiciona a escrita offline. A migration `from1To2` cria as colunas (com `sync_status` padrão `synced`), a `sync_queue` e um índice em `(user_uuid, created_at)`. A v1 já traz os índices `orders (owner_user_uuid, created_at)` e `order_items (order_local_id)`. Os snapshots e o teste de migração saem do `dart run drift_dev make-migrations`.

## 6. Sincronização

**Gatilhos:** a rede volta (`connectivity_plus`, confirmado com `GET /auth/me`), login, abertura do app ou retorno do segundo plano, após cada ação do usuário e no pull-to-refresh. Um lock impede duas execuções simultâneas.

**Regras da fila:**
- Pedido ainda não criado no servidor: edições atualizam o payload do `create` pendente; excluir antes de sincronizar remove o pedido e o `create`.
- Várias edições de um pedido sincronizado viram uma só (o `PUT` substitui tudo).
- Ordem preservada por pedido: a mudança de status vai depois da edição do mesmo pedido.
- Um pedido em conflito trava só os próprios itens da fila.
- Só processa itens do usuário logado.
- A pausa pertence à sessão: depois de um 401, a fila só volta com novo login ou com o app reaberto. O E16 chega pelo login ou pelo catálogo (`/orders` usa só o token) e pausa do mesmo jeito.
- Um item da fila está pronto (`next_attempt_at` e `last_error` nulos), em backoff (`next_attempt_at` preenchido) ou parado até o pedido ser editado (só `last_error`).
- Falta de rede e 429 encerram a execução; 5xx atrasa só aquele pedido, e os outros seguem.
- O contador de pendências não inclui pedidos em conflito; a confirmação de sair conta os dois.

| Resposta | Ação | Estado do pedido |
| --- | --- | --- |
| 2xx | Grava `server_uuid`, `version` e dados; remove da fila | Sincronizado |
| 401 E29 (token) | Pausa a fila e encerra a sessão sem apagar dados; leva ao login | Pendente |
| 401 E16 (API key) | Pausa a fila e mostra o aviso "chave da API inválida ou vencida" (configuração do `.env`) | Pendente |
| 409 E35 | Baixa o pedido do servidor, guarda o snapshot | Conflito |
| 409 sem diferença entre as versões | Adota a versão do servidor (resposta perdida seguida de reenvio); se ainda há mudança de status na fila, segue com ela na versão nova | Sincronizado |
| 409 E34 | Igual, mas "manter a minha" vira "salvar como novo rascunho" | Conflito |
| 404 E33 | Pedido excluído no servidor: descartar ou recriar | Conflito |
| 404 E33 no `DELETE` | O pedido já não existe: conta como sucesso | Removido do aparelho |
| 422 E12 | Mostra os erros por campo e oferece a correção | Conflito |
| 403 E36 na mudança de status ou exclusão | Descarta a ação e avisa | Estado do servidor |
| 403 E36 na edição | Guarda o que foi digitado, com a opção de salvar como novo rascunho | Conflito |
| 429, 5xx, timeout | Backoff exponencial (2 s, 4 s, 8 s… até 5 min) | Pendente |
| Outra recusa ou resposta ilegível | Backoff com o motivo no detalhe; no `POST` a fila do pedido para, porque repetir poderia duplicá-lo | Pendente |

O corpo do erro não traz o código, então E34 e E35 são distinguidos comparando o pedido do servidor com o local: se o status do servidor ainda permite a operação é E35, senão E34. Se o `GET` que busca essa versão falhar, o item fica em backoff (pendente); assim todo conflito exibido já tem o snapshot.

**Resolução do conflito (R8):**
1. **Manter a minha:** `GET /orders/{uuid}` para obter a `version` atual e reenviar a operação com os dados locais. Se a versão mudou desde o snapshot exibido, a tela é atualizada e pede nova escolha; sem rede, usa a `version` do snapshot. A fila do pedido é remontada a partir do estado local: `PUT` se o conteúdo difere, depois os `PATCH` de status que faltam.
2. **Usar a do servidor:** sobrescrever pedido e itens locais com o snapshot e remover da fila os itens desse pedido.
3. **Salvar como novo rascunho** (E34 e E33): cria outro pedido com cliente, itens e observação locais; o original fica com a versão do servidor, ou sai do aparelho se foi excluído lá.
4. **Corrigir pedido** (E12): abre o formulário com o erro no campo ou no item. Um pedido nunca enviado pode ser descartado.

Se o conflito surge com o formulário aberto, salvar grava o que foi digitado na versão do aparelho e abre a tela de conflito.

## 7. Decisões e trade-offs

1. SQLite como fonte única da verdade; a rede só alimenta o banco.
2. drift em vez de `sqflite`: streams reativas e migrations testáveis, ao custo de geração de código.
3. API key só pelo `.env` (`--dart-define-from-file`, fora do Git), copiada para o secure storage no primeiro uso e trocada quando o `.env` muda; sem tela de configuração, porque a chave é do ambiente, não do vendedor. Trade-off: valores de `--dart-define` ficam embutidos no binário; em produção a chave viria de um backend.
4. `local_id` próprio para pedidos offline. Sem idempotência na API, uma resposta perdida no `POST` (timeout, queda de rede, 5xx depois de gravar ou app encerrado durante o envio) pode duplicar o pedido no reenvio. O app aceita esse risco: um pedido repetido é visível e pode ser excluído, um perdido não. Resposta ilegível não é reenviada sozinha. Próximo passo, se a API não ganhar chave de idempotência: comparar cliente, total e horário com a primeira página antes de reenviar.
5. 404 e 422 na sincronização aparecem como conflito com o motivo, mantendo os três estados do R7.
6. Total de pedido pendente é estimado com o preço em cache; após sincronizar, vale o do servidor.
7. Fila e cache separados por usuário; 401 nunca apaga dados; sair com pendências pede confirmação.
8. Pedido sem itens em cache não pode ser editado offline (mensagem clara); os itens são baixados ao abrir o pedido ou a edição. Próximo passo: baixar os dos rascunhos em segundo plano.
9. Conflito resolvido pelo pedido inteiro, sem mescla campo a campo.
10. Só o tema claro está ligado (`ThemeMode.light`); as cores do escuro já existem nos tokens.
11. Código gerado do drift versionado: o projeto roda logo após o `flutter pub get`.

## 8. Testes

| Alvo | Casos |
| --- | --- |
| `OrdersListNotifier` | Primeira página; `loadMore` concatena; para no `last_page`; erro no `loadMore` mantém itens; lista vazia |
| `OrdersRepository` | Criar offline grava `pending` e enfileira; criar online grava `server_uuid`; 409 E35 marca conflito e salva snapshot; "usar a do servidor" limpa a fila do pedido |
| `SyncEngine` (extra) | Cada resposta da seção 6; 401 pausa sem apagar; backoff; mudanças feitas durante um envio; troca de usuário |
| `SyncNotifier` (extra) | Gatilhos: sessão, ação, rede de volta, fim do backoff e retorno do segundo plano |
| Conflitos (extra) | Classificação E34 × E35, "manter a minha", "usar a do servidor", novo rascunho e correção |
| Migration v1 → v2 (extra) | Banco v1 com dados sobe para v2 sem perder pedidos |
| Telas (extra) | Login, lista, detalhe, formulário e conflito, com estados vazios e de erro |
| Acessibilidade (extra) | Área de toque de 44, rótulos para leitor de tela e contraste |

Banco em memória (`NativeDatabase.memory()`) e cliente da API mockado com `mocktail`.
