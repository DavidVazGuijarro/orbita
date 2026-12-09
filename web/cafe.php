<?php
declare(strict_types=1);
// Cafés opcionales y licencia perpetua de Órbita Pro con Stripe Checkout.
// Configuración privada FUERA de la raíz web: orbita-private.php
require __DIR__.'/orbita-license.php';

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

$configPath = orbita_config_path();
$c = $configPath !== null ? require $configPath : [];
if (!is_array($c)) $c = [];

$extensions = extension_loaded('sodium') && extension_loaded('curl');
$liveMode = $extensions ? stripe_mode($c, true) : null;
$sessionId = $_GET['session'] ?? '';
$sessionId = is_string($sessionId) && preg_match('/^cs_live_[A-Za-z0-9]{10,200}$/D', $sessionId) ? $sessionId : '';
$mode = $liveMode;

/** Límite por IP y ventana de diez minutos (checkout: 8 creaciones; comprobación de suscripción: 60). */
function rateLimited(string $bucket, int $max): bool {
    $ip = (string)($_SERVER['REMOTE_ADDR'] ?? 'unknown');
    $file = sys_get_temp_dir().'/orbita-'.$bucket.'-'.hash('sha256', $ip).'.json';
    $handle = @fopen($file, 'c+');
    if ($handle === false || !flock($handle, LOCK_EX)) return false;
    $raw = stream_get_contents($handle);
    $now = time();
    $times = is_string($raw) ? json_decode($raw, true) : [];
    $times = is_array($times) ? array_values(array_filter($times, fn($time) => is_int($time) && $time > $now - 600)) : [];
    $limited = count($times) >= $max;
    if (!$limited) $times[] = $now;
    ftruncate($handle, 0); rewind($handle); fwrite($handle, json_encode($times)); fflush($handle);
    flock($handle, LOCK_UN); fclose($handle);
    return $limited;
}

function checkoutRateLimited(): bool { return rateLimited('checkout', 8); }

// La app comprueba aquí si una suscripción mensual sigue activa. Solo se revoca con una respuesta explícita
// de Stripe; si Stripe no responde, se devuelve 503 y la app conserva su concesión vigente.
if (($_POST['check'] ?? '') === '1') {
    header('Content-Type: application/json; charset=utf-8');
    $reply = function (int $status, array $body) { http_response_code($status); echo json_encode($body); exit; };
    if (!$extensions) $reply(503, ['error' => 'unavailable']);
    if (rateLimited('lease', 60)) $reply(429, ['error' => 'rate_limited']);
    $token = (string)($_POST['key'] ?? '');
    $parsed = $liveMode !== null ? orbitaParseSubscriptionKey($token, $liveMode['secret'], true) : null;
    if ($parsed !== null) {
        $subscription = stripe($liveMode, 'GET', '/subscriptions/'.$parsed['sub']);
        if ($subscription === null) $reply(503, ['error' => 'unavailable']);
        $reply(200, orbitaLease($subscription, $parsed['sub'], $liveMode['secret'], true) ?? ['active' => false]);
    }
    $reply(200, ['active' => false]);
}

require dirname(__DIR__).'/_site.php';
$lang = (string)($_GET['lang'] ?? $_POST['lang'] ?? 'es');
if (!isset(SITE_LANGS[$lang])) $lang = 'es';
$C = site_section($lang, 'cafe');
$cur = (string)(site_section($lang, 'orbita')['cur'] ?? '{n} €'); $dec = (string)(site_section($lang, 'orbita')['dec'] ?? ',');
$money = fn(float $v, int $d = 0): string => str_replace('{n}', number_format($v, $d, $dec, ''), $cur);
$ctx = ['{min}' => $money(3), '{max}' => $money(500), '{pro}' => $money(12.99, 2)];
$t = fn(string $k): string => strtr((string)($C[$k] ?? ''), $ctx);
$stripeLocale = in_array($lang, ['ca', 'gl'], true) ? 'auto' : $lang; // Stripe no ofrece catalán ni gallego
$orbitaHome = 'https://davidvazguijarro.es/proyectos/orbita/'.($lang === 'es' ? '' : $lang.'/');
$supportPage = ($_GET['monthly'] ?? '') === '1';
$base = ORBITA_PAGE.'?lang='.$lang.($supportPage ? '&monthly=1' : '');
$portal = (string)($c['portal_live'] ?? '');
$monthlyEnabled = (bool)preg_match('~^https://billing[.]stripe[.]com/p/login/[A-Za-z0-9_]+$~D', $portal);
$error = '';
if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    $site = (string)($_SERVER['HTTP_SEC_FETCH_SITE'] ?? 'same-origin');
    $plan = $_POST['plan'] ?? 'coffee';
    if ($plan === 'vida') $plan = 'pro';
    $raw = trim(str_replace(',', '.', (string)($_POST['custom'] ?? '')));
    if ($raw === '') $raw = (string)($_POST['amount'] ?? '');
    $cents = match ($plan) {
        'pro' => ORBITA_PRO_CENTS,
        default => preg_match('/^[0-9]{1,3}(?:[.][0-9]{1,2})?$/D', $raw) ? (int)round((float)$raw * 100) : 0
    };
    if ($mode === null) {
        $error = $t('pay_off');
    } elseif (!in_array($site, ['same-origin', 'none'], true)) {
        $error = $t('bad_req');
    } elseif (checkoutRateLimited()) {
        http_response_code(429);
        $error = $t('rate');
    } elseif ($plan === 'coffee' && ($cents < ORBITA_MIN_CENTS || $cents > ORBITA_MAX_CENTS)) {
        $error = $t('amount');
    } elseif (!in_array($plan, ['pro','coffee','monthly'], true)) {
        $error = $t('plan_unknown');
    } elseif ($plan === 'monthly' && (!$monthlyEnabled || !in_array($cents, ORBITA_MONTHLY_CENTS, true))) {
        $error = $t('monthly_off');
    } else {
        $monthly = $plan === 'monthly';
        $name = match ($plan) {
            'pro' => 'Órbita Pro',
            'monthly' => $t('n_monthly'),
            default => $t('n_supporter')
        };
        $price = ['currency' => 'eur', 'unit_amount' => $cents, 'product_data' => ['name' => $name]];
        if ($monthly) $price['recurring'] = ['interval' => 'month'];
        $params = [
            'mode' => $monthly ? 'subscription' : 'payment', 'locale' => $stripeLocale,
            'line_items' => [['quantity' => 1, 'price_data' => $price]],
            'metadata' => ['orbita' => $plan],
            'success_url' => $base.'&session={CHECKOUT_SESSION_ID}',
            'cancel_url' => $base,
        ];
        $params[$monthly ? 'subscription_data' : 'payment_intent_data'] = ['metadata' => ['orbita' => $plan]];
        $session = stripe($mode, 'POST', '/checkout/sessions', $params);
        $url = $session['url'] ?? '';
        if (is_string($url) && str_starts_with($url, 'https://checkout.stripe.com/')) { header('Location: '.$url, true, 303); exit; }
        $error = $t('stripe_down');
    }
}

$shownKey = null;
$supporterKey = null;
$subKey = null;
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
        $shownKey = orbitaStripeLicense($session, $mode['secret'], $mode['live']);
        $coffeePaid = orbitaStripePayment($session, $mode['live'], 'coffee');
        $supporterKey = orbitaStripeSupporter($session, $mode['secret'], $mode['live']);
        $subKey = orbitaStripeSubscription($session, $mode['secret'], $mode['live']);
    }
    if ($shownKey === null && $subKey === null && $supporterKey === null && !$coffeePaid) $error = $t('not_paid');
}

$h = fn($value) => htmlspecialchars((string)$value, ENT_QUOTES, 'UTF-8');
?>
<!doctype html><html lang="<?= $h(site_html_lang($lang)) ?>"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title><?= $t('title_lic') ?> · Órbita</title>
<style>
*{box-sizing:border-box}
body{margin:0;color:#242138;background:radial-gradient(ellipse at top right,#e5e1fc,transparent 58%),#f7f7fb;font:16px/1.5 system-ui,sans-serif;min-height:100vh}
main{width:min(100% - 32px,920px);margin:auto;padding:24px 0 42px}
nav,footer{display:flex;align-items:center;justify-content:space-between;gap:12px}
nav{padding-bottom:18px;border-bottom:1px solid #dcd9e8}
.langsel{position:relative}.langsel summary{cursor:pointer;list-style:none;display:flex;align-items:center;gap:8px;font-size:14px;border:1px solid #cfcbe4;border-radius:20px;padding:5px 12px}.langsel summary::-webkit-details-marker{display:none}.langsel .flag{flex:none;border-radius:2px}.langsel ul{position:absolute;right:0;top:calc(100% + 8px);background:#fff;border:1px solid #dcd9e8;border-radius:12px;list-style:none;margin:0;padding:6px;min-width:176px;max-height:70vh;overflow:auto;box-shadow:0 12px 32px #1b184b2e;z-index:20}.langsel li a{display:flex;align-items:center;gap:10px;padding:7px 10px;border-radius:8px;white-space:nowrap;color:inherit;text-decoration:none}.langsel li a:hover{background:#f1efff}.langsel a[aria-current]{font-weight:700}@media(max-width:560px){.langsel summary span{display:none}}
a{color:#493aa8;text-underline-offset:.2em}
.brand{font-weight:750;color:#211d36;text-decoration:none;font-size:21px}
.brand::before{content:"";display:inline-block;width:18px;height:18px;border:4px solid #7153d8;border-radius:50%;vertical-align:-3px;margin-right:8px}
header{margin:clamp(28px,6vw,64px) 0 24px}h1{font-size:clamp(32px,6vw,56px);line-height:1.04;letter-spacing:-.05em;margin:0 0 12px}
h2{font-size:24px;margin:0}p{margin:8px 0 14px}.muted,small{color:#59566c}
.plans{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:16px}
.card{padding:clamp(20px,3vw,32px);border:1px solid #dcd9e8;border-radius:20px;background:#fff}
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
textarea{width:100%;padding:12px;border-radius:10px;font:14px/1.5 ui-monospace,monospace}
footer{margin-top:22px}.checks{list-style:none;padding:0}.ok{color:#17643e}.ko,#error{color:#a12729}
@media(min-width:900px){.plans{grid-template-columns:repeat(3,minmax(0,1fr))}}
@media(max-width:640px){.plans{grid-template-columns:1fr}}
</style>
</head><body><main>
<nav><a class="brand" href="<?= $h($orbitaHome) ?>">Órbita</a><details class="langsel"><summary aria-label="Idioma / Language"><?= site_flag($lang) ?><span><?= $h(SITE_LANGS[$lang]) ?></span></summary><ul>
<?php foreach (SITE_LANGS as $lc => $nm): ?><li><a href="?<?= $h(http_build_query(array_merge(array_intersect_key($_GET, array_flip(['session', 'monthly'])), ['lang' => $lc]))) ?>" hreflang="<?= $h($lc) ?>"<?= $lc === $lang ? ' aria-current="true"' : '' ?>><?= site_flag($lc) ?><span><?= $h($nm) ?></span></a></li>
<?php endforeach; ?></ul></details></nav>
<?php if ($supportPage): ?><header><h1><?= $t('h_monthly') ?></h1></header><?php else: ?>
<header><h1><?= $t('h_main') ?></h1><p><?= $t('sub_main') ?></p></header><?php endif; ?>
<?php if ($error): ?><p role="alert" id="error"><?= $h($error) ?></p><?php endif; ?>
<?php if ($shownKey || $subKey || $supporterKey): ?>
<section class="card"><h2><?= ($shownKey || $subKey) ? 'Órbita Pro' : $t('supporter') ?></h2><p><?= $t('save_key') ?></p><textarea readonly rows="4" aria-label="License"><?= $h($shownKey ?? $subKey ?? $supporterKey) ?></textarea>
<?php if ($subKey): ?><p class="muted"><?= $t('sub_note') ?></p><?php endif; ?></section>
<?php elseif ($coffeePaid): ?><p><?= $t('thanks') ?></p>
<?php elseif (!$mode): ?><section class="card"><?= $t('pay_unavail') ?>
</section>
<?php else: $action = $h($base); ?>
<div class="plans">
<form class="card" id="vida" method="post" action="<?= $action ?>"><input type="hidden" name="plan" value="pro"><h2>Órbita Pro</h2><p class="price"><?= $h($money(12.99, 2)) ?></p><p><?= $t('pro_desc') ?></p><button class="pay"><?= $t('buy_pro') ?> · <?= $h($money(12.99, 2)) ?></button></form>
<form class="card" id="monthly" method="post" action="<?= $action ?>"><input type="hidden" name="plan" value="monthly"><h2><?= $t('mo_h') ?></h2><p><?= $t('mo_desc') ?></p>
<?php if ($monthlyEnabled): ?><p><label><?= $t('mo_label') ?> <select name="amount"><option value="3"><?= $h($money(3)) ?></option><option value="5"><?= $h($money(5)) ?></option><option value="10"><?= $h($money(10)) ?></option></select></label></p><button class="pay"><?= $t('continue') ?></button>
<?php else: ?><p class="muted"><?= $t('mo_notyet') ?></p><?php endif; ?></form>
<form class="card" id="colaborador" method="post" action="<?= $action ?>"><h2><?= $t('supporter') ?></h2><p><?= $t('sup_desc') ?></p><p><label><?= $t('sup_label') ?> (€) <input name="amount" type="number" min="3" max="500" step=".01" value="3" required></label></p><button class="pay"><?= $t('sup_cta') ?></button></form>
</div>
<?php endif; ?>
<footer><a href="<?= $h($orbitaHome.'privacidad') ?>"><?= $t('privacy') ?></a><?php if ($monthlyEnabled): ?><a href="<?= $h($portal) ?>"><?= $t('manage') ?></a><?php endif; ?></footer>
</main></body></html>
