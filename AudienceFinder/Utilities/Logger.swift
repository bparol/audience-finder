import Foundation
import os

enum AppLog {
    static let subsystem = "com.boguslawparol.audiencefinder"

    static let domain      = Logger(subsystem: subsystem, category: "Domain")
    static let persistence = Logger(subsystem: subsystem, category: "Persistence")
    static let providers   = Logger(subsystem: subsystem, category: "Providers")
    static let services    = Logger(subsystem: subsystem, category: "Services")
    static let ui          = Logger(subsystem: subsystem, category: "UI")
    static let app         = Logger(subsystem: subsystem, category: "App")
}
