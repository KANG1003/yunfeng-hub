//
//  YunfengHubApp.swift
//  YUNFENG
//
//  入口 + 根视图（底部 6 个 Tab）
//

import SwiftUI

@main
struct YunfengHubApp: App {
    @State private var store = AppStore()
    @State private var bg = BackgroundManager()
    @State private var net = NetworkEnv()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(bg)
                .environment(net)
        }
    }
}

struct RootView: View {
    @Environment(AppStore.self) private var store
    @Environment(BackgroundManager.self) private var bg
    @Environment(NetworkEnv.self) private var net
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            bg.wallpaper
                .ignoresSafeArea()

            TabView {
                NavigationStack {
                    NavigationHomeView()
                }
                .tabItem { Label("导航", systemImage: "safari") }

                NavigationStack {
                    TerminalView()
                }
                .tabItem { Label("终端", systemImage: "wifi.router") }

                NavigationStack {
                    WebPanelView(title: "故障手册",
                                 subtitle: "gz.kangkang.me",
                                 urlString: "https://gz.kangkang.me")
                }
                .tabItem { Label("故障", systemImage: "wrench.and.screwdriver") }

                NavigationStack {
                    WebPanelView(title: "备件系统",
                                 subtitle: "bj.kangkang.me",
                                 urlString: "http://bj.kangkang.me/login.php")
                }
                .tabItem { Label("备件", systemImage: "shippingbox") }

                NavigationStack {
                    ReportHubView()
                }
                .tabItem { Label("报表", systemImage: "doc.text") }

                NavigationStack {
                    RecordsView()
                }
                .tabItem { Label("记录", systemImage: "list.bullet.rectangle") }
            }
            .tint(.blue)
        }
        .onAppear { net.refresh() }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active { net.refresh() }
        }
    }
}

// MARK: - 报表页：日报 / 周结 合并成一个页签，分段切换

struct ReportHubView: View {
    @State private var segment = 0

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $segment) {
                Text("写日报").tag(0)
                Text("仪电周结").tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            if segment == 0 {
                WebPanelView(title: "写日报",
                             subtitle: "rb.kangkang.me",
                             urlString: "http://rb.kangkang.me/login.php")
            } else {
                WebPanelView(title: "仪电周结",
                             subtitle: "we.kangkang.me",
                             urlString: "http://we.kangkang.me/index.php")
            }
        }
    }
}
