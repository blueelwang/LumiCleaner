// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LumiCore",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "LumiCoreFoundation", targets: ["LumiCoreFoundation"]),
        .library(name: "AIAdvisor", targets: ["AIAdvisor"]),
        .library(name: "MemoryOptimizer", targets: ["MemoryOptimizer"]),
        .library(name: "AppUninstaller", targets: ["AppUninstaller"]),
        .library(name: "OrphanCleaner", targets: ["OrphanCleaner"]),
        .library(name: "CacheCleaner", targets: ["CacheCleaner"]),
        .library(name: "ArchiveCleaner", targets: ["ArchiveCleaner"]),
        .library(name: "BinarySlimmer", targets: ["BinarySlimmer"]),
        .library(name: "SmartClean", targets: ["SmartClean"]),
        .library(
            name: "LumiCore",
            targets: [
                "LumiCoreFoundation",
                "AIAdvisor",
                "MemoryOptimizer",
                "AppUninstaller",
                "OrphanCleaner",
                "CacheCleaner",
                "ArchiveCleaner",
                "BinarySlimmer",
                "SmartClean"
            ]
        )
    ],
    targets: [
        // Stage 1: core-foundation
        .target(
            name: "LumiCoreFoundation",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .testTarget(
            name: "LumiCoreFoundationTests",
            dependencies: ["LumiCoreFoundation"]
        ),

        // Stage 2: ai-advisor & memory-optimizer
        .target(
            name: "AIAdvisor",
            dependencies: ["LumiCoreFoundation"]
        ),
        .testTarget(
            name: "AIAdvisorTests",
            dependencies: ["AIAdvisor", "LumiCoreFoundation"]
        ),
        .target(
            name: "MemoryOptimizer",
            dependencies: ["LumiCoreFoundation"]
        ),
        .testTarget(
            name: "MemoryOptimizerTests",
            dependencies: ["MemoryOptimizer", "LumiCoreFoundation"]
        ),

        // Stage 3: app-uninstaller
        .target(
            name: "AppUninstaller",
            dependencies: ["LumiCoreFoundation", "AIAdvisor"]
        ),
        .testTarget(
            name: "AppUninstallerTests",
            dependencies: ["AppUninstaller", "LumiCoreFoundation"]
        ),

        // Stage 4: specialized cleaners
        .target(
            name: "OrphanCleaner",
            dependencies: ["LumiCoreFoundation", "AppUninstaller", "AIAdvisor"]
        ),
        .testTarget(
            name: "OrphanCleanerTests",
            dependencies: ["OrphanCleaner", "AppUninstaller", "LumiCoreFoundation"]
        ),
        .target(
            name: "CacheCleaner",
            dependencies: ["LumiCoreFoundation", "AppUninstaller", "AIAdvisor"]
        ),
        .testTarget(
            name: "CacheCleanerTests",
            dependencies: ["CacheCleaner", "AppUninstaller", "LumiCoreFoundation"]
        ),
        .target(
            name: "ArchiveCleaner",
            dependencies: ["LumiCoreFoundation", "AppUninstaller", "AIAdvisor"]
        ),
        .testTarget(
            name: "ArchiveCleanerTests",
            dependencies: ["ArchiveCleaner", "AppUninstaller", "LumiCoreFoundation"]
        ),
        .target(
            name: "BinarySlimmer",
            dependencies: ["LumiCoreFoundation", "AppUninstaller", "AIAdvisor"]
        ),
        .testTarget(
            name: "BinarySlimmerTests",
            dependencies: ["BinarySlimmer", "AppUninstaller", "LumiCoreFoundation"]
        ),

        // Stage 5: smart-clean
        .target(
            name: "SmartClean",
            dependencies: [
                "LumiCoreFoundation",
                "AIAdvisor",
                "OrphanCleaner",
                "CacheCleaner",
                "ArchiveCleaner",
                "BinarySlimmer"
            ]
        ),
        .testTarget(
            name: "SmartCleanTests",
            dependencies: ["SmartClean", "LumiCoreFoundation"]
        )
    ]
)
