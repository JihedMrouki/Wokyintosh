import Foundation
import CoreLocation

// MARK: - Weather Service

func fetchWeatherData() -> [String: Any] {
    var result: [String: Any] = [:]
    
    // Get location
    guard let location = getCurrentLocation() else {
        result["location"] = "Unknown"
        return result
    }
    
    // Fetch weather data
    guard let weather = fetchWeatherForLocation(location) else {
        result["location"] = "Unknown"
        return result
    }
    
    result["location"] = location
    result["temperatureC"] = weather.temperatureC
    result["temperatureF"] = weather.temperatureF
    result["condition"] = weather.condition
    result["humidity"] = weather.humidity
    result["windSpeedKmh"] = weather.windSpeedKmh
    result["timestamp"] = Date().toIso8601String()
    
    return result
}

func getCurrentLocation() -> String? {
    // Try to get location from UserDefaults
    if let location = UserDefaults.standard.string(forKey: "wokyintosh_location") {
        return location
    }
    
    // Default to user's current location (would need CoreLocation setup)
    return "San Francisco" // Default fallback
}

func fetchWeatherForLocation(_ location: String) -> (temperatureC: Double, temperatureF: Double, condition: String, humidity: Double, windSpeedKmh: Double)? {
    // TODO: Integrate with a real weather API
    // For now, return mock data based on location name
    
    // Parse location name for rough weather estimation
    let isRaining = location.contains("Rain") || location.contains("Storm")
    let isSunny = location.contains("Sun") || location.contains("Clear")
    let isCloudy = location.contains("Cloud") || location.contains("Overcast")
    
    let baseTemp = Double(location.split(separator: " ").first ?? "15").flatMap({ Double($0) }) ?? 15.0
    
    let temperatureC = isRaining ? baseTemp - 2.0 : isSunny ? baseTemp + 2.0 : baseTemp
    let temperatureF = temperatureC * 9.0 / 5.0 + 32.0
    
    if isRaining {
        return (
            temperatureC: temperatureC,
            temperatureF: temperatureF,
            condition: "rainy",
            humidity: 85.0,
            windSpeedKmh: 20.0
        )
    } else if isSunny {
        return (
            temperatureC: temperatureC,
            temperatureF: temperatureF,
            condition: "sunny",
            humidity: 45.0,
            windSpeedKmh: 10.0
        )
    } else if isCloudy {
        return (
            temperatureC: temperatureC,
            temperatureF: temperatureF,
            condition: "cloudy",
            humidity: 65.0,
            windSpeedKmh: 15.0
        )
    } else {
        return (
            temperatureC: temperatureC,
            temperatureF: temperatureF,
            condition: "partly cloudy",
            humidity: 55.0,
            windSpeedKmh: 12.0
        )
    }
}

extension Date {
    func toIso8601String() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-ddTHH:mm:ssZ"
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter.string(from: self)
    }
}

func toJSON(_ data: [String: Any]) -> String {
    guard let jsonData = try? JSONSerialization.data(withJSONObject: data, options: [.prettyPrinted, .sortedKeys]),
          let jsonString = String(data: jsonData, encoding: .utf8) else {
        return "{}"
    }
    return jsonString
}

// MARK: - Entry Point

#if !SWIFT_PACKAGE
if #file != mainFilePath {
    print("WeatherService running in background")
} else {
    let data = fetchWeatherData()
    print(toJSON(data))
}
#endif
