<?php
declare(strict_types=1);
// OVH: configure secrets outside the document root. This page never accepts a price from the client.
function orbitaLicense(array $session, string $price, string $link, string $secret, bool $live): ?string {
    $items = $session['line_items']['data'] ?? [];
    if (!str_starts_with($price,'price_') || !str_starts_with($link,'plink_')
        || ($session['livemode'] ?? null) !== $live
        || ($session['mode'] ?? '') !== 'payment'
        || ($session['payment_link'] ?? '') !== $link
        || ($session['status'] ?? '') !== 'complete'
        || ($session['payment_status'] ?? '') !== 'paid'
        || ($session['amount_total'] ?? 0) <= 0
        || ($session['line_items']['has_more'] ?? true) !== false
        || count($items) !== 1 || ($items[0]['quantity'] ?? 0) !== 1
        || ($items[0]['price']['id'] ?? '') !== $price
        || !preg_match('/^cs_(test|live)_[A-Za-z0-9]+$/D', $session['id'] ?? '')
        || strlen($secret) !== SODIUM_CRYPTO_SIGN_SECRETKEYBYTES) return null;
    $body = 'ORB1.'.hash('sha256', $session['id']);
    return $body.'.'.base64_encode(sodium_crypto_sign_detached($body, $secret));
}

if (PHP_SAPI === 'cli') return;
ini_set('display_errors','0');
header('Content-Type: text/html; charset=utf-8');
header('Cache-Control: no-store');
header('Referrer-Policy: no-referrer');
header("Content-Security-Policy: default-src 'none'; style-src 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'");
header('X-Robots-Tag: noindex, nofollow');
function unavailable(int $status): never {
    http_response_code($status);
    exit('No se pudo verificar el pago. Si ya pagaste, guarda tu recibo y vuelve a abrir esta página más tarde. No repitas la compra.');
}
$config = dirname(rtrim($_SERVER['DOCUMENT_ROOT'], '/')).'/orbita-private.php';
if (!is_readable($config) || !extension_loaded('sodium') || !extension_loaded('curl')) unavailable(503);
$c = require $config;
$id = $_GET['session_id'] ?? '';
if (!is_string($id) || !preg_match('/^cs_(test|live)_[A-Za-z0-9]{12,200}$/D', $id)) unavailable(400);
if (empty($c['stripe']) || empty($c['secret']) || empty($c['price']) || empty($c['link'])
    || !is_bool($c['live'] ?? null)) unavailable(503);
$key = base64_decode($c['secret'],true);
if ($key === false) unavailable(503);
$ch = curl_init('https://api.stripe.com/v1/checkout/sessions/'.$id.'?expand%5B%5D=line_items');
curl_setopt_array($ch,[CURLOPT_RETURNTRANSFER => true, CURLOPT_TIMEOUT => 12, CURLOPT_CONNECTTIMEOUT => 5,
    CURLOPT_HTTPHEADER => ['Authorization: Bearer '.$c['stripe']]]);
$raw = curl_exec($ch);
if (!$raw || curl_getinfo($ch, CURLINFO_RESPONSE_CODE) !== 200) unavailable(502);
$s = json_decode($raw,true);
if (!is_array($s) || ($s['id'] ?? '') !== $id) unavailable(403);
$license = orbitaLicense($s,$c['price'],$c['link'],$key,$c['live']);
if ($license === null) unavailable(403);
?>
<!doctype html><html lang="es"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Tu licencia de Órbita Pro</title>
<style>body{font:18px/1.6 system-ui;margin:10vh auto;max-width:620px;padding:24px;color:#191732;background:#f5f4ff}textarea{width:100%;padding:12px;box-sizing:border-box;font:16px monospace;border:1px solid #7366cc;border-radius:12px}a{color:#513dd1}</style>
<h1>Gracias por apoyar Órbita.</h1><p>Copia tu clave en <strong>Órbita → Ajustes → Licencia</strong> y pulsa Activar licencia. Guarda una copia privada para reinstalar la aplicación.</p>
<textarea rows="6" readonly aria-label="Clave de Órbita Pro"><?=htmlspecialchars($license,ENT_QUOTES,'UTF-8')?></textarea>
<p>Esta clave es para la descarga directa de Mac. No compartas la clave ni el enlace de esta página.</p><a href="/">Volver a Órbita</a></html>
