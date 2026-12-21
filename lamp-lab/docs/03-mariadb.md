# Fase 3: MariaDB (na db01)

Objetivo: MariaDB instalado, escutando **só** na rede host-only, com um banco `lampapp` e um usuário com o mínimo de privilégio, que só conecta a partir da web01.

## 3.1 Instalar

```bash
sudo apt install -y mariadb-server mariadb-client
systemctl status mariadb --no-pager
mariadb --version
```

## 3.2 Como o root do MariaDB funciona no Debian

```bash
sudo mariadb
```

Entrou sem senha? Não é falha de segurança. No Debian, o `root@localhost` do MariaDB usa o plugin **unix_socket**: só o usuário root do Linux, conectando pelo socket local, entra como root do banco. Ninguém pela rede consegue isso, e não existe senha para vazar.

```sql
SELECT User, Host, plugin FROM mysql.user;
SHOW DATABASES;
exit
```

Remova o que vem de exemplo:

```bash
sudo mariadb-secure-installation
```

Respostas: senha atual do root, em branco (Enter); trocar para autenticação unix_socket, `n` (já usa); definir senha do root, `n`; remover usuários anônimos, `Y`; proibir login remoto do root, `Y`; remover banco de teste, `Y`; recarregar privilégios, `Y`.

## 3.3 Onde ficam as configurações

```bash
ls /etc/mysql/mariadb.conf.d/
```

O MariaDB lê os arquivos em **ordem alfabética**, e o que vem depois sobrescreve o que veio antes. O Debian traz `50-server.cnf`. Nós criamos `60-lampapp.cnf`, que carrega por último: suas mudanças ficam num arquivo seu, e as atualizações do pacote não as apagam.

```bash
sudo cp ~/lamp-lab/config/mariadb/60-lampapp.cnf /etc/mysql/mariadb.conf.d/
sudo sed -i 's/__DB_BIND_IP__/192.168.56.20/' /etc/mysql/mariadb.conf.d/60-lampapp.cnf
cat /etc/mysql/mariadb.conf.d/60-lampapp.cnf
```

Leia os comentários do arquivo. Os pontos principais:
- `bind-address = 192.168.56.20`: escuta só na host-only. O padrão do Debian é `127.0.0.1` (só local). **Nunca** use `0.0.0.0` sem motivo.
- `skip-name-resolve`: os GRANTs passam a usar IP, sem consulta de DNS a cada conexão.
- `innodb_buffer_pool_size`: a configuração de desempenho mais importante do InnoDB.
- `slow_query_log`: registra as consultas que levam mais de 1 segundo.

```bash
sudo systemctl restart mariadb
sudo ss -tlnp | grep 3306          # deve mostrar 192.168.56.20:3306, NAO 0.0.0.0
```

Para ver a configuração **efetiva** (somando todos os arquivos):

```bash
sudo my_print_defaults --mysqld | sort
sudo mariadb -e "SHOW VARIABLES LIKE 'bind_address'"
```

## 3.4 Banco e usuário da aplicação

Gere uma senha forte e guarde-a:

```bash
openssl rand -base64 24 | tr -d '/+=' | cut -c1-32
```

```bash
sudo mariadb
```

```sql
CREATE DATABASE lampapp CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

-- O usuario so existe vindo do IP da web01
CREATE USER 'lampapp'@'192.168.56.10' IDENTIFIED BY 'COLE_A_SENHA_AQUI';

-- Somente leitura e escrita de DADOS. Sem DROP, ALTER, CREATE, GRANT.
GRANT SELECT, INSERT, UPDATE, DELETE ON lampapp.* TO 'lampapp'@'192.168.56.10';
FLUSH PRIVILEGES;

SHOW GRANTS FOR 'lampapp'@'192.168.56.10';
exit
```

Crie as tabelas (com o root, porque o usuário da aplicação não tem permissão de `CREATE`):

```bash
sudo mariadb lampapp < ~/lamp-lab/app/sql/schema.sql
sudo mariadb lampapp -e "SHOW TABLES; DESCRIBE mensagens;"
```

> **Por que a aplicação não pode criar tabelas?** Se alguém encontrar uma falha de SQL injection, o estrago fica limitado a ler e alterar dados. Ele não consegue apagar tabelas nem criar usuários. Mudanças de estrutura (migrations) são feitas pelo administrador, não pela aplicação.

## 3.5 Firewall: liberar o 3306 só para a web01

```bash
sudo ufw allow from 192.168.56.10 to any port 3306 proto tcp comment 'MariaDB-web01'
sudo ufw status numbered
```

## 3.6 Testar da web01

Na **web01**:

```bash
sudo apt install -y mariadb-client
mariadb -h db01 -u lampapp -p lampapp -e "SELECT NOW(), CURRENT_USER();"
```

`CURRENT_USER()` deve retornar `lampapp@192.168.56.10`.

Agora prove que as proteções funcionam:

```bash
# na web01: o usuario nao pode apagar tabela
mariadb -h db01 -u lampapp -p lampapp -e "DROP TABLE mensagens;"
# ERROR 1142 ... DROP command denied

# no seu computador (IP 192.168.56.1): o firewall descarta a conexao (fica pendurado ate o timeout)
nc -vz -w 3 192.168.56.20 3306                          # Linux/macOS
Test-NetConnection 192.168.56.20 -Port 3306             # Windows PowerShell
```

## 3.7 Administração do dia a dia

```bash
sudo mariadb-admin status                         # uptime, threads, consultas por segundo
sudo mariadb-admin processlist                    # quem esta conectado fazendo o que
sudo mariadb -e "SHOW GLOBAL STATUS LIKE 'Threads_connected'"
sudo mariadb -e "SELECT table_name, table_rows, ROUND((data_length+index_length)/1024,1) AS kb
                 FROM information_schema.tables WHERE table_schema='lampapp'"
sudo tail -f /var/log/mysql/mariadb-slow.log      # consultas lentas
sudo journalctl -u mariadb -n 50                  # erros do servico
```

Trocar a senha do usuário da aplicação (e depois atualizar `/etc/lampapp/app.ini` na web01):

```sql
ALTER USER 'lampapp'@'192.168.56.10' IDENTIFIED BY 'NOVA_SENHA';
```

## Atalho com script

```bash
cd ~/lamp-lab
sudo ./scripts/provision-db.sh
sudo cat /root/lampapp-db.secret
```

Ele faz tudo desta fase e da fase 2, gera a senha sozinho e já instala o backup diário (fase 7).

## Checklist da fase

- [ ] `ss -tlnp` mostra o MariaDB só em `192.168.56.20:3306`
- [ ] Da web01, `CURRENT_USER()` retorna `lampapp@192.168.56.10`
- [ ] `DROP TABLE` com o usuário da aplicação é negado
- [ ] Do seu computador, a porta 3306 não responde
- [ ] Snapshot `03-mariadb`

## Quebre e conserte

1. Mude o `bind-address` para `127.0.0.1` e reinicie. Qual erro aparece na web01? (`ERROR 2002` ou `2003`: conexão recusada, e não acesso negado.)
2. Crie o usuário como `'lampapp'@'localhost'` em vez de usar o IP da web01. Qual erro aparece? (`ERROR 1130 Host is not allowed` ou `1045 Access denied`.) Aprenda a reconhecer cada um: cada erro aponta para uma camada diferente.
3. Remova a regra do ufw para a 3306. O sintoma é diferente dos dois anteriores: a conexão fica pendurada até dar timeout. Por quê?

**Próximo:** [Fase 4: Apache + PHP-FPM](04-apache-php.md)
