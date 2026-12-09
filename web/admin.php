<?php
declare(strict_types=1);
// Panel privado de Órbita: pagos, licencias y compradores (datos de Stripe).
// Requiere 'admin_hash' en orbita-private.php (fuera de la raíz web).

require __DIR__ . '/orbita-license.php';

ini_set('display_errors', '0');
date_default_timezone_set('Europe/Madrid');
header('Content-Type: text/html; charset=utf-8');
header('Cache-Control: no-store');
header('Referrer-Policy: no-referrer');
header('X-Content-Type-Options: nosniff');
header('X-Robots-Tag: noindex, nofollow');
header('X-Frame-Options: DENY');
header("Content-Security-Policy: default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; base-uri 'none'; frame-ancestors 'none'");
header('Permissions-Policy: camera=(), microphone=(), geolocation=(), payment=()');

$https = (($_SERVER['HTTPS'] ?? '') !== '' && ($_SERVER['HTTPS'] ?? '') !== 'off') || ($_SERVER['HTTP_X_FORWARDED_PROTO'] ?? '') === 'https';
session_name('orbita_admin');
session_set_cookie_params(['lifetime' => 0, 'path' => '/', 'secure' => $https, 'httponly' => true, 'samesite' => 'Strict']);
session_start();
if (empty($_SESSION['csrf'])) $_SESSION['csrf'] = bin2hex(random_bytes(24));

$h = fn($v) => htmlspecialchars((string)$v, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
$configPath = orbita_config_path();
$c = $configPath !== null ? require $configPath : [];
if (!is_array($c)) $c = [];
$hash = (string)($c['admin_hash'] ?? '');
$self = strtok((string)($_SERVER['REQUEST_URI'] ?? 'admin.php'), '?');

/** Máximo 5 fallos de acceso cada 15 minutos por IP. */
function adminLocked(bool $record = false): bool {
    $file = sys_get_temp_dir() . '/orbita-admin-' . hash('sha256', (string)($_SERVER['REMOTE_ADDR'] ?? '')) . '.json';
    $now = time();
    $raw = @file_get_contents($file);
    $d = $raw !== false ? json_decode($raw, true) : [];
    $hits = is_array($d) ? array_values(array_filter($d, fn($x) => is_int($x) && $now - $x < 900)) : [];
    if ($record) { $hits[] = $now; @file_put_contents($file, json_encode($hits), LOCK_EX); }
    return count($hits) >= 5;
}

function adminPage(string $title, string $body): void {
    $h = fn($v) => htmlspecialchars((string)$v, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
    echo '<!doctype html><html lang="es"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><meta name="robots" content="noindex,nofollow"><title>' . $h($title) . ' · Órbita</title><style>
*{box-sizing:border-box}body{margin:0;color:#242138;background:#f7f7fb;font:15px/1.5 system-ui,sans-serif}
main{width:min(100% - 32px,1100px);margin:auto;padding:24px 0 48px}
h1{font-size:28px;letter-spacing:-.03em;margin:0 0 4px}h2{font-size:18px;margin:28px 0 10px}
a{color:#493aa8}.muted{color:#59566c}.top{display:flex;justify-content:space-between;align-items:center;gap:12px;flex-wrap:wrap;margin-bottom:18px}
.card{background:#fff;border:1px solid #dcd9e8;border-radius:16px;padding:20px}.box{max-width:420px;margin:12vh auto}
label{display:grid;gap:6px;font-weight:600;font-size:14px;margin:12px 0}input,select{font:inherit;padding:10px 12px;border:1px solid #bdb8d3;border-radius:10px;width:100%;background:#fff}
button,.btn{font:inherit;font-weight:650;border:0;border-radius:10px;padding:10px 16px;background:#5140ae;color:#fff;cursor:pointer;text-decoration:none;display:inline-block}
.btn.alt{background:#e8e3ff;color:#302557}.err{color:#a12729}.okmsg{color:#17643e}
.stats{display:grid;grid-template-columns:repeat(auto-fit,minmax(150px,1fr));gap:12px}.stat{background:#fff;border:1px solid #dcd9e8;border-radius:14px;padding:14px 16px}.stat b{display:block;font-size:24px;letter-spacing:-.03em}
.filters{display:flex;gap:10px;flex-wrap:wrap;align-items:end}.filters label{margin:0;flex:1;min-width:150px}
.wrap{overflow-x:auto}table{border-collapse:collapse;width:100%;min-width:820px;background:#fff;border:1px solid #dcd9e8;border-radius:14px}
th,td{padding:10px 12px;text-align:left;border-bottom:1px solid #ecebf3;vertical-align:top}th{font-size:12px;text-transform:uppercase;letter-spacing:.06em;color:#59566c}
.tag{display:inline-block;padding:2px 9px;border-radius:99px;font-size:12px;font-weight:650;background:#e8e3ff;color:#35258a}
.paid{background:#d8f3e4;color:#17643e}.refunded,.disputed{background:#fbdcdc;color:#a12729}.unverified{background:#fff0c2;color:#664d03}
code{font:12px/1.5 ui-monospace,monospace;word-break:break-all;display:block;background:#f3f2f9;padding:8px;border-radius:8px;margin-top:6px;user-select:all}
details summary{cursor:pointer;color:#493aa8}
</style></head><body><main>' . $body . '</main></body></html>';
}

// ---------------------------------------------------------------- Sin configurar
if ($hash === '') {
    $generated = '';
    if (($_SERVER['REQUEST_METHOD'] ?? '') === 'POST' && hash_equals($_SESSION['csrf'], (string)($_POST['csrf'] ?? ''))) {
        $pw = (string)($_POST['password'] ?? '');
        if (strlen($pw) >= 12) $generated = password_hash($pw, PASSWORD_DEFAULT);
    }
    adminPage('Configurar acceso', '<div class="card box"><h1>Configurar el panel</h1>
<p class="muted">Aún no hay contraseña de administrador. Escribe una (mínimo 12 caracteres) y copia la línea resultante dentro de <b>orbita-private.php</b>, fuera de la raíz web.</p>
<form method="post" action="' . $h($self) . '"><input type="hidden" name="csrf" value="' . $h($_SESSION['csrf']) . '">
<label>Contraseña nueva<input type="password" name="password" minlength="12" required autocomplete="new-password"></label>
<button>Generar línea</button></form>' .
        ($generated !== '' ? '<p class="okmsg">Añade esta línea al array de orbita-private.php:</p><code>\'admin_hash\' =&gt; \'' . $h(str_replace("'", "\\'", $generated)) . '\',</code>' : '') . '</div>');
    exit;
}

// ---------------------------------------------------------------- Acceso
$post = ($_SERVER['REQUEST_METHOD'] ?? '') === 'POST';
$csrfOk = $post && hash_equals($_SESSION['csrf'], (string)($_POST['csrf'] ?? ''));
$error = '';

if ($post && $csrfOk && ($_POST['action'] ?? '') === 'logout') {
    $_SESSION = []; session_destroy();
    header('Location: ' . $self, true, 303); exit;
}

if (empty($_SESSION['admin'])) {
    if ($post && $csrfOk && ($_POST['action'] ?? '') === 'login') {
        if (adminLocked()) {
            $error = 'Demasiados intentos. Espera unos minutos.';
        } elseif (password_verify((string)($_POST['password'] ?? ''), $hash)) {
            session_regenerate_id(true);
            $_SESSION['admin'] = true;
            $_SESSION['csrf'] = bin2hex(random_bytes(24));
            header('Location: ' . $self, true, 303); exit;
        } else {
            adminLocked(true);
            $error = 'Contraseña incorrecta.';
        }
    }
    adminPage('Acceso', '<div class="card box"><h1>Panel de Órbita</h1><p class="muted">Acceso privado.</p>' .
        ($error !== '' ? '<p class="err" role="alert">' . $h($error) . '</p>' : '') .
        '<form method="post" action="' . $h($self) . '"><input type="hidden" name="csrf" value="' . $h($_SESSION['csrf']) . '"><input type="hidden" name="action" value="login">
<label>Contraseña<input type="password" name="password" required autofocus autocomplete="current-password"></label><button>Entrar</button></form></div>');
    exit;
}

// ---------------------------------------------------------------- Panel
$extensions = extension_loaded('sodium') && extension_loaded('curl');
$mode = $extensions ? stripe_mode($c, true) : null;
$sel = 'live';
$secret = $mode['secret'] ?? (string)base64_decode((string)($c['secret'] ?? ''), true);

// Clave regalada: Pro ligado a un Mac y a un correo. Se calcula al momento; no se guarda nada.
$gift = null; $giftError = ''; $giftMail = '';
if ($post && $csrfOk && ($_POST['action'] ?? '') === 'gift') {
    $gift = $extensions ? orbitaGiftLicense((string)($_POST['email'] ?? ''), (string)($_POST['device'] ?? ''), $secret) : null;
    if ($gift === null) $giftError = 'Revisa el correo y el código de dispositivo (32 caracteres hexadecimales) y que la clave secreta esté configurada.';
    elseif (!empty($_POST['send'])) $giftMail = orbitaSendGiftMail((string)($_POST['email'] ?? ''), $gift) ? 'ok' : 'fail';
}

$kinds = ['pro' => 'Pro', 'monthly' => 'Pro mensual', 'coffee' => 'Colaborador'];
$subLabels = ['active' => 'activa', 'trialing' => 'en prueba', 'past_due' => 'pago pendiente', 'canceled' => 'cancelada', 'unpaid' => 'impagada', 'incomplete_expired' => 'caducada'];
$statuses = ['paid' => 'Pagado', 'refunded' => 'Devuelto', 'disputed' => 'Disputado', 'unverified' => 'Sin verificar'];
$fk = (string)($_GET['tipo'] ?? '');
$q = trim((string)($_GET['q'] ?? ''));

$rows = []; $fetchError = '';
if ($mode === null) {
    $fetchError = 'Stripe no está configurado en orbita-private.php (stripe_live y secret).';
} else {
    $sessions = orbitaAdminSessions($mode);
    if ($sessions === null) $fetchError = 'Stripe no responde o la clave no tiene permiso de lectura. Prueba de nuevo en un momento.';
    else foreach ($sessions as $s) { $r = orbitaAdminRow($s, $mode); if ($r !== null) $rows[] = $r; }
}
usort($rows, fn($a, $b) => $b['created'] <=> $a['created']);

// Resumen (solo pagos válidos)
$sum = ['n' => 0, 'cents' => 0, 'n30' => 0, 'c30' => 0]; $byKind = [];
$since = time() - 30 * 86400;
foreach ($rows as $r) {
    if ($r['status'] !== 'paid') continue;
    $sum['n']++; $sum['cents'] += $r['cents'];
    if ($r['created'] >= $since) { $sum['n30']++; $sum['c30'] += $r['cents']; }
    $byKind[$r['kind']] = ($byKind[$r['kind']] ?? 0) + 1;
}

// Filtros
$view = array_values(array_filter($rows, function ($r) use ($fk, $q) {
    if ($fk !== '' && $r['kind'] !== $fk) return false;
    if ($q === '') return true;
    foreach ([$r['email'], $r['name'], $r['id'], (string)$r['key']] as $f) if ($f !== '' && stripos($f, $q) !== false) return true;
    return false;
}));

$eur = fn(int $cents) => number_format($cents / 100, 2, ',', '.') . ' €';

// Exportación CSV (sin claves de licencia)
if (($_GET['csv'] ?? '') === '1') {
    $safe = fn($v) => preg_match('/^[=+\-@\t\r]/', (string)$v) ? "'" . $v : (string)$v;
    header('Content-Type: text/csv; charset=utf-8');
    header('Content-Disposition: attachment; filename="orbita-pagos-' . $sel . '-' . date('Y-m-d') . '.csv"');
    $out = fopen('php://output', 'w');
    fwrite($out, "\xEF\xBB\xBF");
    fputcsv($out, ['Fecha', 'Tipo', 'Importe EUR', 'Estado', 'Nombre', 'Correo', 'Sesion de Stripe'], ';');
    foreach ($view as $r) fputcsv($out, [date('Y-m-d H:i', $r['created']), $kinds[$r['kind']] ?? $r['kind'], number_format($r['cents'] / 100, 2, ',', ''), $statuses[$r['status']] ?? $r['status'], $safe($r['name']), $safe($r['email']), $r['id']], ';');
    fclose($out);
    exit;
}

$qs = fn(array $over = []) => '?' . http_build_query(array_filter(array_merge(['tipo' => $fk, 'q' => $q], $over), fn($v) => $v !== ''));

$body = '<div class="top"><div><h1>Licencias y pagos de Órbita</h1><span class="muted">Datos de Stripe</span></div>
<form method="post" action="' . $h($self) . '"><input type="hidden" name="csrf" value="' . $h($_SESSION['csrf']) . '"><input type="hidden" name="action" value="logout"><button class="btn alt">Salir</button></form></div>';
if ($fetchError !== '') $body .= '<p class="err" role="alert">' . $h($fetchError) . '</p>';
else {
    $body .= '<div class="stats"><div class="stat"><span class="muted">Pagos válidos</span><b>' . $sum['n'] . '</b></div>
<div class="stat"><span class="muted">Ingresos</span><b>' . $h($eur($sum['cents'])) . '</b></div>
<div class="stat"><span class="muted">Últimos 30 días</span><b>' . $sum['n30'] . ' · ' . $h($eur($sum['c30'])) . '</b></div>';
    foreach ($kinds as $k => $nm) if (!empty($byKind[$k])) $body .= '<div class="stat"><span class="muted">' . $h($nm) . '</span><b>' . $byKind[$k] . '</b></div>';
    $body .= '</div><h2>Compras</h2>
<form class="filters" method="get" action="' . $h($self) . '">
<label>Buscar por correo, nombre, sesión o clave<input name="q" value="' . $h($q) . '" maxlength="200"></label>
<label>Tipo<select name="tipo"><option value="">Todos</option>';
    foreach ($kinds as $k => $nm) $body .= '<option value="' . $h($k) . '"' . ($fk === $k ? ' selected' : '') . '>' . $h($nm) . '</option>';
    $body .= '</select></label><button>Filtrar</button> <a class="btn alt" href="' . $h($qs(['csv' => '1'])) . '">Descargar CSV</a></form>
<p class="muted">' . count($view) . ' resultados' . (count($rows) >= 500 ? ' (se muestran como máximo las 500 compras más recientes)' : '') . '.</p>
<div class="wrap"><table><thead><tr><th>Fecha</th><th>Tipo</th><th>Importe</th><th>Comprador</th><th>Estado</th><th>Licencia</th></tr></thead><tbody>';
    foreach ($view as $r) {
        $body .= '<tr><td>' . $h(date('d/m/Y H:i', $r['created'])) . '</td><td><span class="tag">' . $h($kinds[$r['kind']] ?? $r['kind']) . '</span></td><td>' . $h($eur($r['cents'])) . '</td><td>' .
            ($r['name'] !== '' ? $h($r['name']) . '<br>' : '') . ($r['email'] !== '' ? $h($r['email']) : '<span class="muted">sin correo</span>') . '<br><small class="muted">' . $h($r['id']) . '</small></td>' .
            '<td><span class="tag ' . $h($r['status']) . '">' . $h($statuses[$r['status']] ?? $r['status']) . '</span>' .
            ($r['kind'] === 'monthly' && $r['sub_status'] !== '' ? '<br><small class="muted">Suscripción ' . $h($subLabels[$r['sub_status']] ?? $r['sub_status']) . ($r['sub_until'] > 0 ? ' · hasta ' . $h(date('d/m/Y', $r['sub_until'])) : '') . '</small>' : '') . '</td><td>' .
            ($r['key'] !== null ? '<details><summary>Ver clave</summary><code>' . $h($r['key']) . '</code></details>' : '<span class="muted">—</span>') . '</td></tr>';
    }
    if (!$view) $body .= '<tr><td colspan="6" class="muted">No hay compras con estos filtros.</td></tr>';
    $body .= '</tbody></table></div>';
}
$body .= '<h2>Regalar una licencia Pro</h2><div class="card"><p class="muted">Pro sin caducidad, ligado al Mac de la persona. Pídele el código de dispositivo (Órbita → Ajustes → Licencia) y su correo. La clave solo funciona en ese Mac.</p>
<form method="post" action="' . $h($self) . '#regalo" id="regalo"><input type="hidden" name="csrf" value="' . $h($_SESSION['csrf']) . '"><input type="hidden" name="action" value="gift">
<label>Correo<input type="email" name="email" maxlength="120" required autocomplete="off" value="' . $h($gift !== null ? (string)($_POST['email'] ?? '') : '') . '"></label>
<label>Código de dispositivo<input name="device" maxlength="48" required autocomplete="off" spellcheck="false" placeholder="32 caracteres" value="' . $h($gift !== null ? (string)($_POST['device'] ?? '') : '') . '"></label>
<label style="display:flex;gap:8px;align-items:center;font-weight:500"><input type="checkbox" name="send" value="1" style="width:auto"' . (($gift === null || !empty($_POST['send'])) ? ' checked' : '') . '> Enviar la clave por correo a esa dirección</label>
<button>Generar clave</button></form>' .
    ($giftError !== '' ? '<p class="err" role="alert">' . $h($giftError) . '</p>' : '') .
    ($gift !== null ? '<p class="okmsg">Clave generada.' . ($giftMail === 'ok' ? ' Enviada por correo a ' . $h(strtolower(trim((string)($_POST['email'] ?? '')))) . '.' : ($giftMail === 'fail' ? '</p><p class="err" role="alert">No se ha podido enviar el correo (mail() ha fallado). Cópiala y envíasela tú.' : ' Envíasela a la persona para que la pegue en Órbita → Ajustes → Licencia.')) . '</p><code>' . $h($gift) . '</code>' : '') . '</div>';
$body .= '<h2>Cambiar la contraseña</h2><div class="card"><form method="post" action="' . $h($self) . '"><input type="hidden" name="csrf" value="' . $h($_SESSION['csrf']) . '"><input type="hidden" name="action" value="hash">
<label>Contraseña nueva (mínimo 12 caracteres)<input type="password" name="password" minlength="12" autocomplete="new-password"></label><button class="btn alt">Generar línea para orbita-private.php</button></form>';
if ($post && $csrfOk && ($_POST['action'] ?? '') === 'hash' && strlen((string)($_POST['password'] ?? '')) >= 12) {
    $body .= '<p class="okmsg">Sustituye la línea admin_hash de orbita-private.php por esta:</p><code>\'admin_hash\' =&gt; \'' . $h(str_replace("'", "\\'", password_hash((string)$_POST['password'], PASSWORD_DEFAULT))) . '\',</code>';
}
$body .= '</div><p class="muted">Las claves de licencia se calculan al momento con tu clave secreta y los pagos de Stripe; no se guarda nada en este servidor. Una clave regalada se puede volver a generar con el mismo correo y código.</p>';
adminPage('Panel', $body);
