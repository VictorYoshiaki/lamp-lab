# Fase 8: logs e monitoramento

Objetivo: saber **onde olhar** quando algo der errado e ter um aviso automático antes que o usuário reclame.

## 8.1 Mapa dos logs

| O quê | Onde | Comando |
|---|---|---|
| Serviços (systemd) | journal | `journalctl -u apache2 -u php8.4-fpm -u mariadb` |
| Acessos ao site | `/var/log/apache2/lampapp-access.log` | `sudo tail -f ...` |
| Erros do Apache / proxy para o FPM | `/var/log/apache2/lampapp-error.log` | `sudo tail -f ...` |
| Erros do PHP da aplicação | `/var/log/php/lampapp-error.log` | `sudo tail -f ...` |
| Requisições PHP lentas (>5s) | `/var/log/php/lampapp-slow.log` | stack trace do PHP |
| Consultas lentas (>1s) | db01: `/var/log/mysql/mariadb-slow.log` | `sudo tail -f ...` |
| Login SSH, sudo | journal | `journalctl -u ssh`, `journalctl _COMM=sudo` |
| Firewall | journal (kernel) | `journalctl -k | grep UFW` |
| Backup / health check | journal | `journalctl -u lampapp-backup`, `journalctl -t lampapp-health` |

## 8.2 journalctl essencial

```bash
journalctl -u apache2 -n 50 --no-pager          # ultimas 50 linhas
journalctl -u php8.4-fpm -f                     # seguir ao vivo
journalctl -p err -b                            # so erros desde o ultimo boot
journalctl --since "10 min ago"                 # janela de tempo
journalctl --since today -u ssh | grep -i fail  # tentativas de login
journalctl --disk-usage                         # quanto o journal ocupa
```

Por padrão, o journal no Debian é persistente (fica em `/var/log/journal/`). Confira com `ls /var/log/journal`.

## 8.3 Lendo o access log com Bash

Esta é uma habilidade de entrevista. O formato `combined` é: `IP - - [data] "MÉTODO URL HTTP" status bytes "referer" "user-agent"`.

```bash
LOG=/var/log/apache2/lampapp-access.log

# Requisicoes por codigo HTTP
sudo awk '{print $9}' $LOG | sort | uniq -c | sort -rn

# Top 10 IPs
sudo awk '{print $1}' $LOG | sort | uniq -c | sort -rn | head

# URLs que deram erro 5xx
sudo awk '$9 ~ /^5/ {print $7}' $LOG | sort | uniq -c | sort -rn

# Requisicoes por minuto (procure picos)
sudo awk '{print substr($4, 2, 17)}' $LOG | uniq -c | tail -20

# Quem esta procurando arquivos que nao existem (robos de scan)
sudo awk '$9 == 404 {print $1, $7}' $LOG | sort | uniq -c | sort -rn | head
```

Desafio: escreva `scripts/relatorio-acessos.sh`, que gera esse resumo do dia anterior, e agende com um timer.

## 8.4 Health check automático

Instalado pelo `provision-web.sh` (ou na mão, como na fase 7.2):

```bash
sudo install -m 0750 ~/lamp-lab/scripts/healthcheck.sh /usr/local/sbin/lampapp-healthcheck
sudo cp ~/lamp-lab/config/systemd/lampapp-healthcheck.{service,timer} /etc/systemd/system/
sudo systemctl daemon-reload && sudo systemctl enable --now lampapp-healthcheck.timer

sudo /usr/local/sbin/lampapp-healthcheck              # rodar na mao
journalctl -t lampapp-health --since "1 hour ago"
journalctl -t lampapp-health -p err                   # so as falhas
```

Ele verifica: Apache e PHP-FPM ativos, `/api/health.php` respondendo `ok` (o que significa que a aplicação alcança o banco) e o uso de disco abaixo de 85%.

Desafio: quando falhar, mande um aviso. Comece simples: crie um bot no Telegram e chame a API dele com `curl` dentro do bloco `if (( failures > 0 ))`.

## 8.5 Recursos do sistema

```bash
uptime                       # load average (compare com o numero de CPUs: nproc)
free -h                      # memoria (olhe "available", nao "free")
df -h                        # disco por particao
df -i                        # inodes (disco "cheio" com espaco sobrando)
sudo du -xh /var --max-depth=2 | sort -h | tail   # o que ocupa o /var
htop                         # processos ao vivo (F6 ordena)
sudo ss -tunap               # conexoes de rede e processos
sudo apt install -y sysstat && iostat -xz 2       # disco ocupado?
```

## 8.6 Métricas da pilha

```bash
# PHP-FPM: processos ativos, ociosos, fila, max children atingido
curl -s http://127.0.0.1/fpm-status

# Apache: ative o mod_status (ja vem restrito a localhost no Debian)
sudo a2enmod status && sudo systemctl reload apache2
curl -s http://127.0.0.1/server-status?auto

# MariaDB (na db01)
sudo mariadb-admin extended-status | grep -E 'Threads_connected|Questions|Slow_queries|Uptime '
```

Atenção ao `max children reached` no fpm-status: se ele subir, o pool está pequeno para a carga. É hora de aumentar o `pm.max_children`, e você já sabe onde fica.

## 8.7 Teste de carga simples

```bash
sudo apt install -y apache2-utils
ab -n 2000 -c 20 http://lampapp.lab/index.html          # estatico
ab -n 500  -c 10 http://lampapp.lab/api/health.php      # PHP + banco
```

Enquanto roda, observe em outro terminal: `watch -n1 'curl -s http://127.0.0.1/fpm-status'`.

## 8.8 Próximo nível

Quando quiser gráficos e histórico: **Prometheus + node_exporter + Grafana**, ou **Zabbix**, que é muito usado em empresas brasileiras. Monte uma terceira VM `mon01` para isso. Fica ótimo no portfólio.

## Checklist da fase

- [ ] Você encontra os erros do PHP, do Apache e do MariaDB sem olhar esta tabela
- [ ] O timer do health check está ativo e registrando no journal
- [ ] Você gerou um resumo do access log com awk
- [ ] Você rodou um teste com `ab` e observou o fpm-status
- [ ] Snapshot `08-monitoramento`

**Próximo:** [Fase 9: troubleshooting](09-troubleshooting.md)
