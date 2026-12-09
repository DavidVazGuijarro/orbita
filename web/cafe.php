<?php
declare(strict_types=1);
// Cafés opcionales y licencia perpetua de Órbita Pro con Stripe Checkout.
// Configuración privada FUERA de la raíz web: ../orbita-private.php

const ORBITA_MIN_CENTS = 300;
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
        && is_int($amount) && ($exactAmount === null ? $amount >= 200 /* incluye cafés anteriores */ && $amount <= ORBITA_MAX_CENTS : $amount === $exactAmount)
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
        || (int)($session['amount_total'] ?? 0) < ORBITA_MIN_CENTS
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
    $cents = $plan === 'pro' ? ORBITA_LIFE_CENTS : (preg_match('/^[0-9]{1,3}(?:[.][0-9]{1,2})?$/D', $raw) ? (int)round((float)$raw * 100) : 0);
    if ($mode === null) {
        $error = 'Ahora mismo no se pueden aceptar pagos. Vuelve a intentarlo más tarde.';
    } elseif (!in_array($site, ['same-origin', 'none'], true)) {
        $error = 'Solicitud no válida. Vuelve a cargar la página.';
    } elseif (checkoutRateLimited()) {
        http_response_code(429);
        $error = 'Demasiados intentos. Espera unos minutos antes de volver a probar.';
    } elseif ($plan === 'coffee' && ($cents < ORBITA_MIN_CENTS || $cents > ORBITA_MAX_CENTS)) {
        $error = 'El mínimo son 3 € y el máximo 500 €.';
    } else {
        $name = $plan === 'pro' ? 'Órbita Pro · Licencia para siempre'
            : 'Órbita · Nivel Colaborador';
        $description = $plan === 'pro' ? 'Desbloquea Órbita Pro para siempre.'
            : 'Desbloquea el nivel Colaborador para siempre.';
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
<title>Licencias · Órbita</title>
<style>
*{box-sizing:border-box}
body{margin:0;color:#242138;background:radial-gradient(ellipse at top right,#e5e1fc,transparent 58%),#f7f7fb;font:16px/1.5 system-ui,sans-serif;min-height:100vh}
main{width:min(100% - 32px,920px);margin:auto;padding:24px 0 42px}
nav,footer{display:flex;align-items:center;justify-content:space-between;gap:12px}
nav{padding-bottom:18px;border-bottom:1px solid #dcd9e8}
a{color:#493aa8;text-underline-offset:.2em}
.brand{font-weight:750;color:#211d36;text-decoration:none;font-size:21px}
.brand::before{content:"";display:inline-block;width:18px;height:18px;border:4px solid #7153d8;border-radius:50%;vertical-align:-3px;margin-right:8px}
header{margin:clamp(28px,6vw,64px) 0 24px}h1{font-size:clamp(32px,6vw,56px);line-height:1.04;letter-spacing:-.05em;margin:0 0 12px}
h2{font-size:24px;margin:0}p{margin:8px 0 14px}.muted,small{color:#59566c}
.plans{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:16px}
.card,.test{padding:clamp(20px,3vw,32px);border:1px solid #dcd9e8;border-radius:20px;background:#fff}
form.card{display:flex;flex-direction:column;scroll-margin-top:16px}
#vida{background:linear-gradient(145deg,#2c254c,#201b36);color:white}
#vida .price small,#vida li{color:#e1dded}
.price{font-size:38px;letter-spacing:-.04em;font-weight:700;margin:4px 0}
.price small{font-size:14px;letter-spacing:normal;font-weight:500}
ul{padding-left:20px;margin:12px 0 20px}li+li{margin-top:5px}
fieldset{border:0;margin:0;padding:0}legend,.field{font-weight:600;font-size:14px}
.amounts{display:flex;gap:8px;margin:6px 0 12px}.amounts input{position:absolute;opacity:0}
.amounts label,input[type=text]{border:1px solid #bdb8d3;border-radius:9px;padding:7px 14px}
.amounts label{cursor:pointer}.amounts input:checked+label{background:#e8e3ff;color:#35258a;border-color:#6852c6}.amounts input:focus-visible+label,:focus-visible{outline:3px solid #9975ef;outline-offset:3px}
input[type=text]{font:inherit;width:85px;margin-left:6px}.pay{margin-top:auto;width:100%;border:0;border-radius:10px;padding:13px;font:inherit;font-weight:650;cursor:pointer;background:#5140ae;color:white}
#vida .pay{background:#e8e2ff;color:#302557}.pay:hover{filter:brightness(.94)}
.test{padding:12px 18px;background:#fff7de;color:#624911;margin:12px 0}
textarea{width:100%;padding:12px;border-radius:10px;font:14px/1.5 ui-monospace,monospace}
footer{margin-top:22px}.checks{list-style:none;padding:0}.ok{color:#17643e}.ko,#error{color:#a12729}
@media(max-width:640px){.plans{grid-template-columns:1fr}}
</style></head><body><main>
<nav aria-label="Navegación"><a class="brand" href="/">Órbita</a><a href="/#niveles">Comparar niveles</a></nav>
<header><h1>Licencias de Órbita</h1><p class="muted">Free es gratis para siempre. Colaborador y Pro se activan con un único pago.</p></header>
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
<div class="plans">
<form class="card" id="colaborador" method="post" action="<?= $h(ORBITA_PAGE) ?>">
  <?php if ($test): ?><input type="hidden" name="prueba" value="1"><?php endif; ?>
  <h2>Colaborador</h2><p class="price"><small>Desde</small> 3 €</p>
  <ul><li>Hasta 3 proyectos y 3 perfiles de servidor</li><li>4 temas exclusivos, creador de temas e insignia</li><li>Transferencia de preferencias y subida al guardar</li></ul>
  <fieldset><legend>Elige tu aportación</legend><div class="amounts"><?php foreach ([3,5] as $value): ?>
    <input type="radio" name="amount" id="a<?= $value ?>" value="<?= $value ?>"<?= $value === 3 ? ' checked' : '' ?>><label for="a<?= $value ?>"><?= $value ?> €</label><?php endforeach; ?>
  </div></fieldset><p><label class="field" for="custom">O escribe otro importe</label> <input id="custom" name="custom" type="text" inputmode="decimal" placeholder="3–500" autocomplete="off"> €</p>
  <button class="pay" type="submit">Activar Colaborador</button>
</form>
<form class="card" id="vida" method="post" action="<?= $h(ORBITA_PAGE) ?>">
  <?php if ($test): ?><input type="hidden" name="prueba" value="1"><?php endif; ?><input type="hidden" name="plan" value="vida">
  <h2>Órbita Pro</h2><p class="price">10 € <small>para siempre</small></p>
  <ul><li>Todo lo que incluye Colaborador</li><li>Proyectos simultáneos ilimitados</li><li>Perfiles de servidor ilimitados</li><li>Acceso a las futuras herramientas profesionales</li></ul>
  <button class="pay" type="submit">Comprar Pro · 10 €</button>
</form>
</div>
<?php endif; ?>
<?php if ($error !== ''): ?><p id="error" role="alert"><?= $h($error) ?></p><?php endif; ?>
<footer><a href="/">Volver a Órbita</a><a href="/privacidad.html">Privacidad</a></footer>
</main></body></html>
