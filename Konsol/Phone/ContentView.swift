import SwiftUI

struct ContentView: View {
    var body: some View {
        TabView {
            RemoteView()
                .tabItem { Label("Kumanda", systemImage: "hand.point.up.left") }
            NavView()
                .tabItem { Label("Navigasyon", systemImage: "map") }
        }
    }
}
