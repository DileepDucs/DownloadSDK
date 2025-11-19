//
//  DownloadStateActor.swift
//  DownloadSDK
//
//  Created by Dileep Jaiswal on 19/11/25.
//

import Foundation

actor DownloadStateActor {

    private var taskToId: [Int: UUID] = [:]
    private var idToTaskId: [UUID: Int] = [:]
    private var idToDestination: [UUID: URL] = [:]
    private var idToContinuation: [UUID: AsyncStream<Double>.Continuation] = [:]

    // register a newly-created task
    func register(taskId: Int, uuid: UUID, destination: URL) {
        taskToId[taskId] = uuid
        idToTaskId[uuid] = taskId
        idToDestination[uuid] = destination
    }

    func id(for taskIdentifier: Int) -> UUID? {
        taskToId[taskIdentifier]
    }

    func taskIdentifier(for id: UUID) -> Int? {
        idToTaskId[id]
    }

    func destination(for id: UUID) -> URL? {
        idToDestination[id]
    }

    func setContinuation(id: UUID, continuation: AsyncStream<Double>.Continuation) {
        idToContinuation[id] = continuation
    }

    func continuation(for id: UUID) -> AsyncStream<Double>.Continuation? {
        idToContinuation[id]
    }

    func finish(id: UUID) {
        if let taskId = idToTaskId[id] {
            taskToId[taskId] = nil
        }
        idToTaskId[id] = nil
        idToDestination[id] = nil
        idToContinuation[id]?.finish()
        idToContinuation[id] = nil
    }

    // optional: update progress value in internal model if you keep one
    func updateProgress(id: UUID, progress: Double) {
        // implement if you keep a progress store
    }
}
