import AppKit
import CozySceneCore
import SwiftUI

@main
struct CozySceneStudioApp: App {
    @StateObject private var controller = StudioController()

    var body: some Scene {
        WindowGroup("CozyScene Studio") {
            StudioView(controller: controller)
                .frame(minWidth: 1120, minHeight: 720)
                .preferredColorScheme(.dark)
                .onAppear {
                    NSApp.setActivationPolicy(.regular)
                    NSApp.activate(ignoringOtherApps: true)
                }
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified(showsTitle: true))
        .commands {
            CommandGroup(after: .newItem) {
                Button("Open Scene Image…") {
                    controller.openImagePanel()
                }
                .keyboardShortcut("i", modifiers: [.command])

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

                Button("Export Video…") {
                    controller.showExportSheet = true
                }
                .keyboardShortcut("e", modifiers: [.command])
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
