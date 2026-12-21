#!/usr/bin/env bash
# Funcoes compartilhadas pelos scripts de provisionamento.
# Este arquivo e carregado com "source"; nao execute diretamente.

# Cores so quando a saida e um terminal
if [[ -t 1 ]]; then
  C_OK=$'\e[32m'; C_WARN=$'\e[33m'; C_ERR=$'\e[31m'; C_INFO=$'\e[36m'; C_OFF=$'\e[0m'
else
  C_OK=""; C_WARN=""; C_ERR=""; C_INFO=""; C_OFF=""
fi

log()  { printf '%s[INFO]%s %s\n' "$C_INFO" "$C_OFF" "$*"; }
ok()   { printf '%s[ OK ]%s %s\n' "$C_OK" "$C_OFF" "$*"; }
warn() { printf '%s[WARN]%s %s\n' "$C_WARN" "$C_OFF" "$*" >&2; }
die()  { printf '%s[ERRO]%s %s\n' "$C_ERR" "$C_OFF" "$*" >&2; exit 1; }

# Mostra a linha que falhou quando "set -e" interrompe o script
on_error() { die "falha na linha $1 (comando: $2)"; }

require_root() {
  [[ $EUID -eq 0 ]] || die "execute com sudo: sudo $0"
}

require_debian() {
  [[ -r /etc/os-release ]] || die "/etc/os-release nao encontrado"
  # shellcheck source=/dev/null
  . /etc/os-release
  [[ ${ID:-} == "debian" ]] || die "este laboratorio foi escrito para Debian (detectado: ${ID:-desconhecido})"
  log "Sistema: ${PRETTY_NAME:-Debian}"
}

# Instala pacotes sem perguntas interativas
apt_install() {
  DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "$@"
}

# Copia um arquivo so se o conteudo mudou; guarda backup do anterior.
# Retorna 0 se mudou, 1 se ja estava igual (util para decidir reload).
install_file() {
  local src=$1 dst=$2 mode=${3:-0644} owner=${4:-root:root}
  if [[ -f $dst ]] && cmp -s "$src" "$dst"; then
    return 1
  fi
  if [[ -f $dst ]]; then
    cp -a "$dst" "${dst}.bak.$(date +%Y%m%d%H%M%S)"
  fi
  install -D -m "$mode" -o "${owner%%:*}" -g "${owner##*:}" "$src" "$dst"
  ok "instalado $dst"
  return 0
}

# Pacotes e ajustes que toda VM do laboratorio recebe
base_setup() {
  log "Atualizando indice de pacotes e sistema"
  apt-get update -q
  DEBIAN_FRONTEND=noninteractive apt-get upgrade -y -q
  apt_install sudo curl ca-certificates vim less htop tree rsync git \
              ufw fail2ban python3-systemd unattended-upgrades apt-listchanges \
              chrony bash-completion
  ok "pacotes base instalados"

  # Atualizacoes de seguranca automaticas
  cat > /etc/apt/apt.conf.d/20auto-upgrades <<'EOF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
EOF
  ok "unattended-upgrades ativo"

  systemctl enable --now chrony >/dev/null 2>&1 || true
}

# fail2ban lendo o journal (Debian nao grava mais /var/log/auth.log por padrao)
setup_fail2ban() {
  install_file "$REPO_DIR/config/fail2ban/sshd.local" /etc/fail2ban/jail.d/sshd.local || true
  systemctl enable fail2ban >/dev/null 2>&1
  systemctl restart fail2ban
  ok "fail2ban protegendo o SSH"
}

# Endurece o SSH. So desliga login por senha se o usuario admin ja tiver chave,
# para voce nao se trancar fora da VM.
harden_ssh() {
  local admin=${SUDO_USER:-}
  local conf=/etc/ssh/sshd_config.d/10-lampapp.conf
  local password_auth="yes"

  if [[ -n $admin && $admin != "root" ]]; then
    local home
    home=$(getent passwd "$admin" | cut -d: -f6)
    if [[ -s "$home/.ssh/authorized_keys" ]]; then
      password_auth="no"
    fi
  fi

  cat > "$conf" <<EOF
# Gerado pelo lamp-lab. Veja docs/02-seguranca-base.md
PermitRootLogin no
PasswordAuthentication ${password_auth}
KbdInteractiveAuthentication no
PubkeyAuthentication yes
MaxAuthTries 3
LoginGraceTime 30
X11Forwarding no
AllowTcpForwarding no
ClientAliveInterval 300
ClientAliveCountMax 2
EOF

  if sshd -t; then
    systemctl reload ssh
    ok "SSH endurecido (login por senha: ${password_auth})"
  else
    rm -f "$conf"
    die "configuracao do SSH invalida; arquivo removido, nada foi aplicado"
  fi

  if [[ $password_auth == "yes" ]]; then
    warn "Nenhuma chave SSH encontrada para '${admin:-?}'. Login por senha continua ligado."
    warn "Copie sua chave (ssh-copy-id) e rode o script de novo para desligar a senha."
  fi
}

# Firewall: nega tudo que entra, libera SSH so da rede de administracao.
# Recebe regras extras como argumentos no formato do ufw, ex.: "allow 80/tcp"
setup_firewall() {
  local admin_net=$1; shift
  ufw --force reset >/dev/null
  ufw default deny incoming >/dev/null
  ufw default allow outgoing >/dev/null
  ufw allow from "$admin_net" to any port 22 proto tcp comment 'SSH admin' >/dev/null
  local rule
  for rule in "$@"; do
    # shellcheck disable=SC2086 # a regra precisa ser dividida em palavras
    ufw $rule >/dev/null
  done
  ufw --force enable >/dev/null
  ok "firewall ativo:"
  ufw status numbered | sed 's/^/        /'
}

# Instala um script em /usr/local/sbin e as units systemd (service + timer)
install_timer() {
  local name=$1 script_src=$2
  install_file "$script_src" "/usr/local/sbin/$name" 0750 || true
  install_file "$REPO_DIR/config/systemd/$name.service" "/etc/systemd/system/$name.service" || true
  install_file "$REPO_DIR/config/systemd/$name.timer" "/etc/systemd/system/$name.timer" || true
  systemctl daemon-reload
  systemctl enable --now "$name.timer" >/dev/null 2>&1
  ok "timer $name ativo ($(systemctl show -p NextElapseUSecRealtime --value "$name.timer" 2>/dev/null || echo '?'))"
}
