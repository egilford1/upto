import SwiftUI
import Foundation

struct ConfirmedClusterCarouselView: View {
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
                        let notes = entries.filter { $0.confirmedClusterId == clusterId }
                        let imageURL = notes.compactMap { $0.resolvedPhotoURLs().first }.compactMap { URL(string: $0) }.first
                        NavigationLink(
                            destination: ConfirmedClusterNotesView(
                                cluster: cluster,
                                notes: notes,
                                firestoreManager: firestoreManager
                            )
                        ) {
                            ConfirmedClusterPill(cluster: cluster, imageURL: imageURL)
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

private struct ConfirmedClusterPill: View {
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
            
            Text(cluster.label?.isEmpty == false ? cluster.label! : "Confirmed cluster")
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
                .stroke(Color.black.opacity(0.18), lineWidth: 1)
        )
        .cornerRadius(14)
        .shadow(color: Color.black.opacity(0.07), radius: 3, x: 1, y: 1)
    }
}

struct ConfirmedClusterNotesView: View {
    let cluster: UptoCluster
    let notes: [NoteEntry]
    let firestoreManager: FirestoreManager
    
    @State private var showMergeConfirm = false
    @State private var mergeError: String?
    
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let suggestion = cluster.dedupSuggestion {
                    HStack(alignment: .top, spacing: 10) {
                        Text("\(suggestion.otherLabel ?? "Another cluster") looks similar to this cluster — merge?")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.black)
                            .multilineTextAlignment(.leading)
                        
                        Spacer()
                        
                        Button("Merge") {
                            showMergeConfirm = true
                        }
                        .font(.system(size: 13, weight: .semibold))
                    }
                    .padding(12)
                    .background(Color.black.opacity(0.04))
                    .cornerRadius(12)
                    .padding(.horizontal)
                    .padding(.top, 10)
                }
                
                if let mergeError {
                    Text(mergeError)
                        .font(.system(size: 12))
                        .foregroundColor(.red)
                        .padding(.horizontal)
                }
                
                VStack(spacing: 10) {
                    ForEach(notes, id: \.id) { note in
                        NavigationLink(destination: NoteDetailView(entry: note).navigationBarHidden(true)) {
                            ConfirmedClusterNoteRow(note: note)
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal)
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, 16)
            }
        }
        .navigationTitle(cluster.label ?? "Cluster")
        .navigationBarTitleDisplayMode(.inline)
        .background(Color.white)
        .alert(isPresented: $showMergeConfirm) {
            let otherLabel = cluster.dedupSuggestion?.otherLabel ?? "the other cluster"
            return Alert(
                title: Text("Merge clusters?"),
                message: Text("This will move notes from \(otherLabel) into this cluster."),
                primaryButton: .destructive(Text("Merge")) {
                    guard
                        let targetId = cluster.id,
                        let sourceId = cluster.dedupSuggestion?.otherClusterId
                    else { return }
                    
                    firestoreManager.mergeConfirmedClusters(targetClusterId: targetId, sourceClusterId: sourceId) { result in
                        DispatchQueue.main.async {
                            switch result {
                            case .success:
                                mergeError = nil
                            case .failure(let err):
                                mergeError = err.localizedDescription
                            }
                        }
                    }
                },
                secondaryButton: .cancel()
            )
        }
    }
}

private struct ConfirmedClusterNoteRow: View {
    let note: NoteEntry
    
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.black.opacity(0.06))
                .frame(width: 42, height: 42)
                .overlay(
                    Image(systemName: "anchor.fill")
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

