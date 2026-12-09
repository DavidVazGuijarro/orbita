<?php
if (PHP_SAPI !== 'cli') exit;
require __DIR__.'/../web/licencia.php';
$pair = sodium_crypto_sign_keypair();
$sk = sodium_crypto_sign_secretkey($pair);
$pk = sodium_crypto_sign_publickey($pair);
$s = ['id'=>'cs_test_123456789012345','payment_link'=>'plink_pro','livemode'=>false,'mode'=>'payment','status'=>'complete',
    'amount_total'=>999,'payment_status'=>'paid','line_items'=>['has_more'=>false,'data'=>[['quantity'=>1,'price'=>['id'=>'price_pro']]]]];
$make = fn($session) => orbitaLicense($session,'price_pro','plink_pro',$sk,false);
$token = $make($s);
[$prefix,$hash,$sig] = explode('.',$token);
if (!sodium_crypto_sign_verify_detached(base64_decode($sig),$prefix.'.'.$hash,$pk) || $make($s)!==$token) exit(1);
foreach (['payment_status'=>'unpaid','mode'=>'subscription','status'=>'open','payment_link'=>'plink_coffee',
          'livemode'=>true,'amount_total'=>99,'line_items'=>[]] as $field=>$value) {
    if ($make(array_replace($s,[$field=>$value])) !== null) exit(2);
}
if (orbitaLicense($s,'price_other','plink_pro',$sk,false)!==null) exit(3);
echo "OK: signed, repeatable, paid Pro only.\n";
