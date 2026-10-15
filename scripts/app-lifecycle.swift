import AppKit
import Foundation

// The updater may stop only our app at the exact managed installation path.
// It never scans for or removes application bundles elsewhere on the machine.
guard CommandLine.arguments.count == 3 else {
    fputs("Usage: app-lifecycle bundle-id managed-app-path\n", stderr)
    exit(1)
}
let identifier = CommandLine.arguments[1]
let managedURL = URL(fileURLWithPath: CommandLine.arguments[2]).resolvingSymlinksInPath().standardizedFileURL
let applications = NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
let managed = applications.filter { $0.bundleURL?.resolvingSymlinksInPath().standardizedFileURL == managedURL }
print("[lifecycle] managed_processes=\(managed.count) other_instances=\(applications.count - managed.count)")
for app in managed {
    print("[lifecycle] terminating pid=\(app.processIdentifier)")
    _ = app.terminate()
}
let deadline = Date().addingTimeInterval(5)
while managed.contains(where: { !$0.isTerminated }) && Date() < deadline {
    RunLoop.current.run(until: Date().addingTimeInterval(0.1))
}
for app in managed where !app.isTerminated {
    print("[lifecycle] forcing termination pid=\(app.processIdentifier)")
    _ = app.forceTerminate()
}
let forceDeadline = Date().addingTimeInterval(2)
while managed.contains(where: { !$0.isTerminated }) && Date() < forceDeadline {
    RunLoop.current.run(until: Date().addingTimeInterval(0.1))
}
guard managed.allSatisfy({ $0.isTerminated }) else {
    fputs("旧应用尚未退出，更新已停止，原应用保持不变。\n", stderr)
    exit(1)
}
for app in applications where !managed.contains(where: { $0.processIdentifier == app.processIdentifier }) {
    fputs("发现另一路径的同名应用：\(app.bundleURL?.path ?? "未知路径")；不会自动删除。\n", stderr)
}
