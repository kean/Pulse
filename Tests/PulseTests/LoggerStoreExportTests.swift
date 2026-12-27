import Foundation
import XCTest
@testable import Pulse

final class LoggerStoreExportTests: XCTestCase {
    func testExportWhileStoringRequests() async throws {
        let directory = TemporaryDirectory()
        defer { directory.remove() }
        let store = try LoggerStore(
            storeURL: directory.url.appendingPathComponent("logs.pulse"),
            options: [.create, .synchronous]
        )
        defer { try? store.close() }

        @Sendable func record(_ index: Int) {
            let request = URLRequest(url: URL(string: "https://example.invalid/")!)
            store.storeRequest(request, response: nil, error: nil, data: Data("body-\(index)".utf8))
        }

        // Use distinct bodies so that each save adds a new blob during the copy.
        for index in 0..<300 {
            record(index)
        }
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                for index in 300..<1300 {
                    guard !Task.isCancelled else { return }
                    record(index)
                }
            }
            defer { group.cancelAll() }

            let filtered = LoggerStore.ExportOptions(sessions: [store.session.id])
            for (index, options) in [LoggerStore.ExportOptions(), filtered].enumerated() {
                let url = directory.url.appendingPathComponent("export-\(index).pulse")
                try await store.export(to: url, options: options)
                let document = try PulseDocument(documentURL: url)
                defer { try? document.close() }
                let hasDatabase = try document.context.performAndReturn {
                    let blobs = try document.context.fetch(PulseBlobEntity.self)
                    return blobs.contains { $0.key == "database" && !$0.data.isEmpty }
                }
                XCTAssertTrue(hasDatabase)
            }
        }
    }
}
