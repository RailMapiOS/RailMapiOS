import ProjectDescription

let project = Project(
    name: "RailMapiOS",
    // Source language is English. The String Catalog at
    // `RailMapiOS/Resources/Localizable.xcstrings` lists target languages —
    // Xcode reads this list and expects translations for each.
    options: .options(developmentRegion: "en"),
    packages: [
            .package(path: "RailMapiOS/Packages/Helpers"),
            // Reads the timetables of the operators, through LocomoSwift.
            .package(path: "RailMapiOS/Packages/OnDeviceTransit"),
            .package(url: "https://github.com/AliSoftware/OHHTTPStubs", .upToNextMinor(from: "9.1.0")),
            // 1.26.0 carries "Fixed: Xcode 27 Beta 1 Support". On 1.25.5 the
            // Xcode 27 compiler rejects TCA's own NavigationStack+Observation.swift
            // with "Cannot form key path to main actor-isolated subscript".
            .package(url: "https://github.com/pointfreeco/swift-composable-architecture", from: "1.26.1"),
            // Not used directly — declared only to raise the floor on a
            // transitive of TCA. TCA allows "1.0.0"..<"3.0.0" and the resolver
            // otherwise settles on 2.8.0, whose `Shared.__generation` emits a
            // `SwiftUI.State` symbol the Xcode 27 SDK refuses to let the app
            // link (SwiftUICore is no longer an allowed direct client).
            // swift-sharing 2.8.1 carries "Fixed: Xcode 27 Beta 1 Support".
            // Remove once TCA's own floor is at or above this.
            .package(url: "https://github.com/pointfreeco/swift-sharing", from: "2.9.1")
        ],
    targets: [
        .target(
            name: "RailMapiOS",
            destinations: .iOS,
            product: .app,
            bundleId: "com.railmap.RailMapiOS",
            deploymentTargets: .iOS("18.0"),
            infoPlist: .extendingDefault(
                with: [
                    // Was `UILaunchStoryboardName: "LaunchScreen.storyboard"`, which
                    // upload rejected with ITMS-90476: the key takes the storyboard's
                    // base name, so the validator looked for
                    // `LaunchScreen.storyboard.storyboardc` in the bundle.
                    // The storyboard only painted `systemBackgroundColor`, so the
                    // iOS 14+ dictionary form reproduces it exactly, without a file.
                    "UILaunchScreen": .dictionary([:]),
                    // Required at the ROOT of Info.plist by App Store validation
                    // (ITMS-90713). `actool` only emits it nested under
                    // CFBundleIcons/CFBundlePrimaryIcon; Xcode adds the root-level
                    // copy only when it generates the Info.plist itself, which it
                    // does not here — Tuist supplies an explicit INFOPLIST_FILE.
                    "CFBundleIconName": "AppIcon",
                    // Version + build come from the build settings below.
                    // `.extendingDefault` would otherwise pin them to 1.0 / 1,
                    // and App Store Connect refuses an upload whose build number
                    // it has already seen for that version.
                    "CFBundleShortVersionString": "$(MARKETING_VERSION)",
                    "CFBundleVersion": "$(CURRENT_PROJECT_VERSION)",
                    "NSContactsUsageDescription": "This app requires access to your contacts to display profile information.",
                    // Read by `APIConfiguration.baseURL`. The value comes from the
                    // per-configuration build setting defined below.
                    "RAILMAP_API_URL": "$(RAILMAP_API_URL)",
                    // The app only talks HTTPS through URLSession, which falls under
                    // the standard export-compliance exemption. Declaring it here
                    // stops App Store Connect asking on every single upload.
                    "ITSAppUsesNonExemptEncryption": false
                ]
            ),
            sources: ["RailMapiOS/Sources/**", "SwiftData/**"],
            resources: ["RailMapiOS/Resources/**"],
            entitlements: "Config/RailMapiOSDebug.entitlements",
            dependencies: [
                .package(product: "Helpers"),
                .package(product: "OHHTTPStubs"),
                .package(product: "OHHTTPStubsSwift"),
                .package(product: "OnDeviceTransit"),
                .package(product: "ComposableArchitecture")
            ],
            settings: .settings(base: [
                "SWIFT_VERSION": "5",
                // Pinned here so the choice survives `tuist generate`, which
                // rewrites the project. Recovered from commit e614320.
                "DEVELOPMENT_TEAM": "MZ3E779E6C",
                "CODE_SIGN_STYLE": "Automatic",
                // THE place to bump for a TestFlight build. Editing Xcode's
                // General tab or Derived/InfoPlists/*.plist does not stick —
                // both are regenerated by `tuist generate`.
                //
                // For an external TestFlight build, bump CURRENT_PROJECT_VERSION
                // alone and leave MARKETING_VERSION where it is: Beta App Review
                // is required for the first build of each *new* marketing
                // version, and later builds of an already-approved one reach
                // external testers without another round of review. Moving to
                // 1.0.1 cost exactly that, hence back to 1.0 here.
                //
                // CURRENT_PROJECT_VERSION must be strictly greater than any
                // build already uploaded under this marketing version.
                "MARKETING_VERSION": "1.0",
                "CURRENT_PROJECT_VERSION": "2"
            ], configurations: [
                // Debug talks to the backend running on the Mac (simulator shares
                // the host loopback). Release/TestFlight goes through the
                // Cloudflare Tunnel in front of the Raspberry Pi.
                .debug(name: "Debug", settings: [
                    "RAILMAP_API_URL": "http://127.0.0.1:8080"
                ]),
                .release(name: "Release", settings: [
                    "RAILMAP_API_URL": "https://api.jeremiepatot.fr",
                    // The target-level `entitlements:` above is the Debug file,
                    // which carries `aps-environment: development` — rejected when
                    // exporting against an App Store distribution profile.
                    "CODE_SIGN_ENTITLEMENTS": "Config/RailMapiOS.entitlements"
                ])
            ]),
            coreDataModels: []
        ),
        .target(
            name: "RailMapiOSTests",
            destinations: .iOS,
            product: .unitTests,
            bundleId: "com.railmap.RailMapiOSTests",
            deploymentTargets: .iOS("18.0"),
            infoPlist: .default,
            // No host application. The app's sources are compiled straight into
            // the test bundle rather than linked from a running host, so there
            // is no `.target(name: "RailMapiOS")` dependency here — adding one
            // back makes Tuist host the bundle again.
            //
            // Why: hosted, the app launched alongside the tests, and
            // `AppFeature.startRealtimeTracking` fired its 1s/30s timers through
            // `@Dependency(\.continuousClock)` and `\.realtimeClient`. Neither
            // has a test implementation, so TCA reported those accesses as
            // failures against whichever test happened to be running — the
            // suite failed at random, usually on a cold build. Nothing in the
            // tests instantiates `RailMapiOSApp`, so no app code runs now.
            //
            // Trade-off: the app sources are compiled twice (once per target),
            // and `Bundle.main` here is the test runner, not the app — the
            // sources must keep tolerating that (`APIConfiguration.baseURL`
            // already falls back, `Logger` already defaults its subsystem).
            sources: [
                "RailMapiOS/Sources/**",
                "SwiftData/**",
                "RailMapiOS/Tests/UnitTests/**"
            ],
            resources: [],
            dependencies: [
                .package(product: "Helpers"),
                .package(product: "OHHTTPStubs"),
                .package(product: "OHHTTPStubsSwift"),
                .package(product: "OnDeviceTransit"),
                .package(product: "ComposableArchitecture")
            ],
            settings: .settings(base: [
                // Must track the app target: the same sources are built here.
                "SWIFT_VERSION": "5"
            ])
        ),
        .target(
            name: "RailMapiOSUITests",
            destinations: .iOS,
            product: .uiTests,
            bundleId: "com.railmap.RailMapiOSUITests",
            deploymentTargets: .iOS("18.0"),
            infoPlist: .default,
            sources: ["RailMapiOS/Tests/UITests/**"],
//            resources: [],
            dependencies: [
                .target(name: "RailMapiOS"),
                .package(product: "Helpers"),
                .package(product: "OHHTTPStubs"),
                .package(product: "OHHTTPStubsSwift")
            ]
        )

    ],
    resourceSynthesizers: .default //+ [.coreData()]
)
