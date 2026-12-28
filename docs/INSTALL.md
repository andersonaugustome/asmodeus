# Instalação e teste seguro

## 1. Instalar no Ubuntu

Baixe só o instalador. Ele obtém o código, instala as dependências, instala o Swift se ainda não existir, compila o agente, cria o serviço `systemd` e sobe em `dry_run`. A API fica somente em `127.0.0.1:8787`.

```bash
curl -fsSL -o /tmp/install-ubuntu.sh https://raw.githubusercontent.com/andersonaugustome/asmodeus/main/scripts/install-ubuntu.sh
sudo bash /tmp/install-ubuntu.sh
```

Na raiz do repositório, o mesmo instalador roda com `sudo bash scripts/install-ubuntu.sh` ou `sudo bash install.sh`.

## 2. GeoIP local

Crie uma conta MaxMind, baixe `GeoLite2-City.mmdb` e `GeoLite2-ASN.mmdb` e copie para `/var/lib/firewall-agent/`. Reinicie o serviço. Sem essas bases o agente continua protegendo, mas o globo não recebe coordenadas.

## 3. SSH restrito

No Mac:

```bash
ssh-keygen -t ed25519 -f ~/.ssh/fwpanel_capturame -C firewall-manager
```

No servidor, instale a chave pública em `/home/fwpanel/.ssh/authorized_keys` no formato de `deploy/authorized_keys.example`. Confirme a host key na primeira conexão manual:

```bash
ssh -i ~/.ssh/fwpanel_capturame -p 22 fwpanel@capturame.com.br
```

A porta 8787 não deve aparecer no UFW.

## 4. Repositório de assinaturas

Publique a pasta `rules-feed` em um repositório Git. No painel, informe a URL e a branch e use **Atualizar do Git**. Repositório privado pode usar chave SSH do agente ou token; o token fica no SQLite do servidor, não no app.

## 5. Painel macOS

Abra `Asmodeus.xcodeproj`. Cadastre `capturame.com.br`, usuário `fwpanel`, a chave privada e o token de `/etc/firewall-agent/config.json`. Conecte. O indicador SSH deve ficar **Conectado** e o agente **online** ou **degraded** enquanto o GeoIP ou o dry-run estiverem pendentes.

## 6. Teste em dry-run

No servidor, acrescente uma linha sintética ao log ou faça uma requisição de laboratório para `/.env`. O live feed deve mostrar a assinatura `path.env`. O modo continua `dry_run` até existir um IP administrativo na whitelist e o operador mudar o modo no painel.

Só então altere para **Ativo**. A whitelist de sistema já contém loopback. Inclua o IP público de administração antes de ativar, para não perder o SSH.

## 7. Desenvolvimento no Mac

```bash
./scripts/run-dev-agent.sh
```

O agente de desenvolvimento também escuta apenas `127.0.0.1:8787` e usa backend de simulação, porque o macOS não aplica `nftables`.
