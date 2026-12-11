import Darwin
import Foundation
import LabsWebsiteCore
import XCTest
@testable import LabsDesign

/// WC20：假 pi 只在测试中使用，不运行本机模型或读取账号。
@MainActor
final class WC20PiAgentRunnerTests: XCTestCase {
    private let prompt = WebsiteAgentPrompt(system: "系统提示\n不要运行工具。", user: "{\"brief\":\"城市展览\"}")
    private let success = """
        printf '%s\\n' '{"type":"message_end","message":{"role":"assistant","model":"mock/model","content":[{"type":"text","text":"OK"}]}}'
        """

    private func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("wc20-mock-pi-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: folder) }
        return folder
    }

    private func script(_ body: String, at url: URL, interpreter: String = "/bin/sh") throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try ("#!\(interpreter)\nset -eu\n\(body)\n").write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
    }

    private func fakePi(_ body: String) throws -> (PiAgentRunner, URL) {
        let folder = try temporaryFolder()
        let binary = folder.appendingPathComponent("pi")
        try script(body, at: binary)
        return (PiAgentRunner(environment: ["PATH": "/usr/sbin", "WC20_OUTPUT": folder.path], candidates: [binary.path]), folder)
    }

    private func expectError(_ code: WebsiteAgentError.Code, _ reason: String? = nil,
                             operation: () async throws -> WebsiteAgentReply) async {
        do {
            _ = try await operation()
            XCTFail("预期失败：\(code)")
        } catch let error as WebsiteAgentError {
            XCTAssertEqual(error.code, code)
            if let reason { XCTAssertEqual(error.message, reason) }
        } catch { XCTFail("未按契约返回错误：\(error)") }
    }

    func testLatestAssistantAndExactInvocation() async throws {
        let (runner, folder) = try fakePi(#"""
            for arg; do printf '%s\0' "$arg"; done > "$WC20_OUTPUT/args"
            cat > "$WC20_OUTPUT/stdin"
            printf '%s' "$PATH" > "$WC20_OUTPUT/path"
            printf '%s' "$PWD" > "$WC20_OUTPUT/cwd"
            printf '%s\n' '不是 JSON' \
              '{"type":"message_end","message":{"role":"assistant","content":[{"type":"text","text":"旧回答"}]}}' \
              '{"type":"message_end","message":{"role":"assistant","model":"mock/latest","content":[{"type":"text","text":"第一段"},{"type":"thinking","text":"不可见"},{"type":"text","text":"第二段"}]}}' \
              '{"type":"message_end","message":{"role":"user","content":[{"type":"text","text":"不算回答"}]}}'
            """#)
        let model = "mock/provider:model_1.2-beta"
        // 大于管道容量，且末尾没有换行；脚本必须读到 EOF 才能继续。
        let prompt = WebsiteAgentPrompt(system: prompt.system, user: String(repeating: prompt.user, count: 4_000))
        let reply = try await runner.run(prompt, model: model, timeout: .seconds(5))
        XCTAssertEqual(reply, WebsiteAgentReply(text: "第一段\n第二段", model: "mock/latest"))
        func saved(_ name: String) throws -> String {
            try String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)
        }
        XCTAssertEqual(try saved("args").split(separator: "\0").map(String.init),
                       ["--print", "--mode", "json", "--no-session", "--no-tools", "--no-extensions", "--no-skills", "--no-mcp",
                        "--no-prompt-templates", "--no-context-files", "--no-themes", "--no-approve", "--offline", "--thinking", "off",
                        "--system-prompt", prompt.system, "--model", model])
        XCTAssertEqual(try saved("stdin"), prompt.user)
        XCTAssertEqual(try saved("path"), "\(folder.path):/usr/sbin:/usr/bin:/bin")
        let cwd = try saved("cwd")
        XCTAssertTrue(URL(fileURLWithPath: cwd).lastPathComponent.hasPrefix("labs-pi-"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: cwd), "工作目录在返回前清理")
    }

    func testDefaultModelAndFinalLineWithoutNewline() async throws {
        let (runner, _) = try fakePi(#"""
            [ "$#" -eq 17 ]
            printf '%s' '{"type":"message_end","message":{"role":"assistant","content":[{"type":"text","text":" OK "}]}}'
            """#)
        let reply = try await runner.run(prompt, model: nil, timeout: .seconds(5))
        XCTAssertEqual(reply, WebsiteAgentReply(text: "OK", model: "Pi"))
    }

    func testInvalidModelNeverStartsPi() async throws {
        let (runner, folder) = try fakePi("touch \"$WC20_OUTPUT/started\"")
        for model in ["mock model", "模型", "mock\n", String(repeating: "x", count: 181)] {
            await expectError(.invalidRequest, "模型名称无效。") {
                try await runner.run(prompt, model: model, timeout: .seconds(5))
            }
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("started").path))
    }

    func testLoginClassificationFromStderrAndAssistantError() async throws {
        let reason = "Pi 尚无可用模型或登录已失效。请先在 Pi 中配置模型并登录。"
        let (stderrRunner, _) = try fakePi("head -c 100000 /dev/zero >&2; printf 'No models available' >&2; exit 1")
        await expectError(.notSignedIn, reason) { try await stderrRunner.run(prompt, model: nil, timeout: .seconds(5)) }
        let (eventRunner, _) = try fakePi(#"""
            printf '%s\n' '{"type":"message_end","message":{"role":"assistant","errorMessage":"HTTP 401 Unauthorized"}}'
            """#)
        await expectError(.notSignedIn, reason) { try await eventRunner.run(prompt, model: nil, timeout: .seconds(5)) }
    }

    func testNonzeroExitOnlyUsesStderrTail() async throws {
        let (runner, _) = try fakePi("printf 'Missing credentials' >&2; head -c 8200 /dev/zero >&2; exit 9")
        await expectError(.failed, "Pi 未完成本次请求。请检查所选模型和网络连接。") {
            try await runner.run(prompt, model: nil, timeout: .seconds(5))
        }
    }

    func testEmptyFinalAnswerDoesNotUseEarlierReply() async throws {
        let (runner, _) = try fakePi(success + "\n" + #"""
            printf '%s\n' '{"type":"message_end","message":{"role":"assistant","content":[{"type":"text","text":"  "}]}}'
            """#)
        await expectError(.empty, "Pi 没有返回可读取的内容。") {
            try await runner.run(prompt, model: nil, timeout: .seconds(5))
        }
    }

    func testOversizedStdoutStopsBeforeTimeout() async throws {
        let (runner, folder) = try fakePi(watchProcess + "\nhead -c 2000001 /dev/zero\nexec sleep 30")
        await expectError(.failed, "Pi 返回内容太多，已停止本次生成。") {
            try await runner.run(prompt, model: nil, timeout: .seconds(5))
        }
        try assertStopped(in: folder)
    }

    private var watchProcess: String {
        #"printf '%s' "$PWD" > "$WC20_OUTPUT/cwd"; printf '%s\n' "$$" > "$WC20_OUTPUT/pid""#
    }

    private func assertStopped(in folder: URL, file: StaticString = #filePath, line: UInt = #line) throws {
        let contents = try String(contentsOf: folder.appendingPathComponent("pid"), encoding: .utf8)
        let pid = try XCTUnwrap(Int32(contents.trimmingCharacters(in: .newlines)), file: file, line: line)
        let status = kill(pid, 0)
        let signalError = errno
        XCTAssertEqual(status, -1, "pi 已退出", file: file, line: line)
        XCTAssertEqual(signalError, ESRCH, file: file, line: line)
        let cwd = try String(contentsOf: folder.appendingPathComponent("cwd"), encoding: .utf8)
        XCTAssertFalse(FileManager.default.fileExists(atPath: cwd), "清理工作目录", file: file, line: line)
    }

    func testTimeoutWhilePiDoesNotReadInput() async throws {
        let (runner, folder) = try fakePi(watchProcess + "\nexec sleep 30")
        let prompt = WebsiteAgentPrompt(system: prompt.system, user: String(repeating: "x", count: 200_000))
        await expectError(.timedOut, "Pi 生成超时。请检查模型连接后重试。") {
            try await runner.run(prompt, model: nil, timeout: .milliseconds(500))
        }
        try assertStopped(in: folder)
    }

    func testCancellationEscalatesForProcessIgnoringTerminate() async throws {
        let (runner, folder) = try fakePi("trap '' TERM\n" + watchProcess + "\nexec sleep 30")
        let clock = ContinuousClock()
        let task = Task { try await runner.run(prompt, model: nil, timeout: .seconds(10)) }
        defer { task.cancel() }
        let pidFile = folder.appendingPathComponent("pid")
        let deadline = clock.now + .seconds(3)
        while clock.now < deadline,
              (try? String(contentsOf: pidFile, encoding: .utf8).hasSuffix("\n")) != true {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: pidFile.path), "等脚本安装信号处理后再取消")
        let cancelledAt = clock.now
        task.cancel()
        await expectError(.cancelled, "已取消。") { try await task.value }
        let elapsed = clock.now - cancelledAt
        XCTAssertGreaterThanOrEqual(elapsed, .seconds(2))
        XCTAssertLessThan(elapsed, .seconds(5))
        try assertStopped(in: folder)
    }

    func testAlreadyCancelledDoesNotLaunch() async throws {
        let (runner, folder) = try fakePi("touch \"$WC20_OUTPUT/started\"")
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await runner.run(prompt, model: nil, timeout: .seconds(5))
        }
        await expectError(.cancelled, "已取消。") { try await task.value }
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("started").path))
    }

    func testNotInstalledRejectsRelativePathsAndDirectories() async throws {
        let folder = try temporaryFolder()
        let nonexecutable = folder.appendingPathComponent("pi")
        try Data().write(to: nonexecutable)
        let runner = PiAgentRunner(environment: [:], candidates: ["./pi", folder.path, nonexecutable.path])
        await expectError(.notInstalled, "没有找到本机 Pi。请先安装并登录 Pi，或为 Labs Design 配置 LABS_PI_BINARY。") {
            try await runner.run(prompt, model: nil, timeout: .seconds(5))
        }
    }

    func testLaunchFailure() async throws {
        let folder = try temporaryFolder()
        let binary = folder.appendingPathComponent("pi")
        try script(success, at: binary, interpreter: folder.appendingPathComponent("不存在").path)
        let runner = PiAgentRunner(environment: [:], candidates: [binary.path])
        await expectError(.failed, "无法启动本机 Pi。请检查 Pi 与 Node.js 的安装。") {
            try await runner.run(prompt, model: nil, timeout: .seconds(5))
        }
    }

    func testDiscoveryPrefersEnvironmentThenAbsolutePathAndLocalInstall() throws {
        let folder = try temporaryFolder()
        let configured = folder.appendingPathComponent("configured-pi")
        let fromPath = folder.appendingPathComponent("custom/bin/pi")
        let local = folder.appendingPathComponent(".local/bin/pi")
        for binary in [configured, fromPath, local] { try script(success, at: binary) }
        let envPath = "relative:.:\(fromPath.deletingLastPathComponent().path)"
        func resolved(_ override: String, _ path: String) throws -> URL {
            try PiAgentRunner(environment: ["LABS_PI_BINARY": override, "PATH": path], homeDirectory: folder).resolveBinary()
        }
        XCTAssertEqual(try resolved(configured.path, envPath).path, configured.path)
        XCTAssertEqual(try resolved("./configured-pi", envPath).path, fromPath.path)
        XCTAssertEqual(try resolved(folder.appendingPathComponent("missing").path, "").path, local.path)
    }

    func testNVMVersionSortingIsNumeric() throws {
        let folder = try temporaryFolder()
        let versions = ["v22.2.0", "v9.0.1", "v22.23.1", "v22.23.9", "v22.23.10", "latest", "v24.1.0-beta"]
            .map { folder.appendingPathComponent($0) }
        let expected = ["v22.23.10", "v22.23.9", "v22.23.1", "v22.2.0", "v9.0.1"]
            .map { folder.appendingPathComponent("\($0)/bin/pi").path }
        XCTAssertEqual(PiAgentRunner.nvmCandidates(versions), expected)
    }

    func testLivePiWhenRequested() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["LABS_WC20_LIVE"] == "1", "未启用真实 pi 冒烟")
        let root = (0..<7).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
        let record = root.appendingPathComponent("docs/evidence/WC20/真实 pi.md")
        let clock = ContinuousClock()
        let start = clock.now
        let reply: WebsiteAgentReply
        do {
            reply = try await PiAgentRunner().run(.init(system: "只回答 OK", user: "只回答 OK"), model: nil, timeout: .seconds(60))
        } catch let error as WebsiteAgentError {
            try "# WC20 · 真实 pi\n\n- 耗时：\(clock.now - start)\n- 结果：\(error.message)\n"
                .write(to: record, atomically: true, encoding: .utf8)
            throw error
        }
        let passed = reply.text == "OK"
        let model = reply.model.split(whereSeparator: \.isNewline).joined(separator: " ")
        try "# WC20 · 真实 pi\n\n- 模型：\(model)\n- 耗时：\(clock.now - start)\n- 结果：\(passed ? "通过" : "回答不是 OK")\n"
            .write(to: record, atomically: true, encoding: .utf8)
        XCTAssertTrue(passed, "预期只回答 OK")
    }
}
