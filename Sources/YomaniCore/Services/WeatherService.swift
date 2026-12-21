import Foundation

/// Fetches local weather via Open-Meteo (free, zero API key, privacy-friendly).
public enum WeatherService {
    private struct OpenMeteoResponse: Decodable {
        struct Current: Decodable {
            let temperature_2m: Double
            let weather_code: Int
            let is_day: Int?
        }
        let current: Current
    }

    public static func fetchCurrentWeather(latitude: Double, longitude: Double) async -> EntryWeather? {
        let urlString = String(
            format: "https://api.open-meteo.com/v1/forecast?latitude=%.4f&longitude=%.4f&current=temperature_2m,weather_code,is_day",
            latitude,
            longitude
        )
        guard let url = URL(string: urlString) else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 8

        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let decoded = try? JSONDecoder().decode(OpenMeteoResponse.self, from: data) else {
            return nil
        }

        let isDay = (decoded.current.is_day ?? 1) == 1
        let (condition, symbol) = mapWMOCode(decoded.current.weather_code, isDay: isDay)
        return EntryWeather(
            condition: condition,
            symbol: symbol,
            tempC: decoded.current.temperature_2m
        )
    }

    public static func mapWMOCode(_ code: Int, isDay: Bool) -> (condition: String, symbol: String) {
        switch code {
        case 0:
            return ("Clear", isDay ? "sun.max.fill" : "moon.stars.fill")
        case 1, 2:
            return ("Partly Cloudy", isDay ? "cloud.sun.fill" : "cloud.moon.fill")
        case 3:
            return ("Overcast", "cloud.fill")
        case 45, 48:
            return ("Foggy", "cloud.fog.fill")
        case 51, 53, 55, 56, 57:
            return ("Drizzle", "cloud.drizzle.fill")
        case 61, 63, 65, 66, 67:
            return ("Rain", "cloud.rain.fill")
        case 71, 73, 75, 77, 85, 86:
            return ("Snow", "cloud.snow.fill")
        case 80, 81, 82:
            return ("Showers", "cloud.heavyrain.fill")
        case 95, 96, 99:
            return ("Thunderstorm", "cloud.bolt.rain.fill")
        default:
            return ("Clear", isDay ? "sun.max.fill" : "moon.fill")
        }
    }
}
