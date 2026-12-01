import AppKit
import CozySceneCore
import SwiftUI

struct StudioView: View {
    @ObservedObject var controller: StudioController
    @State private var lastPaintPoint: CGPoint?

    var body: some View {
        VStack(spacing: 0) {
            HSplitView {
                // Left Sidebar: Scene Details & Layers
                sidebarView
                    .frame(minWidth: 190, idealWidth: 215, maxWidth: 260)

                // Center Viewport: Live Animated Canvas + Camera-Locked Hotspots
                viewportView
                    .frame(minWidth: 480, maxWidth: .infinity, maxHeight: .infinity)

                // Right Inspector: Granular Sliders, Voice Sync & Subtitle Editor
                InspectorView(controller: controller)
                    .frame(minWidth: 280, idealWidth: 320, maxWidth: 390)
            }

            Divider()

            // Bottom Multi-Track Video Timeline (with Live Voice Waveform & Subtitle Cues!)
            TimelineViewPanel(controller: controller)
                .frame(height: 252)

            Divider()

            // Bottom-Left Version Badge & Studio Status Bar
            bottomStatusBar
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
                Button {
                    Task { await controller.synthesizeAndSyncVoice(autoAlignTiming: true) }
                } label: {
                    Label("Sync Voice & Subs", systemImage: "waveform.badge.mic")
                }
                .disabled(controller.isSynthesizingVoice)
                .help("Synthesize spoken voice and auto-align subtitles & scene timeline")

                Toggle(isOn: $controller.showHotspots) {
                    Label("Scene Pins", systemImage: "mappin.and.ellipse")
                }

                Toggle(isOn: $controller.audioEnabled) {
                    Label(
                        controller.audioEnabled ? "Sound On" : "Sound Off",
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
                    project: $controller.project,
                    voiceTrack: controller.voiceTrack
                )
            }
        }
        .sheet(isPresented: $controller.showUpdateSheet) {
            UpdateSheetView(controller: controller)
        }
    }

    private var sidebarView: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text(CozySceneResources.appVersion)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.cyan)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Color.cyan.opacity(0.14), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.cyan.opacity(0.35), lineWidth: 1))
                Text("SCENE DETAILS")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.45))

            Divider()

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
    }

    private func isSectionEnabled(_ section: DetailSection) -> Bool {
        let p = controller.project
        switch section {
        case .roomItems:
            return RoomItemKind.allCases.contains { p.objectEdit(for: $0).hasVisualChanges } || !p.customObjects.isEmpty
        case .subtitles: return p.subtitlesEnabled || p.voiceEnabled
        case .rain: return p.rainEnabled
        case .lighting: return p.deskLampEnabled || p.bunnyLampEnabled
        case .steam: return p.mugSteamEnabled || p.mugEdit.enabled || p.mugCustomTextEnabled
        case .laptop: return p.laptopAnimEnabled || p.laptopCustomTextEnabled
        case .poster: return p.customPosterEnabled
        case .city: return p.apartmentLightsEnabled
        case .particles: return p.dustMotesEnabled
        case .camera: return p.cameraEnabled
        case .overlay: return p.overlayEnabled
        case .audio: return controller.audioEnabled
        case .color: return true
        }
    }

    private var canvasToolBar: some View {
        HStack(spacing: 8) {
            ForEach(CanvasEditTool.allCases) { tool in
                let active = controller.canvasTool == tool
                Button {
                    controller.canvasTool = tool
                    if tool != .select {
                        controller.selectedSection = .roomItems
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: tool.icon)
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(tool.rawValue)
                            .font(.system(size: 11, weight: active ? .semibold : .medium))
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .foregroundStyle(active ? Color.black : Color.primary)
                    .background(
                        active ? Color.cyan : Color(nsColor: .controlBackgroundColor),
                        in: Capsule()
                    )
                }
                .buttonStyle(.plain)
            }

            Divider().frame(height: 16)

            if controller.canvasTool == .magicPick {
                HStack(spacing: 6) {
                    Text("Tolerance \(Int((controller.magicTolerance * 100).rounded()))%")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Slider(value: $controller.magicTolerance, in: 0.05...0.55)
                        .frame(width: 90)
                        .controlSize(.small)
                    Text("Click ANY object on canvas")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.cyan)
                }
            } else if controller.canvasTool == .paintMask || controller.canvasTool == .eraseMask {
                HStack(spacing: 6) {
                    Text("Brush \(Int((controller.brushRadiusNorm * 1000).rounded()))px")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Slider(value: $controller.brushRadiusNorm, in: 0.008...0.085)
                        .frame(width: 90)
                        .controlSize(.small)
                    Text("Drag on canvas to \(controller.canvasTool == .eraseMask ? "erase" : "paint") \(controller.selectedObjectName())")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.cyan)
                        .lineLimit(1)
                }
            } else {
                Text("Click any pin or use Magic Pick / Paint Mask to edit ANY object")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            Toggle(isOn: $controller.showMaskOverlay) {
                Text("Show Mask")
                    .font(.system(size: 10.5, weight: .medium))
            }
            .toggleStyle(.checkbox)
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func inverseCameraNormalizedPoint(_ viewPoint: CGPoint, fitted: CGRect) -> CGPoint? {
        guard fitted.width > 1, fitted.height > 1 else { return nil }
        let vx = (viewPoint.x - fitted.minX) / fitted.width
        let vy = (viewPoint.y - fitted.minY) / fitted.height
        guard vx >= 0, vx <= 1, vy >= 0, vy <= 1 else { return nil }
        let cam = SceneRenderer.cameraParameters(project: controller.project, time: controller.currentTime)
        let nx = 0.5 + (vx - 0.5 - cam.panNormX) / max(0.01, cam.scale)
        let ny = 0.5 + (vy - 0.5 - cam.panNormY) / max(0.01, cam.scale)
        return CGPoint(x: max(0, min(1, nx)), y: max(0, min(1, ny)))
    }

    private var viewportView: some View {
        VStack(spacing: 0) {
            canvasToolBar
            Divider()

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

                            // Interactive Magic Pick / Brush Paint / Erase gesture surface
                            if controller.canvasTool != .select {
                                Color.clear
                                    .contentShape(Rectangle())
                                    .frame(width: fitted.width, height: fitted.height)
                                    .position(x: fitted.midX, y: fitted.midY)
                                    .gesture(
                                        DragGesture(minimumDistance: 0)
                                            .onChanged { value in
                                                // Convert local point inside fitted frame into container coordinates
                                                let absPt = CGPoint(
                                                    x: fitted.minX + value.location.x,
                                                    y: fitted.minY + value.location.y
                                                )
                                                guard let norm = inverseCameraNormalizedPoint(absPt, fitted: fitted) else { return }
                                                switch controller.canvasTool {
                                                case .select:
                                                    break
                                                case .magicPick:
                                                    if lastPaintPoint == nil {
                                                        lastPaintPoint = norm
                                                        controller.magicPickObject(at: norm)
                                                    }
                                                case .paintMask:
                                                    let prev = lastPaintPoint ?? norm
                                                    controller.paintMaskStroke(from: prev, to: norm, erase: false)
                                                    lastPaintPoint = norm
                                                case .eraseMask:
                                                    let prev = lastPaintPoint ?? norm
                                                    controller.paintMaskStroke(from: prev, to: norm, erase: true)
                                                    lastPaintPoint = norm
                                                }
                                            }
                                            .onEnded { _ in
                                                lastPaintPoint = nil
                                            }
                                    )
                            }

                            if controller.showHotspots && controller.canvasTool == .select {
                                ForEach(DetailSection.allCases) { section in
                                    if let norm = section.hotspot {
                                        let mapped = SceneRenderer.cameraTransformedNormalizedPoint(
                                            norm,
                                            project: controller.project,
                                            time: controller.currentTime
                                        )
                                        hotspotPin(for: section)
                                            .position(
                                                x: fitted.minX + mapped.x * fitted.width,
                                                y: fitted.minY + mapped.y * fitted.height
                                            )
                                    }
                                }

                                // Clickable Pins for ALL Built-In Room Objects
                                ForEach(RoomItemKind.allCases.filter { $0 != .mug }) { item in
                                    let mapped = SceneRenderer.cameraTransformedNormalizedPoint(
                                        item.hotspot,
                                        project: controller.project,
                                        time: controller.currentTime
                                    )
                                    roomItemPin(for: item)
                                        .position(
                                            x: fitted.minX + mapped.x * fitted.width,
                                            y: fitted.minY + mapped.y * fitted.height
                                        )
                                }

                                // Clickable Pins for ALL Custom Magic-Picked / Brushed / Floating Objects
                                ForEach(controller.project.customObjects) { layer in
                                    let mapped = SceneRenderer.cameraTransformedNormalizedPoint(
                                        CGPoint(
                                            x: layer.hotspot.x + layer.edit.offsetX,
                                            y: layer.hotspot.y + layer.edit.offsetY
                                        ),
                                        project: controller.project,
                                        time: controller.currentTime
                                    )
                                    customObjectPin(for: layer)
                                        .position(
                                            x: fitted.minX + mapped.x * fitted.width,
                                            y: fitted.minY + mapped.y * fitted.height
                                        )
                                }
                            }
                        }
                    }
                    .padding(14)
                } else {
                    ContentUnavailableView(
                        "No Scene Image Loaded",
                        systemImage: "photo",
                        description: Text("Click Open Image to load Cozy_Rainy_Night_Study_Room.png or any image to edit any object.")
                    )
                }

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
    }

    private func roomItemPin(for item: RoomItemKind) -> some View {
        let isSelected = controller.selectedSection == .roomItems && controller.selectedObjectTarget == .roomItem(item)
        let edit = controller.project.objectEdit(for: item)
        let fillCol: Color = isSelected ? .pink : (edit.hasVisualChanges ? edit.color.swiftUIColor.opacity(0.88) : Color.black.opacity(0.62))
        return Button {
            controller.selectedSection = .roomItems
            controller.selectedObjectTarget = .roomItem(item)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: item.icon)
                    .font(.system(size: 10, weight: .bold))
                if isSelected {
                    Text(item.rawValue)
                        .font(.system(size: 10, weight: .semibold))
                }
            }
            .padding(.horizontal, isSelected ? 8 : 6)
            .padding(.vertical, 5)
            .foregroundStyle(.white)
            .background(
                Capsule()
                    .fill(fillCol)
                    .overlay(Capsule().strokeBorder(.white.opacity(0.75), lineWidth: 1))
            )
            .shadow(radius: 4)
        }
        .buttonStyle(.plain)
        .help("Edit everything on \(item.rawValue)")
    }

    private func customObjectPin(for layer: CustomObjectLayer) -> some View {
        let isSelected = controller.selectedSection == .roomItems && controller.selectedObjectTarget == .custom(layer.id)
        let fillCol: Color = isSelected ? .cyan : Color.indigo.opacity(0.88)
        return Button {
            controller.selectedSection = .roomItems
            controller.selectedObjectTarget = .custom(layer.id)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: layer.maskPNGData == nil ? "textformat" : "wand.and.stars")
                    .font(.system(size: 10, weight: .bold))
                Text(layer.name)
                    .font(.system(size: 10, weight: .semibold))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .foregroundStyle(isSelected ? Color.black : Color.white)
            .background(
                Capsule()
                    .fill(fillCol)
                    .overlay(Capsule().strokeBorder(.white.opacity(0.85), lineWidth: 1))
            )
            .shadow(radius: 4)
        }
        .buttonStyle(.plain)
        .help("Edit custom object \(layer.name)")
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

    private var bottomStatusBar: some View {
        HStack(spacing: 8) {
            Text(CozySceneResources.appVersion)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(.cyan)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(Color.cyan.opacity(0.14), in: Capsule())
                .overlay(Capsule().strokeBorder(Color.cyan.opacity(0.35), lineWidth: 1))

            Text("CozyScene Studio")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)

            Button {
                controller.showUpdateSheet = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 10, weight: .semibold))
                    if let latest = controller.latestAvailableVersion {
                        Text("Update to \(latest)")
                    } else {
                        Text("Update")
                    }
                }
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(controller.latestAvailableVersion != nil ? Color.cyan : Color.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(
                    (controller.latestAvailableVersion != nil ? Color.cyan.opacity(0.16) : Color.secondary.opacity(0.12)),
                    in: Capsule()
                )
            }
            .buttonStyle(.plain)
            .help("Check for updates and install the latest version automatically (⌘U)")

            Spacer()

            Text("\(controller.project.fps) fps • Pixel-Exact Masks Active")
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
