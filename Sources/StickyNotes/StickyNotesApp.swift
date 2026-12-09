import SwiftUI

@main
struct StickyNotesApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // 菜单栏图标和下拉菜单由 AppDelegate 用 NSStatusItem + NSMenu 自建
        // （和 BiuBiu Notch 一致），这里只是 SwiftUI 要求的占位场景
        Settings {
            EmptyView()
        }
    }
}
