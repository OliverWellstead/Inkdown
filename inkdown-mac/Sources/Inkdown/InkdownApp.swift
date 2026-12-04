import AppKit
import InkdownCore
import SwiftUI

@main
struct InkdownApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var workspace = Workspace()
    @StateObject private var codeWorkspace = CodeWorkspace()
    @AppStorage(AppAppearance.storageKey) private var appearanceModeRaw = AppAppearance.system.rawValue
    @AppStorage(InkTextSize.storageKey) private var textSizeRaw = InkTextSize.standard.rawValue

    private var appearance: AppAppearance {
        AppAppearance(rawValue: appearanceModeRaw) ?? .system
    }

    private var textScale: CGFloat {
        (InkTextSize(rawValue: textSizeRaw) ?? .standard).scale
    }

    var body: some Scene {
        WindowGroup(AppInfo.name) {
            ContentView(workspace: workspace)
                .preferredColorScheme(appearance.colorScheme)
                .environment(\.inkTextScale, textScale)
                // Do not give the content a new identity for display changes:
                // that tears down sheets, search, and tab state. The workspace
                // republishes its display preferences, and observing views
                // repaint in place with the new palette and prose metrics.
                .frame(minWidth: 980, minHeight: 650)
        }
        .defaultSize(width: 1420, height: 900)
        .windowResizability(.contentMinSize)
        .windowToolbarStyle(.unified)
        .commands {
            InkdownCommands(
                workspace: workspace,
                codeWorkspace: codeWorkspace,
                codeRunner: codeWorkspace.runner
            )
        }

        Settings {
            SettingsView(workspace: workspace)
                .preferredColorScheme(appearance.colorScheme)
                .environment(\.inkTextScale, textScale)
        }

        Window(Text(CodeWorkspace.windowTitle), id: CodeWorkspace.windowID) {
            CodeWorkspaceView(workspace: codeWorkspace, runner: codeWorkspace.runner)
                .preferredColorScheme(appearance.colorScheme)
                .environment(\.inkTextScale, textScale)
        }
        .defaultSize(width: 1280, height: 840)
        .windowToolbarStyle(.unified)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        AppAppearance.applyStored()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

struct InkdownCommands: Commands {
    @ObservedObject var workspace: Workspace
    @ObservedObject var codeWorkspace: CodeWorkspace
    @ObservedObject var codeRunner: CodeRunner
    @Environment(\.openWindow) private var openWindow
    @AppStorage(InkTextSize.storageKey) private var textSizeRaw = InkTextSize.standard.rawValue

    private var textSize: InkTextSize {
        InkTextSize(rawValue: textSizeRaw) ?? .standard
    }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Note") {
                workspace.createNote()
            }
            .keyboardShortcut("n", modifiers: .command)

            Button("New Tab") {
                workspace.newTab()
            }
            .keyboardShortcut("t", modifiers: .command)

            if !workspace.templateNames.isEmpty {
                Menu("New from Template") {
                    ForEach(workspace.templateNames, id: \.self) { name in
                        Button(name) {
                            workspace.createNote(fromTemplateNamed: name)
                        }
                    }
                }
            }

            Button("Save as Template…") {
                workspace.beginSavingTemplate()
            }
            .disabled(workspace.activeDocument == nil)

            Divider()

            Button("Close Tab") {
                // ⌘W belongs to the key window. In Settings it must close the
                // settings window, not a document tab behind it.
                if NSApp.keyWindow?.identifier?.rawValue == "com_apple_SwiftUI_Settings_window" {
                    NSApp.keyWindow?.performClose(nil)
                } else {
                    workspace.closeActiveTab()
                }
            }
            .keyboardShortcut("w", modifiers: .command)
            .disabled(workspace.activeDocument == nil)

            Button("Reopen Closed Tab") {
                workspace.reopenLastClosedTab()
            }
            .keyboardShortcut("t", modifiers: [.command, .shift])
            .disabled(!workspace.canReopenClosedTab)

            Divider()

            Button("Duplicate Note") {
                if let id = workspace.activeDocument?.id {
                    workspace.duplicateNote(id: id)
                }
            }
            .keyboardShortcut("d", modifiers: [.command, .shift])
            .disabled(workspace.activeDocument == nil)

            Divider()

            Button("Import Notes…") {
                DocumentActions.importFiles(into: workspace)
            }
            .keyboardShortcut("o", modifiers: [.command, .shift])
        }

        CommandGroup(replacing: .saveItem) {
            Button("Save Now") {
                workspace.saveNow()
            }
            .keyboardShortcut("s", modifiers: .command)

            Menu("Page Size") {
                ForEach(CanvasPageSize.allCases, id: \.self) { size in
                    Button {
                        workspace.setPageSize(size)
                    } label: {
                        if (workspace.activeDocument?.resolvedPageSize ?? .a4) == size {
                            Label(size.displayName, systemImage: "checkmark")
                        } else {
                            Text(size.displayName)
                        }
                    }
                }
            }
            .disabled(workspace.activeDocument == nil)

            Menu("Export") {
                Button("Markdown…") {
                    DocumentActions.exportMarkdown(workspace.activeDocument, notesFolder: workspace.folderURL)
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                Button("HTML…") {
                    DocumentActions.exportHTML(workspace.activeDocument, notesFolder: workspace.folderURL)
                }
                Button("PDF…") {
                    DocumentActions.exportPDF(workspace.activeDocument, notesFolder: workspace.folderURL)
                }
            }
            .disabled(workspace.activeDocument == nil)

            Divider()

            Button("Show Trash…") {
                workspace.presentTrash()
            }
            .keyboardShortcut("t", modifiers: [.command, .option])

            Button("Version History…") {
                NotificationCenter.default.post(name: .inkdownShowVersionHistory, object: nil)
            }
            .disabled(workspace.activeDocument == nil)

            Button("Restore Latest Backup…") {
                workspace.requestLatestBackupRestore()
            }
            .disabled(workspace.activeDocument == nil)

            Button("Clean Up Images…") {
                workspace.requestImageCleanup()
            }

            Divider()

            Button("Reveal Notes Folder") {
                workspace.revealNotesFolder()
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])
        }

        CommandGroup(after: .pasteboard) {
            Button("Find…") {
                performTextFinder(.showFindInterface)
            }
            .keyboardShortcut("f", modifiers: .command)
            .disabled(!workspace.isEditingProse)

            Button("Find and Replace…") {
                performTextFinder(.showReplaceInterface)
            }
            .keyboardShortcut("f", modifiers: [.command, .option])
            .disabled(!workspace.isEditingProse)

            Button("Search All Notes…") {
                NotificationCenter.default.post(name: .inkdownShowGlobalSearch, object: nil)
            }
            .keyboardShortcut("f", modifiers: [.command, .shift])
            .disabled(workspace.notes.isEmpty)
        }

        CommandGroup(after: .sidebar) {
            Button("Graph View") {
                NotificationCenter.default.post(name: .inkdownShowNoteGraph, object: nil)
            }
            .keyboardShortcut("g", modifiers: .command)

            Divider()

            Button("Zoom Page In") {
                NotificationCenter.default.post(name: .inkdownZoomPageIn, object: nil)
            }
            .keyboardShortcut("+", modifiers: .command)
            .disabled(workspace.activeDocument == nil)

            Button("Zoom Page Out") {
                NotificationCenter.default.post(name: .inkdownZoomPageOut, object: nil)
            }
            .keyboardShortcut("-", modifiers: .command)
            .disabled(workspace.activeDocument == nil)

            Button("Actual Size") {
                NotificationCenter.default.post(name: .inkdownZoomPageReset, object: nil)
            }
            .keyboardShortcut("0", modifiers: .command)
            .disabled(workspace.activeDocument == nil)
        }

        CommandGroup(after: .newItem) {
            Button("Insert Graph") {
                workspace.addGraphBelowContent()
            }
            .keyboardShortcut("g", modifiers: [.command, .option])
            .disabled(workspace.activeDocument == nil)
        }

        CommandMenu("Accessibility") {
            Menu("Interface Text Size") {
                ForEach(InkTextSize.allCases) { size in
                    Button {
                        textSizeRaw = size.rawValue
                    } label: {
                        if size == textSize {
                            Label(size.label, systemImage: "checkmark")
                        } else {
                            Text(size.label)
                        }
                    }
                }
            }

            Button("Larger Text") {
                if let larger = textSize.nextLarger { textSizeRaw = larger.rawValue }
            }
            .keyboardShortcut("=", modifiers: [.command, .option])
            .disabled(textSize.nextLarger == nil)

            Button("Smaller Text") {
                if let smaller = textSize.nextSmaller { textSizeRaw = smaller.rawValue }
            }
            .keyboardShortcut("-", modifiers: [.command, .option])
            .disabled(textSize.nextSmaller == nil)

            Divider()

            Menu("Reading Aid (Dyslexia)") {
                ForEach(ReadingAid.allCases) { aid in
                    Button {
                        workspace.setReadingAid(aid)
                    } label: {
                        if aid == workspace.readingAid {
                            Label(aid.label, systemImage: "checkmark")
                        } else {
                            Text(aid.label)
                        }
                    }
                }
            }

            Menu("Colour Vision") {
                ForEach(ColorVisionMode.allCases) { mode in
                    Button {
                        workspace.setColorVision(mode)
                    } label: {
                        if mode == workspace.colorVision {
                            Label(mode.label, systemImage: "checkmark")
                        } else {
                            Text(mode.label)
                        }
                    }
                }
            }

            Divider()

            Button("Open macOS Accessibility Settings…") {
                AccessibilitySupport.openSystemAccessibilitySettings()
            }
        }

        CommandMenu("Object") {
            Button("Select Next Object") {
                workspace.cycleCanvasSelection()
            }
            .disabled(workspace.activeDocument == nil)

            Button("Select Previous Object") {
                workspace.cycleCanvasSelection(forward: false)
            }
            .disabled(workspace.activeDocument == nil)

            Divider()

            Button("Move Left") { workspace.nudgeSelection(dx: -1, dy: 0) }
                .keyboardShortcut(.leftArrow, modifiers: [.option])
                .disabled(workspace.selectedItemID == nil)
            Button("Move Right") { workspace.nudgeSelection(dx: 1, dy: 0) }
                .keyboardShortcut(.rightArrow, modifiers: [.option])
                .disabled(workspace.selectedItemID == nil)
            Button("Move Up") { workspace.nudgeSelection(dx: 0, dy: -1) }
                .keyboardShortcut(.upArrow, modifiers: [.option])
                .disabled(workspace.selectedItemID == nil)
            Button("Move Down") { workspace.nudgeSelection(dx: 0, dy: 1) }
                .keyboardShortcut(.downArrow, modifiers: [.option])
                .disabled(workspace.selectedItemID == nil)

            Divider()

            Button("Make Wider") { workspace.resizeSelection(dx: 8, dy: 0) }
                .keyboardShortcut(.rightArrow, modifiers: [.option, .shift])
                .disabled(workspace.selectedItemID == nil)
            Button("Make Narrower") { workspace.resizeSelection(dx: -8, dy: 0) }
                .keyboardShortcut(.leftArrow, modifiers: [.option, .shift])
                .disabled(workspace.selectedItemID == nil)
            Button("Make Taller") { workspace.resizeSelection(dx: 0, dy: 8) }
                .keyboardShortcut(.downArrow, modifiers: [.option, .shift])
                .disabled(workspace.selectedItemID == nil)
            Button("Make Shorter") { workspace.resizeSelection(dx: 0, dy: -8) }
                .keyboardShortcut(.upArrow, modifiers: [.option, .shift])
                .disabled(workspace.selectedItemID == nil)

            Divider()

            Button("Lock or Unlock") { workspace.toggleLockSelection() }
                .disabled(workspace.selectedItemID == nil)
            Button("Bring Forward") { workspace.bringSelectionForward() }
                .disabled(workspace.selectedItemID == nil)
            Button("Send Backward") { workspace.sendSelectionBackward() }
                .disabled(workspace.selectedItemID == nil)
            Button("Group") { workspace.groupSelection() }
                .keyboardShortcut("g", modifiers: [.command, .option, .shift])
                .disabled(workspace.selectedItemIDs.count < 2)
            Button("Ungroup") { workspace.ungroupSelection() }
                .keyboardShortcut("g", modifiers: [.command, .option, .shift])
                .disabled(workspace.selectedItemIDs.isEmpty)
            Button("Delete Object") { workspace.deleteSelectedItem() }
                .keyboardShortcut(.delete, modifiers: [.command])
                .disabled(workspace.selectedItemID == nil)
        }

        CommandMenu("Math") {
            Button("Math Tools…") {
                NotificationCenter.default.post(name: .inkdownShowMathTools, object: nil)
            }

            Divider()

            Button("Inline Math") {
                MathTyping.insertInlineMath()
            }
            .keyboardShortcut("m", modifiers: [.command, .shift])
            .disabled(!workspace.isEditingProse)

            Button("Display Math") {
                MathTyping.insertDisplayMath()
            }
            .keyboardShortcut("m", modifiers: [.control, .command])
            .disabled(!workspace.isEditingProse)

            Divider()

            ForEach(MathSnippetCategory.allCases) { category in
                Menu(category.title) {
                    ForEach(MathSnippetCatalog.snippets(in: category)) { snippet in
                        Button(snippet.title) {
                            MathTyping.insert(snippet)
                        }
                        .disabled(!workspace.isEditingProse)
                    }
                }
            }
        }

        CommandMenu("Code") {
            Button("Open Code Workspace") {
                openWindow(id: CodeWorkspace.windowID)
            }
            .keyboardShortcut("c", modifiers: [.command, .option])

            Button("Open Project Folder…") {
                if let url = CodeWorkspace.chooseProjectFolder() {
                    codeWorkspace.openProject(at: url)
                    openWindow(id: CodeWorkspace.windowID)
                }
            }
            .keyboardShortcut("o", modifiers: [.command, .option])

            Divider()

            Button("New File…") {
                codeWorkspace.promptForNewFile()
            }
            .disabled(codeWorkspace.projectURL == nil)

            Button("New Folder…") {
                codeWorkspace.promptForNewFolder()
            }
            .disabled(codeWorkspace.projectURL == nil)

            Divider()

            Button("Save File") {
                codeWorkspace.saveActive()
            }
            .disabled(!(codeWorkspace.activeFile?.isDirty ?? false))

            Button("Revert to Saved") {
                codeWorkspace.revertActive()
            }
            .disabled(codeWorkspace.activeFile == nil)

            Divider()

            Button("Run File") {
                codeWorkspace.runActive()
            }
            .disabled(!codeWorkspace.canRunActiveFile)

            Button("Stop") {
                codeRunner.stop()
            }
            .disabled(!codeRunner.isRunning)

            Button("Show or Hide Output") {
                codeWorkspace.isShowingOutput.toggle()
            }
            .disabled(codeWorkspace.activeFile == nil)

            Divider()

            Button("Refresh Project") {
                codeWorkspace.refreshTree()
            }
            .disabled(codeWorkspace.projectURL == nil)

            Button("Reveal Project in Finder") {
                codeWorkspace.revealProject()
            }
            .disabled(codeWorkspace.projectURL == nil)

            Button("Close Project") {
                codeWorkspace.closeProject()
            }
            .disabled(codeWorkspace.projectURL == nil)
        }

        CommandGroup(replacing: .undoRedo) {
            Button("Undo") {
                performUndo()
            }
            .keyboardShortcut("z", modifiers: .command)

            Button("Redo") {
                performRedo()
            }
            .keyboardShortcut("z", modifiers: [.command, .shift])
        }
    }

    @MainActor
    private func performTextFinder(_ action: NSTextFinder.Action) {
        guard let textView = NSApp.keyWindow?.firstResponder as? NSTextView else { return }
        let sender = NSMenuItem()
        sender.tag = action.rawValue
        textView.performTextFinderAction(sender)
    }

    @MainActor
    private func performUndo() {
        if let textView = NSApp.keyWindow?.firstResponder as? NSTextView,
           textView.isEditable,
           textView.undoManager?.canUndo == true {
            textView.undoManager?.undo()
        } else {
            workspace.undo()
        }
    }

    @MainActor
    private func performRedo() {
        if let textView = NSApp.keyWindow?.firstResponder as? NSTextView,
           textView.isEditable,
           textView.undoManager?.canRedo == true {
            textView.undoManager?.redo()
        } else {
            workspace.redo()
        }
    }
}
