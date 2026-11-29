import Foundation

enum GeminiDefaults {
    /// Modelo por defecto. Los nombres cambian seguido: se puede cambiar en Ajustes.
    static let model = "gemini-3.5-flash"
}

enum GeminiError: LocalizedError {
    case noKey
    case http(status: Int, message: String)
    case blocked(String)
    case emptyResponse
    case badJSON

    var errorDescription: String? {
        switch self {
        case .noKey:
            return "Falta tu API key de Gemini. Pégala en Ajustes."
        case .http(let status, let message):
            switch status {
            case 400 where message.lowercased().contains("api key"):
                return "Gemini rechazó la API key. Revísala en Ajustes."
            case 400:
                return "Gemini rechazó la petición: \(message)"
            case 401, 403:
                return "Gemini no aceptó tu clave o no tiene permiso: \(message)"
            case 404:
                return "El modelo no está disponible para tu clave. Elige otro en Ajustes (Ver modelos disponibles)."
            case 429:
                return "Llegaste al límite del plan gratuito. Espera un minuto e inténtalo de nuevo."
            case 500...599:
                return "Gemini tiene problemas ahora mismo (\(status)). Inténtalo en un momento."
            default:
                return "Error \(status) de Gemini: \(message)"
            }
        case .blocked(let reason):
            return "Gemini no quiso responder (\(reason)). Prueba con otro pedido."
        case .emptyResponse:
            return "Gemini respondió vacío. Inténtalo de nuevo."
        case .badJSON:
            return "No pude entender la respuesta de Gemini. Inténtalo de nuevo."
        }
    }
}

/// Cliente mínimo para la API REST de Gemini (generateContent). La clave va en un encabezado,
/// no en la URL.
struct GeminiClient {
    let apiKey: String
    let model: String

    private static let base = "https://generativelanguage.googleapis.com/v1beta"

    private var modelPath: String {
        let m = model.trimmed
        return m.hasPrefix("models/") ? m : "models/\(m)"
    }

    // MARK: - Generar JSON

    /// Pide una respuesta en JSON que cumpla `schema` y devuelve el texto JSON.
    func generateJSON(system: String, user: String, schema: [String: Any],
                      temperature: Double = 0.8) async throws -> String {
        guard !apiKey.trimmed.isEmpty else { throw GeminiError.noKey }
        guard let url = URL(string: "\(GeminiClient.base)/\(modelPath):generateContent") else {
            throw GeminiError.badJSON
        }

        let body: [String: Any] = [
            "systemInstruction": ["parts": [["text": system]]],
            "contents": [["role": "user", "parts": [["text": user]]]],
            "generationConfig": [
                "temperature": temperature,
                "maxOutputTokens": 8192,
                "responseMimeType": "application/json",
                "responseSchema": schema
            ]
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 90
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey.trimmed, forHTTPHeaderField: "x-goog-api-key")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        try GeminiClient.check(response, data)

        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GeminiError.badJSON
        }
        if let feedback = root["promptFeedback"] as? [String: Any],
           let reason = feedback["blockReason"] as? String {
            throw GeminiError.blocked(reason)
        }
        guard let candidates = root["candidates"] as? [[String: Any]],
              let first = candidates.first else { throw GeminiError.emptyResponse }
        if let reason = first["finishReason"] as? String, reason == "SAFETY" || reason == "PROHIBITED_CONTENT" {
            throw GeminiError.blocked(reason)
        }
        let parts = (first["content"] as? [String: Any])?["parts"] as? [[String: Any]] ?? []
        // Los modelos con "pensamiento" pueden traer partes marcadas thought: se ignoran.
        let text = parts
            .filter { ($0["thought"] as? Bool) != true }
            .compactMap { $0["text"] as? String }
            .joined()
        guard !text.trimmed.isEmpty else { throw GeminiError.emptyResponse }
        return text
    }

    // MARK: - Modelos disponibles

    /// Lista los modelos Gemini que sirven para generar texto con esta clave.
    func listModels() async throws -> [String] {
        guard !apiKey.trimmed.isEmpty else { throw GeminiError.noKey }
        guard let url = URL(string: "\(GeminiClient.base)/models?pageSize=200") else { throw GeminiError.badJSON }
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.setValue(apiKey.trimmed, forHTTPHeaderField: "x-goog-api-key")

        let (data, response) = try await URLSession.shared.data(for: request)
        try GeminiClient.check(response, data)

        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = root["models"] as? [[String: Any]] else { throw GeminiError.badJSON }

        let excluded = ["tts", "image", "embedding", "live", "audio", "vision", "aqa", "robotics", "lyria", "veo", "imagen"]
        let names = models.compactMap { m -> String? in
            guard let name = m["name"] as? String,
                  let methods = m["supportedGenerationMethods"] as? [String],
                  methods.contains("generateContent") else { return nil }
            let short = name.replacingOccurrences(of: "models/", with: "")
            guard short.hasPrefix("gemini") else { return nil }
            if excluded.contains(where: { short.contains($0) }) { return nil }
            return short
        }
        return Array(Set(names)).sorted()
    }

    // MARK: - Utilidades

    private static func check(_ response: URLResponse, _ data: Data) throws {
        guard let http = response as? HTTPURLResponse else { throw GeminiError.badJSON }
        guard !(200..<300).contains(http.statusCode) else { return }
        var message = "sin detalle"
        if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let error = root["error"] as? [String: Any],
           let m = error["message"] as? String {
            message = m
        }
        throw GeminiError.http(status: http.statusCode, message: message)
    }
}
