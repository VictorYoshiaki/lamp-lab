#!/usr/bin/env bash
# Verifica a saude da web01. Instalado em /usr/local/sbin/lampapp-healthcheck
# e executado a cada 5 minutos pelo timer lampapp-healthcheck.timer.
#
# Ver resultados: journalctl -t lampapp-health --since today
# Rodar na mao:   sudo /usr/local/sbin/lampapp-healthcheck
set -uo pipefail

URL=${URL:-http://127.0.0.1/api/health.php}
HOST_HEADER=${HOST_HEADER:-lampapp.lab}
DISK_LIMIT=${DISK_LIMIT:-85}   # % de uso do disco que dispara alerta

failures=0
report() {
  local level=$1; shift
  logger -t lampapp-health -p "user.$level" -- "$*"
  printf '[%s] %s\n' "$level" "$*"
}
fail() { report err "$*"; failures=$((failures + 1)); }

# 1) Servicos rodando
php_service=$(systemctl list-unit-files --no-legend --plain 'php*-fpm.service' | awk '{print $1}' | head -n1)
for svc in apache2 "${php_service:-php-fpm}"; do
  if systemctl is-active --quiet "$svc"; then
    report info "servico $svc ativo"
  else
    fail "servico $svc PARADO"
  fi
done

# 2) Aplicacao respondendo e enxergando o banco
body=$(curl -fsS --max-time 5 -H "Host: $HOST_HEADER" "$URL" 2>&1)
if [[ $? -eq 0 && $body == *'"status":"ok"'* ]]; then
  report info "aplicacao ok"
else
  fail "aplicacao com problema: ${body:0:200}"
fi

# 3) Espaco em disco (disco cheio derruba banco, logs e sessoes)
while read -r use mount; do
  use=${use%\%}
  if (( use >= DISK_LIMIT )); then
    fail "disco $mount com ${use}% de uso"
  fi
done < <(df -P -x tmpfs -x devtmpfs | awk 'NR>1 {print $5, $6}')

if (( failures > 0 )); then
  report err "health check: $failures falha(s)"
  exit 1
fi
report info "health check: tudo ok"
