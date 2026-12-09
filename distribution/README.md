# Distribución de Órbita

Órbita Free es útil para siempre y nunca muestra anuncios ni avisos automáticos de pago. Colaborador se desbloquea desde 3 € y Pro cuesta 10 €, ambos en un único pago. Una aportación de 2 € es una propina sencilla sin cambio de nivel.

## Modalidades

Usa como máximo una condición en `Swift Active Compilation Conditions`:

- Sin condición comercial: compilación de desarrollo. Mantiene las herramientas Pro abiertas y usa Stripe en modo de prueba.
- `ORBITA_DIRECT`: distribución directa. La compra Pro en `web/cafe.php` entrega una clave Ed25519 `ORB1` que se verifica sin conexión.
- `ORBITA_STORE`: Mac App Store con StoreKit 2. Pro y los packs Colaborador son no consumibles; el café de 2 € es consumible.

Free incluye editor dividido, Git, terminal, SQLite, un proyecto y un perfil guardado. Colaborador amplía a tres proyectos y tres perfiles, añade cuatro temas exclusivos, creador de temas, transferencia de preferencias, subida al guardar e insignia. Pro incluye todo lo anterior sin límites de proyectos ni perfiles.

## StoreKit

Configura estos productos en App Store Connect y en el archivo StoreKit local:

- `es.davidvazguijarro.orbita.pro`: no consumible, 10 €.
- `es.davidvazguijarro.orbita.coffee2`: consumible de 2 €, sin privilegios.
- `es.davidvazguijarro.orbita.supporter3`: no consumible de 3 €, desbloquea Colaborador.

Prueba compra, cancelación, compra pendiente, restauración y revocación. Colaborador debe restaurar todas sus ventajas, pero nunca activar Pro. No debe aparecer ningún aviso promocional al arrancar.

## Stripe directo

Hay modos de prueba y real separados. Publica `web/index.html`, `web/cafe.php` y `web/privacidad.html` con HTTPS, PHP 8.2+, cURL y Sodium. Crea `orbita-private.php` fuera de la raíz pública:

```php
<?php
return [
    'stripe_test' => 'sk_test_…',
    'secret_test' => 'CLAVE_PRIVADA_DE_PRUEBA_BASE64',
    'stripe_live' => 'sk_live_…',
    'secret' => 'CLAVE_PRIVADA_REAL_BASE64',
];
```

En una build Debug de desarrollo, Xcode crea una clave de firma de prueba en el Mac y la reutiliza en compilaciones posteriores. En Finder pulsa Cmd+Mayús+G y abre `~/Library/Application Support/Orbita/Licencias de prueba/`. Copia el contenido de `secret_test.txt` al campo `secret_test` del archivo privado del servidor. La app incluye automáticamente la parte pública. Cada Mac genera su propio par. Para usar las mismas licencias en otro Mac, conserva y transfiere de forma privada ese archivo antes de compilar. Stripe proporciona `stripe_test` por separado.

Genera un par real en un equipo privado:

```sh
php distribution/generate-keys.php "$HOME/orbita-ed25519-private.txt"
```

Guarda y cifra la clave privada; nunca debe entrar en Git. Copia únicamente la clave pública en `ProConfig.publicKey`. La clave pública de prueba ya está incluida.

`cafe.php` usa metadatos separados:

- `orbita=pro` y exactamente 10 €: produce una clave perpetua `ORB1`.
- `orbita=coffee` con 2 €: muestra agradecimiento sin clave; desde 3 € produce una clave permanente `ORBS` para Colaborador. Nunca produce `ORB1` ni activa Pro.

La página valida modo, estado, importe, moneda, devolución y disputa; limita la creación de sesiones por IP y no expone rutas internas. Ejecuta:

```sh
php -l web/cafe.php
php distribution/test-license.php
```

## Mac App Store

El proyecto incluye `PrivacyInfo.xcprivacy`, pero la versión actual usa terminal, procesos y herramientas externas. No actives App Sandbox en el objetivo principal: rompería esas funciones. Para publicar en la Mac App Store conviene crear un objetivo específico y sandboxed, definir sus entitlements y decidir qué herramientas se adaptan o se retiran antes de enviarlo a revisión. La compilación directa puede seguir completa y sin sandbox.

## Comprobaciones manuales

- Free: editor dividido disponible; el segundo proyecto ofrece Colaborador de forma discreta.
- Colaborador: admite tres proyectos y perfiles; el cuarto ofrece Pro.
- Pro: proyectos y perfiles ilimitados conservan pestañas y cambios sin guardar al alternar.
- Nombres de archivo: se rechazan `.`, `..`, `/`, `:`, `\\` y controles.
- Perfiles: las contraseñas permanecen en el llavero de macOS.
- Subida al guardar: requiere confirmación y un destino SFTP/FTPS verificado.
