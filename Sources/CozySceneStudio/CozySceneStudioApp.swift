import AppKit
import CozySceneCore
import SwiftUI

@main
struct CozySceneStudioApp: App {
    @StateObject private var controller = StudioController()

    var body: some Scene {
        WindowGroup("CozyScene Studio") {
            StudioView(controller: controller)
                .frame(minWidth: 1160, minHeight: 760)
                .preferredColorScheme(.dark)
                .navigationSubtitle(CozySceneResources.appVersion)
                .onAppear {
                    NSApp.setActivationPolicy(.regular)
                    NSApp.activate(ignoringOtherApps: true)
                }
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified(showsTitle: true))
        .commands {
            CommandGroup(after: .appInfo) {
                Divider()
                Button("Check for Updates…") {
                    controller.showUpdateSheet = true
                }
                .keyboardShortcut("u", modifiers: [.command])
            }

            CommandGroup(after: .newItem) {
                Button("Open Scene Image…") {
                    controller.openImagePanel()
                }
                .keyboardShortcut("i", modifiers: [.command])

                Button("Import Voice / Audio Track…") {
                    controller.importCustomVoiceFile()
                }
                .keyboardShortcut("a", modifiers: [.command, .shift])

                Button("Import Subtitles (.srt)…") {
                    controller.importSRTFile()
                }

                Divider()

                Button("Open Project…") {
                    controller.openProjectJSON()
                }
                .keyboardShortcut("o", modifiers: [.command])

                Button("Save Project…") {
                    controller.saveProjectJSON()
                }
                .keyboardShortcut("s", modifiers: [.command])

                Divider()

                Button("Save Current Frame (PNG)…") {
                    controller.saveSnapshotPNG()
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])

                Button("Export Subtitles (.srt)…") {
                    controller.exportSRTFile()
                }

                Button("Export Video…") {
                    controller.showExportSheet = true
                }
                .keyboardShortcut("e", modifiers: [.command])
            }

            CommandMenu("Voice & Subs") {
                Button("Generate & Auto-Sync Voice to Subtitles") {
                    Task { await controller.synthesizeAndSyncVoice(autoAlignTiming: true) }
                }
                .keyboardShortcut("v", modifiers: [.command, .shift])

                Button("Fit Subtitles to Clip Duration") {
                    controller.fitSubtitlesToCurrentDuration()
                }

                Button("Add Subtitle Cue") {
                    controller.addSubtitleCue()
                }
            }

            CommandMenu("Presets") {
                ForEach(ScenePreset.allCases) { preset in
                    Button(preset.rawValue) {
                        controller.applyPreset(preset)
                    }
                }
                Divider()
                Button("Reset All Settings") {
                    controller.resetAll()
                }
            }
        }
    }
}
