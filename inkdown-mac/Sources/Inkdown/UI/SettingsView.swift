import AppKit
import InkdownCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var workspace: Workspace
    @AppStorage(AppAppearance.storageKey) private var appearanceModeRaw = AppAppearance.system.rawValue
    @AppStorage("inkdown.writing.spell-checking") private var spellChecking = true
    @AppStorage("inkdown.writing.grammar-checking") private var grammarChecking = false
    @AppStorage("inkdown.writing.automatic-correction") private var automaticCorrection = false
    @AppStorage("inkdown.writing.smart-quotes") private var smartQuotes = false
    @AppStorage(RemoteImagePreferences.key) private var loadRemoteImages = false
    @AppStorage(InkTextSize.storageKey) private var textSizeRaw = InkTextSize.standard.rawValue
    @State private var shortcutRevision = 0
    @State private var shortcutError: String?
    @State private var folderChangeNotice: String?

    private var appearance: AppAppearance {
        AppAppearance(rawValue: appearanceModeRaw) ?? .system
    }

    private var readingAidBinding: Binding<ReadingAid> {
        Binding(
            get: { workspace.readingAid },
            set: { workspace.setReadingAid($0) }
        )
    }

    private var colorVisionBinding: Binding<ColorVisionMode> {
        Binding(
            get: { workspace.colorVision },
            set: { workspace.setColorVision($0) }
        )
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: Theme.brandGradient,
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                        Image(systemName: "pencil.and.scribble")
                            .inkFont(21, weight: .medium)
                            .foregroundStyle(.white)
                    }
                    .frame(width: 48, height: 48)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(AppInfo.name)
                            .inkFont(16, weight: .semibold)
                        Text(AppInfo.tagline)
                            .inkFont(11)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }

            Section("Notes") {
                LabeledContent("Folder") {
                    Text(workspace.repositoryPath)
                        .inkFont(10.5, design: .monospaced)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                HStack {
                    Button("Reveal in Finder") {
                        workspace.revealNotesFolder()
                    }
                    Button("Change Folder…") {
                        chooseNotesFolder()
                    }
                    Spacer()
                    Label("Saves automatically", systemImage: "checkmark.circle")
                        .inkFont(10.5)
                        .foregroundStyle(.secondary)
                }

                if let folderChangeNotice {
                    Text(folderChangeNotice)
                        .inkFont(10.5)
                        .foregroundStyle(.orange)
                }

                let recent = NotesRepository.recentFolderURLs()
                    .filter { $0.standardizedFileURL != workspace.repository.folderURL.standardizedFileURL }
                if !recent.isEmpty {
                    DisclosureGroup("Recent folders") {
                        ForEach(recent, id: \.self) { url in
                            Button(url.path) {
                                workspace.switchVault(to: url)
                            }
                            .inkFont(10.5)
                        }
                    }
                }

                Text("Each note is saved as a .inkdown document in this folder. Changes are written after a short pause (about half a second) and at least every five seconds while you keep typing.")
                    .inkFont(10.5)
                    .foregroundStyle(.secondary)
            }

            Section("Appearance") {
                Picker("Theme", selection: $appearanceModeRaw) {
                    ForEach(AppAppearance.allCases) { mode in
                        Text(mode.label).tag(mode.rawValue)
                    }
                }
                .pickerStyle(.segmented)

                Text("The document uses white paper in Light Mode and black paper in Dark Mode. Green is reserved for controls, links, selection, and other accents.")
                    .inkFont(10.5)
                    .foregroundStyle(.secondary)
            }

            Section("Accessibility") {
                Picker("Interface text size", selection: $textSizeRaw) {
                    ForEach(InkTextSize.allCases) { size in
                        Text(size.label).tag(size.rawValue)
                    }
                }
                .pickerStyle(.segmented)

                Text("Scales the sidebar, tabs, toolbars, and sheets. Note text has its own zoom: use View ▸ Zoom Page In (⌘+), and the zoom is remembered.")
                    .inkFont(10.5)
                    .foregroundStyle(.secondary)

                Divider()

                Picker("Reading aid (dyslexia)", selection: readingAidBinding) {
                    ForEach(ReadingAid.allCases) { aid in
                        Text(aid.label).tag(aid)
                    }
                }
                .pickerStyle(.segmented)

                Text(workspace.readingAid.summary)
                    .inkFont(10.5)
                    .foregroundStyle(.secondary)

                Picker("Colour vision", selection: colorVisionBinding) {
                    ForEach(ColorVisionMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }

                Text(workspace.colorVision.summary)
                    .inkFont(10.5)
                    .foregroundStyle(.secondary)

                if workspace.readingAid.isEnabled || workspace.colorVision.isEnabled {
                    Button("Reset reading and colour modes") {
                        workspace.resetDisplayModes()
                    }
                }

                HStack {
                    Button("Open macOS Accessibility Settings…") {
                        AccessibilitySupport.openSystemAccessibilitySettings()
                    }
                    Spacer()
                }

                Text("The custom sidebar, tabs, and tool dock respond to Increase Contrast and Reduce Transparency in macOS Accessibility settings.")
                    .inkFont(10.5)
                    .foregroundStyle(.secondary)
            }

            Section("Writing") {
                Toggle("Check spelling as you type", isOn: $spellChecking)
                Toggle("Check grammar", isOn: $grammarChecking)
                Toggle("Correct spelling automatically", isOn: $automaticCorrection)
                Toggle("Use smart quotes", isOn: $smartQuotes)
                Text("Spell checking is on by default. Smart quotes are off so quotation marks in Markdown and LaTeX source stay straight.")
                    .inkFont(10.5)
                    .foregroundStyle(.secondary)
            }

            Section("Privacy") {
                Toggle("Load remote images in notes", isOn: $loadRemoteImages)
                Text("Off by default: remote images can reveal your IP address when a shared note is opened. Each image can still be loaded from its placeholder.")
                    .inkFont(10.5)
                    .foregroundStyle(.secondary)
            }

            Section("Canvas") {
                Toggle("Snap to grid and alignment guides", isOn: $workspace.snappingEnabled)

                LabeledContent("Grid spacing") {
                    HStack(spacing: 8) {
                        Slider(value: $workspace.gridSpacing, in: 12...48, step: 2)
                            .frame(width: 160)
                        Text("\(Int(workspace.gridSpacing)) pt")
                            .inkFont(10.5, design: .monospaced)
                            .foregroundStyle(.secondary)
                            .frame(width: 42, alignment: .trailing)
                    }
                }

                LabeledContent(
                    "Tools",
                    value: CanvasTool.allCases
                        .map { "\($0.shortcutKey.isEmpty ? "—" : $0.shortcutKey.uppercased()) \($0.label)" }
                        .joined(separator: " · ")
                )
                LabeledContent("Drawing", value: "Line · Arrow · Rectangle · Ellipse · Chart · Graph")
                LabeledContent("Text", value: "Click to edit WYSIWYG · a blank line starts a new paragraph · paste images to place floating objects · text wraps around images, charts, and graphs")

                DisclosureGroup("Tool shortcut keys") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 6)], alignment: .leading, spacing: 6) {
                        ForEach(CanvasTool.allCases) { tool in
                            HStack(spacing: 5) {
                                Text(tool.label)
                                    .inkFont(10.5)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                TextField("Key", text: Binding(
                                    get: { tool.shortcutKey },
                                    set: { newValue in
                                        let previous = tool.shortcutKey
                                        let clean = newValue
                                            .trimmingCharacters(in: .whitespacesAndNewlines)
                                            .lowercased()
                                            .first
                                            .map(String.init) ?? ""
                                        // Two tools on one key silently make one
                                        // unreachable; swap instead of allowing
                                        // an ambiguous assignment.
                                        if !clean.isEmpty,
                                           CanvasTool.reservedShortcutKeys.contains(clean) {
                                            shortcutError = "That key is used for editing and cannot be a tool shortcut."
                                            shortcutRevision += 1
                                            return
                                        }
                                        if !clean.isEmpty, clean != previous,
                                           let conflict = CanvasTool.allCases.first(where: {
                                               $0 != tool && $0.shortcutKey == clean
                                           }) {
                                            conflict.setShortcutKey(previous)
                                        }
                                        if tool.setShortcutKey(newValue) {
                                            shortcutError = nil
                                        } else {
                                            shortcutError = "That key cannot be used as a tool shortcut."
                                        }
                                        shortcutRevision += 1
                                    }
                                ))
                                .textFieldStyle(.roundedBorder)
                                .multilineTextAlignment(.center)
                                .frame(width: 34)
                            }
                        }
                    }
                    .id(shortcutRevision)
                    .padding(.vertical, 3)

                    if let shortcutError {
                        Text(shortcutError)
                            .inkFont(10.5)
                            .foregroundStyle(.orange)
                    }

                    Button("Restore default shortcuts") {
                        for tool in CanvasTool.allCases { tool.resetShortcutKey() }
                        shortcutRevision += 1
                    }
                    .controlSize(.small)
                }
            }

            Section("About") {
                LabeledContent("Version", value: AppInfo.version)
                Text("Native Swift and SwiftUI, with MarkdownEngine's TextKit 2 editor, Core Text previews, SwiftMath for LaTeX, Swift Charts for graphs, and a custom AppKit ink canvas.")
                    .inkFont(10.5)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 540, height: 620)
        .onChange(of: appearanceModeRaw) { _, _ in
            appearance.apply()
        }
        .onAppear {
            appearance.apply()
        }
    }

    private func chooseNotesFolder() {
        let panel = NSOpenPanel()
        panel.title = "Choose Notes Folder"
        panel.prompt = "Use Folder"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let target = url.standardizedFileURL
        guard target != workspace.repository.folderURL.standardizedFileURL else {
            folderChangeNotice = "That folder is already open."
            return
        }

        var migrate = false
        if NotesRepository.isFolderEmpty(target) {
            let alert = NSAlert()
            alert.messageText = "Copy Existing Notes?"
            alert.informativeText = "Inkdown can copy the current notes, images, templates, and backups into this empty folder before opening it. The original folder is left untouched."
            alert.addButton(withTitle: "Copy Notes")
            alert.addButton(withTitle: "Use Empty Folder")
            alert.addButton(withTitle: "Cancel")
            switch alert.runModal() {
            case .alertFirstButtonReturn:
                migrate = true
            case .alertSecondButtonReturn:
                migrate = false
            default:
                return
            }
        } else {
            let alert = NSAlert()
            alert.messageText = "Open a Non-Empty Folder?"
            alert.informativeText = "This folder already contains files. Inkdown will open the notes it finds there and leave the other files alone. Two folders are never merged automatically."
            alert.addButton(withTitle: "Open Folder")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }

        if migrate {
            do {
                let copied = try NotesRepository.copyLibrary(
                    from: workspace.repository.folderURL,
                    to: target
                )
                folderChangeNotice = "Copied \(copied) item\(copied == 1 ? "" : "s") into the new folder."
            } catch {
                folderChangeNotice = "Couldn’t copy the notes: \(error.localizedDescription)"
                return
            }
        }

        workspace.switchVault(to: target)
        folderChangeNotice = migrate
            ? "Notes copied and the new folder opened."
            : "Folder opened. The previous folder is unchanged."
    }
}
