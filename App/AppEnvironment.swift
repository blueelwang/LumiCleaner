import AppKit
import Foundation
import LumiCoreFoundation
import MemoryOptimizer
import Observation

@MainActor
@Observable
public final class AppEnvironment {
    public let permissionService: PermissionStatusService
    public let helperClient: PrivilegedHelperClient
    public let memoryViewModel: MemoryDashboardViewModel
    public let aiSettingsViewModel: AISettingsViewModel
    public let appUninstallerViewModel: AppUninstallerViewModel
    public let orphanCleanerViewModel: OrphanCleanerViewModel
    public let cacheCleanerViewModel: CacheCleanerViewModel
    public let archiveCleanerViewModel: ArchiveCleanerViewModel
    public let binarySlimmerViewModel: BinarySlimmerViewModel
    public let smartCleanViewModel: SmartCleanViewModel
    public let menuBarController: MenuBarStatusController
    public let database: LocalDatabase?

    public var selectedDestination: SidebarDestination = .smartClean
    public var showOnboardingSheet: Bool = false
    public var showPermissionCenter: Bool = false
    public var showMenuBarMonitor: Bool = false

    public func syncMenuBarVisibility(showPopoverOnEnable: Bool = false) {
        UserDefaults.standard.set(showMenuBarMonitor, forKey: "lumi.showMenuBarMonitor")
        menuBarController.setVisible(showMenuBarMonitor, showPopoverOnEnable: showPopoverOnEnable)
    }

    public init() {
        let helper = PrivilegedHelperClient()
        let permissions = PermissionStatusService(helperClient: helper)
        let dbPath = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?
            .appendingPathComponent("LumiCleaner/lumi.sqlite").path
        let db = dbPath.flatMap { try? LocalDatabase(path: $0) }

        self.database = db
        self.helperClient = helper
        self.permissionService = permissions
        let memoryVM = MemoryDashboardViewModel(helperClient: helper)
        self.memoryViewModel = memoryVM
        let aiVM = AISettingsViewModel(database: db)
        self.aiSettingsViewModel = aiVM
        self.appUninstallerViewModel = AppUninstallerViewModel(aiSettings: aiVM, helperClient: helper)
        self.orphanCleanerViewModel = OrphanCleanerViewModel(aiSettings: aiVM, helperClient: helper)
        self.cacheCleanerViewModel = CacheCleanerViewModel(aiSettings: aiVM, helperClient: helper)
        self.archiveCleanerViewModel = ArchiveCleanerViewModel(aiSettings: aiVM, helperClient: helper)
        self.binarySlimmerViewModel = BinarySlimmerViewModel(aiSettings: aiVM, database: db)
        self.smartCleanViewModel = SmartCleanViewModel(database: db, aiSettings: aiVM, helperClient: helper)

        let savedMenuBar = UserDefaults.standard.object(forKey: "lumi.showMenuBarMonitor") as? Bool ?? false
        self.showMenuBarMonitor = savedMenuBar
        let mbController = MenuBarStatusController(viewModel: memoryVM) {
            NSApp.activate(ignoringOtherApps: true)
            NSApp.windows.first?.makeKeyAndOrderFront(nil)
        }
        self.menuBarController = mbController

        aiVM.onOpenAISettings = { [weak self] in
            self?.selectedDestination = .settings
        }

        let hasCompletedOnboarding = UserDefaults.standard.bool(forKey: "lumi.completedOnboarding")
        if !hasCompletedOnboarding || !permissions.hasFullDiskAccess {
            self.showOnboardingSheet = !hasCompletedOnboarding
        }
    }

    public func completeOnboarding() {
        UserDefaults.standard.set(true, forKey: "lumi.completedOnboarding")
        showOnboardingSheet = false
    }
}
