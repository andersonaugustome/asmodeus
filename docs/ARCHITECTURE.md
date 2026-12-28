# Arquitetura

## Componentes

- `SharedModels`: contratos `Codable` e `Sendable` usados pelo agente e pelo app.
- `FirewallAgent`: daemon Swift que lê os logs do Apache, aplica o motor de regras, persiste estado no SQLite e bloqueia no `nftables`.
- `Asmodeus`: painel SwiftUI que só fala com o agente através de um túnel SSH.

## Túnel SSH

```
Mac (Asmodeus) 
  -> /usr/bin/ssh -N -L 127.0.0.1:<porta-local>:127.0.0.1:8787 fwpanel@servidor
  -> API Hummingbird do agente em 127.0.0.1:8787
```

A API recusa qualquer bind diferente de `127.0.0.1` ou `::1`. O UFW não abre a porta 8787. O usuário `fwpanel` só pode encaminhar `127.0.0.1:8787`.

O app guarda o token da API e a passphrase da chave no Keychain. A verificação de host usa o `known_hosts` do sistema (`StrictHostKeyChecking=yes`).

## Pipeline de um acesso

1. O tailer acompanha `access.log` e `error.log`, reabrindo o arquivo quando o inode muda ou o tamanho diminui (`logrotate`).
2. O parser extrai IP, rota, status e User-Agent.
3. O GeoIP resolve país, cidade, coordenadas e ASN nas bases GeoLite2 locais, com cache em memória.
4. O motor avalia whitelist, rate limit, brute force, rajada de status e assinaturas.
5. Em `dry_run`, a ação de ban vira alerta. Em `active`, o `nftables` insere o IP no set temporário ou permanente.
6. O evento vai para o SQLite e para o WebSocket `/v1/stream`.
7. O globo 3D desenha o arco da origem até a coordenada configurada do servidor.

## Feed Git

O repositório `rules-feed` publica `manifest.json` e arquivos por categoria. O agente clona ou atualiza um staging, valida schema e regex, e só então troca o checkout ativo. Falha de validação mantém o feed anterior.

Assinaturas do Git ficam em `signatures_feed`. Personalizações do painel ficam em `signatures_local` e `signature_overrides`. Um pull não apaga overrides.

## Limite do MVP

O `access.log` padrão não contém corpo POST. O mini-WAF inspeciona caminho, query string e User-Agent. Inspeção de corpo exige um formato de log adicional ou um módulo Apache, fora deste MVP.
