import Foundation

/// Unidades de medida. Guarda-se sempre a forma canónica; `nil` quer dizer "unidades".
enum ItemUnit: String, CaseIterable, Identifiable {
    case kg, g, liter = "L", milliliter = "mL", pack = "pct.", box = "cx.", dozen = "dz."

    var id: String { rawValue }

    private var aliases: [String] {
        switch self {
        case .kg: ["kg", "kgs", "kilo", "kilos", "quilo", "quilos"]
        case .g: ["g", "gr", "grs", "grama", "gramas", "gram", "grams"]
        case .liter: ["l", "lt", "litro", "litros", "litre", "litres", "liter", "liters"]
        case .milliliter: ["ml"]
        case .pack: ["pct", "pcts", "pacote", "pacotes", "pack", "packs", "packet", "packets"]
        case .box: ["cx", "cxs", "caixa", "caixas", "box", "boxes"]
        case .dozen: ["dz", "duzia", "duzias", "dozen", "dozens"]
        }
    }

    /// Aceita o que a pessoa escreve e os valores guardados por versões anteriores ("ml", "cx").
    static func parse(_ raw: String) -> ItemUnit? {
        let text = raw.searchNormalized.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return allCases.first { $0.aliases.contains(text) }
    }

    static func isPiece(_ raw: String) -> Bool {
        ["un", "uns", "unidade", "unidades", "x"]
            .contains(raw.searchNormalized.trimmingCharacters(in: CharacterSet(charactersIn: ". ")))
    }

    var label: String {
        guard AppLanguage.isEnglish else { return rawValue }
        switch self {
        case .pack: return "pack"
        case .box: return "box"
        case .dozen: return "dozen"
        default: return rawValue
        }
    }

    /// Texto a mostrar para o que está guardado num artigo.
    static func label(for stored: String?) -> String? {
        guard let stored, !stored.isEmpty, !isPiece(stored) else { return nil }
        return parse(stored)?.label ?? stored
    }
}

/// Percebe o que se escreve à pressa: "2 kg batatas, leite, 6 ovos".
enum QuickAdd {
    /// Vários artigos separados por vírgula, ponto e vírgula ou mudança de linha.
    /// A vírgula entre algarismos é decimal ("1,5 L leite").
    static func parse(_ text: String, history: [String: ItemCategory] = [:]) -> [ItemFields] {
        split(text).compactMap { item($0, history: history) }
    }

    static func split(_ text: String) -> [String] {
        let chars = Array(text)
        var parts = [""]
        for (i, c) in chars.enumerated() {
            let isDecimal = c == "," && i > 0 && chars[i - 1].isNumber
                && i + 1 < chars.count && chars[i + 1].isNumber
            if c.isNewline || c == ";" || (c == "," && !isDecimal) {
                parts.append("")
            } else {
                parts[parts.count - 1].append(c)
            }
        }
        return parts.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    static func item(_ raw: String, history: [String: ItemCategory] = [:]) -> ItemFields? {
        let text = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !text.isEmpty else { return nil }
        // "Água mineral 1,5L" é mesmo o nome do produto.
        if let exact = CatalogData.exact(text) {
            return ItemFields(name: exact.displayName, category: exact.category)
        }

        var (name, quantity, unit) = measure(text)
        // "2 L" sem mais nada: não há produto, fica como foi escrito.
        if ItemUnit.parse(name) != nil || ItemUnit.isPiece(name) { (name, quantity, unit) = (text, nil, nil) }
        let category = history[Restock.key(name)] ?? CatalogData.category(for: name) ?? .outros
        let display = CatalogData.exact(name)?.displayName ?? name.prefix(1).uppercased() + name.dropFirst()
        return ItemFields(name: display, category: category, quantity: quantity, unit: unit?.rawValue)
    }

    /// Separa a quantidade do nome, esteja no início ou no fim.
    private static func measure(_ text: String) -> (name: String, quantity: String?, unit: ItemUnit?) {
        let number = #"(\d{1,4}(?:[.,]\d{1,3})?)"#
        if let m = text.wholeMatch(of: try! Regex("\(number)\\s*([\\p{L}]+\\.?)?\\s+(.+)", as: (Substring, Substring, Substring?, Substring).self)) {
            let word = m.output.2.map(String.init)
            if let word, let unit = ItemUnit.parse(word) {
                return (withoutOf(String(m.output.3)), String(m.output.1), unit)
            }
            if let word, ItemUnit.isPiece(word) {
                return (withoutOf(String(m.output.3)), String(m.output.1), nil)
            }
            // "2 pão saloio": a palavra a seguir ao número já é do nome. "7up lata" não leva espaço: é nome.
            let rest = text.dropFirst(m.output.1.count)
            if rest.first == " " {
                return (withoutOf(rest.trimmingCharacters(in: .whitespaces)), String(m.output.1), nil)
            }
            return (text, nil, nil)
        }
        if let m = text.wholeMatch(of: try! Regex("\(number) ([\\p{L}]+)", as: (Substring, Substring, Substring).self)),
           ItemUnit.parse(String(m.output.2)) == nil, !ItemUnit.isPiece(String(m.output.2)) {
            return (String(m.output.2), String(m.output.1), nil)
        }
        if let m = text.wholeMatch(of: try! Regex("(.+?)\\s+x?\(number)\\s*([\\p{L}]+\\.?)?", as: (Substring, Substring, Substring, Substring?).self)) {
            let name = String(m.output.1), quantity = String(m.output.2)
            guard let word = m.output.3.map(String.init) else {
                // Um número grande no fim costuma ser do nome ("Vinho 2020").
                return (Double(quantity.replacingOccurrences(of: ",", with: ".")) ?? 100) < 100
                    ? (name, quantity, nil) : (text, nil, nil)
            }
            if let unit = ItemUnit.parse(word) { return (name, quantity, unit) }
            if ItemUnit.isPiece(word) { return (name, quantity, nil) }
        }
        return (text, nil, nil)
    }

    /// "2 kg de batatas" → "batatas".
    private static func withoutOf(_ name: String) -> String {
        for prefix in ["de ", "of "] where name.lowercased().hasPrefix(prefix) && name.count > prefix.count {
            return String(name.dropFirst(prefix.count))
        }
        return name
    }
}
