<?php
declare(strict_types=1);

/**
 * Carregado por todos os endpoints. Fica FORA do DocumentRoot (public/),
 * entao nunca pode ser acessado direto pelo navegador.
 */

const CONFIG_FILE = '/etc/lampapp/app.ini';

function config(): array
{
    static $config = null;
    if ($config === null) {
        $config = parse_ini_file(CONFIG_FILE, true, INI_SCANNER_TYPED);
        if ($config === false) {
            throw new RuntimeException('Nao foi possivel ler ' . CONFIG_FILE);
        }
    }
    return $config;
}

/** Conexao unica com o banco (PDO + prepared statements = sem SQL injection). */
function db(): PDO
{
    static $pdo = null;
    if ($pdo === null) {
        $c = config()['database'];
        $dsn = sprintf('mysql:host=%s;dbname=%s;charset=utf8mb4', $c['host'], $c['name']);
        $pdo = new PDO($dsn, $c['user'], $c['pass'], [
            PDO::ATTR_ERRMODE            => PDO::ERRMODE_EXCEPTION,
            PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
            PDO::ATTR_EMULATE_PREPARES   => false,
            PDO::ATTR_TIMEOUT            => 3,
        ]);
    }
    return $pdo;
}

/** Responde JSON e encerra. */
function json_response(mixed $data, int $status = 200): never
{
    http_response_code($status);
    header('Content-Type: application/json; charset=utf-8');
    header('Cache-Control: no-store');
    echo json_encode($data, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
    exit;
}

/** Le o corpo JSON da requisicao. */
function json_input(): array
{
    $raw = file_get_contents('php://input') ?: '';
    $data = json_decode($raw, true);
    return is_array($data) ? $data : [];
}

/** Erros inesperados: detalhe vai para o log, o cliente recebe mensagem generica. */
set_exception_handler(function (Throwable $e): void {
    error_log(sprintf('[lampapp] %s: %s em %s:%d', $e::class, $e->getMessage(), $e->getFile(), $e->getLine()));
    json_response(['status' => 'error', 'message' => 'Erro interno. Consulte o log do servidor.'], 500);
});
