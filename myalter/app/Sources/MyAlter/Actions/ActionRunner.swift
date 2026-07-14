// PHASE 1/2 — ActionRunner: sends the prompt + captured context to the local
// LiteLLM router (router/, default http://localhost:4000). Picks a model tier
// (light / fast / best) from the prompt shape, and switches to the vision path
// when the context carries a screenshot instead of text.
import Foundation

enum ModelTier: String {
    case light  // trivial rewrites, short answers — cheapest/local
    case fast   // everyday tasks
    case best   // long context, reasoning, vision
}

actor ActionRunner {
    static let shared = ActionRunner()

    private let routerURL = URL(
        string: ProcessInfo.processInfo.environment["MYALTER_ROUTER_URL"]
            ?? "http://localhost:4000/v1/chat/completions")!
    private let apiKey = ProcessInfo.processInfo.environment["MYALTER_ROUTER_KEY"] ?? "sk-myalter"

    func run(prompt: String, context: AppContext) async throws -> String {
        let tier = pickTier(prompt: prompt, context: context)
        let messages = buildMessages(prompt: prompt, context: context)

        var body: [String: Any] = [
            "model": tier.rawValue, // LiteLLM router aliases: light | fast | best
            "messages": messages,
        ]
        if context.screenshotPNG != nil {
            body["model"] = ModelTier.best.rawValue // vision requires the best tier
        }

        var request = URLRequest(url: routerURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.timeoutInterval = 120

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let detail = String(data: data, encoding: .utf8) ?? ""
            throw NSError(
                domain: "MyAlter", code: (response as? HTTPURLResponse)?.statusCode ?? -1,
                userInfo: [NSLocalizedDescriptionKey: "Router error: \(detail.prefix(300))"])
        }

        guard
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let choices = json["choices"] as? [[String: Any]],
            let message = choices.first?["message"] as? [String: Any],
            let content = message["content"] as? String
        else {
            throw NSError(
                domain: "MyAlter", code: -2,
                userInfo: [NSLocalizedDescriptionKey: "Unexpected router response shape"])
        }
        return content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Tier selection

    private func pickTier(prompt: String, context: AppContext) -> ModelTier {
        if context.screenshotPNG != nil { return .best }
        let contextSize = context.visibleText.count + context.selectedText.count
        if contextSize > 8_000 || prompt.count > 1_000 { return .best }
        let heavyMarkers = ["explain", "analyze", "refactor", "review", "plan", "why"]
        if heavyMarkers.contains(where: { prompt.lowercased().contains($0) }) { return .fast }
        return .light
    }

    // MARK: - Message construction

    private func buildMessages(prompt: String, context: AppContext) -> [[String: Any]] {
        var system = "You are MyAlter, a concise macOS copilot. Answer directly; "
            + "when asked to rewrite or draft, output ONLY the final text so it can be "
            + "inserted verbatim."

        if !context.windowTitle.isEmpty {
            system += "\nThe user is in: \(context.windowTitle)"
        }
        if !context.selectedText.isEmpty {
            system += "\n\nUser's current selection:\n\(context.selectedText)"
        } else if !context.visibleText.isEmpty {
            system += "\n\nVisible window text:\n\(context.visibleText)"
        }

        var messages: [[String: Any]] = [["role": "system", "content": system]]

        if let png = context.screenshotPNG {
            // Vision path: screenshot as an image content block (OpenAI format,
            // which LiteLLM translates for every provider).
            messages.append([
                "role": "user",
                "content": [
                    ["type": "text", "text": prompt],
                    [
                        "type": "image_url",
                        "image_url": [
                            "url": "data:image/png;base64,\(png.base64EncodedString())"
                        ],
                    ],
                ],
            ])
        } else {
            messages.append(["role": "user", "content": prompt])
        }
        return messages
    }
}
