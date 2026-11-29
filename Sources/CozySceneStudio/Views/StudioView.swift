import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

struct StudioView: View {
    @Binding var project: SceneProject
    @Binding var showExportSheet: Bool

    @State private var baseImage: CGImage? = StudioView.loadDefaultImage()
    @State private var selectedSection: DetailSection = .rain
    @State private var isPlaying: Bool = true
    @State private var audioEnabled: Bool = false
    @State private var showHotspots: Bool = true
    @State private var currentTime: Double = 0.0
    @State private var lastTick: Date = .now

    private let renderer = SceneRenderer()
    private let audioEngine = AmbientAudioEngine()
    private let frameTimer = Timer.publish(every: 1.0 / 30.0, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            HSplitView {
                // Left Sidebar: Scene Details & Layers
                sidebarView
                    .frame(minWidth: 190, idealWidth: 215, maxWidth: 260)

                // Center Viewport: Live Animated 16:9 Canvas + Interactive Hotspots
                viewportView
                    .frame(minWidth: 480, maxWidth: .infinity, maxHeight: .infinity)

                // Right Inspector: Granular Sliders & Editors
                InspectorView(project: $project, selectedSection: selectedSection)
                    .frame(minWidth: 250, idealWidth: 290, maxWidth: 340)
            }

            Divider()

            // Bottom Multi-Track Video Timeline
            TimelineViewPanel(
                project: $project,
                currentTime: $currentTime,
                isPlaying: $isPlaying,
                onSelectSection: { selectedSection = $0 }
            )
            .frame(height: 195)
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    openImagePanel()
                } label: {
                    Label("Open Image", systemImage: "photo.badge.plus")
                }

                Menu {
                    ForEach(ScenePreset.allCases) { preset in
                        Button(preset.rawValue) {
                            preset.apply(to: &project)
                        }
                    }
                } label: {
                    Label("Mood Presets", systemImage: "wand.and.stars")
                }
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Toggle(isOn: $showHotspots) {
                    Label("Scene Pins", systemImage: "mappin.and.ellipse")
                }

                Toggle(isOn: $audioEnabled) {
                    Label(audioEnabled ? "Ambience On" : "Ambience Muted", systemImage: audioEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                }
                .onChange(of: audioEnabled) { _, on in
                    if on { audioEngine.start(project: project) }
                    else { audioEngine.stop() }
                }

                Button {
                    showExportSheet = true
                } label: {
                    Label("Export Video", systemImage: "square.and.arrow.up.fill")
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .onReceive(frameTimer) { now in
            let dt = min(0.1, max(0, now.timeIntervalSince(lastTick)))
            lastTick = now
            if isPlaying {
                currentTime = (currentTime + dt).truncatingRemainder(dividingBy: max(1.0, project.duration))
            }
        }
        .onChange(of: project) { _, updated in
            audioEngine.updateProject(updated)
        }
        .onDisappear {
            audioEngine.stop()
        }
        .sheet(isPresented: $showExportSheet) {
            if let baseImage {
                ExportSheetView(baseImage: baseImage, project: $project)
            }
        }
    }

    private var sidebarView: some View {
        List(DetailSection.allCases, selection: $selectedSection) { section in
            HStack(spacing: 10) {
                Image(systemName: section.icon)
                    .foregroundStyle(section.accentColor)
                    .frame(width: 20)
                Text(section.rawValue)
                    .font(.subheadline)
            }
            .tag(section)
        }
        .listStyle(.sidebar)
    }

    private var viewportView: some View {
        ZStack {
            Color.black.opacity(0.92)

            if let baseImage {
                let frameImage = renderer.renderFrame(
                    baseImage: baseImage,
                    project: project,
                    time: currentTime,
                    size: CGSize(width: 960, height: 540)
                )
                GeometryReader { geo in
                    let fitted = aspectFitRect(in: geo.size, aspect: 16.0 / 9.0)
                    ZStack(alignment: .topLeading) {
                        if let frameImage {
                            Image(decorative: frameImage, scale: 1.0)
                                .resizable()
                                .frame(width: fitted.width, height: fitted.height)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .shadow(color: .black.opacity(0.55), radius: 18)
                                .position(x: fitted.midX, y: fitted.midY)
                        }

                        if showHotspots {
                            ForEach(DetailSection.allCases) { section in
                                if let norm = section.hotspot {
                                    hotspotPin(for: section)
                                        .position(
                                            x: fitted.minX + norm.x * fitted.width,
                                            y: fitted.minY + norm.y * fitted.height
                                        )
                                }
                            }
                        }
                    }
                }
                .padding(16)
            } else {
                ContentUnavailableView(
                    "No Scene Image Loaded",
                    systemImage: "photo",
                    description: Text("Click Open Image to load Cozy_Rainy_Night_Study_Room.png or any room artwork.")
                )
            }
        }
    }

    private func hotspotPin(for section: DetailSection) -> some View {
        let isSelected = selectedSection == section
        return Button {
            selectedSection = section
        } label: {
            HStack(spacing: 4) {
                Image(systemName: section.icon)
                    .font(.system(size: 10, weight: .bold))
                if isSelected {
                    Text(section.rawValue)
                        .font(.system(size: 10, weight: .semibold))
                }
            }
            .padding(.horizontal, isSelected ? 8 : 6)
            .padding(.vertical, 5)
            .foregroundStyle(.white)
            .background(
                Capsule()
                    .fill(isSelected ? section.accentColor : Color.black.opacity(0.65))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.75), lineWidth: 1))
            )
            .shadow(radius: 4)
        }
        .buttonStyle(.plain)
    }

    private func aspectFitRect(in container: CGSize, aspect: CGFloat) -> CGRect {
        let containerAspect = container.width / max(1, container.height)
        let size: CGSize
        if containerAspect > aspect {
            size = CGSize(width: container.height * aspect, height: container.height)
        } else {
            size = CGSize(width: container.width, height: container.width / aspect)
        }
        return CGRect(
            x: (container.width - size.width) * 0.5,
            y: (container.height - size.height) * 0.5,
            width: size.width,
            height: size.height
        )
    }

    private func openImagePanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .png, .jpeg]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url,
           let nsImg = NSImage(contentsOf: url),
           let cgImg = nsImg.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            baseImage = cgImg
        }
    }

    private static func loadDefaultImage() -> CGImage? {
        let candidateURLs: [URL?] = [
            Bundle.main.url(forResource: "Cozy_Rainy_Night_Study_Room", withExtension: "png"),
            Bundle.module.url(forResource: "Cozy_Rainy_Night_Study_Room", withExtension: "png")
        ]
        for case let url? in candidateURLs {
            if let nsImg = NSImage(contentsOf: url),
               let cgImg = nsImg.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                return cgImg
            }
        }
        return nil
    }
}
