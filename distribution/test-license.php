<?php
if (PHP_SAPI !== 'cli') exit;
require __DIR__.'/../web/cafe.php';
$pair = sodium_crypto_sign_keypair();
$sk = sodium_crypto_sign_secretkey($pair);
$pk = sodium_crypto_sign_publickey($pair);
$session = fn(bool $live = false) => [
    'id' => ($live ? 'cs_live_' : 'cs_test_').'a1B2c3D4e5F6g7H8i9J0', 'object' => 'checkout.session', 'livemode' => $live,
    'status' => 'complete', 'payment_status' => 'paid', 'currency' => 'eur', 'amount_total' => 1000,
    'created' => 1765238400, 'metadata' => ['orbita' => 'pro'],
    'payment_intent' => ['status' => 'succeeded', 'latest_charge' => [
        'paid' => true, 'refunded' => false, 'amount_refunded' => 0, 'disputed' => false]],
];
$make = fn(array $value, bool $live = false) => orbitaStripeLicense($value, $sk, $live);
$token = $make($session());
[$prefix, $hash, $signature] = array_pad(explode('.', (string)$token), 3, '');
if ($prefix !== 'ORB1' || count(explode('.', (string)$token)) !== 3
    || !sodium_crypto_sign_verify_detached(base64_decode($signature), "$prefix.$hash", $pk)
    || $make($session()) !== $token) exit(1);

$bad = [
    'importe distinto' => fn(&$s) => $s['amount_total'] = 999,
    'café' => fn(&$s) => $s['metadata'] = ['orbita' => 'coffee'],
    'sin pagar' => fn(&$s) => $s['payment_status'] = 'unpaid',
    'abierta' => fn(&$s) => $s['status'] = 'open',
    'otra moneda' => fn(&$s) => $s['currency'] = 'usd',
    'devuelto' => fn(&$s) => $s['payment_intent']['latest_charge']['refunded'] = true,
    'devuelto en parte' => fn(&$s) => $s['payment_intent']['latest_charge']['amount_refunded'] = 100,
    'disputado' => fn(&$s) => $s['payment_intent']['latest_charge']['disputed'] = true,
    'sin cobro expandido' => fn(&$s) => $s['payment_intent'] = 'pi_123',
    'cobro pendiente' => fn(&$s) => $s['payment_intent']['status'] = 'processing',
    'objeto incorrecto' => fn(&$s) => $s['object'] = 'payment_intent',
];
foreach ($bad as $name => $change) {
    $value = $session(); $change($value);
    if ($make($value) !== null) { echo "Falla: $name\n"; exit(2); }
}
if ($make($session(), true) !== null || $make($session(true), false) !== null) exit(3);
$live = $make($session(true), true);
if ($live === null || explode('.', $live)[1] === $hash) exit(4);
$coffee = $session(); $coffee['metadata'] = ['orbita' => 'coffee']; $coffee['amount_total'] = 300;
$supporter = orbitaStripeSupporter($coffee, $sk, false);
[$sp, $sh, $ss] = array_pad(explode('.', (string)$supporter), 3, '');
if ($sp !== 'ORBS' || $make($coffee) !== null
    || !sodium_crypto_sign_verify_detached(base64_decode($ss), "$sp.$sh", $pk)) exit(5);
$coffee['amount_total'] = 299;
if (orbitaStripeSupporter($coffee, $sk, false) !== null || $make($coffee) !== null) exit(6);
echo "OK: Pro de 10 € emite ORB1; el apoyo desde 3 € emite ORBS; ninguna propina activa Pro.\n";
