// swiftlint:disable:this file_name
// swiftlint:disable all
// swift-format-ignore-file
// swiftformat:disable all
// Generated using tuist — https://github.com/tuist/tuist



#if os(macOS)
#if hasFeature(InternalImportsByDefault)
public import AppKit
#else
import AppKit
#endif
#else
#if hasFeature(InternalImportsByDefault)
public import UIKit
#else
import UIKit
#endif
#endif

#if canImport(SwiftUI)
#if hasFeature(InternalImportsByDefault)
public import SwiftUI
#else
import SwiftUI
#endif
#endif

// MARK: - Asset Catalogs

public enum RailMapiOSAsset: Sendable {
  public enum Assets {
  public static let accentColor = RailMapiOSColors(name: "AccentColor")
    public static let logoTER = RailMapiOSImages(name: "Logo_TER")
    public static let iconSNCF = RailMapiOSImages(name: "icon_SNCF")
    public static let iconTER = RailMapiOSImages(name: "icon_TER")
    public static let iconAb = RailMapiOSImages(name: "icon_ab")
    public static let iconAbellio = RailMapiOSImages(name: "icon_abellio")
    public static let iconAgilis = RailMapiOSImages(name: "icon_agilis")
    public static let iconAkn = RailMapiOSImages(name: "icon_akn")
    public static let iconArriva = RailMapiOSImages(name: "icon_arriva")
    public static let iconArverio = RailMapiOSImages(name: "icon_arverio")
    public static let iconAsm = RailMapiOSImages(name: "icon_asm")
    public static let iconAvg = RailMapiOSImages(name: "icon_avg")
    public static let iconBadnerbahn = RailMapiOSImages(name: "icon_badnerbahn")
    public static let iconBentheimer = RailMapiOSImages(name: "icon_bentheimer")
    public static let iconBls = RailMapiOSImages(name: "icon_bls")
    public static let iconBlt = RailMapiOSImages(name: "icon_blt")
    public static let iconBodo = RailMapiOSImages(name: "icon_bodo")
    public static let iconBrb = RailMapiOSImages(name: "icon_brb")
    public static let iconBreizhgo = RailMapiOSImages(name: "icon_breizhgo")
    public static let iconBzb = RailMapiOSImages(name: "icon_bzb")
    public static let iconC2c = RailMapiOSImages(name: "icon_c2c")
    public static let iconCantus = RailMapiOSImages(name: "icon_cantus")
    public static let iconCd = RailMapiOSImages(name: "icon_cd")
    public static let iconCfl = RailMapiOSImages(name: "icon_cfl")
    public static let iconCfm = RailMapiOSImages(name: "icon_cfm")
    public static let iconChiltern = RailMapiOSImages(name: "icon_chiltern")
    public static let iconCitybahn = RailMapiOSImages(name: "icon_citybahn")
    public static let iconCj = RailMapiOSImages(name: "icon_cj")
    public static let iconCp = RailMapiOSImages(name: "icon_cp")
    public static let iconDeutschebahn = RailMapiOSImages(name: "icon_deutschebahn")
    public static let iconDsb = RailMapiOSImages(name: "icon_dsb")
    public static let iconElizabeth = RailMapiOSImages(name: "icon_elizabeth")
    public static let iconErfurterbahn = RailMapiOSImages(name: "icon_erfurterbahn")
    public static let iconErixx = RailMapiOSImages(name: "icon_erixx")
    public static let iconEurobahn = RailMapiOSImages(name: "icon_eurobahn")
    public static let iconEuropeansleeper = RailMapiOSImages(name: "icon_europeansleeper")
    public static let iconEurostar = RailMapiOSImages(name: "icon_eurostar")
    public static let iconEurostarMinimal = RailMapiOSImages(name: "icon_eurostar_minimal")
    public static let iconEuskotren = RailMapiOSImages(name: "icon_euskotren")
    public static let iconEvb = RailMapiOSImages(name: "icon_evb")
    public static let iconFart = RailMapiOSImages(name: "icon_fart")
    public static let iconFertagus = RailMapiOSImages(name: "icon_fertagus")
    public static let iconFgc = RailMapiOSImages(name: "icon_fgc")
    public static let iconFlixtrain = RailMapiOSImages(name: "icon_flixtrain")
    public static let iconFlp = RailMapiOSImages(name: "icon_flp")
    public static let iconFluo = RailMapiOSImages(name: "icon_fluo")
    public static let iconForchbahn = RailMapiOSImages(name: "icon_forchbahn")
    public static let iconGgb = RailMapiOSImages(name: "icon_ggb")
    public static let iconGoahead = RailMapiOSImages(name: "icon_goahead")
    public static let iconGrandcentral = RailMapiOSImages(name: "icon_grandcentral")
    public static let iconGwr = RailMapiOSImages(name: "icon_gwr")
    public static let iconHans = RailMapiOSImages(name: "icon_hans")
    public static let iconHellenictrain = RailMapiOSImages(name: "icon_hellenictrain")
    public static let iconHlb = RailMapiOSImages(name: "icon_hlb")
    public static let iconHsb = RailMapiOSImages(name: "icon_hsb")
    public static let iconInoui = RailMapiOSImages(name: "icon_inoui")
    public static let iconInouiMinimal = RailMapiOSImages(name: "icon_inoui_minimal")
    public static let iconIrishrail = RailMapiOSImages(name: "icon_irishrail")
    public static let iconIryo = RailMapiOSImages(name: "icon_iryo")
    public static let iconItalo = RailMapiOSImages(name: "icon_italo")
    public static let iconKolejemazowieckie = RailMapiOSImages(name: "icon_kolejemazowieckie")
    public static let iconLanderbahn = RailMapiOSImages(name: "icon_landerbahn")
    public static let iconLeb = RailMapiOSImages(name: "icon_leb")
    public static let iconLeoexpress = RailMapiOSImages(name: "icon_leoexpress")
    public static let iconLner = RailMapiOSImages(name: "icon_lner")
    public static let iconLumo = RailMapiOSImages(name: "icon_lumo")
    public static let iconLyria = RailMapiOSImages(name: "icon_lyria")
    public static let iconMav = RailMapiOSImages(name: "icon_mav")
    public static let iconMbc = RailMapiOSImages(name: "icon_mbc")
    public static let iconMerseyrail = RailMapiOSImages(name: "icon_merseyrail")
    public static let iconMetronom = RailMapiOSImages(name: "icon_metronom")
    public static let iconMetrotw = RailMapiOSImages(name: "icon_metrotw")
    public static let iconMgb = RailMapiOSImages(name: "icon_mgb")
    public static let iconMob = RailMapiOSImages(name: "icon_mob")
    public static let iconMobigo = RailMapiOSImages(name: "icon_mobigo")
    public static let iconMontafonerbahn = RailMapiOSImages(name: "icon_montafonerbahn")
    public static let iconMrb = RailMapiOSImages(name: "icon_mrb")
    public static let iconNationalexpress = RailMapiOSImages(name: "icon_nationalexpress")
    public static let iconNeb = RailMapiOSImages(name: "icon_neb")
    public static let iconNeg = RailMapiOSImages(name: "icon_neg")
    public static let iconNightjet = RailMapiOSImages(name: "icon_nightjet")
    public static let iconNir = RailMapiOSImages(name: "icon_nir")
    public static let iconNomad = RailMapiOSImages(name: "icon_nomad")
    public static let iconNordbahn = RailMapiOSImages(name: "icon_nordbahn")
    public static let iconNorthern = RailMapiOSImages(name: "icon_northern")
    public static let iconNouvelleaquitaine = RailMapiOSImages(name: "icon_nouvelleaquitaine")
    public static let iconNs = RailMapiOSImages(name: "icon_ns")
    public static let iconNstcm = RailMapiOSImages(name: "icon_nstcm")
    public static let iconNwb = RailMapiOSImages(name: "icon_nwb")
    public static let iconObb = RailMapiOSImages(name: "icon_obb")
    public static let iconOdeg = RailMapiOSImages(name: "icon_odeg")
    public static let iconOresundstag = RailMapiOSImages(name: "icon_oresundstag")
    public static let iconOuigo = RailMapiOSImages(name: "icon_ouigo")
    public static let iconOverground = RailMapiOSImages(name: "icon_overground")
    public static let iconPkp = RailMapiOSImages(name: "icon_pkp")
    public static let iconPolregio = RailMapiOSImages(name: "icon_polregio")
    public static let iconRaaberbahn = RailMapiOSImages(name: "icon_raaberbahn")
    public static let iconRbs = RailMapiOSImages(name: "icon_rbs")
    public static let iconRegiobahn = RailMapiOSImages(name: "icon_regiobahn")
    public static let iconRegiojet = RailMapiOSImages(name: "icon_regiojet")
    public static let iconRegionalps = RailMapiOSImages(name: "icon_regionalps")
    public static let iconRemi = RailMapiOSImages(name: "icon_remi")
    public static let iconRenfe = RailMapiOSImages(name: "icon_renfe")
    public static let iconRhb = RailMapiOSImages(name: "icon_rhb")
    public static let iconRigi = RailMapiOSImages(name: "icon_rigi")
    public static let iconRrb = RailMapiOSImages(name: "icon_rrb")
    public static let iconRurtalbahn = RailMapiOSImages(name: "icon_rurtalbahn")
    public static let iconSBahn = RailMapiOSImages(name: "icon_s-bahn")
    public static let iconSbb = RailMapiOSImages(name: "icon_sbb")
    public static let iconSj = RailMapiOSImages(name: "icon_sj")
    public static let iconSnalltaget = RailMapiOSImages(name: "icon_snalltaget")
    public static let iconSncb = RailMapiOSImages(name: "icon_sncb")
    public static let iconSob = RailMapiOSImages(name: "icon_sob")
    public static let iconSoutheastern = RailMapiOSImages(name: "icon_southeastern")
    public static let iconSouthern = RailMapiOSImages(name: "icon_southern")
    public static let iconSrbijavoz = RailMapiOSImages(name: "icon_srbijavoz")
    public static let iconStb = RailMapiOSImages(name: "icon_stb")
    public static let iconStlb = RailMapiOSImages(name: "icon_stlb")
    public static let iconSweg = RailMapiOSImages(name: "icon_sweg")
    public static let iconSz = RailMapiOSImages(name: "icon_sz")
    public static let iconSzu = RailMapiOSImages(name: "icon_szu")
    public static let iconTcdd = RailMapiOSImages(name: "icon_tcdd")
    public static let iconTfw = RailMapiOSImages(name: "icon_tfw")
    public static let iconThameslink = RailMapiOSImages(name: "icon_thameslink")
    public static let iconThurbo = RailMapiOSImages(name: "icon_thurbo")
    public static let iconTmr = RailMapiOSImages(name: "icon_tmr")
    public static let iconTpc = RailMapiOSImages(name: "icon_tpc")
    public static let iconTpf = RailMapiOSImages(name: "icon_tpf")
    public static let iconTransdev = RailMapiOSImages(name: "icon_transdev")
    public static let iconTransregio = RailMapiOSImages(name: "icon_transregio")
    public static let iconTravys = RailMapiOSImages(name: "icon_travys")
    public static let iconTrenitalia = RailMapiOSImages(name: "icon_trenitalia")
    public static let iconTrenord = RailMapiOSImages(name: "icon_trenord")
    public static let iconUnderground = RailMapiOSImages(name: "icon_underground")
    public static let iconUz = RailMapiOSImages(name: "icon_uz")
    public static let iconVias = RailMapiOSImages(name: "icon_vias")
    public static let iconVivi = RailMapiOSImages(name: "icon_vivi")
    public static let iconVlexx = RailMapiOSImages(name: "icon_vlexx")
    public static let iconVr = RailMapiOSImages(name: "icon_vr")
    public static let iconVy = RailMapiOSImages(name: "icon_vy")
    public static let iconWestbahn = RailMapiOSImages(name: "icon_westbahn")
    public static let iconWfb = RailMapiOSImages(name: "icon_wfb")
    public static let iconZb = RailMapiOSImages(name: "icon_zb")
    public static let iconZou = RailMapiOSImages(name: "icon_zou")
    public static let iconZssk = RailMapiOSImages(name: "icon_zssk")
    public static let logoDeutschebahn = RailMapiOSImages(name: "logo_deutschebahn")
    public static let logoEurostar = RailMapiOSImages(name: "logo_eurostar")
    public static let logoRenfe = RailMapiOSImages(name: "logo_renfe")
    public static let logoSncf = RailMapiOSImages(name: "logo_sncf")
    public static let logoTrenitalia = RailMapiOSImages(name: "logo_trenitalia")
  }
  public enum PreviewAssets {
  }
}

// MARK: - Implementation Details

public final class RailMapiOSColors: Sendable {
  public let name: String

  #if os(macOS)
  public typealias Color = NSColor
  #elseif os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
  public typealias Color = UIColor
  #endif

  @available(iOS 11.0, tvOS 11.0, watchOS 4.0, macOS 10.13, visionOS 1.0, *)
  public var color: Color {
    guard let color = Color(asset: self) else {
      fatalError("Unable to load color asset named \(name).")
    }
    return color
  }

  #if canImport(SwiftUI)
  @available(iOS 13.0, tvOS 13.0, watchOS 6.0, macOS 10.15, visionOS 1.0, *)
  public var swiftUIColor: SwiftUI.Color {
      return SwiftUI.Color(asset: self)
  }
  #endif

  fileprivate init(name: String) {
    self.name = name
  }
}

public extension RailMapiOSColors.Color {
  @available(iOS 11.0, tvOS 11.0, watchOS 4.0, macOS 10.13, visionOS 1.0, *)
  convenience init?(asset: RailMapiOSColors) {
    let bundle = Bundle.module
    #if os(iOS) || os(tvOS) || os(visionOS)
    self.init(named: asset.name, in: bundle, compatibleWith: nil)
    #elseif os(macOS)
    self.init(named: NSColor.Name(asset.name), bundle: bundle)
    #elseif os(watchOS)
    self.init(named: asset.name)
    #endif
  }
}

#if canImport(SwiftUI)
@available(iOS 13.0, tvOS 13.0, watchOS 6.0, macOS 10.15, visionOS 1.0, *)
public extension SwiftUI.Color {
  init(asset: RailMapiOSColors) {
    let bundle = Bundle.module
    self.init(asset.name, bundle: bundle)
  }
}
#endif

public struct RailMapiOSImages: Sendable {
  public let name: String

  #if os(macOS)
  public typealias Image = NSImage
  #elseif os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
  public typealias Image = UIImage
  #endif

  public var image: Image {
    let bundle = Bundle.module
    #if os(iOS) || os(tvOS) || os(visionOS)
    let image = Image(named: name, in: bundle, compatibleWith: nil)
    #elseif os(macOS)
    let image = bundle.image(forResource: NSImage.Name(name))
    #elseif os(watchOS)
    let image = Image(named: name)
    #endif
    guard let result = image else {
      fatalError("Unable to load image asset named \(name).")
    }
    return result
  }

  #if canImport(SwiftUI)
  @available(iOS 13.0, tvOS 13.0, watchOS 6.0, macOS 10.15, visionOS 1.0, *)
  public var swiftUIImage: SwiftUI.Image {
    SwiftUI.Image(asset: self)
  }
  #endif
}

#if canImport(SwiftUI)
@available(iOS 13.0, tvOS 13.0, watchOS 6.0, macOS 10.15, visionOS 1.0, *)
public extension SwiftUI.Image {
  init(asset: RailMapiOSImages) {
    let bundle = Bundle.module
    self.init(asset.name, bundle: bundle)
  }

  init(asset: RailMapiOSImages, label: Text) {
    let bundle = Bundle.module
    self.init(asset.name, bundle: bundle, label: label)
  }

  init(decorative asset: RailMapiOSImages) {
    let bundle = Bundle.module
    self.init(decorative: asset.name, bundle: bundle)
  }
}
#endif

// swiftformat:enable all
// swiftlint:enable all
