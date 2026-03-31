import Foundation
import SwiftUI
import FirebaseFirestore

struct ShortlistView: View {
    @Binding var shortlist: [NoteEntry]
    @Binding var isSavedShortList:Bool
    @Binding var name:String
    @Binding var showNameChange:Bool
    var onTapSave:(() -> ())? = nil
    var body: some View {
        // Calculate the dynamic minHeight based on the number of notes
        let dynamicMinHeight = CGFloat(shortlist.count) * 100 // 150 points for each note
//        let maxHeight = UIScreen.main.bounds.height * 0.75 // For example, 75% of the screen height
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("| Collection" + (name.isEmpty ? "" : ":"))
                    .font(.headline)
                   
                if name.isEmpty {
                    Button {
                        showNameChange.toggle()
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .tint(.black)
                            .font(.headline)
                    }
                    
                } else {
                    Text(name)
                        .font(.headline)
                        .opacity(0.6)
                    
                    Button {
                        onTapSave?()
                    } label: {
                        Image(systemName: "checkmark.circle.fill")
                            .tint(.green)
                            .font(.headline)
                    }
                }
               
            }
            .padding([.leading, .top])
        }
        
        List {
            ForEach(shortlist) { entry in
                ShortlistedStoryCard(entry: entry) {
                    guard let index = shortlist.firstIndex(where: { $0.id == entry.id }) else { return }
                    shortlist.remove(at: index)
                }
                .padding(.vertical, -2) // Adjust padding as needed
                                .listRowSeparator(.hidden) // Hide default separators
                                .listRowBackground(Color.clear) // Remove default background

            }
            .onMove(perform: move)
            .onDelete(perform: delete)
        }
//        // Use .fixedSize to allow the List to grow beyond its default size.
//        .fixedSize(horizontal: false, vertical: true)
        // Apply the minHeight and maxHeight constraints.
        .listStyle(PlainListStyle())
        .frame(minHeight: dynamicMinHeight)
    }
    
    func move(from source: IndexSet, to destination: Int) {
        shortlist.move(fromOffsets: source, toOffset: destination)
    }
    
    func delete(at offsets: IndexSet) {
        shortlist.remove(atOffsets: offsets)
    }
}
