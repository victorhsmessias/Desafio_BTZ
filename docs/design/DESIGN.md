# Design system e telas — Pedidos em Campo

As telas de referência ficam nesta pasta, exportadas do protótipo:
`login.png`, `lista.png`, `lista-offline.png`, `estados.png`, `detalhe.png`, `formulario.png`, `conflito.png` e `design-system.png`.

## Princípios

- Material 3 com tokens próprios; tema claro (telas desenhadas) e escuro (prévia no design system).
- Fonte **Manrope**, empacotada nos assets. Não usar `google_fonts` em tempo de execução: o app é offline-first.
- **Status do pedido** e **estado de sincronização** são informações diferentes: status usa chips neutros; sincronização usa badges coloridos. Nunca misturar as cores.
- Badges sempre com ícone + texto, nunca só cor. Toque mínimo de 44 dp. Contraste AA.
- O vermelho da marca é só um detalhe (quadradinho na marca), para não competir com o vermelho de conflito.

## Cores — tema claro

| Token | Hex | Uso |
| --- | --- | --- |
| `primary` | `#24216E` | Ações, cabeçalho da lista, FAB |
| `primaryDark` | `#1A1854` | Estado pressionado |
| `brand` | `#E2262C` | Só detalhe da marca |
| `text` | `#15152B` | Títulos e corpo |
| `textSecondary` | `#5A5E76` | Legendas, metadados |
| `label` | `#2E3247` / `#3E4258` | Rótulos de campo |
| `background` | `#F4F5FA` | Fundo das telas |
| `surface` | `#FFFFFF` | Cards, barras |
| `border` | `#E4E6EF` | Cards |
| `divider` | `#EEF0F5` | Linhas internas |
| `inputBorder` | `#CDD1DE` (login) / `#DADCE7` | Campos |
| `offlineBar` | `#2D2F45` | Faixa "sem conexão" |
| `snackbar` | `#15152B` | Snackbar |
| `pendingCounter` | `#FFB020`, texto `#3D2600` | Contador no botão de sincronizar |

## Badges de sincronização (R7)

| Estado | Fundo | Texto | Ícone |
| --- | --- | --- | --- |
| Sincronizado | `#E3F3EA` | `#136B42` | Círculo com check |
| Pendente | `#FFF0D4` | `#7E4D00` | Nuvem com seta para cima |
| Conflito | `#FCE5E3` | `#A3221A` | Triângulo de alerta |

## Chips de status do pedido

| Status | Fundo | Texto |
| --- | --- | --- |
| Rascunho | `#EEF0F6` | `#3E4258` |
| Enviado | `#E7E6F7` | `#24216E` |
| Faturado | `#24216E` | `#FFFFFF` |

## Avisos

| Tipo | Fundo | Borda | Texto/ícone | Onde |
| --- | --- | --- | --- | --- |
| Informativo | `#F1F2FA` | `#DCDFEF` | `#24216E` | Sessão expirada (login) |
| Atenção | `#FFF6E5` | `#F6DDA8` | `#6B4100` | "Salvo no aparelho" |
| Erro / conflito | `#FCE5E3` | `#F5C6C1` | `#8C1D16` | Banner de conflito, erros |
| Diferença | `#FFF4DE` | — | — | Células alteradas na tela de conflito |

## Tema escuro (prévia)

Fundo `#11122A` · superfície `#1B1C38` · borda `#2A2C4A` · texto `#ECEDF7` · secundário `#A6A9C3` · primário `#B7B4FF` (texto escuro por cima) · chip neutro `#2A2C4A`/`#D5D7EA` · pendente `#3D2C0E`/`#FFC870` · sincronizado `#173A2A`/`#7DDBA8` · conflito: seguir o mesmo padrão.

## Tipografia (Manrope)

| Papel | Tamanho / peso |
| --- | --- |
| Display (título da lista) | 26 / 800, `letterSpacing -0.02em` |
| Título do login | 28 / 800 |
| Valor (totais) | 22 / 800, números tabulares |
| Título de tela | 17 / 800 |
| Item (cliente no card) | 15 / 700 |
| Corpo | 14 / 400 |
| Legenda | 12.5 / 500 |
| Rótulo de seção | 12 / 700, maiúsculas, `letterSpacing 0.06em` |

## Espaços, cantos e tamanhos

- Espaçamento: 4 · 8 · 12 · 16 · 24 · 32.
- Cantos: chips 8 · botões e campos 14 (login 10) · cards 16 · bottom sheets 28 · FAB 18.
- Botão com 52 de altura · FAB estendido 56 · toque mínimo 44 · padding lateral das telas 16 (login 28).

## Telas

1. **Login (sessão expirada)** — fundo branco; marca no topo (ícone + "Pedidos em Campo · Força de vendas"); título "Entrar" + subtítulo; aviso informativo de sessão expirada informando que os pedidos pendentes seguem salvos; campos com ícone (e-mail; senha com mostrar/ocultar; foco com borda primária e halo); "Lembrar meu e-mail" + "Esqueceu a senha?" (orienta a falar com o administrador); botão Entrar. Sem rodapé: a chave da API não aparece para o vendedor.
2. **Lista de pedidos** — cabeçalho primário com título, botão de sincronizar com contador, avatar, busca por cliente/CNPJ e chips de filtro (Todos, Rascunho, Enviado, Faturado); banner de conflito com "Resolver"; seção "Hoje" com "Atualizado há…"; cards com cliente, total, CNPJ, tempo, chip de status e badge de sincronização; FAB "Novo pedido".
3. **Lista offline** — faixa escura "Você está offline. N alterações serão enviadas…"; "Última sincronização há…"; rodapé "Mostrando os pedidos salvos no aparelho"; snackbar "Pedido salvo no aparelho. Será enviado quando houver internet."
4. **Estados da lista (R3)** — carregando (skeleton), vazia (ilustração + "Criar primeiro pedido"), erro na primeira carga ("Tentar de novo"), erro ao carregar a próxima página (linha de retry no fim da lista).
5. **Detalhe do pedido** — card do cliente com chips; aviso "Salvo no aparelho"; itens (nome, SKU, quantidade × preço, total da linha); observação; rodapé fixo com total estimado, "Editar" e "Enviar pedido" ("Faturar" só para admin).
6. **Novo / editar pedido** — faixa "Sem conexão · o pedido será salvo no aparelho"; cliente (bottom sheet com busca); itens com stepper − / +; "Adicionar produto" tracejado; observação com contador /1000; rodapé com total estimado e "Salvar pedido".
7. **Resolver conflito (R8)** — alerta "Este pedido mudou no servidor"; tabela Campo | Sua versão | Servidor com diferenças destacadas e total no rodapé; botões "Manter a minha" (primário) e "Usar a do servidor" (secundário) com explicação curta.
