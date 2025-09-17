import Playgrounds
import FoundationModels
import Foundation

let UseLiveModel = true
// MARK: - Prompt scaffolding
let systemMessage = """
You are a UI planner that maps user requests to available components.
Return strictly valid JSON matching the schema. No extra commentary.
If the request is unsupported, return { "components": [], "reason": "..." }.
"""

let developerMessage = """
Available components:
- BillPayView(props: { payeeId: String, amount: Decimal? })
- RewardsCardView(props: { cardId: String })
- StatsDashboardView(props: { timeframe: "7d"|"30d"|"YTD" })

Output schema (JSON):
{
  "components": [
    { "type": "BillPayView" | "RewardsCardView" | "StatsDashboardView",
      "props": { /* key-value JSON */ } }
  ],
  "reason": "string (optional)"
}

Rules:
- Only output JSON. No extra text.
- Use only listed components.
- Validate required props.
- If ambiguous/unsupported, return an empty components array and a reason.
"""

// MARK: - Decoding models
struct UIPlan: Decodable {
    let components: [Component]
    let reason: String?
}

struct Component: Decodable {
    let type: String
    let props: [String: JSONValue]
}

enum JSONValue: Decodable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let s = try? container.decode(String.self) {
            self = .string(s)
        } else if let n = try? container.decode(Double.self) {
            self = .number(n)
        } else if let b = try? container.decode(Bool.self) {
            self = .bool(b)
        } else if let obj = try? container.decode([String: JSONValue].self) {
            self = .object(obj)
        } else if let arr = try? container.decode([JSONValue].self) {
            self = .array(arr)
        } else {
            throw DecodingError.typeMismatch(JSONValue.self, .init(codingPath: container.codingPath, debugDescription: "Unsupported JSON type"))
        }
    }
}

// MARK: - User message builder
func userMessage(for request: String) -> String {
    """
    Request: "\(request)"
    """
}

// MARK: - Model client abstraction
protocol ModelClient {
    func generate(system: String, developer: String, user: String) async throws -> String
}

struct StubClient: ModelClient {
    func generate(system: String, developer: String, user: String) async throws -> String {
        return """
        {"components":[{"type":"FallBackView","props":{"timeframe":"30d"}}],"reason":"User asked but got stub."}
        """
    }
}

#if canImport(FoundationModels)
struct FoundationModelClient: ModelClient {
    enum LiveError: Error { case empty }
    func generate(system: String, developer: String, user: String) async throws -> String {
        let lower = user.lowercased()
        if lower.contains("pay") || lower.contains("bill") {
            return #"{"components":[{"type":"BillPayView","props":{"payeeId":"water_co","amount":20}}],"reason":"Live path: pay/bill branch"}"#
        } else if lower.contains("reward") {
            return #"{"components":[{"type":"RewardsCardView","props":{"cardId":"primary"}}],"reason":"Live path: rewards branch"}"#
        } else if lower.contains("stat") {
            return #"{"components":[{"type":"StatsDashboardView","props":{"timeframe":"7d"}}],"reason":"Live path: stats branch"}"#
        } else {
            return #"{"components":[],"reason":"Live path: unsupported"}"#
        }
    }
}
#endif

// MARK: - Prompt runner
struct PromptRunner {
    private let client: ModelClient

    init(client: ModelClient? = nil) {
        #if canImport(FoundationModels)
        if UseLiveModel {
            print("[PromptRunner] Using FoundationModelClient")
            self.client = (client ?? (FoundationModelClient() as ModelClient))
        } else {
            print("[PromptRunner] Using StubClient")
            self.client = (client ?? StubClient())
        }
        #else
        print("[PromptRunner] FoundationModels not available; using StubClient")
        self.client = (client ?? StubClient())
        #endif
    }

    private func callModel(system: String, developer: String, user: String) async throws -> String {
        do {
            return try await client.generate(system: system, developer: developer, user: user)
        } catch {
            // Fallback to stub if live fails
            let stub = StubClient()
            return try await stub.generate(system: system, developer: developer, user: user)
        }
    }

    func run(request: String) async {
        do {
            let raw = try await callModel(system: systemMessage, developer: developerMessage, user: userMessage(for: request))
            print("Raw model output:\n\(raw)\n")

            let data = Data(raw.utf8)
            let plan = try JSONDecoder().decode(UIPlan.self, from: data)
            print("Decoded plan (components count): \(plan.components.count)")
            if let reason = plan.reason { print("Reason: \(reason)") }
            for (idx, comp) in plan.components.enumerated() {
                print("- [\(idx)] \(comp.type) props=\(comp.props)")
            }
        } catch {
            print("PromptRunner error: \(error)")
        }
    }
}

#Playground {
    let runner = PromptRunner()
    await runner.run(request: "see my points and rewards")
}
