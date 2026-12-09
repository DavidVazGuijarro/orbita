<?php
declare(strict_types=1);
// Cafés opcionales y licencia perpetua de Órbita Pro con Stripe Checkout.
// Configuración privada FUERA de la raíz web: ../orbita-private.php

const ORBITA_MIN_CENTS = 200;
const ORBITA_MAX_CENTS = 50000;
const ORBITA_LIFE_CENTS = 1000;
const ORBITA_PAGE = 'https://orbita.davidvazguijarro.es/cafe.php';

function orbitaStripePayment(array $session, bool $live, string $kind, ?int $exactAmount = null): bool {
    $id = $session['id'] ?? '';
    $intent = $session['payment_intent'] ?? null;
    $charge = is_array($intent) ? ($intent['latest_charge'] ?? null) : null;
    $amount = $session['amount_total'] ?? null;
    return is_string($id) && preg_match('/^cs_'.($live ? 'live' : 'test').'_[A-Za-z0-9]{10,200}$/D', $id)
        && ($session['object'] ?? '') === 'checkout.session'
        && ($session['livemode'] ?? null) === $live
        && ($session['status'] ?? '') === 'complete'
        && ($session['payment_status'] ?? '') === 'paid'
        && ($session['currency'] ?? '') === 'eur'
        && is_int($amount) && ($exactAmount === null ? $amount >= ORBITA_MIN_CENTS && $amount <= ORBITA_MAX_CENTS : $amount === $exactAmount)
        && ($session['metadata']['orbita'] ?? '') === $kind
        && is_array($intent) && ($intent['status'] ?? '') === 'succeeded'
        && is_array($charge) && ($charge['paid'] ?? false) === true
        && ($charge['refunded'] ?? true) === false && (int)($charge['amount_refunded'] ?? 1) === 0
        && ($charge['disputed'] ?? true) === false;
}

/** A license is emitted only for the fixed €10 Pro checkout, never for a tip. */
function orbitaStripeLicense(array $session, string $secret, bool $live): ?string {
    if (!orbitaStripePayment($session, $live, 'pro', ORBITA_LIFE_CENTS)
        || strlen($secret) !== SODIUM_CRYPTO_SIGN_SECRETKEYBYTES) return null;
    $body = 'ORB1.'.hash('sha256', ($live ? 'stripe:' : 'stripe-test:').$session['id']);
    return $body.'.'.base64_encode(sodium_crypto_sign_detached($body, $secret));
}

/** A voluntary contribution of at least €3 unlocks the permanent cosmetic Supporter pack. */
function orbitaStripeSupporter(array $session, string $secret, bool $live): ?string {
    if (!orbitaStripePayment($session, $live, 'coffee')
        || (int)($session['amount_total'] ?? 0) < 300
        || strlen($secret) !== SODIUM_CRYPTO_SIGN_SECRETKEYBYTES) return null;
    $body = 'ORBS.'.hash('sha256', ($live ? 'stripe:' : 'stripe-test:').$session['id']);
    return $body.'.'.base64_encode(sodium_crypto_sign_detached($body, $secret));
}

if (PHP_SAPI === 'cli') return;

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

$configPath = null;
foreach ([dirname(__DIR__), dirname(rtrim((string)($_SERVER['DOCUMENT_ROOT'] ?? ''), '/'))] as $dir) {
    if ($dir !== '' && is_readable($dir.'/orbita-private.php')) { $configPath = $dir.'/orbita-private.php'; break; }
}
$c = $configPath !== null ? require $configPath : [];
if (!is_array($c)) $c = [];

function stripe_mode(array $c, bool $live): ?array {
    $api = (string)($c[$live ? 'stripe_live' : 'stripe_test'] ?? '');
    $secret = base64_decode((string)($c[$live ? 'secret' : 'secret_test'] ?? ''), true);
    if (!preg_match('/^[sr]k_'.($live ? 'live' : 'test').'_[A-Za-z0-9]{10,}$/D', $api)
        || $secret === false || strlen($secret) !== SODIUM_CRYPTO_SIGN_SECRETKEYBYTES) return null;
    return ['api' => $api, 'secret' => $secret, 'live' => $live];
}

$extensions = extension_loaded('sodium') && extension_loaded('curl');
$liveMode = $extensions ? stripe_mode($c, true) : null;
$testMode = $extensions ? stripe_mode($c, false) : null;
$sessionId = $_GET['session'] ?? '';
$sessionId = is_string($sessionId) && preg_match('/^cs_(test|live)_[A-Za-z0-9]{10,200}$/D', $sessionId, $m) ? $sessionId : '';
$wantsTest = $sessionId !== '' ? $m[1] === 'test' : (isset($_GET['prueba']) || isset($_POST['prueba']) || $liveMode === null);
$mode = $wantsTest ? $testMode : $liveMode;

function stripe(array $mode, string $method, string $path, array $params = []): ?array {
    $url = 'https://api.stripe.com/v1'.$path;
    $ch = curl_init($method === 'GET' && $params ? $url.'?'.http_build_query($params) : $url);
    $options = [CURLOPT_RETURNTRANSFER => true, CURLOPT_TIMEOUT => 20, CURLOPT_CONNECTTIMEOUT => 5,
        CURLOPT_CUSTOMREQUEST => $method, CURLOPT_USERPWD => $mode['api'].':',
        CURLOPT_HTTPHEADER => ['Stripe-Version: 2024-06-20']];
    if ($method !== 'GET') $options[CURLOPT_POSTFIELDS] = http_build_query($params);
    curl_setopt_array($ch, $options);
    $raw = curl_exec($ch);
    $status = curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
    if (!$raw || $status < 200 || $status >= 300) return null;
    $data = json_decode($raw, true);
    return is_array($data) ? $data : null;
}

/** Eight checkout creations per IP and ten-minute window. */
function checkoutRateLimited(): bool {
    $ip = (string)($_SERVER['REMOTE_ADDR'] ?? 'unknown');
    $file = sys_get_temp_dir().'/orbita-checkout-'.hash('sha256', $ip).'.json';
    $handle = @fopen($file, 'c+');
    if ($handle === false || !flock($handle, LOCK_EX)) return false;
    $raw = stream_get_contents($handle);
    $now = time();
    $times = is_string($raw) ? json_decode($raw, true) : [];
    $times = is_array($times) ? array_values(array_filter($times, fn($time) => is_int($time) && $time > $now - 600)) : [];
    $limited = count($times) >= 8;
    if (!$limited) $times[] = $now;
    ftruncate($handle, 0); rewind($handle); fwrite($handle, json_encode($times)); fflush($handle);
    flock($handle, LOCK_UN); fclose($handle);
    return $limited;
}

$error = '';
if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    $site = (string)($_SERVER['HTTP_SEC_FETCH_SITE'] ?? 'same-origin');
    $plan = ($_POST['plan'] ?? '') === 'vida' ? 'pro' : 'coffee';
    $raw = trim(str_replace(',', '.', (string)($_POST['custom'] ?? '')));
    if ($raw === '') $raw = (string)($_POST['amount'] ?? '');
    $cents = $plan === 'pro' ? ORBITA_LIFE_CENTS : (is_numeric($raw) ? (int)round((float)$raw * 100) : 0);
    if ($mode === null) {
        $error = 'Ahora mismo no se pueden aceptar pagos. Vuelve a intentarlo más tarde.';
    } elseif (!in_array($site, ['same-origin', 'none'], true)) {
        $error = 'Solicitud no válida. Vuelve a cargar la página.';
    } elseif (checkoutRateLimited()) {
        http_response_code(429);
        $error = 'Demasiados intentos. Espera unos minutos antes de volver a probar.';
    } elseif ($plan === 'coffee' && ($cents < ORBITA_MIN_CENTS || $cents > ORBITA_MAX_CENTS)) {
        $error = 'El mínimo son 2 € y el máximo 500 €.';
    } else {
        $name = $plan === 'pro' ? 'Órbita Pro · Licencia para siempre'
            : ($cents >= 300 ? 'Órbita · Nivel Colaborador' : 'Órbita · Café voluntario');
        $description = $plan === 'pro' ? 'Desbloquea Órbita Pro para siempre.'
            : ($cents >= 300 ? 'Desbloquea el nivel Colaborador para siempre.' : 'Apoyo voluntario sin desbloqueo de nivel.');
        $session = stripe($mode, 'POST', '/checkout/sessions', [
            'mode' => 'payment', 'locale' => 'auto',
            'line_items' => [['quantity' => 1, 'price_data' => ['currency' => 'eur', 'unit_amount' => $cents,
                'product_data' => ['name' => $name, 'description' => $description]]]],
            'metadata' => ['orbita' => $plan],
            'payment_intent_data' => ['metadata' => ['orbita' => $plan], 'description' => $name],
            'success_url' => ORBITA_PAGE.'?session={CHECKOUT_SESSION_ID}',
            'cancel_url' => ORBITA_PAGE.($mode['live'] ? '' : '?prueba=1'),
        ]);
        $url = $session['url'] ?? '';
        if (is_string($url) && str_starts_with($url, 'https://checkout.stripe.com/')) { header('Location: '.$url, true, 303); exit; }
        $error = 'Stripe no responde. Prueba de nuevo en un momento; no se te ha cobrado nada.';
    }
}

$shownKey = null;
$supporterKey = null;
$coffeePaid = false;
if ($sessionId !== '' && $mode !== null) {
    $session = stripe($mode, 'GET', '/checkout/sessions/'.$sessionId, ['expand' => ['payment_intent.latest_charge']]);
    if (is_array($session)) {
        $shownKey = orbitaStripeLicense($session, $mode['secret'], $mode['live']);
        $coffeePaid = orbitaStripePayment($session, $mode['live'], 'coffee');
        $supporterKey = orbitaStripeSupporter($session, $mode['secret'], $mode['live']);
    }
    if ($shownKey === null && !$coffeePaid) $error = 'Este pago no está completado o se ha devuelto. Si acabas de pagar, recarga la página en unos segundos.';
}

$test = $mode !== null && !$mode['live'];
$h = fn($value) => htmlspecialchars((string)$value, ENT_QUOTES, 'UTF-8');
?>
<!doctype html><html lang="es"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Apoya Órbita · Órbita Pro</title>
<style>
*{box-sizing:border-box}body{font:17px/1.6 -apple-system,BlinkMacSystemFont,"Segoe UI",system-ui,sans-serif;margin:0;color:#191732;background:#f5f4ff}main{max-width:560px;margin:6vh auto;padding:24px}h1{font-size:34px;line-height:1.15;margin:0 0 10px}p{margin:0 0 14px}.muted{color:#5d5a78}.noads{display:inline-flex;gap:8px;margin:6px 0 22px;padding:8px 14px;border-radius:999px;background:#e8e2ff;color:#3d2ca0}.test,.card{padding:18px;border-radius:16px;background:#fff;border:1px solid #e3e0f5;margin-top:12px}.test{background:#fff4d6;border-color:#f0d58a;color:#6b4e00}.amounts{display:flex;gap:8px;flex-wrap:wrap;margin:8px 0 14px}.amounts input{position:absolute;opacity:0}.amounts label{padding:8px 16px;border-radius:999px;border:1px solid #cfc8f3;cursor:pointer}.amounts input:checked+label{background:#5d43dc;color:#fff}.field{font-size:15px;color:#5d5a78}input[type=text]{font:inherit;width:130px;padding:8px 12px;border:1px solid #cfc8f3;border-radius:10px;margin-left:8px}.pay{width:100%;margin-top:16px;padding:13px;border:0;border-radius:999px;background:#5d43dc;color:#fff;font:600 17px inherit;cursor:pointer}textarea{width:100%;padding:12px;font:15px ui-monospace,Menlo,monospace;border:1px solid #7366cc;border-radius:12px;resize:none}a{color:#513dd1}h2{font-size:20px;margin:0 0 10px}#vida:target{border-color:#5d43dc;box-shadow:0 0 0 3px #e8e2ff}#error{color:#b3261e}.checks{list-style:none;padding:0}.ok{color:#1b7a3a}.ko{color:#b3261e;font-weight:600}
</style></head><body><main>
<h1>Elige tu nivel de Órbita.</h1>
<p class="muted"><strong>Free</strong> seguirá siendo útil para siempre. <strong>Colaborador</strong> se desbloquea desde 3 € y <strong>Pro</strong> cuesta 10 €. Todo es un único pago: sin suscripciones, presión ni ventanas que interrumpan tu trabajo.</p>
<div class="noads"><strong>Sin anuncios. Nunca.</strong></div>
<?php if ($test): ?><div class="test"><strong>Modo de prueba: pagos ficticios.</strong> Usa <code>4242 4242 4242 4242</code>, una fecha futura y cualquier CVC.</div><?php endif; ?>

<?php if ($shownKey !== null): ?>
<div class="card"><p><strong>Órbita Pro ya es tuyo para siempre.</strong> Copia esta clave:</p>
<textarea rows="5" readonly aria-label="Clave de Órbita Pro"><?= $h($shownKey) ?></textarea>
<p class="muted">Pégala en <strong>Órbita → Ajustes → Licencia</strong>. Guarda esta dirección por si reinstalas y no compartas la clave.</p></div>
<?php elseif ($supporterKey !== null): ?>
<div class="card"><p><strong>¡Muchísimas gracias! Ya eres Colaborador.</strong> Copia esta clave para desbloquear hasta 3 proyectos, 3 perfiles de servidor, 4 temas exclusivos, el creador de temas, la transferencia de preferencias y la subida al guardar:</p>
<textarea rows="5" readonly aria-label="Clave de Colaborador de Órbita"><?= $h($supporterKey) ?></textarea>
<p class="muted">Pégala en <strong>Órbita → Ajustes → Licencia</strong>. Esta clave no activa Pro, pero tu privilegio de Colaborador no caduca.</p></div>
<?php elseif ($coffeePaid): ?>
<div class="card"><p><strong>¡Muchísimas gracias por el café!</strong></p><p class="muted">Tu apoyo ayuda a mantener Órbita.</p></div>
<?php elseif ($mode === null): ?>
<div class="card"><p>Ahora mismo no se pueden aceptar pagos. Vuelve a intentarlo más tarde.</p>
<?php if ($wantsTest): $testSecret = base64_decode((string)($c['secret_test'] ?? ''), true); $checks = [
    'Extensión curl de PHP' => extension_loaded('curl'), 'Extensión sodium de PHP' => extension_loaded('sodium'),
    'Configuración privada encontrada fuera de la raíz pública' => $configPath !== null,
    "'stripe_test' tiene formato de clave de prueba" => (bool)preg_match('/^[sr]k_test_[A-Za-z0-9]{10,}$/D', (string)($c['stripe_test'] ?? '')),
    "'secret_test' contiene una clave privada válida" => $testSecret !== false && strlen($testSecret) === 64]; ?>
<ul class="checks"><?php foreach ($checks as $label => $ok): ?><li class="<?= $ok ? 'ok' : 'ko' ?>"><?= $ok ? 'Bien' : 'Falla' ?> · <?= $h($label) ?></li><?php endforeach; ?></ul><?php endif; ?></div>
<?php else: ?>
<form class="card" id="vida" method="post" action="<?= $h(ORBITA_PAGE) ?>">
  <?php if ($test): ?><input type="hidden" name="prueba" value="1"><?php endif; ?><input type="hidden" name="plan" value="vida">
  <h2>Órbita Pro · para siempre</h2><p class="muted">10 €. Un solo pago. Incluye todo Colaborador, proyectos y perfiles ilimitados, y las futuras herramientas profesionales.</p>
  <button class="pay" type="submit">Comprar Órbita Pro · 10 €</button>
</form>
<form class="card" method="post" action="<?= $h(ORBITA_PAGE) ?>">
  <?php if ($test): ?><input type="hidden" name="prueba" value="1"><?php endif; ?>
  <h2>Colaborador · para siempre</h2><p class="muted">Desde 3 €. Incluye 3 proyectos, 3 perfiles, 4 temas exclusivos, creador de temas, preferencias transferibles, subida al guardar e insignia. Con 2 € es solo una propina y no desbloquea el nivel.</p>
  <div class="amounts" role="radiogroup" aria-label="Importe"><?php foreach ([2,3,5] as $value): ?>
    <input type="radio" name="amount" id="a<?= $value ?>" value="<?= $value ?>"<?= $value === 3 ? ' checked' : '' ?>><label for="a<?= $value ?>"><?= $value ?> €</label><?php endforeach; ?>
  </div><label class="field" for="custom">Otro importe</label><input id="custom" name="custom" type="text" inputmode="decimal" placeholder="Ej. 4" autocomplete="off"> €
  <button class="pay" type="submit">Desbloquear Colaborador</button>
</form>
<?php endif; ?>
<?php if ($error !== ''): ?><p id="error" role="alert"><?= $h($error) ?></p><?php endif; ?>
<p class="muted" style="margin-top:22px"><a href="/">Volver a Órbita</a> · <a href="/privacidad.html">Privacidad</a></p>
</main></body></html>
