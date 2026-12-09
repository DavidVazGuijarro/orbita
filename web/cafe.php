<?php
declare(strict_types=1);
// Órbita Pro con Stripe Checkout. Un café (la voluntad, desde 2 €): Pro durante un mes.
// La licencia (10 €), o un café de 10 € o más: Pro para siempre.
// Configuración privada (claves de Stripe y de firma) FUERA de la raíz web: ../orbita-private.php
// Modo prueba (pagos ficticios): cafe.php?prueba=1, o siempre mientras no haya claves live.

const ORBITA_MIN_CENTS = 200;
const ORBITA_MAX_CENTS = 50000;
const ORBITA_LIFE_CENTS = 1000;
const ORBITA_PAGE = 'https://orbita.davidvazguijarro.es/cafe.php';

/**
 * Clave de Órbita Pro si la sesión de Checkout es de Órbita, está cobrada, en euros, llega al mínimo y no se ha devuelto.
 * Desde 10 €: ORB1.<hash>.<firma>, para siempre. Por debajo: ORBM.<hash>.<caduca>.<firma>, un mes desde el pago.
 */
function orbitaStripeLicense(array $session, string $secret, bool $live): ?string {
    $id = $session['id'] ?? '';
    $intent = $session['payment_intent'] ?? null;
    $charge = is_array($intent) ? ($intent['latest_charge'] ?? null) : null;
    if (!is_string($id) || !preg_match('/^cs_'.($live ? 'live' : 'test').'_[A-Za-z0-9]{10,200}$/D', $id)
        || ($session['object'] ?? '') !== 'checkout.session'
        || ($session['livemode'] ?? null) !== $live
        || ($session['status'] ?? '') !== 'complete'
        || ($session['payment_status'] ?? '') !== 'paid'
        || ($session['currency'] ?? '') !== 'eur'
        || (int)($session['amount_total'] ?? 0) < ORBITA_MIN_CENTS
        || !is_int($session['created'] ?? null) || $session['created'] <= 0
        // Solo sesiones creadas por esta página, no otras ventas de la misma cuenta de Stripe.
        || ($session['metadata']['orbita'] ?? '') !== 'pro'
        || !is_array($intent) || ($intent['status'] ?? '') !== 'succeeded'
        // Un cobro devuelto (aunque sea en parte) o disputado invalida el café.
        || !is_array($charge) || ($charge['paid'] ?? false) !== true
        || ($charge['refunded'] ?? true) !== false || (int)($charge['amount_refunded'] ?? 1) !== 0
        || ($charge['disputed'] ?? true) !== false
        || strlen($secret) !== SODIUM_CRYPTO_SIGN_SECRETKEYBYTES) return null;
    $hash = hash('sha256', ($live ? 'stripe:' : 'stripe-test:').$id);
    if ((int)$session['amount_total'] >= ORBITA_LIFE_CENTS) {
        $body = 'ORB1.'.$hash;
    } else {
        $until = (new DateTimeImmutable('@'.$session['created']))->modify('+1 month')->getTimestamp();
        $body = 'ORBM.'.$hash.'.'.$until;
    }
    return $body.'.'.base64_encode(sodium_crypto_sign_detached($body, $secret));
}

if (PHP_SAPI === 'cli') return;

ini_set('display_errors', '0');
date_default_timezone_set('Europe/Madrid');
header('Cache-Control: no-store');
header('Referrer-Policy: no-referrer');
header('X-Robots-Tag: noindex, nofollow');
header('X-Frame-Options: DENY');

// En la carpeta padre de la de cafe.php (o de DOCUMENT_ROOT, que en algunos hostings no es la ruta real).
$configPath = null;
foreach ([dirname(__DIR__), dirname(rtrim((string)($_SERVER['DOCUMENT_ROOT'] ?? ''), '/'))] as $dir) {
    if ($dir !== '' && is_readable($dir.'/orbita-private.php')) { $configPath = $dir.'/orbita-private.php'; break; }
}
$c = $configPath !== null ? require $configPath : [];
if (!is_array($c)) $c = [];

/** Claves de un modo (live o prueba), solo si están completas y son del modo correcto. */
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

// El identificador de la sesión dice su modo; si no, ?prueba=1 o la falta de claves live eligen prueba.
$sessionId = $_GET['session'] ?? '';
$sessionId = is_string($sessionId) && preg_match('/^cs_(test|live)_[A-Za-z0-9]{10,200}$/D', $sessionId, $m) ? $sessionId : '';
$wantsTest = $sessionId !== '' ? $m[1] === 'test' : (isset($_GET['prueba']) || isset($_POST['prueba']) || $liveMode === null);
$mode = $wantsTest ? $testMode : $liveMode;

/** Llamada a la API de Stripe. Devuelve el JSON o null. */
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

$error = '';
// Crear el pago: formulario normal, Stripe aloja la página de cobro (tarjeta, Apple Pay, Google Pay y lo que actives en Stripe).
if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    $raw = trim(str_replace(',', '.', (string)($_POST['custom'] ?? '')));
    if ($raw === '') $raw = (string)($_POST['amount'] ?? '');
    if (($_POST['plan'] ?? '') === 'vida') $raw = (string)(ORBITA_LIFE_CENTS / 100);
    $cents = is_numeric($raw) ? (int)round((float)$raw * 100) : 0;
    if ($mode === null) {
        $error = 'Ahora mismo no se pueden aceptar cafés. Vuelve a intentarlo más tarde.';
    } elseif ($cents < ORBITA_MIN_CENTS || $cents > ORBITA_MAX_CENTS) {
        $error = 'El mínimo son 2 € (y el máximo 500 €).';
    } else {
        $life = $cents >= ORBITA_LIFE_CENTS;
        $name = $life ? 'Órbita Pro · Licencia para siempre' : 'Órbita Pro · Un café';
        $session = stripe($mode, 'POST', '/checkout/sessions', [
            'mode' => 'payment',
            'locale' => 'auto',
            'line_items' => [[
                'quantity' => 1,
                'price_data' => ['currency' => 'eur', 'unit_amount' => $cents,
                    'product_data' => ['name' => $name,
                        'description' => ($life ? 'Órbita Pro para siempre.' : 'Órbita Pro durante un mes.').' Sin anuncios, nunca.']],
            ]],
            'metadata' => ['orbita' => 'pro'],
            'payment_intent_data' => ['metadata' => ['orbita' => 'pro'], 'description' => $name],
            'success_url' => ORBITA_PAGE.'?session={CHECKOUT_SESSION_ID}',
            'cancel_url' => ORBITA_PAGE.($mode['live'] ? '' : '?prueba=1'),
        ]);
        $url = $session['url'] ?? '';
        if (is_string($url) && str_starts_with($url, 'https://checkout.stripe.com/')) {
            header('Location: '.$url, true, 303);
            exit;
        }
        $error = 'Stripe no responde. Prueba de nuevo en un momento; no se te ha cobrado nada.';
    }
}

// Vuelta de Stripe (y enlace para volver a ver la clave): cafe.php?session=ID.
$shownKey = null;
if ($sessionId !== '' && $mode !== null) {
    $session = stripe($mode, 'GET', '/checkout/sessions/'.$sessionId, ['expand' => ['payment_intent.latest_charge']]);
    $shownKey = is_array($session) ? orbitaStripeLicense($session, $mode['secret'], $mode['live']) : null;
    if ($shownKey === null) $error = 'Este pago no está completado o se ha devuelto, así que no hay clave. Si acabas de pagar, recarga la página en unos segundos.';
}

$test = $mode !== null && !$mode['live'];
// Qué da la clave mostrada: null (para siempre) o la fecha en que acaba el mes.
$shownUntil = null;
if ($shownKey !== null && str_starts_with($shownKey, 'ORBM.')) $shownUntil = (int)explode('.', $shownKey)[2];
$h = fn($v) => htmlspecialchars((string)$v, ENT_QUOTES, 'UTF-8');
header('Content-Type: text/html; charset=utf-8');
?>
<!doctype html>
<html lang="es"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Invítame a un café · Órbita Pro</title>
<style>
*{box-sizing:border-box}body{font:17px/1.6 -apple-system,BlinkMacSystemFont,"Segoe UI",system-ui,sans-serif;margin:0;color:#191732;background:#f5f4ff}
main{max-width:560px;margin:8vh auto;padding:24px}h1{font-size:34px;line-height:1.15;margin:0 0 10px}p{margin:0 0 14px}.muted{color:#5d5a78}
.noads{display:inline-flex;align-items:center;gap:8px;margin:6px 0 22px;padding:8px 14px;border-radius:999px;background:#e8e2ff;color:#3d2ca0;font-size:15px}
.test{display:flex;gap:10px;align-items:flex-start;padding:12px 16px;border-radius:14px;background:#fff4d6;border:1px solid #f0d58a;color:#6b4e00;font-size:15px;margin-bottom:10px}
.test svg{flex:none;margin-top:3px}code{font:14px ui-monospace,Menlo,monospace;background:#fde9b3;padding:1px 5px;border-radius:5px}
.card{background:#fff;border:1px solid #e3e0f5;border-radius:18px;padding:22px;margin-top:10px}
.amounts{display:flex;gap:8px;flex-wrap:wrap;margin:6px 0 14px}
.amounts input{position:absolute;opacity:0;pointer-events:none}
.amounts label{padding:8px 16px;border-radius:999px;border:1px solid #cfc8f3;background:#fff;color:#3d2ca0;cursor:pointer;font-size:17px}
.amounts input:checked+label{background:#5d43dc;border-color:#5d43dc;color:#fff}
.amounts input:focus-visible+label{outline:2px solid #5d43dc;outline-offset:2px}
.field{font-size:15px;color:#5d5a78}input[type=text]{font:inherit;width:130px;padding:8px 12px;border:1px solid #cfc8f3;border-radius:10px;margin-left:8px}
.pay{display:flex;align-items:center;justify-content:center;gap:10px;width:100%;margin-top:18px;padding:13px;border:0;border-radius:999px;background:#5d43dc;color:#fff;font:600 17px/1.2 inherit;font-family:inherit;cursor:pointer}
.pay:hover{background:#4d35c4}.methods{text-align:center;font-size:14px;margin:10px 0 0}
#error{color:#b3261e;margin-top:12px}
textarea{width:100%;padding:12px;font:15px ui-monospace,Menlo,monospace;border:1px solid #7366cc;border-radius:12px;resize:none}
.checks{list-style:none;padding:0;margin:12px 0;font-size:15px}.checks li{padding:4px 0}.ok{color:#1b7a3a}.ko{color:#b3261e;font-weight:600}
a{color:#513dd1}h2{font-size:20px;margin:0 0 10px}h2 .muted{font-weight:400}
#vida:target{border-color:#5d43dc;box-shadow:0 0 0 3px #e8e2ff}
</style></head>
<body><main>
<h1>Invítame a un café.</h1>
<p class="muted">Órbita es gratis y la hago en mis ratos libres. Con un café, la voluntad desde 2&nbsp;€, tienes <strong>Órbita Pro durante un mes</strong>; con la licencia de 10&nbsp;€, <strong>para siempre</strong>. Pro es: varios proyectos a la vez, editor dividido, temas propios, perfiles de servidor, subida al guardar y preferencias compartidas.</p>
<div class="noads"><svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="m5.6 5.6 12.8 12.8"/></svg><span><strong>Sin anuncios. Nunca.</strong></span></div>

<?php if ($test): ?>
<div class="test" role="note"><svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M9 3h6M10 3v6l-5 9a2 2 0 0 0 1.7 3h10.6a2 2 0 0 0 1.7-3l-5-9V3"/><path d="M7.5 15h9"/></svg>
<span><strong>Modo de prueba: pagos ficticios.</strong> No se cobra nada. Paga con la tarjeta <code>4242 4242 4242 4242</code>, cualquier fecha futura y cualquier CVC. La clave solo sirve en las versiones de prueba de Órbita.</span></div>
<?php endif; ?>

<?php if ($shownKey !== null): ?>
<div class="card"><p><strong>¡Gracias por el café!</strong> Esta es tu clave de Órbita Pro <?= $shownUntil === null ? '<strong>para siempre</strong>' : 'hasta el <strong>'.$h(date('j/n/Y', $shownUntil)).'</strong>' ?>:</p>
<textarea rows="5" readonly aria-label="Clave de Órbita Pro" onclick="this.select()"><?= $h($shownKey) ?></textarea>
<p class="muted" style="margin-top:12px">Cópiala en <strong>Órbita → Ajustes → Licencia</strong> y pulsa Activar licencia. Guarda la dirección de esta página para recuperarla si reinstalas. No la compartas.</p></div>
<?php elseif ($mode === null): ?>
<div class="card"><p>Ahora mismo no se pueden aceptar cafés. Vuelve a intentarlo más tarde.</p>
<?php if ($wantsTest):
    // Solo en modo prueba: qué falla, sin mostrar ninguna clave.
    $testSecret = base64_decode((string)($c['secret_test'] ?? ''), true);
    $checks = [
        'Extensión curl de PHP' => extension_loaded('curl'),
        'Extensión sodium de PHP' => extension_loaded('sodium'),
        'orbita-private.php encontrado (en '.dirname(__DIR__).')' => $configPath !== null,
        'orbita-private.php devuelve un array' => $configPath !== null && $c !== [],
        "'stripe_test' empieza por sk_test_ (o rk_test_)" => (bool)preg_match('/^[sr]k_test_[A-Za-z0-9]{10,}$/D', (string)($c['stripe_test'] ?? '')),
        "'secret_test' es la clave privada de prueba (base64 de 64 bytes)" => $testSecret !== false && strlen($testSecret) === 64,
    ]; ?>
<ul class="checks"><?php foreach ($checks as $label => $ok): ?><li class="<?= $ok ? 'ok' : 'ko' ?>"><?= $ok ? 'Bien' : 'Falla' ?> · <?= $h($label) ?></li><?php endforeach; ?></ul>
<p class="muted" style="font-size:14px">Esta lista solo aparece en modo prueba y no muestra ninguna clave.</p>
<?php endif; ?></div>
<?php else: ?>
<form class="card" method="post" action="<?= $h(ORBITA_PAGE) ?>">
  <?php if ($test): ?><input type="hidden" name="prueba" value="1"><?php endif; ?>
  <h2>Un café <span class="muted">· Pro durante un mes</span></h2>
  <span class="field">¿Cuánto quieres poner?</span>
  <div class="amounts" role="radiogroup" aria-label="Importe">
    <?php foreach ([2, 3, 5] as $v): ?>
    <input type="radio" name="amount" id="a<?= $v ?>" value="<?= $v ?>"<?= $v === 3 ? ' checked' : '' ?>><label for="a<?= $v ?>"><?= $v ?> €</label>
    <?php endforeach; ?>
  </div>
  <label class="field" for="custom">Otro importe</label><input id="custom" name="custom" type="text" inputmode="decimal" placeholder="Ej. 4" autocomplete="off"> €
  <p class="field" style="margin:8px 0 0">Si pones 10&nbsp;€ o más, Pro es para siempre.</p>
  <button class="pay" type="submit"><svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M17 8h1a4 4 0 0 1 0 8h-1"/><path d="M3 8h14v9a4 4 0 0 1-4 4H7a4 4 0 0 1-4-4V8z"/><path d="M6 2v2M10 2v2M14 2v2"/></svg>Invitar al café</button>
  <p class="methods muted">Pago seguro con Stripe: tarjeta, Apple Pay, Google Pay y más.</p>
</form>
<form class="card" id="vida" method="post" action="<?= $h(ORBITA_PAGE) ?>">
  <?php if ($test): ?><input type="hidden" name="prueba" value="1"><?php endif; ?>
  <input type="hidden" name="plan" value="vida">
  <h2>Licencia <span class="muted">· Pro para siempre</span></h2>
  <p class="muted">Un solo pago de 10&nbsp;€. Sin suscripciones ni renovaciones.</p>
  <button class="pay" type="submit"><svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 12c-2-2.7-4-4-6-4a4 4 0 0 0 0 8c2 0 4-1.3 6-4zm0 0c2 2.7 4 4 6 4a4 4 0 0 0 0-8c-2 0-4 1.3-6 4z"/></svg>Comprar la licencia · 10&nbsp;€</button>
</form>
<script>
// Al escribir otro importe se desmarcan los botones, y al elegir un botón se vacía el campo.
const custom = document.getElementById('custom');
custom.addEventListener('input', () => { if (custom.value.trim()) document.querySelectorAll('.amounts input').forEach(r => r.checked = false); });
document.querySelectorAll('.amounts input').forEach(r => r.addEventListener('change', () => { custom.value = ''; }));
</script>
<?php endif; ?>
<?php if ($error !== ''): ?><p id="error" role="alert"><?= $h($error) ?></p><?php endif; ?>
<p class="muted" style="margin-top:22px"><a href="/">Volver a Órbita</a></p>
</main></body></html>
