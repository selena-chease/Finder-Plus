import Foundation
import SwiftUI

struct WeatherCity: Identifiable, Codable, Hashable {
    var name: String
    var country: String
    var latitude: Double
    var longitude: Double

    var id: String { "\(name)|\(country)|\(latitude)|\(longitude)" }
    var displayName: String { country.isEmpty ? name : "\(name), \(L10n.ui(country))" }

    static let presets: [WeatherCity] = [
        WeatherCity(name: "Budapest", country: "Hungary", latitude: 47.4979, longitude: 19.0402),
        WeatherCity(name: "London", country: "United Kingdom", latitude: 51.5072, longitude: -0.1276),
        WeatherCity(name: "New York", country: "United States", latitude: 40.7128, longitude: -74.0060),
        WeatherCity(name: "San Francisco", country: "United States", latitude: 37.7749, longitude: -122.4194),
        WeatherCity(name: "Paris", country: "France", latitude: 48.8566, longitude: 2.3522),
        WeatherCity(name: "Berlin", country: "Germany", latitude: 52.5200, longitude: 13.4050),
        WeatherCity(name: "Tokyo", country: "Japan", latitude: 35.6762, longitude: 139.6503),
        WeatherCity(name: "Sydney", country: "Australia", latitude: -33.8688, longitude: 151.2093),
    ]
}

struct WeatherSnapshot: Equatable {
    let temperature: Double
    let high: Double?
    let low: Double?
    let code: Int
    let isDay: Bool

    var symbol: String {
        switch code {
        case 0: return isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51, 53, 55, 56, 57: return "cloud.drizzle.fill"
        case 61, 63, 65, 66, 67, 80, 81, 82: return "cloud.rain.fill"
        case 71, 73, 75, 77, 85, 86: return "cloud.snow.fill"
        case 95, 96, 99: return "cloud.bolt.rain.fill"
        default: return "cloud.sun.fill"
        }
    }

    var condition: String {
        switch code {
        case 0: return "Clear Sky"
        case 1: return "Mostly Clear"
        case 2: return "Partly Cloudy"
        case 3: return "Overcast"
        case 45, 48: return "Foggy"
        case 51, 53, 55, 56, 57: return "Drizzle"
        case 61, 63, 65, 66, 67, 80, 81, 82: return "Rain"
        case 71, 73, 75, 77, 85, 86: return "Snow"
        case 95, 96, 99: return "Thunderstorm"
        default: return "Cloudy"
        }
    }

    var tint: Color {
        switch code {
        case 0, 1: return isDay ? Theme.yellow : Theme.accent
        case 2, 3, 45, 48: return Theme.teal
        case 51...67, 80...82: return Theme.blue
        case 71...77, 85, 86: return Color(hex: 0xC4E5FF)
        case 95...99: return Theme.orange
        default: return Theme.teal
        }
    }
}

enum WeatherService {
    private struct ForecastResponse: Decodable {
        struct Current: Decodable {
            let temperature_2m: Double
            let weather_code: Int
            let is_day: Int
        }
        struct Daily: Decodable {
            let temperature_2m_max: [Double]?
            let temperature_2m_min: [Double]?
        }
        let current: Current
        let daily: Daily?
    }

    private struct GeoResponse: Decodable {
        struct Item: Decodable {
            let name: String
            let country: String?
            let latitude: Double
            let longitude: Double
        }
        let results: [Item]?
    }

    static func fetch(for city: WeatherCity) async -> WeatherSnapshot? {
        let urlString = "https://api.open-meteo.com/v1/forecast?latitude=\(city.latitude)&longitude=\(city.longitude)&current=temperature_2m,weather_code,is_day&daily=temperature_2m_max,temperature_2m_min&timezone=auto&forecast_days=1"
        guard let url = URL(string: urlString),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let decoded = try? JSONDecoder().decode(ForecastResponse.self, from: data) else {
            return nil
        }
        return WeatherSnapshot(
            temperature: decoded.current.temperature_2m,
            high: decoded.daily?.temperature_2m_max?.first,
            low: decoded.daily?.temperature_2m_min?.first,
            code: decoded.current.weather_code,
            isDay: decoded.current.is_day == 1
        )
    }

    static func searchCities(_ query: String) async -> [WeatherCity] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2,
              let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://geocoding-api.open-meteo.com/v1/search?name=\(encoded)&count=6&language=en&format=json"),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let decoded = try? JSONDecoder().decode(GeoResponse.self, from: data) else {
            return []
        }
        return (decoded.results ?? []).map {
            WeatherCity(name: $0.name, country: $0.country ?? "", latitude: $0.latitude, longitude: $0.longitude)
        }
    }
}
