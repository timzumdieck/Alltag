import SwiftUI
import SwiftData

// MARK: - Liste aller Lebensmittel

struct FoodsListView: View {
    @Environment(\.modelContext) private var ctx
    @Query private var foods: [Food]
    @Query private var recipes: [Recipe]

    @State private var search = ""
    @State private var editing: Food?
    @State private var showNew = false
    @State private var blockedDelete: BlockedDelete?

    private struct BlockedDelete: Identifiable {
        let id = UUID()
        let foodName: String
        let recipeNames: [String]
    }

    private var trimmed: String {
        search.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var sorted: [Food] {
        let all = foods.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        guard !trimmed.isEmpty else { return all }
        return all.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
    }

    private var namesText: String {
        foods.map { $0.name }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
            .joined(separator: "\n")
    }

    var body: some View {
        List {
            ForEach(sorted) { food in
                Button {
                    editing = food
                } label: {
                    FoodRow(food: food)
                }
                .buttonStyle(.plain)
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button {
                        requestDelete(food)
                    } label: {
                        Label("Löschen", systemImage: "trash")
                    }
                    .tint(.red)
                }
            }
        }
        .listStyle(.plain)
        .searchable(text: $search, prompt: "Lebensmittel suchen")
        .overlay {
            if foods.isEmpty {
                EmptyStateView(symbol: "carrot",
                               title: "Noch keine Lebensmittel",
                               message: "Lebensmittel entstehen automatisch beim Import von Rezepten. Du kannst sie auch hier anlegen.")
            }
        }
        .navigationTitle("Lebensmittel")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if !foods.isEmpty {
                    ShareLink(item: namesText) {
                        Image(systemName: "square.and.arrow.up")
                            .fontWeight(.light)
                    }
                    .accessibilityLabel("Namen aller Lebensmittel teilen")
                }
                Button {
                    showNew = true
                } label: {
                    Image(systemName: "plus")
                        .fontWeight(.light)
                }
                .accessibilityLabel("Neues Lebensmittel")
            }
        }
        .sheet(item: $editing) { food in
            FoodEditorView(food: food)
        }
        .sheet(isPresented: $showNew) {
            FoodEditorView(food: nil)
        }
        .alert("Wird noch verwendet",
               isPresented: Binding(get: { blockedDelete != nil }, set: { if !$0 { blockedDelete = nil } }),
               presenting: blockedDelete) { _ in
            Button("OK", role: .cancel) { blockedDelete = nil }
        } message: { blocked in
            Text("„\(blocked.foodName)“ steckt in: \(blocked.recipeNames.joined(separator: ", ")). Entferne es zuerst aus diesen Rezepten.")
        }
    }

    private func requestDelete(_ food: Food) {
        let usage = FoodStore.usage(of: food, in: recipes)
        if usage.isEmpty {
            FoodStore.delete(food, in: ctx)
        } else {
            blockedDelete = BlockedDelete(foodName: food.name, recipeNames: usage.map { $0.name })
        }
    }
}

struct FoodRow: View {
    let food: Food

    var body: some View {
        let nutrients = food.nutrients
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(food.name)
                    .foregroundStyle(.primary)
                Text(subtitle(nutrients))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if food.isStaple {
                Image(systemName: "house")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Hab ich immer da")
            }
        }
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func subtitle(_ nutrients: NutrientValues) -> String {
        var parts: [String] = []
        if let kcal = nutrients[.kcal] {
            var text = "\(Fmt.nutrient(kcal, .kcal))"
            if let protein = nutrients[.protein] { text += " · \(Fmt.nutrient(protein, .protein)) Eiweiß" }
            parts.append("\(text) je \(food.baseLabel)")
        } else {
            parts.append("ohne Nährwerte")
        }
        parts.append(food.category.label)
        return parts.joined(separator: " · ")
    }
}

// MARK: - Lebensmittel bearbeiten

struct FoodEditorView: View {
    let food: Food?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var ctx
    @Query private var foods: [Food]

    @State private var name: String
    @State private var category: ShoppingCategory
    @State private var isLiquid: Bool
    @State private var pieceText: String
    @State private var isStaple: Bool
    @State private var isEstimated: Bool
    @State private var texts: [NutrientKey: String]

    init(food: Food?) {
        self.food = food
        _name = State(initialValue: food?.name ?? "")
        _category = State(initialValue: food?.category ?? .other)
        _isLiquid = State(initialValue: food?.isLiquid ?? false)
        _pieceText = State(initialValue: food?.gramsPerPiece.map { Fmt.amountInput($0) } ?? "")
        _isStaple = State(initialValue: food?.isStaple ?? false)
        _isEstimated = State(initialValue: food?.isEstimated ?? false)
        var texts: [NutrientKey: String] = [:]
        if let nutrients = food?.nutrients {
            for key in NutrientKey.allCases {
                if let value = nutrients[key] { texts[key] = Fmt.number(value, digits: 3) }
            }
        }
        _texts = State(initialValue: texts)
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var nameTaken: Bool {
        let key = FoodName.key(trimmedName)
        return foods.contains { $0.id != food?.id && FoodName.key($0.name) == key }
    }

    private var invalidKeys: [NutrientKey] {
        NutrientKey.allCases.filter { key in
            let text = (texts[key] ?? "").trimmingCharacters(in: .whitespaces)
            return !text.isEmpty && Fmt.parseDouble(text) == nil
        }
    }

    private var canSave: Bool {
        !trimmedName.isEmpty && !nameTaken && invalidKeys.isEmpty
    }

    private var basis: String { isLiquid ? "100 ml" : "100 g" }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("z. B. Rote Linsen", text: $name)
                } header: {
                    Text("Name")
                } footer: {
                    if nameTaken {
                        Text("Ein Lebensmittel mit diesem Namen gibt es schon.")
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    Picker("Abteilung", selection: $category) {
                        ForEach(ShoppingCategory.allCases) { category in
                            Text(category.label).tag(category)
                        }
                    }
                    Toggle("Hab ich immer da", isOn: $isStaple)
                } header: {
                    Text("Einkauf")
                } footer: {
                    Text("Was du immer da hast (Salz, Öl …), kommt nicht automatisch auf die Einkaufsliste.")
                }

                Section {
                    Picker("Nährwerte bezogen auf", selection: $isLiquid) {
                        Text("100 g").tag(false)
                        Text("100 ml").tag(true)
                    }
                    .pickerStyle(.segmented)
                    HStack {
                        Text("Gewicht pro Stück")
                        Spacer()
                        TextField("–", text: $pieceText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 70)
                        Text("g")
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Menge")
                } footer: {
                    Text("Das Stückgewicht wird gebraucht, wenn Rezepte die Zutat in „Stück“ angeben (z. B. 1 Zwiebel ≈ 80 g).")
                }

                nutrientSection(title: "Nährwerte pro \(basis)", keys: NutrientKey.macros, collapsible: false)
                nutrientSection(title: "Vitamine", keys: NutrientKey.vitamins, collapsible: true)
                nutrientSection(title: "Mineralstoffe", keys: NutrientKey.minerals, collapsible: true)

                Section {
                    Toggle("Werte sind geschätzt", isOn: $isEstimated)
                } footer: {
                    Text(invalidKeys.isEmpty
                         ? "Importierte Werte gelten als geschätzt. Schalte das aus, wenn du sie z. B. von der Verpackung übernommen hast."
                         : "Keine gültige Zahl bei: \(invalidKeys.map { $0.label }.joined(separator: ", "))")
                        .foregroundStyle(invalidKeys.isEmpty ? Color.secondary : Color.red)
                }
            }
            .navigationTitle(food == nil ? "Neues Lebensmittel" : "Lebensmittel")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") { save() }
                        .fontWeight(.semibold)
                        .disabled(!canSave)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Fertig") { hideKeyboard() }
                }
            }
        }
    }

    @ViewBuilder
    private func nutrientSection(title: String, keys: [NutrientKey], collapsible: Bool) -> some View {
        if collapsible {
            let filled = keys.filter { !(texts[$0] ?? "").trimmingCharacters(in: .whitespaces).isEmpty }.count
            Section {
                DisclosureGroup("\(title) (\(filled) von \(keys.count))") {
                    ForEach(keys) { key in
                        nutrientRow(key)
                    }
                }
            }
        } else {
            Section {
                ForEach(keys) { key in
                    nutrientRow(key)
                }
            } header: {
                Text(title)
            }
        }
    }

    private func nutrientRow(_ key: NutrientKey) -> some View {
        HStack {
            Text(key.label)
                .foregroundStyle(key == .sugar || key == .saturatedFat ? Color.secondary : Color.primary)
            Spacer()
            TextField("–", text: Binding(get: { texts[key] ?? "" }, set: { texts[key] = $0 }))
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .font(.body.monospacedDigit())
                .frame(width: 80)
            Text(key.unit)
                .foregroundStyle(.secondary)
                .frame(width: 34, alignment: .leading)
        }
    }

    private func save() {
        var nutrients = NutrientValues()
        for key in NutrientKey.allCases {
            if let value = Fmt.parseDouble(texts[key] ?? ""), value >= 0 {
                nutrients[key] = value
            }
        }
        FoodStore.save(food,
                       draft: FoodStore.Draft(name: trimmedName,
                                              isLiquid: isLiquid,
                                              gramsPerPiece: Fmt.parseDouble(pieceText),
                                              category: category,
                                              isStaple: isStaple,
                                              isEstimated: isEstimated,
                                              nutrients: nutrients),
                       in: ctx)
        hapticSuccess()
        dismiss()
    }
}

// MARK: - Lebensmittel wählen

struct FoodPickerView: View {
    let allowCreate: Bool
    let onPick: (Food) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var ctx
    @Query private var foods: [Food]
    @State private var search = ""

    private var trimmed: String {
        search.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filtered: [Food] {
        let sorted = foods.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        guard !trimmed.isEmpty else { return sorted }
        return sorted.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
    }

    private var exactMatchExists: Bool {
        FoodStore.find(named: trimmed, in: foods) != nil
    }

    var body: some View {
        NavigationStack {
            List {
                if allowCreate && !trimmed.isEmpty && !exactMatchExists {
                    Section {
                        Button {
                            let food = FoodStore.findOrCreate(named: trimmed, in: ctx)
                            onPick(food)
                            dismiss()
                        } label: {
                            Label("„\(trimmed)“ neu anlegen", systemImage: "plus.circle")
                                .foregroundStyle(Theme.accent)
                        }
                    }
                }

                Section {
                    ForEach(filtered) { food in
                        Button {
                            onPick(food)
                            dismiss()
                        } label: {
                            FoodRow(food: food)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .searchable(text: $search,
                        placement: .navigationBarDrawer(displayMode: .always),
                        prompt: allowCreate ? "Suchen oder neu anlegen" : "Lebensmittel suchen")
            .overlay {
                if foods.isEmpty && trimmed.isEmpty {
                    EmptyStateView(symbol: "carrot",
                                   title: "Noch keine Lebensmittel",
                                   message: allowCreate ? "Tippe oben einen Namen ein, um ein Lebensmittel anzulegen." : nil)
                }
            }
            .navigationTitle("Lebensmittel wählen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
            }
        }
    }
}
