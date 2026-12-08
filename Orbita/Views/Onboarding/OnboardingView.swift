import SwiftUI
import AppKit

/// Bienvenida que aparece la primera vez que se abre Órbita (y desde Ayuda › Bienvenida).
struct OnboardingView: View {
    let workspace: Workspace
    @Bindable var settings: AppSettings
    @State private var page = 0

    private let pageCount = 4

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                if page < pageCount - 1 {
                    Button("Saltar") { finish(openFolder: false) }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(height: 22)
            .padding(.horizontal, 20)
            .padding(.top, 14)

            Group {
                switch page {
                case 0: heroPage
                case 1: essentialsPage
                case 2: editingPage
                default: personalizePage
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 44)
            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                    removal: .move(edge: .leading).combined(with: .opacity)))
            .id(page)

            footer
        }
        .frame(width: 640, height: 540)
        .interactiveDismissDisabled()
    }

    // MARK: - Páginas

    private var heroPage: some View {
        VStack(spacing: 18) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 112, height: 112)
                .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
            VStack(spacing: 6) {
                Text("Te damos la bienvenida a Órbita")
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
                Text("Un editor de código nativo para macOS: ligero, rápido y hecho para trabajar con carpetas de proyecto.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 460)
            }
            VStack(alignment: .leading, spacing: 12) {
                FeatureRow(icon: "bolt", title: String(localized: "Rápido de verdad"), detail: String(localized: "Nativo para Apple Silicon. Sin navegador ni Electron por debajo."))
                FeatureRow(icon: "paintbrush.pointed", title: String(localized: "Resaltado para tus lenguajes"), detail: String(localized: "PHP, JavaScript, HTML, CSS, Swift, Kotlin, Python, SQL y más."))
                FeatureRow(icon: "circle.lefthalf.filled", title: String(localized: "Claro u oscuro"), detail: String(localized: "Se adapta al sistema o al modo que prefieras."))
            }
            .padding(.top, 6)
        }
    }

    private var essentialsPage: some View {
        VStack(alignment: .leading, spacing: 22) {
            PageHeader(icon: "folder", title: String(localized: "Lo esencial"), subtitle: String(localized: "Órbita trabaja con carpetas. Ábrela una vez y tendrás todo el proyecto a mano."))
            VStack(alignment: .leading, spacing: 16) {
                FeatureRow(icon: "folder.badge.plus", title: String(localized: "Abre una carpeta"), detail: String(localized: "Con ⌘O. El árbol de archivos aparece en la barra lateral."), keys: "⌘O")
                FeatureRow(icon: "magnifyingglass", title: String(localized: "Salta a cualquier archivo"), detail: String(localized: "Escribe parte del nombre: «wsp» encuentra «Workspace.swift»."), keys: "⌘P")
                FeatureRow(icon: "doc.text.magnifyingglass", title: String(localized: "Busca en todo el proyecto"), detail: String(localized: "Resultados al momento, agrupados por archivo y con la línea exacta."), keys: "⇧⌘F")
                FeatureRow(icon: "rectangle.stack", title: String(localized: "Pestañas que se recuerdan"), detail: String(localized: "Al volver a abrir, todo sigue donde lo dejaste."), keys: "⌃Tab")
                FeatureRow(icon: "hand.point.up.left", title: String(localized: "Clic derecho en el árbol"), detail: String(localized: "Para crear, renombrar o mover archivos a la papelera."))
            }
        }
    }

    private var editingPage: some View {
        VStack(alignment: .leading, spacing: 22) {
            PageHeader(icon: "keyboard", title: String(localized: "Escribe más rápido"), subtitle: String(localized: "Atajos del menú Editor que te ahorran tiempo cada día."))
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 10) {
                ForEach(ShortcutCatalog.groups.first { $0.icon == "pencil" }?.items ?? []) { item in
                    GridRow {
                        Image(systemName: item.icon)
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 22)
                        Text(item.title)
                        KeyCapView(keys: item.keys)
                            .gridColumnAlignment(.trailing)
                    }
                }
            }
            Text("Además: sangría automática, cierre de paréntesis y la línea actual resaltada. Todo se puede ajustar en Ajustes (⌘,).")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private var personalizePage: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(icon: "slider.horizontal.3", title: String(localized: "Hazlo tuyo"), subtitle: String(localized: "Elige lo básico ahora. Podrás cambiarlo cuando quieras en Ajustes (⌘,)."))

            VStack(alignment: .leading, spacing: 8) {
                Text("Apariencia").font(.headline)
                Picker("Apariencia", selection: $settings.appearance) {
                    ForEach(AppSettings.Appearance.allCases) { appearance in
                        Label(appearance.title, systemImage: appearance.symbol).tag(appearance)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Tamaño del texto").font(.headline)
                HStack {
                    Image(systemName: "textformat.size.smaller")
                    Slider(value: $settings.fontSize, in: AppSettings.fontSizeRange, step: 1)
                    Image(systemName: "textformat.size.larger")
                    Text("\(Int(settings.fontSize)) pt")
                        .monospacedDigit()
                        .frame(width: 44, alignment: .trailing)
                }
                .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Sangría por defecto").font(.headline)
                Picker("Sangría", selection: $settings.indentWithTabs) {
                    Text("Espacios").tag(false)
                    Text("Tabuladores").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            Toggle("Ajustar líneas largas a la ventana", isOn: $settings.wrapsLines)

            Text("if (orbita.listo) {\n    empezar()\n}")
                .font(Font(settings.editorOptions.makeFont() as CTFont))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color(nsColor: .textBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(Color.primary.opacity(0.1))
                )
        }
    }

    // MARK: - Pie

    private var footer: some View {
        HStack {
            HStack(spacing: 7) {
                ForEach(0..<pageCount, id: \.self) { index in
                    Circle()
                        .fill(index == page ? Color.accentColor : Color.primary.opacity(0.2))
                        .frame(width: 7, height: 7)
                        .onTapGesture { go(to: index) }
                }
            }

            Spacer()

            if page > 0 {
                Button("Atrás") { go(to: page - 1) }
                    .keyboardShortcut(.leftArrow, modifiers: [])
            }

            if page < pageCount - 1 {
                Button("Siguiente") { go(to: page + 1) }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            } else {
                if workspace.rootURL == nil {
                    Button("Empezar") { finish(openFolder: false) }
                    Button("Abrir una carpeta…") { finish(openFolder: true) }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                } else {
                    Button("Empezar") { finish(openFolder: false) }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .controlSize(.large)
        .padding(.horizontal, 24)
        .padding(.vertical, 18)
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.6))
        .overlay(alignment: .top) { Divider() }
    }

    private func go(to newPage: Int) {
        withAnimation(.easeInOut(duration: 0.25)) {
            page = min(max(newPage, 0), pageCount - 1)
        }
    }

    private func finish(openFolder: Bool) {
        settings.finishOnboarding()
        if openFolder {
            // Esperar a que se cierre la hoja antes de mostrar el panel.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                workspace.openFolderPanel()
            }
        }
    }
}

// MARK: - Piezas

private struct PageHeader: View {
    let icon: String
    let title: String
    let subtitle: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 24))
                .foregroundStyle(Color.accentColor)
                .frame(width: 46, height: 46)
                .background(
                    RoundedRectangle(cornerRadius: 11)
                        .fill(Color.accentColor.opacity(0.12))
                )
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 24, weight: .semibold, design: .rounded))
                Text(subtitle)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct FeatureRow: View {
    let icon: String
    let title: String
    let detail: String
    var keys: String? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 17))
                .foregroundStyle(Color.accentColor)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .fontWeight(.semibold)
                Text(detail)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if let keys {
                KeyCapView(keys: keys)
            }
        }
    }
}
