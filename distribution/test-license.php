<?php
if (PHP_SAPI !== 'cli') exit;
require __DIR__.'/../web/cafe.php';
$pair = sodium_crypto_sign_keypair();
$sk = sodium_crypto_sign_secretkey($pair);
$pk = sodium_crypto_sign_publickey($pair);
$session = fn(bool $live = false) => [
    'id' => ($live ? 'cs_live_' : 'cs_test_').'a1B2c3D4e5F6g7H8i9J0', 'object' => 'checkout.session', 'livemode' => $live,
    'status' => 'complete', 'payment_status' => 'paid', 'currency' => 'eur', 'amount_total' => 1299,
    'created' => 1765238400, 'metadata' => ['orbita' => 'pro'],
    'payment_intent' => ['status' => 'succeeded', 'latest_charge' => [
        'paid' => true, 'refunded' => false, 'amount_refunded' => 0, 'disputed' => false]],
];
$make = fn(array $value, bool $live = false) => orbitaStripeLicense($value, $sk, $live);

// Pro de pago único (12,99 €): clave ORB1 firmada y estable
$token = $make($session());
[$prefix, $hash, $signature] = array_pad(explode('.', (string)$token), 3, '');
if ($prefix !== 'ORB1' || count(explode('.', (string)$token)) !== 3
    || !sodium_crypto_sign_verify_detached(base64_decode($signature), "$prefix.$hash", $pk)
    || $make($session()) !== $token) exit(1);
foreach ([1500, 1000] as $old) { $o = $session(); $o['amount_total'] = $old; if ($make($o) === null) exit(2); }

$bad = [
    'importe distinto' => fn(&$s) => $s['amount_total'] = 999,
    'importe de Plus' => fn(&$s) => $s['amount_total'] = 800,
    'café' => fn(&$s) => $s['metadata'] = ['orbita' => 'coffee'],
    'tipo antiguo plus' => fn(&$s) => $s['metadata'] = ['orbita' => 'plus'],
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
    if ($make($value) !== null) { echo "Falla: $name\n"; exit(3); }
}
if ($make($session(), true) !== null || $make($session(true), false) !== null) exit(4);
$live = $make($session(true), true);
if ($live === null || explode('.', $live)[1] === $hash) exit(5);

// Colaborador: donación única desde 3 €
$coffee = $session(); $coffee['metadata'] = ['orbita' => 'coffee']; $coffee['amount_total'] = 300;
$supporter = orbitaStripeSupporter($coffee, $sk, false);
[$sp, $sh, $ss] = array_pad(explode('.', (string)$supporter), 3, '');
if ($sp !== 'ORBS' || $make($coffee) !== null
    || !sodium_crypto_sign_verify_detached(base64_decode($ss), "$sp.$sh", $pk)) exit(6);
$coffee['amount_total'] = 299;
if (orbitaStripeSupporter($coffee, $sk, false) !== null) exit(7);
$coffee['amount_total'] = 5000;
if (orbitaStripeSupporter($coffee, $sk, false) === null) exit(8);

// Aportación mensual: da Pro mientras la suscripción siga activa
$monthly = $session();
$monthly['mode'] = 'subscription'; $monthly['metadata']['orbita'] = 'monthly'; $monthly['subscription'] = 'sub_1AbCdEfGhIjK';
foreach ([300, 500, 1000] as $amount) {
    $monthly['amount_total'] = $amount;
    $key = orbitaStripeSubscription($monthly, $sk, false);
    if ($key === null || $make($monthly) !== null || orbitaStripeSupporter($monthly, $sk, false) !== null) exit(9);
}
$monthly['amount_total'] = 300;
$key = orbitaStripeSubscription($monthly, $sk, false);
if ($key !== orbitaStripeSubscription($monthly, $sk, false)) exit(10);
if (orbitaParseSubscriptionKey($key, $sk, false) !== ['sub' => 'sub_1AbCdEfGhIjK', 'live' => false]) exit(11);
if (orbitaParseSubscriptionKey($key, $sk, true) !== null) exit(12);                       // clave de pruebas no vale en real
$otherSk = sodium_crypto_sign_secretkey(sodium_crypto_sign_keypair());
if (orbitaParseSubscriptionKey($key, $otherSk, false) !== null) exit(13);                  // firmada con otra clave
$f = explode('.', $key); $f[1] = 't_sub_1ZZZZZZZZZZZ';
if (orbitaParseSubscriptionKey(implode('.', $f), $sk, false) !== null) exit(14);          // id manipulado
foreach (['', 'ORBM', 'ORB1.x.y', 'ORBM.t_sub_1.x'] as $junk) if (orbitaParseSubscriptionKey($junk, $sk, false) !== null) exit(15);
$monthly['amount_total'] = 400;
if (orbitaStripeSubscription($monthly, $sk, false) !== null) exit(16);                     // importe no permitido
$monthly['amount_total'] = 300; $monthly['payment_status'] = 'unpaid';
if (orbitaStripeSubscription($monthly, $sk, false) !== null) exit(17);
$monthly['payment_status'] = 'paid'; $monthly['payment_intent']['latest_charge']['refunded'] = true;
if (orbitaStripeSubscription($monthly, $sk, false) !== null) exit(18);
$monthly['payment_intent']['latest_charge']['refunded'] = false; $monthly['subscription'] = 'sub_';
if (orbitaStripeSubscription($monthly, $sk, false) !== null) exit(19);

// Concesión: solo con suscripción viva; caduca al acabar el periodo pagado más el margen
$now = 1_800_000_000;
$sub = ['id' => 'sub_1AbCdEfGhIjK', 'livemode' => false, 'status' => 'active', 'metadata' => ['orbita' => 'monthly'], 'current_period_end' => $now + 10 * 86400];
$lease = orbitaLease($sub, 'sub_1AbCdEfGhIjK', $sk, false, $now);
if (!$lease || $lease['until'] !== $now + 13 * 86400
    || !sodium_crypto_sign_verify_detached(base64_decode($lease['sig']), 'ORBL.t_sub_1AbCdEfGhIjK.'.$lease['until'], $pk)) exit(20);
foreach (['trialing', 'past_due'] as $ok) { $x = $sub; $x['status'] = $ok; if (orbitaLease($x, 'sub_1AbCdEfGhIjK', $sk, false, $now) === null) exit(21); }
foreach (['canceled', 'unpaid', 'incomplete', 'incomplete_expired', 'paused'] as $off) { $x = $sub; $x['status'] = $off; if (orbitaLease($x, 'sub_1AbCdEfGhIjK', $sk, false, $now) !== null) exit(22); }
$x = $sub; $x['metadata'] = ['orbita' => 'coffee'];  if (orbitaLease($x, 'sub_1AbCdEfGhIjK', $sk, false, $now) !== null) exit(23);
$x = $sub; $x['id'] = 'sub_otra';                    if (orbitaLease($x, 'sub_1AbCdEfGhIjK', $sk, false, $now) !== null) exit(24);
$x = $sub; $x['livemode'] = true;                    if (orbitaLease($x, 'sub_1AbCdEfGhIjK', $sk, false, $now) !== null) exit(25);
$x = $sub; $x['current_period_end'] = $now - 4 * 86400; if (orbitaLease($x, 'sub_1AbCdEfGhIjK', $sk, false, $now) !== null) exit(26); // ya pasó el margen
$x = $sub; $x['current_period_end'] = $now - 2 * 86400; if (orbitaLease($x, 'sub_1AbCdEfGhIjK', $sk, false, $now) === null) exit(27);  // dentro del margen

// Panel: filas por tipo, estados y filtrado de otros usos de la cuenta
$mode = ['api' => 'sk_test_x', 'secret' => $sk, 'live' => false];
$row = orbitaAdminRow($session(), $mode);
if (!$row || $row['status'] !== 'paid' || $row['key'] === null || $row['kind'] !== 'pro') exit(28);
$r = $session(); $r['payment_intent']['latest_charge']['refunded'] = true;
$row = orbitaAdminRow($r, $mode); if (!$row || $row['status'] !== 'refunded' || $row['key'] !== null) exit(29);
$o = $session(); $o['metadata'] = []; if (orbitaAdminRow($o, $mode) !== null) exit(30);
$o['metadata'] = ['orbita' => 'plus']; if (orbitaAdminRow($o, $mode) !== null) exit(31);
$ms = $session(); $ms['mode'] = 'subscription'; $ms['metadata']['orbita'] = 'monthly'; $ms['amount_total'] = 500;
$ms['subscription'] = ['id' => 'sub_1AbCdEfGhIjK', 'status' => 'active', 'current_period_end' => $now];
$ms['invoice'] = ['billing_reason' => 'subscription_create', 'paid' => true, 'subscription' => 'sub_1AbCdEfGhIjK', 'amount_paid' => 500,
    'payment_intent' => $ms['payment_intent']];
$ms['payment_intent'] = 'pi_x';
$row = orbitaAdminRow($ms, $mode);
if (!$row || $row['status'] !== 'paid' || $row['sub_status'] !== 'active' || $row['sub_until'] !== $now || strpos((string)$row['key'], 'ORBM.t_sub_') !== 0) exit(32);
// Claves regaladas: ligadas a correo y Mac, sin Stripe ni caducidad
$dev = str_repeat('ab12', 8);
$g = orbitaGiftLicense('  Amigo@Example.com ', strtoupper(substr($dev, 0, 8)).'-'.substr($dev, 8), $sk);
if ($g === null || strpos($g, 'ORBG.') !== 0 || count(explode('.', $g)) !== 4) exit(33);
if ($g !== orbitaGiftLicense('amigo@example.com', $dev, $sk)) exit(34);                            // determinista y normalizada
if (orbitaParseGiftKey($g, $sk) !== ['email' => 'amigo@example.com', 'device' => $dev]) exit(35);
$gf = explode('.', $g);
if (!sodium_crypto_sign_verify_detached(base64_decode($gf[3]), "ORBG.$gf[1].$gf[2]", $pk)) exit(36);  // la app verifica con la clave pública
foreach ([['no-es-correo', $dev], ['a@b.co', 'abc'], ['a@b.co', str_repeat('zz', 16)], ['', $dev]] as [$e, $d]) if (orbitaGiftLicense($e, $d, $sk) !== null) exit(37);
$t = $gf; $t[2] = str_repeat('cd34', 8); if (orbitaParseGiftKey(implode('.', $t), $sk) !== null) exit(38); // otro Mac: firma no vale
$t = $gf; $t[1] = rtrim(strtr(base64_encode('otro@example.com'), '+/', '-_'), '='); if (orbitaParseGiftKey(implode('.', $t), $sk) !== null) exit(39);
if (orbitaParseGiftKey($g, $otherSk) !== null || orbitaParseGiftKey('ORBG.x.y', $sk) !== null) exit(40);
if ($make($session()) === $g || orbitaStripeSupporter($session(), $sk, false) === $g) exit(41);

echo "OK: Pro 12,99 €, Colaborador desde 3 €, suscripción mensual con concesión, claves regaladas y panel.\n";
