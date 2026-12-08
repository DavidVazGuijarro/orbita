import Foundation
import Observation

// MARK: - Atajos de teclado

struct ShortcutItem: Identifiable, Hashable {
    let keys: String
    let title: String
    let icon: String
    var id: String { title }

    /// El título se escribe en español y se traduce con el catálogo de textos.
    init(keys: String, title: String, icon: String) {
        self.keys = keys
        self.title = tr(title)
        self.icon = icon
    }
}

struct ShortcutGroup: Identifiable {
    let title: String
    let icon: String
    let items: [ShortcutItem]
    var id: String { title }

    init(title: String, icon: String, items: [ShortcutItem]) {
        self.title = tr(title)
        self.icon = icon
        self.items = items
    }
}

enum ShortcutCatalog {
    static let groups: [ShortcutGroup] = [
        ShortcutGroup(title: "Archivos y carpetas", icon: "folder", items: [
            ShortcutItem(keys: "⌘O", title: "Abrir carpeta", icon: "folder"),
            ShortcutItem(keys: "⇧⌘O", title: "Abrir archivo", icon: "doc"),
            ShortcutItem(keys: "⌘P", title: "Abrir rápido", icon: "magnifyingglass"),
            ShortcutItem(keys: "⌘N", title: "Nuevo archivo", icon: "doc.badge.plus"),
            ShortcutItem(keys: "⌘S", title: "Guardar", icon: "square.and.arrow.down"),
            ShortcutItem(keys: "⌥⌘S", title: "Guardar todo", icon: "square.and.arrow.down.on.square"),
            ShortcutItem(keys: "⌘W", title: "Cerrar pestaña", icon: "xmark.square"),
            ShortcutItem(keys: "⌃Tab", title: "Pestaña siguiente", icon: "arrow.right.square"),
            ShortcutItem(keys: "⌃⇧Tab", title: "Pestaña anterior", icon: "arrow.left.square"),
            ShortcutItem(keys: "⇧⌘R", title: "Actualizar árbol de archivos", icon: "arrow.clockwise")
        ]),
        ShortcutGroup(title: "Buscar", icon: "magnifyingglass", items: [
            ShortcutItem(keys: "⌘F", title: "Buscar en el archivo", icon: "text.magnifyingglass"),
            ShortcutItem(keys: "⌥⌘F", title: "Buscar y reemplazar", icon: "arrow.left.arrow.right"),
            ShortcutItem(keys: "⌘G", title: "Siguiente coincidencia", icon: "chevron.down"),
            ShortcutItem(keys: "⇧⌘G", title: "Coincidencia anterior", icon: "chevron.up"),
            ShortcutItem(keys: "⌘E", title: "Usar selección para buscar", icon: "text.cursor"),
            ShortcutItem(keys: "⇧⌘F", title: "Buscar en todo el proyecto", icon: "doc.text.magnifyingglass")
        ]),
        ShortcutGroup(title: "Edición", icon: "pencil", items: [
            ShortcutItem(keys: "⌘/", title: "Comentar o descomentar", icon: "text.bubble"),
            ShortcutItem(keys: "⌘]", title: "Aumentar sangría", icon: "increase.indent"),
            ShortcutItem(keys: "⌘[", title: "Reducir sangría", icon: "decrease.indent"),
            ShortcutItem(keys: "⇧⌘D", title: "Duplicar línea", icon: "plus.square.on.square"),
            ShortcutItem(keys: "⌥⌘↑", title: "Mover línea arriba", icon: "arrow.up"),
            ShortcutItem(keys: "⌥⌘↓", title: "Mover línea abajo", icon: "arrow.down"),
            ShortcutItem(keys: "⌘L", title: "Ir a la línea", icon: "arrow.right.to.line"),
            ShortcutItem(keys: "⌘Z / ⇧⌘Z", title: "Deshacer / rehacer", icon: "arrow.uturn.backward"),
            ShortcutItem(keys: "Esc / ⌥Esc", title: "Autocompletar palabra", icon: "text.append"),
            ShortcutItem(keys: "⌥⇧F", title: "Formatear documento", icon: "wand.and.stars")
        ]),
        ShortcutGroup(title: "Multicursor y plegado", icon: "character.cursor.ibeam", items: [
            ShortcutItem(keys: "⌘D", title: "Seleccionar la siguiente coincidencia", icon: "plus.rectangle.on.rectangle"),
            ShortcutItem(keys: "⇧⌘L", title: "Seleccionar todas las coincidencias", icon: "text.cursor"),
            ShortcutItem(keys: "⌃⇧↑ / ⌃⇧↓", title: "Añadir cursor arriba o abajo", icon: "arrow.up.and.down"),
            ShortcutItem(keys: "⌥⌘clic", title: "Añadir o quitar un cursor", icon: "cursorarrow.click"),
            ShortcutItem(keys: "⌥ arrastrar", title: "Selección en columna", icon: "rectangle.dashed"),
            ShortcutItem(keys: "Esc", title: "Volver a un solo cursor", icon: "escape"),
            ShortcutItem(keys: "⌥⌘← / ⌥⌘→", title: "Plegar o desplegar el bloque", icon: "chevron.right.square"),
            ShortcutItem(keys: "⌥⇧⌘← / ⌥⇧⌘→", title: "Plegar o desplegar todo", icon: "rectangle.compress.vertical")
        ]),
        ShortcutGroup(title: "Herramientas", icon: "hammer", items: [
            ShortcutItem(keys: "⇧⌘P", title: "Paleta de comandos", icon: "command"),
            ShortcutItem(keys: "⌃`", title: "Mostrar u ocultar la terminal", icon: "terminal"),
            ShortcutItem(keys: "⇧⌘V", title: "Mostrar u ocultar la vista previa", icon: "eye"),
            ShortcutItem(keys: "⌘\\", title: "Editor dividido", icon: "rectangle.split.2x1"),
            ShortcutItem(keys: "⌃⌘U", title: "Subir el archivo al servidor", icon: "icloud.and.arrow.up")
        ]),
        ShortcutGroup(title: "Visualización", icon: "eye", items: [
            ShortcutItem(keys: "⌘+", title: "Aumentar texto", icon: "textformat.size.larger"),
            ShortcutItem(keys: "⌘-", title: "Reducir texto", icon: "textformat.size.smaller"),
            ShortcutItem(keys: "⌘0", title: "Tamaño de texto por defecto", icon: "textformat.size"),
            ShortcutItem(keys: "⌥Z", title: "Ajustar líneas", icon: "text.alignleft"),
            ShortcutItem(keys: "⌘,", title: "Ajustes", icon: "gearshape"),
            ShortcutItem(keys: "⌘?", title: "Ayuda", icon: "questionmark.circle")
        ])
    ]

    /// Los imprescindibles, para la pantalla de inicio.
    static let essentials: [ShortcutItem] = [
        ShortcutItem(keys: "⌘O", title: "Abrir carpeta", icon: "folder"),
        ShortcutItem(keys: "⌘P", title: "Abrir rápido", icon: "magnifyingglass"),
        ShortcutItem(keys: "⇧⌘F", title: "Buscar en el proyecto", icon: "doc.text.magnifyingglass"),
        ShortcutItem(keys: "⇧⌘P", title: "Paleta de comandos", icon: "command"),
        ShortcutItem(keys: "⌘,", title: "Ajustes", icon: "gearshape"),
        ShortcutItem(keys: "⌘?", title: "Ayuda", icon: "questionmark.circle")
    ]
}

// MARK: - Temas de ayuda

struct HelpSection: Identifiable {
    let heading: String?
    let paragraphs: [String]
    var bullets: [String] = []
    var id: String { (heading ?? "") + (paragraphs.first ?? "") }

    /// Los textos se escriben en español y se traducen con el catálogo de textos.
    init(heading: String?, paragraphs: [String], bullets: [String] = []) {
        self.heading = heading.map(tr)
        self.paragraphs = paragraphs.map(tr)
        self.bullets = bullets.map(tr)
    }
}

enum HelpTopic: String, CaseIterable, Identifiable {
    case gettingStarted, files, editing, search, tools, shortcuts, settings, languages, troubleshooting

    var id: String { rawValue }

    var title: String {
        switch self {
        case .gettingStarted: return tr("Primeros pasos")
        case .files: return tr("Archivos y carpetas")
        case .editing: return tr("Editar código")
        case .search: return tr("Buscar y reemplazar")
        case .tools: return tr("Herramientas")
        case .shortcuts: return tr("Atajos de teclado")
        case .settings: return tr("Ajustes")
        case .languages: return tr("Lenguajes compatibles")
        case .troubleshooting: return tr("Solución de problemas")
        }
    }

    var icon: String {
        switch self {
        case .gettingStarted: return "sparkles"
        case .files: return "folder"
        case .editing: return "pencil.and.outline"
        case .search: return "magnifyingglass"
        case .tools: return "hammer"
        case .shortcuts: return "command"
        case .settings: return "gearshape"
        case .languages: return "chevron.left.forwardslash.chevron.right"
        case .troubleshooting: return "wrench.and.screwdriver"
        }
    }

    var summary: String {
        switch self {
        case .gettingStarted: return tr("Qué es Órbita y cómo empezar a trabajar en un proyecto.")
        case .files: return tr("Abrir carpetas, navegar por el árbol y gestionar archivos.")
        case .editing: return tr("Pestañas, sangría, comentarios y otras ayudas al escribir.")
        case .search: return tr("Buscar en un archivo o en todo el proyecto.")
        case .tools: return tr("Terminal, git, vista previa, SQLite, despliegue, formateo y más.")
        case .shortcuts: return tr("Todas las combinaciones de teclas de Órbita.")
        case .settings: return tr("Personaliza el editor, la apariencia y el comportamiento.")
        case .languages: return tr("Lenguajes con resaltado de sintaxis y sus extensiones.")
        case .troubleshooting: return tr("Qué hacer si algo no funciona como esperas.")
        }
    }

    var sections: [HelpSection] {
        switch self {
        case .gettingStarted:
            return [
                HelpSection(heading: nil, paragraphs: [
                    "Órbita es un editor de código nativo para macOS, ligero y rápido, pensado para trabajar con carpetas de proyecto: webs en PHP, JavaScript, HTML y CSS, scripts, apps en Swift o Kotlin y archivos de configuración."
                ]),
                HelpSection(heading: "Abrir un proyecto", paragraphs: [
                    "Pulsa **⌘O** o el botón **Abrir carpeta** y elige la carpeta raíz de tu proyecto. Aparecerá en la barra lateral con todos sus archivos."
                ], bullets: [
                    "Haz clic en un archivo para abrirlo en una pestaña.",
                    "Con **⌘P** puedes abrir cualquier archivo escribiendo parte de su nombre.",
                    "Las carpetas recientes aparecen en la pantalla de inicio y en **Archivo › Abrir reciente**."
                ]),
                HelpSection(heading: "Guardar", paragraphs: [
                    "Un punto en la pestaña indica que hay cambios sin guardar. Guarda con **⌘S** o todas las pestañas a la vez con **⌥⌘S**. Si cierras una pestaña o la app con cambios pendientes, Órbita te preguntará antes."
                ]),
                HelpSection(heading: "Al volver a abrir", paragraphs: [
                    "Órbita recuerda la última carpeta y las pestañas que tenías abiertas. Puedes desactivarlo en **Ajustes › General**."
                ])
            ]
        case .files:
            return [
                HelpSection(heading: "La barra lateral", paragraphs: [
                    "Muestra el árbol de la carpeta abierta. Las carpetas se cargan al desplegarlas, así que incluso los proyectos grandes abren al instante."
                ], bullets: [
                    "Se ocultan automáticamente **.git**, **node_modules**, **.DS_Store** y otras carpetas de herramientas.",
                    "Los archivos ocultos (los que empiezan por punto) se pueden mostrar en **Ajustes › General**. **.htaccess**, **.env** y **.gitignore** se muestran siempre."
                ]),
                HelpSection(heading: "Crear, renombrar y borrar", paragraphs: [
                    "Haz clic con el botón derecho sobre cualquier elemento del árbol:"
                ], bullets: [
                    "**Nuevo archivo** y **Nueva carpeta** se crean junto al elemento (o dentro, si es una carpeta). También tienes botones en la cabecera para crear en la raíz.",
                    "**Renombrar** actualiza las pestañas abiertas de ese archivo o carpeta.",
                    "**Mover a la papelera** pide confirmación y se puede recuperar desde el Finder."
                ]),
                HelpSection(heading: "Cambios hechos fuera de Órbita", paragraphs: [
                    "Si modificas un archivo abierto desde otro programa (por ejemplo con git), Órbita lo recarga al volver a la app, siempre que no tengas cambios sin guardar en esa pestaña.",
                    "Los archivos nuevos creados desde fuera aparecen en el árbol al pulsar **⇧⌘R** o el botón de actualizar."
                ])
            ]
        case .editing:
            return [
                HelpSection(heading: "Pestañas", paragraphs: [
                    "Cada archivo abierto tiene su propia pestaña, con su historial de deshacer, su selección y su posición de scroll. Cambia entre pestañas con **⌃Tab** y **⌃⇧Tab**, o haz clic derecho sobre una para cerrar las demás."
                ]),
                HelpSection(heading: "Ayudas al escribir", paragraphs: [], bullets: [
                    "**Sangría automática**: al pulsar Enter se mantiene la sangría de la línea, y se añade un nivel después de **{**, **[** o **(**.",
                    "**Cierre de paréntesis**: al escribir **(**, **[** o **{** se añade el cierre. Con texto seleccionado, lo envuelve.",
                    "**Tab** inserta la sangría del archivo: Órbita detecta si usa tabuladores o espacios.",
                    "La línea del cursor se resalta y su número aparece más marcado."
                ]),
                HelpSection(heading: "Menú Editor", paragraphs: [], bullets: [
                    "**⌘/** comenta o descomenta las líneas seleccionadas con la sintaxis de cada lenguaje.",
                    "**⌘]** y **⌘[** aumentan o reducen la sangría.",
                    "**⇧⌘D** duplica la línea y **⌥⌘↑ / ⌥⌘↓** la mueven.",
                    "**⌘L** salta a un número de línea.",
                    "**⌥Z** activa o desactiva el ajuste de líneas largas."
                ]),
                HelpSection(heading: "Varios cursores", paragraphs: [
                    "Escribe en varios sitios a la vez. Todo lo que tecleas, borras o pegas se aplica en cada cursor, y se deshace de una sola vez con **⌘Z**."
                ], bullets: [
                    "**⌘D** selecciona la palabra del cursor y, cada vez que lo pulsas, añade la siguiente coincidencia.",
                    "**⇧⌘L** selecciona todas las coincidencias del archivo.",
                    "**⌥⌘clic** añade un cursor donde pinchas (o lo quita si ya había uno).",
                    "**⌃⇧↑** y **⌃⇧↓** añaden un cursor en la línea de arriba o de abajo.",
                    "Arrastrar con **⌥** hace una selección en columna, y cada fila se convierte en un cursor.",
                    "**Esc** o un clic normal vuelven a dejar un solo cursor."
                ]),
                HelpSection(heading: "Plegar código", paragraphs: [
                    "Junto a los números de línea aparece una flecha en las líneas que abren un bloque (**{**, **[** o **(**). Haz clic para plegarlo; en su lugar verás **⋯**, y al pulsarlo se despliega. También se despliega solo si el cursor entra en el bloque."
                ], bullets: [
                    "**⌥⌘←** pliega el bloque del cursor y **⌥⌘→** lo despliega.",
                    "**⌥⇧⌘←** pliega todos los bloques del archivo y **⌥⇧⌘→** los despliega todos."
                ]),
                HelpSection(heading: "Editor dividido", paragraphs: [
                    "`⌘\\` (o **Visualización › Editor dividido**) abre un segundo panel a la derecha. Puedes ver dos partes del mismo archivo a la vez, o elegir otro archivo abierto en el menú de la cabecera del panel. Los dos paneles comparten el texto y el deshacer, y los comandos del menú Editor actúan sobre el panel donde está el cursor."
                ]),
                HelpSection(heading: "Comparar archivos", paragraphs: [
                    "En **Editor › Comparar** puedes ver las diferencias del archivo actual con la versión guardada en disco, con la del último commit de git o con otro archivo. Desde el árbol, el menú contextual ofrece **Comparar con** el archivo abierto, o **Marcar para comparar** y después elegir el segundo archivo."
                ], bullets: [
                    "La ventana **Comparar** muestra las dos versiones lado a lado: en verde lo añadido, en rojo lo quitado y en naranja las líneas modificadas, con la parte exacta que cambia resaltada.",
                    "Las flechas saltan de un cambio a otro, y **Solo cambios** oculta lo que es igual (deja tres líneas de contexto)."
                ]),
                HelpSection(heading: "Lenguaje y codificación", paragraphs: [
                    "La barra de estado muestra la línea y columna, la sangría, la codificación y el lenguaje. Haz clic en el lenguaje para cambiar el resaltado a mano. Órbita conserva la codificación original al guardar (UTF-8 o Windows-1252)."
                ])
            ]
        case .search:
            return [
                HelpSection(heading: "En el archivo actual", paragraphs: [
                    "**⌘F** abre la barra de búsqueda de macOS encima del editor, y **⌥⌘F** la de buscar y reemplazar. Usa **⌘G** y **⇧⌘G** para saltar entre coincidencias."
                ]),
                HelpSection(heading: "En todo el proyecto", paragraphs: [
                    "**⇧⌘F** abre la pestaña **Buscar** de la barra lateral. Si tienes texto seleccionado, se usa como búsqueda."
                ], bullets: [
                    "Busca mientras escribes, a partir de dos caracteres.",
                    "Activa **Aa** para distinguir mayúsculas y minúsculas, y **✱** para usar expresiones regulares.",
                    "Haz clic en un resultado para abrir el archivo en esa línea.",
                    "Se omiten los archivos binarios y los de más de 2 MB. Como máximo se muestran 5.000 resultados."
                ]),
                HelpSection(heading: "Reemplazar en el proyecto", paragraphs: [
                    "Pulsa la flecha a la izquierda del campo de búsqueda para mostrar **Reemplazar por** y luego **Reemplazar todo**. Órbita pide confirmación, se salta los archivos abiertos con cambios sin guardar y respeta la codificación de cada archivo. En modo expresión regular puedes usar **$1**, **$2**… En los archivos abiertos se puede deshacer con **⌘Z**."
                ]),
                HelpSection(heading: "Abrir rápido", paragraphs: [
                    "**⌘P** busca archivos por nombre. No hace falta escribirlo entero: «wsp» encuentra «Workspace.swift». Muévete con las flechas y abre con Enter."
                ])
            ]
        case .tools:
            return [
                HelpSection(heading: "Paleta de comandos", paragraphs: [
                    "**⇧⌘P** abre una lista con todas las acciones de Órbita. Escribe parte del nombre («term», «tema», «format»…) y pulsa Enter. También sirve para cambiar de tema o de lenguaje."
                ]),
                HelpSection(heading: "Terminal integrada", paragraphs: [
                    "**⌃`** muestra u oculta una terminal en la parte de abajo, ya situada en la carpeta del proyecto. La sesión sigue viva aunque la ocultes. Usa tu shell y tu PATH de siempre (Homebrew, nvm…)."
                ]),
                HelpSection(heading: "Git", paragraphs: [
                    "Si la carpeta es un repositorio, la barra de estado muestra la rama y el número de archivos con cambios. En el árbol verás una letra junto a cada archivo cambiado y un punto en las carpetas que los contienen. En el margen del editor aparecen barras verdes (líneas nuevas), azules (modificadas) y un triángulo rojo (líneas borradas)."
                ], bullets: [
                    "**M** modificado · **A** añadido · **U** nuevo sin seguimiento · **D** eliminado · **R** renombrado · **!** en conflicto"
                ]),
                HelpSection(heading: "Vista previa", paragraphs: [
                    "**⇧⌘V** abre a la derecha una vista previa del archivo actual. Los HTML se cargan directamente; los PHP se sirven con el servidor integrado de PHP (`php -S`), así que necesitas PHP instalado. Se recarga sola cada vez que guardas."
                ], bullets: [
                    "Los archivos **Markdown** se muestran con formato (títulos, listas, tablas, código, imágenes…) y se actualizan mientras escribes, sin guardar.",
                    "Las **imágenes** también se ven en la vista previa. Además, al abrirlas en una pestaña tienes un visor con zoom, tamaño real y fondo de cuadros para la transparencia."
                ]),
                HelpSection(heading: "Comprobar la sintaxis al guardar", paragraphs: [
                    "Al guardar, Órbita revisa la sintaxis de PHP (`php -l`), JavaScript (`node --check`) y JSON. Si hay un error, aparece un punto rojo en el margen y el mensaje en la barra de estado; haz clic en él para ir a la línea. Se puede desactivar en Ajustes › Editor."
                ]),
                HelpSection(heading: "Formatear documento", paragraphs: [
                    "**⌥⇧F** formatea el archivo. El JSON se formatea sin instalar nada y conservando el orden de las claves. Para HTML, CSS, JavaScript, TypeScript, Markdown y YAML hace falta Prettier (`npm install -g prettier`). Se puede deshacer con **⌘Z**."
                ]),
                HelpSection(heading: "Autocompletar", paragraphs: [
                    "Escribe el principio de una palabra y pulsa **Esc** (o **⌥Esc**). Órbita propone palabras del propio archivo y funciones habituales del lenguaje (PHP, JavaScript, CSS, HTML, SQL…)."
                ]),
                HelpSection(heading: "Bases de datos SQLite", paragraphs: [
                    "Los archivos .sqlite, .sqlite3 y .db se abren en un explorador: lista de tablas a la izquierda, consulta SQL arriba (**⌘↩** para ejecutarla) y resultados debajo. Ojo: los cambios se aplican directamente sobre el archivo."
                ], bullets: [
                    "Al elegir una tabla, sus datos se pueden **editar**: doble clic en una celda, escribe y pulsa Enter. Escribe **NULL** para guardar un valor nulo. Los BLOB no se editan.",
                    "**Añadir fila** crea una fila con los valores por defecto y **Eliminar** borra las seleccionadas (pide confirmación).",
                    "**Estructura** muestra las columnas con su tipo, la clave primaria, los índices y la sentencia CREATE.",
                    "**Exportar CSV** guarda la tabla completa, o el resultado de la consulta, en un archivo CSV.",
                    "Los resultados de una consulta escrita a mano son de solo lectura."
                ]),
                HelpSection(heading: "Subir al servidor (FTP / SFTP)", paragraphs: [
                    "En **Archivo › Configurar despliegue…** indica el servidor, el usuario, la contraseña (se guarda en el Llavero) y la carpeta remota que corresponde a la raíz del proyecto. Después, **⌃⌘U** sube el archivo actual (lo guarda antes si hace falta) y en el árbol tienes **Subir al servidor** en el menú contextual. Cada proyecto tiene su propia configuración."
                ], bullets: [
                    "FTP y FTPS funcionan con el curl de macOS.",
                    "Para SFTP hace falta el curl de Homebrew: `brew install curl`."
                ]),
                HelpSection(heading: "Abrir desde fuera", paragraphs: [
                    "Arrastra archivos o carpetas a la ventana o al icono del Dock. Con **Abrir con › Órbita** del Finder también funciona. Y si instalas el comando desde **Órbita › Instalar el comando «orbita»…**, puedes escribir `orbita .` en la Terminal para abrir la carpeta actual."
                ]),
                HelpSection(heading: "Minimapa y ruta del archivo", paragraphs: [
                    "A la derecha del editor tienes una miniatura del archivo: haz clic o arrastra para desplazarte. Encima del editor, la ruta del archivo: cada carpeta es un menú para saltar a otros archivos. Los dos se pueden ocultar desde el menú **Visualización**."
                ])
            ]
        case .shortcuts:
            return [
                HelpSection(heading: nil, paragraphs: [
                    "Con el teclado español, algunos atajos que usan símbolos (**⌘/**, **⌘[**, **⌘]**) requieren pulsar Mayúsculas u Opción para obtener el símbolo. Siempre puedes usarlos desde la barra de menús."
                ])
            ]
        case .settings:
            return [
                HelpSection(heading: nil, paragraphs: [
                    "Abre los ajustes con **⌘,** o desde **Órbita › Ajustes**. Los cambios se aplican al momento en todas las pestañas."
                ]),
                HelpSection(heading: "General", paragraphs: [], bullets: [
                    "Idioma de la interfaz: español, inglés o el mismo que el sistema (se aplica al reiniciar Órbita).",
                    "Reabrir la última carpeta y restaurar las pestañas al iniciar.",
                    "Recargar los archivos modificados fuera de Órbita.",
                    "Mostrar archivos ocultos en el árbol.",
                    "Gestionar la lista de carpetas recientes y volver a ver la bienvenida."
                ]),
                HelpSection(heading: "Editor", paragraphs: [], bullets: [
                    "Fuente y tamaño del texto (cualquier fuente monoespaciada instalada).",
                    "Ancho de tabulación y si los archivos nuevos se sangran con tabuladores.",
                    "Ajuste de líneas, números de línea, resaltado de la línea actual y cierre automático de paréntesis."
                ]),
                HelpSection(heading: "Apariencia", paragraphs: [
                    "Elige entre claro, oscuro o automático (sigue al sistema), y el tema de colores del editor: Órbita (automático), Monokai, Solarized claro, Solarized oscuro o Nocturno."
                ]),
                HelpSection(heading: "Integraciones", paragraphs: [
                    "Muestra qué herramientas externas encuentra Órbita (git, PHP, Node.js, Prettier, curl con SFTP) y cómo instalar las que faltan. Desde aquí también se instala el comando `orbita`."
                ])
            ]
        case .languages:
            return [
                HelpSection(heading: nil, paragraphs: [
                    "Órbita reconoce el lenguaje por la extensión del archivo. Los archivos de más de 400.000 caracteres se muestran sin resaltado para que el editor siga siendo fluido."
                ], bullets: [
                    "**PHP**: .php, .phtml, .inc",
                    "**JavaScript / TypeScript**: .js, .mjs, .cjs, .jsx, .ts, .tsx",
                    "**HTML / XML**: .html, .htm, .xml, .svg, .plist, .vue",
                    "**CSS / SCSS**: .css, .scss, .sass, .less",
                    "**JSON**: .json, .webmanifest",
                    "**Swift**: .swift — **Kotlin**: .kt, .kts, .gradle",
                    "**Python**: .py — **Shell**: .sh, .bash, .zsh, Makefile, Dockerfile",
                    "**SQL**: .sql — **Markdown**: .md",
                    "**YAML**: .yml, .yaml — **Configuración**: .env, .ini, .conf, .toml, .htaccess"
                ])
            ]
        case .troubleshooting:
            return [
                HelpSection(heading: "No veo un archivo nuevo en el árbol", paragraphs: [
                    "Pulsa **⇧⌘R** o el botón de actualizar de la cabecera. Si empieza por punto, activa **Mostrar archivos ocultos** en Ajustes."
                ]),
                HelpSection(heading: "Un archivo se abre como «binario»", paragraphs: [
                    "Órbita no edita archivos con bytes nulos (imágenes, ejecutables) ni archivos de más de 20 MB. Puedes abrirlos con su app predeterminada desde el botón que aparece. Las bases de datos SQLite sí se abren, en el explorador de tablas."
                ]),
                HelpSection(heading: "La terminal, git, PHP o Prettier no funcionan", paragraphs: [
                    "Órbita usa el PATH de tu shell de inicio de sesión. Comprueba en **Ajustes › Integraciones** qué herramientas detecta; si acabas de instalar alguna, pulsa **Volver a comprobar** (o reinicia Órbita)."
                ]),
                HelpSection(heading: "Los caracteres se ven raros", paragraphs: [
                    "Si un archivo no es UTF-8, Órbita lo intenta abrir como Windows-1252. La codificación detectada aparece en la barra de estado."
                ]),
                HelpSection(heading: "Un atajo no funciona", paragraphs: [
                    "Comprueba que el cursor está en el editor (haz clic en el texto). Con teclado español, algunos símbolos necesitan Mayúsculas u Opción. Todos los comandos están también en la barra de menús."
                ]),
                HelpSection(heading: "Volver a la configuración inicial", paragraphs: [
                    "En **Ajustes › Editor** tienes **Restablecer** para los valores del editor, y en **Ajustes › General** puedes volver a ver la bienvenida."
                ])
            ]
        }
    }

    /// Texto plano de todo el tema, para el buscador de la ayuda.
    var searchableText: String {
        var parts = [title, summary]
        for section in sections {
            if let heading = section.heading { parts.append(heading) }
            parts.append(contentsOf: section.paragraphs)
            parts.append(contentsOf: section.bullets)
        }
        if self == .shortcuts {
            for group in ShortcutCatalog.groups {
                parts.append(contentsOf: group.items.map { "\($0.title) \($0.keys)" })
            }
        }
        return parts.joined(separator: " ").replacingOccurrences(of: "**", with: "").lowercased()
    }
}

/// Estado de la ventana de ayuda (tema seleccionado), compartido con los menús.
@MainActor
@Observable
final class HelpCenter {
    static let shared = HelpCenter()
    var selectedTopic: HelpTopic? = .gettingStarted
    var searchText = ""
}
