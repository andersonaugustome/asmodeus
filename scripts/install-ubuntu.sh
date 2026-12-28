#!/usr/bin/env bash
# Instalação completa do agente Asmodeus no Ubuntu.
# No repositório:
#   sudo bash scripts/install-ubuntu.sh
# Baixando só o script:
#   curl -fsSL -o /tmp/install-ubuntu.sh <url>
#   sudo bash /tmp/install-ubuntu.sh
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

ARCH="$(uname -m)"
case "${ARCH}" in
  x86_64|aarch64) ;;
  *)
    echo "Arquitetura não suportada: ${ARCH}"
    exit 1
    ;;
esac

ASMODEUS_REPO="${ASMODEUS_REPO:-https://github.com/andersonaugustome/asmodeus.git}"
ASMODEUS_REF="${ASMODEUS_REF:-main}"
ASMODEUS_SRC_DIR="${ASMODEUS_SRC_DIR:-/opt/asmodeus/src}"
TOKEN="$(openssl rand -hex 24 2>/dev/null || true)"
SWIFTLY_HOME_DIR="${SWIFTLY_HOME_DIR:-/opt/asmodeus/swiftly}"
export SWIFTLY_HOME_DIR
# swiftly no Linux não deriva o diretório de binários a partir de SWIFTLY_HOME_DIR.
# Sem SWIFTLY_BIN_DIR, o comando swift fica em $HOME/.local/share/swiftly/bin.
if [[ -z "${SWIFTLY_BIN_DIR:-}" && ! -f "${SWIFTLY_HOME_DIR}/config.json" && ! -x /root/.local/share/swiftly/bin/swift ]]; then
  SWIFTLY_BIN_DIR="${SWIFTLY_HOME_DIR}/bin"
  SWIFTLY_TOOLCHAINS_DIR="${SWIFTLY_TOOLCHAINS_DIR:-${SWIFTLY_HOME_DIR}/toolchains}"
  export SWIFTLY_BIN_DIR SWIFTLY_TOOLCHAINS_DIR
fi

find_swift_bin() {
  local candidate dir
  for candidate in \
    "${SWIFTLY_BIN_DIR:-}/swift" \
    "${SWIFTLY_HOME_DIR}/bin/swift" \
    /root/.local/share/swiftly/bin/swift \
    "${HOME}/.local/share/swiftly/bin/swift"
  do
    if [[ "${candidate}" != "/swift" && -x "${candidate}" ]]; then
      printf '%s\n' "${candidate}"
      return 0
    fi
  done

  # O swiftly pode instalar o compilador no toolchain sem deixar o atalho swift no PATH.
  for dir in \
    "${SWIFTLY_TOOLCHAINS_DIR:-}" \
    "${SWIFTLY_HOME_DIR}/toolchains" \
    /root/.local/share/swiftly/toolchains \
    "${HOME}/.local/share/swiftly/toolchains"
  do
    [[ -n "${dir}" && -d "${dir}" ]] || continue
    candidate="$(find "${dir}" -path '*/usr/bin/swift' -type f -executable 2>/dev/null | sort | tail -n 1)"
    if [[ -n "${candidate}" && -x "${candidate}" ]]; then
      printf '%s\n' "${candidate}"
      return 0
    fi
  done
  return 1
}

expose_swift() {
  local env_file swift_bin
  for env_file in \
    "${SWIFTLY_HOME_DIR}/env.sh" \
    /root/.local/share/swiftly/env.sh \
    "${HOME}/.local/share/swiftly/env.sh"
  do
    if [[ -f "${env_file}" ]]; then
      # shellcheck disable=SC1090
      . "${env_file}"
    fi
  done
  export PATH="/usr/local/bin:${SWIFTLY_HOME_DIR}/bin:/root/.local/share/swiftly/bin:${HOME}/.local/share/swiftly/bin:${PATH}"
  if [[ -n "${SWIFTLY_BIN_DIR:-}" ]]; then
    export PATH="${SWIFTLY_BIN_DIR}:${PATH}"
  fi
  if swift_bin="$(find_swift_bin)"; then
    export PATH="$(dirname "${swift_bin}"):${PATH}"
  fi
  hash -r
}

expose_swift

is_source_tree() {
  local dir="$1"
  [[ -f "${dir}/Package.swift" && -d "${dir}/rules-feed" && -f "${dir}/deploy/config.example.json" && -f "${dir}/deploy/firewall-agent.service" ]]
}

local_source_root() {
  local script_path="" script_dir="" parent=""
  if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
    script_path="$(readlink -f "${BASH_SOURCE[0]}")"
    script_dir="$(cd "$(dirname "${script_path}")" && pwd)"
    if is_source_tree "${script_dir}"; then
      printf '%s\n' "${script_dir}"
      return
    fi
    parent="$(cd "${script_dir}/.." && pwd)"
    if is_source_tree "${parent}"; then
      printf '%s\n' "${parent}"
      return
    fi
  fi
  if is_source_tree "$(pwd)"; then
    pwd
  fi
}

git_auth() {
  local token="${GITHUB_TOKEN:-${GH_TOKEN:-}}"
  if [[ -n "${token}" ]]; then
    git -c "http.extraHeader=AUTHORIZATION: bearer ${token}" "$@"
  else
    git "$@"
  fi
}

fetch_source() {
  echo "==> Baixando o código do Asmodeus"
  install -d -m 0755 /opt/asmodeus
  if [[ -d "${ASMODEUS_SRC_DIR}/.git" ]]; then
    if ! git_auth -C "${ASMODEUS_SRC_DIR}" fetch --depth 1 origin "${ASMODEUS_REF}"; then
      echo "Não foi possível atualizar ${ASMODEUS_SRC_DIR}."
      echo "Se o repositório for privado, exporte GITHUB_TOKEN com permissão de leitura."
      exit 1
    fi
    git -C "${ASMODEUS_SRC_DIR}" checkout -f FETCH_HEAD
  else
    rm -rf "${ASMODEUS_SRC_DIR}"
    if ! git_auth clone --branch "${ASMODEUS_REF}" --depth 1 "${ASMODEUS_REPO}" "${ASMODEUS_SRC_DIR}"; then
      echo "Não foi possível baixar ${ASMODEUS_REPO}."
      echo "Se o repositório for privado, exporte GITHUB_TOKEN com permissão de leitura."
      exit 1
    fi
  fi
  if ! is_source_tree "${ASMODEUS_SRC_DIR}"; then
    echo "O código baixado está incompleto em ${ASMODEUS_SRC_DIR}."
    exit 1
  fi
}

echo "==> Dependências para obter o instalador"
apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y \
  ca-certificates \
  curl \
  git \
  openssl

ROOT_DIR="$(local_source_root || true)"
if [[ -z "${ROOT_DIR}" ]]; then
  fetch_source
  ROOT_DIR="${ASMODEUS_SRC_DIR}"
else
  echo "==> Usando o código em ${ROOT_DIR}"
fi

if [[ -z "${TOKEN}" ]]; then
  TOKEN="$(openssl rand -hex 24)"
fi

echo "==> Dependências do sistema"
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

case "${VERSION_ID}" in
  22.04)
    DEBIAN_FRONTEND=noninteractive apt-get install -y libgcc-11-dev libstdc++-11-dev
    ;;
  24.04)
    DEBIAN_FRONTEND=noninteractive apt-get install -y libgcc-13-dev libstdc++-13-dev
    ;;
  26.04)
    DEBIAN_FRONTEND=noninteractive apt-get install -y libgcc-15-dev libstdc++-15-dev
    ;;
  *)
    if apt-cache show libgcc-13-dev >/dev/null 2>&1; then
      DEBIAN_FRONTEND=noninteractive apt-get install -y libgcc-13-dev libstdc++-13-dev
    elif apt-cache show libgcc-11-dev >/dev/null 2>&1; then
      DEBIAN_FRONTEND=noninteractive apt-get install -y libgcc-11-dev libstdc++-11-dev
    fi
    ;;
esac

download_geolite_edition() {
  local edition="$1" destination="$2"
  local work archive database
  work="$(mktemp -d)"
  echo "==> Baixando ${edition}"
  if ! curl -fsSL -u "${MAXMIND_ACCOUNT_ID}:${MAXMIND_LICENSE_KEY}" \
    -o "${work}/database.tar.gz" \
    "https://download.maxmind.com/geoip/databases/${edition}/download?suffix=tar.gz"; then
    rm -rf "${work}"
    echo "Não foi possível baixar ${edition}."
    return 1
  fi
  tar -xzf "${work}/database.tar.gz" -C "${work}"
  database="$(find "${work}" -name "${edition}.mmdb" -print | head -n 1)"
  if [[ -z "${database}" ]]; then
    rm -rf "${work}"
    echo "O pacote ${edition} não contém ${edition}.mmdb."
    return 1
  fi
  install -o firewall-agent -g firewall-agent -m 0640 "${database}" "${destination}"
  rm -rf "${work}"
}

install_geolite() {
  if [[ -z "${MAXMIND_ACCOUNT_ID:-}" || -z "${MAXMIND_LICENSE_KEY:-}" ]]; then
    echo "GeoIP: defina MAXMIND_ACCOUNT_ID e MAXMIND_LICENSE_KEY para baixar GeoLite2 na instalação."
    return 0
  fi
  download_geolite_edition GeoLite2-City /var/lib/firewall-agent/GeoLite2-City.mmdb || true
  download_geolite_edition GeoLite2-ASN /var/lib/firewall-agent/GeoLite2-ASN.mmdb || true
}

install_swift_runtime() {
  local libswift bin_dir lib
  libswift="$(find /root/.local/share/swiftly/toolchains "${SWIFTLY_HOME_DIR}/toolchains" "${HOME}/.local/share/swiftly/toolchains" -name libswiftCore.so -print 2>/dev/null | sort | tail -n 1)"
  if [[ -z "${libswift}" ]]; then
    echo "Bibliotecas do Swift não foram encontradas."
    exit 1
  fi
  bin_dir="$(dirname "${libswift}")"
  echo "==> Instalando bibliotecas do Swift em /usr/local/lib/asmodeus"
  install -d -m 0755 /usr/local/lib/asmodeus
  # O serviço roda como firewall-agent e não consegue ler o toolchain dentro de /root.
  while IFS= read -r lib; do
    cp -a "${lib}" /usr/local/lib/asmodeus/
  done < <(find "${bin_dir}" -maxdepth 1 -name '*.so*' -print)
  printf '%s\n' /usr/local/lib/asmodeus > /etc/ld.so.conf.d/asmodeus-swift.conf
  ldconfig
}

install_swift_if_needed() {
  local swift_bin=""
  expose_swift
  if swift_bin="$(find_swift_bin)" && "${swift_bin}" --version >/dev/null 2>&1; then
    echo "==> Swift já instalado: $("${swift_bin}" --version | head -n 1)"
    return
  fi

  echo "==> Instalando o toolchain Swift com swiftly"
  local work swiftly_bin=""
  work="$(mktemp -d)"
  curl -fsSL -o "${work}/swiftly.tar.gz" "https://download.swift.org/swiftly/linux/swiftly-${ARCH}.tar.gz"
  tar -xzf "${work}/swiftly.tar.gz" -C "${work}"
  if "${work}/swiftly" init --help 2>&1 | grep -q -- "--assume-yes"; then
    "${work}/swiftly" init --assume-yes --quiet-shell-followup
  else
    "${work}/swiftly" init --quiet-shell-followup
  fi
  rm -rf "${work}"

  expose_swift
  if ! swift_bin="$(find_swift_bin)"; then
    for swiftly_bin in \
      /root/.local/share/swiftly/bin/swiftly \
      "${SWIFTLY_HOME_DIR}/bin/swiftly" \
      "${HOME}/.local/share/swiftly/bin/swiftly"
    do
      if [[ -x "${swiftly_bin}" ]]; then
        echo "==> Instalando o toolchain com ${swiftly_bin}"
        "${swiftly_bin}" install latest --use
        break
      fi
    done
    expose_swift
  fi

  if ! swift_bin="$(find_swift_bin)"; then
    echo "Swift não ficou disponível depois da instalação."
    echo "Binários encontrados:"
    find /root/.local/share/swiftly "${SWIFTLY_HOME_DIR}" /opt/asmodeus -name swift -o -name swiftly 2>/dev/null | head -n 40 || true
    exit 1
  fi
  if ! "${swift_bin}" --version >/dev/null 2>&1; then
    echo "O comando swift foi encontrado em ${swift_bin}, mas não executou."
    "${swift_bin}" --version || true
    exit 1
  fi
  export PATH="$(dirname "${swift_bin}"):${PATH}"
  hash -r
  echo "==> $("${swift_bin}" --version | head -n 1)"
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
install_swift_runtime

echo "==> Usuários e diretórios"
id -u firewall-agent >/dev/null 2>&1 || useradd --system --home /var/lib/firewall-agent --shell /usr/sbin/nologin firewall-agent
id -u fwpanel >/dev/null 2>&1 || useradd --create-home --shell /usr/sbin/nologin fwpanel
install -d -o fwpanel -g fwpanel -m 0700 /home/fwpanel/.ssh
touch /home/fwpanel/.ssh/authorized_keys
chown fwpanel:fwpanel /home/fwpanel/.ssh/authorized_keys
chmod 0600 /home/fwpanel/.ssh/authorized_keys

install -d -o firewall-agent -g firewall-agent -m 0750 /var/lib/firewall-agent
# Um processo iniciado como root deixa o SQLite sem escrita para o serviço.
chown -R firewall-agent:firewall-agent /var/lib/firewall-agent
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

install_geolite

systemctl daemon-reload
systemctl enable --now firewall-agent
systemctl restart firewall-agent
systemctl reload ssh || systemctl reload sshd || true

echo
echo "Asmodeus instalado em dry-run, escutando somente 127.0.0.1:8787."
echo "Token da API: $(python3 -c 'import json; print(json.load(open("/etc/firewall-agent/config.json"))["apiToken"])' 2>/dev/null || awk -F'"' '/apiToken/ {print $4}' /etc/firewall-agent/config.json)"
if [[ -f /var/lib/firewall-agent/GeoLite2-City.mmdb ]]; then
  echo "GeoIP: GeoLite2-City.mmdb instalada."
else
  echo "GeoIP: rode de novo com MAXMIND_ACCOUNT_ID e MAXMIND_LICENSE_KEY, ou copie GeoLite2-City.mmdb para /var/lib/firewall-agent/."
fi
echo "Painel: use a chave pública em /home/fwpanel/.ssh/authorized_keys ou defina uma senha com: passwd fwpanel"
