# Distribución de Órbita

La configuración normal de Xcode abre la edición de lanzamiento, con las herramientas Pro disponibles sin coste. No inicia sesiones de compra, no pide tarjeta y no convierte el uso en una suscripción. El menú Órbita y Ajustes → Licencia son los puntos de acceso. Una compra no interrumpe el editor al abrir, guardar o cerrar un documento.

## Ediciones

Utiliza una sola condición en Swift Active Compilation Conditions, conservando las heredadas. Para probar, pasa la condición a xcodebuild sin editar el proyecto. Elige un directorio de compilación independiente para cada variante.

- Sin condición comercial. Lanzamiento gratuito con todas las funciones.
- ORBITA_STORE. StoreKit 2, sin enlaces de pago de Stripe en el panel. El editor, SQLite editable, Git, la terminal y la configuración de un servidor por proyecto siguen disponibles en Free.
- ORBITA_DIRECT. La aplicación valida una clave Ed25519 sin conexión. No requiere cuenta ni transmite el contenido de proyectos.

No vendas las dos ediciones como intercambiables. Restaurar compras solo recupera el producto de Apple. Para la versión directa, el usuario conserva una copia privada de la clave. Los perfiles y temas locales se conservan al cambiar de modalidad.

## Probar StoreKit

1. En Xcode crea una configuración StoreKit local y selecciónala en el esquema de Run. Añade los dos productos indicados abajo. Compila con ORBITA_STORE.
2. Configura es.davidvazguijarro.orbita.pro como no consumible de pago único (propuesta 9,99 € en España) y es.davidvazguijarro.orbita.coffee como consumible opcional (propuesta 0,99 €). El panel muestra los precios que devuelve Apple.
3. Comprueba cancelar, compra pendiente, comprar Pro, restaurar tras reinstalar, revocar, desconectar la tienda y comprar dos cafés. El café no debe cambiar la licencia. Verifica que la interfaz no muestra alertas promocionales al arrancar.
4. Antes de vender, registra los mismos productos en App Store Connect y prueba en sandbox. Falta preparar firma, capacidades, privacidad, App Sandbox y revisión de las funciones de terminal y herramientas externas. Esta configuración por sí sola no acredita una aprobación.

## Distribución directa y OVH

1. En un equipo privado con PHP 8.2 o posterior y Sodium, ejecuta desde la raíz del proyecto:
   `php distribution/generate-keys.php "$HOME/orbita-ed25519-private.txt"`.
   Haz una copia de seguridad cifrada de la clave privada. Mantén claves distintas para pruebas y producción. Copia solo la pública en ProConfig.publicKey dentro de Orbita/Services/OrbitaLicense.swift.
2. En Stripe, crea un Payment Link de pago único para Pro, cantidad fija 1, sin productos adicionales. Configura el retorno tras el pago a `https://orbita.davidvazguijarro.es/licencia.php?session_id={CHECKOUT_SESSION_ID}`. Utiliza un enlace separado para el café, sin ese retorno. Asigna las URL buy.stripe.com a paymentLink y coffeeLink. No incluyas credenciales privadas en Swift ni en el repositorio.
3. Publica web/index.html y web/licencia.php en el subdominio con HTTPS, PHP, cURL y Sodium. Configura el servidor para no registrar la cadena de consulta de licencia.php. La URL permite volver a mostrar la clave y debe tratarse como confidencial. El archivo orbita-private.php va en el directorio padre de DOCUMENT_ROOT, fuera de cualquier raíz web, accesible solo por PHP y el administrador. Si el directorio padre se sirve en otro dominio, cambia la ruta a un directorio privado.
4. Configuración de prueba del archivo privado:

```php
<?php
return [
    'stripe' => 'CLAVE_RESTRINGIDA_DE_LECTURA_DE_SESIONES',
    'price' => 'price_ID_DEL_PRECIO_PRO',
    'link' => 'plink_ID_DEL_ENLACE_PRO',
    'secret' => 'CLAVE_PRIVADA_BASE64',
    'live' => false
];
```

5. Ejecuta `php distribution/test-license.php` y prueba el pago completo en modo de pruebas. Guarda la licencia, actívala sin conexión y comprueba que una clave alterada falla. Para producción, cambia conjuntamente las claves, enlaces, precio y live. Firma y notariza la aplicación antes de distribuir el DMG.
6. Esta primera versión entrega la clave en la página de retorno. Si se cierra, el administrador puede recuperar el enlace con el ID de sesión tras verificar al comprador. No envía correos automáticos. Una licencia emitida funciona sin conexión, sin límite de dispositivos ni revocación remota tras un reembolso. Antes de abrir ventas define soporte, términos, tratamiento de reembolsos y privacidad. No anuncies recuperación automática ni sincronización de compras entre tiendas.

## Probar herramientas

- Ajustes → Apariencia permite crear y elegir paletas. Ajustes → General exporta e importa el tema activo y preferencias de edición mediante un archivo JSON, por ejemplo en iCloud Drive. Es una transferencia manual. No incluye proyectos, claves, servidores ni historial.
- En la configuración de despliegue puedes reutilizar perfiles. Las contraseñas pertenecen al llavero de macOS.
- Archivo → Subir este archivo al guardar requiere una confirmación específica y un destino SFTP o FTPS verificado. Prueba en un servidor de ensayo. Al cambiar de proyecto o cerrar la aplicación se desactiva. Detenerlo evita nuevas subidas, sin cancelar una transferencia que ya empezó.
