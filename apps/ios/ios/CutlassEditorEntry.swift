import Foundation
import os
import PhotosUI
import SwiftUI
import UIKit

#if SWIFT_PACKAGE
enum StayAwake {
    static let always = ProcessInfo.processInfo.arguments.contains("-cutlassStayAwake")
}

@MainActor
public struct CutlassMediaSelection: Identifiable {
    public let id = UUID()
    let items: [PickedMedia]
    public var count: Int { items.count }
}

@MainActor
public struct CutlassMediaPickerEntry: View {
    private let onSelection: (CutlassMediaSelection) -> Void
    private let onDrafts: (() -> Void)?
    private let onSelectionChange: ((CutlassMediaSelection?) -> Void)?
    @State private var systemPicker = false
    @State private var systemItems: [PhotosPickerItem] = []

    public init(
        onSelection: @escaping (CutlassMediaSelection) -> Void,
        onDrafts: (() -> Void)? = nil,
        onSelectionChange: ((CutlassMediaSelection?) -> Void)? = nil
    ) {
        self.onSelection = onSelection
        self.onDrafts = onDrafts
        self.onSelectionChange = onSelectionChange
    }

    public var body: some View {
        MediaBrowser(
            add: { items in
                guard !items.isEmpty else { return }
                onSelection(CutlassMediaSelection(items: items))
            },
            close: {},
            useSystemPicker: { systemPicker = true },
            embedded: true,
            openDrafts: onDrafts,
            selectionChanged: onSelectionChange.map { change in
                { items in change(items.isEmpty ? nil : CutlassMediaSelection(items: items)) }
            }
        )
        .photosPicker(
            isPresented: $systemPicker,
            selection: $systemItems,
            matching: .any(of: [.images, .videos]),
            preferredItemEncoding: .current
        )
        .onChange(of: systemItems) { _, items in
            guard !items.isEmpty else { return }
            systemItems = []
            onSelection(CutlassMediaSelection(items: items.map(PickedMedia.system)))
        }
    }
}

/// The saved project a ready video came from, so the host can remove it
/// once the video is published.
public struct CutlassDraft: Sendable {
    fileprivate let path: String

    /// Lets the host remember the draft across launches.
    public var id: String { path }

    fileprivate init(path: String) {
        self.path = path
    }

    public init(id: String) {
        self.path = id
    }

    public func delete() throws {
        try deleteProject(root: Places.root, project: path)
    }
}

@MainActor
public struct CutlassProjectsEntry: View {
    private let onDismiss: () -> Void
    private let onVideoReady: (URL, CutlassDraft) -> Void
    private let maxDurationUs: Int64?
    @State private var project: ProjectSummary?
    @State private var failure: String?
    @State private var isReady = false

    public init(maxDurationUs: Int64? = nil, onDismiss: @escaping () -> Void, onVideoReady: @escaping (URL, CutlassDraft) -> Void) {
        self.onDismiss = onDismiss
        self.onVideoReady = onVideoReady
        self.maxDurationUs = maxDurationUs
    }

    public var body: some View {
        Group {
            if let failure {
                ContentUnavailableView {
                    Label("Couldn't open editor", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(failure)
                } actions: {
                    Button("Close", action: onDismiss)
                }
            } else if !isReady {
                ProgressView()
            } else if let project {
                EditorScreen(
                    project: project,
                    onVideoReady: { onVideoReady($0, CutlassDraft(path: project.path)) },
                    maxDurationUs: maxDurationUs
                ) {
                    self.project = nil
                }
            } else {
                NavigationStack {
                    ProjectsScreen(onOpen: { project = $0 }, onDismiss: onDismiss)
                }
            }
        }
        .task {
            guard !isReady else { return }
            let root = Places.root
            let device = AIDevice.name
            do {
                try await Task.detached(priority: .userInitiated) {
                    try start(root: root)
                    setAiDevice(device: device)
                }.value
                isReady = true
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}

@MainActor
public struct CutlassEditorEntry: View {
    private let initialImages: [UIImage]
    private let initialMedia: CutlassMediaSelection?
    private let onDismiss: () -> Void
    private let onVideoReady: (URL, CutlassDraft) -> Void
    private let maxDurationUs: Int64?
    @State private var project: ProjectSummary?
    @State private var failure: String?
    @State private var hasStarted = false

    public init(
        initialImages: [UIImage],
        maxDurationUs: Int64? = nil,
        onDismiss: @escaping () -> Void,
        onVideoReady: @escaping (URL, CutlassDraft) -> Void
    ) {
        self.initialImages = initialImages
        self.initialMedia = nil
        self.onDismiss = onDismiss
        self.onVideoReady = onVideoReady
        self.maxDurationUs = maxDurationUs
    }

    public init(
        initialMedia: CutlassMediaSelection,
        maxDurationUs: Int64? = nil,
        onDismiss: @escaping () -> Void,
        onVideoReady: @escaping (URL, CutlassDraft) -> Void
    ) {
        self.initialImages = []
        self.initialMedia = initialMedia
        self.onDismiss = onDismiss
        self.onVideoReady = onVideoReady
        self.maxDurationUs = maxDurationUs
    }

    public var body: some View {
        Group {
            if let failure {
                ContentUnavailableView {
                    Label("Couldn't open editor", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(failure)
                } actions: {
                    Button("Close", action: onDismiss)
                }
            } else if let project {
                EditorScreen(
                    project: project,
                    onVideoReady: { onVideoReady($0, CutlassDraft(path: project.path)) },
                    maxDurationUs: maxDurationUs,
                    home: onDismiss
                )
            } else {
                ProgressView()
            }
        }
        .task {
            guard !hasStarted else { return }
            hasStarted = true
            if let initialMedia {
                await createProject(from: initialMedia.items)
            } else {
                await createProject()
            }
        }
    }

    private func createProject(from items: [PickedMedia]) async {
        var files: [(url: URL, libraryId: String?)] = []
        defer {
            for file in files {
                do {
                    try FileManager.default.removeItem(at: file.url.deletingLastPathComponent())
                } catch {
                    Logger(subsystem: "cutlass", category: "integration")
                        .error("Couldn't remove temporary media: \(error.localizedDescription, privacy: .public)")
                }
            }
        }

        do {
            for item in items {
                try Task.checkCancellation()
                let url = try await item.load()
                files.append((url, item.libraryId))
            }
            try Task.checkCancellation()
            let root = Places.root
            let bundle = Places.bundle
            let device = AIDevice.name
            let loadedFiles = files
            project = try await Task.detached(priority: .userInitiated) {
                try start(root: root)
                setAiDevice(device: device)
                let path = try CutlassEditor.createProject(root: root)
                do {
                    let editor = try Editor.open(root: root, bundle: bundle, project: path)
                    for file in loadedFiles {
                        let source = file.url.path(percentEncoded: false)
                        let material = try file.libraryId.map {
                            try editor.importFromLibrary(path: source, libraryId: $0)
                        } ?? editor.import(path: source)
                        _ = try editor.append(materialId: material)
                    }
                    try editor.save()
                    guard let summary = listProjects(root: root).first(where: { $0.path == path }) else {
                        throw CutlassEntryError.projectNotListed
                    }
                    return summary
                } catch {
                    do {
                        try deleteProject(root: root, project: path)
                    } catch {
                        Logger(subsystem: "cutlass", category: "integration")
                            .error("Couldn't remove failed project: \(error.localizedDescription, privacy: .public)")
                    }
                    throw error
                }
            }.value
        } catch {
            if !(error is CancellationError) {
                failure = error.localizedDescription
            }
        }
    }

    private func createProject() async {
        var imageData: [Data] = []
        for (index, image) in initialImages.enumerated() {
            guard let data = image.jpegData(compressionQuality: 0.95) else {
                failure = "Could not prepare selected image \(index + 1)."
                return
            }
            imageData.append(data)
        }

        let root = Places.root
        let bundle = Places.bundle
        let device = AIDevice.name
        do {
            let summary = try await Task.detached(priority: .userInitiated) {
                try start(root: root)
                setAiDevice(device: device)
                let path = try CutlassEditor.createProject(root: root)
                let editor = try Editor.open(root: root, bundle: bundle, project: path)
                let scratch = FileManager.default.temporaryDirectory
                    .appending(path: "cutlass-shots-\(UUID().uuidString)", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(
                    at: scratch,
                    withIntermediateDirectories: true
                )
                defer {
                    do {
                        try FileManager.default.removeItem(at: scratch)
                    } catch {
                        Logger(subsystem: "cutlass", category: "integration")
                            .error("Couldn't remove temporary media: \(error.localizedDescription, privacy: .public)")
                    }
                }

                for (index, data) in imageData.enumerated() {
                    let file = scratch.appending(path: "image-\(index).jpg")
                    try data.write(to: file, options: .atomic)
                    let material = try editor.import(path: file.path(percentEncoded: false))
                    _ = try editor.append(materialId: material)
                }
                try editor.save()

                guard let summary = listProjects(root: root).first(where: { $0.path == path }) else {
                    throw CutlassEntryError.projectNotListed
                }
                return summary
            }.value
            project = summary
        } catch {
            failure = error.localizedDescription
        }
    }
}

private enum CutlassEntryError: LocalizedError {
    case projectNotListed

    var errorDescription: String? {
        switch self {
        case .projectNotListed:
            "Cutlass created the project but did not return it in the project list."
        }
    }
}
#endif
