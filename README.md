# Asmodeus

Firewall e mini-WAF em Swift para Apache + Laravel, com agente autônomo no Ubuntu e painel macOS via SSH.

- Arquitetura: `docs/ARCHITECTURE.md`
- Instalação e dry-run: `docs/INSTALL.md`
- Assinaturas: `rules-feed/`
- App: `Asmodeus.xcodeproj`

No Ubuntu, um comando instala o agente:

```bash
sudo bash scripts/install-ubuntu.sh
```

No Mac, para desenvolvimento:

```bash
swift build --product firewall-agent
swift test
./scripts/run-dev-agent.sh
```

O agente nunca escuta fora de `127.0.0.1`. O painel alcança a API somente pelo túnel SSH.
