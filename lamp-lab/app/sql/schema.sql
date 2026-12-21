-- Estrutura do banco. Aplicado pelo provision-db.sh (pode rodar varias vezes).
CREATE TABLE IF NOT EXISTS mensagens (
    id         INT UNSIGNED NOT NULL AUTO_INCREMENT,
    nome       VARCHAR(80)   NOT NULL,
    mensagem   VARCHAR(1000) NOT NULL,
    ip         VARCHAR(45)   NULL,
    criado_em  TIMESTAMP     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    KEY idx_criado_em (criado_em)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
