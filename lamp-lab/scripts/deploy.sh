#!/usr/bin/env bash
# Publica a pasta app/ do repositorio em /var/www/lampapp na web01.
#
# Uso: sudo ./scripts/deploy.sh
# Fluxo tipico de atualizacao:  git pull && sudo ./scripts/deploy.sh
set -Eeuo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib/common.sh
. "$REPO_DIR/scripts/lib/common.sh"
trap 'on_error $LINENO "$BASH_COMMAND"' ERR

APP_USER=lampapp
APP_DIR=/var/www/lampapp
SRC_DIR="$REPO_DIR/app"

require_root
id "$APP_USER" >/dev/null 2>&1 || die "usuario $APP_USER nao existe; rode provision-web.sh primeiro"

# 1) Nunca publique codigo quebrado: checa a sintaxe de todo PHP antes
log "verificando sintaxe PHP"
errors=0
while IFS= read -r -d '' f; do
  if ! php -l "$f" >/dev/null; then
    warn "erro de sintaxe em ${f#"$REPO_DIR"/}"
    errors=$((errors + 1))
  fi
done < <(find "$SRC_DIR" -name '*.php' -print0)
(( errors == 0 )) || die "$errors arquivo(s) com erro. Deploy cancelado, nada foi alterado."
ok "sintaxe PHP ok"

# 2) Copia o codigo. --delete remove do servidor o que saiu do repositorio.
install -d -m 0750 -o root -g www-data "$APP_DIR"
rsync -a --delete \
  --exclude 'storage/' --exclude 'sql/' --exclude '.git*' \
  "$SRC_DIR"/ "$APP_DIR"/
ok "codigo sincronizado em $APP_DIR"

# 3) Permissoes: root e dono, www-data (Apache) e lampapp (PHP) so leem.
chown -R root:www-data "$APP_DIR"
find "$APP_DIR" -type d -exec chmod 0750 {} +
find "$APP_DIR" -type f -exec chmod 0640 {} +

# Unica pasta gravavel pela aplicacao (uploads, cache). Fica fora do public/.
install -d -m 0770 -o "$APP_USER" -g www-data "$APP_DIR/storage"
ok "permissoes aplicadas"

# 4) Recarrega o PHP-FPM para limpar o OPcache e pegar o codigo novo
PHP_VER=$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')
systemctl reload "php${PHP_VER}-fpm"

# 5) Testa de verdade
sleep 1
if curl -fsS --max-time 5 -H "Host: lampapp.lab" http://127.0.0.1/api/health.php >/dev/null; then
  ok "deploy concluido e /api/health.php respondendo"
else
  warn "deploy feito, mas o health check falhou. Rode: curl -i -H 'Host: lampapp.lab' http://127.0.0.1/api/health.php"
fi
