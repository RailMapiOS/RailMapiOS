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
            ?? imageName(of: company).flatMap { UIImage(named: "icon_\($0)") }
    }

    /// The timetables add words to some names: `Matterhorn Gotthard Bahn (fo)`,
    /// `CFL1`. So a name only has to start with one of the names below, up to the
    /// end of a word. The longest one wins.
    static func imageName(of company: String) -> String? {
        let name = company.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        return namesByImage
            .flatMap { image, names in names.map { (image: image, start: $0) } }
            .filter { name.hasPrefix($0.start) && name.dropFirst($0.start.count).first?.isLetter != true }
            .max { $0.start.count < $1.start.count }?
            .image
    }

    /// `icon_rbs` is the image of `Regionalverkehr Bern-Solothurn`. Names are
    /// without capitals and accents.
    static let namesByImage: [String: [String]] = [
        "SNCF": ["sncf", "intercites"],
        "TER": ["ter", "tramtrain"],
        "ab": ["ab", "appenzeller bahnen"],
        "abellio": ["abellio"],
        "agilis": ["agilis"],
        "akn": ["akn"],
        "arriva": ["arriva"],
        "arverio": ["arverio"],
        "asm": ["asm", "aare seeland mobil", "snb", "bti", "rvo"],
        "avg": ["avg", "albtal-verkehrs-gesellschaft"],
        "badnerbahn": ["badnerbahn", "badner bahn", "wiener lokalbahnen"],
        "bentheimer": ["bentheimer", "bentheimer eisenbahn"],
        "blt": ["blt", "baselland transport"],
        "bodo": ["bodo", "bodensee-oberschwaben-bahn"],
        "brb": ["brb", "bayerische regiobahn"],
        "breizhgo": ["ter bretagne"],
        "bzb": ["bzb", "bayerische zugspitzbahn"],
        "c2c": ["c2c"],
        "cantus": ["cantus"],
        "cfl": ["cfl", "societe nationale des chemins de fer luxembourgeois"],
        "cfm": ["cfm", "calea ferata din moldova"],
        "chiltern": ["chiltern", "chiltern railways"],
        "citybahn": ["citybahn", "city-bahn chemnitz", "chemnitzer modell"],
        "cj": ["cj", "chemins de fer du jura"],
        "cp": ["cp", "comboios de portugal"],
        "dsb": ["dsb", "danische staatsbahnen"],
        "elizabeth": ["elizabeth", "elizabeth line"],
        "erfurterbahn": ["erfurterbahn", "erfurter bahn"],
        "erixx": ["erixx"],
        "eurobahn": ["eurobahn"],
        "europeansleeper": ["europeansleeper", "european sleeper"],
        "euskotren": ["euskotren"],
        "evb": ["evb"],
        "fart": ["fart", "ferrovie autolinee regionali ticinesi"],
        "fertagus": ["fertagus"],
        "fgc": ["fgc", "ferrocarrils de la generalitat de catalunya"],
        "flixtrain": ["flixtrain"],
        "flp": ["flp", "lugano-ponte tresa"],
        "fluo": ["ter grand est", "tramtrain grand est"],
        "forchbahn": ["forchbahn"],
        "ggb": ["ggb", "gornergratbahn"],
        "goahead": ["goahead", "go-ahead"],
        "grandcentral": ["grandcentral", "grand central"],
        "gwr": ["gwr", "great western railway"],
        "hans": ["hans", "hanseatische eisenbahn"],
        "hellenictrain": ["hellenictrain", "hellenic train"],
        "hlb": ["hlb", "hessische landesbahn"],
        "hsb": ["hsb", "harzer schmalspurbahn", "harzer schmalspurbahnen"],
        "irishrail": ["irishrail", "iarnrod eireann", "irish rail"],
        "iryo": ["iryo"],
        "italo": ["italo"],
        "kolejemazowieckie": ["kolejemazowieckie", "koleje mazowieckie"],
        "landerbahn": ["landerbahn", "die landerbahn", "vogtlandbahn", "waldbahn", "oberpfalzbahn", "trilex", "trilex-express", "alex"],
        "leb": ["leb", "lausanne-echallens-bercher"],
        "leoexpress": ["leoexpress", "leo express"],
        "lner": ["lner", "london north eastern railway"],
        "lumo": ["lumo"],
        "lyria": ["lyria", "tgv lyria"],
        "mav": ["mav", "mav-start"],
        "mbc": ["mbc", "transports de la region morges-biere-cossonay"],
        "merseyrail": ["merseyrail"],
        "metronom": ["metronom"],
        "metrotw": ["metrotw", "tyne & wear metro"],
        "mgb": ["mgb", "matterhorn gotthard bahn", "fo", "bvz"],
        "mob": ["mob", "montreux-oberland bernois"],
        "mobigo": ["ter bourgogne-franche-comte"],
        "montafonerbahn": ["montafonerbahn", "montafoner bahn"],
        "mrb": ["mrb", "mitteldeutsche regiobahn"],
        "nationalexpress": ["nationalexpress", "national express"],
        "neb": ["neb", "niederbarnimer eisenbahn"],
        "neg": ["neg", "norddeutsche eisenbahn gesellschaft", "norddeutsche eisenbahngesellschaft"],
        "nightjet": ["nightjet", "obb nightjet"],
        "nir": ["nir", "ni railways", "northern ireland railways"],
        "nomad": ["ter normandie"],
        "nordbahn": ["nordbahn"],
        "northern": ["northern", "northern trains"],
        "nouvelleaquitaine": ["ter nouvelle-aquitaine"],
        "ns": ["ns", "nederlandse spoorwegen"],
        "nstcm": ["nstcm", "compagnie du chemin de fer nyon - st-cergue - morez"],
        "nwb": ["nwb", "nordwestbahn"],
        "odeg": ["odeg", "ostdeutsche eisenbahn"],
        "oresundstag": ["oresundstag"],
        "ouigo": ["ouigo"],
        "overground": ["overground", "london overground"],
        "pkp": ["pkp", "pkp intercity"],
        "polregio": ["polregio"],
        "raaberbahn": ["raaberbahn", "gysev"],
        "rbs": ["rbs", "regionalverkehr bern-solothurn"],
        "regiobahn": ["regiobahn"],
        "regiojet": ["regiojet"],
        "regionalps": ["regionalps"],
        "remi": ["ter centre-val de loire"],
        "rhb": ["rhb", "rhatische bahn"],
        "rigi": ["rigi", "rigi bahnen"],
        "rrb": ["rrb", "rheinruhrbahn"],
        "rurtalbahn": ["rurtalbahn"],
        "sj": ["sj"],
        "snalltaget": ["snalltaget"],
        "sncb": ["sncb", "nmbs"],
        "sob": ["sob", "schweizerische sudostbahn", "sudostbahn"],
        "southeastern": ["southeastern", "london south eastern railway"],
        "southern": ["southern"],
        "srbijavoz": ["srbijavoz", "srbija voz"],
        "stb": ["stb", "sud-thuringen-bahn"],
        "stlb": ["stlb", "steiermarkische landesbahnen", "steiermarkbahn"],
        "sweg": ["sweg", "sudwestdeutsche verkehrs-ag", "sudwestdeutsche landesverkehrs"],
        "sz": ["sz", "slovenske zeleznice"],
        "szu": ["szu", "sihltal-zurich-uetliberg-bahn"],
        "tcdd": ["tcdd"],
        "tfw": ["tfw", "transport for wales"],
        "thameslink": ["thameslink", "thameslink and gt northern tl"],
        "thurbo": ["thurbo"],
        "tmr": ["tmr", "transports de martigny et regions"],
        "tpc": ["tpc", "transports publics du chablais"],
        "tpf": ["tpf", "transports publics fribourgeois"],
        "transdev": ["transdev"],
        "transregio": ["transregio", "trans regio", "mittelrheinbahn"],
        "travys": ["travys", "transports vallee de joux-yverdon-ste-croix"],
        "trenord": ["trenord"],
        "underground": ["underground", "london underground"],
        "uz": ["uz", "ukrzaliznytsia", "ukrainian railways"],
        "vias": ["vias"],
        "vivi": ["vivi", "pasazieru vilciens"],
        "vlexx": ["vlexx"],
        "vr": ["vr"],
        "vy": ["vy"],
        "westbahn": ["westbahn"],
        "wfb": ["wfb", "westfalenbahn"],
        "zb": ["zb", "zentralbahn"],
        "zou": ["ter provence-alpes-cote d'azur"],
        "zssk": ["zssk"]
    ]

    /// For the operators without a logo, up to 3 letters:
    /// `Regionalverkehr Bern-Solothurn` gives `RBS`.
    static func initials(of company: String) -> String? {
        let words = company.split { !$0.isLetter }.filter { !["AG", "GmbH"].contains($0) }
        guard let first = words.first else { return nil }
        let initials = words.count == 1 ? String(first.prefix(first.count > 3 ? 2 : 3)) : String(words.prefix(3).compactMap(\.first))
        return initials.uppercased()
    }
}
