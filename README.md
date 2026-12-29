<p align="center">
  <img src="docs/images/icon.png" width="96" alt="Ícone do Asmodeus">
</p>

# Asmodeus

Firewall e mini-WAF em Swift para Ubuntu com Apache e Laravel. O agente lê os logs, aplica as regras e bloqueia no `nftables`. O painel no Mac conversa com o servidor só por um túnel SSH. A API fica em `127.0.0.1:8787` e não abre na internet.

O instalador sobe o agente em `dry_run`. Nesse modo as regras só registram. O bloqueio real começa depois que o IP de administração entra na whitelist e o modo muda para **Ativo**.

## O painel

O painel atualiza sozinho a cada 60 segundos e mostra CPU e memória do servidor.

### Globo

Centro de operação: requisições, bloqueios, bans ativos, modo, mapa de origens e países.

![Globo do Asmodeus](docs/images/globo.png)

### Live Feed

Cada acesso recente, com IP, rota, regra e ação. Use os filtros do globo quando quiser ver só ataques ou só bloqueios.

![Live Feed](docs/images/feed.png)

### Logs

Lê o `access.log` e o `error.log` atuais do Apache. Dá para buscar por IP, rota, status, User-Agent ou texto da linha, filtrar 404 e 403, ver as rotas e os IPs que mais geram esses erros nas últimas 24 horas e banir um IP a partir da linha ou do ranking.

### IPs

Três listas no mesmo lugar:

- **IPs banidos**, com busca por IP, motivo ou regra, e filtro de temporários ou permanentes.
- **Países permitidos**. Lista vazia libera todos. Com países na lista, só esses acessam. A whitelist continua passando.
- **Whitelist**. Coloque aqui o IP de quem administra o servidor antes de ativar o bloqueio.

![Gestão de IPs](docs/images/ips.png)

### Regras

Liga ou desliga cada regra, escolhe a ação e ajusta limiar, janela e tempo de ban. O modo e o ban padrão ficam no topo. **Salvar modo e limites globais** grava essa parte. **Aplicar** grava a regra da linha.

![Regras](docs/images/regras.png)

### Assinaturas

O feed Git traz os padrões, como `/.env`, `/.git` e rotas do Laravel. Dá para testar uma URL localmente e desativar uma assinatura sem apagar o feed.

![Assinaturas](docs/images/assinaturas.png)

### Servidores

Cadastre o host, a porta SSH, o usuário e a autenticação por chave ou por senha. A senha e o token da API ficam no Keychain do Mac. Campo em branco, na edição, mantém o valor atual.

![Servidores](docs/images/servidores.png)

## Instalar no Ubuntu

No servidor:

```bash
curl -fsSL -o /tmp/install-ubuntu.sh https://raw.githubusercontent.com/andersonaugustome/asmodeus/main/scripts/install-ubuntu.sh
sudo bash /tmp/install-ubuntu.sh
```

Se o repositório já estiver no servidor:

```bash
sudo bash scripts/install-ubuntu.sh
```

O instalador imprime o **Token da API**. Guarde esse valor. Ele também fica no servidor:

```bash
sudo awk -F'"' '/apiToken/ {print $4}' /etc/firewall-agent/config.json
```

Para o globo mostrar país e cidade, baixe o GeoLite2 na mesma instalação. A conta MaxMind é gratuita:

```bash
sudo MAXMIND_ACCOUNT_ID=seu-id MAXMIND_LICENSE_KEY=sua-chave bash /tmp/install-ubuntu.sh
```

Sem o GeoIP o agente protege do mesmo jeito. O mapa é que fica sem coordenadas.

## Liberar o SSH do painel

O usuário do túnel é `fwpanel`. Ele não ganha shell e só encaminha `127.0.0.1:8787`.

Senha:

```bash
sudo passwd fwpanel
```

Chave, no Mac:

```bash
ssh-keygen -t ed25519 -f ~/.ssh/fwpanel_exemplo -C firewall-manager
```

No servidor, coloque a chave pública em `/home/fwpanel/.ssh/authorized_keys`. Na primeira conexão, confirme a host key:

```bash
ssh -i ~/.ssh/fwpanel_exemplo -p 22 fwpanel@seu-servidor
```

Use a porta SSH real do servidor se ela não for 22. Não abra a porta 8787 no firewall.

## Abrir o painel no Mac

É preciso Xcode e macOS com SwiftUI.

```bash
open Asmodeus.xcodeproj
```

Rode o scheme **Asmodeus**. Depois:

1. Em **Servidores**, clique em **Novo**.
2. Informe nome, host, porta SSH e usuário `fwpanel`.
3. Escolha **Senha SSH** ou **Chave SSH**.
4. Cole o token da API. A porta do agente fica `8787`.
5. Salve e clique em **Conectar**.

O rodapé deve mostrar **SSH Conectado** e o agente **online**. **degraded** aparece enquanto o GeoIP ainda não está no servidor ou o modo ainda é dry-run.

## Colocar em produção

1. Em **IPs**, adicione na whitelist o IP público de quem administra o servidor, com `/32`.
2. Deixe uma requisição de teste, por exemplo `/.env`, aparecer no Live Feed.
3. Em **Regras**, mude o modo para **Ativo** e clique em **Salvar modo e limites globais**.

A whitelist de sistema já inclui o loopback. Sem o IP de administração na lista, um ban pode cortar o seu próprio SSH.

## Uso do dia a dia

- Banir um IP: em **IPs**, informe o endereço e use **Ban permanente**. Também dá para banir pela aba **Logs**.
- Consultar 404 e 403: em **Logs**, filtre o status ou use a busca no `access.log` e no `error.log`.
- Liberar um IP banido: **Desbanir**.
- Permitir só alguns países: busque o país, escolha na lista e clique em **Permitir**.
- Acompanhar falha de login SSH: a regra **Erros de login SSH** já vem na tela de regras.
- Atualizar assinaturas: em **Assinaturas**, informe a URL do repositório e use **Atualizar do Git**. A pasta `rules-feed/` deste projeto é o feed.

O agente relê `access.log`, `error.log` e `auth.log`. Ele inspeciona caminho, query string e User-Agent. O corpo do POST não entra no `access.log` padrão.

## Desenvolvimento

```bash
swift build --product firewall-agent
swift test
./scripts/run-dev-agent.sh
```

O agente de desenvolvimento também escuta só `127.0.0.1:8787`. No Mac ele simula o bloqueio, porque o `nftables` é do Linux.

## Mais detalhes

- Instalação, dry-run e GeoIP: [docs/INSTALL.md](docs/INSTALL.md)
- Túnel, pipeline e feed: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)
- Assinaturas: [rules-feed/](rules-feed/)
