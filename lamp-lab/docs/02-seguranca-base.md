# Fase 2: segurança base (nas duas VMs)

Objetivo: o mínimo que todo servidor Linux deve ter antes de rodar qualquer serviço. Isso é o que a função `base_setup` + `setup_firewall` + `setup_fail2ban` + `harden_ssh` de `scripts/lib/common.sh` faz. Aqui você faz na mão para entender.

> Faça esta fase **por SSH, mas com a janela do VirtualBox aberta**. Se você se trancar fora, entra pelo console da VM.

## 2.1 Atualizar o sistema

```bash
sudo apt update                 # baixa a lista de pacotes
apt list --upgradable           # o que tem para atualizar
sudo apt upgrade -y             # aplica
sudo apt install -y curl vim less htop tree rsync git bash-completion
```

## 2.2 Atualizações de segurança automáticas

```bash
sudo apt install -y unattended-upgrades apt-listchanges
sudo dpkg-reconfigure -plow unattended-upgrades     # responda "Sim"
cat /etc/apt/apt.conf.d/20auto-upgrades
```

Por padrão, o Debian instala sozinho **só atualizações de segurança** (origem `Debian-Security`), sem atualizar o sistema inteiro. Teste o que ele faria:

```bash
sudo unattended-upgrade --dry-run --debug 2>&1 | tail -20
```

Os registros ficam em `/var/log/unattended-upgrades/`.

## 2.3 Horário certo

Logs com horário errado atrapalham qualquer investigação. Certificados TLS e tokens também dependem do relógio.

```bash
sudo apt install -y chrony
timedatectl                    # "System clock synchronized: yes"
sudo timedatectl set-timezone America/Sao_Paulo
chronyc tracking
```

## 2.4 Firewall com ufw

Regra de ouro: **libere o SSH antes de ligar o firewall.**

```bash
sudo apt install -y ufw
sudo ufw default deny incoming
sudo ufw default allow outgoing
sudo ufw allow from 192.168.56.0/24 to any port 22 proto tcp comment 'SSH admin'
sudo ufw enable
sudo ufw status verbose
```

As regras específicas de cada VM entram nas fases 3 e 4:
- **web01**: `sudo ufw allow 80/tcp` e `sudo ufw allow 443/tcp`
- **db01**: `sudo ufw allow from 192.168.56.10 to any port 3306 proto tcp`

Comandos úteis:

```bash
sudo ufw status numbered       # lista com numero
sudo ufw delete 3              # apaga a regra 3
sudo ss -tulpn                 # o que esta escutando em cada porta (e qual processo)
```

> Entenda a diferença: o `ss` mostra o que o **serviço** escuta; o `ufw` decide o que o **kernel** deixa passar. Uma porta pode estar escutando e mesmo assim ser bloqueada.

## 2.5 SSH endurecido

Antes de desligar o login por senha, **confirme que a sua chave funciona** (fase 1.5).

O Debian lê arquivos extras em `/etc/ssh/sshd_config.d/`. Assim você não mexe no arquivo principal, e as atualizações do pacote não brigam com a sua configuração.

```bash
sudo tee /etc/ssh/sshd_config.d/10-lampapp.conf >/dev/null <<'EOF'
PermitRootLogin no
PasswordAuthentication no
KbdInteractiveAuthentication no
PubkeyAuthentication yes
MaxAuthTries 3
LoginGraceTime 30
X11Forwarding no
AllowTcpForwarding no
EOF

sudo sshd -t && sudo systemctl reload ssh      # -t valida ANTES de aplicar
sudo sshd -T | grep -Ei 'passwordauth|permitroot'
```

**Não feche a sessão atual.** Abra outro terminal e teste `ssh web01`. Só feche a primeira sessão depois que a segunda entrar.

> `AllowTcpForwarding no` bloqueia túneis SSH. Se um dia você quiser acessar o banco com `ssh -L 3306:db01:3306`, mude para `yes` na VM que fará o túnel.

## 2.6 fail2ban

Bloqueia por um tempo os IPs que erram a senha várias vezes. No Debian atual, o log de autenticação fica no **journal**, e não em `/var/log/auth.log`, por isso o `backend = systemd`.

```bash
sudo apt install -y fail2ban python3-systemd
sudo cp ~/lamp-lab/config/fail2ban/sshd.local /etc/fail2ban/jail.d/
sudo systemctl restart fail2ban
sudo fail2ban-client status sshd
```

Teste. Atenção: o seu próprio computador vai ser bloqueado por 1 hora, então tenha o console do VirtualBox aberto para desfazer.

```bash
# no seu computador: com a chave desligada, cada tentativa pede senha. Erre 5 vezes.
ssh -o PubkeyAuthentication=no usuario-falso@192.168.56.10

# no console do VirtualBox da web01:
sudo fail2ban-client status sshd     # 192.168.56.1 aparece em "Banned IP list"
sudo fail2ban-client set sshd unbanip 192.168.56.1
```

## Atalho com script

Os dois scripts de provisionamento (fases 3 e 4) já fazem tudo isto. A função `harden_ssh` só desliga a senha se encontrar uma chave em `~/.ssh/authorized_keys` do usuário que rodou o `sudo`, justamente para você não ficar trancado do lado de fora.

## Checklist da fase

- [ ] `sudo ufw status` ativo nas duas VMs
- [ ] `ssh root@web01` é recusado
- [ ] Login por senha recusado: `ssh -o PubkeyAuthentication=no web01` deve falhar
- [ ] `sudo fail2ban-client status sshd` mostra a jail ativa
- [ ] `timedatectl` mostra o relógio sincronizado
- [ ] Snapshot `02-seguranca-base`

## Quebre e conserte

1. Rode `sudo ufw deny 22/tcp` com uma sessão SSH aberta. A sessão atual continua? Por que uma nova não entra? (Pista: estado de conexão no firewall.) Conserte pelo console do VirtualBox.
2. Escreva uma diretiva inválida no `10-lampapp.conf` e rode `sudo sshd -t`. É por isso que validar antes de recarregar importa.

**Próximo:** [Fase 3: MariaDB](03-mariadb.md)
