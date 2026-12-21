# lamp-lab: pilha LAMP em duas VMs Debian

Laboratório de administração de sistemas: uma aplicação web servida por **Apache + PHP-FPM** numa VM e **MariaDB** em outra. Tudo é instalado do zero em **Debian 13 (trixie)** no VirtualBox, endurecido, monitorado, com backup automatizado e scripts Bash idempotentes.

O projeto foi feito para **aprender administrando**: cada fase tem o passo a passo manual (para entender) e depois o script que automatiza o mesmo trabalho (para repetir sem erro).

## Arquitetura

```
              Seu computador (host)
              navegador -> http://lampapp.lab
              ssh web01 / ssh db01
                        |
          rede host-only 192.168.56.0/24 (vboxnet0)
          +-------------+-------------------------------+
          |                                             |
 +--------+------------------+          +---------------+-----------+
 | web01   192.168.56.10     |          | db01    192.168.56.20     |
 |                           |  3306    |                           |
 | Apache 2.4 (mpm_event)    +--------->+ MariaDB 11.8              |
 |   -> PHP-FPM 8.4          |  só a    |   bind só na host-only    |
 |      pool "lampapp"       |  web01   |   backup diário (timer)   |
 | ufw: 22 (admin), 80, 443  |          | ufw: 22 (admin), 3306     |
 | health check a cada 5 min |          |      só de 192.168.56.10  |
 +---------------------------+          +---------------------------+
   NAT (enp0s3) -> internet para apt      NAT (enp0s3) -> internet para apt
```

Detalhes e o porquê de cada decisão: [docs/00-arquitetura.md](docs/00-arquitetura.md)

## Roteiro

Faça na ordem. Tire um **snapshot** no VirtualBox ao terminar cada fase.

| Fase | Guia | Você aprende |
|---|---|---|
| 0 | [Arquitetura](docs/00-arquitetura.md) | Por que duas VMs, redes do VirtualBox, plano de IPs |
| 1 | [VirtualBox e Debian](docs/01-virtualbox-e-debian.md) | Instalação mínima, rede estática, SSH por chave, clonar VMs |
| 2 | [Segurança base](docs/02-seguranca-base.md) | ufw, fail2ban, hardening do SSH, atualizações automáticas |
| 3 | [MariaDB](docs/03-mariadb.md) | Instalar, expor só para a rede certa, usuários e GRANTs |
| 4 | [Apache + PHP-FPM](docs/04-apache-php.md) | Virtual hosts, mpm_event, pool dedicado, módulos |
| 5 | [Deploy e front-end](docs/05-deploy-e-front-end.md) | Estrutura da aplicação, permissões, deploy com rsync |
| 6 | [HTTPS](docs/06-https.md) | Certificado autoassinado, TLS no Apache, Let's Encrypt |
| 7 | [Backup e restore](docs/07-backup-e-restore.md) | mariadb-dump, timers systemd, retenção, testar restauração |
| 8 | [Logs e monitoramento](docs/08-logs-e-monitoramento.md) | journalctl, logs do Apache/PHP/MariaDB, health check |
| 9 | [Troubleshooting](docs/09-troubleshooting.md) | Runbook: sintoma → diagnóstico → correção |
| 10 | [Próximos passos](docs/10-proximos-passos.md) | Ansible, Docker, CI, balanceamento, migrar para a nuvem |

## Atalho: provisionar com os scripts

Depois de instalar as duas VMs e configurar a rede (fase 1):

```bash
# na db01
git clone https://github.com/SEU-USUARIO/lamp-lab.git && cd lamp-lab
sudo ./scripts/provision-db.sh
sudo cat /root/lampapp-db.secret        # anote a DB_PASS

# na web01
git clone https://github.com/SEU-USUARIO/lamp-lab.git && cd lamp-lab
sudo DB_PASS='a-senha-da-db01' ./scripts/provision-web.sh
```

No seu computador, adicione ao arquivo hosts (`/etc/hosts` no Linux/macOS, `C:\Windows\System32\drivers\etc\hosts` no Windows):

```
192.168.56.10  lampapp.lab
```

Abra `http://lampapp.lab`. A página de teste mostra se Apache → PHP-FPM → MariaDB está funcionando.

> Recomendação: faça as fases 3 e 4 **na mão** pelo menos uma vez antes de usar os scripts. O objetivo é aprender; o script é para quando você já sabe o que ele faz.

## Estrutura do repositório

```
lamp-lab/
├── app/                      # a aplicação (é isto que vai para /var/www/lampapp)
│   ├── public/               # DocumentRoot: SEU FRONT-END entra aqui
│   │   ├── index.html        # página de teste (substitua pelo seu front)
│   │   └── api/              # endpoints PHP (health.php, mensagens.php)
│   ├── src/bootstrap.php     # conexão PDO e helpers, fora do alcance do navegador
│   ├── sql/schema.sql        # estrutura do banco
│   └── storage/              # única pasta gravável pela aplicação
├── config/                   # arquivos de configuração versionados
│   ├── apache/  php/  php-fpm/  mariadb/  fail2ban/  logrotate/  systemd/
├── scripts/
│   ├── provision-db.sh       # monta a db01 inteira
│   ├── provision-web.sh      # monta a web01 inteira
│   ├── deploy.sh             # publica app/ com checagem de sintaxe
│   ├── backup-db.sh          # dump + verificação + retenção
│   ├── healthcheck.sh        # serviços, aplicação, banco e disco
│   └── lib/common.sh         # funções compartilhadas
├── docs/                     # os guias de cada fase
└── .github/workflows/ci.yml  # shellcheck + php -l a cada push
```

## Versões (Debian 13 trixie)

Apache 2.4 · PHP 8.4 · MariaDB 11.8 · OpenSSH 10 · systemd 257. Os scripts detectam a versão do PHP instalada, então continuam funcionando quando o Debian atualizar.

## O que este projeto demonstra

- Instalação e configuração de servidores Linux sem interface gráfica
- Separação de camadas (web e banco) e firewall por origem
- Princípio do menor privilégio: usuário de sistema dedicado, GRANT mínimo, credenciais fora do código
- Automação idempotente em Bash (pode rodar várias vezes sem estragar nada)
- Backup verificado, retenção e procedimento de restauração testado
- Observabilidade básica com systemd timers, journal e health check
- Documentação de operação (runbook de troubleshooting)

Esses temas cobrem boa parte do conteúdo cobrado na **LFCS**, na **LPIC-1** e na **RHCSA**.

## Segurança

Este é um ambiente de **laboratório**. Nunca versione `/root/lampapp-db.secret` nem `/etc/lampapp/app.ini`. Antes de expor algo assim na internet, leia a fase 6 (HTTPS) e a seção de produção em [docs/10-proximos-passos.md](docs/10-proximos-passos.md).
