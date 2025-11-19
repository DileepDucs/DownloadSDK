//
//  DownloadSession.swift
//  DownloadSDK
//
//  Created by Dileep Jaiswal on 19/11/25.
//

import Foundation

final class DownloadSession: NSObject, @unchecked Sendable, URLSessionDownloadDelegate {
    static let shared = DownloadSession()
    
    private let state = DownloadStateActor()
    private var session: URLSession!
    
    init(configuration: URLSessionConfiguration = .default) {
        self.session = URLSession(configuration: configuration)
    }
    
    override private init() {
        super.init()
        let config = URLSessionConfiguration.background(withIdentifier: "com.downloadsdk.bg")
        config.sessionSendsLaunchEvents = true
        session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }
    
    // Helper: find URLSessionDownloadTask for a UUID
    private func taskFor(id: UUID) async -> URLSessionDownloadTask? {
        // 1) get stored taskIdentifier from actor
        guard let taskId = await state.taskIdentifier(for: id) else { return nil }
        
        // 2) ask URLSession for its tasks (wrap callback into async)
        let tasks: [URLSessionTask] = await withCheckedContinuation { cont in
            session.getAllTasks { all in
                cont.resume(returning: all)
            }
        }
        
        return tasks
            .first(where: { $0.taskIdentifier == taskId })
            .flatMap { $0 as? URLSessionDownloadTask }
    }
    
    // MARK: Start
    func startDownload(url: URL, destination: URL) async throws -> UUID {
        let id = UUID()
        let task = session.downloadTask(with: url)
        await state.register(taskId: task.taskIdentifier, uuid: id, destination: destination)
        task.resume()
        return id
    }
    
    // MARK: Pause
    func pause(id: UUID) async throws -> Data? {
        guard let downloadTask = await taskFor(id: id) else { return nil }
        
        return try await withCheckedThrowingContinuation { continuation in
            downloadTask.cancel(byProducingResumeData: { resumeData in
                continuation.resume(returning: resumeData)
            })
        }
    }
    
    // MARK: Resume (from resumeData)
    func resume(resumeData: Data) async throws -> UUID {
        let id = UUID()
        let task = session.downloadTask(withResumeData: resumeData)
        await state.register(taskId: task.taskIdentifier, uuid: id, destination: URL(fileURLWithPath: "")) // adjust dest as needed
        task.resume()
        return id
    }
    
    // MARK: Cancel
    func cancel(id: UUID) async {
        guard let downloadTask = await taskFor(id: id) else { return }
        downloadTask.cancel()
        await state.finish(id: id)
    }
    
    // MARK: Progress stream
    func progressStream(id: UUID) -> AsyncStream<Double> {
        AsyncStream { continuation in
            Task { await state.setContinuation(id: id, continuation: continuation) }
        }
    }
    
    // MARK: URLSessionDownloadDelegate
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        
        guard totalBytesExpectedToWrite > 0 else { return }
        
        Task {
            guard let id = await state.id(for: downloadTask.taskIdentifier) else { return }
            let progress = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
            await state.updateProgress(id: id, progress: progress)
            await state.continuation(for: id)?.yield(progress)
        }
    }
    
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        
        Task {
            guard let id = await state.id(for: downloadTask.taskIdentifier),
                  let destination = await state.destination(for: id) else { return }
            
            // move file (handle errors in production)
            try? FileManager.default.removeItem(at: destination)
            try? FileManager.default.moveItem(at: location, to: destination)
            
            await state.finish(id: id)
        }
    }
}
