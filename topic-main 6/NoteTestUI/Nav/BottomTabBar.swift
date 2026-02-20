//import SwiftUI
//
//struct BottomTabBar: View {
//    @Binding var selectedTab: BottomTab
//
//    var body: some View {
//        HStack {
//            Spacer()
//            TabButton(icon: "house", tab: .home, selectedTab: $selectedTab)
//            Spacer()
//            TabButton(icon: "plus.circle", tab: .new1, selectedTab: $selectedTab)
//            Spacer()
//            TabButton(icon: "person.crop.circle", tab: .new2, selectedTab: $selectedTab)
//            Spacer()
//        }
//        .frame(height: 50) // ✅ Reduced height of the tab bar
//        .background(Color.white.shadow(radius: 2))
//    }
//}
//
//struct TabButton: View {
//    let icon: String
//    let tab: BottomTab
//    @Binding var selectedTab: BottomTab
//
//    var body: some View {
//        Button(action: {
//            selectedTab = tab
//        }) {
//            Image(systemName: icon)
//                .renderingMode(.template) // ✅ Ensures color is applied correctly
//                .font(.system(size: 22)) // ✅ Slightly smaller icon
//                .foregroundColor(selectedTab == tab ? .black : .gray) // ✅ Selected = black, unselected = gray
//        }
//        .buttonStyle(PlainButtonStyle()) // ✅ Removes default blue tint
//        .tint(nil) // ✅ Prevents SwiftUI from applying accent color
//    }
//}

