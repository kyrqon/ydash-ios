import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct CustomDashboardView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var cast: CastCoordinator
    @StateObject private var speedManager = SpeedLocationManager()
    @StateObject private var store = DashboardStore.shared
    @StateObject private var fontManager = CustomFontManager.shared

    @State private var selectedIDs: Set<UUID> = []
    @State private var isMultiSelect: Bool = false
    @State private var snapToGrid: Bool = true
    @State private var canvasZoom: CGFloat = 1.0
    @State private var lastZoom: CGFloat = 1.0
    @State private var dragStartPositions: [UUID: (Double, Double)] = [:]

    @State private var renderTimer: Timer?
    @State private var showsAddWidget = false
    @State private var showsTemplates = false
    @State private var showsLayers = false
    @State private var showsFontImporter = false
    @State private var showsLayoutImporter = false
    @State private var exportURL: URL?
    @State private var showsExportSheet = false
    @State private var bgPhotoItem: PhotosPickerItem?
    @State private var alertMessage: String?

    private var primarySelectedWidget: DashboardWidget? {
        guard let id = selectedIDs.first else { return nil }
        return store.layout.widgets.first(where: { $0.id == id })
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                previewCanvasContainer
                editorToolbar
                Divider()
                inspectorSection
            }
            .navigationTitle("自定义仪表编辑器")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        if cast.isLocalCasting {
                            stopDashboardCast()
                        } else {
                            startDashboardCast()
                        }
                    } label: {
                        Label(
                            cast.isLocalCasting ? "停投(\(cast.localSentFrames))" : "开始投屏",
                            systemImage: cast.isLocalCasting ? "stop.fill" : "play.fill"
                        )
                        .font(.subheadline.weight(.semibold))
                    }
                    .tint(cast.isLocalCasting ? .red : .blue)
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") {
                        stopDashboardCast()
                        dismiss()
                    }
                }
            }
            .sheet(isPresented: $showsAddWidget) { addWidgetSheet }
            .sheet(isPresented: $showsTemplates) { templateSheet }
            .sheet(isPresented: $showsLayers) { layersSheet }
            .fileImporter(
                isPresented: $showsFontImporter,
                allowedContentTypes: [UTType.font, UTType(filenameExtension: "ttf") ?? .data, UTType(filenameExtension: "otf") ?? .data],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let url = urls.first {
                    fontManager.importFont(from: url)
                    if let err = fontManager.lastError {
                        alertMessage = err
                    }
                }
            }
            .fileImporter(
                isPresented: $showsLayoutImporter,
                allowedContentTypes: [.json],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let url = urls.first {
                    do {
                        try store.importLayout(from: url)
                        alertMessage = "布局导入成功"
                    } catch {
                        alertMessage = "导入失败：\(error.localizedDescription)"
                    }
                }
            }
            .sheet(isPresented: $showsExportSheet) {
                if let exportURL {
                    ActivityShareSheet(items: [exportURL])
                }
            }
            .onChange(of: bgPhotoItem) { newItem in
                guard let newItem else { return }
                Task {
                    if let data = try? await newItem.loadTransferable(type: Data.self),
                       let img = UIImage(data: data) {
                        store.setBackgroundImage(img)
                    }
                }
            }
            .alert("提示", isPresented: Binding(get: { alertMessage != nil }, set: { if !$0 { alertMessage = nil } })) {
                Button("知道了", role: .cancel) { alertMessage = nil }
            } message: {
                Text(alertMessage ?? "")
            }
            .onAppear { speedManager.start() }
            .onDisappear {
                stopDashboardCast()
                speedManager.stop()
            }
        }
    }

    // MARK: - Interactive Canvas (Pinch 1~4x, Drag + Snap, Multi-Select)

    private var previewCanvasContainer: some View {
        let size = cast.resolvedLocalSize()
        let aspect = CGFloat(size.width) / CGFloat(max(1, size.height))

        return GeometryReader { geo in
            let maxW = geo.size.width - 24
            let maxH = geo.size.height - 16
            let fitW = min(maxW, maxH * aspect)
            let fitH = fitW / aspect

            ZStack {
                Color(uiColor: .secondarySystemGroupedBackground)

                DashboardCanvasRenderer(
                    layout: store.layout,
                    snapshot: speedManager.snapshot,
                    backgroundImage: store.backgroundImage,
                    selectedIDs: selectedIDs,
                    showSelectionOutline: true,
                    onTapWidget: { widget in
                        if isMultiSelect {
                            if selectedIDs.contains(widget.id) {
                                selectedIDs.remove(widget.id)
                            } else {
                                selectedIDs.insert(widget.id)
                            }
                        } else {
                            selectedIDs = [widget.id]
                        }
                    },
                    onDragWidget: { widget, translation in
                        handleDrag(widget: widget, translation: translation, canvasWidth: fitW * canvasZoom, canvasHeight: fitH * canvasZoom)
                    },
                    onDragEnded: {
                        dragStartPositions.removeAll()
                    }
                )
                .frame(width: fitW, height: fitH)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.primary.opacity(0.2), lineWidth: 1)
                )
                .scaleEffect(canvasZoom)
                .gesture(
                    MagnificationGesture()
                        .onChanged { value in
                            canvasZoom = min(4.0, max(1.0, lastZoom * value))
                        }
                        .onEnded { _ in
                            lastZoom = canvasZoom
                        }
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(height: 230)
    }

    private func handleDrag(widget: DashboardWidget, translation: CGSize, canvasWidth: CGFloat, canvasHeight: CGFloat) {
        guard !widget.isLocked else { return }
        let activeIDs = selectedIDs.contains(widget.id) ? selectedIDs : [widget.id]
        if dragStartPositions.isEmpty {
            for w in store.layout.widgets where activeIDs.contains(w.id) && !w.isLocked {
                dragStartPositions[w.id] = (w.xPercent, w.yPercent)
            }
        }
        let dx = Double(translation.width / max(1, canvasWidth))
        let dy = Double(translation.height / max(1, canvasHeight))

        store.mutate { layout in
            for idx in layout.widgets.indices {
                let id = layout.widgets[idx].id
                guard let start = dragStartPositions[id], !layout.widgets[idx].isLocked else { continue }
                var nx = min(0.98, max(0.02, start.0 + dx))
                var ny = min(0.98, max(0.02, start.1 + dy))
                if snapToGrid {
                    // Centerline magnetic snap (within 1.5%)
                    if abs(nx - 0.5) < 0.015 { nx = 0.5 }
                    if abs(ny - 0.5) < 0.015 { ny = 0.5 }
                    // 2% grid snap
                    nx = (nx * 50).rounded() / 50
                    ny = (ny * 50).rounded() / 50
                }
                layout.widgets[idx].xPercent = nx
                layout.widgets[idx].yPercent = ny
            }
        }
    }

    // MARK: - Compact Editor Toolbar

    private var editorToolbar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                Button { store.undo() } label: {
                    Label("撤销", systemImage: "arrow.uturn.backward")
                }
                .disabled(!store.undoStack.canUndo)

                Button { store.redo() } label: {
                    Label("重做", systemImage: "arrow.uturn.forward")
                }
                .disabled(!store.undoStack.canRedo)

                Button { showsAddWidget = true } label: {
                    Label("添加组件", systemImage: "plus.circle")
                }

                Button { showsTemplates = true } label: {
                    Label("模板", systemImage: "square.grid.2x2")
                }

                Button { showsLayers = true } label: {
                    Label("层级(\(store.layout.widgets.count))", systemImage: "square.3.layers.3d")
                }

                Toggle(isOn: $isMultiSelect) {
                    Text("多选")
                }
                .toggleStyle(.button)

                Toggle(isOn: $snapToGrid) {
                    Text("吸附")
                }
                .toggleStyle(.button)

                Button {
                    canvasZoom = 1.0
                    lastZoom = 1.0
                } label: {
                    Text("\(Int(canvasZoom * 100))%")
                        .monospacedDigit()
                }
            }
            .font(.caption.weight(.medium))
            .buttonStyle(.bordered)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    // MARK: - Inspector Form

    private var inspectorSection: some View {
        Form {
            if let widget = primarySelectedWidget,
               let idx = store.layout.widgets.firstIndex(where: { $0.id == widget.id }) {
                Section("选中组件：\(widget.metric.defaultTitle)（\(Int(widget.xPercent * 100))%, \(Int(widget.yPercent * 100))%）") {
                    Stepper("字号：\(Int(widget.fontSize)) pt", value: binding(idx, \.fontSize), in: 14...160, step: 2)

                    Toggle("显示标题", isOn: binding(idx, \.showTitle))
                    if widget.showTitle {
                        TextField("自定义标题", text: binding(idx, \.customTitle))
                    }

                    if !widget.metric.defaultUnit.isEmpty {
                        Toggle("显示单位（\(widget.metric.defaultUnit)）", isOn: binding(idx, \.showUnit))
                        if widget.showUnit {
                            Picker("单位摆放（字号联动）", selection: binding(idx, \.unitPlacement)) {
                                ForEach(UnitPlacement.allCases) { p in
                                    Text(p.rawValue).tag(p)
                                }
                            }
                        }
                    }

                    if widget.metric == .speed {
                        Picker("速度对齐", selection: binding(idx, \.speedAlignment)) {
                            ForEach(SpeedAlignment.allCases) { align in
                                Text(align.rawValue).tag(align)
                            }
                        }
                    }

                    if widget.metric == .customText {
                        TextField("标语内容", text: binding(idx, \.customText))
                    }

                    Toggle("文字阴影", isOn: binding(idx, \.textShadow))
                    Toggle("锁定位置", isOn: binding(idx, \.isLocked))
                    Toggle("隐藏组件", isOn: binding(idx, \.isHidden))

                    HStack {
                        Button("复制组件") {
                            let copy = widget.duplicated()
                            store.mutate { $0.widgets.append(copy) }
                            selectedIDs = [copy.id]
                        }
                        Spacer()
                        Button("删除组件", role: .destructive) {
                            store.mutate { $0.widgets.removeAll { $0.id == widget.id } }
                            selectedIDs.remove(widget.id)
                        }
                    }
                }
            } else {
                Section("画布全局设置") {
                    PhotosPicker(selection: $bgPhotoItem, matching: .images) {
                        Label(store.backgroundImage == nil ? "设置全屏背景图" : "更换全屏背景图", systemImage: "photo")
                    }
                    if store.backgroundImage != nil {
                        Button("清除背景图", role: .destructive) {
                            store.setBackgroundImage(nil)
                        }
                    }

                    Picker("整体字体", selection: Binding(
                        get: { store.layout.globalFontName ?? "" },
                        set: { val in store.mutate { $0.globalFontName = val.isEmpty ? nil : val } }
                    )) {
                        Text("系统默认").tag("")
                        ForEach(fontManager.fonts) { f in
                            Text(f.displayName).tag(f.id)
                        }
                    }

                    Button {
                        showsFontImporter = true
                    } label: {
                        Label("导入自定义字体（.ttf / .otf ≤30MB）", systemImage: "textformat")
                    }

                    HStack {
                        Button("导出布局 JSON") {
                            do {
                                exportURL = try store.exportLayoutFileURL()
                                showsExportSheet = true
                            } catch {
                                alertMessage = "导出失败：\(error.localizedDescription)"
                            }
                        }
                        Spacer()
                        Button("导入布局 JSON") {
                            showsLayoutImporter = true
                        }
                    }
                }

                Section("本次行程数据概览（19 项清洗引擎）") {
                    LabeledContent("定位精度", value: "\(speedManager.snapshot.formattedValue(for: .gpsAccuracy)) m")
                    LabeledContent("本次 / 总里程", value: "\(speedManager.snapshot.formattedValue(for: .tripDistance)) / \(speedManager.snapshot.formattedValue(for: .odometer)) km")
                    LabeledContent("最高 / 移动均速", value: "\(speedManager.snapshot.formattedValue(for: .maxSpeed)) / \(speedManager.snapshot.formattedValue(for: .movingAvgSpeed)) km/h")
                    LabeledContent("急刹 / 急加速 / 本周急刹", value: "\(speedManager.snapshot.hardBrakeCount) / \(speedManager.snapshot.hardAccelCount) / \(speedManager.snapshot.weeklyHardBrakes)")
                    Button("重置本次行程") {
                        speedManager.resetTrip()
                    }
                }
            }
        }
    }

    private func binding<T>(_ index: Int, _ keyPath: WritableKeyPath<DashboardWidget, T>) -> Binding<T> {
        Binding(
            get: { store.layout.widgets[index][keyPath: keyPath] },
            set: { newValue in
                store.mutate { layout in
                    if index < layout.widgets.count {
                        layout.widgets[index][keyPath: keyPath] = newValue
                    }
                }
            }
        )
    }

    // MARK: - Sheets

    private var addWidgetSheet: some View {
        NavigationStack {
            List(RideMetricType.allCases) { metric in
                Button {
                    let widget = DashboardWidget(metric: metric, xPercent: 0.5, yPercent: 0.5, fontSize: 32, showTitle: true, showUnit: !metric.defaultUnit.isEmpty)
                    store.mutate { $0.widgets.append(widget) }
                    selectedIDs = [widget.id]
                    showsAddWidget = false
                } label: {
                    HStack {
                        Text(metric.defaultTitle)
                        Spacer()
                        Text(speedManager.snapshot.formattedValue(for: metric) + (metric.defaultUnit.isEmpty ? "" : " \(metric.defaultUnit)"))
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("添加数据组件（19 项）")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { showsAddWidget = false }
                }
            }
        }
    }

    private var templateSheet: some View {
        NavigationStack {
            List {
                Section("内置模板（点一下直接套用）") {
                    templateRow(DashboardLayout.yadeaNineWidgetTemplate(), desc: "全屏底图 + 9 组件（车速/时钟/天气/电量/里程/最高速/均速/海拔/急刹）")
                    templateRow(DashboardLayout.classicSpeedTemplate(), desc: "居中大车速 + 时钟 + 电量")
                    templateRow(DashboardLayout.sloganTemplate(), desc: "居中大标语 + 左上时钟")
                    templateRow(DashboardLayout.fullImageTemplate(), desc: "全屏自定义背景图 + 右下角个位固定车速")
                }

                if !store.layoutHistory.isEmpty {
                    Section("布局历史（套错可一键找回）") {
                        ForEach(Array(store.layoutHistory.enumerated()), id: \.offset) { _, hist in
                            Button {
                                store.restoreFromHistory(hist)
                                showsTemplates = false
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(hist.name)
                                    Text("\(hist.widgets.count) 个组件")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("仪表模板与历史")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { showsTemplates = false }
                }
            }
        }
    }

    private func templateRow(_ tpl: DashboardLayout, desc: String) -> some View {
        Button {
            store.applyTemplate(tpl)
            selectedIDs.removeAll()
            showsTemplates = false
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(tpl.name).font(.headline)
                Text(desc).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var layersSheet: some View {
        NavigationStack {
            List {
                ForEach(store.layout.widgets) { w in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(w.resolvedTitle).font(.body)
                            Text("\(Int(w.xPercent * 100))%, \(Int(w.yPercent * 100))% · \(Int(w.fontSize))pt")
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            store.mutate { layout in
                                if let i = layout.widgets.firstIndex(where: { $0.id == w.id }) {
                                    layout.widgets[i].isHidden.toggle()
                                }
                            }
                        } label: {
                            Image(systemName: w.isHidden ? "eye.slash" : "eye")
                        }
                        .buttonStyle(.borderless)

                        Button {
                            store.mutate { layout in
                                if let i = layout.widgets.firstIndex(where: { $0.id == w.id }) {
                                    layout.widgets[i].isLocked.toggle()
                                }
                            }
                        } label: {
                            Image(systemName: w.isLocked ? "lock.fill" : "lock.open")
                        }
                        .buttonStyle(.borderless)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        selectedIDs = [w.id]
                        showsLayers = false
                    }
                }
                .onMove { from, to in
                    store.mutate { $0.widgets.move(fromOffsets: from, toOffset: to) }
                }
                .onDelete { offsets in
                    store.mutate { $0.widgets.remove(atOffsets: offsets) }
                }
            }
            .navigationTitle("层级列表（拖动排序）")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { showsLayers = false }
                }
            }
        }
    }

    // MARK: - Offscreen Casting

    private func startDashboardCast() {
        cast.startLocalCastSession()
        renderTimer?.invalidate()
        renderTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in
            Task { @MainActor in
                var liveSnap = self.speedManager.snapshot
                liveSnap.now = Date()
                let size = self.cast.resolvedLocalSize()
                let renderer = ImageRenderer(
                    content: DashboardCanvasRenderer(
                        layout: self.store.layout,
                        snapshot: liveSnap,
                        backgroundImage: self.store.backgroundImage,
                        selectedIDs: [],
                        showSelectionOutline: false,
                        onTapWidget: { _ in },
                        onDragWidget: { _, _ in },
                        onDragEnded: {}
                    )
                    .frame(width: CGFloat(size.width), height: CGFloat(size.height))
                )
                renderer.scale = 1.0
                if let cgImage = renderer.cgImage {
                    self.cast.pushLocalCGImage(cgImage)
                }
            }
        }
    }

    private func stopDashboardCast() {
        renderTimer?.invalidate()
        renderTimer = nil
        cast.stopLocalCastSession()
    }
}

// MARK: - Canvas Renderer

struct DashboardCanvasRenderer: View {
    let layout: DashboardLayout
    let snapshot: RideTelemetrySnapshot
    let backgroundImage: UIImage?
    let selectedIDs: Set<UUID>
    let showSelectionOutline: Bool
    let onTapWidget: (DashboardWidget) -> Void
    let onDragWidget: (DashboardWidget, CGSize) -> Void
    let onDragEnded: () -> Void

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color(hex: layout.backgroundColorHex)
                if let backgroundImage {
                    Image(uiImage: backgroundImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                }

                ForEach(layout.widgets) { widget in
                    if !widget.isHidden {
                        widgetView(widget, scale: geo.size.width / 800.0)
                            .position(
                                x: geo.size.width * widget.xPercent,
                                y: geo.size.height * widget.yPercent
                            )
                            .onTapGesture { onTapWidget(widget) }
                            .gesture(
                                DragGesture(minimumDistance: 2)
                                    .onChanged { value in
                                        onDragWidget(widget, value.translation)
                                    }
                                    .onEnded { _ in onDragEnded() }
                            )
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func widgetView(_ w: DashboardWidget, scale: CGFloat) -> some View {
        let valueText = snapshot.formattedValue(for: w.metric, customText: w.customText)
        let unitText = w.showUnit ? w.metric.defaultUnit : ""
        let mainSize = max(8, w.fontSize * scale)
        let unitSize = max(6, w.linkedUnitFontSize * scale)
        let titleSize = max(6, w.linkedTitleFontSize * scale)
        let fontName = w.fontName ?? layout.globalFontName

        let valueLabel = Text(valueText)
            .font(resolvedFont(name: fontName, size: mainSize, weight: .bold))
            .monospacedDigit()
            .frame(
                minWidth: (w.metric == .speed && w.speedAlignment == .trailingFixedOnes) ? mainSize * 1.9 : nil,
                alignment: (w.metric == .speed && w.speedAlignment == .trailingFixedOnes) ? .trailing : .center
            )

        let unitLabel = Text(unitText)
            .font(resolvedFont(name: fontName, size: unitSize, weight: .medium))
            .opacity(0.8)

        VStack(spacing: 2 * scale) {
            if w.showTitle {
                Text(w.resolvedTitle)
                    .font(resolvedFont(name: fontName, size: titleSize, weight: .medium))
                    .opacity(0.7)
            }

            if unitText.isEmpty {
                valueLabel
            } else {
                switch w.unitPlacement {
                case .right:
                    HStack(alignment: .firstTextBaseline, spacing: 4 * scale) {
                        valueLabel
                        unitLabel
                    }
                case .left:
                    HStack(alignment: .firstTextBaseline, spacing: 4 * scale) {
                        unitLabel
                        valueLabel
                    }
                case .top:
                    VStack(spacing: 2 * scale) {
                        unitLabel
                        valueLabel
                    }
                case .bottom:
                    VStack(spacing: 2 * scale) {
                        valueLabel
                        unitLabel
                    }
                }
            }
        }
        .foregroundStyle(Color(hex: w.colorHex))
        .shadow(color: w.textShadow ? .black.opacity(0.85) : .clear, radius: w.textShadow ? 3 : 0, x: 0, y: 1)
        .padding(4 * scale)
        .overlay(
            RoundedRectangle(cornerRadius: 4)
                .stroke(
                    (showSelectionOutline && selectedIDs.contains(w.id)) ? Color.cyan : Color.clear,
                    style: StrokeStyle(lineWidth: 1.5, dash: [4, 2])
                )
        )
    }

    private func resolvedFont(name: String?, size: CGFloat, weight: Font.Weight) -> Font {
        if let name, !name.isEmpty, UIFont(name: name, size: size) != nil {
            return .custom(name, size: size)
        }
        return .system(size: size, weight: weight, design: .rounded)
    }
}

private struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}
