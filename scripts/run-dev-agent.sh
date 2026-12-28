#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DEV_DIR="${ROOT_DIR}/var/dev"
mkdir -p "${DEV_DIR}"
touch "${DEV_DIR}/access.log" "${DEV_DIR}/error.log"

cat > "${DEV_DIR}/config.json" <<EOF
{
  "bindHost": "127.0.0.1",
  "port": 8787,
  "apiToken": "dev-token-com-mais-de-24-chars",
  "databasePath": "${DEV_DIR}/agent.sqlite",
  "accessLogPath": "${DEV_DIR}/access.log",
  "errorLogPath": "${DEV_DIR}/error.log",
  "geoCityDatabasePath": "${DEV_DIR}/GeoLite2-City.mmdb",
  "geoASNDatabasePath": "${DEV_DIR}/GeoLite2-ASN.mmdb",
  "feedCheckoutPath": "${DEV_DIR}/rules-feed",
  "bundledFeedPath": "${ROOT_DIR}/rules-feed",
  "operatingMode": "dry_run",
  "nftTable": "ns_fw",
  "serverLatitude": -23.5505,
  "serverLongitude": -46.6333,
  "serverLabel": "dev-local",
  "adminWhitelist": ["203.0.113.10"],
  "feedRepositoryURL": "${ROOT_DIR}/rules-feed",
  "feedBranch": "main",
  "feedSyncIntervalSeconds": 3600,
  "eventRetention": 5000,
  "defaultTempBanSeconds": 900
}
EOF

cd "${ROOT_DIR}"
swift build --product firewall-agent
exec "${ROOT_DIR}/.build/debug/firewall-agent" --config "${DEV_DIR}/config.json"
