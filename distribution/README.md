# Distribución de Órbita

Órbita nunca tendrá anuncios. Órbita Pro se consigue de dos formas: un café (la voluntad, desde 2 €) da Pro durante un mes desde el pago; la licencia (10 €, un solo pago), o un café de 10 € o más, da Pro para siempre. Fuera de la App Store se paga con Stripe en web/cafe.php.

La configuración normal de Xcode abre la edición de lanzamiento, con las herramientas Pro disponibles sin coste. No inicia sesiones de compra, no pide tarjeta y no convierte el uso en una suscripción. El menú Órbita y Ajustes → Licencia son los puntos de acceso. Una compra no interrumpe el editor al abrir, guardar o cerrar un documento.

## Ediciones

Utiliza una sola condición en Swift Active Compilation Conditions, conservando las heredadas. Para probar, pasa la condición a xcodebuild sin editar el proyecto. Elige un directorio de compilación independiente para cada variante.

- Sin condición comercial. Lanzamiento gratuito con todas las funciones y versión de prueba: el botón del café abre cafe.php?prueba=1 (Stripe en modo prueba, pagos ficticios) y acepta claves de prueba. Quien activa su clave ya ve Órbita Pro (nombre y sin recordatorios).
- ORBITA_STORE. StoreKit 2: los cafés se compran dentro de la app (Apple no permite pagos externos para desbloquear funciones). El editor, Git, la terminal, SQLite y un servidor por proyecto siguen disponibles en Free.
- ORBITA_DIRECT. Versión definitiva: pagos reales en cafe.php. Las funciones Pro solo se desbloquean con una clave Ed25519 real, que la app comprueba sin conexión; las claves de prueba no sirven. No requiere cuenta ni transmite el contenido de proyectos.

No vendas las dos ediciones como intercambiables. Restaurar compras solo recupera el producto de Apple. Para la versión directa, el usuario conserva una copia privada de la clave. Los perfiles y temas locales se conservan al cambiar de modalidad.

## Probar StoreKit

1. En Xcode crea una configuración StoreKit local y selecciónala en el esquema de Run. Añade los dos productos indicados abajo. Compila con ORBITA_STORE.
2. Crea tres cafés como suscripciones no renovables de un mes: es.davidvazguijarro.orbita.coffee2, coffee3 y coffee5 (2,00 €, 3,00 € y 5,00 €, con España como país de precio base para que nunca baje de 2 €; la app oculta cualquier café en euros por debajo de 2 €). Cada uno da Pro durante un mes desde la compra. Crea además la licencia es.davidvazguijarro.orbita.pro como compra no consumible de 10,00 €: Pro para siempre. Todo se recupera con Restaurar compras. El panel muestra los precios que devuelve Apple.
3. Comprueba cancelar, compra pendiente, invitar a un café, comprar la licencia, restaurar tras reinstalar y reembolsar. Tras un reembolso se quita lo de esa compra; Pro sigue si queda otra vigente. Pasado el mes de un café, Pro se bloquea sola y vuelven los recordatorios. Con Pro desaparece todo lo relacionado con el café y la app se llama Órbita Pro. Verifica que la interfaz no muestra alertas promocionales al arrancar.
4. Antes de vender, registra los mismos productos en App Store Connect y prueba en sandbox. Falta preparar firma, capacidades, privacidad, App Sandbox y revisión de las funciones de terminal y herramientas externas. Esta configuración por sí sola no acredita una aprobación.

## Distribución directa con Stripe (OVH)

Hay dos modos que conviven: prueba (pagos ficticios, claves de prueba) y real. Cada uno tiene sus claves de Stripe y su par de claves de firma, así que una clave de prueba nunca desbloquea la versión definitiva.

### Ahora: modo prueba

1. Crea la cuenta en stripe.com (no hace falta activarla para probar). En Desarrolladores → Claves de API, con «Modo de prueba» activado, copia la clave secreta sk_test_….
2. La clave pública de prueba ya está en ProConfig.testPublicKey. Su clave privada te la paso aparte: no va al repositorio.
3. Publica web/index.html y web/cafe.php en el subdominio con HTTPS, PHP 8.2+, cURL y Sodium. Crea orbita-private.php en el directorio padre de DOCUMENT_ROOT, fuera de cualquier raíz web:

```php
<?php
return [
    'stripe_test' => 'sk_test_…',
    'secret_test' => 'CLAVE_PRIVADA_DE_PRUEBA_BASE64',
];
```

4. Mientras no haya claves reales, cafe.php funciona siempre en modo prueba y lo avisa con una franja amarilla. Paga con la tarjeta 4242 4242 4242 4242, cualquier fecha futura y CVC. Pega la clave en Ajustes → Licencia de una versión sin ORBITA_DIRECT: la app pasa a llamarse Órbita Pro. Ejecuta `php distribution/test-license.php` para las comprobaciones de firma.

### Al lanzar: pagos reales

1. Activa la cuenta de Stripe (datos fiscales y cuenta bancaria). En Ajustes → Métodos de pago activa tarjeta, Apple Pay y Google Pay; Bizum requiere solicitarlo y mostrar en la web tu NIF o número de registro.
2. En un equipo privado ejecuta `php distribution/generate-keys.php "$HOME/orbita-ed25519-private.txt"` (en el Mac: `brew install php`). Haz copia cifrada de la privada y copia la pública en ProConfig.publicKey.
3. Añade a orbita-private.php la clave real y la privada real (deja las de prueba, siguen sirviendo con cafe.php?prueba=1):

```php
    'stripe_live' => 'sk_live_…',
    'secret' => 'CLAVE_PRIVADA_REAL_BASE64',
```

4. Compila con ORBITA_DIRECT: el botón abre cafe.php sin ?prueba y solo acepta claves reales.

### Cómo funciona

La página ofrece un café de importe libre (mínimo 2 €, sugerido 3 €) y la licencia de 10 € (cafe.php#vida, que es lo que abre el botón de la licencia en la app), y crea una sesión de Stripe Checkout; el cobro se hace en la página de Stripe, sin JavaScript de terceros en la tuya. Al volver (cafe.php?session=cs_…) comprueba con la API que la sesión es de Órbita (metadata orbita=pro), está pagada, en euros, desde 2 € y sin devolución ni disputa, y entonces firma la clave: desde 10 € una clave para siempre (ORB1), y por debajo una clave de un mes desde el pago (ORBM, con la fecha de fin firmada; la app la comprueba sin conexión y deja de dar Pro al acabar). Una clave de un mes nunca sustituye a una para siempre. Esa misma dirección vuelve a mostrar la clave mientras el pago no se devuelva, así que es confidencial: configura el servidor para no registrar la cadena de consulta de cafe.php. Si alguien la pierde, busca su pago en Stripe (Pagos → sesión de Checkout, cs_…) y envíale cafe.php?session=ID. No hay correos automáticos, límite de dispositivos ni anulación de una clave ya activada; para eso hará falta un servidor de activaciones.

## Probar herramientas

- Ajustes → Apariencia permite crear y elegir paletas. Ajustes → General exporta e importa el tema activo y preferencias de edición mediante un archivo JSON, por ejemplo en iCloud Drive. Es una transferencia manual. No incluye proyectos, claves, servidores ni historial.
- En la configuración de despliegue puedes reutilizar perfiles. Las contraseñas pertenecen al llavero de macOS.
- Archivo → Subir este archivo al guardar requiere una confirmación específica y un destino SFTP o FTPS verificado. Prueba en un servidor de ensayo. Al cambiar de proyecto o cerrar la aplicación se desactiva. Detenerlo evita nuevas subidas, sin cancelar una transferencia que ya empezó.
