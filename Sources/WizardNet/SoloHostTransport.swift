import Foundation

/// For a session that stays on this phone: nobody can find it or connect.
public final class SoloHostTransport: HostSessionTransport {
  public init() {}

  public var onEvent: (@Sendable (HostTransportEvent) -> Void)? {
    get { nil }
    set {}
  }

  public func start() throws {}
  public func restartListener() {}
  public func stop() {}
  public func send(_ envelope: WireEnvelope, to connectionIDs: [UUID]) throws {}
  public func close(connectionID: UUID) {}
}
