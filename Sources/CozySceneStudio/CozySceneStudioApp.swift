import AppKit
import SwiftUI

@main
struct CozySceneStudioApp: App {
    @State private var project = SceneProject()
    @State private var showExportSheet = false

    var body: some Scene {
        WindowGroup("CozyScene Studio") {
            StudioView(project: $project, showExportSheet: $showExportSheet)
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
                Button("Export Video…") {
                    showExportSheet = true
                }
                .keyboardShortcut("e", modifiers: [.command])
            }
            CommandMenu("Presets") {
                ForEach(ScenePreset.allCases) { preset in
                    Button(preset.rawValue) {
                        preset.apply(to: &project)
                    }
                }
            }
        }
    }
}
