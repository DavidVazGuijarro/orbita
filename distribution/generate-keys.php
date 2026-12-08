<?php
if (PHP_SAPI !== 'cli') exit;
umask(0077);
$pair = sodium_crypto_sign_keypair();
$path = $argv[1] ?? '';
if (!$path || !($file = @fopen($path,'x'))) exit("Specify a new private file outside the website and repository.\n");
fwrite($file,base64_encode(sodium_crypto_sign_secretkey($pair)).PHP_EOL);
fclose($file);
echo 'ProConfig.publicKey = '.base64_encode(sodium_crypto_sign_publickey($pair)).PHP_EOL;
