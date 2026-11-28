import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum PickerMode {
    case audio
    case folder
    case json
}

struct DocumentPicker: UIViewControllerRepresentable {
    let mode: PickerMode
    let onPick: ([URL]) -> Void

    init(mode: PickerMode = .audio, onPick: @escaping ([URL]) -> Void) {
        self.mode = mode
        self.onPick = onPick
    }

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let types: [UTType]
        switch mode {
        case .audio:
            var audioTypes: [UTType] = [.audio]
            if let flac = UTType("org.xiph.flac") { audioTypes.append(flac) }
            types = audioTypes
        case .folder:
            types = [UTType("public.folder") ?? .data]
        case .json:
            types = [.json]
        }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: mode == .audio)
        picker.allowsMultipleSelection = mode == .audio
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: ([URL]) -> Void
        init(onPick: @escaping ([URL]) -> Void) { self.onPick = onPick }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onPick(urls)
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
