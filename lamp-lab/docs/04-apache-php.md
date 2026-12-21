# Fase 4: Apache + PHP-FPM (na web01)

Objetivo: Apache com `mpm_event` entregando os arquivos estáticos e repassando o PHP para um **pool dedicado** do PHP-FPM, que roda com usuário próprio.

## 4.1 Instalar

```bash
sudo apt install -y apache2 php-fpm php-mysql php-mbstring php-xml php-curl php-cli
apache2 -v
php -v                        # PHP 8.4.x no Debian 13
apache2ctl -V | grep -i mpm   # Server MPM: event
```

Repare que **não** instalamos `libapache2-mod-php`. Por isso o Apache continua no `mpm_event`. Veja a explicação em [00-arquitetura.md](00-arquitetura.md).

```bash
systemctl status apache2 php8.4-fpm --no-pager
curl -I http://localhost        # 200 OK, pagina padrao do Debian
```

## 4.2 Como o Apache é organizado no Debian

```
/etc/apache2/
├── apache2.conf            # configuracao principal (quase nunca se mexe)
├── ports.conf              # portas (Listen 80, 443)
├── sites-available/        # um arquivo por site
├── sites-enabled/          # links para os sites ATIVOS
├── mods-available/  mods-enabled/
└── conf-available/  conf-enabled/
```

Você não cria esses links na mão. Usa os comandos do Debian:

| Comando | Faz |
|---|---|
| `a2ensite` / `a2dissite` | ativa / desativa um site |
| `a2enmod` / `a2dismod` | ativa / desativa um módulo |
| `a2enconf` / `a2disconf` | ativa / desativa um trecho de configuração |
| `apache2ctl configtest` | valida a sintaxe (**sempre antes de recarregar**) |
| `apache2ctl -S` | mostra os virtual hosts carregados |
| `apache2ctl -M` | mostra os módulos carregados |

`reload` aplica a configuração sem derrubar as conexões. `restart` derruba e sobe de novo. Prefira `reload`.

## 4.3 Usuário da aplicação

```bash
sudo useradd --system --no-create-home --home-dir /var/www/lampapp \
             --shell /usr/sbin/nologin lampapp
sudo usermod -aG www-data lampapp       # para ler o codigo, que pertence ao grupo www-data
id lampapp
sudo install -d -m 0750 -o lampapp -g adm /var/log/php
```

`--system` e `nologin`: é um usuário de serviço. Ninguém faz login com ele.

## 4.4 Pool dedicado do PHP-FPM

```bash
ls /etc/php/8.4/fpm/pool.d/              # www.conf = pool padrao
sudo cp ~/lamp-lab/config/php-fpm/lampapp.conf /etc/php/8.4/fpm/pool.d/
sudo cp ~/lamp-lab/config/php/99-lampapp.ini  /etc/php/8.4/fpm/conf.d/
sudo mv /etc/php/8.4/fpm/pool.d/www.conf /etc/php/8.4/fpm/pool.d/www.conf.disabled
```

Leia `lampapp.conf` com calma. Os pontos principais:
- `user = lampapp`: o PHP roda com esse usuário.
- `listen = /run/php/lampapp.sock`: um socket Unix só deste pool, mais rápido que TCP.
- `pm = ondemand`: os processos só nascem quando chega requisição.
- `open_basedir`: o PHP não enxerga nada fora de `/var/www/lampapp`, `/etc/lampapp` e `/tmp`.
- `disable_functions`: sem `exec`, `system` e afins. Uma falha não vira execução de comandos no servidor.

```bash
sudo php-fpm8.4 -t                       # valida
sudo systemctl restart php8.4-fpm
ls -l /run/php/                          # lampapp.sock com dono www-data
ps -o user,pid,cmd -C php-fpm8.4         # master como root, workers como lampapp
```

Com `ondemand`, talvez nenhum worker apareça agora. Eles nascem na primeira requisição.

## 4.5 Credenciais da aplicação

```bash
sudo install -d -m 0750 -o root -g lampapp /etc/lampapp
sudo tee /etc/lampapp/app.ini >/dev/null <<'EOF'
[database]
host = "192.168.56.20"
name = "lampapp"
user = "lampapp"
pass = "A_SENHA_DA_FASE_3"

[app]
env = "lab"
EOF
sudo chown root:lampapp /etc/lampapp/app.ini
sudo chmod 0640 /etc/lampapp/app.ini
ls -l /etc/lampapp/
```

Confira as permissões: o `root` escreve, o grupo `lampapp` (o PHP) lê, e o **Apache (`www-data`) não lê**.

```bash
sudo -u www-data cat /etc/lampapp/app.ini     # Permission denied (correto!)
```

## 4.6 Virtual host

```bash
sudo a2enmod proxy_fcgi setenvif headers rewrite ssl
sudo a2dissite 000-default

sudo cp ~/lamp-lab/config/apache/lampapp.conf /etc/apache2/sites-available/
sudo sed -i 's/__SERVER_NAME__/lampapp.lab/g' /etc/apache2/sites-available/lampapp.conf
sudo cp ~/lamp-lab/config/apache/lampapp-hardening.conf /etc/apache2/conf-available/

sudo a2ensite lampapp
sudo a2enconf lampapp-hardening
sudo apache2ctl configtest           # Syntax OK
sudo systemctl reload apache2
apache2ctl -S
```

Leia o `lampapp.conf`. Os pontos principais:
- `DocumentRoot /var/www/lampapp/public`: só essa pasta é exposta.
- `<FilesMatch "\.php$">` + `SetHandler proxy:unix:...`: é o que liga o Apache ao pool.
- `Options -Indexes`: não lista o conteúdo das pastas.
- `<DirectoryMatch "/\.">`: bloqueia `.git`, `.env` e outros arquivos ocultos.

## 4.7 Firewall

```bash
sudo ufw allow 80/tcp comment HTTP
sudo ufw allow 443/tcp comment HTTPS
```

## 4.8 Primeiro teste

A aplicação ainda não foi publicada (isso é a fase 5), mas dá para testar o PHP:

```bash
sudo install -d -m 0750 -o root -g www-data /var/www/lampapp/public
echo '<?php echo "PHP " . PHP_VERSION . " rodando como " . posix_getpwuid(posix_geteuid())["name"];' \
  | sudo tee /var/www/lampapp/public/teste.php >/dev/null
sudo chown root:www-data /var/www/lampapp/public/teste.php && sudo chmod 0640 /var/www/lampapp/public/teste.php
curl http://localhost/teste.php          # PHP 8.4.x rodando como lampapp
sudo rm /var/www/lampapp/public/teste.php
```

Veja os cabeçalhos de segurança e que a versão não aparece:

```bash
curl -I http://localhost/
# Server: Apache            (sem versao, gracas ao ServerTokens Prod)
# X-Content-Type-Options: nosniff ...
```

Status do pool (só funciona de dentro da VM):

```bash
curl http://127.0.0.1/fpm-status
```

## Atalho com script

```bash
cd ~/lamp-lab
sudo DB_PASS='a-senha-da-db01' ./scripts/provision-web.sh
```

Ele faz as fases 2, 4 e 5 e já instala o health check (fase 8).

## Checklist da fase

- [ ] `apache2ctl -V` mostra `MPM: event`
- [ ] `apache2ctl -S` mostra o vhost `lampapp.lab`
- [ ] O teste mostrou o PHP rodando como `lampapp`
- [ ] `sudo -u www-data cat /etc/lampapp/app.ini` é negado
- [ ] `curl -I` não mostra as versões do Apache e do PHP
- [ ] Snapshot `04-apache-php`

## Quebre e conserte

1. `sudo systemctl stop php8.4-fpm` e acesse um `.php`. Que código HTTP aparece? (503.) O que diz o `/var/log/apache2/lampapp-error.log`?
2. Mude o `listen` do pool para outro nome de socket e reinicie só o FPM. O erro é parecido com o anterior? Como você distinguiria os dois casos pelo log?
3. Ative o `Options +Indexes`, crie uma pasta vazia em `public/` e acesse. Entenda por que listar diretórios é um problema de segurança.

**Próximo:** [Fase 5: deploy e front-end](05-deploy-e-front-end.md)
