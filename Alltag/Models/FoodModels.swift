import Foundation
import SwiftData

// MARK: - Nährwerte

/// Ein Nährwert mit fester Einheit. Der rawValue ist zugleich der Schlüssel im Import-Format.
enum NutrientKey: String, CaseIterable, Codable, Identifiable {
    // Makros
    case kcal = "kcal"
    case protein = "eiweiss_g"
    case carbs = "kohlenhydrate_g"
    case sugar = "zucker_g"
    case fat = "fett_g"
    case saturatedFat = "gesaettigte_fettsaeuren_g"
    case fiber = "ballaststoffe_g"
    case salt = "salz_g"
    // Vitamine
    case vitaminA = "vitamin_a_ug"
    case vitaminD = "vitamin_d_ug"
    case vitaminE = "vitamin_e_mg"
    case vitaminK = "vitamin_k_ug"
    case vitaminC = "vitamin_c_mg"
    case vitaminB1 = "vitamin_b1_mg"
    case vitaminB2 = "vitamin_b2_mg"
    case niacin = "niacin_mg"
    case vitaminB6 = "vitamin_b6_mg"
    case folate = "folat_ug"
    case vitaminB12 = "vitamin_b12_ug"
    // Mineralstoffe
    case potassium = "kalium_mg"
    case calcium = "calcium_mg"
    case magnesium = "magnesium_mg"
    case phosphorus = "phosphor_mg"
    case iron = "eisen_mg"
    case zinc = "zink_mg"
    case iodine = "jod_ug"
    case selenium = "selen_ug"

    var id: String { rawValue }

    enum Group {
        case macro, vitamin, mineral
    }

    var group: Group {
        switch self {
        case .kcal, .protein, .carbs, .sugar, .fat, .saturatedFat, .fiber, .salt:
            return .macro
        case .vitaminA, .vitaminD, .vitaminE, .vitaminK, .vitaminC, .vitaminB1, .vitaminB2,
             .niacin, .vitaminB6, .folate, .vitaminB12:
            return .vitamin
        case .potassium, .calcium, .magnesium, .phosphorus, .iron, .zinc, .iodine, .selenium:
            return .mineral
        }
    }

    var label: String {
        switch self {
        case .kcal: return "Energie"
        case .protein: return "Eiweiß"
        case .carbs: return "Kohlenhydrate"
        case .sugar: return "davon Zucker"
        case .fat: return "Fett"
        case .saturatedFat: return "davon gesättigte Fettsäuren"
        case .fiber: return "Ballaststoffe"
        case .salt: return "Salz"
        case .vitaminA: return "Vitamin A"
        case .vitaminD: return "Vitamin D"
        case .vitaminE: return "Vitamin E"
        case .vitaminK: return "Vitamin K"
        case .vitaminC: return "Vitamin C"
        case .vitaminB1: return "Vitamin B1"
        case .vitaminB2: return "Vitamin B2"
        case .niacin: return "Niacin"
        case .vitaminB6: return "Vitamin B6"
        case .folate: return "Folat"
        case .vitaminB12: return "Vitamin B12"
        case .potassium: return "Kalium"
        case .calcium: return "Calcium"
        case .magnesium: return "Magnesium"
        case .phosphorus: return "Phosphor"
        case .iron: return "Eisen"
        case .zinc: return "Zink"
        case .iodine: return "Jod"
        case .selenium: return "Selen"
        }
    }

    /// Kurzform für enge Stellen
    var shortLabel: String {
        switch self {
        case .saturatedFat: return "ges. Fettsäuren"
        case .sugar: return "Zucker"
        case .carbs: return "Kohlenh."
        default: return label
        }
    }

    /// Anzeige-Einheit
    var unit: String {
        switch self {
        case .kcal: return "kcal"
        case .protein, .carbs, .sugar, .fat, .saturatedFat, .fiber, .salt: return "g"
        case .vitaminE, .vitaminC, .vitaminB1, .vitaminB2, .niacin, .vitaminB6,
             .potassium, .calcium, .magnesium, .phosphorus, .iron, .zinc: return "mg"
        case .vitaminA, .vitaminD, .vitaminK, .folate, .vitaminB12, .iodine, .selenium: return "µg"
        }
    }

    /// Wie viel Gramm eine Einheit ist (für Umrechnungen beim Import). kcal = nil.
    var gramsPerUnit: Double? {
        switch unit {
        case "g": return 1
        case "mg": return 0.001
        case "µg": return 0.000_001
        default: return nil
        }
    }

    /// Referenzmenge für die Tageszufuhr eines Erwachsenen laut EU-Lebensmittelinformationsverordnung
    /// (Anhang XIII). Für Ballaststoffe gibt es dort keine – hier gilt der DGE-Orientierungswert von 30 g.
    var reference: Double {
        switch self {
        case .kcal: return 2000
        case .protein: return 50
        case .carbs: return 260
        case .sugar: return 90
        case .fat: return 70
        case .saturatedFat: return 20
        case .fiber: return 30
        case .salt: return 6
        case .vitaminA: return 800
        case .vitaminD: return 5
        case .vitaminE: return 12
        case .vitaminK: return 75
        case .vitaminC: return 80
        case .vitaminB1: return 1.1
        case .vitaminB2: return 1.4
        case .niacin: return 16
        case .vitaminB6: return 1.4
        case .folate: return 200
        case .vitaminB12: return 2.5
        case .potassium: return 2000
        case .calcium: return 800
        case .magnesium: return 375
        case .phosphorus: return 700
        case .iron: return 14
        case .zinc: return 10
        case .iodine: return 150
        case .selenium: return 55
        }
    }

    static var macros: [NutrientKey] { allCases.filter { $0.group == .macro } }
    static var vitamins: [NutrientKey] { allCases.filter { $0.group == .vitamin } }
    static var minerals: [NutrientKey] { allCases.filter { $0.group == .mineral } }
    static var micros: [NutrientKey] { allCases.filter { $0.group != .macro } }
}

/// Nährwerte als Schlüssel → Wert (fehlender Schlüssel = unbekannt, nicht 0).
struct NutrientValues: Codable, Hashable {
    var values: [String: Double] = [:]

    init() {}

    subscript(key: NutrientKey) -> Double? {
        get { values[key.rawValue] }
        set { values[key.rawValue] = newValue }
    }

    var isEmpty: Bool { values.isEmpty }

    /// Anzahl bekannter Werte einer Gruppe
    func count(in keys: [NutrientKey]) -> Int {
        keys.filter { self[$0] != nil }.count
    }

    /// Fehlende Werte aus `other` ergänzen, vorhandene behalten.
    func filling(from other: NutrientValues) -> NutrientValues {
        var result = self
        for (key, value) in other.values where result.values[key] == nil {
            result.values[key] = value
        }
        return result
    }

    /// Werte aus `other` haben Vorrang, sonst bleiben die eigenen.
    func overriding(with other: NutrientValues) -> NutrientValues {
        var result = self
        for (key, value) in other.values {
            result.values[key] = value
        }
        return result
    }
}

// MARK: - Einkaufskategorien

/// Abteilung im Supermarkt – bestimmt die Sortierung der Einkaufsliste.
enum ShoppingCategory: String, CaseIterable, Codable, Identifiable {
    case produce = "obst_gemuese"
    case bakery = "brot"
    case dairy = "milch_eier"
    case meat = "fleisch_fisch"
    case frozen = "tiefkuehl"
    case dry = "trockenware"
    case canned = "konserven"
    case baking = "backen_suesses"
    case spices = "gewuerze_oele"
    case drinks = "getraenke"
    case snacks = "snacks"
    case household = "haushalt"
    case other = "sonstiges"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .produce: return "Obst & Gemüse"
        case .bakery: return "Brot & Backwaren"
        case .dairy: return "Milchprodukte & Eier"
        case .meat: return "Fleisch & Fisch"
        case .frozen: return "Tiefkühl"
        case .dry: return "Nudeln, Reis & Hülsenfrüchte"
        case .canned: return "Konserven & Gläser"
        case .baking: return "Backen & Süßes"
        case .spices: return "Gewürze, Öle & Soßen"
        case .drinks: return "Getränke"
        case .snacks: return "Snacks"
        case .household: return "Drogerie & Haushalt"
        case .other: return "Sonstiges"
        }
    }

    var symbol: String {
        switch self {
        case .produce: return "leaf"
        case .bakery: return "birthday.cake"
        case .dairy: return "cup.and.saucer"
        case .meat: return "fish"
        case .frozen: return "snowflake"
        case .dry: return "takeoutbag.and.cup.and.straw"
        case .canned: return "cylinder"
        case .baking: return "birthday.cake"
        case .spices: return "flame"
        case .drinks: return "waterbottle"
        case .snacks: return "popcorn"
        case .household: return "sparkles"
        case .other: return "bag"
        }
    }

    /// Erkennt die Kategorie aus freiem Text (Label, Schlüssel oder Stichwort).
    static func parse(_ text: String) -> ShoppingCategory? {
        let key = ImportText.normalize(text)
        guard !key.isEmpty else { return nil }
        for category in allCases where key == category.rawValue || key == ImportText.normalize(category.label) {
            return category
        }
        let keywords: [(ShoppingCategory, [String])] = [
            (.bakery, ["brot", "broetchen", "backwaren", "baeck"]),
            (.produce, ["obst", "gemuese", "frucht", "salat", "kraeuter"]),
            (.dairy, ["milch", "kaese", "joghurt", "quark", "eier", "kuehl", "molkerei"]),
            (.meat, ["fleisch", "fisch", "wurst", "gefluegel", "metzger"]),
            (.frozen, ["tiefkuehl", "tk", "gefroren"]),
            (.dry, ["nudel", "pasta", "reis", "huelsen", "getreide", "trocken", "flocken", "muesli"]),
            (.canned, ["konserv", "dose", "glas"]),
            (.baking, ["back", "suess", "mehl", "zucker"]),
            (.spices, ["gewuerz", "oel", "sosse", "sauce", "essig", "wuerz"]),
            (.drinks, ["getraenk", "saft", "wasser"]),
            (.snacks, ["snack", "knabber", "nuss", "nuesse"]),
            (.household, ["drogerie", "haushalt", "hygiene", "putz"])
        ]
        for (category, words) in keywords where words.contains(where: { key.contains($0) }) {
            return category
        }
        return nil
    }
}

// MARK: - Mengeneinheiten

enum IngredientUnit: String, CaseIterable, Codable, Identifiable {
    case g = "g"
    case kg = "kg"
    case ml = "ml"
    case l = "l"
    case piece = "stueck"
    case tablespoon = "el"
    case teaspoon = "tl"
    case pinch = "prise"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .g: return "g"
        case .kg: return "kg"
        case .ml: return "ml"
        case .l: return "l"
        case .piece: return "Stück"
        case .tablespoon: return "EL"
        case .teaspoon: return "TL"
        case .pinch: return "Prise"
        }
    }

    func label(for amount: Double) -> String {
        self == .pinch && amount > 1 ? "Prisen" : label
    }

    /// Umrechnung in Gramm bzw. Milliliter (1 ml wird wie 1 g gerechnet). Stück: nil – hängt vom Lebensmittel ab.
    var baseFactor: Double? {
        switch self {
        case .g, .ml: return 1
        case .kg, .l: return 1000
        case .tablespoon: return 15
        case .teaspoon: return 5
        case .pinch: return 0.5
        case .piece: return nil
        }
    }

    /// Mengen in Stück, EL, TL und Prisen werden als Brüche angezeigt (½, ¼ …).
    var usesFractions: Bool {
        switch self {
        case .piece, .tablespoon, .teaspoon, .pinch: return true
        default: return false
        }
    }

    static func parse(_ text: String) -> IngredientUnit? {
        let key = ImportText.normalize(text)
        switch key {
        case "g", "gr", "gramm", "gram", "grams": return .g
        case "kg", "kilo", "kilogramm", "kilogram": return .kg
        case "ml", "milliliter", "millilitre": return .ml
        case "l", "liter", "litre": return .l
        case "stueck", "stk", "st", "x", "stueckchen", "piece", "pieces", "pcs", "pc",
             "zehe", "zehen", "scheibe", "scheiben": return .piece
        case "el", "essloeffel", "essl", "tbsp", "tablespoon", "tablespoons": return .tablespoon
        case "tl", "teeloeffel", "teel", "tsp", "teaspoon", "teaspoons": return .teaspoon
        case "prise", "prisen", "pinch": return .pinch
        default: return nil
        }
    }
}

// MARK: - Zutat

struct RecipeIngredient: Codable, Hashable, Identifiable {
    var id: UUID
    var foodID: UUID
    /// Name beim Anlegen – wird nur angezeigt, falls das Lebensmittel fehlt.
    var name: String
    var amount: Double
    var unitRaw: String
    var note: String

    init(id: UUID = UUID(), foodID: UUID, name: String, amount: Double, unit: IngredientUnit, note: String = "") {
        self.id = id
        self.foodID = foodID
        self.name = name
        self.amount = amount
        self.unitRaw = unit.rawValue
        self.note = note
    }

    var unit: IngredientUnit {
        get { IngredientUnit(rawValue: unitRaw) ?? .g }
        set { unitRaw = newValue.rawValue }
    }
}

// MARK: - SwiftData-Modelle

/// Ein Lebensmittel mit Nährwerten pro 100 g (bzw. 100 ml bei Flüssigkeiten).
@Model
final class Food {
    var id: UUID = UUID()
    var name: String = ""
    var nutrientsData: Data = Data()
    /// Nährwerte beziehen sich auf 100 ml statt 100 g
    var isLiquid: Bool = false
    /// Gewicht eines Stücks in Gramm (für Mengen in „Stück“)
    var gramsPerPiece: Double?
    var categoryRaw: String = "sonstiges"
    /// „Hab ich immer da“ – kommt nicht automatisch auf die Einkaufsliste
    var isStaple: Bool = false
    /// Nährwerte sind geschätzt (z. B. von einem LLM)
    var isEstimated: Bool = false
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    init(id: UUID = UUID(), name: String, createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.updatedAt = createdAt
    }

    var nutrients: NutrientValues {
        get { JSONBlob.decode(NutrientValues.self, from: nutrientsData) ?? NutrientValues() }
        set { nutrientsData = JSONBlob.encode(newValue) }
    }

    var category: ShoppingCategory {
        get { ShoppingCategory(rawValue: categoryRaw) ?? .other }
        set { categoryRaw = newValue.rawValue }
    }

    /// „100 g“ bzw. „100 ml“
    var baseLabel: String { isLiquid ? "100 ml" : "100 g" }

    var facts: FoodFacts {
        FoodFacts(name: name, nutrients: nutrients, gramsPerPiece: gramsPerPiece, isEstimated: isEstimated)
    }
}

@Model
final class Recipe {
    var id: UUID = UUID()
    var name: String = ""
    var servings: Int = 1
    var minutes: Int?
    var ingredientsData: Data = Data()
    var steps: [String] = []
    var tags: [String] = []
    var notes: String = ""
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    init(id: UUID = UUID(), name: String, servings: Int = 1, createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.servings = servings
        self.createdAt = createdAt
        self.updatedAt = createdAt
    }

    var ingredients: [RecipeIngredient] {
        get { JSONBlob.decode([RecipeIngredient].self, from: ingredientsData) ?? [] }
        set { ingredientsData = JSONBlob.encode(newValue) }
    }
}

// MARK: - Namen vergleichen

enum FoodName {
    /// Vergleichsschlüssel: ohne Groß-/Kleinschreibung, Akzente und doppelte Leerzeichen.
    static func key(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Day.locale)
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    static func clean(_ name: String) -> String {
        name.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}
