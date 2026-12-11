import SwiftUI
import SwiftData
import UniformTypeIdentifiers

// MARK: - Schritt 1: JSON einfügen

struct RecipeImportView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var bundle: ImportBundle?
    @State private var errorText: String?
    @State private var showFileImporter = false
    @State private var showPreview = false

    private var isEmpty: Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Antwort des LLMs hier einfügen …", text: $text, axis: .vertical)
                        .font(.footnote.monospaced())
                        .lineLimit(8...16)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                } header: {
                    Text("JSON")
                } footer: {
                    Text("Text vor und nach dem JSON wird ignoriert. Es können mehrere Rezepte auf einmal sein.")
                }

                Section {
                    PasteButton(payloadType: String.self) { strings in
                        let pasted = strings.joined(separator: "\n")
                        DispatchQueue.main.async {
                            text = pasted
                            check()
                        }
                    }
                    .labelStyle(.titleAndIcon)

                    Button {
                        showFileImporter = true
                    } label: {
                        Label("Aus Datei laden", systemImage: "doc")
                    }

                    if !isEmpty {
                        Button(role: .destructive) {
                            text = ""
                            errorText = nil
                        } label: {
                            Label("Leeren", systemImage: "xmark.circle")
                        }
                    }
                }

                if let errorText {
                    Section {
                        Label(errorText, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                            .font(.subheadline)
                    }
                }
            }
            .navigationTitle("Rezepte importieren")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Prüfen") { check() }
                        .fontWeight(.semibold)
                        .disabled(isEmpty)
                }
            }
            .navigationDestination(isPresented: $showPreview) {
                if let bundle {
                    ImportPreviewView(bundle: bundle) { dismiss() }
                }
            }
            .fileImporter(isPresented: $showFileImporter,
                          allowedContentTypes: [.json, .plainText, .text]) { result in
                switch result {
                case .success(let url):
                    let accessing = url.startAccessingSecurityScopedResource()
                    defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                    if let data = try? Data(contentsOf: url), let content = String(data: data, encoding: .utf8) {
                        text = content
                        check()
                    } else {
                        errorText = "Die Datei konnte nicht gelesen werden."
                    }
                case .failure(let error):
                    errorText = "Die Datei konnte nicht geöffnet werden: \(error.localizedDescription)"
                }
            }
        }
    }

    private func check() {
        hideKeyboard()
        do {
            bundle = try RecipeImporter.parse(text)
            errorText = nil
            showPreview = true
        } catch {
            bundle = nil
            errorText = error.localizedDescription
        }
    }
}

// MARK: - Schritt 2: Vorschau und Zuordnung

private struct PickTarget: Identifiable {
    let key: String
    var id: String { key }
}

struct ImportPreviewView: View {
    let bundle: ImportBundle
    let onDone: () -> Void

    @Environment(\.modelContext) private var ctx
    @Query private var foods: [Food]
    @Query private var recipes: [Recipe]

    @State private var resolutions: [String: FoodResolution] = [:]
    @State private var overwriteFoods = false
    @State private var replaceRecipes = true
    @State private var pickTarget: PickTarget?

    private var foodsByKey: [String: Food] {
        var map: [String: Food] = [:]
        for food in foods {
            let key = FoodName.key(food.name)
            if map[key] == nil { map[key] = food }
        }
        return map
    }

    private var recipeKeys: Set<String> {
        Set(recipes.map { FoodName.key($0.name) })
    }

    var body: some View {
        let byKey = foodsByKey
        let relevant = bundle.relevantFoods
        let unmatched = relevant.filter { byKey[$0.key] == nil }
        let matched = relevant.filter { byKey[$0.key] != nil }
        let valid = bundle.validRecipes
        let invalid = bundle.recipes.filter { !$0.isValid }
        let duplicates = valid.filter { recipeKeys.contains(FoodName.key($0.name)) }

        List {
            recipesSection(valid, duplicates: duplicates, byKey: byKey)
            invalidSection(invalid)
            unmatchedSection(unmatched)
            matchedSection(matched, byKey: byKey)
            warningsSection
        }
        .navigationTitle("Vorschau")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Speichern") { save() }
                    .fontWeight(.semibold)
                    .disabled(valid.isEmpty && relevant.isEmpty)
            }
        }
        .sheet(item: $pickTarget) { target in
            FoodPickerView(allowCreate: false) { food in
                resolutions[target.key] = .existing(food.id)
            }
        }
    }

    // MARK: - Abschnitte

    @ViewBuilder
    private func recipesSection(_ valid: [ImportedRecipe], duplicates: [ImportedRecipe], byKey: [String: Food]) -> some View {
        if !valid.isEmpty {
            Section {
                ForEach(valid) { recipe in
                    recipeRow(recipe, byKey: byKey)
                }
                if !duplicates.isEmpty {
                    Toggle("Gleichnamige Rezepte ersetzen", isOn: $replaceRecipes)
                }
            } header: {
                Text(valid.count == 1 ? "1 Rezept" : "\(valid.count) Rezepte")
            } footer: {
                if !duplicates.isEmpty {
                    Text(replaceRecipes
                         ? "Rezepte mit gleichem Namen werden überschrieben – praktisch, wenn du ein Rezept mit dem LLM überarbeitet hast."
                         : "Gleichnamige Rezepte werden zusätzlich angelegt.")
                }
            }
        }
    }

    @ViewBuilder
    private func invalidSection(_ invalid: [ImportedRecipe]) -> some View {
        if !invalid.isEmpty {
            Section {
                ForEach(invalid) { recipe in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(recipe.name)
                            .font(.body.weight(.medium))
                        ForEach(recipe.errors, id: \.self) { error in
                            Text(error)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                Text("Wird nicht importiert")
            } footer: {
                Text("Lass das LLM diese Fehler korrigieren und importiere das Rezept dann erneut.")
            }
        }
    }

    @ViewBuilder
    private func unmatchedSection(_ unmatched: [ImportedFood]) -> some View {
        if !unmatched.isEmpty {
            Section {
                ForEach(unmatched) { imported in
                    unmatchedRow(imported)
                }
            } header: {
                Text("Neue Lebensmittel")
            } footer: {
                Text("Ist eines davon schon unter anderem Namen vorhanden (z. B. „Zwiebeln“ statt „Zwiebel“), ordne es zu – sonst rechnet die Einkaufsliste die Mengen nicht zusammen.")
            }
        }
    }

    @ViewBuilder
    private func matchedSection(_ matched: [ImportedFood], byKey: [String: Food]) -> some View {
        if !matched.isEmpty {
            let hasNutrients = matched.contains { !$0.nutrients.isEmpty }
            Section {
                DisclosureGroup("\(matched.count) schon vorhanden") {
                    ForEach(matched) { imported in
                        Text(byKey[imported.key]?.name ?? imported.name)
                            .font(.subheadline)
                    }
                }
                if hasNutrients {
                    Toggle("Nährwerte überschreiben", isOn: $overwriteFoods)
                }
            } header: {
                Text("Vorhandene Lebensmittel")
            } footer: {
                if hasNutrients {
                    Text(overwriteFoods
                         ? "Die Nährwerte aus dem Import ersetzen die gespeicherten."
                         : "Gespeicherte Nährwerte bleiben, nur fehlende werden ergänzt.")
                }
            }
        }
    }

    @ViewBuilder
    private var warningsSection: some View {
        if !bundle.warnings.isEmpty {
            Section {
                ForEach(bundle.warnings, id: \.self) { warning in
                    Label(warning, systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Hinweise")
            }
        }
    }

    // MARK: - Zeilen

    private func recipeRow(_ recipe: ImportedRecipe, byKey: [String: Food]) -> some View {
        let items = recipe.ingredients.map { ingredient in
            Nutrition.Item(name: ingredient.foodName,
                           amount: ingredient.amount,
                           unit: ingredient.unit,
                           facts: previewFacts(forKey: ingredient.foodKey, byKey: byKey))
        }
        let perServing = Nutrition.summary(of: items).scaled(by: 1 / Double(max(1, recipe.servings)))
        let isDuplicate = recipeKeys.contains(FoodName.key(recipe.name))

        return VStack(alignment: .leading, spacing: 3) {
            Text(recipe.name)
                .font(.body.weight(.medium))
            Text(recipeDetails(recipe, perServing: perServing))
                .font(.caption)
                .foregroundStyle(.secondary)
            if isDuplicate {
                Text(replaceRecipes ? "Ersetzt das vorhandene Rezept" : "Gibt es schon – wird zusätzlich angelegt")
                    .font(.caption)
                    .foregroundStyle(Theme.vacation)
            }
        }
        .padding(.vertical, 2)
    }

    private func recipeDetails(_ recipe: ImportedRecipe, perServing: NutritionSummary) -> String {
        var parts: [String] = []
        parts.append(recipe.servings == 1 ? "1 Portion" : "\(recipe.servings) Portionen")
        parts.append(recipe.ingredients.count == 1 ? "1 Zutat" : "\(recipe.ingredients.count) Zutaten")
        if let kcal = perServing.kcal {
            parts.append("ca. \(Fmt.nutrient(kcal, .kcal)) pro Portion")
        }
        return parts.joined(separator: " · ")
    }

    private func unmatchedRow(_ imported: ImportedFood) -> some View {
        let resolution = resolutions[imported.key] ?? .new
        let suggestions = FoodStore.suggestions(for: imported.name, in: foods)

        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(imported.name)
                Text(importedDetails(imported))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Menu {
                Button {
                    resolutions[imported.key] = .new
                } label: {
                    Label("Neu anlegen", systemImage: resolution == .new ? "checkmark" : "plus")
                }
                if !suggestions.isEmpty {
                    Section("Vorhandenes verwenden") {
                        ForEach(suggestions) { food in
                            Button {
                                resolutions[imported.key] = .existing(food.id)
                            } label: {
                                if resolution == .existing(food.id) {
                                    Label(food.name, systemImage: "checkmark")
                                } else {
                                    Text(food.name)
                                }
                            }
                        }
                    }
                }
                Button {
                    pickTarget = PickTarget(key: imported.key)
                } label: {
                    Label("Anderes wählen …", systemImage: "magnifyingglass")
                }
            } label: {
                Text(resolutionLabel(resolution))
                    .font(.subheadline)
                    .foregroundStyle(Theme.accent)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }

    private func resolutionLabel(_ resolution: FoodResolution) -> String {
        switch resolution {
        case .new:
            return "Neu"
        case .existing(let id):
            return "→ " + (foods.first { $0.id == id }?.name ?? "?")
        }
    }

    private func importedDetails(_ imported: ImportedFood) -> String {
        if let kcal = imported.nutrients[.kcal] {
            let basis = imported.isLiquid == true ? "100 ml" : "100 g"
            let count = imported.nutrients.values.count
            return "\(Fmt.nutrient(kcal, .kcal)) je \(basis) · \(count) Nährwerte"
        }
        return imported.nutrients.isEmpty ? "ohne Nährwerte" : "\(imported.nutrients.values.count) Nährwerte"
    }

    private func previewFacts(forKey key: String, byKey: [String: Food]) -> FoodFacts? {
        guard let imported = bundle.food(forKey: key) else { return nil }
        let resolution = resolutions[key]
        let existing: Food?
        switch resolution {
        case .existing(let id)?:
            existing = foods.first { $0.id == id }
        case .new?:
            existing = nil
        case nil:
            existing = byKey[key]
        }
        return RecipeStore.previewFacts(for: imported, resolution: resolution, existing: existing, overwrite: overwriteFoods)
    }

    private func save() {
        RecipeStore.importBundle(bundle,
                                 resolutions: resolutions,
                                 overwriteFoods: overwriteFoods,
                                 replaceRecipes: replaceRecipes,
                                 in: ctx)
        hapticSuccess()
        onDone()
    }
}
