//
//  BookingReferenceAlert.swift
//  RailMapiOS
//
//  Where the user types the booking reference: from the journey detail, or
//  from the refund form that asks for it.
//

import SwiftUI

extension View {
    func bookingReferenceAlert(isPresented: Binding<Bool>, text: Binding<String>, onSave: @escaping () -> Void) -> some View {
        alert("Booking reference", isPresented: isPresented) {
            TextField("ABC123", text: text)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
            Button("Save", action: onSave)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It is on your ticket or in your confirmation email. RailMap never sends it to its servers.")
        }
    }
}
