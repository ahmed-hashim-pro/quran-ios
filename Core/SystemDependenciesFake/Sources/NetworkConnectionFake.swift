//
//  NetworkConnectionFake.swift
//

import Foundation
import SystemDependencies

public final class NetworkConnectionFake: NetworkConnection, @unchecked Sendable {
    // MARK: Lifecycle

    public init(onWiFi: Bool = true, connected: Bool = true) {
        self.onWiFi = onWiFi
        self.connected = connected
    }

    // MARK: Public

    public var onWiFi: Bool
    public var connected: Bool

    public func isOnWiFi() async -> Bool {
        onWiFi
    }

    public func isConnected() async -> Bool {
        connected
    }
}
