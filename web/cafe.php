<?php
declare(strict_types=1);
// Órbita Pro: «invítame a un café» con PayPal. La voluntad, desde 2 €.
// La configuración privada (PayPal y clave de firma) va FUERA de la raíz web: ../orbita-private.php

const ORBITA_MIN_EUR = 2.00;
const ORBITA_MAX_EUR = 500.00;
const ORBITA_REFERENCE = 'orbita-pro';

/** Clave de Órbita Pro si el pedido de PayPal es de Órbita, está cobrado, en euros y llega al mínimo. */
function orbitaPaypalLicense(array $order, string $secret): ?string {
    $id = $order['id'] ?? '';
    $units = $order['purchase_units'] ?? [];
    if (($order['status'] ?? '') !== 'COMPLETED'
        || !is_string($id) || !preg_match('/^[A-Z0-9]{10,40}$/D', $id)
        || count($units) !== 1
        // Solo pedidos creados por esta página, no otras ventas de la misma cuenta de PayPal.
        || ($units[0]['reference_id'] ?? '') !== ORBITA_REFERENCE
        || strlen($secret) !== SODIUM_CRYPTO_SIGN_SECRETKEYBYTES) return null;
    $captures = $units[0]['payments']['captures'] ?? [];
    if (!$captures) return null;
    $paid = 0.0;
    foreach ($captures as $capture) {
        // Un cobro devuelto (REFUNDED) o pendiente invalida el pedido.
        if (($capture['status'] ?? '') !== 'COMPLETED'
            || ($capture['amount']['currency_code'] ?? '') !== 'EUR') return null;
        $paid += (float)($capture['amount']['value'] ?? 0);
    }
    if ($paid + 0.001 < ORBITA_MIN_EUR) return null;
    $body = 'ORB1.'.hash('sha256', 'paypal:'.$id);
    return $body.'.'.base64_encode(sodium_crypto_sign_detached($body, $secret));
}

if (PHP_SAPI === 'cli') return;

ini_set('display_errors', '0');
header('Cache-Control: no-store');
header('Referrer-Policy: no-referrer');
header('X-Robots-Tag: noindex, nofollow');
header('X-Frame-Options: DENY');

function json_out(int $status, array $data): never {
    http_response_code($status);
    header('Content-Type: application/json; charset=utf-8');
    echo json_encode($data, JSON_UNESCAPED_UNICODE);
    exit;
}

$configPath = dirname(rtrim($_SERVER['DOCUMENT_ROOT'], '/')).'/orbita-private.php';
$c = is_readable($configPath) ? require $configPath : null;
$secretKey = is_array($c) ? base64_decode((string)($c['secret'] ?? ''), true) : false;
$ready = is_array($c) && !empty($c['paypal_client']) && !empty($c['paypal_secret'])
    && is_bool($c['live'] ?? null) && $secretKey !== false
    && extension_loaded('sodium') && extension_loaded('curl');
$api = ($ready && $c['live']) ? 'https://api-m.paypal.com' : 'https://api-m.sandbox.paypal.com';

/** Llamada a la API REST de PayPal. Devuelve el JSON o null. */
function paypal(string $method, string $path, $body = null): ?array {
    global $api, $c;
    static $token = null;
    if ($token === null) {
        $ch = curl_init($api.'/v1/oauth2/token');
        curl_setopt_array($ch, [CURLOPT_RETURNTRANSFER => true, CURLOPT_TIMEOUT => 15, CURLOPT_CONNECTTIMEOUT => 5,
            CURLOPT_USERPWD => $c['paypal_client'].':'.$c['paypal_secret'],
            CURLOPT_POSTFIELDS => 'grant_type=client_credentials',
            CURLOPT_HTTPHEADER => ['Accept: application/json']]);
        $raw = curl_exec($ch);
        if (!$raw || curl_getinfo($ch, CURLINFO_RESPONSE_CODE) !== 200) return null;
        $token = json_decode($raw, true)['access_token'] ?? null;
        if (!is_string($token)) { $token = null; return null; }
    }
    $ch = curl_init($api.$path);
    $options = [CURLOPT_RETURNTRANSFER => true, CURLOPT_TIMEOUT => 20, CURLOPT_CONNECTTIMEOUT => 5,
        CURLOPT_CUSTOMREQUEST => $method,
        CURLOPT_HTTPHEADER => ['Authorization: Bearer '.$token, 'Content-Type: application/json', 'Accept: application/json']];
    if ($body !== null) $options[CURLOPT_POSTFIELDS] = json_encode($body, JSON_UNESCAPED_UNICODE);
    curl_setopt_array($ch, $options);
    $raw = curl_exec($ch);
    $status = curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
    if (!$raw || $status < 200 || $status >= 300) return null;
    $data = json_decode($raw, true);
    return is_array($data) ? $data : null;
}

function valid_order_id($id): bool {
    return is_string($id) && preg_match('/^[A-Z0-9]{10,40}$/D', $id) === 1;
}

$action = $_GET['action'] ?? '';
if ($action !== '') {
    if ($_SERVER['REQUEST_METHOD'] !== 'POST' || !$ready) json_out(503, ['error' => 'No disponible.']);
    $input = json_decode((string)file_get_contents('php://input'), true);
    if ($action === 'create') {
        $amount = round((float)($input['amount'] ?? 0), 2);
        if ($amount < ORBITA_MIN_EUR || $amount > ORBITA_MAX_EUR) json_out(400, ['error' => 'El mínimo son 2 €.']);
        $order = paypal('POST', '/v2/checkout/orders', [
            'intent' => 'CAPTURE',
            'purchase_units' => [[
                'reference_id' => ORBITA_REFERENCE,
                'description' => 'Órbita Pro · Un café',
                'amount' => ['currency_code' => 'EUR', 'value' => number_format($amount, 2, '.', '')],
            ]],
        ]);
        if (!isset($order['id'])) json_out(502, ['error' => 'PayPal no responde. Prueba de nuevo.']);
        json_out(200, ['id' => $order['id']]);
    }
    if ($action === 'capture') {
        $id = $input['id'] ?? '';
        if (!valid_order_id($id)) json_out(400, ['error' => 'Pedido no válido.']);
        $order = paypal('POST', '/v2/checkout/orders/'.$id.'/capture', new stdClass());
        // Si ya se había cobrado (doble clic, recarga), se consulta el pedido.
        if (($order['status'] ?? '') !== 'COMPLETED') $order = paypal('GET', '/v2/checkout/orders/'.$id);
        $license = is_array($order) ? orbitaPaypalLicense($order, $secretKey) : null;
        if ($license === null) json_out(402, ['error' => 'No se pudo completar el pago. No se te ha cobrado nada o puedes volver a esta página más tarde.']);
        json_out(200, ['key' => $license, 'order' => $id]);
    }
    json_out(404, ['error' => 'Acción desconocida.']);
}

// Volver a ver la clave: cafe.php?order=ID (solo si el pedido sigue cobrado).
$shownKey = null;
$orderId = $_GET['order'] ?? '';
if ($ready && valid_order_id($orderId)) {
    $order = paypal('GET', '/v2/checkout/orders/'.$orderId);
    $shownKey = is_array($order) ? orbitaPaypalLicense($order, $secretKey) : null;
}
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
.card{background:#fff;border:1px solid #e3e0f5;border-radius:18px;padding:22px;margin-top:10px}
.amounts{display:flex;gap:8px;flex-wrap:wrap;margin:6px 0 14px}.amounts button{font:inherit;padding:8px 16px;border-radius:999px;border:1px solid #cfc8f3;background:#fff;color:#3d2ca0;cursor:pointer}
.amounts button.on{background:#5d43dc;border-color:#5d43dc;color:#fff}
label{font-size:15px;color:#5d5a78}input[type=number]{font:inherit;width:130px;padding:8px 12px;border:1px solid #cfc8f3;border-radius:10px;margin-left:8px}
#paypal{margin-top:18px;min-height:50px}#error{color:#b3261e;min-height:1.4em;margin-top:10px}
textarea{width:100%;padding:12px;font:15px ui-monospace,Menlo,monospace;border:1px solid #7366cc;border-radius:12px;resize:none}
a{color:#513dd1}.hidden{display:none}
</style></head>
<body><main>
<h1>Invítame a un café.</h1>
<p class="muted">Órbita es gratis y la hago en mis ratos libres. Con un café, la voluntad desde 2&nbsp;€, tienes <strong>Órbita Pro para siempre</strong>: varios proyectos a la vez, editor dividido, temas propios, perfiles de servidor, subida al guardar y preferencias compartidas.</p>
<div class="noads"><svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><circle cx="12" cy="12" r="9"/><path d="m5.6 5.6 12.8 12.8"/></svg><span><strong>Sin anuncios. Nunca.</strong></span></div>

<?php if ($shownKey !== null): ?>
<div class="card"><p><strong>Tu clave de Órbita Pro</strong></p>
<textarea rows="5" readonly aria-label="Clave de Órbita Pro"><?= $h($shownKey) ?></textarea>
<p class="muted" style="margin-top:12px">Cópiala en <strong>Órbita → Ajustes → Licencia</strong> y pulsa Activar licencia.</p></div>
<?php elseif (!$ready): ?>
<div class="card"><p>Ahora mismo no se pueden aceptar cafés. Vuelve a intentarlo más tarde.</p></div>
<?php else: ?>
<div class="card" id="buy">
  <label>¿Cuánto quieres poner?</label>
  <div class="amounts" role="group" aria-label="Importe">
    <button type="button" data-v="2">2 €</button><button type="button" data-v="3" class="on">3 €</button><button type="button" data-v="5">5 €</button><button type="button" data-v="10">10 €</button>
  </div>
  <label for="amount">Otro importe</label><input id="amount" type="number" min="2" max="500" step="0.5" value="3" inputmode="decimal"> €
  <div id="paypal"></div>
  <div id="error" role="alert"></div>
</div>
<div class="card hidden" id="done"><p><strong>¡Gracias por el café!</strong> Esta es tu clave de Órbita Pro:</p>
<textarea id="key" rows="5" readonly aria-label="Clave de Órbita Pro"></textarea>
<p class="muted" style="margin-top:12px">Cópiala en <strong>Órbita → Ajustes → Licencia</strong> y pulsa Activar licencia. Guarda este enlace para recuperarla si reinstalas: <a id="again" href="#">ver mi clave</a>. No lo compartas.</p></div>
<script src="https://www.paypal.com/sdk/js?client-id=<?= $h(urlencode($c['paypal_client'])) ?>&currency=EUR&intent=capture"></script>
<script>
const input = document.getElementById('amount'), error = document.getElementById('error');
const amount = () => Math.round(parseFloat(String(input.value).replace(',', '.')) * 100) / 100;
document.querySelectorAll('.amounts button').forEach(b => b.addEventListener('click', () => {
  input.value = b.dataset.v;
  document.querySelectorAll('.amounts button').forEach(x => x.classList.toggle('on', x === b));
}));
input.addEventListener('input', () => document.querySelectorAll('.amounts button').forEach(x => x.classList.toggle('on', x.dataset.v === input.value)));
async function call(action, body) {
  const r = await fetch('?action=' + action, {method: 'POST', headers: {'Content-Type': 'application/json'}, body: JSON.stringify(body)});
  const data = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(data.error || 'Algo ha fallado. Prueba de nuevo.');
  return data;
}
paypal.Buttons({
  style: {shape: 'pill', label: 'pay', height: 45},
  onClick: (data, actions) => {
    error.textContent = '';
    if (!(amount() >= 2)) { error.textContent = 'El mínimo son 2 €.'; return actions.reject(); }
    return actions.resolve();
  },
  createOrder: async () => (await call('create', {amount: amount()})).id,
  onApprove: async (data) => {
    try {
      const result = await call('capture', {id: data.orderID});
      document.getElementById('key').value = result.key;
      document.getElementById('again').href = '?order=' + encodeURIComponent(result.order);
      document.getElementById('buy').classList.add('hidden');
      document.getElementById('done').classList.remove('hidden');
    } catch (e) { error.textContent = e.message; }
  },
  onError: () => { error.textContent = 'PayPal no ha podido completar el pago. No se te ha cobrado nada.'; }
}).render('#paypal');
</script>
<?php endif; ?>
<p class="muted" style="margin-top:22px"><a href="/">Volver a Órbita</a></p>
</main></body></html>
