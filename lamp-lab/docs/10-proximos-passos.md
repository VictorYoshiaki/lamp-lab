# Fase 10: próximos passos

O laboratório básico está pronto. Daqui em diante, cada item é um projeto que reforça o portfólio e se conecta com a sua pós em DevOps e Arquitetura Cloud.

## Nível 1: consolidar a administração

- [ ] **Usuário de deploy.** Pare de fazer deploy com o seu usuário pessoal: crie `deploy` com um `sudo` restrito apenas ao `deploy.sh` (`/etc/sudoers.d/deploy`, sempre editado com `visudo`).
- [ ] **LVM.** Adicione um segundo disco à db01 e mova `/var/lib/mysql` para um volume LVM. Depois, aumente o volume com o sistema rodando. Isso cai na LFCS e na RHCSA.
- [ ] **Relatório diário.** O script de resumo do access log (fase 8.3) enviado por e-mail ou Telegram.
- [ ] **Atualização do PHP.** Simule a troca de versão do PHP e veja por que os scripts detectam a versão em vez de fixar `8.4`.

## Nível 2: automação de verdade

- [ ] **Ansible.** Reescreva o `provision-web.sh` e o `provision-db.sh` como playbooks (roles `common`, `mariadb`, `web`). Os seus scripts Bash já são o roteiro: cada função vira uma task. Compare a idempotência dos dois.
- [ ] **CI no GitHub Actions.** O arquivo `.github/workflows/ci.yml` já roda o `shellcheck` e o `php -l` a cada push. Acrescente um teste que sobe o MariaDB num container de serviço e chama a API.
- [ ] **Vagrant.** Um `Vagrantfile` que cria as duas VMs com `vagrant up`, com toda a configuração da fase 1 em código.

## Nível 3: arquitetura

- [ ] **Alta disponibilidade web.** Crie a `web02` e uma `lb01` com HAProxy na frente das duas. Desligue uma web e veja o tráfego continuar.
- [ ] **Replicação do MariaDB.** Crie a `db02` como réplica da `db01`. Faça o backup a partir da réplica, sem carga na primária.
- [ ] **Monitoramento.** Uma VM `mon01` com Prometheus + Grafana (ou Zabbix), com node_exporter e mysqld_exporter.

## Nível 4: nuvem (conecta com a pós)

Use os créditos do **AWS Student Rewards** ou o **OCI Always Free**:

| No lab | Na AWS | Na OCI |
|---|---|---|
| web01 | EC2 (t3.micro / t4g.micro) | Compute VM.Standard.E2.1.Micro |
| db01 | RDS for MariaDB | MySQL HeatWave ou uma VM |
| rede host-only | VPC + subnet privada para o banco | VCN + subnet privada |
| ufw por IP | Security Group referenciando o SG da web | Security List / NSG |
| backup-db.sh | Snapshots automáticos do RDS + `mariadb-dump` para o S3 | Backup do MySQL + Object Storage |
| certificado autoassinado | ACM + ALB, ou certbot na EC2 | Let's Encrypt na VM |

Depois, descreva tudo isso em **Terraform/OpenTofu**. Você fez o curso gratuito de OpenTofu da Linux Foundation.

## Antes de expor na internet (checklist de produção)

- [ ] HTTPS com certificado válido + HSTS
- [ ] Banco em subnet privada, **sem IP público**
- [ ] Senhas num gerenciador de segredos (AWS Secrets Manager, OCI Vault), não em arquivo
- [ ] Proteção contra abuso no formulário: limite de requisições (`mod_evasive`, WAF) e CAPTCHA
- [ ] Token CSRF se houver sessão ou login
- [ ] Backup fora do servidor e restauração testada
- [ ] Alertas indo para algum lugar que alguém lê

## Mapa para as certificações

| Tema da certificação | Onde você praticou |
|---|---|
| Usuários, grupos, permissões | Fases 4.3, 5.3 |
| Rede, nomes, firewall | Fases 1.4, 2.4, 3.5 |
| Serviços e systemd | Todas; timers nas fases 7.2 e 8.4 |
| SSH e segurança | Fase 2 |
| Pacotes e atualizações | Fases 2.1, 2.2 |
| Logs e troubleshooting | Fases 8, 9 |
| Shell script | `scripts/` inteiro |
| Armazenamento (LVM) | Nível 1 desta página |

## Como apresentar no GitHub e no LinkedIn

1. Deixe o README com um **print** da página de teste funcionando e o diagrama da arquitetura.
2. Use **commits pequenos e descritivos** (`feat: pool dedicado php-fpm`, `fix: bind-address na host-only`). Recrutadores olham o histórico.
3. Escreva um artigo no **AWS Builder Center** sobre o projeto. Conta para os badges do Student Rewards e mostra que você sabe comunicar.
4. No LinkedIn, poste o resultado do teste de carga (fase 8.7) ou um incidente resolvido (fase 9). História concreta chama mais atenção que lista de tecnologias.
