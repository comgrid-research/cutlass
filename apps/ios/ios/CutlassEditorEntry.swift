import Foundation
import os
import SwiftUI
import UIKit

#if SWIFT_PACKAGE
enum StayAwake {
    static let always = ProcessInfo.processInfo.arguments.contains("-cutlassStayAwake")
}

@MainActor
public struct CutlassProjectsEntry: View {
    private let onDismiss: () -> Void
    private let onVideoReady: (URL) -> Void
    @State private var project: ProjectSummary?
    @State private var failure: String?
    @State private var isReady = false

    public init(onDismiss: @escaping () -> Void, onVideoReady: @escaping (URL) -> Void) {
        self.onDismiss = onDismiss
        self.onVideoReady = onVideoReady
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
                EditorScreen(project: project, onVideoReady: onVideoReady) {
                    self.project = nil
                }
            } else {
                ProjectsScreen(onOpen: { project = $0 }, onDismiss: onDismiss)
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
    private let onDismiss: () -> Void
    private let onVideoReady: (URL) -> Void
    @State private var project: ProjectSummary?
    @State private var failure: String?
    @State private var hasStarted = false

    public init(
        initialImages: [UIImage],
        onDismiss: @escaping () -> Void,
        onVideoReady: @escaping (URL) -> Void
    ) {
        self.initialImages = initialImages
        self.onDismiss = onDismiss
        self.onVideoReady = onVideoReady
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
                EditorScreen(project: project, onVideoReady: onVideoReady, home: onDismiss)
            } else {
                ProgressView()
            }
        }
        .task {
            guard !hasStarted else { return }
            hasStarted = true
            await createProject()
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
