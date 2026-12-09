<?php
if (PHP_SAPI !== 'cli') exit;
require __DIR__.'/../web/cafe.php';
$pair = sodium_crypto_sign_keypair();
$sk = sodium_crypto_sign_secretkey($pair);
$pk = sodium_crypto_sign_publickey($pair);
$capture = fn(string $value, string $status = 'COMPLETED', string $currency = 'EUR') =>
    ['status'=>$status,'amount'=>['currency_code'=>$currency,'value'=>$value]];
$order = ['id'=>'5O190127TN364715T','status'=>'COMPLETED','purchase_units'=>[[
    'reference_id'=>'orbita-pro','payments'=>['captures'=>[$capture('3.00')]]]]];
$make = fn(array $o) => orbitaPaypalLicense($o, $sk);
$token = $make($order);
if ($token === null) exit(1);
[$prefix,$hash,$sig] = explode('.',$token);
if (!sodium_crypto_sign_verify_detached(base64_decode($sig),$prefix.'.'.$hash,$pk) || $make($order)!==$token) exit(2);
// Exactamente el mínimo vale.
$min = $order; $min['purchase_units'][0]['payments']['captures'] = [$capture('2.00')];
if ($make($min) === null) exit(3);
// Casos que no deben dar clave.
$bad = [
    'por debajo de 2 €' => [$capture('1.99')],
    'reembolsado' => [$capture('3.00','REFUNDED')],
    'pendiente' => [$capture('3.00','PENDING')],
    'en dólares' => [$capture('3.00','COMPLETED','USD')],
    'sin cobro' => [],
];
foreach ($bad as $name => $captures) {
    $o = $order; $o['purchase_units'][0]['payments']['captures'] = $captures;
    if ($make($o) !== null) { echo "Falla: $name\n"; exit(4); }
}
$other = $order; $other['purchase_units'][0]['reference_id'] = 'matscents';
$open = $order; $open['status'] = 'APPROVED';
if ($make($other) !== null || $make($open) !== null) exit(5);
echo "OK: PayPal, firmada, repetible, solo pedidos de Órbita cobrados desde 2 €.\n";
