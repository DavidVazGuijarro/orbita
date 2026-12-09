<?php
declare(strict_types=1);
// Cafés opcionales y licencia perpetua de Órbita Pro con Stripe Checkout.
// Configuración privada FUERA de la raíz web: ../orbita-private.php

const ORBITA_MIN_CENTS = 300;
const ORBITA_MAX_CENTS = 50000;
const ORBITA_LIFE_CENTS = 1500;
// La página vive en /proyectos/orbita/. El host antiguo sigue sirviendo la misma carpeta para las versiones ya instaladas de la app.
define('ORBITA_PAGE', strtolower((string)($_SERVER['HTTP_HOST'] ?? '')) === 'orbita.davidvazguijarro.es'
    ? 'https://orbita.davidvazguijarro.es/cafe.php'
    : 'https://davidvazguijarro.es/proyectos/orbita/cafe.php');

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

function signedLicense(array $session, string $secret, bool $live, string $prefix): ?string {
    if (strlen($secret) !== SODIUM_CRYPTO_SIGN_SECRETKEYBYTES) return null;
    $body = $prefix.'.'.hash('sha256', ($live ? 'stripe:' : 'stripe-test:').$session['id']);
    return $body.'.'.base64_encode(sodium_crypto_sign_detached($body, $secret));
}

function orbitaStripeLicense(array $session, string $secret, bool $live): ?string {
    if (!orbitaStripePayment($session, $live, 'pro', ORBITA_LIFE_CENTS)
        && !orbitaStripePayment($session, $live, 'pro', 1000)
        && !orbitaStripePayment($session, $live, 'plus-upgrade', 700)) return null;
    return signedLicense($session, $secret, $live, 'ORB1');
}

function plusLicense(array $session, string $secret, bool $live): ?string {
    return orbitaStripePayment($session, $live, 'plus', 800) ? signedLicense($session, $secret, $live, 'ORBP') : null;
}

function validPlus(string $token, string $secret): bool {
    if (!preg_match('/^(ORBP[.][0-9a-f]{64})[.]([A-Za-z0-9+\/=]{88})$/D', trim($token), $m)) return false;
    $sig = base64_decode($m[2], true);
    return is_string($sig) && strlen($sig) === 64
        && sodium_crypto_sign_verify_detached($sig, $m[1], sodium_crypto_sign_publickey_from_secretkey($secret));
}

function orbitaStripeSupporter(array $session, string $secret, bool $live): ?string {
    $coffee = orbitaStripePayment($session, $live, 'coffee') && $session['amount_total'] >= 300;
    $monthly = in_array($session['amount_total'] ?? null, [300,500], true)
        && ($session['mode'] ?? '') === 'subscription' && orbitaStripePayment($session, $live, 'monthly');
    return $coffee || $monthly ? signedLicense($session, $secret, $live, 'ORBS') : null;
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
$docRoot = rtrim((string)($_SERVER['DOCUMENT_ROOT'] ?? ''), '/');
foreach ([dirname(__DIR__), dirname($docRoot), dirname(__DIR__, 3)] as $dir) {
    if ($dir === '' || $dir === '.' || $dir === '/') continue;
    // Nunca se lee la configuración desde dentro de la raíz web.
    if ($docRoot !== '' && ($dir === $docRoot || strpos($dir.'/', $docRoot.'/') === 0)) continue;
    if (is_readable($dir.'/orbita-private.php')) { $configPath = $dir.'/orbita-private.php'; break; }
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

$en = ($_GET['lang'] ?? $_POST['lang'] ?? '') === 'en';
$t = fn(string $es, string $english): string => $en ? $english : $es;
$lang = $en ? 'en' : 'es';
$supportPage = ($_GET['monthly'] ?? '') === '1';
$fromPro = $supportPage && ($_GET['from'] ?? '') === 'pro';
$base = ORBITA_PAGE.'?lang='.$lang.($supportPage ? '&monthly=1' : '').($fromPro ? '&from=pro' : '');
$portal = (string)($c[$wantsTest ? 'portal_test' : 'portal_live'] ?? '');
$monthlyEnabled = (bool)preg_match('~^https://billing[.]stripe[.]com/p/login/[A-Za-z0-9_]+$~D', $portal);
$error = '';
if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    $site = (string)($_SERVER['HTTP_SEC_FETCH_SITE'] ?? 'same-origin');
    $plan = $_POST['plan'] ?? 'coffee';
    if ($plan === 'vida') $plan = 'pro';
    $raw = trim(str_replace(',', '.', (string)($_POST['custom'] ?? '')));
    if ($raw === '') $raw = (string)($_POST['amount'] ?? '');
    $cents = match ($plan) {
        'pro' => ORBITA_LIFE_CENTS, 'plus' => 800, 'plus-upgrade' => 700,
        default => preg_match('/^[0-9]{1,3}(?:[.][0-9]{1,2})?$/D', $raw) ? (int)round((float)$raw * 100) : 0
    };
    if ($mode === null) {
        $error = $t('Ahora mismo no se pueden aceptar pagos. Vuelve a intentarlo más tarde.', 'Payments are unavailable. Try again later.');
    } elseif (!in_array($site, ['same-origin', 'none'], true)) {
        $error = $t('Solicitud no válida. Vuelve a cargar la página.', 'Invalid request. Reload the page.');
    } elseif (checkoutRateLimited()) {
        http_response_code(429);
        $error = $t('Demasiados intentos. Espera unos minutos antes de volver a probar.', 'Too many attempts. Try again in a few minutes.');
    } elseif ($plan === 'coffee' && ($cents < ORBITA_MIN_CENTS || $cents > ORBITA_MAX_CENTS)) {
        $error = $t('El mínimo son 3 € y el máximo 500 €.', 'Choose an amount between €3 and €500.');
    } elseif (!in_array($plan, ['pro','plus','coffee','plus-upgrade','monthly'], true)) {
        $error = $t('Nivel desconocido.', 'Unknown plan.');
    } elseif ($plan === 'monthly' && (!$monthlyEnabled || !in_array($cents, [300,500], true))) {
        $error = $t('Aportación mensual no disponible.', 'Monthly support is unavailable.');
    } elseif ($plan === 'plus-upgrade' && !validPlus((string)($_POST['license'] ?? ''), $mode['secret'])) {
        $error = $t('Introduce una licencia Plus válida.', 'Enter a valid Plus license.');
    } elseif ($plan === 'coffee' && $cents >= 800 && empty($_POST['support_only'])) {
        $error = $t('Por este importe puedes elegir Plus (8 €) o Pro (15 €). Para aportar como Colaborador, confirma la casilla del formulario.', 'You can choose Plus (€8) or Pro (€15). To contribute as a Supporter instead, confirm the checkbox.');
    } else {
        $monthly = $plan === 'monthly';
        $name = match ($plan) {
            'pro', 'plus-upgrade' => 'Órbita Pro', 'plus' => 'Órbita Plus',
            'monthly' => $t('Apoyo mensual a Órbita','Monthly support for Órbita'),
            default => $t('Órbita Colaborador','Órbita Supporter')
        };
        $price = ['currency' => 'eur', 'unit_amount' => $cents, 'product_data' => ['name' => $name]];
        if ($monthly) $price['recurring'] = ['interval' => 'month'];
        $params = [
            'mode' => $monthly ? 'subscription' : 'payment', 'locale' => $lang,
            'line_items' => [['quantity' => 1, 'price_data' => $price]],
            'metadata' => ['orbita' => $plan],
            'success_url' => $base.'&session={CHECKOUT_SESSION_ID}',
            'cancel_url' => $base.($mode['live'] ? '' : '&prueba=1'),
        ];
        $params[$monthly ? 'subscription_data' : 'payment_intent_data'] = ['metadata' => ['orbita' => $plan]];
        $session = stripe($mode, 'POST', '/checkout/sessions', $params);
        $url = $session['url'] ?? '';
        if (is_string($url) && str_starts_with($url, 'https://checkout.stripe.com/')) { header('Location: '.$url, true, 303); exit; }
        $error = $t('Stripe no responde. Prueba de nuevo en un momento; no se te ha cobrado nada.', 'Stripe is unavailable. Try again in a moment.');
    }
}

$plusKey = null;
$shownKey = null;
$supporterKey = null;
$coffeePaid = false;
if ($sessionId !== '' && $mode !== null) {
    $session = stripe($mode, 'GET', '/checkout/sessions/'.$sessionId, ['expand' => ['payment_intent.latest_charge']]);
    if (is_array($session)) {
        if (($session['metadata']['orbita'] ?? '') === 'monthly' && is_string($session['invoice'] ?? null)
            && preg_match('/^in_[A-Za-z0-9]+$/D', $session['invoice'])) {
            $invoice = stripe($mode, 'GET', '/invoices/'.$session['invoice'], ['expand' => ['payment_intent.latest_charge']]);
            if (($invoice['billing_reason'] ?? '') === 'subscription_create' && ($invoice['paid'] ?? false)
                && ($invoice['subscription'] ?? null) === ($session['subscription'] ?? '')
                && ($invoice['amount_paid'] ?? null) === ($session['amount_total'] ?? 0)) {
                $session['payment_intent'] = $invoice['payment_intent'];
            }
        }
        $plusKey = plusLicense($session, $mode['secret'], $mode['live']);
        $shownKey = orbitaStripeLicense($session, $mode['secret'], $mode['live']);
        $coffeePaid = orbitaStripePayment($session, $mode['live'], 'coffee');
        $supporterKey = orbitaStripeSupporter($session, $mode['secret'], $mode['live']);
    }
    if ($shownKey === null && $plusKey === null && $supporterKey === null && !$coffeePaid) $error = $t('Este pago no está completado o se ha devuelto. Si acabas de pagar, recarga la página en unos segundos.', 'Payment could not be verified. If you have just paid, reload in a few seconds.');
}

$test = $mode !== null && !$mode['live'];
$h = fn($value) => htmlspecialchars((string)$value, ENT_QUOTES, 'UTF-8');
?>
<!doctype html><html lang="<?= $lang ?>"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title><?= $t('Licencias','Licenses') ?> · Órbita</title>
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
</style>
</head><body><main>
<nav><a class="brand" href="<?= $en ? 'https://davidvazguijarro.es/proyectos/orbita/en/' : 'https://davidvazguijarro.es/proyectos/orbita/' ?>">Órbita</a><a href="?<?= $h(http_build_query(array_merge(array_intersect_key($_GET,array_flip(['session','prueba','monthly','from'])),['lang'=>$en?'es':'en']))) ?>"><?= $en ? 'Español' : 'English' ?></a></nav>
<?php if ($supportPage): ?><header><h1><?= $t('Apoyar el desarrollo de Órbita','Support Órbita development') ?></h1></header><?php else: ?>
<header><h1><?= $t('Licencias de Órbita','Órbita licenses') ?></h1><p><?= $t('Un pago por licencia. Free es gratis para siempre.','Pay once for a license. Free stays free.') ?></p></header><?php endif; ?>
<?php if ($test): ?><p class="test"><?= $t('Modo de prueba. Usa 4242 4242 4242 4242, una fecha futura y cualquier CVC.', 'Test mode. Use 4242 4242 4242 4242, a future expiry and any CVC.') ?></p><?php endif; ?>
<?php if ($error): ?><p role="alert" id="error"><?= $h($error) ?></p><?php endif; ?>
<?php if ($fromPro && $supporterKey && ($session['metadata']['orbita'] ?? '') === 'monthly'): ?>
<section class="card"><h2><?= $t('Gracias por tu apoyo','Thank you for your support') ?></h2><p><?= $t('Tu licencia Pro sigue activa. Puedes gestionar la aportación desde Stripe.', 'Your Pro license remains active. Manage your contribution in Stripe.') ?></p></section>
<?php elseif ($shownKey || $plusKey || $supporterKey): ?>
<section class="card"><h2><?= $shownKey ? 'Órbita Pro' : ($plusKey ? 'Órbita Plus' : $t('Colaborador','Supporter')) ?></h2><p><?= $t('Guarda tu clave y pégala en Órbita → Ajustes → Licencia.', 'Save your key and paste it into Órbita → Settings → License.') ?></p><textarea readonly rows="4" aria-label="License"><?= $h($shownKey ?? $plusKey ?? $supporterKey) ?></textarea></section>
<?php elseif ($coffeePaid): ?><p><?= $t('Gracias por tu apoyo.','Thank you for supporting Órbita.') ?></p>
<?php elseif (!$mode): ?><section class="card"><?= $t('Los pagos no están disponibles.','Payments are unavailable.') ?>
<?php if ($wantsTest): ?><ul><?php foreach (['PHP curl'=>extension_loaded('curl'),'PHP sodium'=>extension_loaded('sodium'),'orbita-private.php'=>$configPath !== null,'stripe_test'=>preg_match('/^[sr]k_test_[A-Za-z0-9]{10,}$/D',(string)($c['stripe_test']??'')),'secret_test'=>strlen((string)base64_decode((string)($c['secret_test']??''),true))===64] as $label=>$ok): ?><li><?= $ok?'✓':'×' ?> <?= $h($label) ?></li><?php endforeach; ?></ul><?php endif; ?></section>
<?php else: $action = $h($base.($test ? '&prueba=1' : '')); ?>
<?php if (!$supportPage): ?><div class="plans">
<form class="card" id="vida" method="post" action="<?= $action ?>"><input type="hidden" name="plan" value="pro"><h2>Órbita Pro</h2><p class="price">15 €</p><p><?= $t('Historial local, tareas por proyecto y todo Plus. Proyectos y perfiles ilimitados.', 'Local history, project tasks and everything in Plus. Unlimited projects and profiles.') ?></p><button class="pay"><?= $t('Comprar Pro','Buy Pro') ?> · 15 €</button><a style="color:inherit" href="#plus"><?= $t('Ver otros niveles','See other plans') ?></a></form>
<form class="card" id="plus" method="post" action="<?= $action ?>"><input type="hidden" name="plan" value="plus"><h2>Plus</h2><p class="price">8 €</p><p><?= $t('Diez proyectos y diez perfiles, fragmentos reutilizables, plantillas de proyecto y todas las ventajas de Colaborador.', 'Ten projects and ten profiles, reusable snippets, project templates and every Supporter feature.') ?></p><button class="pay"><?= $t('Comprar Plus','Buy Plus') ?> · 8 €</button></form>
<form class="card" id="colaborador" method="post" action="<?= $action ?>"><h2><?= $t('Colaborador','Supporter') ?></h2><p><?= $t('Tres proyectos y perfiles, cuatro temas, personalización y subida al guardar.', 'Three projects and profiles, four themes, customization and upload on save.') ?></p><p><label><?= $t('Aportación única','One-time contribution') ?> (€) <input name="amount" type="number" min="3" max="500" step=".01" value="3" required></label></p><details><summary><?= $t('Para aportaciones desde 8 €','For contributions of €8 or more') ?></summary><label><input type="checkbox" name="support_only" value="1"> <?= $t('Elijo Colaborador aunque puedo comprar Plus por 8 € o Pro por 15 €.', 'I choose Supporter even though I can buy Plus for €8 or Pro for €15.') ?></label></details><button class="pay"><?= $t('Activar Colaborador','Activate Supporter') ?></button></form>
<form class="card" id="upgrade" method="post" action="<?= $action ?>"><input type="hidden" name="plan" value="plus-upgrade"><h2>Plus → Pro</h2><p><?= $t('Paga solo la diferencia entre las dos licencias web.', 'Pay only the difference between the two web licenses.') ?></p><label><?= $t('Clave Plus','Plus key') ?> <input type="password" name="license" required autocomplete="off"></label><button class="pay"><?= $t('Pasar a Pro','Upgrade to Pro') ?> · 7 €</button></form>
</div><?php endif; ?><details id="monthly" class="card" <?= $supportPage?'open':'' ?>><summary><?= $t('Apoyar Órbita cada mes','Support Órbita monthly') ?></summary>
<?php if ($monthlyEnabled): ?><p><?= $fromPro ? $t('Aportación voluntaria. Tu licencia Pro es permanente. Puedes cancelar en Stripe.', 'Support is optional. Your Pro license is permanent. Cancel in Stripe.') : $t('La aportación es voluntaria. Si ya tienes Pro, conservas todas sus funciones aunque canceles. Si usas Free, el primer pago activa Colaborador. Puedes cancelar en Stripe.', 'Support is optional. If you have Pro, you keep every feature even after cancelling. If you use Free, your first payment unlocks Supporter. Cancel in Stripe.') ?></p><form method="post" action="<?= $action ?>"><input type="hidden" name="plan" value="monthly"><label><?= $t('Aportación mensual','Monthly contribution') ?> <select name="amount"><option value="3">3 €</option><option value="5">5 €</option></select></label><button><?= $t('Continuar en Stripe','Continue to Stripe') ?></button></form>
<?php else: ?><p><?= $t('Las aportaciones mensuales aún no están disponibles.', 'Monthly support is not available yet.') ?></p><?php endif; ?></details>
<?php endif; ?>
<footer><a href="<?= $en?'https://davidvazguijarro.es/proyectos/orbita/en/privacy.html':'https://davidvazguijarro.es/proyectos/orbita/privacidad.html' ?>"><?= $t('Privacidad','Privacy') ?></a><?php if ($monthlyEnabled): ?><a href="<?= $h($portal) ?>"><?= $t('Gestionar aportación mensual','Manage monthly support') ?></a><?php endif; ?></footer>
</main></body></html>
