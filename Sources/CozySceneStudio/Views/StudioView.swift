import AppKit
import CozySceneCore
import SwiftUI

struct StudioView: View {
    @ObservedObject var controller: StudioController

    var body: some View {
        VStack(spacing: 0) {
            HSplitView {
                // Left Sidebar: Scene Details & Layers
                sidebarView
                    .frame(minWidth: 190, idealWidth: 215, maxWidth: 260)

                // Center Viewport: Live Animated Canvas + Interactive Hotspots
                viewportView
                    .frame(minWidth: 480, maxWidth: .infinity, maxHeight: .infinity)

                // Right Inspector: Granular Sliders & Editors
                InspectorView(
                    project: $controller.project,
                    selectedSection: controller.selectedSection,
                    audioEnabled: $controller.audioEnabled,
                    onResetSection: { controller.resetSelectedSection() },
                    onResetAll: { controller.resetAll() }
                )
                .frame(minWidth: 260, idealWidth: 295, maxWidth: 350)
            }

            Divider()

            // Bottom Multi-Track Video Timeline
            TimelineViewPanel(
                project: $controller.project,
                currentTime: Binding(
                    get: { controller.currentTime },
                    set: { controller.seek(to: $0) }
                ),
                isPlaying: $controller.isPlaying,
                onSelectSection: { controller.selectedSection = $0 },
                onSaveFrame: { controller.saveSnapshotPNG() }
            )
            .frame(height: 220)
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    controller.openImagePanel()
                } label: {
                    Label("Open Image", systemImage: "photo.badge.plus")
                }

                Menu {
                    ForEach(ScenePreset.allCases) { preset in
                        Button {
                            controller.applyPreset(preset)
                        } label: {
                            HStack {
                                Text(preset.rawValue)
                                if controller.activePresetName == preset.rawValue {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    Label(controller.activePresetName, systemImage: "wand.and.stars")
                }
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Toggle(isOn: $controller.showHotspots) {
                    Label("Scene Pins", systemImage: "mappin.and.ellipse")
                }

                Toggle(isOn: $controller.audioEnabled) {
                    Label(
                        controller.audioEnabled ? "Ambience On" : "Ambience Muted",
                        systemImage: controller.audioEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill"
                    )
                }

                Button {
                    controller.saveSnapshotPNG()
                } label: {
                    Label("Save Frame", systemImage: "camera.fill")
                }

                Button {
                    controller.showExportSheet = true
                } label: {
                    Label("Export Video", systemImage: "square.and.arrow.up.fill")
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .onDisappear {
            controller.stopAudio()
        }
        .sheet(isPresented: $controller.showExportSheet) {
            if let baseImage = controller.baseImage {
                ExportSheetView(
                    baseImage: baseImage,
                    project: $controller.project
                )
            }
        }
    }

    private var sidebarView: some View {
        List(DetailSection.allCases, selection: $controller.selectedSection) { section in
            HStack(spacing: 10) {
                Image(systemName: section.icon)
                    .foregroundStyle(section.accentColor)
                    .frame(width: 20)
                Text(section.rawValue)
                    .font(.subheadline)
                Spacer()
                if isSectionEnabled(section) == false {
                    Text("Off")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .tag(section)
        }
        .listStyle(.sidebar)
    }

    private func isSectionEnabled(_ section: DetailSection) -> Bool {
        let p = controller.project
        switch section {
        case .rain: return p.rainEnabled
        case .lighting: return p.deskLampEnabled || p.bunnyLampEnabled
        case .steam: return p.mugSteamEnabled
        case .laptop: return p.laptopAnimEnabled
        case .poster: return p.customPosterEnabled
        case .city: return p.apartmentLightsEnabled
        case .particles: return p.dustMotesEnabled
        case .camera: return p.cameraEnabled
        case .overlay: return p.overlayEnabled
        case .audio: return controller.audioEnabled
        case .color: return true
        }
    }

    private var viewportView: some View {
        ZStack {
            Color.black.opacity(0.92)

            if controller.baseImage != nil {
                GeometryReader { geo in
                    let fitted = aspectFitRect(in: geo.size, aspect: controller.imageAspectRatio)
                    ZStack(alignment: .topLeading) {
                        if let frameImage = controller.previewFrame {
                            Image(decorative: frameImage, scale: 1.0)
                                .resizable()
                                .frame(width: fitted.width, height: fitted.height)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .shadow(color: .black.opacity(0.55), radius: 18)
                                .position(x: fitted.midX, y: fitted.midY)
                        }

                        if controller.showHotspots {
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

            // Floating status toast
            if let toast = controller.statusToast {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 1))
                        .padding(.bottom, 16)
                }
                .transition(.opacity)
            }
        }
    }

    private func hotspotPin(for section: DetailSection) -> some View {
        let isSelected = controller.selectedSection == section
        return Button {
            controller.selectedSection = section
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
                    .fill(isSelected ? section.accentColor : Color.black.opacity(0.68))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.75), lineWidth: 1))
            )
            .shadow(radius: 4)
        }
        .buttonStyle(.plain)
        .help("Edit \(section.rawValue)")
    }

    private func aspectFitRect(in container: CGSize, aspect: CGFloat) -> CGRect {
        let safeAspect = max(0.25, aspect)
        let containerAspect = container.width / max(1, container.height)
        let size: CGSize
        if containerAspect > safeAspect {
            size = CGSize(width: container.height * safeAspect, height: container.height)
        } else {
            size = CGSize(width: container.width, height: container.width / safeAspect)
        }
        return CGRect(
            x: (container.width - size.width) * 0.5,
            y: (container.height - size.height) * 0.5,
            width: size.width,
            height: size.height
        )
    }
}
