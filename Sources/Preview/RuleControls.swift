import Columns
import SwiftUI

struct RuleControls: View {
    @ObservedObject var model: Preferences
    @State private var draft: WindowRule?
    @State private var failed = false
    @State private var removing: WindowRule?

    private var rules: [WindowRule] { model.config.rules ?? [] }

    var body: some View {
        SettingsGroup("Ventana en foco") {
            HStack {
                Text(model.name.isEmpty ? "Sin ventana activa" : model.name).lineLimit(1)
                Spacer()
                Button("Crear regla…") {
                    draft = WindowRule(bundle: model.ruleBundle)
                    failed = false
                }.disabled(model.ruleBundle.isEmpty || draft != nil)
            }
            Text(model.diagnosis).fixedSize(horizontal: false, vertical: true)
            if !model.managed {
                Text("Este escritorio está en flotante. Las reglas se aplican al activar tiling.")
                    .foregroundStyle(.secondary)
            }
        }
        if let rule = draft {
            editor(rule)
        }
        if failed {
            Text("No se pudo guardar. Revisa las reglas actuales y los permisos de configuración.")
                .foregroundStyle(.red)
        }
        SettingsGroup("Reglas guardadas") {
            if rules.isEmpty { Text("Sin reglas personalizadas").foregroundStyle(.secondary) }
            ForEach(rules) { rule in
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(rule.bundle).font(.headline).lineLimit(1).truncationMode(.middle)
                        Text(rule.label + " · " + (rule.mode == .floating ? "Flotante" : "Columnas")
                            + (rule.width.map { " · \($0) %" } ?? ""))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Editar") { draft = rule; failed = false }
                    Button { removing = rule } label: { Image(systemName: "trash") }
                        .accessibilityLabel("Eliminar regla")
                }.disabled(draft != nil)
                Divider()
            }
            Text("Las excepciones manuales tienen prioridad. Después se usa el texto de título más largo que coincida y luego el tipo de ventana. Las ventanas modales o fijas siguen flotando.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .onChange(of: rules) { old, new in
            guard let id = draft?.id, let original = old.first(where: { $0.id == id }),
                  new.first(where: { $0.id == id }) != original else { return }
            draft = nil
            failed = true
        }
        .alert("¿Eliminar esta regla?", isPresented: Binding(get: { removing != nil },
                set: { if !$0 { removing = nil } }), presenting: removing) { rule in
            Button("Eliminar", role: .destructive) { save(rules.filter { $0.id != rule.id }) }
            Button("Cancelar", role: .cancel) {}
        } message: { rule in Text(rule.bundle + " · " + rule.label) }
    }

    private func editor(_ rule: WindowRule) -> some View {
        let binding = Binding(get: { draft ?? rule }, set: { draft = $0 })
        var candidate = rule
        candidate.text = rule.scope == .title ? rule.text.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        if rule.mode == .floating { candidate.width = nil }
        let duplicate = rules.contains { $0.id != rule.id && $0.sameTarget(as: candidate) }
        return SettingsGroup(rule.bundle) {
            Picker("Aplicar a", selection: binding.scope) {
                Text("Ventanas normales").tag(WindowRule.Scope.standard)
                Text("Diálogos y paneles").tag(WindowRule.Scope.dialog)
                if rule.bundle == WindowRules.ardia {
                    Text("Passkey de Bitwarden").tag(WindowRule.Scope.passkey)
                }
                Text("El título contiene…").tag(WindowRule.Scope.title)
            }
            if rule.scope == .title {
                TextField("Texto del título", text: binding.text)
                Text("Este texto se guardará en la configuración local.").font(.caption)
            }
            Picker("Modo", selection: binding.mode) {
                Text("Flotante").tag(LayoutMode.floating)
                Text("Columnas").tag(LayoutMode.tiling)
            }.pickerStyle(.segmented)
            if rule.mode == .tiling {
                Toggle("Ancho inicial de columnas nuevas", isOn: Binding(
                    get: { rule.width != nil }, set: { draft?.width = $0 ? 50 : nil }))
                if let width = rule.width {
                    Stepper("\(width) %", value: Binding(get: { width }, set: { draft?.width = $0 }), in: 5...95)
                }
            }
            if duplicate { Text("Ya existe esta regla. Puedes editarla en la lista.").foregroundStyle(.orange) }
            HStack {
                Spacer()
                Button("Cancelar") { draft = nil; failed = false }
                Button("Guardar") {
                    var next = rules
                    if let index = next.firstIndex(where: { $0.id == rule.id }) { next[index] = candidate }
                    else { next.append(candidate) }
                    save(next)
                }.buttonStyle(.borderedProminent).disabled(!candidate.valid || duplicate)
            }
        }
    }

    private func save(_ next: [WindowRule]) {
        let editing = draft
        draft = nil
        failed = model.saveRules?(rules, next) != true
        if failed { draft = editing }
    }
}
