import Foundation

/// Was die Nährwert-Berechnung über ein Lebensmittel wissen muss.
struct FoodFacts {
    var name: String
    var nutrients: NutrientValues
    var gramsPerPiece: Double?
    var isEstimated: Bool
}

/// Summe der Nährwerte mehrerer Zutaten.
struct NutritionSummary {
    var values = NutrientValues()
    /// Nährwerte, die nicht für alle (nennenswerten) Zutaten bekannt sind – die Summe ist dann zu niedrig.
    var incomplete: Set<NutrientKey> = []
    /// Zutaten, deren Menge sich nicht in Gramm umrechnen lässt (z. B. „Stück“ ohne Stückgewicht)
    var unweighable: [String] = []
    /// Zutaten ganz ohne Nährwerte
    var withoutData: [String] = []
    var hasEstimates = false

    func scaled(by factor: Double) -> NutritionSummary {
        var copy = self
        var scaled = NutrientValues()
        for (key, value) in values.values {
            scaled.values[key] = value * factor
        }
        copy.values = scaled
        return copy
    }

    var kcal: Double? { values[.kcal] }

    /// Gibt es Hinweise, die unter der Nährwertangabe stehen sollten?
    var hasCaveats: Bool {
        !incomplete.isEmpty || !unweighable.isEmpty || !withoutData.isEmpty || hasEstimates
    }
}

enum Nutrition {
    /// Zutaten unter dieser Menge (Prise Salz, Gewürze) machen eine Summe nicht „unvollständig“.
    private static let negligibleGrams = 5.0

    /// Menge in Gramm (1 ml = 1 g). nil, wenn „Stück“ ohne bekanntes Stückgewicht.
    static func grams(_ amount: Double, unit: IngredientUnit, gramsPerPiece: Double?) -> Double? {
        if let factor = unit.baseFactor { return amount * factor }
        guard let per = gramsPerPiece, per > 0 else { return nil }
        return amount * per
    }

    struct Item {
        let name: String
        let amount: Double
        let unit: IngredientUnit
        let facts: FoodFacts?
    }

    static func summary(of items: [Item]) -> NutritionSummary {
        var result = NutritionSummary()
        for item in items {
            guard let facts = item.facts else {
                result.withoutData.append(item.name)
                continue
            }
            guard let grams = grams(item.amount, unit: item.unit, gramsPerPiece: facts.gramsPerPiece) else {
                result.unweighable.append(item.name)
                continue
            }
            if facts.nutrients.isEmpty {
                if grams >= negligibleGrams { result.withoutData.append(item.name) }
                continue
            }
            if facts.isEstimated { result.hasEstimates = true }
            for key in NutrientKey.allCases {
                if let per100 = facts.nutrients[key] {
                    result.values[key] = (result.values[key] ?? 0) + per100 * grams / 100
                } else if grams >= negligibleGrams {
                    result.incomplete.insert(key)
                }
            }
        }
        // Ein Wert, den keine Zutat kennt, ist nicht „unvollständig“, sondern einfach unbekannt.
        result.incomplete = result.incomplete.filter { result.values[$0] != nil }
        return result
    }

    static func items(for ingredients: [RecipeIngredient], foods: [UUID: Food]) -> [Item] {
        ingredients.map { ingredient in
            let food = foods[ingredient.foodID]
            return Item(name: food?.name ?? ingredient.name,
                        amount: ingredient.amount,
                        unit: ingredient.unit,
                        facts: food?.facts)
        }
    }

    /// Nährwerte einer Portion
    static func perServing(_ recipe: Recipe, foods: [UUID: Food]) -> NutritionSummary {
        summary(of: items(for: recipe.ingredients, foods: foods))
            .scaled(by: 1 / Double(max(1, recipe.servings)))
    }

    static func foodMap(_ foods: [Food]) -> [UUID: Food] {
        var map: [UUID: Food] = [:]
        for food in foods { map[food.id] = food }
        return map
    }
}

// MARK: - Formatierung

extension Fmt {
    private static var decimalFormatters: [Int: NumberFormatter] = [:]

    private static func decimalFormatter(_ digits: Int) -> NumberFormatter {
        if let existing = decimalFormatters[digits] { return existing }
        let f = NumberFormatter()
        f.locale = Day.locale
        f.numberStyle = .decimal
        f.usesGroupingSeparator = false
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = digits
        decimalFormatters[digits] = f
        return f
    }

    /// Zahl mit höchstens `digits` Nachkommastellen, deutsches Komma: 1,5
    static func number(_ value: Double, digits: Int) -> String {
        decimalFormatter(digits).string(from: NSNumber(value: value)) ?? String(value)
    }

    /// Nährwert ohne Einheit, sinnvoll gerundet
    static func nutrientNumber(_ value: Double, _ key: NutrientKey) -> String {
        if key == .kcal { return number(value.rounded(), digits: 0) }
        if value == 0 { return "0" }
        if value < 0.1 { return number(value, digits: 2) }
        if value < 10 { return number(value, digits: 1) }
        return number(value.rounded(), digits: 0)
    }

    /// „520 kcal“, „32 g“, „4,5 mg“
    static func nutrient(_ value: Double, _ key: NutrientKey) -> String {
        "\(nutrientNumber(value, key)) \(key.unit)"
    }

    /// Anteil an der Referenzmenge: „35 %“
    static func referencePercent(_ value: Double, _ key: NutrientKey) -> String {
        let percent = value / key.reference * 100
        if percent > 0 && percent < 1 { return "< 1 %" }
        return "\(number(percent.rounded(), digits: 0)) %"
    }

    /// Menge ohne Einheit: 250 · 1,5 · ½ · 1¼
    static func amountNumber(_ value: Double, _ unit: IngredientUnit) -> String {
        if unit.usesFractions {
            let quarters = (value * 4).rounded()
            if quarters == 0 { return number(value, digits: 2) }
            let whole = Int(quarters / 4)
            let glyph: String
            switch Int(quarters) % 4 {
            case 1: glyph = "¼"
            case 2: glyph = "½"
            case 3: glyph = "¾"
            default: glyph = ""
            }
            if whole == 0 { return glyph }
            return "\(whole)\(glyph)"
        }
        switch unit {
        case .kg, .l:
            return number(value, digits: 2)
        default:
            return value >= 10 ? number(value.rounded(), digits: 0) : number(value, digits: 1)
        }
    }

    /// „250 g“, „1½ EL“, „2 Stück“, „1 Prise“
    static func amount(_ value: Double, _ unit: IngredientUnit) -> String {
        "\(amountNumber(value, unit)) \(unit.label(for: value))"
    }

    /// Für Eingabefelder: 1,5 statt 1½
    static func amountInput(_ value: Double) -> String {
        number(value, digits: 2)
    }
}
