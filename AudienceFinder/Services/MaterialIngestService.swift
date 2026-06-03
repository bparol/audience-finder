import Foundation

actor MaterialIngestService {
    private let repository: Repository
    private let supportedExtensions: Set<String>
    private let maxFileBytes: Int

    init(repository: Repository,
         supportedExtensions: [String] = ["md", "txt", "json", "swift", "js", "ts", "py", "html", "css"],
         maxFileBytes: Int = 1_000_000) {
        self.repository = repository
        self.supportedExtensions = Set(supportedExtensions.map { $0.lowercased() })
        self.maxFileBytes = maxFileBytes
    }

    /// Walks the directory recursively and attaches every supported file as a Material.
    func ingest(directory: URL, projectID: UUID) async throws {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: directory,
                                             includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                                             options: [.skipsHiddenFiles]) else {
            return
        }
        // Collect all URLs synchronously before entering the async loop,
        // because NSDirectoryEnumerator's makeIterator is unavailable from async contexts.
        let urls = enumerator.compactMap { $0 as? URL }
        for url in urls {
            try await ingestFile(url, projectID: projectID, sourceDirectory: directory.path)
        }
    }

    /// Attach a single file (used for individual file attachments, not just dirs).
    func ingestFile(_ url: URL, projectID: UUID, sourceDirectory: String? = nil) async throws {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true else { return }
        let ext = url.pathExtension.lowercased()
        guard supportedExtensions.contains(ext) else { return }
        let size = MarkdownIngestor.byteSize(at: url)
        guard size <= maxFileBytes else {
            AppLog.services.warning("Skipping \(url.lastPathComponent, privacy: .public) — \(size) bytes exceeds \(self.maxFileBytes)")
            return
        }
        guard let content = MarkdownIngestor.readText(at: url) else {
            AppLog.services.warning("Could not read \(url.lastPathComponent, privacy: .public) as UTF-8")
            return
        }
        let type = MarkdownIngestor.contentType(forExtension: ext)
        try await repository.attachMaterial(
            projectID: projectID,
            name: url.lastPathComponent,
            sourcePath: url.path,
            sourceDirectory: sourceDirectory,
            content: content,
            contentType: type,
            byteSize: size
        )
    }
}
