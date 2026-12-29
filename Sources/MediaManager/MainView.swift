import SwiftUI

struct MainView: View {
    private enum Tab { case scanner, organize, search }
    // The selected tab is held here so that only a click on a tab can change it.
    @ViewState private var tab = Tab.scanner

    var body: some View {
        TabView(selection: $tab) {
            ScannerView().tabItem { Label("Scanner", systemImage: "magnifyingglass.circle") }.tag(Tab.scanner)
            // OrganizeView changes identity with every file. The ZStack keeps that from reaching the TabView,
            // which would otherwise lose track of this tab and go back to the first one.
            ZStack { OrganizeView() }.tabItem { Label("Organize", systemImage: "tray") }.tag(Tab.organize)
            SearchView().tabItem { Label("Search", systemImage: "magnifyingglass") }.tag(Tab.search)
        }
    }
}
