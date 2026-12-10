# Distribución de Órbita

Órbita Free es útil para siempre y nunca muestra anuncios ni avisos automáticos de pago. Colaborador es una donación única desde 3 €. Pro cuesta 12,99 € una sola vez, o se mantiene mientras haya una aportación mensual activa (solo en la versión directa).

## Modalidades

Usa como máximo una condición en `Swift Active Compilation Conditions`:

- Sin condición comercial: compilación de desarrollo. Mantiene las herramientas Pro abiertas. Ya no hay modo de prueba de pagos: las claves son siempre reales.
- `ORBITA_DIRECT`: distribución directa. La compra Pro en `web/cafe.php` entrega una clave Ed25519 `ORB1` que se verifica sin conexión.
- `ORBITA_STORE`: Mac App Store con StoreKit 2. Solo se ofrece Pro como compra no consumible. Se reconocen las transacciones anteriores de Colaborador al restaurar compras.

Free incluye editor dividido, Git, terminal, SQLite, dos proyectos y un perfil guardado. Colaborador amplía a tres proyectos y tres perfiles, añade cuatro temas exclusivos, creador de temas, transferencia de preferencias, subida al guardar e insignia. Pro incluye todo lo anterior sin límites de proyectos ni perfiles.

## StoreKit

El esquema Orbita App Store utiliza el catálogo de pruebas local al ejecutar desde Xcode. En App Store Connect configura el producto real:

- `es.davidvazguijarro.orbita.pro`: no consumible, 12,99 €. Mantén este ID para respetar las compras anteriores.
La descarga de la tienda es gratuita. El único producto a la venta es Pro.

Prueba compra, cancelación, compra pendiente, restauración y revocación. Colaborador debe restaurar todas sus ventajas, pero nunca activar Pro. No debe aparecer ningún aviso promocional al arrancar.

## Stripe directo

Solo hay modo real. `web/cafe.php` se publica en `/proyectos/orbita/` de davidvazguijarro.es (el resto de la web vive en el repositorio de la web unificada), con HTTPS, PHP 8.2+, cURL y Sodium. Crea `orbita-private.php` fuera de la raíz pública:

```php
<?php
return [
    'stripe_live' => 'sk_live_…',
    'secret' => 'CLAVE_PRIVADA_REAL_BASE64',
    // Enlace de acceso por correo al portal de Stripe, con cancelación habilitada.
    'portal_live' => 'https://billing.stripe.com/p/login/…',
    'admin_hash' => '…',
];
```

Genera un par real en un equipo privado:

```sh
php distribution/generate-keys.php "$HOME/orbita-ed25519-private.txt"
```

Guarda y cifra la clave privada; nunca debe entrar en Git. Copia únicamente la clave pública en `ProConfig.publicKey` (ya está puesta la actual). La clave privada va solo en el campo `secret` de `orbita-private.php`.

`cafe.php` usa metadatos separados:

- `orbita=pro` por 12,99 € (también reconoce las compras anteriores de 10 € y 15 €): produce una clave perpetua `ORB1`.
- `orbita=monthly`: 3, 5 o 10 €/mes (Checkout en modo suscripción). Produce una clave `ORBM` que identifica la suscripción. La app la renueva con `POST cafe.php check=1&key=...`: el servidor consulta la suscripción en Stripe y devuelve una concesión firmada (`until` = fin del periodo pagado + 3 días). Si la suscripción se cancela o deja de pagarse, la concesión no se renueva y Órbita vuelve a Free (o a Colaborador). Si Stripe no responde, el servidor devuelve 503 y la app conserva su concesión vigente. Configura el enlace del portal de clientes (`portal_live` / `portal_test`) y prueba compra, renovación y cancelación.
- `orbita=coffee` desde 3 € produce una clave permanente `ORBS` para Colaborador. Nunca produce `ORB1` ni activa Pro.

- Claves regaladas `ORBG` (sin Stripe, sin caducidad): se generan en el panel (panel unificado en `/proyectos/admin/` → Regalar una licencia Pro; vive en el repositorio de la web) con el correo y el código de dispositivo que muestra la app en Ajustes → Licencia. La clave solo funciona en ese Mac. Se pueden regenerar con los mismos datos; el panel no guarda nada.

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
