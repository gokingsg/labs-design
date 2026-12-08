import Foundation
import LabsGraphCore
import LabsGraphRunner
import SwiftUI

/// Shared with the canvas publishing dialog and the task record route; view changes don't stop the queue.
@MainActor
final class AppsLibraryModel: ObservableObject {
    private static let live = AppsLibraryModel(root: CanvasDataDirectory.live, environment: .live(), records: .appDefault())
    static func appDefault() -> AppsLibraryModel {
        CanvasDataDirectory.isTesting ? AppsLibraryModel(root: nil, environment: .inert(), records: .appDefault()) : live
    }

    @Published private(set) var workflows: [PublishedWorkflow] = []
    @Published private(set) var jobs: [PublishedJob] = []
    @Published private(set) var workflowID: String?
    @Published private(set) var versionNumber: Int?
    @Published private(set) var jobID: String?
    @Published var inputs: [String: JSONValue] = [:]
    @Published var issue: String?
    @Published private(set) var submitting = false
    @Published private(set) var loading = false
    private let storage: Task<PublishedWorkflowStore, Error>?
    private let environment: CanvasRunEnvironment
    private let records: CanvasJobs

    init(root: URL?, environment: CanvasRunEnvironment, records: CanvasJobs) {
        self.environment = environment
        self.records = records
        storage = root.map { root in Task.detached { try PublishedWorkflowStore(root: root) } }
    }

    var selected: PublishedWorkflow? { workflows.first { $0.id == workflowID } }
    var version: PublishedVersion? { selected?.versions.first { $0.version == versionNumber } }
    var job: PublishedJob? { jobs.first { $0.id == jobID && $0.workflowId == workflowID && $0.version == versionNumber } }
    var projectID: String { environment.projectId() }
    var history: URL { environment.historyDirectory }

    func refresh() async {
        loading = true
        defer { loading = false }
        do {
            let storage = try await store()
            workflows = try await storage.list()
            jobs = try await storage.jobs()
            if workflowID == nil, let initial = workflows.first(where: { !$0.versions.isEmpty }) { select(initial) }
            else if versionNumber == nil, let initial = selected { select(initial) }
            else if jobID != nil, job == nil { issue = "找不到这次应用运行记录。" }
        } catch { issue = error.localizedDescription }
    }

    func select(_ workflow: PublishedWorkflow, version: Int? = nil) {
        workflowID = workflow.id
        versionNumber = version ?? workflow.versions.last?.version
        jobID = nil
        inputs = [:]
        issue = nil
    }

    func open(_ record: CanvasJob) {
        guard let app = record.app else { return }
        workflowID = app.id
        versionNumber = app.version
        jobID = record.id
        issue = nil
        inputs = [:]
    }

    func open(_ run: PublishedJob) {
        if run.workflowId != workflowID || run.version != versionNumber,
           let workflow = workflows.first(where: { $0.id == run.workflowId }) {
            select(workflow, version: run.version)
        }
        jobID = run.id
    }

    func publish(id: String?, name: String, description: String, graph: PublishedGraph) async throws -> PublishedVersion {
        let storage = try await store()
        let saved = try await storage.draft(id: id, name: name, description: description, graph: graph)
        let version = try await storage.publish(saved.id)
        workflows = try await storage.list()
        if let workflow = workflows.first(where: { $0.id == saved.id }) { select(workflow, version: version.version) }
        return version
    }

    @discardableResult func run(labsProject: String?, requestID: String = UUID().uuidString.lowercased()) async -> PublishedJob? {
        guard !submitting, let workflow = selected, let version else { return nil }
        submitting = true
        defer { submitting = false }
        issue = nil
        let alphaProject = projectID
        let context = RunContext(projectId: alphaProject, historyDirectory: history, alpha: environment.liveTransport(), credentials: environment.credentials())
        let identity = CanvasJob.App(id: workflow.id, name: workflow.name, version: version.version)
        let values = inputs
        do {
            let storage = try await store()
            let result = try await storage.submit(workflow: workflow.id, version: version.version, inputs: .object(values), requestId: requestID,
                                                  context: context, executors: environment.executors()) { event in
                await self.receive(event, app: identity, project: labsProject, alphaProject: alphaProject, version: version)
            }
            // Even a job interrupted before it starts must have a task-page entry.
            if result.status == .queued, records.record(result.id) == nil {
                register(result, app: identity, project: labsProject, alphaProject: alphaProject, version: version, captureArchive: false)
            }
            // Events may already have moved this job beyond queued before submit resumed on the main actor.
            if !jobs.contains(where: { $0.id == result.id }) { upsert(result) }
            if workflowID == workflow.id, versionNumber == version.version { jobID = result.id }
            return result
        } catch {
            issue = error.localizedDescription
            return nil
        }
    }

    private func receive(_ event: PublishedWorkflowStore.Event, app: CanvasJob.App, project: String?,
                         alphaProject: String, version: PublishedVersion) {
        switch event {
        case .started(let job):
            register(job, app: app, project: project, alphaProject: alphaProject, version: version, captureArchive: true)
            upsert(job)
        case .progress(let job): upsert(job)
        case .finished(let job, let outputs):
            if records.record(job.id) == nil {
                register(job, app: app, project: project, alphaProject: alphaProject, version: version, captureArchive: false)
            }
            let ok = job.status == .succeeded
            let failures = job.currentNode.flatMap { id in job.error.map { [RunFailure(nodeId: id, reason: $0)] } } ?? []
            records.finish(job.id, CanvasRunFinish(outputs: outputs, summary: RunSummary(ok: ok, total: job.totalNodes,
                failed: ok ? 0 : 1, review: outputs.values.filter { $0.status == .review }.count, skipped: 0,
                failures: failures, error: job.error)))
            upsert(job)
        }
    }

    private func register(_ job: PublishedJob, app: CanvasJob.App, project: String?, alphaProject: String,
                          version: PublishedVersion, captureArchive: Bool) {
        var document = version.document
        let nodes = Dictionary(document.nodes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        document.nodes = version.definition.order.compactMap { nodes[$0] }
        records.start(CanvasRunStart(mode: .live, nodeID: nil, document: document, alphaProject: alphaProject), project: project,
                      history: history, app: app, runID: job.id, mock: job.mock == true, captureArchive: captureArchive)
    }

    private func upsert(_ job: PublishedJob) {
        if let index = jobs.firstIndex(where: { $0.id == job.id }) { jobs[index] = job }
        else { jobs.insert(job, at: 0) }
    }

    private func store() async throws -> PublishedWorkflowStore {
        guard let storage else { throw GraphRuleError("应用库数据目录不可用。") }
        return try await storage.value
    }
}
