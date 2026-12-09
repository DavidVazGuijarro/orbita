# Distribución de Órbita

Órbita Free es útil para siempre y nunca muestra anuncios ni avisos automáticos de pago. Colaborador es una donación única desde 3 €. Pro cuesta 12,99 € una sola vez, o se mantiene mientras haya una aportación mensual activa (solo en la versión directa).

## Modalidades

Usa como máximo una condición en `Swift Active Compilation Conditions`:

- Sin condición comercial: compilación de desarrollo. Mantiene las herramientas Pro abiertas y usa Stripe en modo de prueba.
- `ORBITA_DIRECT`: distribución directa. La compra Pro en `web/cafe.php` entrega una clave Ed25519 `ORB1` que se verifica sin conexión.
- `ORBITA_STORE`: Mac App Store con StoreKit 2. Pro y los packs Colaborador son no consumibles.

Free incluye editor dividido, Git, terminal, SQLite, un proyecto y un perfil guardado. Colaborador amplía a tres proyectos y tres perfiles, añade cuatro temas exclusivos, creador de temas, transferencia de preferencias, subida al guardar e insignia. Pro incluye todo lo anterior sin límites de proyectos ni perfiles.

## StoreKit

Configura estos productos en App Store Connect y en el archivo StoreKit local:

- `es.davidvazguijarro.orbita.pro`: no consumible, 12,99 €. Mantén este ID para respetar las compras anteriores.
- `es.davidvazguijarro.orbita.supporter3`: no consumible de 3 €, desbloquea Colaborador.

Prueba compra, cancelación, compra pendiente, restauración y revocación. Colaborador debe restaurar todas sus ventajas, pero nunca activar Pro. No debe aparecer ningún aviso promocional al arrancar.

## Stripe directo

Hay modos de prueba y real separados. `web/cafe.php` se publica en `/proyectos/orbita/` de davidvazguijarro.es (el resto de la web vive en el repositorio de la web unificada), con HTTPS, PHP 8.2+, cURL y Sodium. Crea `orbita-private.php` fuera de la raíz pública:

```php
<?php
return [
    'stripe_test' => 'sk_test_…',
    'secret_test' => 'CLAVE_PRIVADA_DE_PRUEBA_BASE64',
    // Enlaces de acceso por correo al portal de Stripe, con cancelación habilitada.
    'portal_test' => 'https://billing.stripe.com/p/login/…',
    'portal_live' => 'https://billing.stripe.com/p/login/…',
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

- `orbita=pro` por 12,99 € (también reconoce las compras anteriores de 10 € y 15 €): produce una clave perpetua `ORB1`.
- `orbita=monthly`: 3, 5 o 10 €/mes (Checkout en modo suscripción). Produce una clave `ORBM` que identifica la suscripción. La app la renueva con `POST cafe.php check=1&key=...`: el servidor consulta la suscripción en Stripe y devuelve una concesión firmada (`until` = fin del periodo pagado + 3 días). Si la suscripción se cancela o deja de pagarse, la concesión no se renueva y Órbita vuelve a Free (o a Colaborador). Si Stripe no responde, el servidor devuelve 503 y la app conserva su concesión vigente. Configura el enlace del portal de clientes (`portal_live` / `portal_test`) y prueba compra, renovación y cancelación.
- `orbita=coffee` desde 3 € produce una clave permanente `ORBS` para Colaborador. Nunca produce `ORB1` ni activa Pro.

La página valida modo, estado, importe, moneda, devolución y disputa; limita la creación de sesiones por IP y no expone rutas internas. Ejecuta:

```sh
php -l web/cafe.php
php distribution/test-license.php
```

## Mac App Store

Selecciona el esquema **Orbita App Store** en Xcode, asigna tu equipo de Apple y archiva para macOS. El esquema utiliza StoreKit y App Sandbox. La build directa conserva su configuración. Antes de enviar el archivo prueba la restauración de compras, los proyectos reabiertos, la terminal, Git, la vista previa y las transferencias en un Mac con esta configuración. Las herramientas de línea de comandos heredan las restricciones del sandbox. Los precios y productos se configuran también en App Store Connect y deben pasar revisión.

## Comprobaciones manuales

- Free: editor dividido disponible; el segundo proyecto ofrece Colaborador de forma discreta.
- Colaborador: admite tres proyectos y perfiles; el cuarto ofrece Pro.
- Pro: proyectos y perfiles ilimitados conservan pestañas y cambios sin guardar al alternar.
- Nombres de archivo: se rechazan `.`, `..`, `/`, `:`, `\\` y controles.
- Perfiles: las contraseñas permanecen en el llavero de macOS.
- Subida al guardar: requiere confirmación y un destino SFTP/FTPS verificado.
