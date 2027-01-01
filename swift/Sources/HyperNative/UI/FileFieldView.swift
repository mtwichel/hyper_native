#if os(iOS) || os(macOS)
  import PhotosUI
  import SwiftUI

  /// Opens the system's picker for photos or for files. Neither needs a permission.
  struct FileFieldView: View {
    let node: Node
    @State private var showsPhotos = false
    @State private var showsFiles = false
    @State private var photo: PhotosPickerItem?
    @State private var isCopying = false

    var body: some View {
      let accepted = AcceptedTypes(node.string("accept"))
      VStack(alignment: .leading, spacing: 8) {
        LabeledContent {
          HStack {
            if isCopying {
              ProgressView()
            } else if accepted.inLibrary.isEmpty {
              Button(action: { showsFiles = true }) { choice }
            } else {
              Menu {
                Button(node.words.photoLibrary, systemImage: "photo.on.rectangle") { showsPhotos = true }
                Button(node.words.files, systemImage: "folder") { showsFiles = true }
              } label: {
                choice
              }
            }
            if node.file != nil, node.progress == nil {
              Button(node.words.removeFile, systemImage: "xmark.circle.fill") { node.pick(nil) }
                .labelStyle(.iconOnly)
                .foregroundStyle(.secondary)
            }
          }
          .buttonStyle(.borderless)
        } label: {
          InputLabel(node: node).accessibilityHidden(true)
        }
        if let progress = node.progress { ProgressView(value: progress).accessibilityLabel(node.words.sending) }
      }
      .photosPicker(
        isPresented: $showsPhotos, selection: $photo, matching: filter(accepted), preferredItemEncoding: .compatible)
      .onChange(of: photo) {
        guard let item = photo else { return }
        photo = nil
        copy { try await item.loadTransferable(type: PhotoCopy.self)?.file }
      }
      .fileImporter(isPresented: $showsFiles, allowedContentTypes: accepted.types) { result in
        guard let url = try? result.get() else { return }
        copy {
          try await Task.detached {
            let isScoped = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            return try PickedFile(copying: url)
          }.value
        }
      }
    }

    private var choice: some View {
      let value = node.value.wrappedValue
      let text = value.isEmpty ? node.string("placeholder") ?? node.words.chooseFile : value
      return Text(text).lineLimit(1).truncationMode(.middle).accessibilityLabel(
        [node.string("label"), node.string("error"), text].compactMap { $0 }.joined(separator: ", "))
    }

    private func filter(_ accepted: AcceptedTypes) -> PHPickerFilter {
      let kinds = [
        accepted.inLibrary.contains { $0.conforms(to: .image) } ? PHPickerFilter.images : nil,
        accepted.inLibrary.contains { $0.conforms(to: .movie) } ? .videos : nil,
      ]
      return .any(of: kinds.compactMap { $0 })
    }

    private func copy(_ load: @escaping @MainActor () async throws -> PickedFile?) {
      isCopying = true
      Task {
        defer { isCopying = false }
        do {
          if let file = try await load() { _ = await node.pick(file)?.value }
        } catch {
          node.screen.errorMessage = node.words.fileNotOpened
        }
      }
    }
  }

  private struct PhotoCopy: Transferable {
    let file: PickedFile

    static var transferRepresentation: some TransferRepresentation {
      FileRepresentation(importedContentType: .movie) { PhotoCopy(file: try PickedFile(copying: $0.file)) }
      FileRepresentation(importedContentType: .image) { PhotoCopy(file: try PickedFile(copying: $0.file)) }
    }
  }
#endif
