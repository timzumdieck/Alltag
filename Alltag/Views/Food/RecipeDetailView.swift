import SwiftUI
import SwiftData

struct RecipeDetailView: View {
    let recipeID: UUID

    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Query private var recipes: [Recipe]
    @Query private var foods: [Food]

    /// Gewählte Portionen für die Zutatenliste (nil = wie im Rezept)
    @State private var portions: Int?
    @State private var showEditor = false
    @State private var confirmDelete = false
    @State private var editingFood: Food?

    var body: some View {
        if let recipe = recipes.first(where: { $0.id == recipeID }) {
            content(recipe)
        } else {
            EmptyStateView(symbol: "fork.knife", title: "Rezept nicht gefunden", message: nil)
        }
    }

    private func content(_ recipe: Recipe) -> some View {
        let foodMap = Nutrition.foodMap(foods)
        let perServing = Nutrition.perServing(recipe, foods: foodMap)
        let shownPortions = portions ?? recipe.servings

        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header(recipe)

                NutritionCard(summary: perServing, title: "Pro Portion")

                ingredientsCard(recipe, foods: foodMap, portions: shownPortions)

                if !recipe.steps.isEmpty {
                    stepsCard(recipe.steps)
                }

                if !recipe.notes.isEmpty {
                    card {
                        CardTitle(text: "Notiz", symbol: "note.text")
                        Text(recipe.notes)
                            .font(.subheadline)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 40)
        }
        .navigationTitle(recipe.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        showEditor = true
                    } label: {
                        Label("Bearbeiten", systemImage: "pencil")
                    }
                    ShareLink(item: RecipeExporter.json(for: recipe, foods: foodMap)) {
                        Label("Als JSON teilen", systemImage: "square.and.arrow.up")
                    }
                    Button(role: .destructive) {
                        confirmDelete = true
                    } label: {
                        Label("Löschen", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .fontWeight(.light)
                }
                .accessibilityLabel("Rezept-Aktionen")
            }
        }
        .sheet(isPresented: $showEditor) {
            RecipeEditorView(recipe: recipe)
        }
        .sheet(item: $editingFood) { food in
            FoodEditorView(food: food)
        }
        .confirmationDialog("Rezept löschen?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("„\(recipe.name)“ löschen", role: .destructive) {
                RecipeStore.delete(recipe, in: ctx)
                dismiss()
            }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Die Lebensmittel bleiben erhalten.")
        }
    }

    // MARK: - Abschnitte

    private func header(_ recipe: Recipe) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(recipe.name)
                .font(.title2.weight(.semibold))
            HStack(spacing: 14) {
                Label(recipe.servings == 1 ? "1 Portion" : "\(recipe.servings) Portionen", systemImage: "person.2")
                if let minutes = recipe.minutes {
                    Label("\(minutes) Min.", systemImage: "clock")
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .labelStyle(.titleAndIcon)

            if !recipe.tags.isEmpty {
                HStack(spacing: 6) {
                    ForEach(recipe.tags, id: \.self) { tag in
                        Text(tag)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Theme.accent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Theme.accent.opacity(0.12)))
                    }
                }
            }
        }
        .padding(.top, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func ingredientsCard(_ recipe: Recipe, foods foodMap: [UUID: Food], portions: Int) -> some View {
        let factor = Double(portions) / Double(max(1, recipe.servings))

        return card {
            HStack {
                CardTitle(text: "Zutaten", symbol: "basket")
                Spacer()
                Stepper(value: Binding(get: { portions }, set: { self.portions = $0 }), in: 1...50) {
                    Text(portions == 1 ? "1 Portion" : "\(portions) Portionen")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .fixedSize()
            }

            VStack(spacing: 0) {
                ForEach(recipe.ingredients) { ingredient in
                    let food = foodMap[ingredient.foodID]
                    Button {
                        editingFood = food
                    } label: {
                        IngredientLine(name: food?.name ?? ingredient.name,
                                       amount: ingredient.amount * factor,
                                       unit: ingredient.unit,
                                       note: ingredient.note,
                                       isStaple: food?.isStaple ?? false)
                    }
                    .buttonStyle(.plain)
                    .disabled(food == nil)

                    if ingredient.id != recipe.ingredients.last?.id {
                        Divider()
                    }
                }
            }
        }
    }

    private func stepsCard(_ steps: [String]) -> some View {
        card {
            CardTitle(text: "Zubereitung", symbol: "list.number")
            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text("\(index + 1)")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Theme.accent)
                            .frame(width: 22, alignment: .trailing)
                        Text(step)
                            .font(.subheadline)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.card))
    }
}

// MARK: - Bausteine

struct CardTitle: View {
    let text: String
    let symbol: String

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.accent)
            .labelStyle(.titleAndIcon)
    }
}

struct IngredientLine: View {
    let name: String
    let amount: Double
    let unit: IngredientUnit
    let note: String
    let isStaple: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(Fmt.amount(amount, unit))
                .font(.subheadline.weight(.medium).monospacedDigit())
                .frame(width: 84, alignment: .trailing)
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.subheadline)
                if !note.isEmpty || isStaple {
                    Text([note, isStaple ? "hab ich immer da" : ""].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}

/// Nährwerte: kcal groß, Makros als Kacheln, Details und Mikros aufklappbar.
struct NutritionCard: View {
    let summary: NutritionSummary
    let title: String

    @State private var showMicros = false

    private var micros: [NutrientKey] {
        NutrientKey.micros.filter { summary.values[$0] != nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                CardTitle(text: title, symbol: "chart.bar")
                Spacer()
                if summary.hasEstimates {
                    Text("geschätzt")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Theme.field))
                }
            }

            if summary.values.isEmpty {
                Text("Für die Zutaten sind noch keine Nährwerte hinterlegt.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(summary.kcal.map { Fmt.nutrientNumber($0, .kcal) } ?? "–")
                        .font(.system(size: 34, weight: .semibold, design: .rounded).monospacedDigit())
                    Text("kcal")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if summary.incomplete.contains(.kcal) { Text("*").foregroundStyle(.secondary) }
                }

                HStack(spacing: 10) {
                    macroTile(.protein)
                    macroTile(.carbs)
                    macroTile(.fat)
                }

                VStack(spacing: 6) {
                    detailRow(.sugar)
                    detailRow(.saturatedFat)
                    detailRow(.fiber)
                    detailRow(.salt)
                }

                if !micros.isEmpty {
                    DisclosureGroup(isExpanded: $showMicros.animation()) {
                        VStack(spacing: 6) {
                            ForEach(micros) { key in
                                detailRow(key, showPercent: true)
                            }
                        }
                        .padding(.top, 8)
                    } label: {
                        Text("Vitamine & Mineralstoffe (\(micros.count))")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                    }
                    .tint(Theme.accent)
                }
            }

            footnotes
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.card))
    }

    private func macroTile(_ key: NutrientKey) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(key.label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(summary.values[key].map { Fmt.nutrientNumber($0, key) } ?? "–")
                    .font(.title3.weight(.semibold).monospacedDigit())
                Text(key.unit)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if summary.incomplete.contains(key) { Text("*").font(.caption).foregroundStyle(.secondary) }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.field))
    }

    @ViewBuilder
    private func detailRow(_ key: NutrientKey, showPercent: Bool = false) -> some View {
        if let value = summary.values[key] {
            HStack {
                Text(key.label)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(Fmt.nutrient(value, key) + (summary.incomplete.contains(key) ? "*" : ""))
                    .font(.subheadline.monospacedDigit())
                if showPercent {
                    Text(Fmt.referencePercent(value, key))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 48, alignment: .trailing)
                }
            }
        }
    }

    @ViewBuilder
    private var footnotes: some View {
        let notes = footnoteTexts
        if !notes.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(notes, id: \.self) { note in
                    Text(note)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private var footnoteTexts: [String] {
        var notes: [String] = []
        if !summary.incomplete.isEmpty {
            notes.append("* Nicht für alle Zutaten bekannt – der echte Wert liegt eher höher.")
        }
        if !summary.unweighable.isEmpty {
            notes.append("Ohne Stückgewicht nicht mitgerechnet: \(summary.unweighable.joined(separator: ", ")).")
        }
        if !summary.withoutData.isEmpty {
            notes.append("Ohne Nährwerte: \(summary.withoutData.joined(separator: ", ")).")
        }
        if !micros.isEmpty && showMicros {
            notes.append("Prozent = Anteil am Tages-Referenzwert für Erwachsene.")
        }
        return notes
    }
}
