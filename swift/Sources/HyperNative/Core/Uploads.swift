import Foundation

/// Sends a file to a storage service, and returns the status. It must send no cookies and no token.
typealias Uploader = @Sendable (URLRequest, PickedFile, @escaping @Sendable (Double) -> Void) async throws -> Int

struct UploadError: Error {}

/// With a session of its own, which knows nothing of the app's server.
let uploadFile: Uploader = { request, file, onProgress in
  let (_, response) = try await uploads.upload(for: request, fromFile: file.url, delegate: UploadProgress(onProgress))
  return (response as? HTTPURLResponse)?.statusCode ?? 0
}

private let uploads: URLSession = {
  let configuration = URLSessionConfiguration.ephemeral
  configuration.httpCookieStorage = nil
  configuration.httpShouldSetCookies = false
  configuration.urlCredentialStorage = nil
  configuration.urlCache = nil
  return URLSession(configuration: configuration)
}()

private final class UploadProgress: NSObject, URLSessionTaskDelegate {
  private let onProgress: @Sendable (Double) -> Void
  init(_ onProgress: @escaping @Sendable (Double) -> Void) { self.onProgress = onProgress }

  func urlSession(
    _ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64, totalBytesSent: Int64,
    totalBytesExpectedToSend total: Int64
  ) {
    if total > 0 { onProgress(Double(totalBytesSent) / Double(total)) }
  }

  /// Nil, since the address is for this one place.
  func urlSession(
    _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest
  ) async -> URLRequest? { nil }
}

extension URLRequest {
  /// What an `<upload>` asks for. The user's cookies and token are for the app's own server alone.
  init(upload root: Element, from base: URL, type: String) throws {
    guard let url = root["url"].flatMap({ URL(string: $0, relativeTo: base)?.absoluteURL }), url.host() != nil,
      url.scheme == "https" || (url.scheme == "http" && base.scheme == "http")
    else { throw UploadError() }
    self.init(url: url)
    httpMethod = "PUT"
    httpShouldHandleCookies = false
    setValue(type, forHTTPHeaderField: "Content-Type")
    for header in root.children where header.tag == "header" {
      guard let name = header["name"], !["cookie", "authorization"].contains(name.lowercased()) else { continue }
      setValue(header["value"], forHTTPHeaderField: name)
    }
  }
}

extension HyperApp {
  /// Sends files to where the server wants them, and puts what it calls them in their place.
  /// Returns the server's answer if that is something else, such as an error in the form.
  func upload(_ parts: inout [RequestBody.Part], for element: Element, on screen: Screen) async throws -> (Data, HTTPURLResponse)? {
    for index in parts.indices {
      guard let file = parts[index].file, let address = parts[index].upload else { continue }
      if references[file.url] == nil {
        guard let url = resolve(address, from: screen.url) else { throw UploadError() }
        let about = RequestBody.form([("name", file.name), ("type", file.type), ("size", "\(file.size)")])
        let (data, response) = try await send("POST", url, kind: "upload", body: about)
        guard !data.isEmpty else { throw UploadError() }
        let root = try document(data, response)
        guard root.tag == "upload" else { return (data, response) }
        guard let reference = root["ref"] else { throw UploadError() }
        let request = try URLRequest(upload: root, from: response.url ?? url, type: file.type)
        var status: Int?
        do {
          status = try await uploader(request, file, reporter([parts[index].uid], for: element, on: screen))
          guard let status, (200..<300).contains(status) else { throw UploadError() }
        } catch {
          let isCancelled = error is CancellationError || (error as? URLError)?.code == .cancelled
          if !isCancelled { tell(.failure, request.url ?? url, method: "PUT", status: status) }
          throw UploadError()
        }
        references[file.url] = reference
      }
      parts[index].text = references[file.url]
    }
    return nil
  }

  /// Shows how much has been sent, for as long as the element's request runs.
  func reporter(_ fields: [Int], for element: Element, on screen: Screen) -> @Sendable (Double) -> Void {
    { sent in
      Task { @MainActor in
        guard screen.busy.contains(element.uid) else { return }
        for field in fields { screen.progress[field] = sent }
      }
    }
  }
}
