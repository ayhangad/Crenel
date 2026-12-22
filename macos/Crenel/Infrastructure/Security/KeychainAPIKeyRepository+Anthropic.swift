import Foundation

extension KeychainAPIKeyRepository {
    static let anthropicService = "\(servicePrefix).anthropic-api-key"
}

extension KeychainAPIKeyRepository {
    /// Deepgram meeting transcription key, kept apart from the ElevenLabs key.
    static let deepgramService = "\(servicePrefix).deepgram-api-key"
    /// The token outside agents send to read meetings.
    static let agentAccessService = "\(servicePrefix).agent-access-token"
}
