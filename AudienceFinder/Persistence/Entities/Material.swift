import Foundation
import SwiftData

@Model
final class Material {
    @Attribute(.unique) var id: UUID = UUID()
    var name: String = ""
    var sourcePath: String?
    var sourceDirectory: String?
    var content: String = ""
    var contentTypeRaw: String = ContentType.markdown.rawValue
    var byteSize: Int = 0
    var ingestedAt: Date = Date()

    var project: Project?

    init(name: String,
         sourcePath: String?,
         sourceDirectory: String?,
         content: String,
         contentType: ContentType,
         byteSize: Int) {
        self.id = UUID()
        self.name = name
        self.sourcePath = sourcePath
        self.sourceDirectory = sourceDirectory
        self.content = content
        self.contentTypeRaw = contentType.rawValue
        self.byteSize = byteSize
        self.ingestedAt = Date()
    }

    var contentType: ContentType {
        get { ContentType(rawValue: contentTypeRaw) ?? .plainText }
        set { contentTypeRaw = newValue.rawValue }
    }
}
