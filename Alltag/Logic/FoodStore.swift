import Foundation
import SwiftData

// MARK: - Lebensmittel

@MainActor
enum FoodStore {
    struct Draft {
        var name: String
        var isLiquid: Bool
        var gramsPerPiece: Double?
        var category: ShoppingCategory
        var isStaple: Bool
        var isEstimated: Bool
        var nutrients: NutrientValues
    }

    static func all(in ctx: ModelContext) -> [Food] {
        (try? ctx.fetch(FetchDescriptor<Food>())) ?? []
    }

    static func find(named name: String, in foods: [Food]) -> Food? {
        let key = FoodName.key(name)
        guard !key.isEmpty else { return nil }
        return foods.first { FoodName.key($0.name) == key }
    }

    static func findOrCreate(named rawName: String, in ctx: ModelContext) -> Food {
        let name = FoodName.clean(rawName)
        if let existing = find(named: name, in: all(in: ctx)) {
            return existing
        }
        let food = Food(name: name)
        ctx.insert(food)
        try? ctx.save()
        return food
    }

    @discardableResult
    static func save(_ existing: Food?, draft: Draft, in ctx: ModelContext) -> Food {
        let food: Food
        if let existing {
            food = existing
        } else {
            food = Food(name: draft.name)
            ctx.insert(food)
        }
        food.name = FoodName.clean(draft.name)
        food.isLiquid = draft.isLiquid
        food.gramsPerPiece = draft.gramsPerPiece.flatMap { $0 > 0 ? $0 : nil }
        food.category = draft.category
        food.isStaple = draft.isStaple
        food.isEstimated = draft.isEstimated
        food.nutrients = draft.nutrients
        food.updatedAt = Date()
        ctx.commit()
        return food
    }

    /// Rezepte, die dieses Lebensmittel verwenden
    static func usage(of food: Food, in recipes: [Recipe]) -> [Recipe] {
        recipes.filter { recipe in recipe.ingredients.contains { $0.foodID == food.id } }
    }

    static func delete(_ food: Food, in ctx: ModelContext) {
        ctx.delete(food)
        ctx.commit()
    }

    /// Ähnlich benannte Lebensmittel („Zwiebeln“ → „Zwiebel“) für die Zuordnung beim Import.
    static func suggestions(for name: String, in foods: [Food], limit: Int = 4) -> [Food] {
        let key = FoodName.key(name)
        guard key.count >= 3 else { return [] }
        let matches = foods.filter { food in
            let other = FoodName.key(food.name)
            guard other != key else { return false }
            if other.contains(key) || key.contains(other) { return true }
            let common = zip(other, key).prefix { $0 == $1 }.count
            return common >= max(4, min(other.count, key.count) - 2)
        }
        return Array(matches.sorted { $0.name.count < $1.name.count }.prefix(limit))
    }
}

// MARK: - Rezepte

/// Zuordnung eines importierten Lebensmittels: neu anlegen oder ein vorhandenes verwenden.
enum FoodResolution: Hashable {
    case new
    case existing(UUID)
}

@MainActor
enum RecipeStore {
    struct Draft {
        var name: String
        var servings: Int
        var minutes: Int?
        var ingredients: [RecipeIngredient]
        var steps: [String]
        var tags: [String]
        var notes: String
    }

    struct ImportOutcome {
        var recipesCreated = 0
        var recipesReplaced = 0
        var foodsCreated = 0

        var summary: String {
            var parts: [String] = []
            let recipes = recipesCreated + recipesReplaced
            if recipes > 0 { parts.append(recipes == 1 ? "1 Rezept" : "\(recipes) Rezepte") }
            if foodsCreated > 0 { parts.append(foodsCreated == 1 ? "1 neues Lebensmittel" : "\(foodsCreated) neue Lebensmittel") }
            return parts.isEmpty ? "Nichts geändert." : parts.joined(separator: " und ") + " gespeichert."
        }
    }

    private static func apply(_ draft: Draft, to recipe: Recipe) {
        recipe.name = FoodName.clean(draft.name)
        recipe.servings = max(1, draft.servings)
        recipe.minutes = draft.minutes.flatMap { $0 > 0 ? $0 : nil }
        recipe.ingredients = draft.ingredients
        recipe.steps = draft.steps
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        recipe.tags = draft.tags
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        recipe.notes = draft.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        recipe.updatedAt = Date()
    }

    @discardableResult
    static func save(_ existing: Recipe?, draft: Draft, in ctx: ModelContext) -> Recipe {
        let recipe: Recipe
        if let existing {
            recipe = existing
        } else {
            recipe = Recipe(name: draft.name)
            ctx.insert(recipe)
        }
        apply(draft, to: recipe)
        ctx.commit()
        return recipe
    }

    static func delete(_ recipe: Recipe, in ctx: ModelContext) {
        ctx.delete(recipe)
        ctx.commit()
    }

    // MARK: Import

    /// Speichert alle gültigen Rezepte und Lebensmittel aus dem Import.
    /// - Parameters:
    ///   - resolutions: Zuordnung für Lebensmittel, die nicht automatisch gefunden wurden (Schlüssel = FoodName.key)
    ///   - overwriteFoods: Nährwerte vorhandener Lebensmittel durch die importierten ersetzen (sonst nur Lücken füllen)
    ///   - replaceRecipes: Rezepte mit gleichem Namen ersetzen (sonst zusätzlich anlegen)
    @discardableResult
    static func importBundle(_ bundle: ImportBundle,
                             resolutions: [String: FoodResolution],
                             overwriteFoods: Bool,
                             replaceRecipes: Bool,
                             in ctx: ModelContext) -> ImportOutcome {
        var outcome = ImportOutcome()
        let existingFoods = FoodStore.all(in: ctx)
        var byKey: [String: Food] = [:]
        var byID: [UUID: Food] = [:]
        for food in existingFoods {
            byID[food.id] = food
            let key = FoodName.key(food.name)
            if byKey[key] == nil { byKey[key] = food }
        }

        var resolved: [String: Food] = [:]
        for imported in bundle.relevantFoods {
            var target: Food?
            switch resolutions[imported.key] {
            case .existing(let id)?:
                target = byID[id]
            case .new?:
                target = nil
            case nil:
                target = byKey[imported.key]
            }

            if let target {
                update(target, with: imported, overwrite: overwriteFoods)
                resolved[imported.key] = target
            } else {
                let food = Food(name: imported.name)
                food.nutrients = imported.nutrients
                food.isLiquid = imported.isLiquid ?? false
                food.gramsPerPiece = imported.gramsPerPiece
                food.category = imported.category ?? .other
                food.isStaple = imported.isStaple ?? false
                food.isEstimated = !imported.nutrients.isEmpty
                ctx.insert(food)
                resolved[imported.key] = food
                byKey[imported.key] = food
                outcome.foodsCreated += 1
            }
        }

        let existingRecipes = (try? ctx.fetch(FetchDescriptor<Recipe>())) ?? []
        for recipe in bundle.validRecipes {
            let ingredients: [RecipeIngredient] = recipe.ingredients.compactMap { ingredient in
                guard let food = resolved[ingredient.foodKey] else { return nil }
                return RecipeIngredient(foodID: food.id,
                                        name: food.name,
                                        amount: ingredient.amount,
                                        unit: ingredient.unit,
                                        note: ingredient.note)
            }
            let draft = Draft(name: recipe.name,
                              servings: recipe.servings,
                              minutes: recipe.minutes,
                              ingredients: ingredients,
                              steps: recipe.steps,
                              tags: recipe.tags,
                              notes: recipe.notes)
            let key = FoodName.key(recipe.name)
            if replaceRecipes, let existing = existingRecipes.first(where: { FoodName.key($0.name) == key }) {
                apply(draft, to: existing)
                outcome.recipesReplaced += 1
            } else {
                let new = Recipe(name: recipe.name)
                apply(draft, to: new)
                ctx.insert(new)
                outcome.recipesCreated += 1
            }
        }

        ctx.commit()
        return outcome
    }

    /// Vorhandenes Lebensmittel mit importierten Angaben ergänzen (oder überschreiben).
    private static func update(_ food: Food, with imported: ImportedFood, overwrite: Bool) {
        let before = food.nutrients
        if overwrite {
            if !imported.nutrients.isEmpty {
                food.nutrients = before.overriding(with: imported.nutrients)
                food.isEstimated = true
                if let liquid = imported.isLiquid { food.isLiquid = liquid }
            }
            if let grams = imported.gramsPerPiece { food.gramsPerPiece = grams }
            if let category = imported.category { food.category = category }
            if let staple = imported.isStaple { food.isStaple = staple }
        } else {
            let filled = before.filling(from: imported.nutrients)
            if filled != before {
                if before.isEmpty, let liquid = imported.isLiquid { food.isLiquid = liquid }
                food.nutrients = filled
                food.isEstimated = true
            }
            if food.gramsPerPiece == nil { food.gramsPerPiece = imported.gramsPerPiece }
            if food.category == .other, let category = imported.category { food.category = category }
        }
        food.updatedAt = Date()
    }

    /// Wie die Vorschau ein Lebensmittel nach dem Speichern sehen wird.
    static func previewFacts(for imported: ImportedFood,
                             resolution: FoodResolution?,
                             existing: Food?,
                             overwrite: Bool) -> FoodFacts {
        guard let existing, resolution != .new else {
            return FoodFacts(name: imported.name,
                             nutrients: imported.nutrients,
                             gramsPerPiece: imported.gramsPerPiece,
                             isEstimated: !imported.nutrients.isEmpty)
        }
        let nutrients = overwrite
            ? existing.nutrients.overriding(with: imported.nutrients)
            : existing.nutrients.filling(from: imported.nutrients)
        let grams = overwrite ? (imported.gramsPerPiece ?? existing.gramsPerPiece) : (existing.gramsPerPiece ?? imported.gramsPerPiece)
        return FoodFacts(name: existing.name,
                         nutrients: nutrients,
                         gramsPerPiece: grams,
                         isEstimated: existing.isEstimated || nutrients != existing.nutrients)
    }
}
