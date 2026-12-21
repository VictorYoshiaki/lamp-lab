# Fase 5: deploy e o seu front-end

Objetivo: publicar a aplicação de um jeito repetível e seguro, e colocar o **seu front-end** no lugar da página de teste.

## 5.1 Estrutura da aplicação

```
app/
├── public/                 → /var/www/lampapp/public   (DocumentRoot, exposto)
│   ├── index.html          página de teste: troque pelo seu front
│   ├── assets/             CSS, JS, imagens
│   └── api/
│       ├── health.php      GET: status da aplicacao e do banco
│       └── mensagens.php   GET lista / POST cria (exemplo de CRUD)
├── src/                    → /var/www/lampapp/src      (NAO exposto)
│   └── bootstrap.php       conexao PDO, leitura do app.ini, helpers JSON
├── storage/                → /var/www/lampapp/storage  (unica pasta gravavel)
└── sql/schema.sql          (nao vai para o servidor; roda na db01)
```

## 5.2 Colocando o seu front-end

1. Copie os arquivos do seu front para `app/public/`. O arquivo principal deve se chamar `index.html` (ou `index.php`).
2. CSS, JS e imagens podem ir para `app/public/assets/`, ou na estrutura que o seu front já usa.
3. Use **caminhos relativos à raiz** (`/assets/style.css`, `/api/mensagens.php`), e não `file:///` nem `http://localhost:5500`.

**O seu front é uma build de framework** (React, Vue, Angular, Vite...)? Rode o build no seu computador (`npm run build`) e copie **o conteúdo** da pasta gerada (`dist/` ou `build/`) para `app/public/`. O servidor não precisa de Node.

**Se for uma SPA com rotas no navegador** (ex.: `/produtos/42`), o Apache vai responder 404 nessas URLs. Adicione dentro do `<Directory /var/www/lampapp/public>` do vhost:

```apache
FallbackResource /index.html
```

**Se o seu front tem formulário**, é aí que a API entra. Exemplo de envio para `mensagens.php`:

```js
const resp = await fetch('/api/mensagens.php', {
  method: 'POST',
  headers: { 'Content-Type': 'application/json' },
  body: JSON.stringify({ nome: 'Ana', mensagem: 'Olá!' })
});
const dados = await resp.json();   // 201 {status:"ok", id:1} | 422 {errors:{...}}
```

Para criar um endpoint novo (ex.: contato), copie `mensagens.php`, crie a tabela em `sql/schema.sql`, aplique na db01 (`sudo mariadb lampapp < sql/schema.sql`) e publique.

## 5.3 Modelo de permissões

| Caminho | Dono:grupo | Modo | Quem faz o quê |
|---|---|---|---|
| `/var/www/lampapp/` (código) | `root:www-data` | dirs `0750`, arquivos `0640` | root escreve; Apache e PHP só leem |
| `/var/www/lampapp/storage/` | `lampapp:www-data` | `0770` | único lugar onde o PHP grava |
| `/etc/lampapp/app.ini` | `root:lampapp` | `0640` | só o PHP lê a senha |

Por que o PHP **não** pode escrever no próprio código? Porque, se ele pudesse, qualquer falha de upload viraria uma *webshell*: um arquivo `.php` malicioso, gravado pelo invasor e executado pelo servidor.

Por que funciona? O Apache roda como `www-data` e lê pelo **grupo**. O PHP roda como `lampapp`, que também está no grupo `www-data` (fase 4.3), então também lê. Ninguém além do root escreve.

## 5.4 Deploy

```bash
cd ~/lamp-lab
sudo ./scripts/deploy.sh
```

O script, passo a passo (abra o arquivo e leia):
1. Roda `php -l` em **todos** os `.php`. Se houver erro de sintaxe, cancela antes de mexer no servidor.
2. `rsync -a --delete app/ /var/www/lampapp/`. O `--delete` apaga do servidor o que você apagou no repositório, e a `storage/` é preservada.
3. Reaplica as permissões da tabela acima.
4. Faz `reload` do PHP-FPM para limpar o OPcache.
5. Testa `/api/health.php`.

No seu computador: abra `http://lampapp.lab` (lembre do arquivo hosts, no README).

## 5.5 Fluxo de trabalho

```
seu computador (VS Code)          GitHub                 web01
  edita app/public/...    ──push──▶  main   ──git pull──▶  ~/lamp-lab
                                                            sudo ./scripts/deploy.sh
```

```bash
# na web01, a cada atualizacao
cd ~/lamp-lab && git pull && sudo ./scripts/deploy.sh
```

**Rollback** (voltar para a versão anterior):

```bash
git log --oneline -5
git checkout <hash-da-versao-boa> -- app/
sudo ./scripts/deploy.sh
git checkout main -- app/        # depois de corrigir, volte ao normal
```

Boa prática: marque as versões que foram para o ar com tags (`git tag v1.0 && git push --tags`). O rollback fica `git checkout v1.0 -- app/`.

## 5.6 Testar a API pelo terminal

```bash
curl -s http://lampapp.lab/api/health.php | python3 -m json.tool
curl -s -X POST http://lampapp.lab/api/mensagens.php \
     -H 'Content-Type: application/json' -d '{"nome":"Teste","mensagem":"via curl"}'
curl -s http://lampapp.lab/api/mensagens.php
curl -s -o /dev/null -w '%{http_code}\n' http://lampapp.lab/../src/bootstrap.php   # nunca 200
```

## Checklist da fase

- [ ] A página de teste mostra "Apache → PHP-FPM → MariaDB: tudo funcionando"
- [ ] Uma mensagem enviada pelo formulário aparece na lista
- [ ] O seu front-end está no ar em `http://lampapp.lab`
- [ ] Um `.php` com erro de sintaxe faz o `deploy.sh` cancelar sem alterar nada
- [ ] Snapshot `05-deploy`

## Quebre e conserte

1. Crie `app/public/api/quebrado.php` com um erro de sintaxe e rode o deploy. Confirme que o servidor não mudou.
2. Rode `sudo chmod 600 /var/www/lampapp/public/index.html`. Que código HTTP aparece (403)? Leia o `lampapp-error.log`. Depois rode o deploy de novo e veja as permissões voltarem.
3. Pare o MariaDB na db01. O `index.html` continua abrindo? E o `health.php`? Por que um funciona e o outro não?

**Próximo:** [Fase 6: HTTPS](06-https.md)
