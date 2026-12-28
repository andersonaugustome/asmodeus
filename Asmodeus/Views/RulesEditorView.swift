import SharedModels
import SwiftUI

struct RulesEditorView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 12) {
            if let settings = model.status?.settings {
                SettingsBar(settings: settings)
            }
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(model.rules) { rule in
                        RuleCard(rule: rule)
                    }
                }
            }
        }
    }
}

struct SettingsBar: View {
    @EnvironmentObject private var model: AppModel
    @State var settings: AgentSettings

    var body: some View {
        GlassCard {
            HStack {
                Picker("Modo", selection: $settings.operatingMode) {
                    Text("Dry-Run").tag(OperatingMode.dryRun)
                    Text("Ativo").tag(OperatingMode.active)
                }
                .pickerStyle(.segmented)
                .frame(width: 240)
                Stepper("Ban padrão \(settings.defaultTempBanSeconds)s", value: $settings.defaultTempBanSeconds, in: 60...86_400, step: 60)
                Spacer()
                Button("Salvar modo e limites globais") {
                    Task { await model.saveSettings(settings) }
                }
            }
        }
    }
}

struct RuleCard: View {
    @EnvironmentObject private var model: AppModel
    @State var rule: DetectionRule

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Toggle(rule.name, isOn: $rule.enabled)
                    Spacer()
                    Text(rule.category.rawValue)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Picker("Ação", selection: $rule.action) {
                        ForEach(EnforcementAction.allCases, id: \.self) { action in
                            Text(action.rawValue).tag(action)
                        }
                    }
                    Picker("Severidade", selection: $rule.severity) {
                        ForEach(Severity.allCases, id: \.self) { severity in
                            Text(severity.rawValue).tag(severity)
                        }
                    }
                    Toggle("Usar ação da assinatura", isOn: $rule.useSignatureAction)
                }
                HStack {
                    optionalInt("req/s", value: $rule.limits.requestsPerSecond)
                    optionalInt("req/min", value: $rule.limits.requestsPerMinute)
                    optionalInt("janela s", value: $rule.limits.windowSeconds)
                    optionalInt("limiar", value: $rule.limits.statusThreshold)
                    optionalInt("ban s", value: $rule.limits.banSeconds)
                    Spacer()
                    Button("Aplicar") {
                        Task { await model.saveRule(rule) }
                    }
                }
            }
        }
    }

    private func optionalInt(_ title: String, value: Binding<Int?>) -> some View {
        HStack {
            Text(title).font(.caption)
            TextField(title, value: value, format: .number)
                .frame(width: 64)
                .font(.system(.body, design: .monospaced))
        }
    }
}
