<?php
declare(strict_types=1);

/**
 * GET /api/health.php
 * Usado pelo healthcheck.sh e pelo deploy.sh. Responde 200 se a aplicacao
 * e o banco estao ok, 503 se o banco nao responde.
 */
require __DIR__ . '/../../src/bootstrap.php';

$inicio = microtime(true);
try {
    db()->query('SELECT 1')->fetchColumn();
    $latencia = round((microtime(true) - $inicio) * 1000, 1);
    json_response([
        'status'      => 'ok',
        'database'    => 'up',
        'db_ms'       => $latencia,
        'php'         => PHP_VERSION,
        'host'        => gethostname(),
        'time'        => date(DATE_ATOM),
    ]);
} catch (Throwable $e) {
    error_log('[lampapp] health: banco indisponivel: ' . $e->getMessage());
    json_response(['status' => 'degraded', 'database' => 'down'], 503);
}
