import Foundation

actor LLMProviderRegistry {
    private var providers: [LLMProviderID: any LLMProvider] = [:]

    func register(_ provider: any LLMProvider) {
        providers[provider.id] = provider
    }

    func provider(for id: LLMProviderID) -> (any LLMProvider)? {
        providers[id]
    }

    func providerOrThrow(for id: LLMProviderID) throws -> any LLMProvider {
        guard let p = providers[id] else {
            throw ProviderError.unsupported(detail: "no LLMProvider registered for \(id.rawValue)")
        }
        return p
    }
}
