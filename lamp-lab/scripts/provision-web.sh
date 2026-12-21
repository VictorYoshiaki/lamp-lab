#!/usr/bin/env bash
# Provisiona a VM web01: Apache (mpm_event) + PHP-FPM com pool dedicado.
#
# Uso (na VM web01, dentro do repositorio clonado):
#   sudo DB_PASS='senha-da-db01' ./scripts/provision-web.sh
#   (sem DB_PASS o script pergunta a senha sem mostrar na tela)
#
# Variaveis que voce pode sobrescrever:
#   SERVER_NAME  nome do site                  (padrao lampapp.lab)
#   DB_HOST      IP da db01                    (padrao 192.168.56.20)
#   DB_NAME / DB_USER                          (padrao lampapp)
#   ADMIN_NET    rede que pode acessar SSH     (padrao 192.168.56.0/24)
set -Eeuo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib/common.sh
. "$REPO_DIR/scripts/lib/common.sh"
trap 'on_error $LINENO "$BASH_COMMAND"' ERR

SERVER_NAME=${SERVER_NAME:-lampapp.lab}
DB_HOST=${DB_HOST:-192.168.56.20}
DB_NAME=${DB_NAME:-lampapp}
DB_USER=${DB_USER:-lampapp}
ADMIN_NET=${ADMIN_NET:-192.168.56.0/24}
APP_USER=lampapp
APP_DIR=/var/www/lampapp
CONF_DIR=/etc/lampapp

require_root
require_debian

if [[ -z ${DB_PASS:-} ]]; then
  read -rsp "Senha do usuario ${DB_USER} no MariaDB (veja /root/lampapp-db.secret na db01): " DB_PASS
  echo
fi
[[ -n $DB_PASS ]] || die "DB_PASS vazio"
[[ $DB_PASS != *'"'* ]] || die "DB_PASS nao pode conter aspas duplas (quebraria o app.ini)"

# ---------------------------------------------------------------- base
base_setup
apt_install apache2 php-fpm php-mysql php-mbstring php-xml php-curl php-cli \
            mariadb-client
PHP_VER=$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')
ok "Apache $(apache2 -v | awk -F'[/ ]' '/version/{print $4}') e PHP ${PHP_VER} instalados"

# mod_php nao pode coexistir com mpm_event; garantimos que nao esta ativo
if compgen -G "/etc/apache2/mods-enabled/php*.load" >/dev/null; then
  a2dismod -q "$(basename /etc/apache2/mods-enabled/php*.load .load)"
fi

# ---------------------------------------------------------------- usuario da aplicacao
# O PHP roda como "lampapp", nao como www-data: se a aplicacao for invadida,
# o atacante fica preso a este usuario.
if ! id "$APP_USER" >/dev/null 2>&1; then
  useradd --system --no-create-home --home-dir "$APP_DIR" --shell /usr/sbin/nologin "$APP_USER"
  ok "usuario de sistema '$APP_USER' criado"
fi
usermod -aG www-data "$APP_USER"   # para ler o codigo (grupo www-data)

install -d -m 0750 -o "$APP_USER" -g adm /var/log/php

# ---------------------------------------------------------------- configuracao da aplicacao
# Credenciais fora do DocumentRoot, legiveis so pelo root e pelo grupo lampapp
install -d -m 0750 -o root -g "$APP_USER" "$CONF_DIR"
umask 027
cat > "$CONF_DIR/app.ini" <<EOF
; Gerado por provision-web.sh. NAO versione este arquivo.
[database]
host = "${DB_HOST}"
name = "${DB_NAME}"
user = "${DB_USER}"
pass = "${DB_PASS}"

[app]
env = "lab"
EOF
chown root:"$APP_USER" "$CONF_DIR/app.ini"
chmod 0640 "$CONF_DIR/app.ini"
umask 022
ok "configuracao da aplicacao em $CONF_DIR/app.ini (0640 root:$APP_USER)"

# ---------------------------------------------------------------- PHP-FPM
PHP_FPM_DIR=/etc/php/${PHP_VER}/fpm
fpm_changed=0
install_file "$REPO_DIR/config/php-fpm/lampapp.conf" "$PHP_FPM_DIR/pool.d/lampapp.conf" && fpm_changed=1
install_file "$REPO_DIR/config/php/99-lampapp.ini" "$PHP_FPM_DIR/conf.d/99-lampapp.ini" && fpm_changed=1
# Desliga o pool padrao "www": o que nao e usado nao deve rodar
if [[ -f $PHP_FPM_DIR/pool.d/www.conf ]]; then
  mv "$PHP_FPM_DIR/pool.d/www.conf" "$PHP_FPM_DIR/pool.d/www.conf.disabled"
  fpm_changed=1
  ok "pool padrao www desativado"
fi
"php-fpm${PHP_VER}" -t 2>&1 | tail -1
if (( fpm_changed )); then systemctl restart "php${PHP_VER}-fpm"; fi
systemctl enable "php${PHP_VER}-fpm" >/dev/null 2>&1
ok "PHP-FPM com pool 'lampapp' em /run/php/lampapp.sock"

# ---------------------------------------------------------------- Apache
a2enmod -q proxy_fcgi setenvif headers rewrite ssl
a2dissite -q 000-default >/dev/null 2>&1 || true

tmp_vhost=$(mktemp)
sed "s/__SERVER_NAME__/${SERVER_NAME}/g" "$REPO_DIR/config/apache/lampapp.conf" > "$tmp_vhost"
install_file "$tmp_vhost" /etc/apache2/sites-available/lampapp.conf || true
rm -f "$tmp_vhost"
install_file "$REPO_DIR/config/apache/lampapp-hardening.conf" /etc/apache2/conf-available/lampapp-hardening.conf || true
a2ensite -q lampapp
a2enconf -q lampapp-hardening

apache2ctl configtest
systemctl reload apache2 || systemctl restart apache2
systemctl enable apache2 >/dev/null 2>&1
ok "Apache servindo http://${SERVER_NAME}/"

# ---------------------------------------------------------------- logrotate
install_file "$REPO_DIR/config/logrotate/lampapp" /etc/logrotate.d/lampapp || true

# ---------------------------------------------------------------- firewall e SSH
setup_firewall "$ADMIN_NET" "allow 80/tcp comment HTTP" "allow 443/tcp comment HTTPS"
setup_fail2ban
harden_ssh

# ---------------------------------------------------------------- deploy e monitoramento
"$REPO_DIR/scripts/deploy.sh"
install_timer lampapp-healthcheck "$REPO_DIR/scripts/healthcheck.sh"

# Testa a conexao com o banco usando a mesma credencial da aplicacao
if MYSQL_PWD="$DB_PASS" mariadb -h "$DB_HOST" -u "$DB_USER" -e "SELECT 1" "$DB_NAME" >/dev/null 2>&1; then
  ok "conexao web01 -> db01 funcionando"
else
  warn "nao consegui conectar no MariaDB em ${DB_HOST}. Veja docs/09-troubleshooting.md"
fi

echo
ok "web01 pronta. No seu computador, aponte ${SERVER_NAME} para o IP desta VM no arquivo hosts."
