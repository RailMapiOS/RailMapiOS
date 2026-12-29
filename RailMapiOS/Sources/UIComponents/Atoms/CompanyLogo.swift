//
//  CompanyLogo.swift
//  RailMapiOS
//
//  Created by Jérémie Patot on 18/09/2024.
//


import SwiftUI

struct CompanyLogo: View {
    let company: String?
    var size: CGSize?
    
    public init(_ company: String? = "Eurostar", size: CGSize? = CGSize(width: 40, height: 40)) {
        self.company = company
        self.size = size
    }
    
    var body: some View {
        if let company = company {
            Group {
                if let logo = Self.logo(of: company) {
                    Image(uiImage: logo)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                } else if let initials = Self.initials(of: company) {
                    Circle()
                        .fill(Color(.darkGray))
                        .overlay {
                            Text(verbatim: initials)
                                .font(.system(size: (size?.height ?? 40) * 0.36, weight: .bold))
                                .foregroundStyle(.white)
                        }
                        .accessibilityElement()
                        .accessibilityLabel(Text(verbatim: company))
                } else {
                    Color.clear
                }
            }
            .frame(width: size?.width, height: size?.height)
            .clipShape(Circle())
            .padding(.horizontal, 10)
        }
    }

    /// The names of images are case-sensitive: `icon_TER`, but `icon_eurostar`.
    /// They have no accents: `icon_obb` is for `ÖBB`.
    private static func logo(of company: String) -> UIImage? {
        let name = company.replacingOccurrences(of: " ", with: "").folding(options: .diacriticInsensitive, locale: nil)
        return UIImage(named: "icon_\(name.lowercased())") ?? UIImage(named: "icon_\(name)")
    }

    /// For the operators without a logo, up to 3 letters:
    /// `Regionalverkehr Bern-Solothurn` gives `RBS`.
    static func initials(of company: String) -> String? {
        let words = company.split { !$0.isLetter }.filter { !["AG", "GmbH"].contains($0) }
        guard let first = words.first else { return nil }
        let initials = words.count == 1 ? String(first.prefix(first.count > 3 ? 2 : 3)) : String(words.prefix(3).compactMap(\.first))
        return initials.uppercased()
    }
}
