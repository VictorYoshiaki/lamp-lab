# Fase 6: HTTPS (na web01)

Objetivo: entender TLS no Apache com um certificado autoassinado no laboratório, e saber o que muda com um certificado de verdade (Let's Encrypt).

## 6.1 Por que um certificado autoassinado no lab

O Let's Encrypt precisa confirmar que você controla um **domínio público** acessível pela internet. `lampapp.lab` dentro do VirtualBox não é público. Então, no lab, você mesmo assina o certificado: o navegador vai mostrar um aviso, e isso é esperado. A configuração do Apache é idêntica à de produção; só muda quem assina.

## 6.2 Gerar o certificado

```bash
sudo install -d -m 0750 /etc/ssl/lampapp
sudo openssl req -x509 -newkey rsa:2048 -sha256 -days 365 -nodes \
  -keyout /etc/ssl/lampapp/lampapp.key \
  -out    /etc/ssl/lampapp/lampapp.crt \
  -subj "/CN=lampapp.lab" \
  -addext "subjectAltName=DNS:lampapp.lab,IP:192.168.56.10"
sudo chmod 600 /etc/ssl/lampapp/lampapp.key

# Inspecione o certificado
openssl x509 -in /etc/ssl/lampapp/lampapp.crt -noout -subject -issuer -dates -ext subjectAltName
```

A **chave privada** (`.key`) nunca sai do servidor e só o root lê. O **certificado** (`.crt`) é público: é ele que o navegador recebe.

## 6.3 Ativar o site HTTPS

```bash
sudo a2enmod ssl
sudo cp ~/lamp-lab/config/apache/lampapp-ssl.conf /etc/apache2/sites-available/
sudo a2ensite lampapp-ssl
sudo apache2ctl configtest && sudo systemctl reload apache2
sudo ss -tlnp | grep -E ':80|:443'
```

Teste:

```bash
curl -kI https://lampapp.lab/                 # -k aceita o certificado autoassinado
openssl s_client -connect lampapp.lab:443 -servername lampapp.lab </dev/null 2>/dev/null \
  | grep -E 'Protocol|Cipher|subject'
```

No navegador, `https://lampapp.lab` vai mostrar "Sua conexão não é particular". Clique em Avançado → Continuar.

> **Sem aviso no navegador (opcional):** a ferramenta `mkcert` cria uma autoridade certificadora local e a instala no seu computador. Os certificados que ela emite passam a ser aceitos sem aviso. É ótimo para estudo, mas nunca use em produção.

## 6.4 Redirecionar HTTP para HTTPS

No `lampapp.conf` (o vhost da porta 80), dentro do `<VirtualHost *:80>`, troque o conteúdo por um redirecionamento:

```apache
<VirtualHost *:80>
    ServerName lampapp.lab
    Redirect permanent / https://lampapp.lab/
</VirtualHost>
```

**Atenção:** o `healthcheck.sh` e o `deploy.sh` testam `http://127.0.0.1`. Depois do redirecionamento, eles vão receber um 301. Ajuste a variável `URL` do health check para `https://127.0.0.1/api/health.php` e acrescente `-k` ao `curl`. Esse é um bom exercício de leitura de script.

## 6.5 Em produção: Let's Encrypt

Quando você subir isto numa VM na nuvem (créditos AWS ou OCI do Student Rewards e da Oracle!), com um domínio de verdade apontando para ela:

```bash
sudo apt install -y certbot python3-certbot-apache
sudo certbot --apache -d seudominio.com.br
systemctl list-timers | grep certbot           # renovacao automatica
sudo certbot renew --dry-run
```

O `certbot` edita o vhost, configura o redirecionamento e instala um timer que renova o certificado antes dos 90 dias.

Depois que o HTTPS estiver estável em produção, ative o **HSTS** (linha comentada no `lampapp-ssl.conf`).

## Checklist da fase

- [ ] `https://lampapp.lab` abre (com aviso, por ser autoassinado)
- [ ] `openssl s_client` mostra TLSv1.3 ou TLSv1.2
- [ ] `curl -I http://lampapp.lab` retorna `301` para https (se você fez a 6.4)
- [ ] O health check foi ajustado para HTTPS (se você fez a 6.4)
- [ ] Snapshot `06-https`

## Quebre e conserte

1. Gere um certificado com `-days 0`. O que o `openssl s_client` e o `curl` (sem `-k`) dizem?
2. Mude a permissão da chave para `644` e rode `ls -l`. O Apache continua funcionando? Por que isso ainda é um problema grave?
3. Tente forçar TLS 1.0: `openssl s_client -connect lampapp.lab:443 -tls1`. A conexão deve ser recusada.

**Próximo:** [Fase 7: backup e restore](07-backup-e-restore.md)
