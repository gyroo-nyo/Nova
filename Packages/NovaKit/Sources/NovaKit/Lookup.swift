import Foundation

/// The gold rate from free, keyless sources (gold-api.com and open.er-api.com).
/// Other questions open in Google AI Mode instead (see `Assistant`).
public enum Lookup {
    /// Gold spot price: dollars per troy ounce and rupees per 10 grams (24K, before duty and GST).
    public static func gold() async throws -> (usdPerOunce: Double, inrPer10g: Double) {
        async let gold = get(URL(string: "https://api.gold-api.com/price/XAU")!)
        async let fx = get(URL(string: "https://open.er-api.com/v6/latest/USD")!)
        let usd = (try JSONSerialization.jsonObject(with: try await gold) as? [String: Any])?["price"] as? Double
        let rates = (try JSONSerialization.jsonObject(with: try await fx) as? [String: Any])?["rates"] as? [String: Any]
        guard let usd, let inr = rates?["INR"] as? Double else { throw URLError(.cannotParseResponse) }
        return (usd, inrPer10g(usdPerOunce: usd, inrPerUSD: inr))
    }

    static func inrPer10g(usdPerOunce: Double, inrPerUSD: Double) -> Double {
        usdPerOunce * inrPerUSD / 31.1035 * 10 // 31.1035 g in a troy ounce
    }

    private static func get(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 6)
        request.setValue("Nova/0.1 (macOS voice assistant)", forHTTPHeaderField: "User-Agent") // Wikipedia asks for one
        return try await URLSession.shared.data(for: request).0
    }
}
