// Logik-Tests ohne Simulator: werden in GitHub Actions mit swiftc für macOS gebaut und ausgeführt.
// Geprüft wird nur reine Logik (Import, Nährwerte, Formatierung) – keine Oberfläche.

import Foundation
import SwiftData

// Kommen in der App aus Models.swift und ExerciseStats.swift, die hier nicht mitgebaut werden.
struct SetValue {
    var weight: Double?
    var reps: Int?
}

extension Double {
    func rounded(toStep step: Double) -> Double {
        (self / step).rounded() * step
    }
}

var failures = 0
var checks = 0

func check(_ condition: Bool, _ message: String, line: Int = #line) {
    checks += 1
    if !condition {
        failures += 1
        print("FEHLER (Zeile \(line)): \(message)")
    }
}

func near(_ a: Double?, _ b: Double, tolerance: Double = 0.01) -> Bool {
    guard let a else { return false }
    return abs(a - b) <= tolerance
}

func parse(_ text: String, line: Int = #line) -> ImportBundle {
    do {
        return try RecipeImporter.parse(text)
    } catch {
        failures += 1
        print("FEHLER (Zeile \(line)): Import warf \(error.localizedDescription)")
        return ImportBundle()
    }
}

// SwiftData-Modelle brauchen einen Container
let container = try! ModelContainer(for: Food.self, Recipe.self,
                                    configurations: ModelConfiguration(isStoredInMemoryOnly: true))

// MARK: - Beispiel aus der Format-Beschreibung

let example = """
Hier ist dein Rezept:

```json
{
  "format": "alltag-rezept-1",
  "name": "Linsencurry",
  "portionen": 4,
  "minuten": 35,
  "tags": ["vegetarisch", "Meal Prep"],
  "zutaten": [
    {
      "name": "Rote Linsen", "menge": 250, "einheit": "g", "kategorie": "Nudeln, Reis & Hülsenfrüchte",
      "naehrwerte_100g": {"kcal": 340, "eiweiss_g": 24, "kohlenhydrate_g": 50, "fett_g": 1.5,
                          "ballaststoffe_g": 11, "eisen_mg": 7.5, "folat_ug": 200}
    },
    {
      "name": "Zwiebel", "menge": 1, "einheit": "Stück", "gramm_pro_stueck": 80, "kategorie": "Obst & Gemüse",
      "naehrwerte_100g": {"kcal": 40, "eiweiss_g": 1.2, "kohlenhydrate_g": 7.5, "fett_g": 0.1, "vitamin_c_mg": 7}
    },
    {
      "name": "Kokosmilch", "menge": 400, "einheit": "ml", "kategorie": "Konserven & Gläser",
      "naehrwerte_100ml": {"kcal": 180, "eiweiss_g": 1.5, "kohlenhydrate_g": 3, "fett_g": 18}
    },
    {"name": "Salz", "menge": 1, "einheit": "Prise", "immer_da": true, "kategorie": "Gewürze, Öle & Soßen"}
  ],
  "schritte": ["1. Zwiebel würfeln", "2) Linsen und Kokosmilch zugeben", "- 20 Minuten köcheln"]
}
```
Guten Appetit!
"""

let bundle = parse(example)
check(bundle.recipes.count == 1, "ein Rezept erwartet, erhalten: \(bundle.recipes.count)")
if let recipe = bundle.recipes.first {
    check(recipe.isValid, "Rezept sollte gültig sein: \(recipe.errors)")
    check(recipe.name == "Linsencurry", "Name")
    check(recipe.servings == 4, "Portionen")
    check(recipe.minutes == 35, "Minuten")
    check(recipe.tags == ["vegetarisch", "Meal Prep"], "Tags: \(recipe.tags)")
    check(recipe.ingredients.count == 4, "4 Zutaten")
    check(recipe.steps == ["Zwiebel würfeln", "Linsen und Kokosmilch zugeben", "20 Minuten köcheln"],
          "Nummerierung wird entfernt: \(recipe.steps)")
    check(recipe.ingredients.map { $0.unit } == [.g, .piece, .ml, .pinch], "Einheiten")
}
check(bundle.foods.count == 4, "4 Lebensmittel")
if let lentils = bundle.food(forKey: FoodName.key("rote linsen")) {
    check(near(lentils.nutrients[.kcal], 340), "kcal Linsen")
    check(near(lentils.nutrients[.folate], 200), "Folat Linsen")
    check(lentils.category == .dry, "Kategorie Linsen: \(String(describing: lentils.category))")
    check(lentils.isLiquid == false, "Linsen fest")
} else {
    check(false, "Linsen fehlen")
}
check(bundle.food(forKey: FoodName.key("Kokosmilch"))?.isLiquid == true, "Kokosmilch flüssig")
check(bundle.food(forKey: FoodName.key("Zwiebel"))?.gramsPerPiece == 80, "Stückgewicht Zwiebel")
check(bundle.food(forKey: FoodName.key("Salz"))?.isStaple == true, "Salz immer da")
check(bundle.warnings.isEmpty, "keine Warnungen erwartet: \(bundle.warnings)")

// MARK: - Nährwertberechnung

let items = bundle.recipes[0].ingredients.map { ingredient -> Nutrition.Item in
    let food = bundle.food(forKey: ingredient.foodKey)
    return Nutrition.Item(name: ingredient.foodName, amount: ingredient.amount, unit: ingredient.unit,
                          facts: food.map { FoodFacts(name: $0.name, nutrients: $0.nutrients,
                                                      gramsPerPiece: $0.gramsPerPiece, isEstimated: true) })
}
let total = Nutrition.summary(of: items)
// 250 g × 340 + 80 g × 40 + 400 ml × 180  (Salz: keine Nährwerte, vernachlässigbar)
check(near(total.kcal, 850 + 32 + 720), "kcal gesamt: \(String(describing: total.kcal))")
check(near(total.values[.protein], 60 + 0.96 + 6), "Eiweiß gesamt")
check(near(total.values[.iron], 18.75), "Eisen nur aus Linsen")
check(total.incomplete.contains(.iron), "Eisen ist unvollständig (Zwiebel/Kokosmilch ohne Wert)")
check(!total.incomplete.contains(.kcal), "kcal ist vollständig")
check(total.withoutData.isEmpty, "Prise Salz zählt nicht als fehlende Daten: \(total.withoutData)")
check(total.unweighable.isEmpty, "alles wiegbar")
check(total.hasEstimates, "geschätzt")
let perServing = total.scaled(by: 0.25)
check(near(perServing.kcal, 400.5), "kcal pro Portion")

let noWeight = Nutrition.summary(of: [
    Nutrition.Item(name: "Ei", amount: 2, unit: .piece,
                   facts: FoodFacts(name: "Ei", nutrients: NutrientValues(), gramsPerPiece: nil, isEstimated: false))
])
check(noWeight.unweighable == ["Ei"], "Stück ohne Gewicht wird gemeldet")

// MARK: - Nachsichtiges Einlesen

let messy = """
[
  {
    “name”: “Porridge”,
    “portionen”: “1”,
    “zutaten”: [
      {“name”: “Haferflocken”, “menge”: “60”, “einheit”: “Gramm”, “naehrwerte_100g”: {“Energie (kJ)”: 1556, “Eiweiß (g)”: 13.5, “natrium_mg”: 400, “vitamin_c_ug”: 1000}},
      {“name”: “Milch”, “menge”: “1/4”, “einheit”: “L”},
      {“name”: “Honig”, “menge”: “1,5”, “einheit”: “TL”},
      {“name”: “Banane”, “menge”: “½”, “einheit”: “Stk.”},
    ],
    “zubereitung”: “1. Alles aufkochen\\n2. Ziehen lassen”,
  }
]
"""
let messyBundle = parse(messy)
if let porridge = messyBundle.recipes.first {
    check(porridge.isValid, "Porridge gültig: \(porridge.errors)")
    check(porridge.servings == 1, "Portionen als Text")
    check(porridge.ingredients.map { $0.unit } == [.g, .l, .teaspoon, .piece], "Einheiten-Aliasse: \(porridge.ingredients.map { $0.unit })")
    check(porridge.ingredients.map { $0.amount } == [60, 0.25, 1.5, 0.5], "Mengen: \(porridge.ingredients.map { $0.amount })")
    check(porridge.steps == ["Alles aufkochen", "Ziehen lassen"], "Schritte aus Text: \(porridge.steps)")
} else {
    check(false, "Porridge fehlt")
}
if let oats = messyBundle.food(forKey: FoodName.key("Haferflocken")) {
    check(near(oats.nutrients[.kcal], 1556 / 4.184, tolerance: 0.5), "kJ → kcal: \(String(describing: oats.nutrients[.kcal]))")
    check(near(oats.nutrients[.protein], 13.5), "Eiweiß (g)")
    check(near(oats.nutrients[.salt], 1.0), "Natrium → Salz: \(String(describing: oats.nutrients[.salt]))")
    check(near(oats.nutrients[.vitaminC], 1.0), "µg → mg: \(String(describing: oats.nutrients[.vitaminC]))")
} else {
    check(false, "Haferflocken fehlen")
}

// Fehler werden pro Rezept gemeldet, andere Rezepte bleiben gültig
let mixed = parse("""
{"rezepte": [
  {"name": "Gut", "portionen": 2, "zutaten": [{"name": "Reis", "menge": 150, "einheit": "g"}]},
  {"name": "Schlecht", "zutaten": [{"name": "Tomaten", "menge": 1, "einheit": "Dose"}, {"name": "Öl", "einheit": "EL"}]}
]}
""")
check(mixed.validRecipes.map { $0.name } == ["Gut"], "nur das gute Rezept ist gültig")
if let bad = mixed.recipes.first(where: { $0.name == "Schlecht" }) {
    check(bad.errors.count == 3, "3 Fehler (Portionen, Einheit, Menge): \(bad.errors)")
}
check(mixed.relevantFoods.map { $0.name } == ["Reis"], "nur Lebensmittel gültiger Rezepte: \(mixed.relevantFoods.map { $0.name })")

// Gleiche Zutat in zwei Rezepten wird zusammengeführt
let merged = parse("""
[
  {"name": "A", "portionen": 1, "zutaten": [{"name": "Zwiebel", "menge": 1, "einheit": "Stück"}]},
  {"name": "B", "portionen": 1, "zutaten": [{"name": "zwiebel ", "menge": 2, "einheit": "Stück", "gramm_pro_stueck": 80}]}
]
""")
check(merged.foods.count == 1, "Zwiebel nur einmal")
check(merged.foods.first?.gramsPerPiece == 80, "Angaben aus zweitem Vorkommen ergänzt")

// Nur Lebensmittel
let foodsOnly = parse("""
{"lebensmittel": [{"name": "Skyr", "kategorie": "Kühlregal", "naehrwerte_100g": {"kcal": 63, "eiweiss_g": 11}}]}
""")
check(foodsOnly.recipes.isEmpty && foodsOnly.foods.count == 1, "Lebensmittel ohne Rezept")
check(foodsOnly.foods.first?.category == .dairy, "Kühlregal → Milchprodukte")

// Unbekannte Nährwerte → Hinweis
let unknown = parse("""
{"name": "X", "portionen": 1, "zutaten": [{"name": "Y", "menge": 1, "einheit": "g", "naehrwerte_100g": {"kcal": 1, "omega3_g": 2}}]}
""")
check(unknown.warnings.contains { $0.contains("omega3_g") }, "Hinweis auf unbekannten Nährwert: \(unknown.warnings)")

// Kein JSON
do {
    _ = try RecipeImporter.parse("Leider kann ich das nicht.")
    check(false, "Text ohne JSON muss fehlschlagen")
} catch {
    check(error is ImportFailure, "ImportFailure erwartet")
}

// MARK: - Kategorien und Einheiten

check(ShoppingCategory.parse("Obst & Gemüse") == .produce, "Label Obst & Gemüse")
check(ShoppingCategory.parse("Brot & Backwaren") == .bakery, "Backwaren → Brot, nicht Backen")
check(ShoppingCategory.parse("Backen & Süßes") == .baking, "Backen & Süßes")
check(ShoppingCategory.parse("Tiefkühl") == .frozen, "Tiefkühl")
check(ShoppingCategory.parse("Gewürze, Öle & Soßen") == .spices, "Gewürze")
for category in ShoppingCategory.allCases {
    check(ShoppingCategory.parse(category.label) == category, "Label wird erkannt: \(category.label)")
}
check(IngredientUnit.parse("Esslöffel") == .tablespoon, "Esslöffel")
check(IngredientUnit.parse("Dose") == nil, "Dose ist keine erlaubte Einheit")

// MARK: - Formatierung

check(Fmt.amount(250, .g) == "250 g", "250 g: \(Fmt.amount(250, .g))")
check(Fmt.amount(1.5, .kg) == "1,5 kg", "1,5 kg: \(Fmt.amount(1.5, .kg))")
check(Fmt.amount(0.5, .piece) == "½ Stück", "½ Stück: \(Fmt.amount(0.5, .piece))")
check(Fmt.amount(1.25, .tablespoon) == "1¼ EL", "1¼ EL: \(Fmt.amount(1.25, .tablespoon))")
check(Fmt.amount(2, .pinch) == "2 Prisen", "2 Prisen: \(Fmt.amount(2, .pinch))")
check(Fmt.amount(7.25, .g) == "7,3 g" || Fmt.amount(7.25, .g) == "7,2 g", "kleine Grammzahl: \(Fmt.amount(7.25, .g))")
check(Fmt.nutrient(4.56, .iron) == "4,6 mg", "Eisen: \(Fmt.nutrient(4.56, .iron))")
check(Fmt.nutrient(519.6, .kcal) == "520 kcal", "kcal: \(Fmt.nutrient(519.6, .kcal))")

// MARK: - Export und erneuter Import

let context = ModelContext(container)
let lentilFood = Food(name: "Rote Linsen")
var lentilValues = NutrientValues()
lentilValues[.kcal] = 340
lentilValues[.protein] = 24
lentilFood.nutrients = lentilValues
lentilFood.category = .dry
context.insert(lentilFood)
let onion = Food(name: "Zwiebel")
onion.gramsPerPiece = 80
context.insert(onion)
let recipe = Recipe(name: "Linsensuppe", servings: 2)
recipe.ingredients = [
    RecipeIngredient(foodID: lentilFood.id, name: "Rote Linsen", amount: 200, unit: .g),
    RecipeIngredient(foodID: onion.id, name: "Zwiebel", amount: 1.5, unit: .piece, note: "fein gewürfelt")
]
recipe.steps = ["Kochen"]
recipe.minutes = 30
context.insert(recipe)

let exported = RecipeExporter.json(for: recipe, foods: Nutrition.foodMap([lentilFood, onion]))
let reimported = parse(exported)
if let again = reimported.recipes.first {
    check(again.isValid, "Export ist wieder importierbar: \(again.errors)")
    check(again.name == "Linsensuppe" && again.servings == 2 && again.minutes == 30, "Kopfdaten")
    check(again.ingredients.map { $0.amount } == [200, 1.5], "Mengen")
    check(again.ingredients.last?.note == "fein gewürfelt", "Hinweis")
    check(near(reimported.food(forKey: FoodName.key("Rote Linsen"))?.nutrients[.kcal], 340), "Nährwerte")
    check(reimported.food(forKey: FoodName.key("Zwiebel"))?.gramsPerPiece == 80, "Stückgewicht")
} else {
    check(false, "Export nicht lesbar:\n\(exported)")
}

// MARK: - Ergebnis

print("\(checks) Prüfungen, \(failures) Fehler")
exit(failures == 0 ? 0 : 1)
