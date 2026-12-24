import SwiftUI

@main
struct KumandamApp: App {
    @StateObject private var model = KumandaModel.ortak
    @Environment(\.scenePhase) private var evre

    var body: some Scene {
        WindowGroup {
            AnaEkran().environmentObject(model).preferredColorScheme(.dark).tint(Renk.beyaz)
                .onOpenURL { model.iceAktar($0.absoluteString) }
                .onChange(of: evre) { y in if y == .active { model.onPlanda() } else if y == .background { model.arkaPlanda() } }
        }
    }
}
