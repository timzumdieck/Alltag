import Foundation

// MARK: - Ergebnis des Einlesens (noch nichts gespeichert)

/// Angaben zu einem Lebensmittel aus dem Import. Alles optional – fehlt etwas, bleibt der gespeicherte Wert.
struct ImportedFood: Identifiable {
    var name: String
    var nutrients = NutrientValues()
    /// true = Nährwerte pro 100 ml, false = pro 100 g, nil = nicht angegeben
    var isLiquid: Bool?
    var gramsPerPiece: Double?
    var category: ShoppingCategory?
    var isStaple: Bool?

    var key: String { FoodName.key(name) }
    var id: String { key }

    var hasData: Bool {
        !nutrients.isEmpty || gramsPerPiece != nil || category != nil || isStaple != nil || isLiquid != nil
    }

    /// Fehlende Angaben aus `other` ergänzen.
    mutating func merge(_ other: ImportedFood) {
        nutrients = nutrients.filling(from: other.nutrients)
        if isLiquid == nil { isLiquid = other.isLiquid }
        if gramsPerPiece == nil { gramsPerPiece = other.gramsPerPiece }
        if category == nil { category = other.category }
        if isStaple == nil { isStaple = other.isStaple }
    }
}

struct ImportedIngredient: Identifiable {
    let id = UUID()
    var foodName: String
    var amount: Double
    var unit: IngredientUnit
    var note: String

    var foodKey: String { FoodName.key(foodName) }
}

struct ImportedRecipe: Identifiable {
    let id = UUID()
    var name: String
    var servings: Int
    var minutes: Int?
    var ingredients: [ImportedIngredient]
    var steps: [String]
    var tags: [String]
    var notes: String
    var errors: [String]

    var isValid: Bool { errors.isEmpty }
}

struct ImportBundle {
    var recipes: [ImportedRecipe] = []
    /// Jedes vorkommende Lebensmittel genau einmal (nach Namen zusammengeführt)
    var foods: [ImportedFood] = []
    var warnings: [String] = []

    var validRecipes: [ImportedRecipe] { recipes.filter { $0.isValid } }

    func food(forKey key: String) -> ImportedFood? {
        foods.first { $0.key == key }
    }

    /// Lebensmittel, die in gültigen Rezepten vorkommen oder eigene Angaben haben
    var relevantFoods: [ImportedFood] {
        let used = Set(validRecipes.flatMap { $0.ingredients.map { $0.foodKey } })
        return foods.filter { used.contains($0.key) || $0.hasData }
    }
}

enum ImportFailure: LocalizedError {
    case noJSON
    case invalidJSON(String)
    case nothingFound

    var errorDescription: String? {
        switch self {
        case .noJSON:
            return "Im Text wurde kein JSON gefunden. Es muss mit { oder [ beginnen."
        case .invalidJSON(let detail):
            return "Das JSON ist fehlerhaft und konnte nicht gelesen werden.\n\(detail)"
        case .nothingFound:
            return "Im JSON wurden weder Rezepte noch Lebensmittel gefunden. Rezepte brauchen mindestens „name“ und „zutaten“."
        }
    }
}

// MARK: - Text-Hilfen

enum ImportText {
    /// Schlüssel vereinheitlichen: „Nährwerte pro 100g“ → „naehrwerte_pro_100g“
    static func normalize(_ text: String) -> String {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let replacements: [(String, String)] = [
            ("ä", "ae"), ("ö", "oe"), ("ü", "ue"), ("ß", "ss"),
            ("µ", "u"), ("μ", "u"), ("é", "e"), ("è", "e"),
            (" ", "_"), ("-", "_"), (".", "_"), ("/", "_"), ("(", "_"), (")", "_")
        ]
        for (from, to) in replacements {
            s = s.replacingOccurrences(of: from, with: to)
        }
        while s.contains("__") { s = s.replacingOccurrences(of: "__", with: "_") }
        return s.trimmingCharacters(in: CharacterSet(charactersIn: "_"))
    }

    /// Zahl aus JSON-Wert oder Text („1,5“, „1/2“, „½“, „1 ½“).
    static func number(_ any: Any?) -> Double? {
        if let number = any as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return nil }
            return number.doubleValue
        }
        guard let raw = any as? String else { return nil }
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let glyphs: [Character: Double] = ["½": 0.5, "¼": 0.25, "¾": 0.75, "⅓": 1.0 / 3, "⅔": 2.0 / 3, "⅛": 0.125]
        var extra = 0.0
        if let last = text.last, let value = glyphs[last] {
            extra = value
            text.removeLast()
            text = text.trimmingCharacters(in: .whitespaces)
            if text.isEmpty { return extra }
        }
        text = text.replacingOccurrences(of: ",", with: ".")
        let parts = text.split(separator: " ").map(String.init)
        var total = 0.0
        for part in parts {
            if part.contains("/") {
                let pieces = part.split(separator: "/").compactMap { Double($0) }
                guard pieces.count == 2, pieces[1] != 0 else { return nil }
                total += pieces[0] / pieces[1]
            } else if let value = Double(part) {
                total += value
            } else {
                return nil
            }
        }
        return total + extra
    }

    static func bool(_ any: Any?) -> Bool? {
        if let number = any as? NSNumber { return number.boolValue }
        guard let text = any as? String else { return nil }
        switch normalize(text) {
        case "ja", "true", "wahr", "yes", "1": return true
        case "nein", "false", "falsch", "no", "0": return false
        default: return nil
        }
    }

    static func string(_ any: Any?) -> String? {
        if let text = any as? String {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        if let number = any as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() {
            return number.stringValue
        }
        return nil
    }

    /// Liste aus JSON-Array oder Text (Zeilen bzw. Kommas)
    static func stringList(_ any: Any?, splitOnCommas: Bool) -> [String] {
        if let array = any as? [Any] {
            return array.compactMap { string($0) }
        }
        guard let text = string(any) else { return [] }
        let separators: CharacterSet = splitOnCommas ? CharacterSet(charactersIn: ",\n") : .newlines
        return text.components(separatedBy: separators)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// „1. Zwiebel würfeln“ → „Zwiebel würfeln“
    static func stripNumbering(_ step: String) -> String {
        var s = step.trimmingCharacters(in: .whitespaces)
        if let range = s.range(of: #"^(\d+[\.\):]|[-•*])\s*"#, options: .regularExpression) {
            s.removeSubrange(range)
        }
        return s.trimmingCharacters(in: .whitespaces)
    }
}

/// Ein JSON-Objekt mit vereinheitlichten Schlüsseln.
private struct Fields {
    private var storage: [String: Any] = [:]

    init(_ dict: [String: Any]) {
        for (key, value) in dict {
            storage[ImportText.normalize(key)] = value
        }
    }

    func value(_ aliases: String...) -> Any? {
        for alias in aliases {
            if let value = storage[alias], !(value is NSNull) { return value }
        }
        return nil
    }

    func has(_ aliases: String...) -> Bool {
        aliases.contains { storage[$0] != nil }
    }

    var keys: [String] { Array(storage.keys) }
}

// MARK: - Einlesen

enum RecipeImporter {
    static let formatName = "alltag-rezept-1"

    static func parse(_ text: String) throws -> ImportBundle {
        let json = try readJSON(text)
        var context = Context()

        if let array = json as? [Any] {
            for element in array {
                guard let dict = element as? [String: Any] else { continue }
                context.readTopLevelObject(Fields(dict), allowFoodOnly: true)
            }
        } else if let dict = json as? [String: Any] {
            let fields = Fields(dict)
            var handled = false
            if let recipes = fields.value("rezepte", "recipes") as? [Any] {
                handled = true
                for element in recipes {
                    if let dict = element as? [String: Any] { context.readRecipe(Fields(dict)) }
                }
            }
            if let foods = fields.value("lebensmittel", "foods") as? [Any] {
                handled = true
                for element in foods {
                    if let dict = element as? [String: Any] { context.readFood(Fields(dict)) }
                }
            }
            if !handled {
                context.readTopLevelObject(fields, allowFoodOnly: true)
            }
        }

        guard !context.bundle.recipes.isEmpty || !context.bundle.foods.isEmpty else {
            throw ImportFailure.nothingFound
        }
        if !context.unknownNutrients.isEmpty {
            let list = context.unknownNutrients.sorted().joined(separator: ", ")
            context.bundle.warnings.append("Unbekannte Nährwerte wurden ignoriert: \(list)")
        }
        return context.bundle
    }

    // MARK: JSON finden

    /// Schneidet das JSON aus dem Text (auch mit ```json-Blöcken und Text drumherum) und liest es.
    private static func readJSON(_ text: String) throws -> Any {
        guard let start = text.firstIndex(where: { $0 == "{" || $0 == "[" }),
              let end = text.lastIndex(where: { $0 == "}" || $0 == "]" }),
              start <= end else {
            throw ImportFailure.noJSON
        }
        let candidate = String(text[start...end])
        var firstError: Error?
        for variant in [candidate, repaired(candidate)] {
            guard let data = variant.data(using: .utf8) else { continue }
            do {
                return try JSONSerialization.jsonObject(with: data, options: [])
            } catch {
                if firstError == nil { firstError = error }
            }
        }
        let detail = firstError.map { error -> String in
            (error as NSError).userInfo[NSDebugDescriptionErrorKey] as? String ?? ""
        } ?? ""
        throw ImportFailure.invalidJSON(detail)
    }

    /// Typische Fehler beim Kopieren reparieren: typografische Anführungszeichen, Komma vor } oder ].
    private static func repaired(_ text: String) -> String {
        var s = text
        for quote in ["“", "”", "„", "‟"] {
            s = s.replacingOccurrences(of: quote, with: "\"")
        }
        s = s.replacingOccurrences(of: #",\s*([}\]])"#, with: "$1", options: .regularExpression)
        return s
    }

    // MARK: Zustand beim Einlesen

    private struct Context {
        var bundle = ImportBundle()
        var unknownNutrients = Set<String>()

        mutating func readTopLevelObject(_ fields: Fields, allowFoodOnly: Bool) {
            if fields.has("zutaten", "ingredients") {
                readRecipe(fields)
            } else if allowFoodOnly && fields.has("name") {
                readFood(fields)
            }
        }

        mutating func addFood(_ food: ImportedFood) {
            guard !food.key.isEmpty else { return }
            if let index = bundle.foods.firstIndex(where: { $0.key == food.key }) {
                bundle.foods[index].merge(food)
            } else {
                bundle.foods.append(food)
            }
        }

        /// Lebensmittel-Angaben aus einem Objekt (Zutat oder eigenständiges Lebensmittel)
        mutating func foodInfo(_ fields: Fields, name: String) -> ImportedFood {
            var food = ImportedFood(name: name)
            if let per100g = fields.value("naehrwerte_100g", "naehrwerte_pro_100g", "nutrients_100g", "nutrients_per_100g") as? [String: Any] {
                food.nutrients = readNutrients(per100g)
                food.isLiquid = false
            } else if let per100ml = fields.value("naehrwerte_100ml", "naehrwerte_pro_100ml", "nutrients_100ml", "nutrients_per_100ml") as? [String: Any] {
                food.nutrients = readNutrients(per100ml)
                food.isLiquid = true
            } else if let generic = fields.value("naehrwerte", "nutrients") as? [String: Any] {
                food.nutrients = readNutrients(generic)
            }
            if let basis = ImportText.string(fields.value("basis", "bezug")) {
                let key = ImportText.normalize(basis)
                if key.contains("ml") { food.isLiquid = true } else if key.contains("g") { food.isLiquid = false }
            }
            if let liquid = ImportText.bool(fields.value("fluessig", "liquid")) {
                food.isLiquid = liquid
            }
            if let grams = ImportText.number(fields.value("gramm_pro_stueck", "g_pro_stueck", "stueckgewicht",
                                                          "gewicht_pro_stueck", "grams_per_piece")), grams > 0 {
                food.gramsPerPiece = grams
            }
            if let category = ImportText.string(fields.value("kategorie", "category", "abteilung")) {
                food.category = ShoppingCategory.parse(category) ?? .other
            }
            food.isStaple = ImportText.bool(fields.value("immer_da", "vorrat", "immer_vorraetig", "staple"))
            return food
        }

        mutating func readFood(_ fields: Fields) {
            guard let name = ImportText.string(fields.value("name", "lebensmittel", "titel")) else { return }
            addFood(foodInfo(fields, name: FoodName.clean(name)))
        }

        mutating func readRecipe(_ fields: Fields) {
            let name = ImportText.string(fields.value("name", "titel", "title", "rezept")).map(FoodName.clean) ?? ""
            var errors: [String] = []
            if name.isEmpty { errors.append("Der Name fehlt.") }

            var servings = 1
            if let value = ImportText.number(fields.value("portionen", "servings", "portion", "anzahl_portionen")),
               value >= 1 {
                servings = Int(value.rounded())
            } else {
                errors.append("„portionen“ fehlt oder ist keine Zahl ab 1.")
            }

            var minutes: Int?
            if let value = ImportText.number(fields.value("minuten", "zeit", "dauer", "zubereitungszeit", "minutes",
                                                          "zeit_minuten", "dauer_minuten", "gesamtzeit")), value > 0 {
                minutes = Int(value.rounded())
            }

            var ingredients: [ImportedIngredient] = []
            let rawIngredients = fields.value("zutaten", "ingredients") as? [Any] ?? []
            if rawIngredients.isEmpty { errors.append("Keine Zutaten angegeben.") }
            for (index, element) in rawIngredients.enumerated() {
                guard let dict = element as? [String: Any] else {
                    errors.append("Zutat \(index + 1) ist kein Objekt mit „name“, „menge“ und „einheit“.")
                    continue
                }
                let ingredientFields = Fields(dict)
                guard let ingredientName = ImportText.string(ingredientFields.value("name", "zutat", "lebensmittel")) else {
                    errors.append("Zutat \(index + 1): Der Name fehlt.")
                    continue
                }
                let cleanName = FoodName.clean(ingredientName)
                let label = "Zutat „\(cleanName)“"

                guard let amount = ImportText.number(ingredientFields.value("menge", "amount", "anzahl", "quantity")),
                      amount > 0 else {
                    errors.append("\(label): „menge“ fehlt oder ist keine Zahl über 0.")
                    continue
                }
                guard let unitText = ImportText.string(ingredientFields.value("einheit", "unit")) else {
                    errors.append("\(label): „einheit“ fehlt.")
                    continue
                }
                guard let unit = IngredientUnit.parse(unitText) else {
                    errors.append("\(label): Einheit „\(unitText)“ ist unbekannt. Erlaubt: g, kg, ml, l, Stück, EL, TL, Prise.")
                    continue
                }
                let note = ImportText.string(ingredientFields.value("notiz", "hinweis", "note", "zusatz")) ?? ""
                ingredients.append(ImportedIngredient(foodName: cleanName, amount: amount, unit: unit, note: note))
                addFood(foodInfo(ingredientFields, name: cleanName))
            }

            var steps = ImportText.stringList(fields.value("schritte", "zubereitung", "anleitung", "steps", "instructions"),
                                              splitOnCommas: false)
            steps = steps.map(ImportText.stripNumbering).filter { !$0.isEmpty }
            let tags = ImportText.stringList(fields.value("tags", "schlagworte", "stichworte"), splitOnCommas: true)
            let notes = ImportText.stringList(fields.value("notiz", "notizen", "hinweis", "hinweise", "notes", "tipp", "tipps"),
                                              splitOnCommas: false).joined(separator: "\n")

            bundle.recipes.append(ImportedRecipe(name: name.isEmpty ? "Ohne Namen" : name,
                                                 servings: servings,
                                                 minutes: minutes,
                                                 ingredients: ingredients,
                                                 steps: steps,
                                                 tags: tags,
                                                 notes: notes,
                                                 errors: errors))
        }

        // MARK: Nährwerte

        mutating func readNutrients(_ dict: [String: Any]) -> NutrientValues {
            var result = NutrientValues()
            var sodiumGrams: Double?
            for (rawKey, rawValue) in dict {
                guard let value = ImportText.number(rawValue), value >= 0 else { continue }
                guard let parsed = RecipeImporter.nutrientKey(rawKey) else {
                    unknownNutrients.insert(rawKey)
                    continue
                }
                switch parsed {
                case .sodium(let gramsPerUnit):
                    sodiumGrams = value * gramsPerUnit
                case .nutrient(let key, let factor):
                    result[key] = value * factor
                }
            }
            // Natrium → Salz (Salz = Natrium × 2,5), nur wenn Salz selbst fehlt
            if result[.salt] == nil, let sodiumGrams {
                result[.salt] = sodiumGrams * 2.5
            }
            return result
        }
    }

    // MARK: Nährwert-Schlüssel erkennen

    enum ParsedNutrient {
        /// Wert × factor = Wert in der Einheit des Schlüssels
        case nutrient(NutrientKey, factor: Double)
        /// Natrium: Wert × gramsPerUnit = Gramm Natrium
        case sodium(gramsPerUnit: Double)
    }

    private static let unitSuffixes: [(suffix: String, grams: Double?, isKJ: Bool)] = [
        ("_kcal", nil, false), ("_kj", nil, true),
        ("_mcg", 0.000_001, false), ("_ug", 0.000_001, false),
        ("_mg", 0.001, false), ("_g", 1, false)
    ]

    private static let nutrientNames: [String: NutrientKey] = {
        var map: [String: NutrientKey] = [:]
        let table: [(NutrientKey, [String])] = [
            (.kcal, ["kcal", "energie", "kalorien", "brennwert", "energy", "calories", "kalorie"]),
            (.protein, ["eiweiss", "protein", "proteine"]),
            (.carbs, ["kohlenhydrate", "kohlenhydrat", "kh", "carbs", "carbohydrates", "carbohydrate"]),
            (.sugar, ["zucker", "davon_zucker", "sugar", "sugars"]),
            (.fat, ["fett", "fette", "fat", "fett_gesamt"]),
            (.saturatedFat, ["gesaettigte_fettsaeuren", "davon_gesaettigte_fettsaeuren", "gesaettigte_fette",
                             "gesaettigtes_fett", "ges_fettsaeuren", "saturated_fat", "saturated_fatty_acids"]),
            (.fiber, ["ballaststoffe", "ballaststoff", "fiber", "fibre", "dietary_fiber"]),
            (.salt, ["salz", "salt", "kochsalz"]),
            (.vitaminA, ["vitamin_a", "retinol", "retinolaequivalent"]),
            (.vitaminD, ["vitamin_d"]),
            (.vitaminE, ["vitamin_e", "tocopherol"]),
            (.vitaminK, ["vitamin_k"]),
            (.vitaminC, ["vitamin_c", "ascorbinsaeure"]),
            (.vitaminB1, ["vitamin_b1", "thiamin"]),
            (.vitaminB2, ["vitamin_b2", "riboflavin"]),
            (.niacin, ["niacin", "vitamin_b3"]),
            (.vitaminB6, ["vitamin_b6"]),
            (.folate, ["folat", "folsaeure", "vitamin_b9", "folate", "folic_acid", "folataequivalent"]),
            (.vitaminB12, ["vitamin_b12", "cobalamin"]),
            (.potassium, ["kalium", "potassium"]),
            (.calcium, ["calcium", "kalzium"]),
            (.magnesium, ["magnesium"]),
            (.phosphorus, ["phosphor", "phosphorus"]),
            (.iron, ["eisen", "iron"]),
            (.zinc, ["zink", "zinc"]),
            (.iodine, ["jod", "iod", "iodine"]),
            (.selenium, ["selen", "selenium"])
        ]
        for (key, names) in table {
            for name in names { map[name] = key }
        }
        return map
    }()

    /// „eisen_mg“, „Eisen (mg)“, „vitamin_c_ug“, „natrium_mg“, „energie_kj“ …
    static func nutrientKey(_ rawKey: String) -> ParsedNutrient? {
        let normalized = ImportText.normalize(rawKey)
        if let exact = NutrientKey(rawValue: normalized) {
            return .nutrient(exact, factor: 1)
        }

        var base = normalized
        var givenGrams: Double?
        var isKJ = false
        var hadSuffix = false
        for entry in unitSuffixes where base.hasSuffix(entry.suffix) {
            base = String(base.dropLast(entry.suffix.count))
            givenGrams = entry.grams
            isKJ = entry.isKJ
            hadSuffix = true
            break
        }
        if base.hasPrefix("davon_") && nutrientNames[base] == nil {
            base = String(base.dropFirst("davon_".count))
        }

        if base == "natrium" || base == "sodium" {
            // ohne Einheit: Milligramm annehmen (so wird Natrium meist angegeben)
            return .sodium(gramsPerUnit: givenGrams ?? 0.001)
        }
        if (base == "kj" || isKJ) && (base == "kj" || nutrientNames[base] == .kcal) {
            return .nutrient(.kcal, factor: 1 / 4.184)
        }
        guard let key = nutrientNames[base] else { return nil }

        if key == .kcal { return .nutrient(.kcal, factor: 1) }
        guard hadSuffix, let given = givenGrams, let target = key.gramsPerUnit else {
            return .nutrient(key, factor: 1)
        }
        return .nutrient(key, factor: given / target)
    }
}

// MARK: - Export

enum RecipeExporter {
    /// Ein Rezept im Import-Format – zum Teilen und Überarbeiten mit einem LLM.
    static func json(for recipe: Recipe, foods: [UUID: Food]) -> String {
        var ingredients: [[String: Any]] = []
        for ingredient in recipe.ingredients {
            let food = foods[ingredient.foodID]
            var entry: [String: Any] = [
                "name": food?.name ?? ingredient.name,
                "menge": rounded(ingredient.amount),
                "einheit": ingredient.unit.label
            ]
            if !ingredient.note.isEmpty { entry["notiz"] = ingredient.note }
            if let food {
                entry["kategorie"] = food.category.label
                if let grams = food.gramsPerPiece { entry["gramm_pro_stueck"] = rounded(grams) }
                if food.isStaple { entry["immer_da"] = true }
                let nutrients = food.nutrients
                if !nutrients.isEmpty {
                    var values: [String: Any] = [:]
                    for key in NutrientKey.allCases {
                        if let value = nutrients[key] { values[key.rawValue] = rounded(value) }
                    }
                    entry[food.isLiquid ? "naehrwerte_100ml" : "naehrwerte_100g"] = values
                }
            }
            ingredients.append(entry)
        }

        var object: [String: Any] = [
            "format": RecipeImporter.formatName,
            "name": recipe.name,
            "portionen": recipe.servings,
            "zutaten": ingredients,
            "schritte": recipe.steps
        ]
        if let minutes = recipe.minutes { object["minuten"] = minutes }
        if !recipe.tags.isEmpty { object["tags"] = recipe.tags }
        if !recipe.notes.isEmpty { object["notiz"] = recipe.notes }

        guard let data = try? JSONSerialization.data(withJSONObject: object,
                                                     options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
              let text = String(data: data, encoding: .utf8) else {
            return ""
        }
        return text
    }

    private static func rounded(_ value: Double) -> Any {
        let r = (value * 100).rounded() / 100
        if r == r.rounded() { return Int(r) }
        return r
    }
}
