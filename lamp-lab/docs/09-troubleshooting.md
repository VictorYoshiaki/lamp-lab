# Fase 9: runbook de troubleshooting

Um **runbook** é o documento que você abre às 3 da manhã, quando o site cai. Ele vai do sintoma ao diagnóstico e à correção, sem precisar pensar muito.

## Método: de baixo para cima

Não chute. Suba as camadas uma por uma e pare na primeira que falhar:

```
1. A VM esta ligada e com rede?      ping 192.168.56.10
2. A porta esta aberta?             nc -vz 192.168.56.10 80   |  sudo ufw status
3. O servico esta rodando?          systemctl status apache2 php8.4-fpm
4. O servico esta escutando?        sudo ss -tlnp | grep -E ':80|:443'
5. O que o log diz?                 sudo tail -50 /var/log/apache2/lampapp-error.log
6. A aplicacao alcanca o banco?     curl -s http://127.0.0.1/api/health.php
7. O banco esta ok?                 (na db01) systemctl status mariadb
```

## Tabela de sintomas

### O navegador não abre `lampapp.lab`

| Verifique | Comando | Correção |
|---|---|---|
| Arquivo hosts do seu computador | `ping lampapp.lab` (deve ir para 192.168.56.10) | Adicione a linha no hosts (README) |
| Rede host-only | `ping 192.168.56.10` | Fase 1.4; adaptador 2 conectado? |
| Firewall | `sudo ufw status` na web01 | `sudo ufw allow 80/tcp` |
| Apache | `systemctl status apache2` | `sudo apache2ctl configtest` e leia o erro |

### 403 Forbidden

```bash
sudo tail -5 /var/log/apache2/lampapp-error.log
# "AH00035: access to / denied ... because search permissions are missing" -> permissao de diretorio
# "AH01630: client denied by server configuration" -> Require no vhost
namei -l /var/www/lampapp/public/index.html      # mostra a permissao de CADA nivel do caminho
```

Correção: `sudo ./scripts/deploy.sh` reaplica as permissões. Se o problema for o vhost, confira o `Require all granted`.

### 404 Not Found

- O arquivo existe em `/var/www/lampapp/public/`? `ls -l /var/www/lampapp/public/`
- O vhost certo está respondendo? `apache2ctl -S`. Se aparecer o `000-default`, ele está pegando a requisição.
- SPA com rotas? Veja `FallbackResource` na fase 5.2.

### 500 Internal Server Error

Erro do PHP. A resposta está no log do PHP, não no do Apache:

```bash
sudo tail -20 /var/log/php/lampapp-error.log
```

| Mensagem no log | Causa | Correção |
|---|---|---|
| `Nao foi possivel ler /etc/lampapp/app.ini` | Permissão ou arquivo ausente | `ls -l /etc/lampapp/`, deve ser `0640 root:lampapp` |
| `open_basedir restriction in effect` | O código tentou ler fora das pastas permitidas | Ajuste o código ou o `open_basedir` do pool |
| `Call to undefined function mb_strlen` | Extensão faltando | `sudo apt install php-mbstring && sudo systemctl restart php8.4-fpm` |
| `could not find driver` | Falta o `pdo_mysql` | `sudo apt install php-mysql` |

### 503 Service Unavailable

O Apache não conseguiu falar com o PHP-FPM.

```bash
sudo grep -i "proxy" /var/log/apache2/lampapp-error.log | tail -3
# "AH02454: ... failed to make connection to backend: httpd-UDS" -> socket nao existe
systemctl status php8.4-fpm
ls -l /run/php/lampapp.sock
sudo php-fpm8.4 -t
```

Correção: `sudo systemctl restart php8.4-fpm`. Se não subir, `journalctl -u php8.4-fpm -n 30` mostra a linha do pool com erro.

### `/api/health.php` responde `"database":"down"`

Agora o problema está entre a web01 e a db01. Teste com o mesmo usuário da aplicação, **a partir da web01**:

```bash
mariadb -h 192.168.56.20 -u lampapp -p lampapp -e "SELECT 1"
```

| Erro | Camada | Onde olhar |
|---|---|---|
| Fica pendurado, depois `ERROR 2002/2003 ... (110)` timeout | **Firewall** descartando | db01: `sudo ufw status` (regra da 3306 para 192.168.56.10) |
| `ERROR 2002/2003 ... (111)` connection refused | **MariaDB não escuta** naquele IP | db01: `sudo ss -tlnp \| grep 3306`; `bind-address` |
| `ERROR 1130 Host '192.168.56.10' is not allowed` | **Usuário não existe para esse host** | db01: `SELECT User,Host FROM mysql.user` |
| `ERROR 1045 Access denied` | **Senha errada** | Compare o `app.ini` da web01 com o `/root/lampapp-db.secret` |
| `ERROR 1142 ... command denied` | **Falta privilégio** | `SHOW GRANTS FOR 'lampapp'@'192.168.56.10'` |

Saber o que cada código de erro significa elimina metade da investigação.

### Disco cheio

Sintomas: o MariaDB para, aparece `No space left on device`, o login demora.

```bash
df -h; df -i
sudo du -xh / --max-depth=2 2>/dev/null | sort -h | tail -15
sudo journalctl --vacuum-size=200M              # encolhe o journal
sudo apt clean                                   # cache do apt
sudo find /var/log -name '*.gz' -mtime +30 -delete
sudo lsof +L1                                    # arquivos apagados mas ainda abertos (espaco nao liberado)
```

### Trancado fora do SSH

1. Abra o **console da VM no VirtualBox** e entre com o seu usuário e senha.
2. `sudo ufw status`: a regra da 22 existe para a sua rede?
3. `sudo sshd -T | grep -E 'passwordauth|allowusers'`
4. `sudo fail2ban-client status sshd`: seu IP foi banido? Use `unbanip`.
5. `sudo journalctl -u ssh -n 30` mostra o motivo exato da recusa.

### Site lento

```bash
uptime; free -h                                   # load alto? memoria acabando?
curl -s http://127.0.0.1/fpm-status               # "listen queue" > 0 ou "max children reached"
sudo tail /var/log/php/lampapp-slow.log           # qual funcao PHP esta lenta
# na db01:
sudo tail /var/log/mysql/mariadb-slow.log         # qual consulta esta lenta
sudo mariadb -e "SHOW FULL PROCESSLIST"
```

## Registre o que aconteceu (postmortem)

Depois de cada incidente, mesmo que seja no lab, anote em `docs/incidentes.md`:

```
## 2026-12-20 - Health check falhando
- Sintoma: /api/health.php com database down
- Causa: regra do ufw para 3306 removida por engano
- Como descobri: mariadb -h db01 pendurava (timeout = firewall)
- Correção: ufw allow from 192.168.56.10 to any port 3306
- Prevenção: provision-db.sh recria as regras; conferir ufw antes de mexer
```

Isso vira material excelente para responder em entrevista "conte de um problema que você resolveu".

**Próximo:** [Fase 10: próximos passos](10-proximos-passos.md)
