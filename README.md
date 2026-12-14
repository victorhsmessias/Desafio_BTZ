# Pedidos em Campo

App Flutter para vendedores registrarem pedidos de venda em campo, com ou sem internet. O vendedor consulta, cria, edita e envia pedidos offline; quando a conexão volta, o app sincroniza sozinho e mostra os conflitos para ele resolver.

- **Stack:** Flutter, Riverpod 3 (estado e injeção de dependência), SQLite com drift, Dio e go_router.
- **Documentos:** [especificação técnica](docs/SPEC.md), [design system e telas](docs/design/DESIGN.md) e [contrato da API](docs/openapi.json).

## Telas

Prints do app rodando no emulador Android, logado como vendedor.

| Login | Lista de pedidos | Lista offline, com uma pendência |
| :---: | :---: | :---: |
| <img src="docs/screenshots/login.png" alt="Tela de login" width="250"> | <img src="docs/screenshots/lista.png" alt="Lista de pedidos com status e sincronização" width="250"> | <img src="docs/screenshots/lista-offline.png" alt="Lista offline com pedido pendente e contador" width="250"> |

| Detalhe de um rascunho | Edição do pedido |
| :---: | :---: |
| <img src="docs/screenshots/detalhe.png" alt="Detalhe de um pedido em rascunho" width="250"> | <img src="docs/screenshots/formulario.png" alt="Formulário de edição do pedido" width="250"> |

A tela de conflito aparece só com uma mudança feita fora do app; o passo a passo para provocá-la está em [Como testar offline e conflitos](#como-testar-offline-e-conflitos). As telas de referência do design estão em [`docs/design/`](docs/design/).

## Como rodar

**Requisitos:** Flutter 3.50.2 (Dart 3.14.2) ou mais novo e um emulador ou aparelho Android. O desenvolvimento foi feito em Android; o iOS não foi validado.

### 1. Baixar as dependências

```bash
flutter pub get
```

O código gerado pelo drift está no repositório, então não é preciso rodar o `build_runner`.

### 2. Obter a API key

Troque o CPF e a senha recebida por e-mail pela chave. Dá para usar o [Swagger da API](https://ws-teste-mobile.grupobtz.com.br/api/documentation) (`POST /candidate/key`) ou o terminal:

```bash
curl -X POST https://ws-teste-mobile.grupobtz.com.br/api/v1/candidate/key \
  -H "Accept: application/json" -H "Content-Type: application/json" \
  -d '{"cpf": "SEU_CPF", "password": "SENHA_DO_EMAIL"}'
```

A chave vem em `data.key` e vale 5 dias. Pedir de novo nesse prazo devolve a mesma chave. Depois de vencida, a rota responde 409 e não emite outra; nesse caso, peça ajuda a quem aplica o teste.

### 3. Criar o `.env`

Copie o `.env.example` para `.env` e preencha:

| Chave | Uso |
| --- | --- |
| `API_BASE_URL` | Endereço da API, já preenchido no exemplo |
| `API_KEY` | A chave do passo 2 |
| `SEED_ADMIN_EMAIL`, `SEED_ADMIN_PASSWORD` | Administrador que o seed vai criar |
| `SEED_SELLER_EMAIL`, `SEED_SELLER_PASSWORD` | Vendedor que o seed vai criar |

Os e-mails e as senhas são à sua escolha. A senha precisa ter de 8 a 72 caracteres, com letra e número. O `.env` está no `.gitignore`.

### 4. Criar os dados de teste

```bash
dart run tool/seed.dart --pedidos
```

Cria 1 administrador, 1 vendedor, 10 clientes, 20 produtos e 25 pedidos do vendedor, em rascunho, enviados e faturados. Pode rodar mais de uma vez: só cria o que falta.

### 5. Rodar o app

```bash
flutter run --dart-define-from-file=.env
```

No VS Code, basta **F5**: a configuração em `.vscode/launch.json` já passa o `.env`. Entre com o e-mail e a senha do vendedor ou do administrador.

> **A chave venceu ou mudou?** Atualize o `.env` e rode o app de novo, sem desinstalar. Desinstalar apaga o banco e os pedidos que ainda não subiram.

## Como testar offline e conflitos

### Criar e editar sem internet

1. Com internet, entre como vendedor, filtre por **Rascunho** e abra o primeiro pedido. Abrir o pedido baixa os itens, que são necessários para editá-lo offline.
2. Ligue o **modo avião**. A lista mostra a faixa "Você está offline" e continua funcionando.
3. Crie um pedido em **Novo pedido** e edite a quantidade do rascunho que você abriu. Os dois ficam com o badge **Pendente**, e o botão de sincronizar mostra o contador.
4. Feche e abra o app: os pedidos continuam lá.
5. Desligue o modo avião. Em alguns segundos a faixa some e os badges viram **Sincronizado**, sem tocar em nada.

### Preparar o Swagger

Os conflitos precisam de uma mudança feita fora do app. No [Swagger](https://ws-teste-mobile.grupobtz.com.br/api/documentation):

1. Em **Authorize**, preencha `X-Api-Key` com a chave.
2. Chame `POST /auth/login` com o e-mail e a senha do vendedor e copie o `access_token`.
3. Em **Authorize**, preencha `Bearer` com o token.
4. Chame `GET /orders` e ache o pedido pela observação, que aparece no detalhe do app. Anote o `uuid` e a `version`.

### Provocar cada conflito

Abra um **rascunho** no app com internet, ligue o **modo avião**, mude a quantidade de um item e salve. Depois faça uma destas mudanças no Swagger e desligue o modo avião:

| Mudança no Swagger | O que o app mostra |
| --- | --- |
| `PUT /orders/{uuid}` com outra observação (corpo abaixo) | "Este pedido mudou no servidor", com as duas versões lado a lado e as diferenças destacadas. Opções: **Manter a minha** ou **Usar a do servidor** |
| `PATCH /orders/{uuid}/status` com `{"status": "sent", "version": N}` | "Este pedido já foi enviado". Opções: **Salvar como novo rascunho** ou **Usar a do servidor** |
| `DELETE /orders/{uuid}` com `{"version": N}` | "Este pedido foi excluído no servidor". Opções: **Salvar como novo rascunho** ou **Descartar pedido** |

O `PUT` substitui o pedido inteiro, então o corpo leva também o cliente e os itens. Copie os valores de `GET /orders/{uuid}`:

```json
{
  "customer_uuid": "UUID_DO_CLIENTE",
  "notes": "Alterado no Swagger",
  "items": [{ "product_uuid": "UUID_DO_PRODUTO", "quantity": 1 }],
  "version": 1
}
```

Para ver um pedido **recusado na validação**, crie no modo avião um pedido novo com um produto e exclua esse produto no Swagger (`DELETE /candidate/products/{uuid}`). Ao voltar a conexão, o app mostra "O servidor recusou este pedido", e **Corrigir pedido** abre o formulário com o erro. Rodar o seed de novo recria o produto.

Enquanto um pedido está em conflito, os outros continuam sincronizando. O banner da lista leva direto ao conflito.

## Arquitetura

O código é organizado por feature, com três camadas: apresentação, domínio e dados. A regra principal é que **a interface só lê do SQLite**. A rede apenas alimenta o banco.

```mermaid
flowchart TD
    subgraph APR["Apresentação"]
        UI["Telas e widgets"]
        NOT["Notifiers do Riverpod"]
    end
    subgraph DOM["Domínio"]
        ENT["Entidades, regras de status e de conflito"]
    end
    subgraph DAD["Dados"]
        REPO["Repositórios"]
        ENG["SyncEngine e OrderSyncHandler"]
        API["Clientes da API com Dio"]
    end
    DB[("SQLite com drift")]
    SRV["API REST"]

    UI -->|ações| NOT
    NOT -->|ações| REPO
    REPO -->|grava pedido e fila| DB
    DB -.->|streams| REPO
    REPO -.->|streams| NOT
    NOT -.->|estado| UI
    NOT --> ENT
    REPO --> ENT
    REPO -->|busca páginas e detalhe| API
    ENG -->|lê a fila e grava o resultado| DB
    ENG -->|envia as mudanças| API
    API <--> SRV
```

```
lib/
  app/            app, rotas com redirect por sessão, tema e widgets comuns
  core/
    database/     banco drift, tabelas e migração
    network/      Dio, interceptors e erros da API
    storage/      secure storage (token e API key)
    sync/         SyncEngine, fila, pausa e conectividade
    utils/        dinheiro, formatação pt_BR, busca
  features/
    auth/         login e sessão
    catalog/      clientes e produtos em cache
    orders/       lista, detalhe, formulário e conflito
test/             espelha a estrutura de lib/
tool/seed.dart    dados de teste
```

### Fluxo da fila

```mermaid
flowchart TD
    A["Vendedor cria, edita, envia ou exclui"] --> B["Uma transação grava o pedido como pendente e a operação na fila"]
    B --> C{"Há conexão, sessão e fila sem pausa?"}
    C -->|não| D["Espera na fila"]
    D -->|"rede volta, login, app reaberto ou puxar para atualizar"| C
    C -->|sim| E["SyncEngine pega a próxima operação pronta"]
    E --> F{"Resposta da API"}
    F -->|2xx| G["Grava server_uuid e version e tira da fila"]
    F -->|"409, 404 ou 422"| H["Marca conflito e guarda a versão do servidor"]
    F -->|401| I["Pausa a fila sem apagar nada"]
    F -->|"429, 5xx ou sem rede"| J["Agenda nova tentativa com backoff"]
    H --> K["Vendedor escolhe na tela de conflito"]
    K -->|"manter a minha, corrigir ou novo rascunho"| B
    K -->|usar a do servidor| L["Adota o snapshot e limpa a fila do pedido"]
    I -->|novo login| C
    J -->|vence o prazo| C
```

A fila roda quando a rede volta (confirmada com `GET /auth/me`), no login, na abertura do app, na volta do segundo plano, após cada ação e ao puxar a lista. Uma trava impede duas execuções ao mesmo tempo. A ordem é preservada dentro de cada pedido, e só saem operações do usuário logado.

## Banco e migração

O banco está em [`lib/core/database/`](lib/core/database/), com `schemaVersion = 2`.

| Versão | Conteúdo |
| --- | --- |
| **v1** — cache de consulta | `orders`, `order_items`, `customers` e `products` |
| **v2** — escrita offline | Em `orders`: `sync_status`, `conflict_reason`, `conflict_server_json` e `last_error`. Tabela nova `sync_queue`, com índice por usuário e data |

A migração `from1To2` só adiciona colunas, tabela e índice. Pedidos que já estavam no aparelho entram na v2 como `synced`. Os esquemas das duas versões ficam em `drift_schemas/`, e o teste de migração sobe um banco v1 com dados e confere que nada se perdeu.

Para mudar uma tabela: aumente o `schemaVersion`, rode `dart run build_runner build -d` e `dart run drift_dev make-migrations`, e escreva o novo passo da migração.

## Respostas da sincronização

| Resposta | O que o app faz | Estado do pedido |
| --- | --- | --- |
| 2xx | Grava `server_uuid`, `version` e dados; tira da fila | Sincronizado |
| 401 por token (E29) | Apaga só o token, pausa a fila e leva ao login | Pendente |
| 401 por API key (E16) | Pausa a fila e avisa que a chave venceu ou é inválida | Pendente |
| 409, versão desatualizada (E35) | Baixa e guarda a versão do servidor; oferece manter a minha ou usar a do servidor | Conflito |
| 409, status não permite (E34) | Igual, mas oferece salvar como novo rascunho no lugar de manter a minha | Conflito |
| 409 sem diferença entre as versões | Adota a versão do servidor: é um reenvio cuja resposta tinha se perdido | Sincronizado |
| 404 (E33) | Pedido excluído no servidor: recriar ou descartar. Em uma exclusão, conta como sucesso | Conflito ou removido |
| 422 (E12) | Mostra o erro de cada campo e oferece a correção | Conflito |
| 403 (E36) | Na mudança de status e na exclusão, descarta a ação e avisa. Na edição, guarda o que foi digitado | Estado do servidor ou conflito |
| 429, 5xx, sem rede ou timeout | Tenta de novo em 2 s, 4 s, 8 s… até 5 min | Pendente |
| Outra recusa ou resposta ilegível | Backoff com o motivo no detalhe. No `POST`, para até o pedido ser editado, porque repetir poderia duplicá-lo | Pendente |

Falta de rede e 429 encerram a execução da fila. Um 5xx atrasa só aquele pedido.

## Decisões e trade-offs

**SQLite como única fonte da interface.** As telas observam o banco por streams, e salvar nunca espera a rede, então online e offline usam o mesmo caminho. O custo é gravar tudo no banco antes de mostrar e cuidar para que uma resposta da API não sobrescreva uma mudança local.

**`local_id` e `server_uuid`.** A API não aceita um identificador do cliente, então cada pedido nasce com um uuid do app e recebe o `server_uuid` quando sobe. Rotas, itens e fila usam o `local_id`, que nunca muda.

**`POST` sem idempotência.** Se o servidor cria o pedido e a resposta se perde (timeout, queda de rede, erro 5xx ou app encerrado durante o envio), o reenvio cria outro. A API não oferece chave de idempotência, e o app escolhe reenviar: um pedido repetido é visível e pode ser excluído, enquanto um pedido perdido passaria despercebido. Quando há resposta, mas ela é ilegível, o app não reenvia sozinho.

**Junção de operações na fila.** Várias edições viram um só `PUT`, porque ele substitui o pedido inteiro. Editar um pedido que ainda não subiu altera o próprio `create`, e excluí-lo remove os dois do aparelho sem falar com o servidor. Isso evita requisições e conflitos do app com ele mesmo.

**Lock otimista com `version`.** `PUT`, `PATCH /status` e `DELETE` levam a `version` em que a mudança se baseou. No `PUT`, é a de quando o formulário abriu, mesmo que o cache tenha sido atualizado depois. Assim, uma mudança feita por outra pessoa no meio da edição vira conflito em vez de ser sobrescrita.

**E34 e E35 decididos comparando com o servidor.** Os dois são 409 e o corpo não traz o código. O app baixa o pedido e compara: se o status de lá ainda permite a operação, é versão desatualizada; senão, é status. Custa uma requisição a mais, que também fornece o snapshot da tela de conflito.

**E16 e E29 decididos pela rota.** Os dois são 401 sem código no corpo. Rotas de pedido usam só o token, e `/candidate/*` usa só a chave; a rota diz qual falhou. No login, que pode recusar a chave ou a senha, uma chamada a `GET /candidate` desempata.

**API key por `dart-define`.** A chave vem do `.env`, fora do Git, e o app a copia para o secure storage. Se o `.env` mudar, a cópia é trocada. O custo é que ela **fica dentro do binário** e pode ser extraída; em produção, viria de um backend. O app lê só `API_BASE_URL` e `API_KEY`; para distribuir um build, use um `.env` sem as chaves `SEED_*`.

**Token de 6 horas sem renovação.** Quando vence, o app apaga só o token, leva ao login e mantém pedidos e fila, que retoma depois de entrar. Quem está offline com o token vencido também precisa de internet para entrar de novo.

**Dinheiro em centavos.** A API manda texto (`"18.90"`). O app converte para `int` na borda, sem passar por `double`. O total de um pedido pendente é uma estimativa com o preço em cache; depois de sincronizar, vale o do servidor.

**Fonte empacotada.** A Manrope está em `assets/fonts/`. Baixar a fonte em tempo de execução falharia justamente no primeiro uso sem internet.

**Código gerado no repositório.** Os arquivos do drift são versionados para o projeto rodar logo após o `flutter pub get`. O custo são diffs maiores e a obrigação de gerar de novo ao mudar uma tabela.

**Cache separado por usuário.** Pedidos e fila são gravados com o dono. Se outro vendedor entrar no mesmo aparelho, não vê nem envia os pedidos do primeiro. Clientes e produtos são do candidato, iguais para todos, e por isso são compartilhados.

**Conflito resolvido pelo pedido inteiro.** A escolha vale para o pedido todo, sem mescla campo a campo. É mais simples de entender e cobre o uso esperado.

## Requisitos

Os itens R1 a R12 estão descritos na [especificação](docs/SPEC.md#1-requisitos).

| # | Requisito | Código | Testes |
| --- | --- | --- | --- |
| R1 | Login, token e API key guardados com segurança | `features/auth/`, `core/storage/`, `core/network/` | `auth_repository_test`, `api_key_store_test`, `login_page_test` |
| R2 | 401 leva ao login sem perder dados | `auth_interceptor`, `session_notifier`, `sync_pause` | `sync_pause_test`, `session_notifier_test`, `widget_test` |
| R3 | Lista paginada com carregando, erro e vazio | `orders_list_notifier`, `orders_page` | `orders_list_notifier_test`, `orders_page_test` |
| R4 | Criar, editar e mudar status | `order_form_*`, `order_actions_notifier`, `orders_repository` | `order_form_notifier_test`, `order_form_page_test`, `order_permissions_test`, `order_detail_page_test` |
| R5 | Uso offline | `orders_repository`, `orders_local_store` | `orders_repository_write_test` |
| R6 | Envio automático da fila | `sync_engine`, `sync_notifier`, `connectivity` | `sync_engine_test`, `sync_notifier_test`, `connectivity_test` |
| R7 | Indicador de sincronização por pedido | `sync_badge`, `sync_button` | `sync_badge_test`, `orders_page_test` |
| R8 | Resolução de conflito | `order_sync_handler`, `order_conflict_page` | `order_sync_handler_test`, `orders_repository_conflict_test`, `order_conflict_page_test` |
| R9 | Riverpod para estado e injeção | providers em todas as camadas | overrides em `test/helpers/` |
| R10 | Banco com duas versões | `app_database`, `drift_schemas/` | `migration_test` |
| R11 | Testes de Notifier e Repository | `test/` | `orders_list_notifier_test`, `orders_repository_test` |
| R12 | README | este arquivo | — |

## Testes

```bash
flutter analyze
flutter test
```

Não precisam de aparelho nem de `.env`. Só a primeira execução usa internet, para baixar o binário do SQLite. O banco roda em memória e os clientes da API são mocks, então repositórios e fila são testados contra SQLite de verdade.

| Parte | O que os testes cobrem |
| --- | --- |
| Notifiers | Paginação, filtro, busca e erros da lista; formulário; sessão e vencimento do token |
| Repositórios | Gravação offline, junção na fila, resolução de conflito, cache por usuário, falha no meio da gravação |
| Sincronização | Cada resposta da tabela acima, backoff, pausa e retomada, mudanças feitas durante um envio, troca de usuário |
| Migração | Esquema v1 → v2 e preservação dos dados |
| Telas | Login, lista, detalhe, formulário e conflito, com estados vazios e de erro |
| Acessibilidade | Área de toque de 44, rótulos para leitor de tela e contraste |

## Limitações e próximos passos

- **Pedido duplicado no reenvio.** É o risco do `POST` sem idempotência, descrito acima. O ideal é a API aceitar uma chave de idempotência; sem isso, o app poderia comparar o pedido com a primeira página antes de reenviar.
- **Itens só depois de abrir.** A lista da API não traz os itens, então um pedido que nunca foi aberto com internet não pode ser editado offline. O próximo passo é baixar os detalhes dos rascunhos em segundo plano.
- **Sem envio com o app fechado.** A fila sobe com o app aberto ou ao voltar para ele. Um agendador do sistema, como o WorkManager, resolveria.
- **API key no binário.** Em produção, a chave ficaria em um backend.
- **Busca no que está no aparelho.** A API não busca pedidos por texto; a lista oferece carregar mais páginas durante a busca.
- **Tema escuro desligado.** As cores existem, mas o app usa só o tema claro, que é o das telas desenhadas.
- **Publicação.** O build de release ainda usa a assinatura de debug, o `applicationId` de exemplo e o ícone padrão do Flutter.
