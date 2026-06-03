import ProjectDescription

let project = Project(
    name: "AudienceFinder",
    organizationName: "Boguslaw Parol",
    options: .options(
        defaultKnownRegions: ["en"],
        developmentRegion: "en"
    ),
    settings: .settings(
        base: [
            "MACOSX_DEPLOYMENT_TARGET": "14.0",
            "SWIFT_VERSION": "6.0",
            "ENABLE_USER_SCRIPT_SANDBOXING": "YES",
            "GENERATE_INFOPLIST_FILE": "NO"
        ],
        configurations: [
            .debug(name: "Debug"),
            .release(name: "Release")
        ]
    ),
    targets: [
        .target(
            name: "AudienceFinder",
            destinations: .macOS,
            product: .app,
            bundleId: "com.boguslawparol.audiencefinder",
            deploymentTargets: .macOS("14.0"),
            infoPlist: .file(path: "AudienceFinder/Info.plist"),
            sources: ["AudienceFinder/**/*.swift"],
            resources: ["AudienceFinder/Resources/**"],
            entitlements: .file(path: "AudienceFinder/AudienceFinder.entitlements"),
            dependencies: []
        ),
        .target(
            name: "AudienceFinderTests",
            destinations: .macOS,
            product: .unitTests,
            bundleId: "com.boguslawparol.audiencefinder.tests",
            deploymentTargets: .macOS("14.0"),
            infoPlist: .default,
            sources: ["AudienceFinderTests/**/*.swift"],
            resources: ["AudienceFinderTests/Fixtures/**"],
            entitlements: .file(path: "AudienceFinderTests/AudienceFinderTests.entitlements"),
            dependencies: [.target(name: "AudienceFinder")]
        )
    ],
    schemes: [
        .scheme(
            name: "AudienceFinder",
            shared: true,
            buildAction: .buildAction(targets: ["AudienceFinder"]),
            testAction: .targets(["AudienceFinderTests"]),
            runAction: .runAction(
                configuration: "Debug",
                executable: "AudienceFinder",
                arguments: .arguments(
                    environmentVariables: [
                        // Charles default. Toggle the checkbox in Edit Scheme to turn off
                        // when not running Charles — value survives `tuist generate`.
                        "HTTPS_PROXY": .environmentVariable(value: "http://127.0.0.1:8888", isEnabled: false)
                    ]
                )
            )
        )
    ]
)
