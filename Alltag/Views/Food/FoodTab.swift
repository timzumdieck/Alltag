import SwiftUI
import SwiftData

struct RecipeRoute: Hashable {
    let id: UUID
}

/// Tab „Essen“. Vorerst nur Rezepte – Wochenplan und Einkaufsliste folgen.
struct FoodTab: View {
    @Environment(\.modelContext) private var ctx
    @Query private var recipes: [Recipe]
    @Query private var foods: [Food]

    @State private var search = ""
    @State private var showImport = false
    @State private var showNewRecipe = false
    @State private var toDelete: Recipe?

    private var trimmedSearch: String {
        search.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filtered: [Recipe] {
        let sorted = recipes.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        guard !trimmedSearch.isEmpty else { return sorted }
        return sorted.filter { recipe in
            recipe.name.localizedCaseInsensitiveContains(trimmedSearch)
                || recipe.tags.contains { $0.localizedCaseInsensitiveContains(trimmedSearch) }
        }
    }

    var body: some View {
        let foodMap = Nutrition.foodMap(foods)

        NavigationStack {
            List {
                ForEach(filtered) { recipe in
                    NavigationLink(value: RecipeRoute(id: recipe.id)) {
                        RecipeRow(recipe: recipe, foods: foodMap)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button {
                            toDelete = recipe
                        } label: {
                            Label("Löschen", systemImage: "trash")
                        }
                        .tint(.red)
                    }
                }
            }
            .listStyle(.plain)
            .searchable(text: $search, prompt: "Rezept oder Tag suchen")
            .overlay {
                if recipes.isEmpty {
                    emptyState
                } else if filtered.isEmpty {
                    EmptyStateView(symbol: "magnifyingglass", title: "Nichts gefunden", message: nil)
                }
            }
            .navigationTitle("Rezepte")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    SettingsButton()
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    NavigationLink {
                        FoodsListView()
                    } label: {
                        Image(systemName: "carrot")
                            .fontWeight(.light)
                    }
                    .accessibilityLabel("Lebensmittel")

                    Menu {
                        Button {
                            showImport = true
                        } label: {
                            Label("Rezepte importieren", systemImage: "square.and.arrow.down")
                        }
                        Button {
                            showNewRecipe = true
                        } label: {
                            Label("Rezept selbst anlegen", systemImage: "square.and.pencil")
                        }
                    } label: {
                        Image(systemName: "plus")
                            .fontWeight(.light)
                    }
                    .accessibilityLabel("Rezept hinzufügen")
                }
            }
            .navigationDestination(for: RecipeRoute.self) { route in
                RecipeDetailView(recipeID: route.id)
            }
            .sheet(isPresented: $showImport) {
                RecipeImportView()
            }
            .sheet(isPresented: $showNewRecipe) {
                RecipeEditorView(recipe: nil)
            }
            .confirmationDialog("Rezept löschen?",
                                isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }),
                                titleVisibility: .visible,
                                presenting: toDelete) { recipe in
                Button("„\(recipe.name)“ löschen", role: .destructive) {
                    RecipeStore.delete(recipe, in: ctx)
                    toDelete = nil
                }
                Button("Abbrechen", role: .cancel) { toDelete = nil }
            } message: { _ in
                Text("Die Lebensmittel bleiben erhalten.")
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 18) {
            EmptyStateView(symbol: "fork.knife",
                           title: "Noch keine Rezepte",
                           message: "Importiere Rezepte als JSON – zum Beispiel von einem LLM – oder lege eines selbst an.")
            Button {
                showImport = true
            } label: {
                Text("Rezepte importieren")
                    .font(.headline)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .tint(Theme.accent)
        }
        .padding(.horizontal, 30)
    }
}

// MARK: - Zeile

struct RecipeRow: View {
    let recipe: Recipe
    let foods: [UUID: Food]

    var body: some View {
        let perServing = Nutrition.perServing(recipe, foods: foods)

        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(recipe.name)
                    .font(.body)
                    .foregroundStyle(.primary)
                Text(details)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if let kcal = perServing.kcal {
                VStack(alignment: .trailing, spacing: 1) {
                    Text(Fmt.nutrientNumber(kcal, .kcal))
                        .font(.subheadline.weight(.medium).monospacedDigit())
                    Text("kcal")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 6)
    }

    private var details: String {
        var parts: [String] = []
        parts.append(recipe.servings == 1 ? "1 Portion" : "\(recipe.servings) Portionen")
        if let minutes = recipe.minutes { parts.append("\(minutes) Min.") }
        if !recipe.tags.isEmpty { parts.append(recipe.tags.prefix(2).joined(separator: ", ")) }
        return parts.joined(separator: " · ")
    }
}
