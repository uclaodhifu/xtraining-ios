import SwiftUI

// 头像页 → 好友：今天谁在练、我的打卡小人、训练公开设置、关注的博主
struct FriendsPage: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var gs = GymStore.shared
    @State private var showGlobe = false

    private var hasFriends: Bool {
        !FriendsTodayCard.buildRecentPeople(world: gs.world, limit: 1) { gs.isBlocked($0) }.isEmpty
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                if hasFriends {
                    FriendsTodayCard()
                } else {
                    GlassCard(cornerRadius: 28, padding: 20, alignment: .center) {
                        VStack(spacing: 10) {
                            Text("No friends training yet")
                                .font(.system(size: 17, weight: .semibold))
                            Text("People who check in at the same gyms show up here.")
                                .font(.system(size: 15))
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                            Button("Open Gym Globe") { Haptic.tap(); showGlobe = true }
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Theme.accent)
                                .frame(minHeight: 44)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                MeGroup {
                    MeLifterRow()
                    MeDivider()
                    MeNav { CreatorsView() } label: {
                        Label("Creators", systemImage: "person.2")
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 30)
        }
        .background(PageBackground())
        .navigationTitle("Friends")
        .navigationBarTitleDisplayMode(.inline)
        .fullSwipeBack()
        .task { await gs.refresh() }
        .fullScreenCover(isPresented: $showGlobe) { GlobeScreen() }
    }
}
