import Foundation
import Observation

// MARK: - Atajos de teclado

struct ShortcutItem: Identifiable, Hashable {
    let keys: String
    let title: String
    let icon: String
    var id: String { title }

    /// El título se escribe en inglés y se traduce con el catálogo de textos.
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
        ShortcutGroup(title: "Files and Folders", icon: "folder", items: [
            ShortcutItem(keys: "⌘O", title: "Open Folder", icon: "folder"),
            ShortcutItem(keys: "⇧⌘O", title: "Open File", icon: "doc"),
            ShortcutItem(keys: "⌘P", title: "Quick Open", icon: "magnifyingglass"),
            ShortcutItem(keys: "⌘N", title: "New File", icon: "doc.badge.plus"),
            ShortcutItem(keys: "⌘S", title: "Save", icon: "square.and.arrow.down"),
            ShortcutItem(keys: "⌥⌘S", title: "Save All", icon: "square.and.arrow.down.on.square"),
            ShortcutItem(keys: "⌘W", title: "Close Tab", icon: "xmark.square"),
            ShortcutItem(keys: "⌃Tab", title: "Next Tab", icon: "arrow.right.square"),
            ShortcutItem(keys: "⌃⇧Tab", title: "Previous Tab", icon: "arrow.left.square"),
            ShortcutItem(keys: "⇧⌘R", title: "Refresh File Tree", icon: "arrow.clockwise")
        ]),
        ShortcutGroup(title: "Search", icon: "magnifyingglass", items: [
            ShortcutItem(keys: "⌘F", title: "Find in File", icon: "text.magnifyingglass"),
            ShortcutItem(keys: "⌥⌘F", title: "Find and Replace", icon: "arrow.left.arrow.right"),
            ShortcutItem(keys: "⌘G", title: "Next Match", icon: "chevron.down"),
            ShortcutItem(keys: "⇧⌘G", title: "Previous Match", icon: "chevron.up"),
            ShortcutItem(keys: "⌘E", title: "Use Selection for Find", icon: "text.cursor"),
            ShortcutItem(keys: "⇧⌘F", title: "Search the Whole Project", icon: "doc.text.magnifyingglass")
        ]),
        ShortcutGroup(title: "Editing", icon: "pencil", items: [
            ShortcutItem(keys: "⌘/", title: "Comment or Uncomment", icon: "text.bubble"),
            ShortcutItem(keys: "⌘]", title: "Increase Indent", icon: "increase.indent"),
            ShortcutItem(keys: "⌘[", title: "Decrease Indent", icon: "decrease.indent"),
            ShortcutItem(keys: "⇧⌘D", title: "Duplicate Line", icon: "plus.square.on.square"),
            ShortcutItem(keys: "⌥⌘↑", title: "Move Line Up", icon: "arrow.up"),
            ShortcutItem(keys: "⌥⌘↓", title: "Move Line Down", icon: "arrow.down"),
            ShortcutItem(keys: "⌘L", title: "Go to Line", icon: "arrow.right.to.line"),
            ShortcutItem(keys: "⌘Z / ⇧⌘Z", title: "Undo / Redo", icon: "arrow.uturn.backward"),
            ShortcutItem(keys: "Esc / ⌥Esc", title: "Complete Word", icon: "text.append"),
            ShortcutItem(keys: "⌥⇧F", title: "Format Document", icon: "wand.and.stars")
        ]),
        ShortcutGroup(title: "Multiple Cursors and Folding", icon: "character.cursor.ibeam", items: [
            ShortcutItem(keys: "⌘D", title: "Select the Next Occurrence", icon: "plus.rectangle.on.rectangle"),
            ShortcutItem(keys: "⇧⌘L", title: "Select All Occurrences", icon: "text.cursor"),
            ShortcutItem(keys: "⌃⇧↑ / ⌃⇧↓", title: "Add Cursor Above or Below", icon: "arrow.up.and.down"),
            ShortcutItem(keys: "⌥⌘clic", title: "Add or Remove a Cursor", icon: "cursorarrow.click"),
            ShortcutItem(keys: "⌥ arrastrar", title: "Column Selection", icon: "rectangle.dashed"),
            ShortcutItem(keys: "Esc", title: "Back to a Single Cursor", icon: "escape"),
            ShortcutItem(keys: "⌥⌘← / ⌥⌘→", title: "Fold or Unfold Block", icon: "chevron.right.square"),
            ShortcutItem(keys: "⌥⇧⌘← / ⌥⇧⌘→", title: "Fold or Unfold All", icon: "rectangle.compress.vertical")
        ]),
        ShortcutGroup(title: "Tools", icon: "hammer", items: [
            ShortcutItem(keys: "⇧⌘P", title: "Command Palette", icon: "command"),
            ShortcutItem(keys: "⌃`", title: "Show or Hide Terminal", icon: "terminal"),
            ShortcutItem(keys: "⇧⌘V", title: "Show or Hide Preview", icon: "eye"),
            ShortcutItem(keys: "⌘\\", title: "Split Editor", icon: "rectangle.split.2x1"),
            ShortcutItem(keys: "⌃⌘U", title: "Upload File to Server", icon: "icloud.and.arrow.up")
        ]),
        ShortcutGroup(title: "View", icon: "eye", items: [
            ShortcutItem(keys: "⌘+", title: "Bigger Text", icon: "textformat.size.larger"),
            ShortcutItem(keys: "⌘-", title: "Smaller Text", icon: "textformat.size.smaller"),
            ShortcutItem(keys: "⌘0", title: "Default Text Size", icon: "textformat.size"),
            ShortcutItem(keys: "⌥Z", title: "Wrap Lines", icon: "text.alignleft"),
            ShortcutItem(keys: "⌘,", title: "Settings", icon: "gearshape"),
            ShortcutItem(keys: "⌘?", title: "Help", icon: "questionmark.circle")
        ])
    ]

    /// Los imprescindibles, para la pantalla de inicio.
    static let essentials: [ShortcutItem] = [
        ShortcutItem(keys: "⌘O", title: "Open Folder", icon: "folder"),
        ShortcutItem(keys: "⌘P", title: "Quick Open", icon: "magnifyingglass"),
        ShortcutItem(keys: "⇧⌘F", title: "Search in Project", icon: "doc.text.magnifyingglass"),
        ShortcutItem(keys: "⇧⌘P", title: "Command Palette", icon: "command"),
        ShortcutItem(keys: "⌘,", title: "Settings", icon: "gearshape"),
        ShortcutItem(keys: "⌘?", title: "Help", icon: "questionmark.circle")
    ]
}

// MARK: - Temas de ayuda

struct HelpSection: Identifiable {
    let heading: String?
    let paragraphs: [String]
    var bullets: [String] = []
    var id: String { (heading ?? "") + (paragraphs.first ?? "") }

    /// Los textos se escriben en inglés y se traducen con el catálogo de textos.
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
        case .gettingStarted: return tr("Getting Started")
        case .files: return tr("Files and Folders")
        case .editing: return tr("Editing Code")
        case .search: return tr("Find and Replace")
        case .tools: return tr("Tools")
        case .shortcuts: return tr("Keyboard Shortcuts")
        case .settings: return tr("Settings")
        case .languages: return tr("Supported Languages")
        case .troubleshooting: return tr("Troubleshooting")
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
        case .gettingStarted: return tr("What Órbita is and how to start working on a project.")
        case .files: return tr("Open folders, browse the tree and manage files.")
        case .editing: return tr("Tabs, indentation, comments and other typing aids.")
        case .search: return tr("Search in a file or across the whole project.")
        case .tools: return tr("Terminal, git, preview, SQLite, deployment, formatting and more.")
        case .shortcuts: return tr("Every key combination in Órbita.")
        case .settings: return tr("Customize the editor, appearance and behavior.")
        case .languages: return tr("Languages with syntax highlighting and their extensions.")
        case .troubleshooting: return tr("What to do if something doesn’t work as expected.")
        }
    }

    var sections: [HelpSection] {
        switch self {
        case .gettingStarted:
            return [
                HelpSection(heading: nil, paragraphs: [
                    "Órbita is a lightweight, fast, native code editor for macOS, built for working with project folders: PHP, JavaScript, HTML and CSS websites, scripts, Swift or Kotlin apps and configuration files."
                ]),
                HelpSection(heading: "Opening a Project", paragraphs: [
                    "Press **⌘O** or the **Open Folder** button and choose your project’s root folder. It appears in the sidebar with all its files."
                ], bullets: [
                    "Click a file to open it in a tab.",
                    "With **⌘P** you can open any file by typing part of its name.",
                    "Recent folders appear on the start screen and in **File › Open Recent**."
                ]),
                HelpSection(heading: "Save", paragraphs: [
                    "A dot on a tab means it has unsaved changes. Save with **⌘S**, or every tab at once with **⌥⌘S**. If you close a tab or the app with pending changes, Órbita asks first."
                ]),
                HelpSection(heading: "When You Reopen", paragraphs: [
                    "Órbita remembers the last folder and the tabs you had open. You can turn this off in **Settings › General**."
                ])
            ]
        case .files:
            return [
                HelpSection(heading: "The Sidebar", paragraphs: [
                    "Shows the tree of the open folder. Folders load when you expand them, so even large projects open instantly."
                ], bullets: [
                    "**.git**, **node_modules**, **.DS_Store** and other tool folders are hidden automatically.",
                    "Hidden files (the ones starting with a dot) can be shown in **Settings › General**. **.htaccess**, **.env** and **.gitignore** are always shown."
                ]),
                HelpSection(heading: "Create, Rename and Delete", paragraphs: [
                    "Right-click any item in the tree:"
                ], bullets: [
                    "**New File** and **New Folder** are created next to the item (or inside it, if it’s a folder). There are also buttons in the header to create them at the root.",
                    "**Rename** updates any open tabs for that file or folder.",
                    "**Move to Trash** asks for confirmation and can be recovered from the Finder."
                ]),
                HelpSection(heading: "Changes Made Outside Órbita", paragraphs: [
                    "If you change an open file from another program (for example with git), Órbita reloads it when you return to the app, as long as that tab has no unsaved changes.",
                    "New files created outside appear in the tree when you press **⇧⌘R** or the refresh button."
                ])
            ]
        case .editing:
            return [
                HelpSection(heading: "Editor Tabs", paragraphs: [
                    "Each open file has its own tab, with its own undo history, selection and scroll position. Switch tabs with **⌃Tab** and **⌃⇧Tab**, or right-click one to close the others."
                ]),
                HelpSection(heading: "Typing Aids", paragraphs: [], bullets: [
                    "**Auto-indent**: pressing Return keeps the line’s indentation, and adds a level after **{**, **[** or **(**.",
                    "**Bracket closing**: typing **(**, **[** or **{** adds the closing one. With text selected, it wraps it.",
                    "**Tab** inserts the file’s indentation: Órbita detects whether it uses tabs or spaces.",
                    "The cursor’s line is highlighted and its number stands out."
                ]),
                HelpSection(heading: "Editor Menu", paragraphs: [], bullets: [
                    "**⌘/** comments or uncomments the selected lines using each language’s syntax.",
                    "**⌘]** and **⌘[** increase or decrease indentation.",
                    "**⇧⌘D** duplicates the line and **⌥⌘↑ / ⌥⌘↓** move it.",
                    "**⌘L** jumps to a line number.",
                    "**⌥Z** turns wrapping of long lines on or off."
                ]),
                HelpSection(heading: "Multiple Cursors", paragraphs: [
                    "Type in several places at once. Everything you type, delete or paste is applied at every cursor, and undone in one go with **⌘Z**."
                ], bullets: [
                    "**⌘D** selects the word at the cursor and, each time you press it, adds the next occurrence.",
                    "**⇧⌘L** selects every occurrence in the file.",
                    "**⌥⌘-click** adds a cursor where you click (or removes it if there was one).",
                    "**⌃⇧↑** and **⌃⇧↓** add a cursor on the line above or below.",
                    "Dragging with **⌥** makes a column selection, and each row becomes a cursor.",
                    "**Esc** or a normal click goes back to a single cursor."
                ]),
                HelpSection(heading: "Code Folding", paragraphs: [
                    "Next to the line numbers, an arrow appears on lines that open a block (**{**, **[** or **(**). Click it to fold the block; you’ll see **⋯** in its place, and clicking that unfolds it. It also unfolds on its own if the cursor moves into the block."
                ], bullets: [
                    "**⌥⌘←** folds the block at the cursor and **⌥⌘→** unfolds it.",
                    "**⌥⇧⌘←** folds every block in the file and **⌥⇧⌘→** unfolds them all."
                ]),
                HelpSection(heading: "Split Editor", paragraphs: [
                    "`⌘\\` (or **View › Split Editor**) opens a second pane on the right. You can see two parts of the same file at once, or pick another open file from the menu in the pane’s header. Both panes share the text and undo, and Editor menu commands act on the pane with the cursor."
                ]),
                HelpSection(heading: "Comparing Files", paragraphs: [
                    "In **Editor › Compare** you can see the differences between the current file and the version saved on disk, the one in the last git commit, or another file. In the tree, the context menu offers **Compare with** the open file, or **Mark for Comparison** and then pick the second file."
                ], bullets: [
                    "The **Compare** window shows both versions side by side: additions in green, removals in red and modified lines in orange, with the exact part that changed highlighted.",
                    "The arrows jump from one change to the next, and **Changes Only** hides what’s unchanged (keeping three lines of context)."
                ]),
                HelpSection(heading: "Emmet and Snippets", paragraphs: [
                    "Write an abbreviation and press **Tab** to expand it."
                ], bullets: [
                    "In HTML (and the HTML parts of PHP files), **ul>li.item*3** becomes a list and **!** creates a full page.",
                    "In CSS, **m10-20** becomes **margin: 10px 20px;** and **df** becomes **display: flex;**.",
                    "Your own snippets (**Project tools › Save selected snippet…**) expand when you type their name and press **Tab**. In them, **$1** and **$2** are places to jump to with **Tab**, **${1:text}** is a place with default text and **$0** is where the cursor ends.",
                    "There are ready-made shortcuts for PHP, JavaScript, TypeScript, Swift and Python, such as **fore**, **fn** and **cl**."
                ]),
                HelpSection(heading: "Pinned and Closed Tabs", paragraphs: [], bullets: [
                    "Right-click a tab and choose **Pin Tab** to keep it first, small and without a close button.",
                    "Drag tabs to put them in the order you want.",
                    "**⇧⌘T** reopens the last tab you closed."
                ]),
                HelpSection(heading: "Language and Encoding", paragraphs: [
                    "The status bar shows the line and column, indentation, encoding and language. Click the language to change the highlighting manually. Órbita keeps the original encoding when saving (UTF-8 or Windows-1252)."
                ])
            ]
        case .search:
            return [
                HelpSection(heading: "In the Current File", paragraphs: [
                    "**⌘F** opens the macOS find bar above the editor, and **⌥⌘F** the find and replace bar. Use **⌘G** and **⇧⌘G** to jump between matches."
                ]),
                HelpSection(heading: "Across the Whole Project", paragraphs: [
                    "**⇧⌘F** opens the **Search** tab in the sidebar. If you have text selected, it’s used as the search."
                ], bullets: [
                    "It searches as you type, from two characters on.",
                    "Turn on **Aa** to match case, and **✱** to use regular expressions.",
                    "Click a result to open the file at that line.",
                    "Binary files and files over 2 MB are skipped. At most 5,000 results are shown."
                ]),
                HelpSection(heading: "Replace in Project", paragraphs: [
                    "Click the arrow to the left of the search field to show **Replace with**, then **Replace All**. Órbita asks for confirmation, skips open files with unsaved changes and keeps each file’s encoding. In regular expression mode you can use **$1**, **$2**… In open files you can undo it with **⌘Z**."
                ]),
                HelpSection(heading: "Go to Symbol", paragraphs: [
                    "**⌘T** finds any function, class, constant or table in the whole project by name and takes you to its line. Those names also show up when you autocomplete with **Esc**."
                ]),
                HelpSection(heading: "Replace Preview", paragraphs: [
                    "With the replace field open, each result shows how the line will look: what is removed in red and what is added in green. Untick a file to leave it out of the replacement."
                ]),
                HelpSection(heading: "Quick Open", paragraphs: [
                    "**⌘P** finds files by name. You don’t have to type it all: “wsp” finds “Workspace.swift”. Move with the arrow keys and open with Return."
                ])
            ]
        case .tools:
            return [
                HelpSection(heading: "Command Palette", paragraphs: [
                    "**⇧⌘P** opens a list of every action in Órbita. Type part of the name (“term”, “theme”, “format”…) and press Return. You can also use it to change the theme or language."
                ]),
                HelpSection(heading: "Commit and Push", paragraphs: [
                    "**File › Commit…** lists the changed files. Choose which ones to include, write a message and press **Commit** or **Commit and Push**."
                ]),
                HelpSection(heading: "Upload Changed Files", paragraphs: [
                    "**File › Upload Changed Files…** (Pro) uploads every file changed since the last commit, after you review the list. Hidden folders, keys and **.env** files are never included."
                ]),
                HelpSection(heading: "Edit Files on the Server", paragraphs: [
                    "**File › Open Remote File…** (Pro) browses the server set up in Deployment Settings. A file opened there is uploaded again each time you save it."
                ]),
                HelpSection(heading: "Recovery and Feedback", paragraphs: [
                    "If Órbita closes unexpectedly, the next time you open it offers to recover the documents that had unsaved changes.",
                    "**Help › Send Feedback…** opens an email with your Órbita and macOS versions already filled in."
                ]),
                HelpSection(heading: "Built-in Terminal", paragraphs: [
                    "**⌃`** shows or hides a terminal at the bottom, already in the project folder. The session stays alive even when hidden. It uses your usual shell and PATH (Homebrew, nvm…)."
                ]),
                HelpSection(heading: "Git", paragraphs: [
                    "If the folder is a repository, the status bar shows the branch and the number of changed files. In the tree you’ll see a letter next to each changed file and a dot on the folders that contain them. The editor gutter shows green bars (new lines), blue bars (modified lines) and a red triangle (deleted lines)."
                ], bullets: [
                    "**M** modified · **A** added · **U** new, untracked · **D** deleted · **R** renamed · **!** conflicted"
                ]),
                HelpSection(heading: "Preview", paragraphs: [
                    "**⇧⌘V** opens a preview of the current file on the right. HTML files load directly; PHP files are served with PHP’s built-in server (`php -S`), so you need PHP installed. It reloads every time you save."
                ], bullets: [
                    "**Markdown** files are shown formatted (headings, lists, tables, code, images…) and update as you type, without saving.",
                    "**Images** show in the preview too. And when you open one in a tab, you get a viewer with zoom, actual size and a checkerboard background for transparency."
                ]),
                HelpSection(heading: "Checking Syntax on Save", paragraphs: [
                    "When saving, Órbita checks the syntax of PHP (`php -l`), JavaScript (`node --check`) and JSON. If there’s an error, a red dot appears in the gutter and the message in the status bar; click it to go to the line. You can turn this off in Settings › Editor."
                ]),
                HelpSection(heading: "Format Document", paragraphs: [
                    "**⌥⇧F** formats the file. JSON is formatted without installing anything, keeping the key order. HTML, CSS, JavaScript, TypeScript, Markdown and YAML need Prettier (`npm install -g prettier`). You can undo it with **⌘Z**."
                ]),
                HelpSection(heading: "Autocomplete", paragraphs: [
                    "Type the start of a word and press **Esc** (or **⌥Esc**). Órbita suggests words from the file itself and common functions of the language (PHP, JavaScript, CSS, HTML, SQL…)."
                ]),
                HelpSection(heading: "SQLite Databases", paragraphs: [
                    ".sqlite, .sqlite3 and .db files open in a browser: the list of tables on the left, an SQL query at the top (**⌘↩** to run it) and the results below. Careful: changes are applied directly to the file."
                ], bullets: [
                    "When you pick a table, its data can be **edited**: double-click a cell, type and press Return. Type **NULL** to store a null value. BLOBs can’t be edited.",
                    "**Add Row** creates a row with the default values and **Delete** removes the selected ones (it asks for confirmation).",
                    "**Structure** shows the columns with their type, the primary key, the indexes and the CREATE statement.",
                    "**Export CSV** saves the whole table, or the query result, to a CSV file.",
                    "Results of a hand-written query are read-only."
                ]),
                HelpSection(heading: "Uploading to a Server (FTP / SFTP)", paragraphs: [
                    "In **File › Deployment Settings…** enter the server, the user, the password (stored in the Keychain) and the remote folder that matches the project root. Then **⌃⌘U** uploads the current file (saving it first if needed), and the tree’s context menu has **Upload to Server**. Each project has its own settings."
                ], bullets: [
                    "FTP and FTPS work with the macOS curl.",
                    "SFTP needs Homebrew’s curl: `brew install curl`."
                ]),
                HelpSection(heading: "Opening from Outside", paragraphs: [
                    "Drag files or folders onto the window or the Dock icon. **Open With › Órbita** in the Finder works too. And if you install the command from **Órbita › Install the “orbita” Command…**, you can type `orbita .` in Terminal to open the current folder."
                ]),
                HelpSection(heading: "Minimap and File Path", paragraphs: [
                    "To the right of the editor there’s a thumbnail of the file: click or drag to scroll. Above the editor is the file path: each folder is a menu to jump to other files. Both can be hidden from the **View** menu."
                ])
            ]
        case .shortcuts:
            return [
                HelpSection(heading: nil, paragraphs: [
                    "On some keyboard layouts, shortcuts that use symbols (**⌘/**, **⌘[**, **⌘]**) need Shift or Option to type the symbol. You can always use them from the menu bar."
                ])
            ]
        case .settings:
            return [
                HelpSection(heading: nil, paragraphs: [
                    "Open settings with **⌘,** or from **Órbita › Settings**. Changes apply right away to every tab."
                ]),
                HelpSection(heading: "General", paragraphs: [], bullets: [
                    "Interface language: choose one or follow the system (applied when Órbita restarts).",
                    "Reopen the last folder and restore tabs at launch.",
                    "Reload files changed outside Órbita.",
                    "Show hidden files in the tree.",
                    "Manage the list of recent folders and see the welcome again."
                ]),
                HelpSection(heading: "Editor", paragraphs: [], bullets: [
                    "Text font and size (any installed monospaced font).",
                    "Tab width, and whether new files are indented with tabs.",
                    "Line wrapping, line numbers, current line highlighting and automatic bracket closing."
                ]),
                HelpSection(heading: "Appearance", paragraphs: [
                    "Choose light, dark or automatic (follows the system), and the editor’s color theme: Órbita (automatic), Monokai, Solarized Light, Solarized Dark or Nocturne."
                ]),
                HelpSection(heading: "Integrations", paragraphs: [
                    "Shows which external tools Órbita finds (git, PHP, Node.js, Prettier, curl with SFTP) and how to install the missing ones. The `orbita` command is also installed from here."
                ])
            ]
        case .languages:
            return [
                HelpSection(heading: nil, paragraphs: [
                    "Órbita recognizes the language from the file extension. Files over 400,000 characters are shown without highlighting so the editor stays smooth."
                ], bullets: [
                    "**PHP**: .php, .phtml, .inc",
                    "**JavaScript / TypeScript**: .js, .mjs, .cjs, .jsx, .ts, .tsx",
                    "**HTML / XML**: .html, .htm, .xml, .svg, .plist, .vue",
                    "**CSS / SCSS**: .css, .scss, .sass, .less",
                    "**JSON**: .json, .webmanifest",
                    "**Swift**: .swift — **Kotlin**: .kt, .kts, .gradle",
                    "**Python**: .py — **Shell**: .sh, .bash, .zsh, Makefile, Dockerfile",
                    "**SQL**: .sql — **Markdown**: .md",
                    "**YAML**: .yml, .yaml — **Configuration**: .env, .ini, .conf, .toml, .htaccess"
                ])
            ]
        case .troubleshooting:
            return [
                HelpSection(heading: "I Can’t See a New File in the Tree", paragraphs: [
                    "Press **⇧⌘R** or the refresh button in the header. If its name starts with a dot, turn on **Show hidden files** in Settings."
                ]),
                HelpSection(heading: "A File Opens as “Binary”", paragraphs: [
                    "Órbita doesn’t edit files containing null bytes (images, executables) or files over 20 MB. You can open them in their default app with the button that appears. SQLite databases do open, in the table browser."
                ]),
                HelpSection(heading: "The Terminal, git, PHP or Prettier Don’t Work", paragraphs: [
                    "Órbita uses the PATH from your login shell. Check in **Settings › Integrations** which tools it detects; if you’ve just installed one, click **Check Again** (or restart Órbita)."
                ]),
                HelpSection(heading: "Characters Look Wrong", paragraphs: [
                    "If a file isn’t UTF-8, Órbita tries to open it as Windows-1252. The detected encoding appears in the status bar."
                ]),
                HelpSection(heading: "A Shortcut Doesn’t Work", paragraphs: [
                    "Make sure the cursor is in the editor (click the text). On some keyboard layouts, certain symbols need Shift or Option. Every command is also in the menu bar."
                ]),
                HelpSection(heading: "Going Back to the Initial Settings", paragraphs: [
                    "In **Settings › Editor** there’s **Reset** for the editor values, and in **Settings › General** you can see the welcome again."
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
