import SwiftUI
import SwiftData

/// Eingabezustand einer Zutat im Editor
private struct IngredientInput: Identifiable, Equatable {
    var id: UUID
    var foodID: UUID
    var name: String
    var amountText: String
    var unit: IngredientUnit
    var note: String

    var amount: Double? {
        guard let value = Fmt.parseDouble(amountText), value > 0 else { return nil }
        return value
    }
}

struct RecipeEditorView: View {
    let recipe: Recipe?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var ctx
    @Query private var foods: [Food]

    @State private var name: String
    @State private var servings: Int
    @State private var minutesText: String
    @State private var ingredients: [IngredientInput]
    @State private var stepsText: String
    @State private var tagsText: String
    @State private var notes: String
    @State private var showFoodPicker = false

    init(recipe: Recipe?) {
        self.recipe = recipe
        _name = State(initialValue: recipe?.name ?? "")
        _servings = State(initialValue: recipe?.servings ?? 2)
        _minutesText = State(initialValue: recipe?.minutes.map { String($0) } ?? "")
        _ingredients = State(initialValue: (recipe?.ingredients ?? []).map { ingredient in
            IngredientInput(id: ingredient.id,
                            foodID: ingredient.foodID,
                            name: ingredient.name,
                            amountText: Fmt.amountInput(ingredient.amount),
                            unit: ingredient.unit,
                            note: ingredient.note)
        })
        _stepsText = State(initialValue: (recipe?.steps ?? []).joined(separator: "\n"))
        _tagsText = State(initialValue: (recipe?.tags ?? []).joined(separator: ", "))
        _notes = State(initialValue: recipe?.notes ?? "")
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var invalidIngredients: [String] {
        ingredients.filter { $0.amount == nil }.map { foodName($0) }
    }

    private var canSave: Bool {
        !trimmedName.isEmpty && invalidIngredients.isEmpty
    }

    private func foodName(_ input: IngredientInput) -> String {
        foods.first { $0.id == input.foodID }?.name ?? input.name
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("z. B. Linsencurry", text: $name)
                } header: {
                    Text("Name")
                }

                Section {
                    Stepper(value: $servings, in: 1...50) {
                        Text(servings == 1 ? "1 Portion" : "\(servings) Portionen")
                    }
                    HStack {
                        Text("Zeit")
                        Spacer()
                        TextField("–", text: $minutesText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 70)
                        Text("Min.")
                            .foregroundStyle(.secondary)
                    }
                }

                ingredientsSection

                Section {
                    TextField("Ein Schritt pro Zeile", text: $stepsText, axis: .vertical)
                        .lineLimit(4...)
                } header: {
                    Text("Zubereitung")
                } footer: {
                    Text("Jede Zeile wird ein eigener Schritt.")
                }

                Section {
                    TextField("z. B. vegetarisch, schnell", text: $tagsText)
                } header: {
                    Text("Tags")
                } footer: {
                    Text("Mit Komma trennen. Tags helfen beim Suchen.")
                }

                Section {
                    TextField("Optional", text: $notes, axis: .vertical)
                        .lineLimit(2...)
                } header: {
                    Text("Notiz")
                }
            }
            .navigationTitle(recipe == nil ? "Neues Rezept" : "Rezept bearbeiten")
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
            .sheet(isPresented: $showFoodPicker) {
                FoodPickerView(allowCreate: true) { food in
                    ingredients.append(IngredientInput(id: UUID(),
                                                       foodID: food.id,
                                                       name: food.name,
                                                       amountText: "",
                                                       unit: food.isLiquid ? .ml : .g,
                                                       note: ""))
                }
            }
        }
    }

    private var ingredientsSection: some View {
        Section {
            ForEach($ingredients) { $input in
                IngredientEditRow(name: foodName(input), input: $input)
            }
            .onMove { from, to in ingredients.move(fromOffsets: from, toOffset: to) }
            .onDelete { offsets in ingredients.remove(atOffsets: offsets) }

            Button {
                showFoodPicker = true
            } label: {
                Label("Zutat hinzufügen", systemImage: "plus")
            }
        } header: {
            HStack {
                Text("Zutaten für \(servings == 1 ? "1 Portion" : "\(servings) Portionen")")
                Spacer()
                EditButton()
                    .font(.footnote)
                    .textCase(nil)
            }
        } footer: {
            if !invalidIngredients.isEmpty {
                Text("Menge fehlt bei: \(invalidIngredients.joined(separator: ", "))")
                    .foregroundStyle(.red)
            } else {
                Text("Wischen zum Löschen, „Bearbeiten“ zum Sortieren.")
            }
        }
    }

    private func save() {
        let recipeIngredients = ingredients.compactMap { input -> RecipeIngredient? in
            guard let amount = input.amount else { return nil }
            return RecipeIngredient(id: input.id,
                                    foodID: input.foodID,
                                    name: foodName(input),
                                    amount: amount,
                                    unit: input.unit,
                                    note: input.note.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        let steps = stepsText
            .components(separatedBy: .newlines)
            .map(ImportText.stripNumbering)
            .filter { !$0.isEmpty }
        let tags = tagsText
            .components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let minutes = Int(minutesText.trimmingCharacters(in: .whitespaces))

        RecipeStore.save(recipe,
                         draft: RecipeStore.Draft(name: trimmedName,
                                                  servings: servings,
                                                  minutes: minutes,
                                                  ingredients: recipeIngredients,
                                                  steps: steps,
                                                  tags: tags,
                                                  notes: notes),
                         in: ctx)
        hapticSuccess()
        dismiss()
    }
}

/// Eine Zutat: Name, Menge, Einheit und optionaler Hinweis.
private struct IngredientEditRow: View {
    let name: String
    @Binding var input: IngredientInput

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(name)
                    .lineLimit(2)
                Spacer(minLength: 4)
                TextField("Menge", text: $input.amountText)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .font(.body.monospacedDigit())
                    .frame(width: 64)
                Picker("Einheit", selection: $input.unit) {
                    ForEach(IngredientUnit.allCases) { unit in
                        Text(unit.label).tag(unit)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
            }
            TextField("Hinweis, z. B. gewürfelt", text: $input.note)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}
