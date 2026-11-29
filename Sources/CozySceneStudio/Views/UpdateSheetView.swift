import AppKit
import CozySceneCore
import SwiftUI

struct UpdateSheetView: View {
    @ObservedObject var controller: StudioController
    @Environment(\.dismiss) private var dismiss

    @State private var isChecking = false
    @State private var isInstalling = false
    @State private var latestVersion: String?
    @State private var statusMessage: String = "Checking GitHub for the latest version…"
    @State private var progressStep: String = ""
    @State private var errorMessage: String?

    private var currentVersion: String { CozySceneResources.appVersion }

    private var hasNewerVersion: Bool {
        guard let latest = latestVersion else { return false }
        return AppUpdateHelper.isNewerVersion(latest, than: currentVersion)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(.cyan)
                VStack(alignment: .leading, spacing: 2) {
                    Text("CozyScene Studio Updater")
                        .font(.title3.bold())
                    Text("Pulls latest verified build directly from GitHub and relaunches.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            Divider()

            // Version comparison box
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("INSTALLED")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text(currentVersion)
                        .font(.system(size: 16, weight: .bold, design: .monospaced))
                        .foregroundStyle(.primary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: 4) {
                    Text("LATEST ON GITHUB")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                    if isChecking {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text("Checking…").font(.caption).foregroundStyle(.secondary)
                        }
                    } else if let latest = latestVersion {
                        Text(latest)
                            .font(.system(size: 16, weight: .bold, design: .monospaced))
                            .foregroundStyle(hasNewerVersion ? .cyan : .green)
                    } else {
                        Text("—")
                            .font(.system(size: 16, weight: .bold, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
            }

            // Live status & progress
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    if isInstalling {
                        ProgressView().controlSize(.small)
                    } else if errorMessage != nil {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    } else if hasNewerVersion {
                        Image(systemName: "sparkles").foregroundStyle(.cyan)
                    } else if latestVersion != nil {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    }
                    Text(errorMessage ?? statusMessage)
                        .font(.callout)
                        .foregroundStyle(errorMessage != nil ? Color.orange : Color.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if isInstalling && !progressStep.isEmpty {
                    Text(progressStep)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .underPageBackgroundColor), in: RoundedRectangle(cornerRadius: 10))

            Divider()

            HStack {
                Button("Copy Terminal Command") {
                    let cmd = "rm -rf ~/Downloads/CozySceneStudio && git clone https://github.com/hlaingbwaraung/CozySceneStudio.git ~/Downloads/CozySceneStudio && cd ~/Downloads/CozySceneStudio && ./install_mac.sh"
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(cmd, forType: .string)
                    statusMessage = "Copied Terminal update command to clipboard."
                }
                .disabled(isInstalling)

                Spacer()

                Button("Check Again") {
                    Task { await checkNow() }
                }
                .disabled(isChecking || isInstalling)

                Button("Close") {
                    dismiss()
                }
                .disabled(isInstalling)

                Button(hasNewerVersion ? "Update & Relaunch" : "Reinstall Latest") {
                    Task { await installLatestAndRelaunch() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isInstalling)
            }
        }
        .padding(20)
        .frame(width: 510)
        .task {
            await checkNow()
        }
    }

    private func checkNow() async {
        isChecking = true
        errorMessage = nil
        statusMessage = "Checking GitHub for the latest version…"
        defer { isChecking = false }

        do {
            let latest = try await AppUpdateHelper.fetchLatestVersion()
            latestVersion = latest
            controller.latestAvailableVersion = AppUpdateHelper.isNewerVersion(latest, than: currentVersion) ? latest : nil
            if AppUpdateHelper.isNewerVersion(latest, than: currentVersion) {
                statusMessage = "New version \(latest) is available! Click \"Update & Relaunch\" to install automatically."
            } else {
                statusMessage = "You already have the latest version (\(currentVersion)). You can still click \"Reinstall Latest\" to rebuild cleanly."
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func installLatestAndRelaunch() async {
        isInstalling = true
        errorMessage = nil
        statusMessage = "1/3 Downloading latest CozyScene Studio from GitHub…"
        progressStep = "git clone --depth 1 \(AppUpdateHelper.repoURLString)"

        let tmpRoot = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("CozySceneStudio-update-\(UUID().uuidString)")
        let repoDir = tmpRoot.appendingPathComponent("repo")

        do {
            try FileManager.default.createDirectory(at: tmpRoot, withIntermediateDirectories: true)

            try await runProcess(
                executable: "/usr/bin/git",
                arguments: ["clone", "--depth", "1", AppUpdateHelper.repoURLString, repoDir.path],
                cwd: tmpRoot
            )

            statusMessage = "2/3 Compiling & packaging latest macOS app (takes ~45 seconds)…"
            progressStep = "swift build -c release + bundling pixel-exact Masks & AppIcon.icns"

            try await runProcess(
                executable: "/bin/bash",
                arguments: ["install_mac.sh"],
                cwd: repoDir,
                extraEnv: ["SKIP_INSTALL": "1"]
            )

            let builtApp = repoDir.appendingPathComponent("CozySceneStudio.app")
            guard FileManager.default.fileExists(atPath: builtApp.path) else {
                throw NSError(
                    domain: "CozySceneUpdater",
                    code: 2,
                    userInfo: [NSLocalizedDescriptionKey: "Build finished but CozySceneStudio.app was not found."]
                )
            }

            statusMessage = "3/3 Installing into /Applications and relaunching…"
            progressStep = "Replacing /Applications/CozyScene Studio.app…"

            controller.stopAudio()

            let installDest = "/Applications/CozyScene Studio.app"
            let legacyDest = "/Applications/CozySceneStudio.app"
            let canWriteApps = FileManager.default.isWritableFile(atPath: "/Applications")

            if canWriteApps {
                let handoffScript = """
                #!/usr/bin/env bash
                sleep 0.9
                rm -rf "\(installDest)" "\(legacyDest)"
                cp -R "\(builtApp.path)" "\(installDest)"
                xattr -cr "\(installDest)" >/dev/null 2>&1 || true
                open -n "\(installDest)"
                rm -rf "\(tmpRoot.path)"
                """
                let scriptURL = tmpRoot.appendingPathComponent("finish_update.sh")
                try handoffScript.write(to: scriptURL, atomically: true, encoding: .utf8)
                try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

                let launcher = Process()
                launcher.executableURL = URL(fileURLWithPath: "/usr/bin/nohup")
                launcher.arguments = ["/bin/bash", scriptURL.path]
                launcher.standardOutput = FileHandle.nullDevice
                launcher.standardError = FileHandle.nullDevice
                try launcher.run()

                NSApp.terminate(nil)
            } else {
                // Non-admin account: hand off copy step to Terminal so macOS can prompt for sudo password
                let cmdScript = """
                #!/usr/bin/env bash
                set -e
                sleep 0.6
                echo "Finishing CozyScene Studio installation into /Applications..."
                sudo rm -rf "\(installDest)" "\(legacyDest)"
                sudo cp -R "\(builtApp.path)" "\(installDest)"
                sudo xattr -cr "\(installDest)" >/dev/null 2>&1 || true
                open -n "\(installDest)"
                rm -rf "\(tmpRoot.path)"
                """
                let cmdURL = tmpRoot.appendingPathComponent("finish_update.command")
                try cmdScript.write(to: cmdURL, atomically: true, encoding: .utf8)
                try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cmdURL.path)
                NSWorkspace.shared.open(cmdURL)
                NSApp.terminate(nil)
            }
        } catch {
            try? FileManager.default.removeItem(at: tmpRoot)
            isInstalling = false
            errorMessage = "Update failed: \(error.localizedDescription)"
        }
    }

    private func runProcess(
        executable: String,
        arguments: [String],
        cwd: URL,
        extraEnv: [String: String] = [:]
    ) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: executable)
                proc.arguments = arguments
                proc.currentDirectoryURL = cwd
                var env = ProcessInfo.processInfo.environment
                env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
                for (k, v) in extraEnv { env[k] = v }
                proc.environment = env

                let errPipe = Pipe()
                proc.standardOutput = errPipe
                proc.standardError = errPipe

                do {
                    try proc.run()
                    let outputData = errPipe.fileHandleForReading.readDataToEndOfFile()
                    proc.waitUntilExit()
                    if proc.terminationStatus == 0 {
                        continuation.resume()
                    } else {
                        let tail = String(data: outputData, encoding: .utf8)?
                            .split(separator: "\n").suffix(4).joined(separator: " | ") ?? "Exit code \(proc.terminationStatus)"
                        continuation.resume(throwing: NSError(
                            domain: "CozySceneUpdater",
                            code: Int(proc.terminationStatus),
                            userInfo: [NSLocalizedDescriptionKey: tail]
                        ))
                    }
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}
