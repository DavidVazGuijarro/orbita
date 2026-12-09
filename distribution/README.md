# Distribución de Órbita

Órbita nunca tendrá anuncios. Órbita Pro se consigue invitando a un café: la voluntad, desde 2 €, una sola vez. Fuera de la App Store se paga con PayPal en web/cafe.php.

La configuración normal de Xcode abre la edición de lanzamiento, con las herramientas Pro disponibles sin coste. No inicia sesiones de compra, no pide tarjeta y no convierte el uso en una suscripción. El menú Órbita y Ajustes → Licencia son los puntos de acceso. Una compra no interrumpe el editor al abrir, guardar o cerrar un documento.

## Ediciones

Utiliza una sola condición en Swift Active Compilation Conditions, conservando las heredadas. Para probar, pasa la condición a xcodebuild sin editar el proyecto. Elige un directorio de compilación independiente para cada variante.

- Sin condición comercial. Lanzamiento gratuito con todas las funciones. Quien invita a un café y activa su clave ya ve Órbita Pro (nombre y sin recordatorios).
- ORBITA_STORE. StoreKit 2: los cafés se compran dentro de la app (Apple no permite PayPal para desbloquear funciones). El editor, Git, la terminal, SQLite y un servidor por proyecto siguen disponibles en Free.
- ORBITA_DIRECT. Las funciones Pro solo se desbloquean con una clave Ed25519 válida, que la app comprueba sin conexión. No requiere cuenta ni transmite el contenido de proyectos.

No vendas las dos ediciones como intercambiables. Restaurar compras solo recupera el producto de Apple. Para la versión directa, el usuario conserva una copia privada de la clave. Los perfiles y temas locales se conservan al cambiar de modalidad.

## Probar StoreKit

1. En Xcode crea una configuración StoreKit local y selecciónala en el esquema de Run. Añade los dos productos indicados abajo. Compila con ORBITA_STORE.
2. Crea tres cafés como compras no consumibles: es.davidvazguijarro.orbita.coffee2, coffee3 y coffee5 (propuesta 1,99 €, 2,99 € y 4,99 €). Cualquiera de ellos desbloquea Órbita Pro para siempre y se recupera con Restaurar compras. El panel muestra los precios que devuelve Apple.
3. Comprueba cancelar, compra pendiente, invitar a un café, restaurar tras reinstalar y reembolsar. Tras un reembolso Pro se bloquea, salvo que quede otro café válido. Con Pro desaparece todo lo relacionado con el café y la app se llama Órbita Pro. Verifica que la interfaz no muestra alertas promocionales al arrancar.
4. Antes de vender, registra los mismos productos en App Store Connect y prueba en sandbox. Falta preparar firma, capacidades, privacidad, App Sandbox y revisión de las funciones de terminal y herramientas externas. Esta configuración por sí sola no acredita una aprobación.

## Distribución directa con PayPal (OVH)

1. En un equipo privado con PHP 8.2 o posterior y Sodium, ejecuta desde la raíz del proyecto:
   `php distribution/generate-keys.php "$HOME/orbita-ed25519-private.txt"`.
   Haz una copia de seguridad cifrada de la clave privada. Mantén claves distintas para pruebas y producción. Copia solo la pública en ProConfig.publicKey dentro de Orbita/Services/OrbitaLicense.swift.
2. PayPal necesita una cuenta Business (el cambio desde una personal es gratuito). En developer.paypal.com → Apps & Credentials crea una app REST y copia el Client ID y el Secret, primero los de Sandbox y luego los de Live.
3. Publica web/index.html y web/cafe.php en el subdominio con HTTPS, PHP, cURL y Sodium. El botón de la app abre https://orbita.davidvazguijarro.es/cafe.php. Configura el servidor para no registrar la cadena de consulta de cafe.php: el enlace ?order= vuelve a mostrar la clave y es confidencial. El archivo orbita-private.php va en el directorio padre de DOCUMENT_ROOT, fuera de cualquier raíz web, accesible solo por PHP y el administrador.
4. Archivo privado de prueba (Sandbox):

```php
<?php
return [
    'paypal_client' => 'CLIENT_ID_DE_PAYPAL',
    'paypal_secret' => 'SECRET_DE_PAYPAL',
    'secret' => 'CLAVE_PRIVADA_BASE64',
    'live' => false
];
```

5. Ejecuta `php distribution/test-license.php`. Paga con una cuenta compradora de Sandbox, activa la clave en la app sin conexión y comprueba que una clave alterada falla. Para producción cambia a las credenciales Live y 'live' => true.
6. La página pide un importe libre (mínimo 2 €, sugerido 3 €) y solo emite clave para pedidos creados por ella (referencia orbita-pro), cobrados y en euros, así que otras ventas de tu cuenta de PayPal no sirven. La clave aparece al terminar el pago y se puede volver a ver con cafe.php?order=ID mientras el pago no se devuelva. Si alguien la pierde, busca su pago en PayPal (el ID del pedido) y envíale ese enlace. No hay correos automáticos, límite de dispositivos ni anulación de una clave ya activada; para eso hará falta un servidor de activaciones.

## Probar herramientas

- Ajustes → Apariencia permite crear y elegir paletas. Ajustes → General exporta e importa el tema activo y preferencias de edición mediante un archivo JSON, por ejemplo en iCloud Drive. Es una transferencia manual. No incluye proyectos, claves, servidores ni historial.
- En la configuración de despliegue puedes reutilizar perfiles. Las contraseñas pertenecen al llavero de macOS.
- Archivo → Subir este archivo al guardar requiere una confirmación específica y un destino SFTP o FTPS verificado. Prueba en un servidor de ensayo. Al cambiar de proyecto o cerrar la aplicación se desactiva. Detenerlo evita nuevas subidas, sin cancelar una transferencia que ya empezó.
