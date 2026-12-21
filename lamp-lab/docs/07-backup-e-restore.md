# Fase 7: backup e restore (na db01)

> Backup que nunca foi restaurado não é backup, é esperança.

Objetivo: backup diário automático do banco, com verificação e retenção, e um procedimento de restauração **testado**.

## 7.1 O que o script faz

Abra `scripts/backup-db.sh`. Ele:

1. Roda o `mariadb-dump --single-transaction`, que faz uma cópia consistente das tabelas InnoDB **sem travar** a aplicação.
2. Compacta com `gzip` num arquivo `.partial`.
3. **Verifica** o resultado: o gzip está íntegro? A última linha é `-- Dump completed`?
4. Só então renomeia para o nome final. Um backup pela metade nunca fica com cara de backup bom.
5. Apaga os backups com mais de 7 dias (`KEEP_DAYS`).

Rode na mão:

```bash
sudo install -m 0750 ~/lamp-lab/scripts/backup-db.sh /usr/local/sbin/lampapp-backup
sudo install -d -m 0700 /var/backups/lampapp
sudo /usr/local/sbin/lampapp-backup
sudo ls -lh /var/backups/lampapp/
sudo zcat /var/backups/lampapp/lampapp-*.sql.gz | head -30     # e texto SQL puro
```

## 7.2 Agendar com systemd timer

Por que um timer do systemd em vez do cron?
- A saída vai para o **journal** (`journalctl -u ...`), com data, código de saída e duração.
- `Persistent=true`: se a VM estava desligada às 02:30, o backup roda assim que ela ligar.
- Dá para limitar CPU e disco (`Nice`, `IOSchedulingClass`), para o backup não atrapalhar o banco.
- `systemctl list-timers` mostra quando foi a última execução e quando será a próxima.

```bash
sudo cp ~/lamp-lab/config/systemd/lampapp-backup.{service,timer} /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now lampapp-backup.timer

systemctl list-timers lampapp-backup.timer
sudo systemctl start lampapp-backup.service          # forca uma execucao agora
journalctl -u lampapp-backup.service -n 20 --no-pager
```

Compare com o cron equivalente (para a prova da LFCS/LPIC, saiba os dois):

```
# sudo crontab -e
30 2 * * * /usr/local/sbin/lampapp-backup >> /var/log/lampapp-backup.log 2>&1
```

## 7.3 Restaurar (pratique antes de precisar)

**Cenário:** alguém apagou mensagens por engano.

```bash
# 1) Veja o estado atual
sudo mariadb lampapp -e "SELECT COUNT(*) FROM mensagens"

# 2) Simule o desastre
sudo mariadb lampapp -e "DELETE FROM mensagens WHERE id > 1"

# 3) Escolha o backup
sudo ls -lt /var/backups/lampapp/
BKP=$(sudo ls -t /var/backups/lampapp/lampapp-*.sql.gz | head -1)

# 4) Restaure PRIMEIRO num banco temporario e confira
sudo mariadb -e "CREATE DATABASE lampapp_restore"
sudo zcat "$BKP" | sudo mariadb lampapp_restore
sudo mariadb lampapp_restore -e "SELECT COUNT(*) FROM mensagens"

# 5a) Recuperar so o que foi perdido (cirurgico, sem parar nada)
sudo mariadb -e "INSERT INTO lampapp.mensagens
                 SELECT r.* FROM lampapp_restore.mensagens r
                 LEFT JOIN lampapp.mensagens m ON m.id = r.id
                 WHERE m.id IS NULL"

# 5b) OU substituir o banco inteiro (perde o que foi gravado depois do backup)
# sudo zcat "$BKP" | sudo mariadb lampapp

# 6) Limpe
sudo mariadb -e "DROP DATABASE lampapp_restore"
```

O passo 4 é o mais importante: **nunca restaure direto em produção sem conferir o backup antes**.

## 7.4 A regra 3-2-1

- **3** cópias dos dados,
- em **2** tipos de mídia diferentes,
- **1** delas fora do servidor.

Hoje os backups estão só dentro da db01: se a VM morrer, eles morrem junto. Exercícios para resolver isso:

```bash
# Do seu computador: puxar os backups
scp -r db01:/var/backups/lampapp ./backups-lab/     # precisa de permissao; veja abaixo

# Melhor: um usuario so para backup, com acesso de leitura a pasta
sudo groupadd -f backup-readers
sudo chgrp -R backup-readers /var/backups/lampapp
sudo chmod 0750 /var/backups/lampapp
sudo usermod -aG backup-readers SEU_USUARIO
```

Para ir além: enviar para o **S3** com `aws s3 cp` (créditos do Student Rewards) ou para o **OCI Object Storage**, que tem uma camada sempre gratuita.

## 7.5 Monitorar o backup

Um backup que falha em silêncio é pior que nenhum, porque dá falsa segurança.

```bash
systemctl status lampapp-backup.service      # Result: success?
journalctl -u lampapp-backup.service --since "-2 days" | grep -E "backup ok|FALHOU"
sudo find /var/backups/lampapp -name '*.sql.gz' -mtime -1 | grep -q . \
  && echo "backup recente existe" || echo "ALERTA: nenhum backup nas ultimas 24h"
```

## Checklist da fase

- [ ] `systemctl list-timers` mostra a próxima execução do `lampapp-backup`
- [ ] Um backup manual aparece em `/var/backups/lampapp/` com permissão `600`
- [ ] Você fez a restauração completa da 7.3 e recuperou os dados
- [ ] Uma cópia do backup existe fora da db01
- [ ] Snapshot `07-backup`

## Quebre e conserte

1. Pare o MariaDB e rode o backup. Confirme que nenhum arquivo `.sql.gz` novo aparece e que o journal registra a falha.
2. Corrompa um backup (`sudo truncate -s 100 arquivo.sql.gz`) e tente restaurar. Que erro aparece? Agora entende por que o script roda `gzip -t`?
3. Mude `KEEP_DAYS=0` e rode duas vezes. O que acontece com os backups antigos?

**Próximo:** [Fase 8: logs e monitoramento](08-logs-e-monitoramento.md)
