<?php
if (PHP_SAPI !== 'cli') exit;
require __DIR__.'/../web/cafe.php';
$pair = sodium_crypto_sign_keypair();
$sk = sodium_crypto_sign_secretkey($pair);
$pk = sodium_crypto_sign_publickey($pair);
// Sesión de Checkout tal como la devuelve Stripe con expand[]=payment_intent.latest_charge.
$session = fn(bool $live = false) => [
    'id' => ($live ? 'cs_live_' : 'cs_test_').'a1B2c3D4e5F6g7H8i9J0', 'object' => 'checkout.session', 'livemode' => $live,
    'status' => 'complete', 'payment_status' => 'paid', 'currency' => 'eur', 'amount_total' => 300,
    'metadata' => ['orbita' => 'pro'],
    'payment_intent' => ['status' => 'succeeded', 'latest_charge' => [
        'paid' => true, 'refunded' => false, 'amount_refunded' => 0, 'disputed' => false]],
];
$make = fn(array $s, bool $live = false) => orbitaStripeLicense($s, $sk, $live);
$token = $make($session());
if ($token === null) exit(1);
[$prefix, $hash, $sig] = explode('.', $token);
if ($prefix !== 'ORB1' || !sodium_crypto_sign_verify_detached(base64_decode($sig), $prefix.'.'.$hash, $pk)
    || $make($session()) !== $token) exit(2);
// Real y prueba dan claves distintas para el mismo identificador.
$live = $make($session(true), true);
if ($live === null || explode('.', $live)[1] === $hash) exit(3);
// Exactamente el mínimo vale.
$min = $session(); $min['amount_total'] = 200;
if ($make($min) === null) exit(4);
// Casos que no deben dar clave.
$bad = [
    'por debajo de 2 €' => fn(&$s) => $s['amount_total'] = 199,
    'sin pagar' => fn(&$s) => $s['payment_status'] = 'unpaid',
    'abierta' => fn(&$s) => $s['status'] = 'open',
    'en dólares' => fn(&$s) => $s['currency'] = 'usd',
    'de otra venta' => fn(&$s) => $s['metadata'] = ['producto' => 'matscents'],
    'devuelto' => fn(&$s) => $s['payment_intent']['latest_charge']['refunded'] = true,
    'devuelto en parte' => fn(&$s) => $s['payment_intent']['latest_charge']['amount_refunded'] = 100,
    'disputado' => fn(&$s) => $s['payment_intent']['latest_charge']['disputed'] = true,
    'sin cobro expandido' => fn(&$s) => $s['payment_intent'] = 'pi_123',
    'intento sin completar' => fn(&$s) => $s['payment_intent']['status'] = 'processing',
    'otro objeto' => fn(&$s) => $s['object'] = 'payment_intent',
];
foreach ($bad as $name => $change) {
    $s = $session(); $change($s);
    if ($make($s) !== null) { echo "Falla: $name\n"; exit(5); }
}
// Una sesión de prueba nunca da clave real, ni al revés.
if ($make($session(), true) !== null || $make($session(true), false) !== null) { echo "Falla: modos cruzados\n"; exit(6); }
echo "OK: Stripe, firmada, repetible, solo cafés de Órbita cobrados desde 2 € y sin devolver; prueba y real separados.\n";
