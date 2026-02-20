//
//  ShortListsAddSheetView.swift
//  Upto
//
//  Created by Macbook 5 on 10/5/24.
//

import SwiftUI

struct ShortListsAddSheetView:View {
    
    @Binding var shortlistName:String
    var onTapSave:(Bool) -> ()
    
    var body: some View {
        
        VStack {
            Text("Do you want to create a new shortlist or add it to '\(shortlistName)' list?")
                .font(.title3)
                .fontWeight(.medium)
                .padding(.top)
                .multilineTextAlignment(.center)
            
            HStack(spacing: 30) {
                Button {
                    onTapSave(true)
                } label: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 24)
                            .foregroundStyle(Color.teal)
                        Text("Create New")
                            .font(.headline)
                            .foregroundStyle(.black)
                    }
                    .frame(maxWidth: .infinity,maxHeight: 48)
                }
                
                Button {
                    onTapSave(false)
                } label: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 24)
                            .foregroundStyle(Color.black)
                        Text("Add To This")
                            .font(.headline)
                            .foregroundStyle(.white)
                    }
                    .frame(maxWidth: .infinity,maxHeight: 48)
                }
            }
            
        }
        .padding(.horizontal)
        .presentationDetents([.height(200)])
        
    }
}



struct AppErrorView:View {
    
    @Binding var errorName:AppError?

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
            
            Text(errorName?.errorMessage ?? "")
                .multilineTextAlignment(.center)
                .padding(.top)
            
            Button {
                errorName = nil
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 24)
                        .foregroundStyle(Color.black)
                    Text("Okay")
                        .font(.headline)
                        .foregroundStyle(.white)
                }
                .frame(maxWidth: 180,maxHeight: 48)
            }
        }
        .padding(.horizontal)
        .presentationDetents([.height(200)])
        
    }
}


struct AppSuccessView:View {

    @Binding var isShow:Bool
    
    var body: some View {
        
        VStack {
            HStack {
                Image(systemName: "checkmark.circle.fill")
                    .resizable()
                    .frame(width: 30,height: 30)
                Text("Saved")
                    .font(.title)
                    .fontWeight(.semibold)
            }  .foregroundStyle(.green)
            .padding(.top)
            
            Text("Your shortlist successfully saved to Shortlists")
                .multilineTextAlignment(.center)
                .padding(.top)
            
            Button {
//                isShow.toggle()
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 24)
                        .foregroundStyle(Color.black)
                    Text("Okay")
                        .font(.headline)
                        .foregroundStyle(.white)
                }
                .frame(maxWidth: 180,maxHeight: 48)
            }
        }
        .onAppear(perform: {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                isShow.toggle()
            }
        })
        .padding(.horizontal)
        .presentationDetents([.height(200)])
        
    }
}
