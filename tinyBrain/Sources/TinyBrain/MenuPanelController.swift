import AppKit
import Combine
import SwiftUI

/// One native status item and one panel; the toolbar and keyboard use its same action.
@MainActor final class MenuPanelController: NSObject, ObservableObject, NSPopoverDelegate {
    private var item:NSStatusItem?
    private let popover = NSPopover()
    private var showLibrary:(() -> Void)?

    func attach(model:BrainModel,showLibrary:@escaping () -> Void) {
        self.showLibrary = showLibrary
        guard item == nil else { return }
        let statusItem = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        statusItem.autosaveName = "tinyBrain.control-panel"
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName:"brain.head.profile",accessibilityDescription:"tinyBrain")
            button.image?.isTemplate = true
            button.toolTip = "tinyBrain — панель керування"
            button.setAccessibilityLabel("tinyBrain — панель керування")
            button.target = self; button.action = #selector(togglePanel(_:))
        }
        item = statusItem
        popover.behavior = .transient
        popover.delegate = self
        popover.contentSize = NSSize(width:430,height:650)
        popover.contentViewController = NSHostingController(rootView:
            MenuBarPanel(model:model,onOpenLibrary:{ [weak self] in
                self?.popover.performClose(nil)
                self?.showLibrary?()
            },onDismiss:{ [weak self] in self?.popover.performClose(nil) })
        )
    }

    func toggle() { togglePanel(nil) }

    @objc private func togglePanel(_ sender:Any?) {
        if popover.isShown { popover.performClose(sender); return }
        guard let button = item?.button else { return }
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let available = (button.window?.screen?.visibleFrame.height ?? 720) - 40
        let height = min(650,max(300,available))
        if let host = popover.contentViewController as? NSHostingController<MenuBarPanel> {
            host.rootView.height = height
        }
        popover.contentSize = NSSize(width:430,height:height)
        NSApp.activate(ignoringOtherApps:true)
        popover.show(relativeTo:button.bounds,of:button,preferredEdge:.minY)
    }

    func popoverDidShow(_ notification:Notification) {
        popover.contentViewController?.view.window?.title = "tinyBrain — панель керування"
        popover.contentViewController?.view.window?.makeKey()
    }
}

struct LibraryHost: View {
    @Environment(\.openWindow) private var openWindow
    @ObservedObject var model:BrainModel
    @ObservedObject var panel:MenuPanelController
    var body:some View {
        BrainView().environmentObject(model).environmentObject(panel)
            .onAppear {
                panel.attach(model:model) {
                    openWindow(id:"library",value:"library")
                    NSApp.activate(ignoringOtherApps:true)
                }
            }
    }
}
