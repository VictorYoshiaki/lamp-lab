#!/usr/bin/env bash
# Provisiona a VM db01: MariaDB acessivel somente pela VM web01.
#
# Uso (na VM db01, dentro do repositorio clonado):
#   sudo ./scripts/provision-db.sh
#
# Variaveis que voce pode sobrescrever:
#   DB_BIND_IP   IP da db01 na rede host-only       (padrao 192.168.56.20)
#   WEB_IP       IP da web01, unica que acessa 3306 (padrao 192.168.56.10)
#   ADMIN_NET    rede que pode acessar SSH           (padrao 192.168.56.0/24)
#   DB_NAME / DB_USER                                (padrao lampapp)
#   DB_PASS      senha do usuario da aplicacao       (padrao: gerada aleatoria)
#
# Exemplo: sudo DB_PASS='minhaSenhaForte' ./scripts/provision-db.sh
set -Eeuo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib/common.sh
. "$REPO_DIR/scripts/lib/common.sh"
trap 'on_error $LINENO "$BASH_COMMAND"' ERR

DB_BIND_IP=${DB_BIND_IP:-192.168.56.20}
WEB_IP=${WEB_IP:-192.168.56.10}
ADMIN_NET=${ADMIN_NET:-192.168.56.0/24}
DB_NAME=${DB_NAME:-lampapp}
DB_USER=${DB_USER:-lampapp}
SECRET_FILE=/root/lampapp-db.secret

require_root
require_debian

# Confere se o IP de bind existe nesta VM (evita MariaDB que nao sobe)
if [[ $(ip -4 -o addr show) != *" ${DB_BIND_IP}/"* ]]; then
  die "o IP ${DB_BIND_IP} nao esta configurado nesta VM. Configure a rede (docs/01) antes."
fi

# Validacao simples dos nomes para evitar SQL injetado por engano
[[ $DB_NAME =~ ^[a-zA-Z0-9_]+$ ]] || die "DB_NAME invalido"
[[ $DB_USER =~ ^[a-zA-Z0-9_]+$ ]] || die "DB_USER invalido"

# ---------------------------------------------------------------- base
base_setup
apt_install mariadb-server mariadb-client
ok "MariaDB instalado: $(mariadb --version | awk '{print $5}' | tr -d ,)"

# ---------------------------------------------------------------- config
tmp_cnf=$(mktemp)
sed "s/__DB_BIND_IP__/${DB_BIND_IP}/" "$REPO_DIR/config/mariadb/60-lampapp.cnf" > "$tmp_cnf"
if install_file "$tmp_cnf" /etc/mysql/mariadb.conf.d/60-lampapp.cnf; then
  systemctl restart mariadb
fi
rm -f "$tmp_cnf"
systemctl enable --now mariadb >/dev/null 2>&1
ok "MariaDB escutando em ${DB_BIND_IP}:3306"

# ---------------------------------------------------------------- seguranca
# O root do MariaDB no Debian autentica por unix_socket (so o root do Linux entra).
# Aqui fazemos o mesmo que o mariadb-secure-installation faria.
mariadb <<'SQL'
DELETE FROM mysql.global_priv WHERE User='';
DROP DATABASE IF EXISTS test;
DELETE FROM mysql.db WHERE Db='test' OR Db='test\\_%';
FLUSH PRIVILEGES;
SQL
ok "usuarios anonimos e banco de teste removidos"

# ---------------------------------------------------------------- banco e usuario
if [[ -z ${DB_PASS:-} ]]; then
  if [[ -s $SECRET_FILE ]]; then
    DB_PASS=$(grep '^DB_PASS=' "$SECRET_FILE" | cut -d= -f2-)
    log "reaproveitando a senha ja gerada em $SECRET_FILE"
  else
    DB_PASS=$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c 32 || true)
  fi
fi
[[ ${#DB_PASS} -ge 16 ]] || die "DB_PASS precisa ter pelo menos 16 caracteres"
# Aspas simples quebrariam o SQL abaixo
[[ $DB_PASS != *"'"* ]] || die "DB_PASS nao pode conter aspas simples"

mariadb <<SQL
CREATE DATABASE IF NOT EXISTS \`${DB_NAME}\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS '${DB_USER}'@'${WEB_IP}' IDENTIFIED BY '${DB_PASS}';
ALTER USER '${DB_USER}'@'${WEB_IP}' IDENTIFIED BY '${DB_PASS}';
-- Principio do menor privilegio: a aplicacao so le e grava dados
GRANT SELECT, INSERT, UPDATE, DELETE ON \`${DB_NAME}\`.* TO '${DB_USER}'@'${WEB_IP}';
FLUSH PRIVILEGES;
SQL
ok "banco '${DB_NAME}' e usuario '${DB_USER}'@'${WEB_IP}' prontos"

mariadb "$DB_NAME" < "$REPO_DIR/app/sql/schema.sql"
ok "schema aplicado"

umask 077
cat > "$SECRET_FILE" <<EOF
# Credenciais da aplicacao. Use na web01 (docs/04). NAO versione este arquivo.
DB_HOST=${DB_BIND_IP}
DB_NAME=${DB_NAME}
DB_USER=${DB_USER}
DB_PASS=${DB_PASS}
EOF
ok "credenciais salvas em $SECRET_FILE (somente root le)"

# ---------------------------------------------------------------- firewall
setup_firewall "$ADMIN_NET" \
  "allow from ${WEB_IP} to any port 3306 proto tcp comment MariaDB-web01"

# ---------------------------------------------------------------- endurecimento
setup_fail2ban
harden_ssh

# ---------------------------------------------------------------- backup
install -d -m 0700 /var/backups/lampapp
install_timer lampapp-backup "$REPO_DIR/scripts/backup-db.sh"

echo
ok "db01 pronta."
log "Proximo passo: na web01 rode o provision-web.sh com DB_PASS igual ao de $SECRET_FILE"
log "Ver a senha: sudo cat $SECRET_FILE"
