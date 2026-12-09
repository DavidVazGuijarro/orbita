<?php
declare(strict_types=1);
// Núcleo compartido de Órbita: reglas de pago, licencias firmadas y acceso a Stripe.
// Lo usan cafe.php (compra) y admin.php (panel). No se sirve directamente.
// Configuración privada FUERA de la raíz web: orbita-private.php
const ORBITA_MIN_CENTS = 300;                    // Donación mínima: activa Colaborador.
const ORBITA_MAX_CENTS = 50000;
const ORBITA_PRO_CENTS = 1299;                   // Pro de pago único.
const ORBITA_PRO_ACCEPTED = [1299, 1500, 1000];  // Importes de Pro que dan clave (incluye compras anteriores).
const ORBITA_MONTHLY_CENTS = [300, 500, 1000];   // Donación mensual: da Pro mientras la suscripción siga activa.
const ORBITA_LEASE_GRACE = 3 * 86400;            // Margen tras el fin del periodo pagado (reintentos de cobro).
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
    foreach (ORBITA_PRO_ACCEPTED as $cents) {
        if (orbitaStripePayment($session, $live, 'pro', $cents)) return signedLicense($session, $secret, $live, 'ORB1');
    }
    return null;
}

/** Colaborador: donación única desde 3 €. */
function orbitaStripeSupporter(array $session, string $secret, bool $live): ?string {
    $coffee = orbitaStripePayment($session, $live, 'coffee') && $session['amount_total'] >= ORBITA_MIN_CENTS;
    return $coffee ? signedLicense($session, $secret, $live, 'ORBS') : null;
}

// ---- Suscripción mensual: Pro mientras siga activa ----------------------------------------------
// La clave ORBM.<l|t>_<sub_id>.<firma> identifica la suscripción. La app la renueva contra
// cafe.php (POST check=1), que responde con una concesión firmada y con fecha de fin.

function orbitaSubscriptionBody(string $sub, bool $live): string {
    return 'ORBM.' . ($live ? 'l' : 't') . '_' . $sub;
}

function signedSubscription(string $sub, string $secret, bool $live): ?string {
    if (strlen($secret) !== SODIUM_CRYPTO_SIGN_SECRETKEYBYTES) return null;
    $body = orbitaSubscriptionBody($sub, $live);
    return $body . '.' . base64_encode(sodium_crypto_sign_detached($body, $secret));
}

/** Clave de suscripción tras el primer pago (se comprueba como cualquier otro pago de Órbita). */
function orbitaStripeSubscription(array $session, string $secret, bool $live): ?string {
    $sub = $session['subscription'] ?? null;
    if (!is_string($sub) || !preg_match('/^sub_[A-Za-z0-9]{6,100}$/D', $sub)) return null;
    if (($session['mode'] ?? '') !== 'subscription' || !in_array($session['amount_total'] ?? null, ORBITA_MONTHLY_CENTS, true)) return null;
    if (!orbitaStripePayment($session, $live, 'monthly')) return null;
    return signedSubscription($sub, $secret, $live);
}

/** Valida la firma de una clave ORBM con la clave secreta del servidor. Devuelve ['sub' => ..., 'live' => ...]. */
function orbitaParseSubscriptionKey(string $token, string $secret, bool $live): ?array {
    if (strlen($secret) !== SODIUM_CRYPTO_SIGN_SECRETKEYBYTES) return null;
    $f = explode('.', trim($token));
    if (count($f) !== 3 || $f[0] !== 'ORBM' || !preg_match('/^([lt])_(sub_[A-Za-z0-9]{6,100})$/D', $f[1], $m)) return null;
    if (($m[1] === 'l') !== $live) return null;
    $sig = base64_decode($f[2], true);
    if (!is_string($sig) || strlen($sig) !== SODIUM_CRYPTO_SIGN_BYTES) return null;
    $ok = sodium_crypto_sign_verify_detached($sig, 'ORBM.' . $f[1], sodium_crypto_sign_publickey_from_secretkey($secret));
    return $ok ? ['sub' => $m[2], 'live' => $live] : null;
}

/** Concesión firmada si la suscripción sigue activa. Devuelve null si ya no da derecho a Pro. */
function orbitaLease(array $subscription, string $sub, string $secret, bool $live, ?int $now = null): ?array {
    $now ??= time();
    if (($subscription['id'] ?? '') !== $sub || ($subscription['metadata']['orbita'] ?? '') !== 'monthly') return null;
    if (($subscription['livemode'] ?? null) !== $live) return null;
    if (!in_array($subscription['status'] ?? '', ['active', 'trialing', 'past_due'], true)) return null;
    $end = $subscription['current_period_end'] ?? null;
    if (!is_int($end)) return null;
    $until = $end + ORBITA_LEASE_GRACE;
    if ($until <= $now || strlen($secret) !== SODIUM_CRYPTO_SIGN_SECRETKEYBYTES) return null;
    $body = 'ORBL.' . ($live ? 'l' : 't') . '_' . $sub . '.' . $until;
    return ['active' => true, 'until' => $until, 'sig' => base64_encode(sodium_crypto_sign_detached($body, $secret))];
}

// ---- Claves regaladas: Pro ligado a un Mac (código de dispositivo) y a un correo, sin caducidad ----
// ORBG.<correo en base64url>.<código de dispositivo: 32 hex>.<firma>. No intervienen pagos ni Stripe.

function orbitaGiftBody(string $email, string $device): string {
    return 'ORBG.' . rtrim(strtr(base64_encode($email), '+/', '-_'), '=') . '.' . $device;
}

/** Normaliza el código que muestra la app (admite espacios y guiones). */
function orbitaDeviceCode(string $input): ?string {
    $code = strtolower(preg_replace('/[\s-]+/', '', $input) ?? '');
    return preg_match('/^[0-9a-f]{32}$/D', $code) ? $code : null;
}

function orbitaGiftLicense(string $email, string $deviceInput, string $secret): ?string {
    $email = strtolower(trim($email));
    $device = orbitaDeviceCode($deviceInput);
    if ($device === null || strlen($email) > 120 || !filter_var($email, FILTER_VALIDATE_EMAIL)) return null;
    if (strlen($secret) !== SODIUM_CRYPTO_SIGN_SECRETKEYBYTES) return null;
    $body = orbitaGiftBody($email, $device);
    return $body . '.' . base64_encode(sodium_crypto_sign_detached($body, $secret));
}

/** Valida una clave ORBG con la clave secreta del servidor. Devuelve ['email' => ..., 'device' => ...]. */
function orbitaParseGiftKey(string $token, string $secret): ?array {
    $f = explode('.', trim($token));
    if (count($f) !== 4 || $f[0] !== 'ORBG' || strlen($secret) !== SODIUM_CRYPTO_SIGN_SECRETKEYBYTES) return null;
    $email = base64_decode(strtr($f[1], '-_', '+/'), true);
    $sig = base64_decode($f[3], true);
    if (!is_string($email) || !is_string($sig) || !preg_match('/^[0-9a-f]{32}$/D', $f[2]) || strlen($sig) !== SODIUM_CRYPTO_SIGN_BYTES) return null;
    $ok = sodium_crypto_sign_verify_detached($sig, 'ORBG.' . $f[1] . '.' . $f[2], sodium_crypto_sign_publickey_from_secretkey($secret));
    return $ok ? ['email' => $email, 'device' => $f[2]] : null;
}

/** Envía la clave regalada por correo (texto plano UTF-8). Devuelve false si mail() falla o los datos no son válidos. */
function orbitaSendGiftMail(string $email, string $key, string $replyTo = 'vazguijarro@gmail.com'): bool {
    $email = strtolower(trim($email));
    if (!filter_var($email, FILTER_VALIDATE_EMAIL) || preg_match('/[\r\n]/', $email . $key)) return false;
    $subject = '=?UTF-8?B?' . base64_encode('Tu licencia de Órbita Pro') . '?=';
    $body = "Hola,\n\nGracias por probar Órbita. Aquí tienes tu licencia Pro, sin caducidad y ligada a tu Mac:\n\n"
        . $key . "\n\nCómo activarla:\n1. Abre Órbita y entra en Ajustes → Licencia.\n2. Pega la clave en el campo \"Clave de licencia\" y pulsa \"Activar licencia\".\n\n"
        . "La clave solo funciona en el Mac cuyo código de dispositivo me enviaste. Si cambias de Mac, escríbeme y te genero otra.\n"
        . "Si encuentras fallos o tienes sugerencias, respóndeme a este correo.\n\nDavid\n";
    $headers = implode("\r\n", [
        'From: =?UTF-8?B?' . base64_encode('Órbita') . '?= <noreply@davidvazguijarro.es>',
        'Reply-To: ' . $replyTo,
        'MIME-Version: 1.0',
        'Content-Type: text/plain; charset=UTF-8',
        'Content-Transfer-Encoding: 8bit',
    ]);
    return @mail($email, $subject, $body, $headers);
}

/** Ruta de orbita-private.php: nunca se lee desde dentro de la raíz web. */
function orbita_config_path(): ?string {
    $docRoot = rtrim((string)($_SERVER['DOCUMENT_ROOT'] ?? ''), '/');
    foreach ([dirname(__DIR__), dirname($docRoot), dirname(__DIR__, 3)] as $dir) {
        if ($dir === '' || $dir === '.' || $dir === '/') continue;
        if ($docRoot !== '' && ($dir === $docRoot || strpos($dir.'/', $docRoot.'/') === 0)) continue;
        if (is_readable($dir.'/orbita-private.php')) return $dir.'/orbita-private.php';
    }
    return null;
}

function stripe_mode(array $c, bool $live): ?array {
    $api = (string)($c[$live ? 'stripe_live' : 'stripe_test'] ?? '');
    $secret = base64_decode((string)($c[$live ? 'secret' : 'secret_test'] ?? ''), true);
    if (!preg_match('/^[sr]k_'.($live ? 'live' : 'test').'_[A-Za-z0-9]{10,}$/D', $api)
        || $secret === false || strlen($secret) !== SODIUM_CRYPTO_SIGN_SECRETKEYBYTES) return null;
    return ['api' => $api, 'secret' => $secret, 'live' => $live];
}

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

// ---------------------------------------------------------------- Panel de administración

/** Convierte una sesión de Checkout en una fila para el panel (tipo, importe, comprador, estado y clave). */
function orbitaAdminRow(array $s, array $mode): ?array {
    $kind = (string)($s['metadata']['orbita'] ?? '');
    // Otros usos de la misma cuenta de Stripe no son de Órbita.
    if (!in_array($kind, ['pro', 'coffee', 'monthly'], true)) return null;
    $live = $mode['live']; $secret = $mode['secret'];
    $subStatus = ''; $subUntil = 0;
    if ($kind === 'monthly') {
        // La suscripción puede venir expandida: se guarda su estado y se deja el id como texto.
        if (is_array($s['subscription'] ?? null)) {
            $obj = $s['subscription'];
            $subStatus = (string)($obj['status'] ?? '');
            $subUntil = is_int($obj['current_period_end'] ?? null) ? $obj['current_period_end'] : 0;
            $s['subscription'] = (string)($obj['id'] ?? '');
        }
        // El pago que cuenta es el de la primera factura.
        if (is_array($s['invoice'] ?? null)) {
            $inv = $s['invoice'];
            if (($inv['billing_reason'] ?? '') === 'subscription_create' && ($inv['paid'] ?? false)
                && ($inv['subscription'] ?? null) === ($s['subscription'] ?? '')
                && ($inv['amount_paid'] ?? null) === ($s['amount_total'] ?? 0)) {
                $s['payment_intent'] = $inv['payment_intent'] ?? null;
            }
        }
    }
    $key = match ($kind) {
        'pro' => orbitaStripeLicense($s, $secret, $live),
        'monthly' => orbitaStripeSubscription($s, $secret, $live),
        default => orbitaStripeSupporter($s, $secret, $live),
    };
    $intent = $s['payment_intent'] ?? null;
    $charge = is_array($intent) ? ($intent['latest_charge'] ?? null) : null;
    if ($key !== null || ($kind === 'coffee' && orbitaStripePayment($s, $live, 'coffee'))) $status = 'paid';
    elseif (is_array($charge) && (($charge['refunded'] ?? false) || (int)($charge['amount_refunded'] ?? 0) > 0)) $status = 'refunded';
    elseif (is_array($charge) && ($charge['disputed'] ?? false)) $status = 'disputed';
    else $status = 'unverified';
    $d = is_array($s['customer_details'] ?? null) ? $s['customer_details'] : [];
    return [
        'id' => (string)($s['id'] ?? ''), 'created' => (int)($s['created'] ?? 0), 'kind' => $kind,
        'cents' => (int)($s['amount_total'] ?? 0), 'email' => (string)($d['email'] ?? ''), 'name' => (string)($d['name'] ?? ''),
        'status' => $status, 'key' => $key, 'sub_status' => $subStatus, 'sub_until' => $subUntil,
    ];
}

/** Descarga las sesiones completadas (hasta 500) con el cobro expandido para poder comprobar devoluciones. */
function orbitaAdminSessions(array $mode): ?array {
    $all = []; $after = null;
    for ($page = 0; $page < 5; $page++) {
        $params = ['limit' => 100, 'status' => 'complete',
            'expand' => ['data.payment_intent.latest_charge', 'data.invoice.payment_intent.latest_charge', 'data.subscription']];
        if ($after !== null) $params['starting_after'] = $after;
        $r = stripe($mode, 'GET', '/checkout/sessions', $params);
        if ($r === null) return $page === 0 ? null : $all;
        $data = is_array($r['data'] ?? null) ? $r['data'] : [];
        foreach ($data as $s) if (is_array($s)) $all[] = $s;
        if (empty($r['has_more']) || !$data) break;
        $last = end($data);
        $after = is_array($last) ? (string)($last['id'] ?? '') : '';
        if ($after === '') break;
    }
    return $all;
}
