#!/bin/bash
# bind9_recursive_setup.sh
# Uso: sudo bash bind9_recursive_setup.sh
set -euo pipefail

ROOT_HINTS_URL="https://www.internic.net/domain/named.root"
BIND_CONF_DIR="/etc/bind"
ROOT_HINTS_FILE="${BIND_CONF_DIR}/db.root"
BACKUP_DIR="/etc/bind-backup-$(date +%Y%m%d%H%M%S)"
LOG_FILE="/var/log/bind-root-hints-test.log"

echo "==> Instalando dependências..."
apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y bind9 bind9utils dnsutils curl cron

echo "==> Backup da configuração original..."
mkdir -p "${BACKUP_DIR}"
cp -a "${BIND_CONF_DIR}/." "${BACKUP_DIR}/"

echo "==> Baixando root hints..."
curl -fsSL "${ROOT_HINTS_URL}" -o "${ROOT_HINTS_FILE}"
chown root:bind "${ROOT_HINTS_FILE}"
chmod 0644 "${ROOT_HINTS_FILE}"

echo "==> Escrevendo named.conf.options..."
cat > ${BIND_CONF_DIR}/named.conf.options <<'EOF';
options {
        directory "/var/cache/bind";

        recursion yes;
        allow-recursion { localnets; 127.0.0.1; ::1; };
        allow-query { any; };

        rate-limit {
                responses-per-second 5;
                window 5;
        };

        dnssec-validation auto;
        root-hints "db.root";

        listen-on port 53 { any; };
        listen-on-v6 { any; };

        max-cache-ttl 86400;
        max-ncache-ttl 3600;
};
EOF

echo "==> Testando configuração..."
named-checkconf -z ${BIND_CONF_DIR}/named.conf

echo "==> Reiniciando bind9..."
systemctl restart bind9
systemctl enable bind9

echo "==> Criando script auxiliar de atualização dos root-hints..."
cat > /usr/local/bin/update-root-hints.sh <<EOF
#!/bin/bash
set -e
ROOT_HINTS_URL="${ROOT_HINTS_URL}"
ROOT_HINTS_FILE="${ROOT_HINTS_FILE}"
LOG_FILE="${LOG_FILE}"

curl -fsSL "\$ROOT_HINTS_URL" -o "\$ROOT_HINTS_FILE"
chown root:bind "\$ROOT_HINTS_FILE"
chmod 0644 "\$ROOT_HINTS_FILE"

systemctl reload bind9

# Teste simples: resolver www.example.com e raiz
{
  echo "===== \$(date) ====="
  dig @127.0.0.1 www.example.com +short || echo "Falha em resolver example.com"
  dig @127.0.0.1 . NS +short || echo "Falha em resolver raiz"
  echo
} >> "\$LOG_FILE"
EOF

chmod +x /usr/local/bin/update-root-hints.sh

echo "==> Agendando cron semanal (domingo 04:00)..."
(crontab -l 2>/dev/null; echo "0 4 * * 0 /usr/local/bin/update-root-hints.sh") | crontab -

echo "==> Executando teste inicial..."
/usr/local/bin/update-root-hints.sh

echo "==> Concluído!"
echo "Backups: ${BACKUP_DIR}"
echo "Root hints: ${ROOT_HINTS_FILE}"
echo "Logs de teste: ${LOG_FILE}"
