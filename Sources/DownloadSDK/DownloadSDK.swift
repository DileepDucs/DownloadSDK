// The Swift Programming Language
// https://docs.swift.org/swift-book

import Foundation

public enum DownloadState: String, Codable {
    case queued, running, paused, completed, failed, cancelled
}

public struct DownloadInfo: Identifiable, Codable {
    public let id: UUID
    public let url: URL
    public var destination: URL
    public var progress: Double
    public var state: DownloadState
}
