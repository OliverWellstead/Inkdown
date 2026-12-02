import AppKit
import InkdownCore
import SwiftUI

/// A small production surface for the symbolic calculus, solver, unit, and
/// equation-reference APIs that previously existed only in the test target.
struct MathToolsView: View {
    @ObservedObject var workspace: Workspace
    @Environment(\.dismiss) private var dismiss

    private enum Tool: String, CaseIterable, Identifiable {
        case calculus = "Calculus"
        case solve = "Solve"
        case units = "Units"
        case references = "References"
        var id: String { rawValue }
    }

    @State private var tool: Tool = .calculus
    @State private var expression = "sin(x)"
    @State private var variable = "x"
    @State private var result = ""
    @State private var equations = "2x + 3y = 8\nx - y = -1"
    @State private var rootsExpression = "(x - 0.37)^2"
    @State private var rootLower = "-2"
    @State private var rootUpper = "2"
    @State private var unitInput = "5 km"
    @State private var unitTarget = "m"

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Math Tools", systemImage: "function")
                    .font(.headline)
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            Picker("Tool", selection: $tool) {
                ForEach(Tool.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Group {
                switch tool {
                case .calculus:
                    calculusPanel
                case .solve:
                    solvePanel
                case .units:
                    unitsPanel
                case .references:
                    referencesPanel
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            if !result.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Result")
                        .inkFont(10.5, weight: .semibold)
                        .foregroundStyle(.secondary)
                    HStack {
                        Text(result)
                            .inkFont(12, design: .monospaced)
                            .textSelection(.enabled)
                            .lineLimit(4)
                        Spacer()
                        Button("Copy") { copy(result) }
                            .controlSize(.small)
                    }
                }
                .padding(10)
                .background(Theme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(16)
        .frame(width: 640, height: 520)
    }

    private var calculusPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Simplify, differentiate, or integrate an expression. The derivative rules are explicit: unsupported functions report an error rather than returning zero.")
                .inkFont(10.5)
                .foregroundStyle(.secondary)
            LabeledContent("Expression") {
                TextField("sin(x) + x^2", text: $expression)
                    .textFieldStyle(.roundedBorder)
                    .inkFont(12, design: .monospaced)
            }
            LabeledContent("Variable") {
                TextField("x", text: $variable)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 80)
            }
            HStack {
                Button("Simplify") { run { try SymbolicMath.simplify(expression) } }
                Button("Differentiate") {
                    run { try SymbolicMath.differentiate(expression, withRespectTo: variable) }
                }
                Button("Integrate") {
                    run { try SymbolicMath.integrate(expression, withRespectTo: variable) }
                }
            }
        }
    }

    private var solvePanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Solve a linear system (one equation per line) or scan an interval for roots.")
                .inkFont(10.5)
                .foregroundStyle(.secondary)
            TextEditor(text: $equations)
                .inkFont(12, design: .monospaced)
                .frame(height: 92)
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(.quaternary))
                .accessibilityLabel("Linear system equations")
            Button("Solve System") {
                guard let values = LinearSystemSolver.solve(
                    equations.components(separatedBy: .newlines)
                        .map { $0.trimmingCharacters(in: .whitespaces) }
                        .filter { !$0.isEmpty }
                ) else {
                    result = "No unique linear solution."
                    return
                }
                result = values.keys.sorted()
                    .map { "\($0) = \(format(values[$0] ?? 0))" }
                    .joined(separator: "   ")
            }

            Divider()

            HStack {
                TextField("f(x)", text: $rootsExpression)
                    .textFieldStyle(.roundedBorder)
                    .inkFont(12, design: .monospaced)
                    .accessibilityLabel("Function for root finding")
                TextField("from", text: $rootLower)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 58)
                    .accessibilityLabel("Interval start")
                TextField("to", text: $rootUpper)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 58)
                    .accessibilityLabel("Interval end")
                Button("Find Roots") {
                    guard let lower = Double(rootLower),
                          let upper = Double(rootUpper),
                          lower < upper else {
                        result = "Enter a numeric interval with from < to."
                        return
                    }
                    let roots = NumericalSolver.roots(of: rootsExpression, in: lower...upper)
                    result = roots.isEmpty
                        ? "No roots found in [\(lower), \(upper)]."
                        : roots.map { "x = \(format($0))" }.joined(separator: ", ")
                }
            }
        }
    }

    private var unitsPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Convert a value with a simple or compound unit, such as 5 km or 60 km/h.")
                .inkFont(10.5)
                .foregroundStyle(.secondary)
            HStack {
                TextField("5 km", text: $unitInput)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Value to convert")
                Text("to")
                TextField("m", text: $unitTarget)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 100)
                    .accessibilityLabel("Target unit")
                Button("Convert") {
                    guard let value = UnitCatalog.parse(unitInput) else {
                        result = "Couldn’t parse that value and unit."
                        return
                    }
                    guard let converted = value.converted(to: unitTarget) else {
                        result = "Those units measure different dimensions."
                        return
                    }
                    result = "\(format(converted.value)) \(converted.unit)"
                }
            }
            Text("Units: \(UnitCatalog.units.keys.sorted().joined(separator: ", "))")
                .inkFont(10)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
    }

    private var referencesPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Display equations labelled with \\label{…} or \\tag{…}. Insert a reference at the caret, or copy it.")
                .inkFont(10.5)
                .foregroundStyle(.secondary)
            let references = workspace.mathReferences
            if references.isEmpty {
                ContentUnavailableView(
                    "No Equation Labels",
                    systemImage: "number",
                    description: Text("Add \\label{energy} inside a $$ … $$ block.")
                )
            } else {
                List(references) { reference in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(reference.noteTitle) · \\(reference.label)")
                                .inkFont(12, weight: .semibold)
                            Text(reference.latex)
                                .inkFont(10.5, design: .monospaced)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        Spacer()
                        Button("Copy \\ref") {
                            copy("\\ref{\(reference.label)}")
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
    }

    private func run(_ operation: () throws -> String) {
        do {
            result = try operation()
        } catch {
            result = error.localizedDescription
        }
    }

    private func format(_ value: Double) -> String {
        if abs(value) < 1e-10 { return "0" }
        return String(format: "%.6g", value)
    }

    private func copy(_ value: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
    }
}
