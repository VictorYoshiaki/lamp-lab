#!/usr/bin/env bash
# Backup do banco da aplicacao na db01. Instalado em /usr/local/sbin/lampapp-backup
# e executado todo dia pelo timer systemd lampapp-backup.timer.
#
# Rodar na mao:  sudo /usr/local/sbin/lampapp-backup
# Ver execucoes: journalctl -u lampapp-backup.service
set -Eeuo pipefail

DB_NAME=${DB_NAME:-lampapp}
BACKUP_DIR=${BACKUP_DIR:-/var/backups/lampapp}
KEEP_DAYS=${KEEP_DAYS:-7}

[[ $EUID -eq 0 ]] || { echo "execute como root" >&2; exit 1; }

stamp=$(date +%Y%m%d-%H%M%S)
target="$BACKUP_DIR/${DB_NAME}-${stamp}.sql.gz"
partial="${target}.partial"

install -d -m 0700 "$BACKUP_DIR"
umask 077
# Se algo falhar no meio, nao deixa arquivo pela metade para tras
trap 'rm -f "$partial"; echo "backup FALHOU" >&2' ERR

# --single-transaction: copia consistente sem travar as tabelas InnoDB
# O arquivo so ganha o nome final se o dump inteiro der certo.
mariadb-dump --single-transaction --routines --triggers --events \
  --default-character-set=utf8mb4 "$DB_NAME" | gzip -9 > "$partial"

gzip -t "$partial"                                        # gzip integro?
[[ $(zcat "$partial" | tail -n 1) == *'Dump completed'* ]] # dump chegou ao fim?
mv "$partial" "$target"
trap - ERR

size=$(du -h "$target" | cut -f1)
echo "backup ok: $target ($size)"

# Retencao: apaga backups com mais de KEEP_DAYS dias
deleted=$(find "$BACKUP_DIR" -name "${DB_NAME}-*.sql.gz" -mtime +"$KEEP_DAYS" -print -delete | wc -l)
echo "retencao: $deleted backup(s) antigo(s) removido(s); mantidos $(find "$BACKUP_DIR" -name "${DB_NAME}-*.sql.gz" | wc -l)"

# Lembrete: backup que nunca foi restaurado nao e backup. Veja docs/07.
