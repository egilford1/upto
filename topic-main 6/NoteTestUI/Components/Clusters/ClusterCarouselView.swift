import SwiftUI
import Foundation
import FirebaseFirestore

struct ClusterCarouselView: View {
    let title: String
    let clusters: [UptoCluster]
    let entries: [NoteEntry]
    let firestoreManager: FirestoreManager
    
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("| \(title)")
                .font(.headline)
                .padding(.leading)
                .padding(.top, 8)
            
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(clusters, id: \.id) { cluster in
                        let clusterId = cluster.id ?? ""
                        let notes = entries.filter { $0.autoSemanticClusterId == clusterId }
                        let imageURL = notes.compactMap { $0.resolvedPhotoURLs().first }.compactMap { URL(string: $0) }.first
                        NavigationLink(
                            destination: ClusterNotesView(
                                cluster: cluster,
                                notes: notes,
                                firestoreManager: firestoreManager
                            )
                        ) {
                            ClusterPill(cluster: cluster, imageURL: imageURL)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 8)
            }
        }
        .background(Color.white)
        .cornerRadius(8)
    }
}

private struct ClusterPill: View {
    let cluster: UptoCluster
    let imageURL: URL?
    
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            LocalCachedImage(url: imageURL) { image in
                image.resizable()
            } placeholder: {
                Color.black.opacity(0.06)
            }
            .aspectRatio(contentMode: .fill)
            .frame(width: 180, height: 80)
            .clipped()
            .cornerRadius(12)
            
            Text(cluster.label?.isEmpty == false ? cluster.label! : "A pattern you're exploring")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.black)
                .lineLimit(2)
            
            if let count = cluster.noteCount {
                Text("\(count) notes")
                    .font(.system(size: 12))
                    .foregroundColor(.gray)
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .frame(width: 180, alignment: .leading)
        .background(Color.white)
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.black.opacity(0.12), lineWidth: 1)
        )
        .cornerRadius(14)
        .shadow(color: Color.black.opacity(0.06), radius: 3, x: 1, y: 1)
    }
}

struct ClusterNotesView: View {
    let cluster: UptoCluster
    let notes: [NoteEntry]
    let firestoreManager: FirestoreManager
    
    @State private var showingConfirmSheet = false
    @State private var confirmName: String = ""
    @State private var confirmError: String?
    
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let summary = cluster.summary, !summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(summary)
                        .font(.system(size: 14))
                        .foregroundColor(.black)
                        .padding(.horizontal)
                        .padding(.top, 10)
                }
                
                VStack(spacing: 10) {
                    ForEach(notes, id: \.id) { note in
                        NavigationLink(destination: NoteDetailView(entry: note).navigationBarHidden(true)) {
                            ClusterNoteRow(note: note)
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal)
                    }
                }
                .padding(.bottom, 16)
            }
        }
        .navigationTitle(cluster.label ?? "Cluster")
        .navigationBarTitleDisplayMode(.inline)
        .background(Color.white)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("Confirm") {
                    confirmName = (cluster.label ?? "").replacingOccurrences(of: "", with: "")
                    showingConfirmSheet = true
                }
            }
        }
        .sheet(isPresented: $showingConfirmSheet) {
            NavigationView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Name this cluster")
                        .font(.headline)
                    
                    TextField("e.g. Meribel trip, Upto build, Career direction", text: $confirmName)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                    
                    if let confirmError {
                        Text(confirmError)
                            .font(.system(size: 12))
                            .foregroundColor(.red)
                    }
                    
                    Spacer()
                }
                .padding()
                .navigationBarTitle("Confirm cluster", displayMode: .inline)
                .navigationBarItems(
                    leading: Button("Cancel") { showingConfirmSheet = false },
                    trailing: Button("Save") {
                        firestoreManager.confirmAutoCluster(sourceCluster: cluster, notes: notes, name: confirmName) { result in
                            DispatchQueue.main.async {
                                switch result {
                                case .success:
                                    showingConfirmSheet = false
                                case .failure(let err):
                                    confirmError = err.localizedDescription
                                }
                            }
                        }
                    }
                )
            }
        }
    }
}

private struct ClusterNoteRow: View {
    let note: NoteEntry
    
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.black.opacity(0.06))
                .frame(width: 42, height: 42)
                .overlay(
                    Text(note.selectedButton.prefix(1))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.black.opacity(0.7))
                )
            
            VStack(alignment: .leading, spacing: 6) {
                Text(note.field1)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.black)
                    .lineLimit(2)
                
                Text(note.createdAt.dateValue(), style: .date)
                    .font(.system(size: 12))
                    .foregroundColor(.gray)
            }
            
            Spacer()
        }
        .padding(12)
        .background(Color.white)
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.black.opacity(0.10), lineWidth: 1)
        )
        .cornerRadius(14)
    }
}

