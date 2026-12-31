import SwiftUI
import PhotosUI
import UIKit

struct ReceiptScanView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var pickerItem: PhotosPickerItem?
    @State private var showCamera = false
    @State private var isWorking = false
    @State private var errorText: String?
    @State private var draft: ParsedEntry?

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Image(systemName: "doc.viewfinder").font(.system(size: 56)).foregroundStyle(.tint)
                Text("Photograph or choose a receipt. Text is read on this iPhone with Apple's Vision framework. The image is never saved or uploaded, and nothing is stored until you confirm.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button { showCamera = true } label: { Label("Take photo", systemImage: "camera").frame(maxWidth: 240) }
                        .buttonStyle(.borderedProminent)
                }
                PhotosPicker(selection: $pickerItem, matching: .images) {
                    Label("Choose from library", systemImage: "photo").frame(maxWidth: 240)
                }
                .buttonStyle(.bordered)
                if isWorking { ProgressView("Reading receipt…") }
                if let errorText { Text(errorText).foregroundStyle(.red).font(.footnote) }
                Spacer()
            }
            .padding()
            .navigationTitle("Scan Receipt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .onChange(of: pickerItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        await process(image)
                    } else {
                        errorText = "Could not load that image."
                    }
                }
            }
            .fullScreenCover(isPresented: $showCamera) {
                CameraPicker { image in
                    showCamera = false
                    if let image { Task { await process(image) } }
                }
                .ignoresSafeArea()
            }
            .sheet(item: Binding(get: { draft.map { ReceiptDraft(entry: $0) } }, set: { if $0 == nil { draft = nil } }),
                   onDismiss: { dismiss() }) { box in
                TransactionEditor(draft: box.entry, draftBanner: box.entry.amount == nil
                                  ? "No total could be read. Please enter the amount."
                                  : "Read from your receipt. Please confirm every field before saving.")
            }
        }
    }

    private struct ReceiptDraft: Identifiable, Equatable {
        let entry: ParsedEntry
        var id: String { entry.title + "\(String(describing: entry.amount))" }
    }

    private func process(_ image: UIImage) async {
        isWorking = true
        errorText = nil
        defer { isWorking = false }
        do {
            draft = try await ReceiptScanner.scan(image)
        } catch {
            errorText = "No text could be recognised. Try a clearer, well-lit photo."
        }
    }
}

struct CameraPicker: UIViewControllerRepresentable {
    let onFinish: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onFinish: (UIImage?) -> Void
        init(onFinish: @escaping (UIImage?) -> Void) { self.onFinish = onFinish }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onFinish(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { onFinish(nil) }
    }
}
