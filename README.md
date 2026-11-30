# HelpDesk TI: migração de monólito para microsserviços

> **Vídeo de demonstração (4 a 6 min):** [COLE AQUI O LINK DO VÍDEO](https://COLE-O-LINK-AQUI)

Sistema de gerenciamento de chamados de suporte técnico, desenvolvido com **Python, FastAPI, SQLite e Docker**.

Projeto da disciplina de Arquitetura de Software (Prof. Filipe Cavalcante). A aplicação original era um monólito; nesta versão, foi dividida em três serviços de negócio (Usuários, Inventário e Chamados), utilizando um API Gateway como ponto único de entrada, mantendo as funcionalidades e regras de negócio.

![Tela de login](docs/01-login.png)

## Sumário

1. [Arquitetura](#1-arquitetura)
2. [Tecnologias](#2-tecnologias)
3. [Estrutura do projeto](#3-estrutura-do-projeto)
4. [Como executar](#4-como-executar)
5. [Funcionalidades e regras](#5-funcionalidades-e-regras)
6. [Segurança](#6-segurança)
7. [Persistência dos dados](#7-persistência-dos-dados)
8. [Falhas e monitoramento](#8-falhas-e-monitoramento)
9. [Validações realizadas](#9-validações-realizadas)
10. [Decisões de projeto](#10-decisões-de-projeto)
11. [Limitações conhecidas](#11-limitações-conhecidas)

## 1. Arquitetura

O sistema é composto por um API Gateway e três microsserviços independentes. Cada serviço possui seu próprio banco de dados.

| Serviço | Porta interna | Responsabilidade | Banco |
|---|:---:|---|---|
| API Gateway | 8000 (única exposta) | Entrada única, roteamento, interface web e saúde agregada | Nenhum |
| Usuários | 8001 | Login, emissão de JWT, usuários e perfis | `usuarios.db` |
| Inventário | 8002 | Cadastro e consulta de equipamentos (ativos) | `inventario.db` |
| Chamados | 8003 | Chamados, atribuição, status, comentários, SLA e notificações | `chamados.db` |

### Diagrama da arquitetura

```mermaid
flowchart TD
    Cliente["Navegador"] -->|"HTTP :8000"| Gateway["API Gateway"]

    Gateway -->|"/auth, /usuarios"| Usuarios["Serviço de Usuários"]
    Gateway -->|"/ativos"| Inventario["Serviço de Inventário"]
    Gateway -->|"/chamados, /notificacoes"| Chamados["Serviço de Chamados"]

    Chamados -->|"HTTP + token, timeout 5 s"| Usuarios
    Chamados -->|"HTTP + token, timeout 5 s"| Inventario

    Usuarios --> DB1[("usuarios.db")]
    Inventario --> DB2[("inventario.db")]
    Chamados --> DB3[("chamados.db")]
```

### Comunicação entre serviços

- O Gateway encaminha cada requisição ao serviço responsável pela rota e repassa o cabeçalho `Authorization`.
- **Chamados → Usuários:** confirma se o usuário do token existe, está ativo e mantém o mesmo perfil. Também valida o técnico durante a atribuição.
- **Chamados → Inventário:** valida o equipamento informado na abertura de um chamado.
- O token do usuário é repassado nas chamadas internas, permitindo que o serviço de destino também confira a autenticação e as permissões.
- Não existem chaves estrangeiras entre bancos de serviços diferentes. Os campos `solicitante_id`, `tecnico_id`, `ativo_id` e `autor_id` são identificadores simples, validados por comunicação HTTP.

## 2. Tecnologias

- Python 3.12
- FastAPI
- SQLAlchemy
- SQLite
- JWT (HS256) para autenticação
- httpx para comunicação entre serviços e Gateway
- Docker e Docker Compose
- HTML, CSS e JavaScript para a interface web

## 3. Estrutura do projeto

```text
helpdesk-microsservicos-pedro/
├── gateway/                # API Gateway e interface web
│   ├── app/
│   └── Dockerfile
├── services/
│   ├── usuarios/           # Microsserviço de Usuários
│   ├── inventario/         # Microsserviço de Inventário
│   └── chamados/           # Microsserviço de Chamados
├── app/                    # Monólito original, mantido como referência
├── tests/                  # Testes do monólito original
├── docs/                   # Capturas de tela e plano de migração
├── scripts/
│   └── testes-integracao.ps1
├── docker-compose.yml
├── requirements-test.txt
├── .env.example
├── README.md
└── DESAFIO.md
```

Cada microsserviço possui sua própria aplicação, configurações, dependências, testes e Dockerfile.

## 4. Como executar

### Pré-requisitos

- Docker Desktop com Docker Compose v2, em execução.
- Git para clonar o repositório.

Não é necessário instalar Python nem as dependências na máquina para executar a aplicação, pois os serviços rodam em contêineres.

Esta versão foi preparada para execução com Docker Compose. Os serviços se comunicam pela rede interna do Docker.

### Clonando o repositório

```bash
git clone https://github.com/peddrocarvalho/helpdesk-microsservicos-pedro.git
cd helpdesk-microsservicos-pedro
```

### Configurando o ambiente

Crie o arquivo `.env` a partir do modelo `.env.example`.

**Linux ou macOS:**

```bash
cp .env.example .env
```

**Windows (PowerShell):**

```powershell
Copy-Item .env.example .env
```

### Variáveis de ambiente

O arquivo `.env.example` contém as configurações utilizadas pelos serviços:

| Variável | Descrição |
|---|---|
| `JWT_SEGREDO` | Segredo utilizado para assinar e validar os tokens JWT. Deve ter pelo menos 32 caracteres e ser igual nos três serviços. |
| `TOKEN_MINUTOS` | Tempo de validade do token de autenticação, em minutos. |
| `DADOS_EXEMPLO` | Quando definido como `1`, permite criar usuários e chamados de exemplo. |
| `SENHA_EXEMPLO` | Senha padrão dos usuários de demonstração. |
| `DOCS` | Quando definido como `1`, habilita a documentação interativa em `/docs`. |

O segredo e a senha presentes no modelo são destinados exclusivamente ao ambiente de desenvolvimento e à apresentação acadêmica.

Para uso real, gere um segredo próprio e seguro, com pelo menos 32 caracteres:

```bash
python -c "import secrets; print(secrets.token_urlsafe(48))"
```

Os três microsserviços precisam receber exatamente o mesmo `JWT_SEGREDO`, pois o serviço de Usuários assina os tokens e os demais serviços validam sua autenticidade.

O arquivo `.env` contém configurações locais e não deve ser enviado ao GitHub. Ele está incluído no `.gitignore`. Apenas o `.env.example` deve ser versionado.

### Iniciando a aplicação

```bash
docker compose up --build -d
```

Verifique os contêineres:

```bash
docker compose ps
```

Acesse a aplicação pelo navegador:

**http://localhost:8000**

Somente o Gateway publica uma porta para o computador. Os demais serviços ficam disponíveis apenas na rede interna do Docker.

### Encerrando a aplicação

Para parar os contêineres sem apagar os dados:

```bash
docker compose down
```

Para apagar também os volumes e os bancos de dados:

```bash
docker compose down -v
```

**Atenção:** o segundo comando remove os dados persistidos. Utilize somente quando quiser realmente reiniciar o ambiente do zero.

### Usuários de exemplo

Os usuários são criados na primeira inicialização quando `DADOS_EXEMPLO=1`.

Senha de todos: `Helpdesk2026`.

| Usuário | E-mail | Perfil |
|---|---|---|
| Admin TI | admin@empresa.com | Administrador |
| Carla Dias | carla@empresa.com | Técnico |
| Diego Rocha | diego@empresa.com | Técnico |
| Ana Souza | ana@empresa.com | Solicitante |
| Bruno Lima | bruno@empresa.com | Solicitante |

## 5. Funcionalidades e regras

O sistema mantém as principais funcionalidades da aplicação original:

- Login por e-mail e senha, com controle de acesso por perfil.
- Cadastro e consulta de usuários.
- Cadastro e consulta de equipamentos.
- Abertura de chamados com prioridade e equipamento opcional.
- Atribuição de chamados a técnicos.
- Alteração de status.
- Comentários nos chamados.
- Controle de prazo por SLA.
- Painel de acompanhamento.
- Notificações relacionadas aos chamados.

### Perfis de acesso

| Permissão | Solicitante | Técnico | Administrador |
|---|:---:|:---:|:---:|
| Abrir chamado | Sim | Sim | Sim |
| Ver chamados | Só os próprios | Todos | Todos |
| Comentar | Nos próprios | Em todos | Em todos |
| Atribuir e resolver | Não | Sim | Sim |
| Gerenciar usuários | Não | Não | Sim |
| Gerenciar inventário | Não | Sim | Sim |

### SLA

O prazo de atendimento varia de acordo com a prioridade:

| Prioridade | Prazo |
|---|---:|
| Crítica | 4 horas |
| Alta | 8 horas |
| Média | 24 horas |
| Baixa | 72 horas |

### Fluxo de status

```mermaid
stateDiagram-v2
    [*] --> aberto
    aberto --> em_atendimento
    em_atendimento --> resolvido
    resolvido --> fechado
    resolvido --> em_atendimento: Reabertura
```

Chamados resolvidos ou fechados não podem ser reatribuídos, e chamados fechados não recebem comentários.

![Painel](docs/02-painel.png)

## 6. Segurança

A migração preserva os principais mecanismos de segurança da aplicação original.

| Requisito | Implementação |
|---|---|
| Autenticação em todos os serviços | Usuários, Inventário e Chamados validam o JWT, incluindo assinatura e expiração. |
| Segredo fora do código | `JWT_SEGREDO` é carregado pelo `.env`. Os serviços recusam segredos menores que 32 caracteres. |
| Permissões por perfil | Cada serviço verifica as permissões do usuário conforme seu perfil. |
| Proteção dos chamados | O solicitante só consegue visualizar os próprios chamados. Acesso a chamado alheio retorna 404. |
| Repasse do token | Chamados envia o cabeçalho `Authorization` nas chamadas para Usuários e Inventário. |
| Exposição de portas | Apenas o Gateway publica a porta 8000. |
| Dados dos usuários | A listagem de usuários não devolve e-mails. |
| Proteção contra força bruta | Bloqueio temporário do login após cinco tentativas incorretas, com resposta HTTP 429. |
| Segurança dos contêineres | Usuário não privilegiado, sistema de arquivos somente leitura, `cap_drop` e `no-new-privileges`. |

Além disso, o Gateway possui cabeçalhos de segurança e limite de tamanho para o corpo das requisições.

## 7. Persistência dos dados

Cada microsserviço possui seu próprio banco SQLite, armazenado em um volume Docker independente.

| Volume | Banco | Serviço |
|---|---|---|
| `usuarios_dados` | `usuarios.db` | Usuários |
| `inventario_dados` | `inventario.db` | Inventário |
| `chamados_dados` | `chamados.db` | Chamados |

Essa separação evita que um serviço acesse diretamente o banco de outro. A comunicação entre eles acontece por HTTP.

Os dados continuam disponíveis após parar e iniciar os contêineres, desde que os volumes não sejam removidos.

## 8. Falhas e monitoramento

### Tratamento de falhas entre serviços

As chamadas de Chamados para Usuários e Inventário utilizam timeout de 5 segundos.

Quando um serviço não responde, não conecta ou apresenta uma falha inesperada, Chamados retorna **HTTP 503**, com uma mensagem clara sobre a indisponibilidade.

Quando o recurso solicitado não existe, a resposta é **HTTP 404**.

Com o Inventário fora do ar:

- Login, usuários e listagem de chamados continuam funcionando.
- Abrir chamado sem equipamento continua funcionando.
- Abrir chamado com equipamento retorna 503.
- Consultar a lista de ativos retorna 503.
- Ao iniciar novamente o Inventário, o sistema recupera o funcionamento sem precisar reiniciar os outros serviços.

Para reproduzir o teste:

```bash
docker compose stop inventario
```

Depois de verificar o comportamento, inicie novamente:

```bash
docker compose start inventario
```

### Saúde dos serviços

Todos os microsserviços possuem a rota `GET /saude`.

O Gateway também possui uma rota de saúde agregada:

```bash
curl http://localhost:8000/saude
```

- **HTTP 200:** todos os serviços estão online.
- **HTTP 503:** algum serviço está indisponível, e o Gateway informa qual apresenta problema.

## 9. Validações realizadas

Foram realizados testes manuais e automatizados para verificar o funcionamento da arquitetura e a preservação das regras de negócio.

### Validações funcionais e de segurança

- Inicialização dos quatro contêineres.
- Verificação da interface web e da rota de saúde.
- Login com os usuários de exemplo.
- Requisições sem token e com token inválido retornando 401.
- Verificação das permissões de solicitantes.
- Abertura, atribuição, resolução e fechamento de chamados.
- Testes de comentários, transições de status, painel e notificações.
- Indisponibilidade do Inventário, retorno de erro 503 e recuperação do serviço.

A suíte `tests/` pertence ao monólito original, com 36 testes aprovados antes da migração, conforme registrado em `docs/PLANO-MIGRACAO.md`.

![Chamado resolvido](docs/03-chamado-resolvido.png)

### Testes automatizados dos microsserviços

Foram implementados testes com `unittest` para os três serviços:

| Microsserviço | Testes aprovados |
|---|---:|
| Usuários | 3 |
| Inventário | 3 |
| Chamados | 3 |
| **Total** | **9** |

Os testes verificam rotas de saúde e respostas de autenticação das aplicações.

### Testes de integração

Também foi executada uma bateria de integração pelo API Gateway.

| Verificação | Resultado |
|---|---|
| Testes de integração | 17 aprovados |
| Falhas | 0 |
| Indisponibilidade do Inventário | Confirmada |
| Recuperação do Inventário | Confirmada |

O relatório da integração é gerado em `resultado-testes-integracao.csv`.

O script utilizado está em `scripts/testes-integracao.ps1`.

### Como executar os testes unitários

Os testes utilizam `unittest` e podem ser executados separadamente em cada microsserviço, no PowerShell:

```powershell
Push-Location services\usuarios
& ".venv\Scripts\python.exe" -m unittest discover -s tests -v
Pop-Location

Push-Location services\inventario
& ".venv\Scripts\python.exe" -m unittest discover -s tests -v
Pop-Location

Push-Location services\chamados
& ".venv\Scripts\python.exe" -m unittest discover -s tests -v
Pop-Location
```

A bateria de integração pode ser executada com:

```powershell
.\scripts\testes-integracao.ps1
```

O script gera o relatório `resultado-testes-integracao.csv` com os resultados da execução.

## 10. Decisões de projeto

| Decisão | Motivo | Contrapartida |
|---|---|---|
| API Gateway com roteamento por prefixo | Mantém um único ponto de entrada e permite que a tela continue usando os mesmos endereços. | O Gateway é um ponto único de falha. |
| JWT com segredo compartilhado (HS256) | Permite que cada serviço valide o token de forma independente. | O vazamento do segredo compromete todos os serviços. |
| Chamados valida o usuário pelo serviço de Usuários | Identifica usuários desativados ou com perfil alterado após a emissão do token. | Adiciona uma chamada HTTP e uma dependência entre serviços. |
| Um banco SQLite por serviço | Garante isolamento e autonomia dos dados. | Não existe integridade referencial direta entre serviços. |
| Notificações dentro de Chamados | Mantém a implementação mais simples para o escopo do projeto. | Notificações escalam junto com Chamados. |
| Comunicação síncrona por HTTP com timeout de 5 segundos | É simples e adequada ao escopo, com tratamento explícito de falhas. | Existe dependência temporal entre os serviços. |
| Erro de dependência retorna 503 e recurso inexistente retorna 404 | Permite diferenciar indisponibilidade de recurso não encontrado. | Não há retentativa automática. |
| Hardening dos contêineres | Reduz a superfície de ataque. | Restringe a escrita aos volumes e locais permitidos. |

## 11. Limitações conhecidas

- **Cobertura dos testes:** existem testes automatizados básicos para os três microsserviços e uma bateria de integração. A cobertura unitária ainda pode ser ampliada para contemplar mais regras de negócio e cenários de erro.
- **Notificações:** permanecem implementadas dentro do serviço de Chamados. Não foi implementada uma fila de eventos independente com Redis ou RabbitMQ.
- **Resiliência:** as chamadas HTTP possuem timeout e tratamento de falhas, mas não contam com retentativas automáticas.
- **Escalabilidade:** os serviços podem ser executados separadamente, mas o projeto não possui orquestração de produção ou balanceamento de carga.

---

**Repositório:** https://github.com/peddrocarvalho/helpdesk-microsservicos-pedro

**Disciplina:** Arquitetura de Software  
**Professor:** Filipe Cavalcante