# DownloadSDK implementation deep dive

## 1. Problem and scope

The goal is a general-purpose download library that an application can use to download arbitrary binary files without keeping the entire contents in memory. The library's consumer supplies the source and a destination. Foundation's `URLSessionDownloadTask` writes downloaded data to a temporary file, which the library must safely move into the application's chosen storage.

A general-purpose SDK makes the transfer logic reusable across screens and applications. APIs such as a pause button or progress bar can stay at the application layer while the SDK owns networking and task metadata.

## 2. Public API and dependency boundary

The [public protocol](../Sources/DownloadSDK/DownloadSDKManager.swift) exposes five operations, which are implemented by the lightweight manager. Application code can depend on that protocol, making it possible for the application to provide its own mock implementation in unit tests.

Internally the manager forwards requests to `DownloadSession.shared`. The singleton shares a URLSession and actor across manager instances. This keeps a common task registry, but the fixed session also means that configuration and API injection for testing the actual SDK are currently limited.

Public models in [DownloadSDK.swift](../Sources/DownloadSDK/DownloadSDK.swift) define the shape of download metadata and possible state values. They are Codable, but the published implementation does not persist them or emit state transitions through the progress stream.

## 3. Initiating and identifying a download

The session generates a UUID for each download, creates a `URLSessionDownloadTask` and registers the Foundation task identifier, UUID and destination before calling `resume()`.

The UUID is the SDK's identifier. A URLSession task identifier is used to correlate a session delegate callback with the task. The actor keeps lookups in both directions, which allows the SDK to start multiple downloads of the same URL independently.

```mermaid
sequenceDiagram
    participant App as App
    participant Manager as DownloadSDKManager
    participant Session as DownloadSession
    participant State as DownloadStateActor
    participant Network as URLSession
    App->>Manager: start(url, destination)
    Manager->>Session: startDownload
    Session->>Network: downloadTask(with: URL)
    Session->>State: register(task ID, UUID, destination)
    Session->>Network: task.resume()
    Session-->>App: UUID
    Network-->>Session: didWriteData
    Session->>State: lookup UUID and continuation
    Session-->>App: yield progress (0...1 nominal)
```

## 4. Concurrency and state isolation

The [state actor](../Sources/DownloadSDK/DownloadStateActor.swift) owns dictionaries for:

| Map | Purpose |
| --- | --- |
| task identifier → UUID | Resolve delegate notifications |
| UUID → task identifier | Find a task to pause or cancel |
| UUID → destination URL | Look up the intended final file location |
| UUID → continuation | Forward progress updates to the subscriber |

Actors serialize access to this mutable metadata. The actor does not, by itself, limit network concurrency or make the full sequence of actor calls atomic. The session is marked `@unchecked Sendable`, which places responsibility on its implementation to ensure shared mutable state is safe.

The delegate callbacks launch Swift tasks to invoke actor methods. At present, scheduling may reorder callbacks or allow a progress subscription to be installed after a transfer has already begun. A single ordered event path, retained latest progress and explicit terminal events would improve this behavior.

## 5. Progress reporting

When the delegate provides a positive expected content length, the session computes:

```swift
let progress = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
```

The continuation yields the ratio into an `AsyncStream<Double>`. The application can convert it to a percentage and update the UI on the main actor. If the expected byte count is unknown, progress updates are skipped. A bytes-based or indeterminate representation would support such downloads.

The current implementation supports one registered continuation per UUID and does not buffer progress before subscriptions. Multiple observers, stream cancellation cleanup and terminal result delivery are additional design considerations.

## 6. Pause, resume and cancellation

| Operation | URLSession behavior | SDK consequence |
| --- | --- | --- |
| Pause | `cancel(byProducingResumeData:)` | An optional resume token is returned to the caller |
| Resume | `downloadTask(withResumeData:)` | The current implementation creates a new UUID with a placeholder destination |
| Cancel | `cancel()` | The SDK clears the active task mappings and finishes the stream |

A resume token is an opaque Foundation value. It may be unavailable, and its temporary data may become invalid. The app should retain a source URL and choose whether to restart the request if resume is unavailable.

To complete the SDK's resume feature, a durable record should retain the original destination and stable logical ID. Pausing should also consistently update the record and remove or retire the old task mapping.

## 7. Background transfers and relaunch

[DownloadSession.swift](../Sources/DownloadSDK/DownloadSession.swift) creates a background URLSession with the identifier `com.downloadsdk.bg` and enables launch events. The operating system can continue eligible background transfers while an iOS app is suspended or terminated by the system.

The actor's dictionaries, however, live only in memory. Recovering a user's download list after process termination requires persisting metadata and recreating the session under the same identifier, then reconnecting the OS tasks to the stored records. The host app must also integrate the appropriate background-session lifecycle callbacks. User force-quit can cancel background transfers.

For more information about platform lifecycle and resume behavior:

- [Apple: Downloading files in the background](https://developer.apple.com/documentation/foundation/downloading-files-in-the-background)
- [Apple: Pausing and resuming downloads](https://developer.apple.com/documentation/foundation/pausing-and-resuming-downloads)

## 8. File completion and failure handling

The completion delegate currently starts an asynchronous task, retrieves the destination and attempts to remove an existing file and move the temporary file. It then clears the state.

Foundation's temporary download file must be preserved before the delegate callback returns. Launching an unstructured task before performing the move risks using an expired temporary location. Swallowing errors with `try?` can also hide a failed move, including after an existing file has been removed.

A production implementation should take ownership of the temporary file during the callback, validate the response, perform a safe destination replacement and report success only after the final file is present. The task completion delegate should handle response, transport and cancellation errors and dispose of terminal bookkeeping.

## 9. Persistence and retry design

A future durable model could use a database or atomic file-backed store and include the logical UUID, request URL, destination, transfer state, resume data and retry metadata. Store the record before starting a task. Reconcile durable records with the background session's active tasks when the app launches.

A reasonable retry policy would distinguish transient connection or server errors from permanent failures; cap exponential backoff; and support cancellation. A fresh download is the fallback when resume data cannot be used. Concurrency limits should be configurable by the integrating application.

This section describes design work still to be implemented.

## 10. Verification plan

The current test target is a placeholder. Useful future tests include:

- Task registration keeps the forward and reverse lookup mappings consistent.
- Cancelling or finishing a task removes its destinations and progress observers.
- Response and file-system errors surface correctly.
- Pause returns optional resume data; resume restores the same logical download and destination.
- Unknown-length responses and progress emitted before a subscriber attaches are handled.
- Persistent records and system tasks can be reconciled after relaunch.

For unit tests of the SDK itself, inject a transport abstraction or a configurable foreground session. For background behavior and file delivery, use a controllable HTTP test endpoint and an iOS integration test. Such tests complement isolated actor and model tests.
