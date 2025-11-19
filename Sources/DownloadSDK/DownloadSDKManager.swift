//
//  DownloadSDKManager.swift
//  DownloadSDK
//
//  Created by Dileep Jaiswal on 19/11/25.
//

import Foundation

public protocol DownloadSDKProtocol {
    func start(url: URL, to destination: URL) async throws -> UUID
    func pause(id: UUID) async throws -> Data?
    func resume(from data: Data) async throws -> UUID
    func cancel(id: UUID) async
    func progressStream(id: UUID) -> AsyncStream<Double>
}


public final class DownloadSDKManager: DownloadSDKProtocol {
    
    private let session = DownloadSession.shared
    
    public init() {}
    
    public func start(url: URL, to destination: URL) async throws -> UUID {
        try await session.startDownload(url: url, destination: destination)
    }
    
    public func pause(id: UUID) async throws -> Data? {
        try await session.pause(id: id)
    }
    
    public func resume(from data: Data) async throws -> UUID {
        try await session.resume(resumeData: data)
    }
    
    public func cancel(id: UUID) async {
        await session.cancel(id: id)
    }
    
    public func progressStream(id: UUID) -> AsyncStream<Double> {
        session.progressStream(id: id)
    }
}
