# Fase 0: arquitetura e decisões

Antes de instalar qualquer coisa, entenda **o que** vamos montar e **por quê**. Em entrevista, saber justificar as decisões vale tanto quanto saber executar.

## O que é a pilha LAMP

| Letra | Componente | Papel |
|---|---|---|
| L | Linux (Debian 13) | Sistema operacional |
| A | Apache HTTP Server | Recebe as requisições HTTP, entrega arquivos estáticos e repassa o PHP |
| M | MariaDB | Banco de dados relacional (fork do MySQL, padrão no Debian) |
| P | PHP (via PHP-FPM) | Executa a lógica da aplicação |

## Por que duas VMs e não uma

Num servidor só tudo funciona, mas você perde as lições mais importantes:

- **Rede de verdade entre camadas.** O banco precisa aceitar conexão de outra máquina. Você vai mexer em `bind-address`, firewall por IP de origem e GRANT por host. São três camadas de controle, e entender as três é coisa de sysadmin.
- **Isolamento de falhas.** Se a web01 for comprometida, o atacante não tem acesso de root ao banco, só ao usuário da aplicação, que não pode apagar tabelas.
- **É assim em produção.** Na nuvem isso vira EC2 + RDS. A arquitetura é a mesma.

## Rede no VirtualBox

Cada VM tem **duas placas de rede**:

| Placa | Tipo | Interface no Debian | Para quê |
|---|---|---|---|
| Adaptador 1 | NAT | `enp0s3` | Acesso à internet (apt, git). Recebe IP por DHCP do VirtualBox (10.0.2.15) |
| Adaptador 2 | Host-only | `enp0s8` | Comunicação entre as VMs e com o seu computador. IP **fixo** |

Por que não usar só "Rede em ponte" (bridge)? A bridge coloca as VMs na rede da sua casa ou do trabalho: os IPs mudam conforme o lugar, e as VMs ficam expostas para outros dispositivos. A host-only é uma rede privada entre o seu computador e as VMs, com o mesmo IP sempre.

## Plano de IPs

| Host | IP host-only | Nome | Portas abertas |
|---|---|---|---|
| Seu computador | 192.168.56.1 | | |
| web01 | 192.168.56.10 | web01.lab, lampapp.lab | 22 (só rede admin), 80, 443 |
| db01 | 192.168.56.20 | db01.lab | 22 (só rede admin), 3306 (**só da web01**) |

Os IPs `.10` e `.20` ficam fora da faixa que o DHCP do VirtualBox costuma distribuir na host-only. Mesmo assim, confira na fase 1.

## Caminho de uma requisição

```
navegador
  │  GET http://lampapp.lab/api/health.php
  ▼
Apache (web01:80)          vhost lampapp.conf, DocumentRoot /var/www/lampapp/public
  │  arquivo .php? → SetHandler proxy:unix:/run/php/lampapp.sock
  ▼
PHP-FPM pool "lampapp"     processo roda como usuário lampapp, lê /etc/lampapp/app.ini
  │  PDO mysql:host=192.168.56.20
  ▼
MariaDB (db01:3306)        ufw só aceita 192.168.56.10; GRANT só para 'lampapp'@'192.168.56.10'
```

Arquivos estáticos (HTML, CSS, JS, imagens) **não passam pelo PHP**: o Apache entrega direto, o que é bem mais rápido.

## Decisões técnicas

**PHP-FPM em vez de mod_php.** Com mod_php, o PHP roda dentro do processo do Apache, o que obriga o uso do `mpm_prefork` (um processo por conexão, pesado). Com PHP-FPM, o Apache usa `mpm_event` (threads, leve), e o PHP roda em processos separados, com usuário e limites próprios. É o padrão atual.

**Pool dedicado com usuário próprio.** O PHP da aplicação roda como `lampapp`, não como `www-data`. Se aparecer uma falha de upload ou de execução de código, o invasor fica restrito a esse usuário, que não tem permissão de escrita no código.

**Credenciais fora do código.** A senha do banco fica em `/etc/lampapp/app.ini` (`0640 root:lampapp`): fora do DocumentRoot, fora do Git e ilegível para o Apache.

**Só `public/` exposta.** `src/` e `storage/` ficam um nível acima do DocumentRoot. Mesmo que alguém erre uma configuração, `bootstrap.php` nunca é servido como texto.

**Três camadas de proteção no banco:**
1. `bind-address = 192.168.56.20`: o MariaDB nem escuta na interface NAT.
2. `ufw allow from 192.168.56.10 to any port 3306`: o firewall descarta outras origens.
3. `GRANT ... TO 'lampapp'@'192.168.56.10'`: o usuário só autentica vindo da web01.

Se uma camada falhar, as outras seguram. Isso se chama **defesa em profundidade**.

**Scripts idempotentes.** Todos os scripts podem ser rodados mais de uma vez: eles conferem o estado atual antes de mudar, fazem backup dos arquivos que substituem e só reiniciam serviços quando algo mudou. É o mesmo princípio de ferramentas como Ansible.

## Recursos das VMs

| VM | vCPU | RAM | Disco |
|---|---|---|---|
| web01 | 1 | 1 GB (2 GB se sobrar) | 20 GB dinâmico |
| db01 | 1 | 1 GB (2 GB se sobrar) | 20 GB dinâmico |

Sem interface gráfica, um Debian ocioso usa menos de 200 MB de RAM.

**Próximo:** [Fase 1: VirtualBox e Debian](01-virtualbox-e-debian.md)
