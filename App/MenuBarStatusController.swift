import AppKit
import MemoryOptimizer
import SwiftUI

/// 原生 AppKit 菜单栏控制器：使用 NSStatusItem + NSPopover，确保菜单栏常驻开关 100% 即时生效。
@MainActor
public final class MenuBarStatusController: NSObject {
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var refreshTask: Task<Void, Never>?
    private let viewModel: MemoryDashboardViewModel
    private let onOpenMainWindow: () -> Void

    public init(
        viewModel: MemoryDashboardViewModel,
        onOpenMainWindow: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.onOpenMainWindow = onOpenMainWindow
        super.init()
    }

    public func setVisible(_ visible: Bool, showPopoverOnEnable: Bool = false) {
        if visible {
            installIfNeeded()
            if showPopoverOnEnable {
                // Show popover immediately so the user can visually confirm the menu bar item location.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                    self?.showPopoverIfPossible()
                }
            }
        } else {
            uninstall()
        }
    }

    private func installIfNeeded() {
        if let existing = statusItem {
            existing.isVisible = true
            updateTitle()
            return
        }

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.isVisible = true
        if let button = item.button {
            button.imagePosition = .imageLeading
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        self.statusItem = item

        let pop = NSPopover()
        pop.behavior = .transient
        pop.contentSize = NSSize(width: 290, height: 220)
        pop.contentViewController = NSHostingController(
            rootView: MenuBarMemoryView(
                viewModel: viewModel,
                onOpenMainWindow: { [weak self] in
                    self?.popover?.performClose(nil)
                    self?.onOpenMainWindow()
                }
            )
        )
        self.popover = pop

        updateTitle()
        startUpdating()
    }

    private func uninstall() {
        refreshTask?.cancel()
        refreshTask = nil
        popover?.performClose(nil)
        popover = nil
        if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
            self.statusItem = nil
        }
    }

    private func startUpdating() {
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard let self, !Task.isCancelled else { break }
                self.updateTitle()
            }
        }
    }

    public func updateTitle() {
        guard let item = statusItem, let button = item.button else { return }
        item.isVisible = true
        let titleText = viewModel.menuBarTitle.isEmpty ? "Lumi" : viewModel.menuBarTitle
        button.title = " \(titleText)"

        let symbolConfig = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        if let image = NSImage(
            systemSymbolName: viewModel.menuBarSymbol,
            accessibilityDescription: "LumiCleaner 内存"
        )?.withSymbolConfiguration(symbolConfig) {
            image.isTemplate = true
            button.image = image
        }
    }

    private func showPopoverIfPossible() {
        guard let button = statusItem?.button, let popover, !popover.isShown else { return }
        viewModel.refreshNow()
        updateTitle()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    @objc private func togglePopover(_ sender: AnyObject?) {
        guard let button = statusItem?.button, let popover else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            viewModel.refreshNow()
            updateTitle()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}
