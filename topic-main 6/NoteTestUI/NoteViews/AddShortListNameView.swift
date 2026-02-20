//
//  AddShortListNameView.swift
//  Upto
//
//  Created by Macbook 5 on 10/5/24.
//

import SwiftUI

struct AddShortListNameView:View {
    
    @State var text:String = ""
    
    var onTapSave:(String) -> ()
    
    @State var showError = false
    
    var body: some View {
        
        VStack {
            Text("Shorlist Name")
                .font(.title)
                .fontWeight(.medium)
                .padding(.top)
            Spacer()
            ZStack {
                RoundedRectangle(cornerRadius: 24)
                    .stroke(Color.gray, lineWidth: 1.0)
                    .background(Color.gray.opacity(0.2).clipShape(.capsule))
                TextField("Type name...", text: $text)
                    .padding(.horizontal)
            }
            .frame(height: 48)
            .padding(.horizontal)
            .padding(.vertical)
        
            Button {
                if text.isEmpty {
                    showError.toggle()
                } else {
                    onTapSave(text)
                }
                
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 24)
                        .foregroundStyle(Color.black)
                    Text("Save")
                        .font(.headline)
                        .foregroundStyle(.white)
                }
                .frame(width: 180,height: 48)
            }

            Spacer()
        }
        .presentationDetents([.medium,.large])
        .sheet(isPresented: $showError) {
            ErrorViewDetent(show: $showError)
        }
    }
}



struct ErrorViewDetent:View {
    
    @Binding var show:Bool
    
    
    var body: some View {
        VStack {
            HStack {
                Image(systemName: "xmark.circle.fill")
                    .resizable()
                    .frame(width: 30,height: 30)
                Text("Failed")
                    .font(.title)
                    .fontWeight(.semibold)
            }  .foregroundStyle(.red)
            .padding(.top)
            
            Text("Please type a name to save shortlist")
                .multilineTextAlignment(.center)
                .padding(.top)
            Spacer()
            Button {
                show.toggle()
            } label: {
                Text("Ok")
                    .foregroundStyle(.white)
                    .padding(.vertical,10)
                    .padding(.horizontal, 60)
                    .background {
                        Rectangle()
                            .fill(.black)
                            .clipShape(.capsule)
                        
                    }
            }
            .padding(.bottom)
          

        }
        .presentationDetents([.height(200)])
    }
}
