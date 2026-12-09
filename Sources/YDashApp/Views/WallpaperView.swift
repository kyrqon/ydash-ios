import SwiftUI
import PhotosUI

struct WallpaperView: View {
    @EnvironmentObject private var cast: CastCoordinator
    @State private var selectedItem: PhotosPickerItem?
    @State private var selectedImage: UIImage?
    @State private var preset: YDLCanvasPreset = .inch5
    @State private var fillMode: YDLFillMode = .aspectFill

    var body: some View {
        NavigationStack {
            List {
                Section("壁纸预览") {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.black)
                            .aspectRatio(previewAspectRatio, contentMode: .fit)

                        if let selectedImage {
                            Image(uiImage: selectedImage)
                                .resizable()
                                .aspectRatio(contentMode: fillMode == .aspectFit ? .fit : .fill)
                                .frame(maxWidth: .infinity)
                                .aspectRatio(previewAspectRatio, contentMode: .fit)
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        } else {
                            VStack(spacing: 8) {
                                Image(systemName: "photo.badge.plus")
                                    .font(.largeTitle)
                                    .foregroundStyle(.secondary)
                                Text("从相册选择一张图片作为车机壁纸")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.vertical, 6)

                    PhotosPicker(selection: $selectedItem, matching: .images) {
                        Label(selectedImage == nil ? "选择壁纸图片" : "更换壁纸图片", systemImage: "photo.on.rectangle")
                    }
                }

                Section("车机档位与裁切") {
                    Picker("屏幕档位", selection: $preset) {
                        Text("5寸 (800×480)").tag(YDLCanvasPreset.inch5)
                        Text("6寸 (1280×640)").tag(YDLCanvasPreset.inch6)
                        Text("7寸 (1024×600)").tag(YDLCanvasPreset.inch7)
                    }

                    Picker("填充方式", selection: $fillMode) {
                        ForEach(YDLFillMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                }

                Section("推送到仪表（TCP 8880）") {
                    if cast.isUploadingWallpaper {
                        VStack(alignment: .leading, spacing: 8) {
                            ProgressView(value: cast.wallpaperProgress)
                            Text(cast.wallpaperStatusText)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Button(role: .destructive) {
                                cast.cancelWallpaperUpload()
                            } label: {
                                Text("取消上传")
                            }
                        }
                    } else {
                        Button {
                            if let selectedImage {
                                cast.pushWallpaper(image: selectedImage, preset: preset, fillMode: fillMode)
                            }
                        } label: {
                            Label("推送为车机壁纸", systemImage: "arrow.up.circle.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(selectedImage == nil)

                        if !cast.wallpaperStatusText.isEmpty {
                            Text(cast.wallpaperStatusText)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("固定壁纸")
            .onChange(of: selectedItem) { newItem in
                guard let newItem else { return }
                Task {
                    if let data = try? await newItem.loadTransferable(type: Data.self),
                       let image = UIImage(data: data) {
                        selectedImage = image
                    }
                }
            }
        }
    }

    private var previewAspectRatio: CGFloat {
        let size = preset.wallpaperSize
        return CGFloat(size.width) / CGFloat(size.height)
    }
}
