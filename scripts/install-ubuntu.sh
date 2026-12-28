#!/usr/bin/env bash
# Instalação completa do agente Asmodeus no Ubuntu.
# Uso, na raiz do repositório:
#   sudo bash scripts/install-ubuntu.sh
set -euo pipefail

if [[ "${EUID}" -ne 0 ]]; then
  echo "Execute como root: sudo bash scripts/install-ubuntu.sh"
  exit 1
fi

if [[ ! -f /etc/os-release ]]; then
  echo "Este instalador é para Ubuntu."
  exit 1
fi
# shellcheck disable=SC1091
. /etc/os-release
if [[ "${ID}" != "ubuntu" ]]; then
  echo "Sistema detectado: ${ID}. Use Ubuntu."
  exit 1
fi

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ARCH="$(uname -m)"
case "${ARCH}" in
  x86_64|aarch64) ;;
  *)
    echo "Arquitetura não suportada: ${ARCH}"
    exit 1
    ;;
esac

TOKEN="$(openssl rand -hex 24)"
SWIFTLY_HOME_DIR="${SWIFTLY_HOME_DIR:-/opt/asmodeus/swiftly}"
export SWIFTLY_HOME_DIR
export PATH="/usr/local/bin:${SWIFTLY_HOME_DIR}/bin:${PATH}"

echo "==> Dependências do sistema"
apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y \
  binutils \
  ca-certificates \
  curl \
  git \
  gnupg2 \
  libc6-dev \
  libcurl4-openssl-dev \
  libedit2 \
  libncurses-dev \
  libpython3-dev \
  libsqlite3-dev \
  libxml2-dev \
  libz3-dev \
  nftables \
  openssl \
  pkg-config \
  sqlite3 \
  tzdata \
  unzip \
  zip \
  zlib1g-dev

if apt-cache show libgcc-13-dev >/dev/null 2>&1; then
  DEBIAN_FRONTEND=noninteractive apt-get install -y libgcc-13-dev libstdc++-13-dev
elif apt-cache show libgcc-14-dev >/dev/null 2>&1; then
  DEBIAN_FRONTEND=noninteractive apt-get install -y libgcc-14-dev libstdc++-14-dev
fi

install_swift_if_needed() {
  if command -v swift >/dev/null 2>&1; then
    echo "==> Swift já instalado: $(swift --version | head -n 1)"
    return
  fi

  echo "==> Instalando o toolchain Swift com swiftly"
  local work
  work="$(mktemp -d)"
  curl -fsSL -o "${work}/swiftly.tar.gz" "https://download.swift.org/swiftly/linux/swiftly-${ARCH}.tar.gz"
  tar -xzf "${work}/swiftly.tar.gz" -C "${work}"
  if "${work}/swiftly" init --help 2>&1 | grep -q -- "--assume-yes"; then
    "${work}/swiftly" init --assume-yes --quiet-shell-followup
  else
    "${work}/swiftly" init --quiet-shell-followup
  fi
  rm -rf "${work}"

  if [[ -f "${SWIFTLY_HOME_DIR}/env.sh" ]]; then
    # shellcheck disable=SC1091
    . "${SWIFTLY_HOME_DIR}/env.sh"
  fi
  hash -r
  if ! command -v swift >/dev/null 2>&1; then
    echo "Swift não ficou disponível depois da instalação."
    exit 1
  fi
  echo "==> $(swift --version | head -n 1)"
}

install_swift_if_needed

echo "==> Compilando firewall-agent"
cd "${ROOT_DIR}"
swift build -c release --product firewall-agent

BIN=""
for candidate in \
  "${ROOT_DIR}/.build/release/firewall-agent" \
  "${ROOT_DIR}/.build/out/Products/Release/firewall-agent"
do
  if [[ -x "${candidate}" ]]; then
    BIN="${candidate}"
    break
  fi
done
if [[ -z "${BIN}" ]]; then
  echo "Binário firewall-agent não foi gerado."
  exit 1
fi
install -m 0755 "${BIN}" /usr/local/bin/firewall-agent

echo "==> Usuários e diretórios"
id -u firewall-agent >/dev/null 2>&1 || useradd --system --home /var/lib/firewall-agent --shell /usr/sbin/nologin firewall-agent
id -u fwpanel >/dev/null 2>&1 || useradd --create-home --shell /usr/sbin/nologin fwpanel
install -d -o fwpanel -g fwpanel -m 0700 /home/fwpanel/.ssh
touch /home/fwpanel/.ssh/authorized_keys
chown fwpanel:fwpanel /home/fwpanel/.ssh/authorized_keys
chmod 0600 /home/fwpanel/.ssh/authorized_keys

install -d -o firewall-agent -g firewall-agent -m 0750 /var/lib/firewall-agent
install -d -o root -g firewall-agent -m 0750 /etc/firewall-agent
install -d -m 0755 /usr/local/share/firewall-agent
rm -rf /usr/local/share/firewall-agent/rules-feed
cp -a "${ROOT_DIR}/rules-feed" /usr/local/share/firewall-agent/rules-feed

if [[ ! -f /etc/firewall-agent/config.json ]]; then
  sed "s/TROQUE-POR-UM-TOKEN-LONGO-E-ALEATORIO/${TOKEN}/" "${ROOT_DIR}/deploy/config.example.json" > /etc/firewall-agent/config.json
  chown root:firewall-agent /etc/firewall-agent/config.json
  chmod 0640 /etc/firewall-agent/config.json
  echo "Token da API gerado."
else
  echo "Configuração existente preservada em /etc/firewall-agent/config.json"
fi

install -m 0644 "${ROOT_DIR}/deploy/firewall-agent.service" /etc/systemd/system/firewall-agent.service
install -m 0644 "${ROOT_DIR}/deploy/sshd-fwpanel.conf" /etc/ssh/sshd_config.d/fwpanel.conf

if command -v ufw >/dev/null 2>&1; then
  ufw allow OpenSSH
  ufw allow 80/tcp
  ufw allow 443/tcp
  ufw --force enable
fi

systemctl daemon-reload
systemctl enable --now firewall-agent
systemctl reload ssh || systemctl reload sshd || true

echo
echo "Asmodeus instalado em dry-run, escutando somente 127.0.0.1:8787."
echo "Token da API: $(python3 -c 'import json; print(json.load(open("/etc/firewall-agent/config.json"))["apiToken"])' 2>/dev/null || awk -F'"' '/apiToken/ {print $4}' /etc/firewall-agent/config.json)"
echo "GeoIP: copie GeoLite2-City.mmdb e GeoLite2-ASN.mmdb para /var/lib/firewall-agent/ e reinicie o serviço."
echo "Painel: cadastre a chave pública em /home/fwpanel/.ssh/authorized_keys."
