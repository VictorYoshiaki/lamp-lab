<?php
declare(strict_types=1);

/**
 * API de exemplo para o front-end.
 *   GET  /api/mensagens.php          -> lista as 50 mensagens mais recentes
 *   POST /api/mensagens.php  (JSON)  -> {"nome": "...", "mensagem": "..."}
 *
 * Adapte para o que o seu front precisa (contato, cadastro, etc.).
 */
require __DIR__ . '/../../src/bootstrap.php';

$metodo = $_SERVER['REQUEST_METHOD'] ?? 'GET';

if ($metodo === 'GET') {
    $linhas = db()->query(
        'SELECT id, nome, mensagem, criado_em FROM mensagens ORDER BY id DESC LIMIT 50'
    )->fetchAll();
    json_response(['status' => 'ok', 'data' => $linhas]);
}

if ($metodo === 'POST') {
    $in = json_input();
    $nome = trim((string)($in['nome'] ?? ''));
    $mensagem = trim((string)($in['mensagem'] ?? ''));

    $erros = [];
    if ($nome === '' || mb_strlen($nome) > 80) {
        $erros['nome'] = 'Informe um nome com ate 80 caracteres.';
    }
    if ($mensagem === '' || mb_strlen($mensagem) > 1000) {
        $erros['mensagem'] = 'Informe uma mensagem com ate 1000 caracteres.';
    }
    if ($erros) {
        json_response(['status' => 'invalid', 'errors' => $erros], 422);
    }

    // Prepared statement: o dado do usuario nunca vira parte do SQL
    $stmt = db()->prepare('INSERT INTO mensagens (nome, mensagem, ip) VALUES (:nome, :mensagem, :ip)');
    $stmt->execute([
        ':nome'     => $nome,
        ':mensagem' => $mensagem,
        ':ip'       => $_SERVER['REMOTE_ADDR'] ?? null,
    ]);
    json_response(['status' => 'ok', 'id' => (int)db()->lastInsertId()], 201);
}

header('Allow: GET, POST');
json_response(['status' => 'error', 'message' => 'Metodo nao permitido'], 405);
