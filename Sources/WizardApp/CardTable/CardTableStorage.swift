import Foundation
import os
import SwiftData
import WizardCardPlay
import WizardDomain
import WizardNet

private let storageLog = Logger(subsystem: "WizardBlockOfTruth", category: "CardTable")

/// The cards of a game that is being played, next to its score sheet (`GameSnapshotEntity`). Only the host's phone has
/// one, and it is gone when the game is over.
@Model
final class CardTableEntity {
  @Attribute(.unique) var gameID: UUID
  var recordJSON: Data

  init(gameID: UUID, recordJSON: Data) {
    self.gameID = gameID
    self.recordJSON = recordJSON
  }
}

@MainActor
struct CardTableStorage {
  struct Record: Codable, Equatable {
    var deal: Deal?
    var hostSeat: UUID?
  }

  let modelContext: ModelContext

  func record(gameID: UUID) -> Record? {
    entity(gameID: gameID).flatMap { try? JSONDecoder().decode(Record.self, from: $0.recordJSON) }
  }

  /// The table as it was left. Without cards that fit the score sheet, the open round is dealt again.
  func authority(for game: Game) throws -> CardTableAuthority {
    CardTableAuthority(table: try CardTable(game: game, deal: record(gameID: game.id)?.deal))
  }

  /// Playing goes on when this fails; then only the open round is lost when the app quits.
  func save(_ record: Record, gameID: UUID) {
    do {
      let json = try JSONEncoder().encode(record)
      if let entity = entity(gameID: gameID) {
        entity.recordJSON = json
      } else {
        modelContext.insert(CardTableEntity(gameID: gameID, recordJSON: json))
      }
      try modelContext.save()
    } catch {
      storageLog.error("Saving the cards failed: \(String(describing: error), privacy: .public)")
    }
  }

  func delete(gameID: UUID) {
    guard let entity = entity(gameID: gameID) else { return }
    modelContext.delete(entity)
    try? modelContext.save()
  }

  private func entity(gameID: UUID) -> CardTableEntity? {
    try? modelContext.fetch(FetchDescriptor<CardTableEntity>(predicate: #Predicate { $0.gameID == gameID })).first
  }
}
