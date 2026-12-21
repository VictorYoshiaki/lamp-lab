# Fase 1: VirtualBox e Debian

Objetivo: duas VMs Debian mínimas (sem interface gráfica), com IP fixo na rede host-only e acesso SSH por chave a partir do seu computador.

## 1.1 Conferir a rede host-only

No VirtualBox 7: **Arquivo → Ferramentas → Gerenciador de Rede** (ou o ícone de ferramentas à esquerda) → aba **Redes Exclusivas de Hospedeiro / Host-only Networks**.

- Deve existir uma rede (`vboxnet0` no Linux/macOS, "VirtualBox Host-Only Ethernet Adapter" no Windows) com IPv4 **192.168.56.1 / 255.255.255.0**. Se não existir, clique em **Criar**.
- Na aba **Servidor DHCP**, veja a faixa distribuída. Se ela incluir `.10` ou `.20`, **desmarque "Habilitar servidor"**, já que vamos usar IP fixo.

## 1.2 Criar a VM web01

**Nova** →
- Nome: `web01` · Imagem ISO: sua ISO do Debian · Tipo: Linux · Versão: Debian (64-bit)
- **Marque "Pular instalação desassistida"** (Skip Unattended Installation). Queremos ver cada etapa.
- Memória: 1024–2048 MB · CPU: 1
- Disco: 20 GB, VDI, alocado dinamicamente

Antes de ligar, em **Configurações → Rede**:
- **Adaptador 1**: NAT
- **Adaptador 2**: habilitar → Placa de rede exclusiva de hospedeiro (Host-only) → `vboxnet0`

> Usa Mac com Apple Silicon? A ISO precisa ser **arm64**, e o nome das interfaces pode ser diferente (`enp0s1`...). Use sempre o nome que o `ip -br a` mostrar.

## 1.3 Instalar o Debian

Ligue a VM e escolha **Install** (modo texto: mais leve e mostra tudo).

| Tela | O que escolher |
|---|---|
| Idioma / país / teclado | Português (Brasil) / Brasil / Português brasileiro |
| Interface de rede primária | `enp0s3` (a NAT, que tem internet) |
| Nome da máquina | `web01` |
| Nome de domínio | `lab` |
| **Senha do root** | **Deixe em branco** e confirme em branco. O root fica bloqueado e o seu usuário recebe `sudo` automaticamente, que é a boa prática. |
| Usuário | seu nome e uma senha forte |
| Particionamento | Assistido, usar o disco inteiro, todos os arquivos em uma partição |
| Espelho | Brasil, `deb.debian.org` |
| **Seleção de software** | **Desmarque** "Ambiente de área de trabalho" e "GNOME". **Marque** apenas "servidor SSH" e "utilitários de sistema padrão" |
| GRUB | Sim, em `/dev/sda` |

Reinicie e entre com o seu usuário. Confira:

```bash
sudo -v && echo "sudo ok"      # tem que funcionar
cat /etc/debian_version        # 13.x
ip -br a                       # lo, enp0s3 (10.0.2.15), enp0s8 (sem IP ainda)
```

> Desafio de particionamento (opcional): numa segunda instalação, crie partições separadas para `/var` e `/home`. Num servidor web, um `/var` cheio de logs não derruba o sistema inteiro.

## 1.4 IP fixo na host-only

O Debian sem interface gráfica usa **ifupdown** (`/etc/network/interfaces`).

```bash
sudo cp /etc/network/interfaces /etc/network/interfaces.bak
sudo nano /etc/network/interfaces
```

Acrescente no final (na web01):

```
# Rede host-only do laboratorio
allow-hotplug enp0s8
iface enp0s8 inet static
    address 192.168.56.10/24
```

Sem `gateway`: a rota padrão continua sendo a NAT (`enp0s3`), que é quem tem internet.

```bash
sudo ifup enp0s8
ip -br a show enp0s8           # 192.168.56.10/24 UP
ip route                       # default via 10.0.2.2 dev enp0s3
ping -c2 192.168.56.1          # seu computador responde
```

Nomes locais em `/etc/hosts` (nas duas VMs):

```bash
sudo tee -a /etc/hosts >/dev/null <<'EOF'
192.168.56.10  web01.lab web01 lampapp.lab
192.168.56.20  db01.lab  db01
EOF
```

## 1.5 SSH por chave a partir do seu computador

Trabalhar na janela do VirtualBox é ruim: não dá para copiar e colar, e o teclado às vezes se confunde. Use SSH.

No **seu computador** (Linux, macOS ou PowerShell no Windows):

```bash
ssh-keygen -t ed25519 -C "lamp-lab"          # aceite o caminho padrao; use uma passphrase
```

Copie a chave para a VM:

```bash
# Linux/macOS
ssh-copy-id SEU_USUARIO@192.168.56.10

# Windows PowerShell (nao tem ssh-copy-id)
type $env:USERPROFILE\.ssh\id_ed25519.pub | ssh SEU_USUARIO@192.168.56.10 "mkdir -p ~/.ssh && chmod 700 ~/.ssh && cat >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys"
```

Crie atalhos em `~/.ssh/config` (no Windows: `C:\Users\VOCE\.ssh\config`):

```
Host web01
    HostName 192.168.56.10
    User SEU_USUARIO

Host db01
    HostName 192.168.56.20
    User SEU_USUARIO
```

Agora basta `ssh web01`. Ele não deve pedir a senha da VM (só a passphrase da chave, se você definiu uma).

## 1.6 Snapshot

Desligue a VM (`sudo poweroff`) e no VirtualBox: **Snapshots → Tirar** → `01-base-instalada`.

Os snapshots são a sua rede de segurança. Quebrou tudo? Restaure e tente de novo. **Tire um ao final de cada fase.**

## 1.7 Criar a db01 clonando a web01

Clonar é mais rápido que instalar de novo, mas uma VM clonada é uma cópia exata, com o mesmo nome, as mesmas chaves SSH do servidor e o mesmo `machine-id`. Corrigir isso é uma tarefa clássica de sysadmin.

No VirtualBox: botão direito na web01 (desligada) → **Clonar** →
- Nome: `db01`
- Política de endereço MAC: **Gerar novos endereços MAC para todas as placas**
- Tipo: **Clone completo**

Ligue a db01 (pela janela do VirtualBox, porque ela ainda tem o IP da web01) e rode:

```bash
# 1) Nome da maquina
sudo hostnamectl set-hostname db01
sudo sed -i '/^127\.0\.1\.1/s/web01/db01/g' /etc/hosts   # so a linha 127.0.1.1
cat /etc/hosts      # 127.0.1.1 = db01; as linhas 192.168.56.x continuam iguais

# 2) IP fixo
sudo sed -i 's#192.168.56.10/24#192.168.56.20/24#' /etc/network/interfaces

# 3) Novas chaves SSH do servidor (senao web01 e db01 tem a mesma identidade)
sudo rm /etc/ssh/ssh_host_*
sudo dpkg-reconfigure openssh-server

# 4) Novo machine-id (usado pelo systemd, journal, DHCP...)
sudo rm -f /etc/machine-id /var/lib/dbus/machine-id
sudo systemd-machine-id-setup

sudo reboot
```

Depois, do seu computador: `ssh db01`. O SSH vai reclamar que a identidade do host mudou, se você já tinha conectado nesse IP antes. É o comportamento esperado: as chaves foram trocadas. Limpe a entrada antiga com `ssh-keygen -R 192.168.56.20`.

Teste a comunicação entre as VMs:

```bash
# na web01
ping -c2 db01
# na db01
ping -c2 web01
```

Tire um snapshot `01-base-instalada` também na db01.

## 1.8 Levar o repositório para as VMs

**Opção A (recomendada): GitHub.** Crie um repositório vazio `lamp-lab` na sua conta (sem README) e, no seu computador, dentro da pasta do projeto:

```bash
git init -b main
git add .
git commit -m "feat: estrutura inicial do lamp-lab"
git remote add origin https://github.com/SEU-USUARIO/lamp-lab.git
git push -u origin main
```

Depois, clone nas VMs:

```bash
sudo apt update && sudo apt install -y git
git clone https://github.com/SEU-USUARIO/lamp-lab.git
```

**Opção B: copiar do seu computador.**

```bash
scp -r lamp-lab web01:~/
scp -r lamp-lab db01:~/
```

## Checklist da fase

- [ ] `ssh web01` e `ssh db01` funcionam sem senha
- [ ] `ping db01` a partir da web01 funciona
- [ ] `hostname` mostra o nome certo em cada VM
- [ ] As duas VMs têm chaves de host diferentes: `ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub`
- [ ] Snapshot `01-base-instalada` tirado nas duas

## Quebre e conserte

1. Comente a configuração da `enp0s8` no `/etc/network/interfaces` e reinicie. O que para de funcionar? Por que a internet continua funcionando?
2. Troque o adaptador 2 para "Não conectado" no VirtualBox, com a VM ligada. Veja o que aparece em `ip -br a` e em `journalctl -k -n 20`.

**Próximo:** [Fase 2: segurança base](02-seguranca-base.md)
